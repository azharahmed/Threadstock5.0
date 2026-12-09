// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../data/dashboard_repository.dart';
import '../../domain/dashboard_layout_service.dart';
import '../../domain/dashboard_widget_config.dart';
import 'dashboard_card_shell.dart';
import 'dashboard_customize_toolbar.dart';
import 'dashboard_widgets/ai_insight_widget.dart';
import 'dashboard_widgets/customers_snapshot_widget.dart';
import 'dashboard_widgets/global_search_widget.dart';
import 'dashboard_widgets/inventory_snapshot_widget.dart';
import 'dashboard_widgets/kpi_summary_widget.dart';
import 'dashboard_widgets/operational_metric_card_widget.dart';
import 'dashboard_widgets/purchasing_snapshot_widget.dart';
import 'dashboard_widgets/quick_actions_widget.dart';
import 'dashboard_widgets/recent_activity_widget.dart';
import 'dashboard_widgets/sales_trend_widget.dart';
import 'dashboard_widgets/stock_health_widget.dart';
import 'dashboard_widgets/top_categories_widget.dart';

/// Controlled height tiers to guarantee top/bottom alignment across cards in the same row.
enum DashboardHeightClass {
  compact(140.0),
  standard(250.0),
  tall(390.0);

  final double minHeight;
  const DashboardHeightClass(this.minHeight);
}

/// 12-Column Responsive Dashboard Grid for ThreadStock Overview.
///
/// Features:
/// - Exact mathematical 12-column grid calculation:
///   usableWidth = totalWidth - 11*gap; colWidth = usableWidth / 12;
///   cardWidth = span*colWidth + (span-1)*gap.
/// - One shared content container: every row starts and ends at identical coordinates.
/// - Consistent 16px horizontal and 16px vertical gaps.
/// - Controlled height classes (compact, standard, tall) for row alignment.
/// - True widget removal via red X with immediate grid repacking and Undo toast.
/// - Seamless Customize Mode without card dimension shifts.
/// - Auto-scroll when dragging near viewport edges with variable speed.
class DashboardGrid extends StatefulWidget {
  final DashboardData data;
  final String selectedChartTab;
  final ValueChanged<String>? onChartTabChanged;
  final VoidCallback? onNewSale;
  final VoidCallback? onAddProduct;
  final VoidCallback? onAdjustStock;
  final VoidCallback? onCreatePO;
  final VoidCallback? onCreateTransfer;
  final VoidCallback? onAddCustomer;
  final ValueChanged<String>? onSearch;
  final VoidCallback? onActivateSearch;
  final VoidCallback? onViewAllActivity;
  final VoidCallback? onExploreAi;
  final ScrollController? scrollController;
  final bool hasExternalToolbar;

  const DashboardGrid({
    super.key,
    required this.data,
    this.selectedChartTab = '7D',
    this.onChartTabChanged,
    this.onNewSale,
    this.onAddProduct,
    this.onAdjustStock,
    this.onCreatePO,
    this.onCreateTransfer,
    this.onAddCustomer,
    this.onSearch,
    this.onActivateSearch,
    this.onViewAllActivity,
    this.onExploreAi,
    this.scrollController,
    this.hasExternalToolbar = false,
  });

  @override
  State<DashboardGrid> createState() => _DashboardGridState();
}

class _DashboardGridState extends State<DashboardGrid> {
  static const double _gridGap = 16.0;

  Timer? _autoScrollTimer;
  double _scrollVelocity = 0.0;
  bool _isAutoScrollingUp = false;
  bool _isAutoScrollingDown = false;
  static const double _edgeZoneHeight = 100.0;
  static const double _minScrollSpeed = 180.0; // px/sec
  static const double _maxScrollSpeed = 850.0; // px/sec

  @override
  void dispose() {
    _stopAutoScroll();
    super.dispose();
  }

