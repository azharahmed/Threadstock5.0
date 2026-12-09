import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Authoritative central typography system for ThreadStock.
///
/// ThreadStock enforces two typography roles:
/// 1. FUNCTIONAL UI (clean modern sans-serif: Inter)
///    - Page titles, navigation, table headings, form labels, buttons, tabs,
///      dialogs, cards, filters, and operational metrics.
/// 2. EDITORIAL / BRAND MOMENTS (serif: Cormorant Garamond)
///    - Intentionally restricted to marketing hero, onboarding hero, and
///      brand showcase moments. Accessible ONLY via [editorialDisplay].
class ThreadStockTypography {
  ThreadStockTypography._();

  /// Primary functional font family across ThreadStock application UI.
  static const String primaryFont = 'Inter';

  /// Approved editorial serif family for brand/marketing hero display moments.
  static const String editorialFont = 'Cormorant Garamond';

  // ---------------------------------------------------------------------------
  // Responsive Typography Resolvers
  // ---------------------------------------------------------------------------

  /// Responsive page title font size:
  /// - Mobile (< 600 px): 24 px
  /// - Tablet (600 – 1099 px): 28 px
  /// - Desktop (>= 1100 px): 30 px
  static double pageTitleSize(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < 600) return 24.0;
    if (width < 1100) return 28.0;
    return 30.0;
  }

  // ---------------------------------------------------------------------------
  // Authoritative Text Style Tokens
  // ---------------------------------------------------------------------------

  /// Shell / Top Route Title token (e.g. Overview, Inventory, Sales, Customers, Settings).
  ///
  /// Visual specification:
  /// - Desktop: 21 px, FontWeight 700, height 1.15, letterSpacing -0.3
  /// - Tablet: 19 px
  /// - Mobile: 18 px
  static TextStyle shellTitle(BuildContext context, {Color? color}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultColor = isDark
        ? const Color(0xFFF5F0EA)
        : const Color(0xFF181614);
    final width = MediaQuery.sizeOf(context).width;
    final double size = width < 600 ? 18.0 : (width < 1100 ? 19.0 : 21.0);

    return GoogleFonts.inter(
      fontSize: size,
      fontWeight: FontWeight.w700,
      height: 1.15,
      letterSpacing: -0.3,
      color: color ?? defaultColor,
    );
  }

  /// Dashboard greeting token ("Good morning, Launch Grid 👋").
  ///
  /// Visual specification:
  /// - Dedicated shared token matching the primary H1 display family and visual weight.
  /// - Desktop: 28 px, FontWeight 700, height 1.15, letterSpacing -0.4
  /// - Tablet: 26 px
  /// - Mobile: 22 px
  static TextStyle dashboardGreeting(BuildContext context, {Color? color}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultColor = isDark
        ? const Color(0xFFF5F0EA)
        : const Color(0xFF181513);
    final width = MediaQuery.sizeOf(context).width;
    final double size = width < 600 ? 22.0 : (width < 1100 ? 26.0 : 28.0);

    return GoogleFonts.inter(
      fontSize: size,
      fontWeight: FontWeight.w700,
      height: 1.15,
      letterSpacing: -0.4,
      color: color ?? defaultColor,
    );
  }

  /// Primary operational page title token (e.g. Overview, Inventory, Sales).
  ///
  /// Visual specification:
  /// - Desktop: 30 px, FontWeight 700, height 1.15, letterSpacing -0.4
  /// - Tablet: 28 px
  /// - Mobile: 24 px
  static TextStyle pageTitle(BuildContext context, {Color? color}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultColor = isDark
        ? const Color(0xFFF5F0EA)
        : const Color(0xFF111827);

    return GoogleFonts.inter(
      fontSize: pageTitleSize(context),
      fontWeight: FontWeight.w700,
      height: 1.15,
      letterSpacing: -0.4,
      color: color ?? defaultColor,
    );
  }

  /// Page subtitle / scope descriptor token.
  ///
  /// Visual specification:
  /// - 15 px, FontWeight 400, height 1.4, secondary muted text
  static TextStyle pageSubtitle(BuildContext context, {Color? color}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultColor = isDark
        ? const Color(0xFF8A8275)
        : const Color(0xFF6B7280);

    return GoogleFonts.inter(
      fontSize: 15.0,
      fontWeight: FontWeight.w400,
      height: 1.4,
      color: color ?? defaultColor,
    );
  }

  /// Section heading token (e.g. Product Information, Transfer Cargo Summary).
  ///
  /// Visual specification:
  /// - 17 px, FontWeight 600, letterSpacing -0.2
  static TextStyle sectionTitle(BuildContext context, {Color? color}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultColor = isDark
        ? const Color(0xFFF5F0EA)
        : const Color(0xFF111827);

    return GoogleFonts.inter(
      fontSize: 17.0,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
      color: color ?? defaultColor,
    );
  }

  /// Card title token (e.g. Sales Trend, Quick Actions, Recent Activity).
  ///
  /// Visual specification:
  /// - 15.5 px, FontWeight 600, letterSpacing -0.1
  static TextStyle cardTitle(BuildContext context, {Color? color}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultColor = isDark
        ? const Color(0xFFF5F0EA)
        : const Color(0xFF111827);

    return GoogleFonts.inter(
      fontSize: 15.5,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.1,
      color: color ?? defaultColor,
    );
  }

  /// Modal / Dialog title token (e.g. Add Items, Return Details, Invite Member).
  ///
  /// Visual specification:
  /// - 22 px, FontWeight 700, letterSpacing -0.3
  static TextStyle modalTitle(BuildContext context, {Color? color}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultColor = isDark
        ? const Color(0xFFF5F0EA)
        : const Color(0xFF111827);

    return GoogleFonts.inter(
      fontSize: 22.0,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.3,
      color: color ?? defaultColor,
    );
  }

  /// Standard operational body text.
  static TextStyle body(BuildContext context, {Color? color}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultColor = isDark
        ? const Color(0xFFF5F0EA)
        : const Color(0xFF1F1D1A);

    return GoogleFonts.inter(
      fontSize: 14.0,
      fontWeight: FontWeight.w400,
      height: 1.45,
      color: color ?? defaultColor,
    );
  }

  /// Muted body text for secondary metadata and timestamps.
  static TextStyle bodyMuted(BuildContext context, {Color? color}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultColor = isDark
        ? const Color(0xFF8A8275)
        : const Color(0xFF6B7280);

    return GoogleFonts.inter(
      fontSize: 13.5,
      fontWeight: FontWeight.w400,
      height: 1.4,
      color: color ?? defaultColor,
    );
  }

  /// Standard field/action label token.
  static TextStyle label(BuildContext context, {Color? color}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultColor = isDark
        ? const Color(0xFFF5F0EA)
        : const Color(0xFF374151);

    return GoogleFonts.inter(
      fontSize: 12.5,
      fontWeight: FontWeight.w500,
      color: color ?? defaultColor,
    );
  }

  /// Standardized table column header token.
  ///
  /// Visual specification:
  /// - 12 px, FontWeight 600, muted neutral color
  static TextStyle tableHeader(BuildContext context, {Color? color}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultColor = isDark
        ? const Color(0xFF8A8275)
        : const Color(0xFF6B7280);

    return GoogleFonts.inter(
      fontSize: 12.0,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.1,
      color: color ?? defaultColor,
    );
  }

  /// KPI / Metric number token (e.g. ₹5,300, 742, 3).
  ///
  /// Functional sans-serif numerals. Never serif.
  static TextStyle kpiNumber(BuildContext context, {Color? color}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultColor = isDark
        ? const Color(0xFFF5F0EA)
        : const Color(0xFF111827);

    return GoogleFonts.inter(
      fontSize: 26.0,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.5,
      color: color ?? defaultColor,
    );
  }

  /// Breadcrumb navigation item token.
  static TextStyle breadcrumb(
    BuildContext context, {
    bool isActive = false,
    Color? color,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultColor = isActive
        ? (isDark ? const Color(0xFFF5F0EA) : const Color(0xFF111827))
        : (isDark ? const Color(0xFF8A8275) : const Color(0xFF6B7280));

    return GoogleFonts.inter(
      fontSize: 13.0,
      fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
      color: color ?? defaultColor,
    );
  }

  /// EXPLICIT EDITORIAL DISPLAY TOKEN.
  ///
  /// This is the **ONLY** approved path for serif display typography across
  /// ThreadStock. Functional application pages must never use serif fonts.
  static TextStyle editorialDisplay({
    double fontSize = 42.0,
    FontWeight fontWeight = FontWeight.w600,
    Color? color,
    double? height,
    double? letterSpacing,
    FontStyle? fontStyle,
  }) {
    return GoogleFonts.cormorantGaramond(
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: height,
      letterSpacing: letterSpacing,
      color: color,
      fontStyle: fontStyle,
    );
  }
}

