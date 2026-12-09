import 'package:flutter/material.dart';
import '../responsive/responsive_values.dart';
import '../theme/threadstock_typography.dart';

/// Authoritative reusable page header component for ThreadStock.
///
/// Standardizes title typography, subtitle hierarchy, vertical rhythm,
/// breadcrumbs, and responsive action layout across all application screens.
///
/// Features:
/// - Desktop: Clean horizontal layout with title/subtitle on left and actions on right.
/// - Mobile/Tablet: Graceful responsive wrapping so titles and action buttons never overflow.
/// - Responsive title typography powered by [ThreadStockTypography].
class ThreadStockPageHeader extends StatelessWidget {
  const ThreadStockPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.breadcrumb,
    this.actions = const [],
    this.trailing,
    this.titleBadge,
    this.titleColor,
    this.subtitleColor,
    this.icon,
    this.padding,
    this.wrapBreakpoint = 768.0,
  });

  /// The primary page title text (e.g. 'Inventory', 'Sales Overview').
  final String title;

  /// Optional contextual description or active scope subtitle.
  final String? subtitle;

  /// Optional top breadcrumb navigation row.
  final Widget? breadcrumb;

  /// Action buttons (e.g. [Add Product], [Export], [New Sale]).
  final List<Widget> actions;

  /// Optional trailing widget placed after actions or title.
  final Widget? trailing;

  /// Optional status/count badge placed next to the title.
  final Widget? titleBadge;
  final Color? titleColor;
  final Color? subtitleColor;

  /// Optional leading icon or avatar mark.
  final Widget? icon;

  /// Optional outer padding. Defaults to zero (outer layouts handle page margins).
  final EdgeInsetsGeometry? padding;

  /// Breakpoint width below which actions wrap beneath the title section.
  final double wrapBreakpoint;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding ?? EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // 1. Optional Breadcrumb
          if (breadcrumb != null) ...[breadcrumb!, const SizedBox(height: 12)],

          // 2. Main Title & Actions Block with Responsive Wrapping
          LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < wrapBreakpoint;

              final titleSection = _buildTitleSection(context);
              final actionSection = _buildActionSection(isCompact: isCompact);

              if (isCompact || actions.isEmpty && trailing == null) {
                // Stacked layout on smaller viewports
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    titleSection,
                    if (actions.isNotEmpty || trailing != null) ...[
                      const SizedBox(height: ThreadStockLayout.controlGap),
                      actionSection,
                    ],
                  ],
                );
              }

              // Horizontal desktop layout
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: titleSection),
                  const SizedBox(width: ThreadStockLayout.sectionGap),
                  Flexible(flex: 2, child: actionSection),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTitleSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: ThreadStockLayout.controlGap,
          runSpacing: ThreadStockLayout.controlGap,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ?icon,
            Text(
              title,
              style: ThreadStockTypography.pageTitle(
                context,
                color: titleColor,
              ),
            ),
            ?titleBadge,
          ],
        ),
        if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            subtitle!,
            style: ThreadStockTypography.pageSubtitle(
              context,
              color: subtitleColor,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildActionSection({required bool isCompact}) {
    if (actions.isEmpty && trailing == null) {
      return const SizedBox.shrink();
    }

    return Align(
      alignment: isCompact
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      child: Wrap(
        alignment: isCompact ? WrapAlignment.start : WrapAlignment.end,
        spacing: ThreadStockLayout.controlGap,
        runSpacing: ThreadStockLayout.controlGap,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [...actions, ?trailing],
      ),
    );
  }
}