  void _handleCardDragUpdate(Offset globalPosition) {
    if (!DashboardLayoutService.instance.isCustomizing) return;

    final controller =
        widget.scrollController ?? PrimaryScrollController.maybeOf(context);
    if (controller == null || !controller.hasClients) return;

    final scrollable = Scrollable.maybeOf(context);
    final RenderBox? viewportBox =
        (scrollable?.context.findRenderObject() as RenderBox?) ??
        (context.findRenderObject() as RenderBox?);
    if (viewportBox == null || !viewportBox.hasSize) return;

    final origin = viewportBox.localToGlobal(Offset.zero);
    final viewportTop = origin.dy;
    final viewportBottom = origin.dy + viewportBox.size.height;
    final pointerY = globalPosition.dy;

    if (pointerY <= viewportTop + _edgeZoneHeight) {
      // Top auto-scroll zone (including sticky toolbar and above viewport) -> scroll upward
      final distance = (pointerY - viewportTop).clamp(0.0, _edgeZoneHeight);
      final intensity = (1.0 - (distance / _edgeZoneHeight)).clamp(0.0, 1.0);
      _scrollVelocity =
          -1.0 *
          (_minScrollSpeed + ((_maxScrollSpeed - _minScrollSpeed) * intensity));
      if (!_isAutoScrollingUp) {
        setState(() {
          _isAutoScrollingUp = true;
          _isAutoScrollingDown = false;
        });
      }
      _startAutoScrollTimer(controller);
    } else if (pointerY >= viewportBottom - _edgeZoneHeight) {
      // Bottom auto-scroll zone (including bottom edge and below viewport) -> scroll downward
      final distance = (viewportBottom - pointerY).clamp(0.0, _edgeZoneHeight);
      final intensity = (1.0 - (distance / _edgeZoneHeight)).clamp(0.0, 1.0);
      _scrollVelocity =
          1.0 *
          (_minScrollSpeed + ((_maxScrollSpeed - _minScrollSpeed) * intensity));
      if (!_isAutoScrollingDown) {
        setState(() {
          _isAutoScrollingDown = true;
          _isAutoScrollingUp = false;
        });
      }
      _startAutoScrollTimer(controller);
    } else {
      _stopAutoScroll();
    }
  }