/// ThemeExtension allowing access via `context.threadStockText`.
@immutable
class ThreadStockTextStyles extends ThemeExtension<ThreadStockTextStyles> {
  const ThreadStockTextStyles({
    required this.shellTitle,
    required this.dashboardGreeting,
    required this.pageTitle,
    required this.pageSubtitle,
    required this.sectionTitle,
    required this.cardTitle,
    required this.modalTitle,
    required this.body,
    required this.bodyMuted,
    required this.label,
    required this.tableHeader,
    required this.kpiNumber,
  });

  final TextStyle shellTitle;
  final TextStyle dashboardGreeting;
  final TextStyle pageTitle;
  final TextStyle pageSubtitle;
  final TextStyle sectionTitle;
  final TextStyle cardTitle;
  final TextStyle modalTitle;
  final TextStyle body;
  final TextStyle bodyMuted;
  final TextStyle label;
  final TextStyle tableHeader;
  final TextStyle kpiNumber;

  factory ThreadStockTextStyles.fromBrightness(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final primary = isDark ? const Color(0xFFF5F0EA) : const Color(0xFF111827);
    final muted = isDark ? const Color(0xFF8A8275) : const Color(0xFF6B7280);

    return ThreadStockTextStyles(
      shellTitle: GoogleFonts.inter(
        fontSize: 21.0,
        fontWeight: FontWeight.w700,
        height: 1.15,
        letterSpacing: -0.3,
        color: primary,
      ),
      dashboardGreeting: GoogleFonts.inter(
        fontSize: 28.0,
        fontWeight: FontWeight.w700,
        height: 1.15,
        letterSpacing: -0.4,
        color: primary,
      ),
      pageTitle: GoogleFonts.inter(
        fontSize: 30.0,
        fontWeight: FontWeight.w700,
        height: 1.15,
        letterSpacing: -0.4,
        color: primary,
      ),
      pageSubtitle: GoogleFonts.inter(
        fontSize: 15.0,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: muted,
      ),
      sectionTitle: GoogleFonts.inter(
        fontSize: 17.0,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: primary,
      ),
      cardTitle: GoogleFonts.inter(
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        color: primary,
      ),
      modalTitle: GoogleFonts.inter(
        fontSize: 22.0,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: primary,
      ),
      body: GoogleFonts.inter(
        fontSize: 14.0,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: primary,
      ),
      bodyMuted: GoogleFonts.inter(
        fontSize: 13.5,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: muted,
      ),
      label: GoogleFonts.inter(
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
        color: primary,
      ),
      tableHeader: GoogleFonts.inter(
        fontSize: 12.0,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        color: muted,
      ),
      kpiNumber: GoogleFonts.inter(
        fontSize: 26.0,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
        color: primary,
      ),
    );
  }

