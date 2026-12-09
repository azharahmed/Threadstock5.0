import 'package:flutter/material.dart';

/// Dashboard widget type identifiers.
///
/// Each enum value maps to exactly one reusable dashboard widget that can
/// be placed, reordered, hidden, or shown on the Overview dashboard.
enum DashboardWidgetType {
  // --- Search Category ---
  globalSearch,
  recentSearches,
  quickNavigation,

  // --- Sales Category ---
  salesTrend,
  netSales,
  grossSales,
  salesReturns,
  todaysOrders,
  averageOrderValue,
  topProducts,
  topVariants,
  salesByLocation,
  salesByPaymentMethod,
  salesByCategory,

  // --- Inventory Category ---
  totalStock,
  stockHealth,
  inventorySnapshot,
  topCategories,
  inventoryValue,
  lowStock,
  outOfStock,
  deadStock,
  slowMovingStock,
  topStockedProducts,
  inventoryByLocation,
  inventoryByCategory,
  recentStockMovements,

  // --- Locations Category ---
  locationPerformance,
  locationStock,
  locationLowStock,
  locationTransfers,
  locationInventoryValue,
  locationProfitability,

  // --- Team Category ---
  teamOverview,
  staffActivity,
  salesByStaff,
  transactionsByStaff,
  recentTeamActivity,
  activeTeamMembers,

  // --- Customers Category ---
  customersSnapshot,
  newCustomers,
  repeatCustomers,
  topCustomers,
  customerLifetimeValue,
  repeatPurchaseRate,
  recentCustomers,

  // --- Purchasing Category ---
  purchasingSnapshot,
  openPurchaseOrders,
  incomingStock,
  overduePurchaseOrders,
  recentPurchases,
  supplierPerformance,
  topSuppliers,

  // --- Operations Category ---
  quickActions,
  kpiSummary,
  recentActivity,
  pendingTransfers,
  transfersInTransit,
  recentTransfers,
  stockAdjustments,
  recentReturns,
  stockCounts,
  damagedStock,

  // --- Performance Category ---
  performanceNetSales,
  grossProfit,
  grossMargin,
  returnsValue,
  performanceInventoryValue,
  revenueByLocation,
  profitByLocation,

  // --- AI Category ---
  aiInsight,
  aiOperationalInsight,
  restockRecommendations,
  deadStockAlert,
  salesOpportunity,
  inventoryAnomalies,
}

/// Widget categories for the "+ Add Widget" drawer.
enum DashboardWidgetCategory {
  search,
  sales,
  inventory,
  locations,
  team,
  customers,
  purchasing,
  operations,
  performance,
  ai,
}

extension DashboardWidgetCategoryExt on DashboardWidgetCategory {
  String get label {
    switch (this) {
      case DashboardWidgetCategory.search:
        return 'Search';
      case DashboardWidgetCategory.sales:
        return 'Sales';
      case DashboardWidgetCategory.inventory:
        return 'Inventory';
      case DashboardWidgetCategory.locations:
        return 'Locations';
      case DashboardWidgetCategory.team:
        return 'Team';
      case DashboardWidgetCategory.customers:
        return 'Customers';
      case DashboardWidgetCategory.purchasing:
        return 'Purchasing';
      case DashboardWidgetCategory.operations:
        return 'Operations';
      case DashboardWidgetCategory.performance:
        return 'Performance';
      case DashboardWidgetCategory.ai:
        return 'AI';
    }
  }

  IconData get icon {
    switch (this) {
      case DashboardWidgetCategory.search:
        return Icons.search_rounded;
      case DashboardWidgetCategory.sales:
        return Icons.trending_up_rounded;
      case DashboardWidgetCategory.inventory:
        return Icons.inventory_2_outlined;
      case DashboardWidgetCategory.locations:
        return Icons.storefront_outlined;
      case DashboardWidgetCategory.team:
        return Icons.badge_outlined;
      case DashboardWidgetCategory.customers:
        return Icons.people_outline_rounded;
      case DashboardWidgetCategory.purchasing:
        return Icons.shopping_bag_outlined;
      case DashboardWidgetCategory.operations:
        return Icons.swap_horiz_rounded;
      case DashboardWidgetCategory.performance:
        return Icons.analytics_outlined;
      case DashboardWidgetCategory.ai:
        return Icons.auto_awesome_rounded;
    }
  }
}

/// Visual size preset of a dashboard widget in the grid.
enum DashboardWidgetSize {
  /// 3/12 columns — compact card (KPI, top categories)
  small,

  /// 4-6/12 columns — medium cards (recent activity, snapshots)
  medium,

  /// 8/12 columns — wide panels (sales trend, search)
  wide,

  /// 12/12 columns — full row (KPI summary row, full search)
  full,
}

extension DashboardWidgetSizeExt on DashboardWidgetSize {
  int get defaultColumns {
    switch (this) {
      case DashboardWidgetSize.small:
        return 3;
      case DashboardWidgetSize.medium:
        return 4;
      case DashboardWidgetSize.wide:
        return 8;
      case DashboardWidgetSize.full:
        return 12;
    }
  }

