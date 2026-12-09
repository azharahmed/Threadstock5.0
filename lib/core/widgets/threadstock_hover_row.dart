import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A reusable table and list row component that provides a subtle, premium
/// warm ivory / champagne rollover effect across ThreadStock.
///
/// Ensures zero layout shift, zero scaling/translation, preserves full child
/// opacity and text contrast, prevents stacking of hover and selected colors,
/// and guarantees that only one row is highlighted under the pointer at any time.
class ThreadStockHoverRow extends StatefulWidget {
  const ThreadStockHoverRow({
    super.key,
    required this.child,
    this.rowId,
    this.isSelected = false,
    this.showLeftAccent = false,
    this.focusNode,
    this.onTap,
    this.onDoubleTap,
    this.padding,
    this.border,
    this.borderRadius,
    this.defaultColor,
    this.hoverColor,
    this.selectedColor,
    this.selectedHoverColor,
    this.cursor,
    this.duration = const Duration(milliseconds: 150),
    this.curve = Curves.easeOut,
    this.clipBehavior = Clip.none,
  });

  /// The row content (text, icons, badges, action buttons, etc.).
  /// The child is never tinted or faded; it always maintains 100% opacity.
  final Widget child;

  /// Optional unique row identifier for single-hover tracking.
  final Object? rowId;

  /// Whether this row is currently selected in the table.
  final bool isSelected;

  /// Whether to display a subtle 2px warm gold accent line on the left when selected.
  final bool showLeftAccent;

  /// Optional external focus node.
  final FocusNode? focusNode;

  /// Optional callback when clicking anywhere on the row body.
  final VoidCallback? onTap;

  /// Optional callback when double clicking anywhere on the row body.
  final VoidCallback? onDoubleTap;

  /// Optional inner padding for the row container.
  final EdgeInsetsGeometry? padding;

  /// Optional border (e.g. bottom divider border).
  final BoxBorder? border;

  /// Optional border radius.
  final BorderRadius? borderRadius;

  /// Base background color when neither selected nor hovered.
  /// Defaults to `Colors.transparent` (reveals parent container background).
  final Color? defaultColor;

  /// Hover overlay color on normal rows.
  /// Defaults to subtle 4% warm gold tint: `Color(0xFFC7A76B).withValues(alpha: 0.04)`.
  final Color? hoverColor;

  /// Background color when row is selected.
  /// Defaults to subtle 8% warm gold tint: `Color(0xFFC7A76B).withValues(alpha: 0.08)`.
  final Color? selectedColor;

  /// Background color when row is both selected and hovered.
  /// Resolved as a single tone (~10%), never stacked on top of selectedColor.
  /// Defaults to `Color(0xFFC7A76B).withValues(alpha: 0.10)`.
  final Color? selectedHoverColor;

  /// Mouse cursor when hovering the row.
  final MouseCursor? cursor;

  /// Animation duration for fade in / fade out (120-180ms easeOut).
  final Duration duration;

  /// Animation curve (easeOut).
  final Curve curve;

  /// Clip behavior if borderRadius is applied.
  final Clip clipBehavior;

  @override
  State<ThreadStockHoverRow> createState() => _ThreadStockHoverRowState();
}

class _ThreadStockHoverRowState extends State<ThreadStockHoverRow> {
  /// Global single-active-token tracker ensuring strictly ONE row is hovered
  /// at any given moment across table rows, preventing adjacent stale hovers.
  static final ValueNotifier<Object?> activeHoveredTokenNotifier =
      ValueNotifier<Object?>(null);

  late Object _token;

  static const Color _defaultWarmTransparent = Colors.transparent;
  // 4% warm gold wash for hover on normal row
  static final Color _defaultWarmHover = const Color(
    0xFFC7A76B,
  ).withValues(alpha: 0.04);
  // 8% warm gold tint for selected row
  static final Color _defaultWarmSelected = const Color(
    0xFFC7A76B,
  ).withValues(alpha: 0.08);
  // 10% warm gold tint for selected + hovered row (single resolved tone, never stacked)
  static final Color _defaultWarmSelectedHover = const Color(
    0xFFC7A76B,
  ).withValues(alpha: 0.10);

