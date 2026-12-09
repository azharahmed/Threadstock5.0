import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Product-driven feature cards for the desktop auth screen:
/// 1. Live Inventory ("Real-time stock visibility across all locations.")
/// 2. Find Deadstock ("Identify slow-moving or ageing products before they hurt cash flow.")
/// 3. AI-Powered Insights ("Forecast demand, surface opportunities and guide smarter decisions.")
class AuthFeatureCards extends StatelessWidget {
  const AuthFeatureCards({super.key});

  static const String liveInventoryAssetPath =
      'Assets/loginBG/Isometric connected inventory display.png';
  static const String deadstockAssetPath =
      'Assets/loginBG/Champagne magnifier over curated blazer tiles.png';
  static const String aiInsightsAssetPath =
      'Assets/loginBG/Layered AI architecture with gold modules.png';

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        // On very narrow containers (< 360 px), hide gracefully
        if (availableWidth < 360) {
          return const SizedBox.shrink();
        }

        // Responsive card sizing based on available marketing column width:
        final isCompact = availableWidth < 580;
        final cardHeight = isCompact ? 255.0 : 275.0;
        final horizontalSpacing = isCompact ? 8.0 : 12.0;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SizedBox(
                height: cardHeight,
                child: const _LiveInventoryCard(),
              ),
            ),
            SizedBox(width: horizontalSpacing),
            Expanded(
              child: SizedBox(
                height: cardHeight,
                child: const _DeadstockCard(),
              ),
            ),
            SizedBox(width: horizontalSpacing),
            Expanded(
              child: SizedBox(
                height: cardHeight,
                child: const _AiInsightsCard(),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Base container for each of the 3 warm translucent cream feature cards.
class _BaseFeatureCard extends StatefulWidget {
  const _BaseFeatureCard({
    required this.title,
    required this.subtitle,
    required this.chart,
    required this.footer,
    this.headerTrailing,
  });

  final String title;
  final String subtitle;
  final Widget chart;
  final Widget footer;
  final Widget? headerTrailing;

  @override
  State<_BaseFeatureCard> createState() => _BaseFeatureCardState();
}

class _BaseFeatureCardState extends State<_BaseFeatureCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(0, _isHovered ? -3.0 : 0, 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: _isHovered ? 0.10 : 0.06),
              blurRadius: _isHovered ? 28 : 20,
              offset: Offset(0, _isHovered ? 12 : 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                // Frosted ultra-subtle porcelain glass
                color: const Color(
                  0xFFFFFDF9,
                ).withValues(alpha: _isHovered ? 0.90 : 0.82),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: Colors.white.withValues(
                    alpha: _isHovered ? 0.95 : 0.85,
                  ),
                  width: 1.2,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header Row (Title + optional status badge)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          widget.title,
                          style: GoogleFonts.inter(
                            fontSize: 13.0,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF1B1917),
                            height: 1.2,
                          ),
                        ),
                      ),
                      if (widget.headerTrailing != null) ...[
                        const SizedBox(width: 4),
                        widget.headerTrailing!,
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  // Subtitle
                  Text(
                    widget.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 10.0,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF6B655B),
                      height: 1.3,
                    ),
                  ),
                  // Flexible Illustration Area
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: widget.chart,
                      ),
                    ),
                  ),
                  // Footer Legend or KPI
                  widget.footer,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Card 1: Live Inventory
// ---------------------------------------------------------------------------
class _LiveInventoryCard extends StatelessWidget {
  const _LiveInventoryCard();

  @override
  Widget build(BuildContext context) {
    return _BaseFeatureCard(
      title: 'Live\nInventory',
      subtitle: 'Real-time stock visibility across all locations.',
      headerTrailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: const BoxDecoration(
              color: Color(0xFF16A34A),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            'Live',
            style: GoogleFonts.inter(
              fontSize: 10.0,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF16A34A),
            ),
          ),
        ],
      ),
      chart: Image.asset(
        AuthFeatureCards.liveInventoryAssetPath,
        key: const Key('auth_card_image_live_inventory'),
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        isAntiAlias: true,
        errorBuilder: (context, error, stackTrace) => CustomPaint(
          painter: _LiveInventoryBarChartPainter(),
          size: Size.infinite,
        ),
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: const [
          _InventoryLegendRow(
            dotColor: Color(0xFF16A34A),
            label: 'In Stock',
            count: '1,248',
          ),
          SizedBox(height: 2),
          _InventoryLegendRow(
            dotColor: Color(0xFFD97706),
            label: 'Low Stock',
            count: '86',
          ),
          SizedBox(height: 2),
          _InventoryLegendRow(
            dotColor: Color(0xFFDC2626),
            label: 'Out of Stock',
            count: '24',
          ),
        ],
      ),
    );
  }
}

