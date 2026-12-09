import 'package:flutter/widgets.dart';
import 'app_breakpoints.dart';

abstract final class ThreadStockLayout {
  static const compactGutter = 16.0;
  static const pageGutter = 24.0;
  static const wideGutter = 32.0;
  static const sectionGap = 16.0;
  static const cardPadding = 16.0;
  static const cardRadius = 16.0;
  static const controlRadius = 8.0;
  static const controlGap = 8.0;
  static const buttonHeight = 40.0;
}

/// Context extensions and utilities for ThreadStock desktop responsive design.
extension DesktopResponsiveX on BuildContext {
  /// The current viewport size.
  Size get screenSize => MediaQuery.sizeOf(this);

  /// Current viewport width.
  double get screenWidth => screenSize.width;

  /// Current viewport height.
  double get screenHeight => screenSize.height;

  /// True if window width is in the compact desktop tier (1100–1279 px).
  bool get isCompactDesktop => screenWidth < AppBreakpoints.desktop;

  /// True if window width is in standard desktop tier (1280–1599 px).
  bool get isStandardDesktop =>
      screenWidth >= AppBreakpoints.desktop &&
      screenWidth < AppBreakpoints.largeDesktop;

  /// True if window width is in large desktop tier (1600+ px).
  bool get isLargeDesktop => screenWidth >= AppBreakpoints.largeDesktop;

  /// Shared gutter for the shell and page content.
  double get responsiveHorizontalMargin {
    if (screenWidth < AppBreakpoints.compactDesktop) {
      return ThreadStockLayout.compactGutter;
    }
    if (screenWidth < AppBreakpoints.largeDesktop) {
      return ThreadStockLayout.pageGutter;
    }
    return ThreadStockLayout.wideGutter;
  }

  /// Responsive sidebar width:
  /// - Compact desktop: 220 px (luxury proportion without text crowding)
  /// - Standard/Large desktop: 240 px
  double get responsiveSidebarWidth {
    if (screenWidth < AppBreakpoints.desktop) {
      return 220.0;
    }
    return 240.0;
  }
}