  bool get _isHovered => activeHoveredTokenNotifier.value == _token;
  bool _isFocused = false;

  @override
  void initState() {
    super.initState();
    _token = widget.rowId ?? Object();
    activeHoveredTokenNotifier.addListener(_handleHoverChange);
  }

  @override
  void didUpdateWidget(covariant ThreadStockHoverRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.rowId != oldWidget.rowId) {
      if (activeHoveredTokenNotifier.value == _token) {
        activeHoveredTokenNotifier.value = widget.rowId ?? _token;
      }
      _token = widget.rowId ?? _token;
    }
  }

  @override
  void dispose() {
    activeHoveredTokenNotifier.removeListener(_handleHoverChange);
    if (activeHoveredTokenNotifier.value == _token) {
      activeHoveredTokenNotifier.value = null;
    }
    super.dispose();
  }

  void _handleHoverChange() {
    if (mounted) {
      setState(() {});
    }
  }

  void _onEnter() {
    if (activeHoveredTokenNotifier.value != _token) {
      activeHoveredTokenNotifier.value = _token;
    }
  }

  void _onExit() {
    if (activeHoveredTokenNotifier.value == _token) {
      activeHoveredTokenNotifier.value = null;
    }
  }

  Color _resolveBackgroundColor() {
    final baseNormal = widget.defaultColor ?? _defaultWarmTransparent;
    final hoverNormal = widget.hoverColor ?? _defaultWarmHover;
    final baseSelected = widget.selectedColor ?? _defaultWarmSelected;
    final hoverSelected =
        widget.selectedHoverColor ?? _defaultWarmSelectedHover;

    if (widget.isSelected) {
      // Single resolved state for selected + hover. Never stack opacities!
      return _isHovered ? hoverSelected : baseSelected;
    } else {
      return _isHovered ? hoverNormal : baseNormal;
    }
  }

  BoxBorder? _resolveBorder() {
    if (_isFocused) {
      return Border.all(color: const Color(0xFFC7A76B), width: 1.5);
    }
    if (!widget.showLeftAccent) return widget.border;

    final leftColor = widget.isSelected
        ? const Color(0xFFC7A76B)
        : Colors.transparent;

    final existing = widget.border;
    if (existing is Border) {
      return Border(
        top: existing.top,
        right: existing.right,
        bottom: existing.bottom,
        left: BorderSide(color: leftColor, width: 2.0),
      );
    }
    return Border(left: BorderSide(color: leftColor, width: 2.0));
  }

  @override
  Widget build(BuildContext context) {
    final effectiveCursor =
        widget.cursor ??
        (widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer);

    Widget rowWidget = AnimatedContainer(
      duration: widget.duration,
      curve: widget.curve,
      clipBehavior: widget.clipBehavior,
      padding: widget.padding,
      decoration: BoxDecoration(
        color: _resolveBackgroundColor(),
        border: _resolveBorder(),
        borderRadius: widget.borderRadius,
      ),
      child: widget.child,
    );

    if (widget.onTap != null || widget.onDoubleTap != null) {
      rowWidget = GestureDetector(
        onTap: widget.onTap,
        onDoubleTap: widget.onDoubleTap,
        behavior: HitTestBehavior.opaque,
        child: rowWidget,
      );

      rowWidget = Focus(
        focusNode: widget.focusNode,
        onFocusChange: (hasFocus) {
          if (mounted) setState(() => _isFocused = hasFocus);
        },
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter ||
               event.logicalKey == LogicalKeyboardKey.space)) {
            widget.onTap?.call();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: rowWidget,
      );
    }

    return MouseRegion(
      cursor: effectiveCursor,
      onEnter: (_) => _onEnter(),
      onHover: (_) => _onEnter(),
      onExit: (_) => _onExit(),
      child: rowWidget,
    );
  }
}