class _InventoryLegendRow extends StatelessWidget {
  const _InventoryLegendRow({
    required this.dotColor,
    required this.label,
    required this.count,
  });

  final Color dotColor;
  final String label;
  final String count;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 9.0,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF5A5348),
            ),
          ),
        ),
        Text(
          count,
          style: GoogleFonts.inter(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF1B1917),
          ),
        ),
      ],
    );
  }
}

class _LiveInventoryBarChartPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const barCount = 5;
    final heights = [0.48, 0.72, 0.92, 0.58, 0.80];
    final barWidth = (size.width / (barCount * 1.8)).clamp(10.0, 18.0);
    final spacing = (size.width - (barWidth * barCount)) / (barCount - 1);

    // Subtle baseline
    final linePaint = Paint()
      ..color = const Color(0xFFEADBCE).withValues(alpha: 0.6)
      ..strokeWidth = 1.0;
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      linePaint,
    );

    for (var i = 0; i < barCount; i++) {
      final x = i * (barWidth + spacing);
      final h = size.height * heights[i];
      final y = size.height - h;

      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, barWidth, h),
        const Radius.circular(4),
      );

      final isHighlight = i == 2;
      final paint = Paint()
        ..color = isHighlight
            ? const Color(0xFFC7A76B) // Champagne Gold
            : (i == 1 || i == 4)
            ? const Color(0xFF26211C) // Dark Charcoal
            : const Color(0xFFD6C8B8); // Muted warm cream

      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ---------------------------------------------------------------------------
// Card 2: Find Deadstock
// ---------------------------------------------------------------------------
class _DeadstockCard extends StatelessWidget {
  const _DeadstockCard();

  @override
  Widget build(BuildContext context) {
    return _BaseFeatureCard(
      title: 'Find\nDeadstock',
      subtitle:
          'Identify slow-moving or ageing products before they hurt cash flow.',
      chart: Image.asset(
        AuthFeatureCards.deadstockAssetPath,
        key: const Key('auth_card_image_deadstock'),
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        isAntiAlias: true,
        errorBuilder: (context, error, stackTrace) => CustomPaint(
          painter: _DeadstockChartPainter(),
          size: Size.infinite,
        ),
      ),
      footer: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '38 Items',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 10.0,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF1B1917),
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    'Ageing stock',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF6B655B),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: 1,
              margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              color: const Color(0xFFD6C8B8).withValues(alpha: 0.7),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '₹1.8L',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 10.0,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF1B1917),
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    'Capital at risk',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF6B655B),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeadstockChartPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const bucketCount = 4;
    // Four ageing brackets: <30d (fast turn), 30-60d, 60-90d, 90d+ (deadstock alert)
    final heights = [0.82, 0.58, 0.40, 0.88];
    final barWidth = (size.width / (bucketCount * 1.7)).clamp(11.0, 20.0);
    final spacing = (size.width - (barWidth * bucketCount)) / (bucketCount - 1);

    // Subtle baseline
    final linePaint = Paint()
      ..color = const Color(0xFFEADBCE).withValues(alpha: 0.6)
      ..strokeWidth = 1.0;
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      linePaint,
    );

    final points = <Offset>[];

    for (var i = 0; i < bucketCount; i++) {
      final x = i * (barWidth + spacing);
      final h = size.height * heights[i];
      final y = size.height - h;

      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, barWidth, h),
        const Radius.circular(4),
      );

      final isDeadstock = i == 3;
      final paint = Paint()
        ..color = isDeadstock
            ? const Color(0xFFD97706) // Warm Amber Warning
            : (i == 0)
            ? const Color(0xFF26211C) // Charcoal active
            : const Color(0xFFD6C8B8); // Muted sand

      canvas.drawRRect(rect, paint);
      points.add(Offset(x + barWidth / 2, y));
    }

    // Trajectory spline
    if (points.length >= 2) {
      final path = Path()..moveTo(points[0].dx, points[0].dy);
      for (var i = 1; i < points.length; i++) {
        final prev = points[i - 1];
        final curr = points[i];
        final midX = (prev.dx + curr.dx) / 2;
        path.cubicTo(midX, prev.dy, midX, curr.dy, curr.dx, curr.dy);
      }

      final strokePaint = Paint()
        ..color = const Color(0xFFC7A76B).withValues(alpha: 0.85)
        ..strokeWidth = 1.8
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      canvas.drawPath(path, strokePaint);

      // Alert marker dot at deadstock peak
      final deadstockNode = points.last;
      canvas.drawCircle(
        deadstockNode,
        4.0,
        Paint()..color = const Color(0xFFD97706),
      );
      canvas.drawCircle(deadstockNode, 2.0, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ---------------------------------------------------------------------------
// Card 3: AI-Powered Insights
// ---------------------------------------------------------------------------
class _AiInsightsCard extends StatelessWidget {
  const _AiInsightsCard();

  @override
  Widget build(BuildContext context) {
    return _BaseFeatureCard(
      title: 'AI-Powered\nInsights',
      subtitle:
          'Forecast demand, surface opportunities and guide smarter decisions.',
      chart: Image.asset(
        AuthFeatureCards.aiInsightsAssetPath,
        key: const Key('auth_card_image_ai_insights'),
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        isAntiAlias: true,
        errorBuilder: (context, error, stackTrace) => CustomPaint(
          painter: _AiForecastChartPainter(),
          size: Size.infinite,
        ),
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome,
                size: 11,
                color: Color(0xFFB45309),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  'Smart Demand Forecast',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 9.0,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFB45309),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'Peak demand in 12 days',
            style: GoogleFonts.inter(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF1B1917),
            ),
          ),
        ],
      ),
    );
  }
}

