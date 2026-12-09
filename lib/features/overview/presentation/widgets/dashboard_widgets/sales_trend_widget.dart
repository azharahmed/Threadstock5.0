// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

/// Clean, minimal Sales Trend chart widget with 7D, 30D, 90D period selection
/// and interactive mouse hover tooltips for sales + returns.
class SalesTrendWidget extends StatefulWidget {
  final List<Map<String, dynamic>> points;
  final String selectedTab;
  final ValueChanged<String>? onTabChanged;
  final String currencySymbol;

  const SalesTrendWidget({
    super.key,
    required this.points,
    this.selectedTab = '7D',
    this.onTabChanged,
    this.currencySymbol = '₹',
  });

  @override
  State<SalesTrendWidget> createState() => _SalesTrendWidgetState();
}

class _SalesTrendWidgetState extends State<SalesTrendWidget> {
  int? _hoveredIndex;

  bool get _hasSalesData => widget.points.any(
    (p) =>
        (p['amountCents'] as num? ?? 0) > 0 ||
        (p['gross_sales_minor'] as num? ?? 0) > 0 ||
        (p['net_sales_minor'] as num? ?? 0) > 0 ||
        (p['total_collected_minor'] as num? ?? 0) > 0,
  );

  String _formatMoney(int amountMinor) {
    final currencyFormat = NumberFormat.currency(
      locale: 'en_IN',
      symbol: widget.currencySymbol,
      decimalDigits: 0,
    );
    return currencyFormat.format(amountMinor.abs() / 100.0);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      constraints: const BoxConstraints(minHeight: 290),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row with tabs
          LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 420;
              final titleSection = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBF8F4),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE5DACD)),
                    ),
                    child: const Icon(
                      Icons.show_chart_rounded,
                      size: 18,
                      color: Color(0xFFBA8A55),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sales Trend',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF1E1C1A),
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          'Revenue trajectory over time',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );

              final tabsSection = Row(
                mainAxisSize: MainAxisSize.min,
                children: ['7D', '30D', '90D'].map((tab) {
                  final isSelected = tab == widget.selectedTab;
                  return InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => widget.onTabChanged?.call(tab),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      margin: const EdgeInsets.only(left: 4),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? const Color(0xFF1E1C1A)
                            : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        tab,
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: isSelected
                              ? Colors.white
                              : const Color(0xFF4B5563),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              );

              if (isCompact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    titleSection,
                    const SizedBox(height: 10),
                    tabsSection,
                  ],
                );
              }

              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(child: titleSection),
                  const SizedBox(width: 8),
                  tabsSection,
                ],
              );
            },
          ),
          const SizedBox(height: 18),

          // Chart or Empty State
          if (!_hasSalesData)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(
                        color: Color(0xFFFBF8F4),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.show_chart_rounded,
                        size: 22,
                        color: Color(0xFFBA8A55),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No sales data yet',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF181513),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Sales trends will populate as transactions occur.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            LayoutBuilder(
              builder: (context, constraints) {
                final totalWidth = constraints.maxWidth;
                const paddingLeft = 10.0;
                const paddingRight = 10.0;
                final chartWidth = totalWidth - paddingLeft - paddingRight;

                return MouseRegion(
                  onHover: (event) {
                    if (widget.points.isEmpty) return;
                    final stepX = widget.points.length > 1
                        ? chartWidth / (widget.points.length - 1)
                        : 0.0;
                    final localX = (event.localPosition.dx - paddingLeft).clamp(
                      0.0,
                      chartWidth,
                    );
                    final idx = stepX > 0
                        ? (localX / stepX).round().clamp(
                            0,
                            widget.points.length - 1,
                          )
                        : 0;

                    setState(() {
                      _hoveredIndex = idx;
                    });
                  },
                  onExit: (_) {
                    setState(() {
                      _hoveredIndex = null;
                    });
                  },
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      SizedBox(
                        height: 180,
                        width: double.infinity,
                        child: CustomPaint(
                          painter: _SalesChartPainter(
                            points: widget.points,
                            currencySymbol: widget.currencySymbol,
                            hoveredIndex: _hoveredIndex,
                          ),
                        ),
                      ),
                      if (_hoveredIndex != null &&
                          _hoveredIndex! >= 0 &&
                          _hoveredIndex! < widget.points.length)
                        _buildHoverTooltip(
                          widget.points[_hoveredIndex!],
                          totalWidth,
                          stepX: widget.points.length > 1
                              ? chartWidth / (widget.points.length - 1)
                              : 0.0,
                          paddingLeft: paddingLeft,
                        ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: _buildChartLabels(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHoverTooltip(
    Map<String, dynamic> point,
    double totalWidth, {
    required double stepX,
    required double paddingLeft,
  }) {
    final date = point['date'] as String? ?? '';
    final grossMinor =
        (point['gross_sales_minor'] as num?)?.toInt() ??
        (((point['amount'] as num?)?.toDouble() ?? 0.0) * 100).round();
    final returnsMinor =
        (point['returns_subtotal_minor'] as num?)?.toInt() ?? 0;
    final netSalesMinor =
        (point['net_sales_minor'] as num?)?.toInt() ??
        (grossMinor - returnsMinor);
    final ordersCount =
        (point['orders_count'] as num?)?.toInt() ??
        (point['orders'] as num?)?.toInt() ??
        (point['order_count'] as num?)?.toInt() ??
        0;

    final targetX = paddingLeft + ((_hoveredIndex ?? 0) * stepX);
    const tooltipWidth = 190.0;
    final leftPos = (targetX - (tooltipWidth / 2)).clamp(
      8.0,
      totalWidth - tooltipWidth - 8.0,
    );

    return Positioned(
      left: leftPos,
      top: 6,
      child: IgnorePointer(
        child: Container(
          width: tooltipWidth,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF1E1C1A),
            borderRadius: BorderRadius.circular(8),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 12,
                offset: Offset(0, 4),
              ),
            ],
            border: Border.all(color: const Color(0xFF383531), width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                date,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFFFAF7F2),
                ),
              ),
              const SizedBox(height: 6),
              _buildTooltipRow('Gross Sales', _formatMoney(grossMinor)),
              if (returnsMinor > 0)
                _buildTooltipRow(
                  'Returns',
                  '-${_formatMoney(returnsMinor)}',
                  isReturn: true,
                ),
              _buildTooltipRow(
                'Net Sales',
                _formatMoney(netSalesMinor),
                isHighlight: true,
              ),
              if (ordersCount > 0) _buildTooltipRow('Orders', '$ordersCount'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTooltipRow(
    String label,
    String value, {
    bool isReturn = false,
    bool isHighlight = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 11,
                color: isHighlight
                    ? const Color(0xFFE5DACD)
                    : const Color(0xFF9CA3AF),
                fontWeight: isHighlight ? FontWeight.w600 : FontWeight.w400,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: isHighlight ? FontWeight.w700 : FontWeight.w500,
              color: isReturn
                  ? const Color(0xFFF87171)
                  : (isHighlight ? const Color(0xFFFAF7F2) : Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildChartLabels() {
    if (widget.points.isEmpty) return const [];
    List<String> labels;
    if (widget.points.length <= 7) {
      labels = widget.points.map((p) => p['date'] as String? ?? '').toList();
    } else {
      const int targetCount = 7;
      final step = (widget.points.length - 1) / (targetCount - 1);
      labels = [
        for (int i = 0; i < targetCount; i++)
          widget.points[(i * step).round()]['date'] as String? ?? '',
      ];
    }

    return labels.map((day) {
      return Text(
        day,
        style: GoogleFonts.inter(
          fontSize: 11,
          color: const Color(0xFF94A3B8),
          fontWeight: FontWeight.w400,
        ),
      );
    }).toList();
  }
}

class _SalesChartPainter extends CustomPainter {
  final List<Map<String, dynamic>> points;
  final String currencySymbol;
  final int? hoveredIndex;

  _SalesChartPainter({
    this.points = const [],
    this.currencySymbol = '₹',
    this.hoveredIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const double paddingBottom = 16.0;
    const double paddingTop = 20.0;
    const double paddingLeft = 10.0;
    const double paddingRight = 10.0;

    final chartWidth = size.width - paddingLeft - paddingRight;
    final chartHeight = size.height - paddingTop - paddingBottom;

    if (chartWidth <= 0 || chartHeight <= 0) return;

    // 1. Grid Lines
    final gridPaint = Paint()
      ..color = const Color(0xFFF1F5F9)
      ..strokeWidth = 1.0;

    for (int i = 0; i <= 3; i++) {
      final y = paddingTop + chartHeight * (i / 3.0);
      canvas.drawLine(
        Offset(paddingLeft, y),
        Offset(size.width - paddingRight, y),
        gridPaint,
      );
    }

    if (points.isEmpty) return;

    // 2. Compute Max Value based on Net Sales (primary line metric)
    double maxVal = 0.0;
    for (final p in points) {
      final netMinor = (p['net_sales_minor'] as num?)?.toDouble();
      final val = netMinor != null
          ? (netMinor / 100.0)
          : ((p['amount'] as num?)?.toDouble() ?? 0.0);
      if (val > maxVal) maxVal = val;
    }

    final double effectiveMax = maxVal > 0 ? maxVal * 1.18 : 1000.0;

    // 3. Compute Coordinates
    final stepX = points.length > 1 ? chartWidth / (points.length - 1) : 0.0;
    final List<Offset> offsets = [];

    for (int i = 0; i < points.length; i++) {
      final x = paddingLeft + (i * stepX);
      final netMinor = (points[i]['net_sales_minor'] as num?)?.toDouble();
      final rawAmount = netMinor != null
          ? (netMinor / 100.0)
          : ((points[i]['amount'] as num?)?.toDouble() ?? 0.0);
      final normalized = (rawAmount / effectiveMax).clamp(0.0, 1.0);
      final y = paddingTop + chartHeight * (1.0 - normalized);
      offsets.add(Offset(x, y));
    }

    // 4. Fill Gradient Area
    if (offsets.isNotEmpty) {
      final fillPath = Path()..moveTo(offsets.first.dx, offsets.first.dy);
      for (int i = 1; i < offsets.length; i++) {
        fillPath.lineTo(offsets[i].dx, offsets[i].dy);
      }
      fillPath.lineTo(offsets.last.dx, size.height - paddingBottom);
      fillPath.lineTo(offsets.first.dx, size.height - paddingBottom);
      fillPath.close();

      final fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFFBA8A55).withOpacity(0.18),
            const Color(0xFFBA8A55).withOpacity(0.01),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
        ..style = PaintingStyle.fill;

      canvas.drawPath(fillPath, fillPaint);

      // 5. Stroke Path
      final strokePath = Path()..moveTo(offsets.first.dx, offsets.first.dy);
      for (int i = 1; i < offsets.length; i++) {
        strokePath.lineTo(offsets[i].dx, offsets[i].dy);
      }

      final strokePaint = Paint()
        ..color = const Color(0xFFBA8A55)
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      canvas.drawPath(strokePath, strokePaint);

      // 6. Hover indicator line and dot
      if (hoveredIndex != null &&
          hoveredIndex! >= 0 &&
          hoveredIndex! < offsets.length) {
        final hoveredOffset = offsets[hoveredIndex!];

        // Vertical indicator line
        final linePaint = Paint()
          ..color = const Color(0xFFBA8A55).withOpacity(0.4)
          ..strokeWidth = 1.2
          ..style = PaintingStyle.stroke;

        canvas.drawLine(
          Offset(hoveredOffset.dx, paddingTop),
          Offset(hoveredOffset.dx, size.height - paddingBottom),
          linePaint,
        );

        // Highlight circle
        canvas.drawCircle(
          hoveredOffset,
          5.5,
          Paint()
            ..color = const Color(0xFFBA8A55)
            ..style = PaintingStyle.fill,
        );
        canvas.drawCircle(
          hoveredOffset,
          3.0,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.fill,
        );
      } else {
        // Dot on Last Point when no hover
        final last = offsets.last;
        canvas.drawCircle(
          last,
          4.0,
          Paint()
            ..color = const Color(0xFFBA8A55)
            ..style = PaintingStyle.fill,
        );
        canvas.drawCircle(
          last,
          2.0,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.fill,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SalesChartPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.currencySymbol != currencySymbol ||
        oldDelegate.hoveredIndex != hoveredIndex;
  }
}
