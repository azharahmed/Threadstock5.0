// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:threadstock/core/logging/app_logger.dart';

/// Semantic contextual accents for ThreadStock tooltips.
enum TooltipAccent {
  sales, // champagne / warm gold
  inventory, // soft blue
  healthy, // muted green
  warning, // amber
  error, // muted red
  ai, // champagne gold
  customer, // muted violet/blue
  location, // warm neutral/gold
  purchasing, // warm orange/amber
  transfers, // cyan/teal
  tax, // emerald/gold
  neutral, // subtle slate
}

extension TooltipAccentColor on TooltipAccent {
  Color get color {
    switch (this) {
      case TooltipAccent.sales:
        return const Color(0xFFD4AF37); // champagne gold
      case TooltipAccent.inventory:
        return const Color(0xFF60A5FA); // soft blue
      case TooltipAccent.healthy:
        return const Color(0xFF34D399); // muted emerald green
      case TooltipAccent.warning:
        return const Color(0xFFFBBF24); // amber
      case TooltipAccent.error:
        return const Color(0xFFF87171); // muted red
      case TooltipAccent.ai:
        return const Color(0xFFE5C07B); // radiant champagne
      case TooltipAccent.customer:
        return const Color(0xFFA78BFA); // muted violet
      case TooltipAccent.location:
        return const Color(0xFFD97706); // warm gold/amber
      case TooltipAccent.purchasing:
        return const Color(0xFFFB923C); // warm orange
      case TooltipAccent.transfers:
        return const Color(0xFF2DD4BF); // cyan/teal
      case TooltipAccent.tax:
        return const Color(0xFF10B981); // emerald green
      case TooltipAccent.neutral:
        return const Color(0xFF94A3B8); // slate neutral
    }
  }
}

/// Preferred placement of the tooltip relative to its trigger.
enum TooltipPlacement { auto, top, bottom, left, right }

/// Standardized tooltip definition used across ThreadStock.
class TooltipContent {
  final String title;
  final String description;
  final IconData icon;
  final TooltipAccent accent;
  final String? shortcut;

  const TooltipContent({
    required this.title,
    required this.description,
    required this.icon,
    required this.accent,
    this.shortcut,
  });
}

/// Central Tooltip Content Registry.
/// Ensures identical definitions, icons, and accents across all pages.
enum TooltipKey {
  todaysSales,
  totalStock,
  lowStockSkus,
  pendingTransfers,
  inStock,
  lowStock,
  outOfStock,
  stockHealth,
  availableStock,
  committedStock,
  incomingStock,
  sales30d,
  sellThrough,
  variants,
  status,
  trackStockLevels,
  lowStockThreshold,
  primarySupplier,
  taxCategory,
  sku,
  barcode,
  margin,
  stockHistory,
  stockAdjustment,
  damagedStock,
  stockCount,
  holdSale,
  splitPayment,
  attachCustomer,
  discount,
  tax,
  invoice,
  heldSales,
  returnExchange,
  purchaseOrder,
  expectedDelivery,
  leadTime,
  transferInTransit,
  transferSource,
  transferDestination,
  lifetimeSpend,
  repeatPurchaseRate,
  threadStockAi,
  automations,
  locationSelector,
  notifications,
  searchShortcut,
  rolesPermissions,
  themeToggle,
  supplier,
  totalCustomers,
}

