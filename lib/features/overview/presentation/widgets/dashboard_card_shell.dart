// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/responsive/responsive_values.dart';
import '../../domain/dashboard_widget_config.dart';

/// Luxury card shell for all modular dashboard widgets.
///
/// Provides:
/// - Clean luxury minimal styling: 16px radius, 1px subtle border, gentle shadow.
/// - In normal mode: pure presentation with zero builder noise.
/// - In customize mode: sleek 32px integrated builder bar with drag handle, title, column badge,
///   and opaque GestureDetector close button that immediately removes the widget.
/// - Maintains identical outer layout dimensions between normal and customize mode.
class DashboardCardShell extends StatefulWidget {
  final DashboardWidgetConfig config;
  final Widget child;
  final bool isCustomizing;
  final VoidCallback? onRemove;
  final Widget? dragHandle;

  const DashboardCardShell({
    super.key,
    required this.config,
    required this.child,
    this.isCustomizing = false,
    this.onRemove,
    this.dragHandle,
  });

  @override
  State<DashboardCardShell> createState() => _DashboardCardShellState();
}

class _DashboardCardShellState extends State<DashboardCardShell> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final meta = DashboardWidgetRegistry.getMeta(widget.config.type);

    final border = widget.isCustomizing
        ? Border.all(
            color: _isHovered
                ? const Color(0xFFBA8A55)
                : const Color(0xFFE5DACD),
            width: _isHovered ? 1.5 : 1.0,
          )
        : Border.all(color: const Color(0xFFE2E8F0), width: 1.0);

    final boxShadow = widget.isCustomizing && _isHovered
        ? [
            BoxShadow(
              color: const Color(0xFFBA8A55).withOpacity(0.12),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ]
        : [
            BoxShadow(
              color: Colors.black.withOpacity(0.02),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ];

    return MouseRegion(
      onEnter: (_) {
        if (widget.isCustomizing) setState(() => _isHovered = true);
      },
      onExit: (_) {
        if (widget.isCustomizing) setState(() => _isHovered = false);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(ThreadStockLayout.cardRadius),
          border: border,
          boxShadow: boxShadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: widget.isCustomizing
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Customize Mode Header Bar (integrated cleanly, height 32)
                  Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAF7F2),
                      border: Border(
                        bottom: BorderSide(
                          color: const Color(0xFFE5DACD).withOpacity(0.6),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        widget.dragHandle ??
                            const Icon(
                              Icons.drag_indicator_rounded,
                              size: 16,
                              color: Color(0xFF8D6433),
                            ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  meta.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF1E1C1A),
                                  ),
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
                        if (meta.removable && widget.onRemove != null)
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              widget.onRemove?.call();
                            },
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEE2E2),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Icon(
                                  Icons.close_rounded,
                                  size: 13,
                                  color: Color(0xFFDC2626),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),

                  // Main Widget Content in customize mode
                  widget.child,
                ],
              )
            : widget.child,
      ),
    );
  }
}