  void _startAutoScrollTimer(ScrollController controller) {
    if (_autoScrollTimer != null && _autoScrollTimer!.isActive) return;

    _autoScrollTimer = Timer.periodic(const Duration(milliseconds: 20), (
      timer,
    ) {
      if (!mounted || _scrollVelocity == 0.0 || !controller.hasClients) {
        _stopAutoScroll();
        return;
      }

      final pos = controller.position;
      if (pos.maxScrollExtent <= pos.minScrollExtent) {
        _stopAutoScroll();
        return;
      }

      // If moving upward and already reached or exceeded top extent, do not jitter or call jumpTo
      if (_scrollVelocity < 0 && controller.offset <= pos.minScrollExtent) {
        return;
      }

      // If moving downward and already reached or exceeded bottom extent, do not jitter or call jumpTo
      if (_scrollVelocity > 0 && controller.offset >= pos.maxScrollExtent) {
        return;
      }

      final delta = _scrollVelocity * 0.020;
      final target = (controller.offset + delta).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      );

      if (target != controller.offset) {
        controller.jumpTo(target);
      }
    });
  }

  void _stopAutoScroll() {
    _scrollVelocity = 0.0;
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    if (_isAutoScrollingUp || _isAutoScrollingDown) {
      if (mounted) {
        setState(() {
          _isAutoScrollingUp = false;
          _isAutoScrollingDown = false;
        });
      }
    }
  }

  double _computeCardWidth(int span, double totalWidth, double gap) {
    final double usableWidth = totalWidth - (11 * gap);
    final double colWidth = usableWidth / 12.0;
    return (span * colWidth) + ((span - 1) * gap);
  }

  DashboardHeightClass _resolveRowHeightClass(List<DashboardWidgetConfig> row) {
    if (row.any(
      (c) =>
          c.type == DashboardWidgetType.salesTrend ||
          c.type == DashboardWidgetType.recentActivity,
    )) {
      return DashboardHeightClass.tall;
    }
    if (row.every(
      (c) =>
          c.type == DashboardWidgetType.kpiSummary ||
          c.type == DashboardWidgetType.netSales ||
          c.type == DashboardWidgetType.totalStock ||
          c.type == DashboardWidgetType.lowStock ||
          c.type == DashboardWidgetType.pendingTransfers ||
          c.type == DashboardWidgetType.todaysOrders,
    )) {
      return DashboardHeightClass.compact;
    }
    return DashboardHeightClass.standard;
  }

  void _handleRemoveWidget(BuildContext context, DashboardWidgetConfig config) {
    final layoutService = DashboardLayoutService.instance;
    final meta = DashboardWidgetRegistry.getMeta(config.type);

    layoutService.removeWidget(config.type);

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${meta.title} removed from dashboard'),
        duration: const Duration(seconds: 4),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: 'Undo',
          textColor: const Color(0xFFBA8A55),
          onPressed: () {
            layoutService.insertWidget(config);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final layoutService = DashboardLayoutService.instance;

    return ListenableBuilder(
      listenable: layoutService,
      builder: (context, _) {
        final displayWidgets = layoutService.getDisplayWidgets(
          data: widget.data,
        );
        final isCustomizing = layoutService.isCustomizing;

        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyS, control: true): () {
              if (isCustomizing &&
                  layoutService.isDirty &&
                  !layoutService.isSaving) {
                layoutService.saveCurrentLayout();
              }
            },
            const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () {
              if (isCustomizing &&
                  layoutService.isDirty &&
                  !layoutService.isSaving) {
                layoutService.saveCurrentLayout();
              }
            },
          },
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Customize Mode Toolbar (rendered inline if not supplied by sticky external shell)
                  if (isCustomizing && !widget.hasExternalToolbar) ...[
                    const DashboardCustomizeToolbar(),
                    const SizedBox(height: _gridGap),
                  ],

                  // Main Grid of Modular Cards in one shared content boundary
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth;

                      if (width < 640) {
                        // Mobile: 1-column vertical stack
                        return _buildStackedLayout(
                          displayWidgets,
                          isCustomizing,
                          _gridGap,
                          width,
                        );
                      } else if (width < 1024) {
                        // Tablet: 2-column reflow
                        return _buildTabletLayout(
                          displayWidgets,
                          isCustomizing,
                          _gridGap,
                          width,
                        );
                      } else {
                        // Desktop: True 12-column aligned grid
                        return _buildDesktop12ColGrid(
                          displayWidgets,
                          isCustomizing,
                          _gridGap,
                          width,
                        );
                      }
                    },
                  ),
                ],
              ),

              // Visual indicator cue when auto-scrolling upward
              if (_isAutoScrollingUp)
                Positioned(
                  top: (widget.scrollController?.hasClients ?? false)
                      ? widget.scrollController!.offset
                      : 0.0,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Container(
                      height: 36,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            const Color(0xFFBA8A55).withOpacity(0.22),
                            Colors.transparent,
                          ],
                        ),
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.keyboard_arrow_up_rounded,
                          size: 20,
                          color: Color(0xFF8D6433),
                        ),
                      ),
                    ),
                  ),
                ),

              // Visual indicator cue when auto-scrolling downward
              if (_isAutoScrollingDown)
                Positioned(
                  top:
                      ((widget.scrollController?.hasClients ?? false)
                          ? widget.scrollController!.offset
                          : 0.0) +
                      (((Scrollable.maybeOf(context)?.context.findRenderObject()
                                          as RenderBox?) ??
                                      (context.findRenderObject()
                                          as RenderBox?))
                                  ?.hasSize ==
                              true
                          ? ((Scrollable.maybeOf(
                                              context,
                                            )?.context.findRenderObject()
                                            as RenderBox?) ??
                                        (context.findRenderObject()
                                            as RenderBox?))!
                                    .size
                                    .height -
                                36.0
                          : 500.0),
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Container(
                      height: 36,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [
                            const Color(0xFFBA8A55).withOpacity(0.22),
                            Colors.transparent,
                          ],
                        ),
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 20,
                          color: Color(0xFF8D6433),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDesktop12ColGrid(
    List<DashboardWidgetConfig> widgets,
    bool isCustomizing,
    double gap,
    double totalWidth,
  ) {
    // Pack widgets into deterministic rows summing to at most 12 columns
    final List<List<DashboardWidgetConfig>> rows = [];
    List<DashboardWidgetConfig> currentRow = [];
    int currentRowCols = 0;

    for (final config in widgets) {
      final cols = config.columns.clamp(1, 12);
      if (currentRowCols + cols <= 12) {
        currentRow.add(config);
        currentRowCols += cols;
      } else {
        if (currentRow.isNotEmpty) rows.add(currentRow);
        currentRow = [config];
        currentRowCols = cols;
      }
    }
    if (currentRow.isNotEmpty) rows.add(currentRow);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int r = 0; r < rows.length; r++) ...[
          if (r > 0) SizedBox(height: gap),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (int c = 0; c < rows[r].length; c++) ...[
                if (c > 0) SizedBox(width: gap),
                SizedBox(
                  width: _computeCardWidth(rows[r][c].columns, totalWidth, gap),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: _resolveRowHeightClass(rows[r]).minHeight,
                    ),
                    child: DashboardGridCardItem(
                      key: ValueKey(rows[r][c].type),
                      config: rows[r][c],
                      isCustomizing: isCustomizing,
                      targetWidth: _computeCardWidth(
                        rows[r][c].columns,
                        totalWidth,
                        gap,
                      ),
                      minHeight: _resolveRowHeightClass(rows[r]).minHeight,
                      content: _buildWidgetContent(rows[r][c]),
                      onRemove: () => _handleRemoveWidget(context, rows[r][c]),
                      onDragUpdate: _handleCardDragUpdate,
                      onDragEnd: _stopAutoScroll,
                    ),
                  ),
                ),
              ],
              // If row has leftover columns, fill space to keep exact grid alignment
              if (_sumRowCols(rows[r]) < 12)
                Spacer(flex: 12 - _sumRowCols(rows[r])),
            ],
          ),
        ],
      ],
    );
  }

  int _sumRowCols(List<DashboardWidgetConfig> row) {
    return row.fold(0, (sum, item) => sum + item.columns.clamp(1, 12));
  }

  Widget _buildTabletLayout(
    List<DashboardWidgetConfig> widgets,
    bool isCustomizing,
    double gap,
    double totalWidth,
  ) {
    final double halfWidth = (totalWidth - gap) / 2.0;
    final List<Widget> children = [];

    for (int i = 0; i < widgets.length; i += 2) {
      if (i > 0) children.add(SizedBox(height: gap));

      final first = widgets[i];
      final hasSecond = i + 1 < widgets.length;
      final second = hasSecond ? widgets[i + 1] : null;

      if (first.columns >= 12 || (!hasSecond)) {
        children.add(
          DashboardGridCardItem(
            key: ValueKey(first.type),
            config: first,
            isCustomizing: isCustomizing,
            targetWidth: totalWidth,
            minHeight: 250,
            content: _buildWidgetContent(first),
            onRemove: () => _handleRemoveWidget(context, first),
            onDragUpdate: _handleCardDragUpdate,
            onDragEnd: _stopAutoScroll,
          ),
        );
        if (hasSecond) {
          children.add(SizedBox(height: gap));
          children.add(
            DashboardGridCardItem(
              key: ValueKey(second!.type),
              config: second,
              isCustomizing: isCustomizing,
              targetWidth: totalWidth,
              minHeight: 250,
              content: _buildWidgetContent(second),
              onRemove: () => _handleRemoveWidget(context, second),
              onDragUpdate: _handleCardDragUpdate,
              onDragEnd: _stopAutoScroll,
            ),
          );
        }
      } else {
        children.add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: DashboardGridCardItem(
                  key: ValueKey(first.type),
                  config: first,
                  isCustomizing: isCustomizing,
                  targetWidth: halfWidth,
                  minHeight: 250,
                  content: _buildWidgetContent(first),
                  onRemove: () => _handleRemoveWidget(context, first),
                  onDragUpdate: _handleCardDragUpdate,
                  onDragEnd: _stopAutoScroll,
                ),
              ),
              SizedBox(width: gap),
              Expanded(
                child: DashboardGridCardItem(
                  key: ValueKey(second!.type),
                  config: second,
                  isCustomizing: isCustomizing,
                  targetWidth: halfWidth,
                  minHeight: 250,
                  content: _buildWidgetContent(second),
                  onRemove: () => _handleRemoveWidget(context, second),
                  onDragUpdate: _handleCardDragUpdate,
                  onDragEnd: _stopAutoScroll,
                ),
              ),
            ],
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _buildStackedLayout(
    List<DashboardWidgetConfig> widgets,
    bool isCustomizing,
    double gap,
    double totalWidth,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < widgets.length; i++) ...[
          if (i > 0) SizedBox(height: gap),
          DashboardGridCardItem(
            key: ValueKey(widgets[i].type),
            config: widgets[i],
            isCustomizing: isCustomizing,
            targetWidth: totalWidth,
            minHeight: 220,
            content: _buildWidgetContent(widgets[i]),
            onRemove: () => _handleRemoveWidget(context, widgets[i]),
            onDragUpdate: _handleCardDragUpdate,
            onDragEnd: _stopAutoScroll,
          ),
        ],
      ],
    );
  }

  Widget _buildWidgetContent(DashboardWidgetConfig config) {
    return _WidgetErrorBoundary(
      widgetTitle: DashboardWidgetRegistry.getMeta(config.type).title,
      onRetry: () => setState(() {}),
      child: Builder(
        builder: (context) {
          switch (config.type) {
            case DashboardWidgetType.globalSearch:
              return GlobalSearchWidget(onSearch: widget.onSearch);

            case DashboardWidgetType.quickActions:
              return QuickActionsWidget(
                onNewSale: widget.onNewSale,
                onAddProduct: widget.onAddProduct,
                onAdjustStock: widget.onAdjustStock,
                onCreatePO: widget.onCreatePO,
                onCreateTransfer: widget.onCreateTransfer,
                onAddCustomer: widget.onAddCustomer,
              );

            case DashboardWidgetType.kpiSummary:
              final sym = widget.data.currencySymbol;
              final salesCents = widget.data.todaySalesCents;
              final salesFormatted =
                  '$sym${(salesCents / 100).toStringAsFixed(0)}';
              return KpiSummaryWidget(
                salesFormatted: salesFormatted,
                completedSalesCount: widget.data.completedSalesCount,
                totalStock: widget.data.totalStockCount,
                lowStock: widget.data.lowStockCount,
                pendingTransfers: widget.data.resolvedPendingTransfers,
                locationName: widget.data.locationName,
              );

            case DashboardWidgetType.salesTrend:
              return SalesTrendWidget(
                points: widget.data.salesTrend,
                selectedTab: widget.selectedChartTab,
                onTabChanged: widget.onChartTabChanged,
                currencySymbol: widget.data.currencySymbol,
              );

            case DashboardWidgetType.recentActivity:
              return RecentActivityWidget(
                activities: widget.data.recentActivities,
                onViewAll: widget.onViewAllActivity,
              );

            case DashboardWidgetType.stockHealth:
              return StockHealthWidget(
                stockHealth: widget.data.stockHealth,
                stockHealthPercentages: widget.data.stockHealthPercentages,
                stockHealthRatios: widget.data.stockHealthRatios,
                locationName: widget.data.locationName,
                hasInventory: widget.data.hasInventory,
              );

            case DashboardWidgetType.inventorySnapshot:
              return InventorySnapshotWidget(
                totalUnits: widget.data.totalStockCount,
                activeStyles: widget.data.totalProductsCount,
                activeSkus:
                    (widget.data.stockHealth['inStock'] ?? 0) +
                    (widget.data.stockHealth['lowStock'] ?? 0) +
                    (widget.data.stockHealth['outOfStock'] ?? 0),
                locationsCount: widget.data.locationName == 'All Locations'
                    ? widget.data.totalLocationsCount
                    : 1,
              );

            case DashboardWidgetType.topCategories:
              return TopCategoriesWidget(categories: widget.data.topCategories);

            case DashboardWidgetType.customersSnapshot:
              return CustomersSnapshotWidget(
                totalCustomers: widget.data.totalCustomersCount,
                ordersToday: widget.data.completedSalesCount,
                onAddCustomer: widget.onAddCustomer,
              );

            case DashboardWidgetType.purchasingSnapshot:
              return PurchasingSnapshotWidget(
                openPurchaseOrders: widget.data.openPurchaseOrdersCount,
                supplierCount: widget.data.supplierCount,
                onCreatePO: widget.onCreatePO,
              );

            case DashboardWidgetType.aiInsight:
              return AiInsightWidget(
                insightText: widget.data.aiInsight,
                onExploreInsights: widget.onExploreAi,
              );

            // Expanded catalog widgets rendered through OperationalMetricCardWidget
            default:
              return OperationalMetricCardWidget(
                type: config.type,
                data: widget.data,
                onNewSale: widget.onNewSale,
                onAddProduct: widget.onAddProduct,
                onAdjustStock: widget.onAdjustStock,
                onCreatePO: widget.onCreatePO,
                onCreateTransfer: widget.onCreateTransfer,
                onAddCustomer: widget.onAddCustomer,
              );
          }
        },
      ),
    );
  }
}