class ThreadStockTooltipRegistry {
  static final Map<TooltipKey, TooltipContent> entries = {
    TooltipKey.todaysSales: const TooltipContent(
      title: "Today's Sales",
      description:
          "Total value of completed sales today at the selected location.",
      icon: Icons.trending_up_rounded,
      accent: TooltipAccent.sales,
    ),
    TooltipKey.totalStock: const TooltipContent(
      title: "Total Stock",
      description: "Available sellable units at the selected location.",
      icon: Icons.inventory_2_outlined,
      accent: TooltipAccent.inventory,
    ),
    TooltipKey.lowStockSkus: const TooltipContent(
      title: "Low-Stock SKUs",
      description:
          "Tracked variants whose available quantity is at or below their low-stock threshold.",
      icon: Icons.warning_amber_rounded,
      accent: TooltipAccent.warning,
    ),
    TooltipKey.pendingTransfers: const TooltipContent(
      title: "Pending Transfers",
      description:
          "Inventory transfers that have not yet reached their destination or been completed.",
      icon: Icons.local_shipping_outlined,
      accent: TooltipAccent.transfers,
    ),
    TooltipKey.inStock: const TooltipContent(
      title: "In Stock",
      description:
          "Active tracked SKUs with stock above their configured threshold.",
      icon: Icons.check_circle_outline_rounded,
      accent: TooltipAccent.healthy,
    ),
    TooltipKey.lowStock: const TooltipContent(
      title: "Low Stock",
      description:
          "Active tracked SKUs with stock above zero but at or below the warning threshold.",
      icon: Icons.warning_amber_rounded,
      accent: TooltipAccent.warning,
    ),
    TooltipKey.outOfStock: const TooltipContent(
      title: "Out of Stock",
      description:
          "Active tracked SKUs with zero available units at the selected location.",
      icon: Icons.block_rounded,
      accent: TooltipAccent.error,
    ),
    TooltipKey.stockHealth: const TooltipContent(
      title: "Stock Health",
      description:
          "Breakdown of tracked product variants by inventory availability status.",
      icon: Icons.pie_chart_outline_rounded,
      accent: TooltipAccent.inventory,
    ),
    TooltipKey.availableStock: const TooltipContent(
      title: "Available Stock",
      description:
          "Sellable units currently available at the selected location(s).",
      icon: Icons.inventory_2_outlined,
      accent: TooltipAccent.healthy,
    ),
    TooltipKey.committedStock: const TooltipContent(
      title: "Committed Stock",
      description:
          "Units reserved or allocated and not currently available for sale.",
      icon: Icons.lock_outline_rounded,
      accent: TooltipAccent.warning,
    ),
    TooltipKey.incomingStock: const TooltipContent(
      title: "Incoming Stock",
      description:
          "Units expected from open purchase orders or inbound transfers.",
      icon: Icons.move_to_inbox_rounded,
      accent: TooltipAccent.purchasing,
    ),
    TooltipKey.sales30d: const TooltipContent(
      title: "Sales 30D",
      description: "Units sold during the last 30 days.",
      icon: Icons.analytics_outlined,
      accent: TooltipAccent.sales,
    ),
    TooltipKey.sellThrough: const TooltipContent(
      title: "Sell-through %",
      description:
          "Percentage of available inventory sold during the measured period.",
      icon: Icons.percent_rounded,
      accent: TooltipAccent.sales,
    ),
    TooltipKey.variants: const TooltipContent(
      title: "Variants",
      description:
          "Number of product variants such as size, color, or material.",
      icon: Icons.style_outlined,
      accent: TooltipAccent.inventory,
    ),
    TooltipKey.status: const TooltipContent(
      title: "Status",
      description:
          "Inventory status based on stock tracking, available quantity, and low-stock threshold.",
      icon: Icons.info_outline_rounded,
      accent: TooltipAccent.neutral,
    ),
    TooltipKey.trackStockLevels: const TooltipContent(
      title: "Track Stock Levels",
      description:
          "Enable real-time inventory counts and alerts for this product.",
      icon: Icons.tune_rounded,
      accent: TooltipAccent.inventory,
    ),
    TooltipKey.lowStockThreshold: const TooltipContent(
      title: "Low Stock Threshold",
      description:
          "ThreadStock marks this SKU as low stock when available quantity reaches this number.",
      icon: Icons.notification_important_outlined,
      accent: TooltipAccent.warning,
    ),
    TooltipKey.primarySupplier: const TooltipContent(
      title: "Primary Supplier",
      description:
          "Default vendor used for automated reordering and purchase order generation.",
      icon: Icons.business_outlined,
      accent: TooltipAccent.purchasing,
    ),
    TooltipKey.taxCategory: const TooltipContent(
      title: "Tax Category",
      description:
          "Tax classification applied to calculate compliant sales tax on this item.",
      icon: Icons.receipt_long_outlined,
      accent: TooltipAccent.tax,
    ),
    TooltipKey.sku: const TooltipContent(
      title: "SKU",
      description:
          "Stock Keeping Unit — unique alphanumeric identifier for this variant.",
      icon: Icons.qr_code_2_rounded,
      accent: TooltipAccent.inventory,
    ),
    TooltipKey.barcode: const TooltipContent(
      title: "Barcode / UPC",
      description:
          "Universal product barcode scanned during point of sale and stock counts.",
      icon: Icons.line_weight_rounded,
      accent: TooltipAccent.inventory,
    ),
    TooltipKey.margin: const TooltipContent(
      title: "Gross Margin",
      description:
          "Profit percentage calculated from selling price versus unit cost.",
      icon: Icons.candlestick_chart_rounded,
      accent: TooltipAccent.sales,
    ),
    TooltipKey.stockHistory: const TooltipContent(
      title: "Stock History",
      description:
          "Every confirmed stock adjustment is recorded here for auditing and review.",
      icon: Icons.history_rounded,
      accent: TooltipAccent.inventory,
    ),
    TooltipKey.stockAdjustment: const TooltipContent(
      title: "Stock Adjustment",
      description: "Modify sellable inventory quantity with an audit reason.",
      icon: Icons.edit_note_rounded,
      accent: TooltipAccent.inventory,
    ),
    TooltipKey.damagedStock: const TooltipContent(
      title: "Damaged Stock",
      description:
          "Unsellable units removed from available stock due to defects or damage.",
      icon: Icons.broken_image_outlined,
      accent: TooltipAccent.error,
    ),
    TooltipKey.stockCount: const TooltipContent(
      title: "Stock Count",
      description:
          "Physical inventory audit to reconcile counted stock against system records.",
      icon: Icons.fact_check_outlined,
      accent: TooltipAccent.inventory,
    ),
    TooltipKey.holdSale: const TooltipContent(
      title: "Hold Sale",
      description:
          "Save this cart without completing payment so it can be resumed later.",
      icon: Icons.pause_circle_outline_rounded,
      accent: TooltipAccent.sales,
    ),
    TooltipKey.splitPayment: const TooltipContent(
      title: "Split Payment",
      description: "Divide the sale total across two or more payment methods.",
      icon: Icons.call_split_rounded,
      accent: TooltipAccent.sales,
    ),
    TooltipKey.attachCustomer: const TooltipContent(
      title: "Attach Customer",
      description:
          "Link this sale to a customer profile for order history and tax records.",
      icon: Icons.person_add_alt_1_rounded,
      accent: TooltipAccent.customer,
    ),
    TooltipKey.discount: const TooltipContent(
      title: "Discount",
      description:
          "Apply a percentage or fixed amount reduction to this order.",
      icon: Icons.loyalty_outlined,
      accent: TooltipAccent.sales,
    ),
    TooltipKey.tax: const TooltipContent(
      title: "Sales Tax",
      description:
          "Authoritative tax calculated based on store location and product taxability.",
      icon: Icons.receipt_outlined,
      accent: TooltipAccent.tax,
    ),
    TooltipKey.invoice: const TooltipContent(
      title: "Invoice",
      description:
          "Print or export official branded customer receipt and tax invoice.",
      icon: Icons.description_outlined,
      accent: TooltipAccent.neutral,
    ),
    TooltipKey.heldSales: const TooltipContent(
      title: "Held Sales",
      description:
          "Orders placed on hold awaiting customer return or pending completion.",
      icon: Icons.bookmarks_outlined,
      accent: TooltipAccent.sales,
    ),
    TooltipKey.returnExchange: const TooltipContent(
      title: "Return / Exchange",
      description:
          "Process customer item return and restock eligible sellable merchandise.",
      icon: Icons.replay_rounded,
      accent: TooltipAccent.customer,
    ),
    TooltipKey.purchaseOrder: const TooltipContent(
      title: "Purchase Order",
      description:
          "Formal procurement document sent to suppliers to request inventory.",
      icon: Icons.shopping_bag_outlined,
      accent: TooltipAccent.purchasing,
    ),
    TooltipKey.expectedDelivery: const TooltipContent(
      title: "Expected Delivery",
      description:
          "Estimated date of arrival provided by the supplier for this order.",
      icon: Icons.calendar_today_outlined,
      accent: TooltipAccent.purchasing,
    ),
    TooltipKey.leadTime: const TooltipContent(
      title: "Lead Time",
      description:
          "Average duration in days between placing an order and receiving stock.",
      icon: Icons.schedule_rounded,
      accent: TooltipAccent.purchasing,
    ),
    TooltipKey.transferInTransit: const TooltipContent(
      title: "In Transit",
      description:
          "Stock dispatched from source location en route to the destination.",
      icon: Icons.local_shipping_outlined,
      accent: TooltipAccent.transfers,
    ),
    TooltipKey.transferSource: const TooltipContent(
      title: "Source Location",
      description:
          "Store or warehouse fulfilling and dispatching the transferred items.",
      icon: Icons.storefront_outlined,
      accent: TooltipAccent.location,
    ),
    TooltipKey.transferDestination: const TooltipContent(
      title: "Destination Location",
      description:
          "Receiving store or warehouse where transferred items will be added to stock.",
      icon: Icons.pin_drop_outlined,
      accent: TooltipAccent.location,
    ),
    TooltipKey.lifetimeSpend: const TooltipContent(
      title: "Lifetime Spend",
      description:
          "Cumulative revenue generated across all completed sales by this customer.",
      icon: Icons.account_balance_wallet_outlined,
      accent: TooltipAccent.customer,
    ),
    TooltipKey.repeatPurchaseRate: const TooltipContent(
      title: "Repeat Purchase Rate",
      description:
          "Percentage of customers who completed two or more purchases.",
      icon: Icons.repeat_rounded,
      accent: TooltipAccent.customer,
    ),
    TooltipKey.threadStockAi: const TooltipContent(
      title: "ThreadStock AI",
      description:
          "Insights are generated from your actual inventory, sales and purchasing history when enough data is available.",
      icon: Icons.auto_awesome_rounded,
      accent: TooltipAccent.ai,
    ),
    TooltipKey.automations: const TooltipContent(
      title: "Automations",
      description:
          "Automated trigger-and-action workflows running scheduled inventory rules.",
      icon: Icons.smart_toy_outlined,
      accent: TooltipAccent.ai,
    ),
    TooltipKey.locationSelector: const TooltipContent(
      title: "Location Filter",
      description:
          "Filter metrics, stock, and orders by specific store or all locations.",
      icon: Icons.location_on_outlined,
      accent: TooltipAccent.location,
    ),
    TooltipKey.notifications: const TooltipContent(
      title: "Activity & Notifications",
      description:
          "Real-time log of stock alerts, completed sales, and team updates.",
      icon: Icons.notifications_none_rounded,
      accent: TooltipAccent.neutral,
    ),
    TooltipKey.searchShortcut: TooltipContent(
      title: "Command Palette",
      description:
          "Quickly navigate pages, search products, or trigger actions.",
      icon: Icons.search_rounded,
      accent: TooltipAccent.neutral,
      shortcut: defaultTargetPlatform == TargetPlatform.macOS
          ? '⌘ K'
          : 'Ctrl K',
    ),
    TooltipKey.rolesPermissions: const TooltipContent(
      title: "Roles & Permissions",
      description:
          "Granular access control governing what team members can view and edit.",
      icon: Icons.shield_outlined,
      accent: TooltipAccent.neutral,
    ),
    TooltipKey.themeToggle: const TooltipContent(
      title: "Theme Appearance",
      description:
          "Switch between ThreadStock luxury light theme and dark mode.",
      icon: Icons.dark_mode_outlined,
      accent: TooltipAccent.neutral,
    ),
    TooltipKey.supplier: const TooltipContent(
      title: "Supplier Partner",
      description:
          "Manufacturer or wholesale vendor supplying products and inventory batches.",
      icon: Icons.business_outlined,
      accent: TooltipAccent.purchasing,
    ),
    TooltipKey.totalCustomers: const TooltipContent(
      title: "Total Customers",
      description:
          "Registered retail and wholesale buyer accounts with contact and order history.",
      icon: Icons.people_outline_rounded,
      accent: TooltipAccent.customer,
    ),
  };

