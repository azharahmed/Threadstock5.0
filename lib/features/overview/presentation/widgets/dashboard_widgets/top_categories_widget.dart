// ignore_for_file: deprecated_member_use
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Top Categories widget showing ranked category distribution.
class TopCategoriesWidget extends StatelessWidget {
  final List<Map<String, dynamic>> categories;

  const TopCategoriesWidget({super.key, required this.categories});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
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
                  Icons.pie_chart_outline_rounded,
                  size: 18,
                  color: Color(0xFFBA8A55),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Top Categories',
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
                      'Sales share • Last 30 days',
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
          ),
          const SizedBox(height: 16),

          Builder(
            builder: (context) {
              final totalPositive = categories.fold<double>(
                0.0,
                (sum, c) => sum + ((c['count'] as num?)?.toDouble() ?? 0.0),
              );

              if (categories.isEmpty || totalPositive <= 0) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: const BoxDecoration(
                            color: Color(0xFFFBF8F4),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.pie_chart_outline_rounded,
                            size: 20,
                            color: Color(0xFFBA8A55),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'No category sales in this period',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF181513),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Sales will appear by category once orders are completed.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            color: const Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final topPercent = categories.isNotEmpty
                  ? (categories.first['percent'] as String? ?? '0%')
                  : '0%';

              return Row(
                children: [
                  SizedBox(
                    width: 80,
                    height: 80,
                    child: CustomPaint(
                      painter: _CategoryDonutPainter(categories),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              topPercent,
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF111827),
                                height: 1.1,
                              ),
                            ),
                            Text(
                              'Top share',
                              style: GoogleFonts.inter(
                                fontSize: 9,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF6B7280),
                                height: 1.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: categories.take(4).toList().asMap().entries.map((entry) {
                        final c = entry.value;
                        final count = (c['count'] as num?)?.toDouble() ?? 0.0;
                        final palette = _CategoryDonutPainter.palette;
                        final color = count > 0
                            ? palette[entry.key % palette.length]
                            : const Color(0xFFD5C9BC);
                        return _buildCategoryLegendItem(
                          c['name'] as String? ?? '',
                          c['percent'] as String? ?? '0%',
                          color,
                        );
                      }).toList(),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryLegendItem(String label, String percent, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Text(
            percent,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1E293B),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryDonutPainter extends CustomPainter {
  final List<Map<String, dynamic>> categories;

  _CategoryDonutPainter(this.categories);

  static const List<Color> palette = [
    Color(0xFFBA8A55), // ThreadStock Gold
    Color(0xFFD97706), // Amber
    Color(0xFF8C5E33), // Cognac
    Color(0xFF059669), // Emerald
    Color(0xFF2563EB), // Blue
    Color(0xFF7C3AED), // Purple
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 5;
    const strokeWidth = 9.0;

    final positive = <Map<String, dynamic>>[];
    double totalPositive = 0.0;
    for (final c in categories) {
      final count = (c['count'] as num?)?.toDouble() ?? 0.0;
      if (count > 0) {
        positive.add(c);
        totalPositive += count;
      }
    }

    if (totalPositive <= 0) {
      final trackPaint = Paint()
        ..color = const Color(0xFFF1EADF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth;
      canvas.drawCircle(center, radius, trackPaint);
      return;
    }

    if (positive.length == 1) {
      final paint = Paint()
        ..color = palette[0]
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi,
        false,
        paint,
      );
      return;
    }

    double startAngle = -math.pi / 2;
    for (int i = 0; i < positive.length; i++) {
      final c = positive[i];
      final count = (c['count'] as num?)?.toDouble() ?? 0.0;
      final sweepAngle = (count / totalPositive) * 2 * math.pi;
      final color = palette[i % palette.length];

      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        sweepAngle,
        false,
        paint,
      );
      startAngle += sweepAngle;
    }
  }

  @override
  bool shouldRepaint(covariant _CategoryDonutPainter oldDelegate) {
    return oldDelegate.categories != categories;
  }
}