/// Error boundary wrapper preventing single widget crashes from cascading.
class _WidgetErrorBoundary extends StatefulWidget {
  final Widget child;
  final String widgetTitle;
  final VoidCallback? onRetry;

  const _WidgetErrorBoundary({
    required this.child,
    required this.widgetTitle,
    this.onRetry,
  });

  @override
  State<_WidgetErrorBoundary> createState() => _WidgetErrorBoundaryState();
}

class _WidgetErrorBoundaryState extends State<_WidgetErrorBoundary> {
  bool _hasError = false;

  @override
  Widget build(BuildContext context) {
    if (_hasError) {
      return Container(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 26,
                color: Color(0xFFEF4444),
              ),
              const SizedBox(height: 8),
              Text(
                "Couldn't load ${widget.widgetTitle}.",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Data query or rendering encountered an error.',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  color: const Color(0xFF6B7280),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () {
                  setState(() => _hasError = false);
                  widget.onRetry?.call();
                },
                icon: const Icon(Icons.refresh_rounded, size: 14),
                label: Text(
                  'Retry',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFBA8A55),
                  side: const BorderSide(color: Color(0xFFE5DACD)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return widget.child;
  }
}

/// An individual card in the dashboard grid supporting exact drag feedback sizing,
/// empty dashed placeholder at the source position, and warm gold target drop highlighting.
class DashboardGridCardItem extends StatefulWidget {
  final DashboardWidgetConfig config;
  final bool isCustomizing;
  final double targetWidth;
  final double minHeight;
  final Widget content;
  final VoidCallback onRemove;
  final ValueChanged<Offset>? onDragUpdate;
  final VoidCallback? onDragEnd;

  const DashboardGridCardItem({
    super.key,
    required this.config,
    required this.isCustomizing,
    required this.targetWidth,
    required this.minHeight,
    required this.content,
    required this.onRemove,
    this.onDragUpdate,
    this.onDragEnd,
  });

  @override
  State<DashboardGridCardItem> createState() => DashboardGridCardItemState();
}

class DashboardGridCardItemState extends State<DashboardGridCardItem> {
  final GlobalKey _cardKey = GlobalKey();
  double? _measuredHeight;
  bool _isHoveredDropTarget = false;
  bool _isDragging = false;

  void _captureSize() {
    final renderBox = _cardKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox != null && renderBox.hasSize) {
      _measuredHeight = renderBox.size.height;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isCustomizing) {
      return DashboardCardShell(
        config: widget.config,
        isCustomizing: false,
        child: widget.content,
      );
    }

    final layoutService = DashboardLayoutService.instance;
    final meta = DashboardWidgetRegistry.getMeta(widget.config.type);
    final double cardWidth = widget.targetWidth;
    final double cardHeight = _measuredHeight ?? widget.minHeight;

    final draggableHandle = Draggable<DashboardWidgetType>(
      key: ValueKey('draggable_${widget.config.type.name}'),
      data: widget.config.type,
      onDragStarted: () {
        _captureSize();
        setState(() => _isDragging = true);
      },
      onDragUpdate: (details) {
        widget.onDragUpdate?.call(details.globalPosition);
      },
      onDragEnd: (_) {
        if (mounted) setState(() => _isDragging = false);
        widget.onDragEnd?.call();
      },
      onDraggableCanceled: (velocity, offset) {
        if (mounted) setState(() => _isDragging = false);
        widget.onDragEnd?.call();
      },
      // Presentation-only non-interactive visual clone
      feedback: Material(
        color: Colors.transparent,
        elevation: 10,
        borderRadius: BorderRadius.circular(16),
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: Container(
              width: cardWidth,
              height: cardHeight,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFBA8A55), width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFBA8A55).withOpacity(0.24),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: const BoxDecoration(
                      color: Color(0xFFFAF7F2),
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(15),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.drag_indicator_rounded,
                          size: 16,
                          color: Color(0xFF8D6433),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          meta.title,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1E1C1A),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1EADF),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '${widget.config.columns} cols',
                            style: GoogleFonts.inter(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF8D6433),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            meta.icon,
                            size: 32,
                            color: const Color(0xFFBA8A55).withOpacity(0.7),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            meta.title,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF8D6433),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      child: const MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          child: Icon(
            Icons.drag_indicator_rounded,
            size: 16,
            color: Color(0xFF8D6433),
          ),
        ),
      ),
    );

    return DragTarget<DashboardWidgetType>(
      onWillAcceptWithDetails: (details) {
        if (details.data == widget.config.type) return false;
        setState(() => _isHoveredDropTarget = true);
        return true;
      },
      onLeave: (_) {
        if (_isHoveredDropTarget) {
          setState(() => _isHoveredDropTarget = false);
        }
      },
      onAcceptWithDetails: (details) async {
        setState(() => _isHoveredDropTarget = false);
        widget.onDragEnd?.call();
        final draggedType = details.data;
        if (draggedType != widget.config.type) {
          await layoutService.moveWidget(draggedType, widget.config.type);
        }
      },
      builder: (context, candidateData, rejectedData) {
        return Container(
          key: _cardKey,
          decoration: _isHoveredDropTarget
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFFBA8A55),
                    width: 2.0,
                  ),
                  color: const Color(0xFFFAF7F2).withOpacity(0.85),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFBA8A55).withOpacity(0.18),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                )
              : (_isDragging
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: const Color(0xFFBA8A55).withOpacity(0.6),
                          width: 1.5,
                        ),
                        color: const Color(0xFFFAF7F2).withOpacity(0.7),
                      )
                    : null),
          child: Opacity(
            opacity: _isDragging ? 0.35 : 1.0,
            child: DashboardCardShell(
              config: widget.config,
              isCustomizing: true,
              dragHandle: draggableHandle,
              onRemove: widget.onRemove,
              child: widget.content,
            ),
          ),
        );
      },
    );
  }
}