class _AiForecastChartPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // Spline coordinates: 0.0 -> 0.55 is historical; 0.55 -> 1.0 is predictive AI projection
    final p0 = Offset(0, size.height * 0.82);
    final p1 = Offset(size.width * 0.28, size.height * 0.62);
    final p2 = Offset(size.width * 0.55, size.height * 0.52);
    final p3 = Offset(size.width * 0.78, size.height * 0.32);
    final p4 = Offset(size.width, size.height * 0.14);

    // Historic trajectory (solid curve)
    final historicPath = Path()..moveTo(p0.dx, p0.dy);
    final midX1 = (p0.dx + p1.dx) / 2;
    historicPath.cubicTo(midX1, p0.dy, midX1, p1.dy, p1.dx, p1.dy);
    final midX2 = (p1.dx + p2.dx) / 2;
    historicPath.cubicTo(midX2, p1.dy, midX2, p2.dy, p2.dx, p2.dy);

    final historicPaint = Paint()
      ..color = const Color(0xFF26211C)
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(historicPath, historicPaint);

    // Forecast trajectory (golden curve)
    final forecastPath = Path()..moveTo(p2.dx, p2.dy);
    final midX3 = (p2.dx + p3.dx) / 2;
    forecastPath.cubicTo(midX3, p2.dy, midX3, p3.dy, p3.dx, p3.dy);
    final midX4 = (p3.dx + p4.dx) / 2;
    forecastPath.cubicTo(midX4, p3.dy, midX4, p4.dy, p4.dx, p4.dy);

    // Soft projection fill under forecast
    final fillPath = Path.from(forecastPath)
      ..lineTo(size.width, size.height)
      ..lineTo(p2.dx, size.height)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFFC7A76B).withValues(alpha: 0.30),
          const Color(0xFFC7A76B).withValues(alpha: 0.02),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    final forecastPaint = Paint()
      ..color = const Color(0xFFC7A76B)
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(forecastPath, forecastPaint);

    // Mid transition node
    canvas.drawCircle(p2, 3.2, Paint()..color = const Color(0xFF26211C));
    canvas.drawCircle(p2, 1.8, Paint()..color = Colors.white);

    // Glowing predictive peak node
    canvas.drawCircle(
      p4,
      5.0,
      Paint()..color = const Color(0xFFC7A76B).withValues(alpha: 0.35),
    );
    canvas.drawCircle(p4, 3.5, Paint()..color = const Color(0xFF1B1917));
    canvas.drawCircle(p4, 2.0, Paint()..color = const Color(0xFFF6F1EA));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