  @override
  ThemeExtension<ThreadStockTextStyles> copyWith({
    TextStyle? shellTitle,
    TextStyle? dashboardGreeting,
    TextStyle? pageTitle,
    TextStyle? pageSubtitle,
    TextStyle? sectionTitle,
    TextStyle? cardTitle,
    TextStyle? modalTitle,
    TextStyle? body,
    TextStyle? bodyMuted,
    TextStyle? label,
    TextStyle? tableHeader,
    TextStyle? kpiNumber,
  }) {
    return ThreadStockTextStyles(
      shellTitle: shellTitle ?? this.shellTitle,
      dashboardGreeting: dashboardGreeting ?? this.dashboardGreeting,
      pageTitle: pageTitle ?? this.pageTitle,
      pageSubtitle: pageSubtitle ?? this.pageSubtitle,
      sectionTitle: sectionTitle ?? this.sectionTitle,
      cardTitle: cardTitle ?? this.cardTitle,
      modalTitle: modalTitle ?? this.modalTitle,
      body: body ?? this.body,
      bodyMuted: bodyMuted ?? this.bodyMuted,
      label: label ?? this.label,
      tableHeader: tableHeader ?? this.tableHeader,
      kpiNumber: kpiNumber ?? this.kpiNumber,
    );
  }

  @override
  ThemeExtension<ThreadStockTextStyles> lerp(
    covariant ThemeExtension<ThreadStockTextStyles>? other,
    double t,
  ) {
    if (other is! ThreadStockTextStyles) return this;
    return ThreadStockTextStyles(
      shellTitle: TextStyle.lerp(shellTitle, other.shellTitle, t)!,
      dashboardGreeting: TextStyle.lerp(dashboardGreeting, other.dashboardGreeting, t)!,
      pageTitle: TextStyle.lerp(pageTitle, other.pageTitle, t)!,
      pageSubtitle: TextStyle.lerp(pageSubtitle, other.pageSubtitle, t)!,
      sectionTitle: TextStyle.lerp(sectionTitle, other.sectionTitle, t)!,
      cardTitle: TextStyle.lerp(cardTitle, other.cardTitle, t)!,
      modalTitle: TextStyle.lerp(modalTitle, other.modalTitle, t)!,
      body: TextStyle.lerp(body, other.body, t)!,
      bodyMuted: TextStyle.lerp(bodyMuted, other.bodyMuted, t)!,
      label: TextStyle.lerp(label, other.label, t)!,
      tableHeader: TextStyle.lerp(tableHeader, other.tableHeader, t)!,
      kpiNumber: TextStyle.lerp(kpiNumber, other.kpiNumber, t)!,
    );
  }
}

/// Convenience extension on [BuildContext] to access [ThreadStockTextStyles].
extension ThreadStockTypographyContextX on BuildContext {
  ThreadStockTextStyles get threadStockText =>
      Theme.of(this).extension<ThreadStockTextStyles>() ??
      ThreadStockTextStyles.fromBrightness(Theme.of(this).brightness);
}