  String get label {
    switch (this) {
      case DashboardWidgetSize.small:
        return 'Small • 3 cols';
      case DashboardWidgetSize.medium:
        return 'Medium • 4 cols';
      case DashboardWidgetSize.wide:
        return 'Wide • 8 cols';
      case DashboardWidgetSize.full:
        return 'Full • 12 cols';
    }
  }
}

/// Configuration for a single dashboard widget instance in user layout.
class DashboardWidgetConfig {
  final DashboardWidgetType type;
  final bool visible;
  final int order;
  final int columns;

  const DashboardWidgetConfig({
    required this.type,
    this.visible = true,
    required this.order,
    int? columns,
  }) : columns = columns ?? 12;

  DashboardWidgetConfig copyWith({bool? visible, int? order, int? columns}) {
    return DashboardWidgetConfig(
      type: type,
      visible: visible ?? this.visible,
      order: order ?? this.order,
      columns: columns ?? this.columns,
    );
  }

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'visible': visible,
    'order': order,
    'columns': columns,
  };

  factory DashboardWidgetConfig.fromJson(Map<String, dynamic> json) {
    final typeName = json['type'] as String?;
    final resolvedType = DashboardWidgetType.values.firstWhere(
      (t) => t.name == typeName,
      orElse: () => DashboardWidgetType.kpiSummary,
    );
    final meta = DashboardWidgetRegistry.getMeta(resolvedType);

    return DashboardWidgetConfig(
      type: resolvedType,
      visible: json['visible'] as bool? ?? true,
      order: json['order'] as int? ?? 0,
      columns: json['columns'] as int? ?? meta.defaultColumns,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DashboardWidgetConfig &&
          runtimeType == other.runtimeType &&
          type == other.type &&
          visible == other.visible &&
          order == other.order &&
          columns == other.columns;

  @override
  int get hashCode => Object.hash(type, visible, order, columns);
}

/// Metadata registry for dashboard widgets — titles, descriptions, categories, default columns.
class DashboardWidgetMeta {
  final String title;
  final String subtitle;
  final DashboardWidgetCategory category;
  final int defaultColumns;
  final DashboardWidgetSize size;
  final IconData icon;
  final bool removable;
  final String? requiredPermission;
  final String? unavailableReason;
  final String? metricBadge;

  const DashboardWidgetMeta({
    required this.title,
    required this.subtitle,
    required this.category,
    required this.defaultColumns,
    required this.size,
    required this.icon,
    this.removable = true,
    this.requiredPermission,
    this.unavailableReason,
    this.metricBadge,
  });

  bool get isSupported => unavailableReason == null;
}

/// Grid placement metadata representing a widget's exact 12-column coordinate.
class DashboardWidgetPlacement {
  final DashboardWidgetType type;
  final DashboardWidgetConfig config;
  final int row;
  final int column;
  final int columnSpan;

  const DashboardWidgetPlacement({
    required this.type,
    required this.config,
    required this.row,
    required this.column,
    required this.columnSpan,
  });
}

/// Robust 12-column grid placement engine enforcing the finite column contract.
class DashboardGridEngine {
  /// Computes rows packed to at most 12 columns per row without horizontal overflow.
  static List<List<DashboardWidgetPlacement>> computeGridRows(
    List<DashboardWidgetConfig> configs,
  ) {
    final List<List<DashboardWidgetPlacement>> rows = [];
    List<DashboardWidgetPlacement> currentRow = [];
    int currentCol = 0;
    int currentRowIdx = 0;

    for (final config in configs) {
      if (!config.visible) continue;
      final span = config.columns.clamp(1, 12);

      if (currentCol + span <= 12) {
        currentRow.add(
          DashboardWidgetPlacement(
            type: config.type,
            config: config,
            row: currentRowIdx,
            column: currentCol,
            columnSpan: span,
          ),
        );
        currentCol += span;
      } else {
        if (currentRow.isNotEmpty) {
          rows.add(currentRow);
          currentRowIdx++;
        }
        currentRow = [
          DashboardWidgetPlacement(
            type: config.type,
            config: config,
            row: currentRowIdx,
            column: 0,
            columnSpan: span,
          ),
        ];
        currentCol = span;
      }
    }
    if (currentRow.isNotEmpty) {
      rows.add(currentRow);
    }
    return rows;
  }

  /// Convenience method to compute flat placements for all visible widgets.
  static List<DashboardWidgetPlacement> computePlacements(
    List<DashboardWidgetConfig> configs,
  ) {
    final rows = computeGridRows(configs);
    return rows.expand((r) => r).toList();
  }

  /// Validates and packs a list of widget configs with sequential ordering.
  static List<DashboardWidgetConfig> pack12ColGrid(
    List<DashboardWidgetConfig> configs,
  ) {
    final result = <DashboardWidgetConfig>[];
    for (int i = 0; i < configs.length; i++) {
      result.add(configs[i].copyWith(order: i));
    }
    return result;
  }
}

/// Central registry of all dashboard widget metadata.
class DashboardWidgetRegistry {
  static Map<DashboardWidgetType, DashboardWidgetMeta> get registry => entries;

  static const Map<DashboardWidgetType, DashboardWidgetMeta> entries = {
    // =========================================================================
    // 1. SEARCH
    // =========================================================================
    DashboardWidgetType.globalSearch: DashboardWidgetMeta(
      title: 'Search ThreadStock',
      subtitle: 'Find products, SKUs, customers, sales and suppliers',
      category: DashboardWidgetCategory.search,
      defaultColumns: 8,
      size: DashboardWidgetSize.wide,
      icon: Icons.search_rounded,
      removable: true,
      metricBadge: 'Core',
    ),
    DashboardWidgetType.recentSearches: DashboardWidgetMeta(
      title: 'Recent Searches',
      subtitle: 'Recently searched terms and quick jump targets',
      category: DashboardWidgetCategory.search,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.history_rounded,
      removable: true,
    ),
    DashboardWidgetType.quickNavigation: DashboardWidgetMeta(
      title: 'Quick Navigation',
      subtitle: 'Instant shortcuts to modules, stock, and registers',
      category: DashboardWidgetCategory.search,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.explore_outlined,
      removable: true,
    ),

    // =========================================================================
    // 2. SALES
    // =========================================================================
    DashboardWidgetType.salesTrend: DashboardWidgetMeta(
      title: 'Sales Trend',
      subtitle: 'Revenue trajectory over 7D, 30D, and 90D periods',
      category: DashboardWidgetCategory.sales,
      defaultColumns: 8,
      size: DashboardWidgetSize.wide,
      icon: Icons.show_chart_rounded,
      removable: true,
      requiredPermission: 'sales.view',
      metricBadge: 'Realtime',
    ),
    DashboardWidgetType.netSales: DashboardWidgetMeta(
      title: "Today's Sales",
      subtitle: 'Total completed sales net of refunds and discounts',
      category: DashboardWidgetCategory.sales,
      defaultColumns: 3,
      size: DashboardWidgetSize.small,
      icon: Icons.monetization_on_outlined,
      removable: true,
      requiredPermission: 'sales.view',
    ),
    DashboardWidgetType.grossSales: DashboardWidgetMeta(
      title: 'Gross Sales',
      subtitle: 'Total retail transaction value before deductions',
      category: DashboardWidgetCategory.sales,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.payments_outlined,
      removable: true,
      requiredPermission: 'sales.view',
    ),
    DashboardWidgetType.salesReturns: DashboardWidgetMeta(
      title: 'Returns & Exchanges',
      subtitle: 'Completed returns and credited inventory',
      category: DashboardWidgetCategory.sales,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.assignment_return_outlined,
      removable: true,
      requiredPermission: 'sales.view',
    ),
    DashboardWidgetType.todaysOrders: DashboardWidgetMeta(
      title: "Today's Orders",
      subtitle: 'Order count, completed tickets, and active registers',
      category: DashboardWidgetCategory.sales,
      defaultColumns: 3,
      size: DashboardWidgetSize.small,
      icon: Icons.receipt_long_outlined,
      removable: true,
      requiredPermission: 'sales.view',
    ),
    DashboardWidgetType.averageOrderValue: DashboardWidgetMeta(
      title: 'Average Order Value (AOV)',
      subtitle: 'Mean basket size across completed sales today',
      category: DashboardWidgetCategory.sales,
      defaultColumns: 3,
      size: DashboardWidgetSize.small,
      icon: Icons.pie_chart_outline_rounded,
      removable: true,
      requiredPermission: 'sales.view',
    ),
    DashboardWidgetType.topProducts: DashboardWidgetMeta(
      title: 'Top Products',
      subtitle: 'Best selling catalog items by volume and revenue',
      category: DashboardWidgetCategory.sales,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.star_border_rounded,
      removable: true,
      requiredPermission: 'sales.view',
    ),
    DashboardWidgetType.topVariants: DashboardWidgetMeta(
      title: 'Top Variants',
      subtitle: 'Top moving size and color combinations',
      category: DashboardWidgetCategory.sales,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.style_outlined,
      removable: true,
      requiredPermission: 'sales.view',
    ),
    DashboardWidgetType.salesByLocation: DashboardWidgetMeta(
      title: 'Sales by Location',
      subtitle: 'Compare revenue across stores and warehouses',
      category: DashboardWidgetCategory.sales,
      defaultColumns: 6,
      size: DashboardWidgetSize.medium,
      icon: Icons.storefront_outlined,
      removable: true,
      requiredPermission: 'sales.view',
    ),
    DashboardWidgetType.salesByPaymentMethod: DashboardWidgetMeta(
      title: 'Sales by Payment Method',
      subtitle: 'Breakdown of cash, card, UPI, and split tenders',
      category: DashboardWidgetCategory.sales,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.credit_card_rounded,
      removable: true,
      requiredPermission: 'sales.view',
    ),
    DashboardWidgetType.salesByCategory: DashboardWidgetMeta(
      title: 'Sales by Category',
      subtitle: 'Revenue contribution per apparel category',
      category: DashboardWidgetCategory.sales,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.category_outlined,
      removable: true,
      requiredPermission: 'sales.view',
    ),

    // =========================================================================
    // 3. INVENTORY
    // =========================================================================
    DashboardWidgetType.totalStock: DashboardWidgetMeta(
      title: 'Total Stock',
      subtitle: 'Sellable physical items across all active locations',
      category: DashboardWidgetCategory.inventory,
      defaultColumns: 3,
      size: DashboardWidgetSize.small,
      icon: Icons.inventory_2_outlined,
      removable: true,
      requiredPermission: 'inventory.view',
    ),
    DashboardWidgetType.stockHealth: DashboardWidgetMeta(
      title: 'Stock Health',
      subtitle: 'In-stock, low-stock, and out-of-stock SKU health',
      category: DashboardWidgetCategory.inventory,
      defaultColumns: 5,
      size: DashboardWidgetSize.medium,
      icon: Icons.health_and_safety_outlined,
      removable: true,
      requiredPermission: 'inventory.view',
      metricBadge: 'Health',
    ),
    DashboardWidgetType.inventorySnapshot: DashboardWidgetMeta(
      title: 'Inventory Snapshot',
      subtitle: 'Total units, active styles, active SKUs, and locations',
      category: DashboardWidgetCategory.inventory,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.inventory_rounded,
      removable: true,
      requiredPermission: 'inventory.view',
    ),
    DashboardWidgetType.topCategories: DashboardWidgetMeta(
      title: 'Top Categories',
      subtitle: 'Product category distribution and unit footprint',
      category: DashboardWidgetCategory.inventory,
      defaultColumns: 3,
      size: DashboardWidgetSize.small,
      icon: Icons.pie_chart_outline_rounded,
      removable: true,
      requiredPermission: 'inventory.view',
    ),
    DashboardWidgetType.inventoryValue: DashboardWidgetMeta(
      title: 'Inventory Value',
      subtitle: 'Total retail valuation of currently tracked stock',
      category: DashboardWidgetCategory.inventory,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.account_balance_wallet_outlined,
      removable: true,
      requiredPermission: 'inventory.view',
    ),
    DashboardWidgetType.lowStock: DashboardWidgetMeta(
      title: 'Low-Stock SKUs',
      subtitle: 'Variants at or below configured restock thresholds',
      category: DashboardWidgetCategory.inventory,
      defaultColumns: 3,
      size: DashboardWidgetSize.small,
      icon: Icons.warning_amber_rounded,
      removable: true,
      requiredPermission: 'inventory.view',
    ),
    DashboardWidgetType.outOfStock: DashboardWidgetMeta(
      title: 'Out of Stock SKUs',
      subtitle: 'Active variants currently at zero units',
      category: DashboardWidgetCategory.inventory,
      defaultColumns: 3,
      size: DashboardWidgetSize.small,
      icon: Icons.block_rounded,
      removable: true,
      requiredPermission: 'inventory.view',
    ),
    DashboardWidgetType.deadStock: DashboardWidgetMeta(
      title: 'Dead Stock Alert',
      subtitle: 'SKUs with zero sales in the last 90 days',
      category: DashboardWidgetCategory.inventory,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.hourglass_empty_rounded,
      removable: true,
      requiredPermission: 'inventory.view',
      metricBadge: '90D Inactive',
    ),
    DashboardWidgetType.slowMovingStock: DashboardWidgetMeta(
      title: 'Slow-Moving Stock',
      subtitle: 'Items with low sell-through rate over 60 days',
      category: DashboardWidgetCategory.inventory,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.speed_rounded,
      removable: true,
      requiredPermission: 'inventory.view',
    ),
    DashboardWidgetType.topStockedProducts: DashboardWidgetMeta(
      title: 'Top Stocked Products',
      subtitle: 'Catalog items with highest warehouse holdings',
      category: DashboardWidgetCategory.inventory,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.layers_outlined,
      removable: true,
      requiredPermission: 'inventory.view',
    ),
    DashboardWidgetType.inventoryByLocation: DashboardWidgetMeta(
      title: 'Inventory by Location',
      subtitle: 'Stock counts allocated per store and warehouse',
      category: DashboardWidgetCategory.inventory,
      defaultColumns: 6,
      size: DashboardWidgetSize.medium,
      icon: Icons.warehouse_outlined,
      removable: true,
      requiredPermission: 'inventory.view',
    ),
    DashboardWidgetType.inventoryByCategory: DashboardWidgetMeta(
      title: 'Inventory by Category',
      subtitle: 'Unit share breakdown per apparel collection',
      category: DashboardWidgetCategory.inventory,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.category_rounded,
      removable: true,
      requiredPermission: 'inventory.view',
    ),
    DashboardWidgetType.recentStockMovements: DashboardWidgetMeta(
      title: 'Recent Stock Movements',
      subtitle: 'Latest inventory logs, receipts, and write-offs',
      category: DashboardWidgetCategory.inventory,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.sync_alt_rounded,
      removable: true,
      requiredPermission: 'inventory.view',
    ),

    // =========================================================================
    // 4. LOCATIONS
    // =========================================================================
    DashboardWidgetType.locationPerformance: DashboardWidgetMeta(
      title: 'Location Performance',
      subtitle: 'Sales volume and ticket throughput per store',
      category: DashboardWidgetCategory.locations,
      defaultColumns: 6,
      size: DashboardWidgetSize.medium,
      icon: Icons.store_mall_directory_outlined,
      removable: true,
    ),
    DashboardWidgetType.locationStock: DashboardWidgetMeta(
      title: 'Stock by Location',
      subtitle: 'Physical inventory units distributed across sites',
      category: DashboardWidgetCategory.locations,
      defaultColumns: 6,
      size: DashboardWidgetSize.medium,
      icon: Icons.location_on_outlined,
      removable: true,
    ),
    DashboardWidgetType.locationLowStock: DashboardWidgetMeta(
      title: 'Low Stock by Location',
      subtitle: 'Restock urgency breakdown per retail outlet',
      category: DashboardWidgetCategory.locations,
      defaultColumns: 6,
      size: DashboardWidgetSize.medium,
      icon: Icons.notification_important_outlined,
      removable: true,
    ),
    DashboardWidgetType.locationTransfers: DashboardWidgetMeta(
      title: 'Transfers by Location',
      subtitle: 'Inbound and outbound transfer activity per branch',
      category: DashboardWidgetCategory.locations,
      defaultColumns: 6,
      size: DashboardWidgetSize.medium,
      icon: Icons.local_shipping_outlined,
      removable: true,
      requiredPermission: 'transfers.view',
    ),
    DashboardWidgetType.locationInventoryValue: DashboardWidgetMeta(
      title: 'Location Inventory Value',
      subtitle: 'Retail stock capital held at each location',
      category: DashboardWidgetCategory.locations,
      defaultColumns: 6,
      size: DashboardWidgetSize.medium,
      icon: Icons.account_balance_outlined,
      removable: true,
    ),
    DashboardWidgetType.locationProfitability: DashboardWidgetMeta(
      title: 'Location Profitability',
      subtitle: 'Net sales, COGS, and gross margin per location',
      category: DashboardWidgetCategory.locations,
      defaultColumns: 6,
      size: DashboardWidgetSize.medium,
      icon: Icons.query_stats_rounded,
      removable: true,
      unavailableReason:
          'Requires historical COGS snapshots. Disabled until inventory cost tracking is enabled.',
    ),

    // =========================================================================
    // 5. TEAM
    // =========================================================================
    DashboardWidgetType.teamOverview: DashboardWidgetMeta(
      title: 'Team Overview',
      subtitle: 'Active staff members and assigned role distribution',
      category: DashboardWidgetCategory.team,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.badge_outlined,
      removable: true,
      requiredPermission: 'team.view',
    ),
    DashboardWidgetType.staffActivity: DashboardWidgetMeta(
      title: 'Staff Activity',
      subtitle: 'Latest logins, transactions, and session activity',
      category: DashboardWidgetCategory.team,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.person_pin_circle_outlined,
      removable: true,
      requiredPermission: 'team.view',
    ),
    DashboardWidgetType.salesByStaff: DashboardWidgetMeta(
      title: 'Sales by Staff',
      subtitle: 'Revenue generated per associate and register',
      category: DashboardWidgetCategory.team,
      defaultColumns: 6,
      size: DashboardWidgetSize.medium,
      icon: Icons.leaderboard_outlined,
      removable: true,
      requiredPermission: 'team.view',
    ),
    DashboardWidgetType.transactionsByStaff: DashboardWidgetMeta(
      title: 'Transactions by Staff',
      subtitle: 'Checkout count and efficiency per cashier',
      category: DashboardWidgetCategory.team,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.point_of_sale_rounded,
      removable: true,
      requiredPermission: 'team.view',
    ),
    DashboardWidgetType.recentTeamActivity: DashboardWidgetMeta(
      title: 'Recent Team Activity',
      subtitle: 'Audit log of updates, role changes, and joins',
      category: DashboardWidgetCategory.team,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.schedule_rounded,
      removable: true,
      requiredPermission: 'team.view',
    ),
    DashboardWidgetType.activeTeamMembers: DashboardWidgetMeta(
      title: 'Active Team Members',
      subtitle: 'Currently signed-in and active workspace accounts',
      category: DashboardWidgetCategory.team,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.groups_outlined,
      removable: true,
      requiredPermission: 'team.view',
    ),

    // =========================================================================
    // 6. CUSTOMERS
    // =========================================================================
    DashboardWidgetType.customersSnapshot: DashboardWidgetMeta(
      title: 'Customer Snapshot',
      subtitle: 'Recorded accounts, orders today, and spend footprint',
      category: DashboardWidgetCategory.customers,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.people_outline_rounded,
      removable: true,
      requiredPermission: 'customers.view',
    ),
    DashboardWidgetType.newCustomers: DashboardWidgetMeta(
      title: 'New Customers',
      subtitle: 'Newly registered customer profiles this week',
      category: DashboardWidgetCategory.customers,
      defaultColumns: 3,
      size: DashboardWidgetSize.small,
      icon: Icons.person_add_outlined,
      removable: true,
      requiredPermission: 'customers.view',
    ),
    DashboardWidgetType.repeatCustomers: DashboardWidgetMeta(
      title: 'Repeat Customers',
      subtitle: 'Shoppers with two or more completed sales',
      category: DashboardWidgetCategory.customers,
      defaultColumns: 3,
      size: DashboardWidgetSize.small,
      icon: Icons.repeat_rounded,
      removable: true,
      requiredPermission: 'customers.view',
    ),
    DashboardWidgetType.topCustomers: DashboardWidgetMeta(
      title: 'Top Customers',
      subtitle: 'Highest spend clients and VIP account status',
      category: DashboardWidgetCategory.customers,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.workspace_premium_outlined,
      removable: true,
      requiredPermission: 'customers.view',
    ),
    DashboardWidgetType.customerLifetimeValue: DashboardWidgetMeta(
      title: 'Customer Lifetime Value (LTV)',
      subtitle: 'Average cumulative revenue per active customer',
      category: DashboardWidgetCategory.customers,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.loyalty_outlined,
      removable: true,
      requiredPermission: 'customers.view',
    ),
    DashboardWidgetType.repeatPurchaseRate: DashboardWidgetMeta(
      title: 'Repeat Purchase Rate',
      subtitle: 'Percentage of clients returning for multiple orders',
      category: DashboardWidgetCategory.customers,
      defaultColumns: 3,
      size: DashboardWidgetSize.small,
      icon: Icons.published_with_changes_rounded,
      removable: true,
      requiredPermission: 'customers.view',
    ),
    DashboardWidgetType.recentCustomers: DashboardWidgetMeta(
      title: 'Recent Customers',
      subtitle: 'Profiles created or updated in recent transactions',
      category: DashboardWidgetCategory.customers,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.person_search_outlined,
      removable: true,
      requiredPermission: 'customers.view',
    ),

    // =========================================================================
    // 7. PURCHASING
    // =========================================================================
    DashboardWidgetType.purchasingSnapshot: DashboardWidgetMeta(
      title: 'Purchasing Snapshot',
      subtitle: 'Open purchase orders, incoming units, and suppliers',
      category: DashboardWidgetCategory.purchasing,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.shopping_bag_outlined,
      removable: true,
      requiredPermission: 'purchasing.view',
    ),
    DashboardWidgetType.openPurchaseOrders: DashboardWidgetMeta(
      title: 'Open Purchase Orders',
      subtitle: 'Procurement orders awaiting vendor fulfillment',
      category: DashboardWidgetCategory.purchasing,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.pending_actions_rounded,
      removable: true,
      requiredPermission: 'purchasing.view',
    ),
    DashboardWidgetType.incomingStock: DashboardWidgetMeta(
      title: 'Incoming Stock',
      subtitle: 'Total expected units from dispatched purchase orders',
      category: DashboardWidgetCategory.purchasing,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.move_to_inbox_rounded,
      removable: true,
      requiredPermission: 'purchasing.view',
    ),
    DashboardWidgetType.overduePurchaseOrders: DashboardWidgetMeta(
      title: 'Overdue Purchase Orders',
      subtitle: 'POs past expected delivery date requiring followup',
      category: DashboardWidgetCategory.purchasing,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.event_busy_rounded,
      removable: true,
      requiredPermission: 'purchasing.view',
    ),
    DashboardWidgetType.recentPurchases: DashboardWidgetMeta(
      title: 'Recent Purchases',
      subtitle: 'Completed vendor orders and inbound receipts',
      category: DashboardWidgetCategory.purchasing,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.receipt_outlined,
      removable: true,
      requiredPermission: 'purchasing.view',
    ),
    DashboardWidgetType.supplierPerformance: DashboardWidgetMeta(
      title: 'Supplier Performance',
      subtitle: 'Fulfillment lead times and completion rates',
      category: DashboardWidgetCategory.purchasing,
      defaultColumns: 6,
      size: DashboardWidgetSize.medium,
      icon: Icons.bar_chart_rounded,
      removable: true,
      requiredPermission: 'purchasing.view',
    ),
    DashboardWidgetType.topSuppliers: DashboardWidgetMeta(
      title: 'Top Suppliers',
      subtitle: 'Key vendor partners by order count and units received',
      category: DashboardWidgetCategory.purchasing,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.handshake_outlined,
      removable: true,
      requiredPermission: 'purchasing.view',
    ),

    // =========================================================================
    // 8. OPERATIONS
    // =========================================================================
    DashboardWidgetType.quickActions: DashboardWidgetMeta(
      title: 'Quick Actions',
      subtitle: 'New sale, add product, adjust stock, create PO',
      category: DashboardWidgetCategory.operations,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.bolt_rounded,
      removable: true,
      metricBadge: 'Core',
    ),
    DashboardWidgetType.kpiSummary: DashboardWidgetMeta(
      title: 'Key Performance Indicators',
      subtitle: "Today's sales, total stock, low-stock, pending transfers",
      category: DashboardWidgetCategory.operations,
      defaultColumns: 12,
      size: DashboardWidgetSize.full,
      icon: Icons.grid_view_rounded,
      removable: false,
      metricBadge: 'Core',
    ),
    DashboardWidgetType.recentActivity: DashboardWidgetMeta(
      title: 'Recent Activity',
      subtitle: 'Real sales, stock adjustments, and product events',
      category: DashboardWidgetCategory.operations,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.history_rounded,
      removable: true,
      metricBadge: 'Live',
    ),
    DashboardWidgetType.pendingTransfers: DashboardWidgetMeta(
      title: 'Pending Transfers',
      subtitle: 'Stock transfers awaiting dispatch or receipt',
      category: DashboardWidgetCategory.operations,
      defaultColumns: 3,
      size: DashboardWidgetSize.small,
      icon: Icons.local_shipping_outlined,
      removable: true,
      requiredPermission: 'transfers.view',
    ),
    DashboardWidgetType.transfersInTransit: DashboardWidgetMeta(
      title: 'Transfers In Transit',
      subtitle: 'Inventory currently moving between locations',
      category: DashboardWidgetCategory.operations,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.commute_outlined,
      removable: true,
      requiredPermission: 'transfers.view',
    ),
    DashboardWidgetType.recentTransfers: DashboardWidgetMeta(
      title: 'Recent Transfers',
      subtitle: 'Completed multi-location stock movements',
      category: DashboardWidgetCategory.operations,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.swap_calls_rounded,
      removable: true,
      requiredPermission: 'transfers.view',
    ),
    DashboardWidgetType.stockAdjustments: DashboardWidgetMeta(
      title: 'Stock Adjustments',
      subtitle: 'Recent cycle-count adjustments and corrections',
      category: DashboardWidgetCategory.operations,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.tune_rounded,
      removable: true,
      requiredPermission: 'inventory.manage',
    ),
    DashboardWidgetType.recentReturns: DashboardWidgetMeta(
      title: 'Recent Returns',
      subtitle: 'Returned sales items restocked into inventory',
      category: DashboardWidgetCategory.operations,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.undo_rounded,
      removable: true,
      requiredPermission: 'sales.view',
    ),
    DashboardWidgetType.stockCounts: DashboardWidgetMeta(
      title: 'Stock Counts',
      subtitle: 'Physical store audit sessions and discrepancies',
      category: DashboardWidgetCategory.operations,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.checklist_rounded,
      removable: true,
      requiredPermission: 'inventory.manage',
    ),
    DashboardWidgetType.damagedStock: DashboardWidgetMeta(
      title: 'Damaged & Defective Stock',
      subtitle: 'Written-off items removed from sellable availability',
      category: DashboardWidgetCategory.operations,
      defaultColumns: 3,
      size: DashboardWidgetSize.small,
      icon: Icons.broken_image_outlined,
      removable: true,
      requiredPermission: 'inventory.manage',
    ),

    // =========================================================================
    // 9. PERFORMANCE
    // =========================================================================
    DashboardWidgetType.performanceNetSales: DashboardWidgetMeta(
      title: 'Net Revenue',
      subtitle: 'Total net earnings across active registers',
      category: DashboardWidgetCategory.performance,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.trending_up_rounded,
      removable: true,
      requiredPermission: 'sales.view',
    ),
    DashboardWidgetType.grossProfit: DashboardWidgetMeta(
      title: 'Gross Profit',
      subtitle: 'Net sales minus cost of goods sold',
      category: DashboardWidgetCategory.performance,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.account_balance_wallet_rounded,
      removable: true,
      requiredPermission: 'sales.view',
      unavailableReason:
          'Requires historical COGS snapshots. Disabled until cost tracking is enabled.',
    ),
    DashboardWidgetType.grossMargin: DashboardWidgetMeta(
      title: 'Gross Margin %',
      subtitle: 'Gross profit percentage over total sales volume',
      category: DashboardWidgetCategory.performance,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.percent_rounded,
      removable: true,
      requiredPermission: 'sales.view',
      unavailableReason:
          'Requires historical COGS snapshots. Disabled until cost tracking is enabled.',
    ),
    DashboardWidgetType.returnsValue: DashboardWidgetMeta(
      title: 'Returns Value',
      subtitle: 'Total refunded currency across return orders',
      category: DashboardWidgetCategory.performance,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.money_off_rounded,
      removable: true,
      requiredPermission: 'sales.view',
    ),
    DashboardWidgetType.performanceInventoryValue: DashboardWidgetMeta(
      title: 'Total Stock Capital',
      subtitle: 'Aggregate monetary valuation of on-hand inventory',
      category: DashboardWidgetCategory.performance,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.savings_outlined,
      removable: true,
      requiredPermission: 'inventory.view',
    ),
    DashboardWidgetType.revenueByLocation: DashboardWidgetMeta(
      title: 'Revenue by Location',
      subtitle: 'Net financial throughput across distinct stores',
      category: DashboardWidgetCategory.performance,
      defaultColumns: 6,
      size: DashboardWidgetSize.medium,
      icon: Icons.location_city_rounded,
      removable: true,
      requiredPermission: 'sales.view',
    ),
    DashboardWidgetType.profitByLocation: DashboardWidgetMeta(
      title: 'Profit by Location',
      subtitle: 'Location gross margin and bottom line results',
      category: DashboardWidgetCategory.performance,
      defaultColumns: 6,
      size: DashboardWidgetSize.medium,
      icon: Icons.assessment_outlined,
      removable: true,
      requiredPermission: 'sales.view',
      unavailableReason:
          'Requires historical COGS snapshots. Disabled until cost tracking is enabled.',
    ),

    // =========================================================================
    // 10. AI / INTELLIGENCE
    // =========================================================================
    DashboardWidgetType.aiInsight: DashboardWidgetMeta(
      title: 'ThreadStock AI',
      subtitle: 'Intelligent inventory and operational suggestions',
      category: DashboardWidgetCategory.ai,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.auto_awesome_rounded,
      removable: true,
      requiredPermission: 'insights.view',
      metricBadge: 'AI Assistant',
    ),
    DashboardWidgetType.aiOperationalInsight: DashboardWidgetMeta(
      title: 'AI Operational Insight',
      subtitle: 'Real-time retail health observations and suggestions',
      category: DashboardWidgetCategory.ai,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.psychology_outlined,
      removable: true,
      requiredPermission: 'insights.view',
    ),
    DashboardWidgetType.restockRecommendations: DashboardWidgetMeta(
      title: 'Restock Recommendations',
      subtitle: 'AI suggested purchase orders based on sales velocity',
      category: DashboardWidgetCategory.ai,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.recommend_rounded,
      removable: true,
      requiredPermission: 'insights.view',
    ),
    DashboardWidgetType.deadStockAlert: DashboardWidgetMeta(
      title: 'Dead Stock Clearance',
      subtitle: 'Discount and bundle recommendations for idle items',
      category: DashboardWidgetCategory.ai,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.notification_important_rounded,
      removable: true,
      requiredPermission: 'insights.view',
    ),
    DashboardWidgetType.salesOpportunity: DashboardWidgetMeta(
      title: 'Sales Opportunities',
      subtitle: 'Fast moving styles trending towards early stockout',
      category: DashboardWidgetCategory.ai,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.trending_up_rounded,
      removable: true,
      requiredPermission: 'insights.view',
    ),
    DashboardWidgetType.inventoryAnomalies: DashboardWidgetMeta(
      title: 'Inventory Anomalies',
      subtitle: 'Discrepancy and shrinkage pattern detection',
      category: DashboardWidgetCategory.ai,
      defaultColumns: 4,
      size: DashboardWidgetSize.medium,
      icon: Icons.troubleshoot_rounded,
      removable: true,
      requiredPermission: 'insights.view',
    ),
  };

  static DashboardWidgetMeta getMeta(DashboardWidgetType type) =>
      entries[type]!;

  /// The exact default ThreadStock layout requested in the specification:
  /// ROW 1: Global Search (8), Quick Actions (4)
  /// Canonical ThreadStock Default Overview Dashboard Layout:
  /// ROW 1: Search ThreadStock (8), Quick Actions (4)
  /// ROW 2: Today's Sales (3), Total Stock (3), Low-Stock SKUs (3), Pending Transfers (3)
  /// ROW 3: Sales Trend (8), Recent Activity (4)
  /// ROW 4: Stock Health (5), Inventory Snapshot (4), Top Categories (3)
  /// ROW 5: Customer Snapshot (4), Purchasing Snapshot (4), ThreadStock AI (4)
  static List<DashboardWidgetConfig> get defaultLayout => [
    const DashboardWidgetConfig(
      type: DashboardWidgetType.globalSearch,
      order: 0,
      columns: 8,
    ),
    const DashboardWidgetConfig(
      type: DashboardWidgetType.quickActions,
      order: 1,
      columns: 4,
    ),
    const DashboardWidgetConfig(
      type: DashboardWidgetType.netSales,
      order: 2,
      columns: 3,
    ),
    const DashboardWidgetConfig(
      type: DashboardWidgetType.totalStock,
      order: 3,
      columns: 3,
    ),
    const DashboardWidgetConfig(
      type: DashboardWidgetType.lowStock,
      order: 4,
      columns: 3,
    ),
    const DashboardWidgetConfig(
      type: DashboardWidgetType.pendingTransfers,
      order: 5,
      columns: 3,
    ),
    const DashboardWidgetConfig(
      type: DashboardWidgetType.salesTrend,
      order: 6,
      columns: 8,
    ),
    const DashboardWidgetConfig(
      type: DashboardWidgetType.recentActivity,
      order: 7,
      columns: 4,
    ),
    const DashboardWidgetConfig(
      type: DashboardWidgetType.stockHealth,
      order: 8,
      columns: 5,
    ),
    const DashboardWidgetConfig(
      type: DashboardWidgetType.inventorySnapshot,
      order: 9,
      columns: 4,
    ),
    const DashboardWidgetConfig(
      type: DashboardWidgetType.topCategories,
      order: 10,
      columns: 3,
    ),
    const DashboardWidgetConfig(
      type: DashboardWidgetType.customersSnapshot,
      order: 11,
      columns: 4,
    ),
    const DashboardWidgetConfig(
      type: DashboardWidgetType.purchasingSnapshot,
      order: 12,
      columns: 4,
    ),
    const DashboardWidgetConfig(
      type: DashboardWidgetType.aiInsight,
      order: 13,
      columns: 4,
    ),
  ];
}