  static TooltipContent get(TooltipKey key) => entries[key]!;
}

/// The official ThreadStock Tooltip component.
/// Displays a dark charcoal floating panel with rounded corners, subtle premium shadow,
/// a directional pointer toward the trigger control, and semantic contextual accents.
class ThreadStockTooltip extends StatefulWidget {
  final String title;
  final String description;
  final IconData? icon;
  final TooltipAccent accent;
  final Color? iconColor;
  final TooltipPlacement preferredPlacement;
  final double? maxWidth;
  final String? shortcut;
  final String? contextualValue;
  final String? disabledReason;
  final Widget child;

  /// When non-null and value is `true`, the tooltip is immediately dismissed
  /// and further show attempts are blocked until the value becomes `false`.
  /// Use this to suppress tooltips while a related dropdown/menu is open.
  final ValueNotifier<bool>? suppressNotifier;

  const ThreadStockTooltip({
    super.key,
    required this.title,
    required this.description,
    this.icon,
    this.accent = TooltipAccent.neutral,
    this.iconColor,
    this.preferredPlacement = TooltipPlacement.auto,
    this.maxWidth,
    this.shortcut,
    this.contextualValue,
    this.disabledReason,
    this.suppressNotifier,
    required this.child,
  });

  /// Factory creating a tooltip from the central [ThreadStockTooltipRegistry].
  factory ThreadStockTooltip.fromKey(
    TooltipKey key, {
    Key? widgetKey,
    required Widget child,
    TooltipPlacement preferredPlacement = TooltipPlacement.auto,
    double? maxWidth,
    String? contextualValue,
    String? disabledReason,
    ValueNotifier<bool>? suppressNotifier,
  }) {
    final content = ThreadStockTooltipRegistry.get(key);
    return ThreadStockTooltip(
      key: widgetKey,
      title: content.title,
      description: content.description,
      icon: content.icon,
      accent: content.accent,
      preferredPlacement: preferredPlacement,
      maxWidth: maxWidth,
      shortcut: content.shortcut,
      contextualValue: contextualValue,
      disabledReason: disabledReason,
      suppressNotifier: suppressNotifier,
      child: child,
    );
  }

  /// Factory creating an explanatory tooltip for disabled actions.
  factory ThreadStockTooltip.disabled({
    Key? widgetKey,
    required String title,
    required String reason,
    IconData icon = Icons.lock_outline_rounded,
    TooltipAccent accent = TooltipAccent.warning,
    required Widget child,
    TooltipPlacement preferredPlacement = TooltipPlacement.auto,
  }) {
    return ThreadStockTooltip(
      key: widgetKey,
      title: title,
      description: reason,
      disabledReason: reason,
      icon: icon,
      accent: accent,
      preferredPlacement: preferredPlacement,
      child: child,
    );
  }

  @override
  State<ThreadStockTooltip> createState() => _ThreadStockTooltipState();
}

class _ThreadStockTooltipState extends State<ThreadStockTooltip>
    with SingleTickerProviderStateMixin {
  OverlayEntry? _overlayEntry;
  Timer? _showTimer;
  Timer? _hideTimer;
  late AnimationController _animController;
  late Animation<double> _scaleAnimation;
  late Animation<double> _fadeAnimation;
  bool _isHovered = false;
  bool _isFocused = false;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
    );
    _scaleAnimation = Tween<double>(begin: 0.94, end: 1.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
    );
    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _animController, curve: Curves.easeOut));
    widget.suppressNotifier?.addListener(_onSuppressChanged);
  }

  @override
  void didUpdateWidget(covariant ThreadStockTooltip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.suppressNotifier != widget.suppressNotifier) {
      oldWidget.suppressNotifier?.removeListener(_onSuppressChanged);
      widget.suppressNotifier?.addListener(_onSuppressChanged);
      // If new notifier is already suppressed, dismiss immediately.
      if (widget.suppressNotifier?.value == true) {
        _onSuppressChanged();
      }
    }
  }

  @override
  void dispose() {
    widget.suppressNotifier?.removeListener(_onSuppressChanged);
    _showTimer?.cancel();
    _hideTimer?.cancel();
    _removeOverlay(immediate: true);
    _animController.dispose();
    super.dispose();
  }

  /// Called when the external suppress notifier fires.
  void _onSuppressChanged() {
    if (widget.suppressNotifier?.value == true) {
      // Immediately kill everything.
      _showTimer?.cancel();
      _hideTimer?.cancel();
      _removeOverlay(immediate: true);
    }
  }

  void _onEnter(PointerEnterEvent event) {
    _isHovered = true;
    _hideTimer?.cancel();
    _showTimer?.cancel();
    _showTimer = Timer(const Duration(milliseconds: 380), () {
      if (mounted && (_isHovered || _isFocused)) {
        _showOverlay();
      }
    });
  }

  void _onExit(PointerExitEvent event) {
    _isHovered = false;
    _showTimer?.cancel();
    if (!_isFocused) {
      _hideTimer?.cancel();
      _hideTimer = Timer(const Duration(milliseconds: 90), () {
        if (mounted && !_isHovered && !_isFocused) {
          _hideOverlay();
        }
      });
    }
  }

  void _onFocusChanged(bool hasFocus) {
    _isFocused = hasFocus;
    if (hasFocus) {
      _showOverlay();
    } else if (!_isHovered) {
      _hideOverlay();
    }
  }

  void _showOverlay() {
    if (_overlayEntry != null || !mounted) return;
    // If externally suppressed, do not show.
    if (widget.suppressNotifier?.value == true) return;

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return;

    final targetRect = renderBox.localToGlobal(Offset.zero) & renderBox.size;
    final screenSize = MediaQuery.of(context).size;

    _overlayEntry = OverlayEntry(
      builder: (ctx) => _TooltipOverlayWidget(
        targetRect: targetRect,
        screenSize: screenSize,
        title: widget.title,
        description: widget.description,
        icon: widget.icon,
        accentColor: widget.iconColor ?? widget.accent.color,
        preferredPlacement: widget.preferredPlacement,
        maxWidth: widget.maxWidth,
        shortcut: widget.shortcut,
        contextualValue: widget.contextualValue,
        disabledReason: widget.disabledReason,
        animController: _animController,
        scaleAnimation: _scaleAnimation,
        fadeAnimation: _fadeAnimation,
      ),
    );

    overlay.insert(_overlayEntry!);
    _animController.forward(from: 0.0);
  }

  void _hideOverlay() {
    if (_overlayEntry == null) return;
    _animController.reverse().then((_) {
      _removeOverlay();
    });
  }

  void _removeOverlay({bool immediate = false}) {
    if (_overlayEntry != null) {
      try {
        _overlayEntry?.remove();
      } catch (error, stackTrace) {
        AppLogger.swallowed('ThreadstockTooltip', 'Handled exception in _removeOverlay', error, stackTrace);
      }
      _overlayEntry = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    // We wrap child in a standard Flutter Tooltip with triggerMode.manual so:
    // 1. Accessibility & screen readers read widget.description.
    // 2. Existing widget tests querying find.byType(Tooltip) still succeed.
    // 3. The native plain popup is fully suppressed in favour of our luxury panel.
    //
    // On Windows/macOS desktop, triggerMode.manual alone does not prevent hover
    // from showing the native tooltip bubble. We additionally set waitDuration to
    // an astronomically long value so the native popup never actually appears.
    return Tooltip(
      message: widget.description,
      triggerMode: TooltipTriggerMode.manual,
      waitDuration: const Duration(days: 365), // never show native popup
      showDuration: Duration.zero,
      child: MouseRegion(
        onEnter: _onEnter,
        onExit: _onExit,
        child: Focus(
          onFocusChange: _onFocusChanged,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.escape) {
              _hideOverlay();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: GestureDetector(
            onLongPress: _showOverlay,
            behavior: HitTestBehavior.opaque,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _TooltipOverlayWidget extends StatelessWidget {
  final Rect targetRect;
  final Size screenSize;
  final String title;
  final String description;
  final IconData? icon;
  final Color accentColor;
  final TooltipPlacement preferredPlacement;
  final double? maxWidth;
  final String? shortcut;
  final String? contextualValue;
  final String? disabledReason;
  final AnimationController animController;
  final Animation<double> scaleAnimation;
  final Animation<double> fadeAnimation;

  const _TooltipOverlayWidget({
    required this.targetRect,
    required this.screenSize,
    required this.title,
    required this.description,
    required this.icon,
    required this.accentColor,
    required this.preferredPlacement,
    this.maxWidth,
    this.shortcut,
    this.contextualValue,
    this.disabledReason,
    required this.animController,
    required this.scaleAnimation,
    required this.fadeAnimation,
  });

  @override
  Widget build(BuildContext context) {
    final double tipWidth =
        (maxWidth ?? (description.length > 70 ? 320.0 : 260.0)).clamp(
          220.0,
          360.0,
        );

    // Auto placement logic:
    final double spaceAbove = targetRect.top;
    final double spaceBelow = screenSize.height - targetRect.bottom;

    bool placeTop;
    if (preferredPlacement == TooltipPlacement.top) {
      placeTop = spaceAbove >= 85 || spaceAbove >= spaceBelow;
    } else if (preferredPlacement == TooltipPlacement.bottom) {
      placeTop = spaceBelow < 85 && spaceAbove > spaceBelow;
    } else {
      // Auto: prefer top unless constrained
      placeTop = spaceAbove >= 95 || spaceAbove > spaceBelow;
    }

    final double triggerCenterX = targetRect.left + (targetRect.width / 2);
    double left = triggerCenterX - (tipWidth / 2);
    left = left.clamp(
      14.0,
      (screenSize.width - tipWidth - 14.0).clamp(14.0, double.infinity),
    );

    final double arrowOffset = (triggerCenterX - left).clamp(
      20.0,
      tipWidth - 20.0,
    );

    final double top = placeTop
        ? targetRect.top -
              8 // card positioned above
        : targetRect.bottom + 8; // card positioned below

    return Stack(
      children: [
        Positioned(
          left: left,
          top: placeTop ? null : top,
          bottom: placeTop ? (screenSize.height - targetRect.top + 8) : null,
          child: Material(
            color: Colors.transparent,
            child: FadeTransition(
              opacity: fadeAnimation,
              child: ScaleTransition(
                scale: scaleAnimation,
                alignment: placeTop
                    ? Alignment.bottomCenter
                    : Alignment.topCenter,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!placeTop)
                      Padding(
                        padding: EdgeInsets.only(left: arrowOffset - 6),
                        child: CustomPaint(
                          size: const Size(12, 6),
                          painter: _ArrowPainter(isPointingUp: true),
                        ),
                      ),
                    Container(
                      width: tipWidth,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(
                          0xFF14161B,
                        ), // dark charcoal / near-black
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.09),
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.45),
                            blurRadius: 18,
                            spreadRadius: 0,
                            offset: const Offset(0, 8),
                          ),
                          BoxShadow(
                            color: Colors.black.withOpacity(0.20),
                            blurRadius: 6,
                            spreadRadius: 0,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (icon != null) ...[
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: accentColor.withOpacity(0.14),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: accentColor.withOpacity(0.24),
                                  width: 1,
                                ),
                              ),
                              child: Center(
                                child: Icon(
                                  icon,
                                  size: 16.5,
                                  color: accentColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 11),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        title,
                                        style: GoogleFonts.inter(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                          letterSpacing: -0.1,
                                        ),
                                      ),
                                    ),
                                    if (shortcut != null) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withOpacity(0.08),
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                          border: Border.all(
                                            color: Colors.white.withOpacity(
                                              0.12,
                                            ),
                                          ),
                                        ),
                                        child: Text(
                                          shortcut!,
                                          style: GoogleFonts.inter(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: const Color(0xFFE2E8F0),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 3.5),
                                Text(
                                  description,
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w400,
                                    color: const Color(0xFFCBD5E1),
                                    height: 1.35,
                                  ),
                                ),
                                if (contextualValue != null) ...[
                                  const SizedBox(height: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: accentColor.withOpacity(0.14),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Text(
                                      contextualValue!,
                                      style: GoogleFonts.inter(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: accentColor,
                                      ),
                                    ),
                                  ),
                                ],
                                if (disabledReason != null) ...[
                                  const SizedBox(height: 6),
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Padding(
                                        padding: EdgeInsets.only(top: 2),
                                        child: Icon(
                                          Icons.lock_clock_outlined,
                                          size: 12,
                                          color: Color(0xFFF87171),
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Expanded(
                                        child: Text(
                                          disabledReason!,
                                          style: GoogleFonts.inter(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w500,
                                            color: const Color(0xFFFCA5A5),
                                            height: 1.3,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (placeTop)
                      Padding(
                        padding: EdgeInsets.only(left: arrowOffset - 6),
                        child: CustomPaint(
                          size: const Size(12, 6),
                          painter: _ArrowPainter(isPointingUp: false),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ArrowPainter extends CustomPainter {
  final bool isPointingUp;

  const _ArrowPainter({required this.isPointingUp});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF14161B)
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = Colors.white.withOpacity(0.09)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final path = Path();
    if (isPointingUp) {
      path.moveTo(0, size.height);
      path.lineTo(size.width / 2, 0);
      path.lineTo(size.width, size.height);
      path.close();
      canvas.drawPath(path, paint);

      final linePath = Path()
        ..moveTo(0, size.height)
        ..lineTo(size.width / 2, 0)
        ..lineTo(size.width, size.height);
      canvas.drawPath(linePath, borderPaint);
    } else {
      path.moveTo(0, 0);
      path.lineTo(size.width / 2, size.height);
      path.lineTo(size.width, 0);
      path.close();
      canvas.drawPath(path, paint);

      final linePath = Path()
        ..moveTo(0, 0)
        ..lineTo(size.width / 2, size.height)
        ..lineTo(size.width, 0);
      canvas.drawPath(linePath, borderPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ArrowPainter oldDelegate) =>
      oldDelegate.isPointingUp != isPointingUp;
}
