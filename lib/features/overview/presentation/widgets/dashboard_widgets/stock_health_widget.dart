// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Stock Health widget breaking down active SKU availability.
class StockHealthWidget extends StatelessWidget {
  final Map<String, int> stockHealth;
  final Map<String, String> stockHealthPercentages;
  final Map<String, double> stockHealthRatios;
  final String? locationName;
  final bool hasInventory;

  const StockHealthWidget({
    super.key,
    required this.stockHealth,
    required this.stockHealthPercentages,
    required this.stockHealthRatios,
    this.locationName,
    this.hasInventory = false,
  });

  @override
  Widget build(BuildContext context) {
    final scope = (locationName != null && locationName!.isNotEmpty)
        ? locationName!
        : 'All Locations';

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
                  Icons.health_and_safety_outlined,
                  size: 18,
                  color: Color(0xFFBA8A55),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Stock Health',
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF1E1C1A),
                          ),
                        ),
                        if (scope.isNotEmpty) ...[
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              '— $scope',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF94A3B8),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 1),
                    Text(
                      'SKU availability • $scope',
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

          if (!hasInventory)
            Padding(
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
                        Icons.inventory_2_outlined,
                        size: 20,
                        color: Color(0xFFBA8A55),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'No inventory data yet',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF181513),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Metrics update as inventory is received.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            _buildHealthRow(
              label: 'In Stock',
              count: stockHealth['inStock'] ?? 0,
              percent: stockHealthPercentages['inStock'] ?? '0%',
              ratio: stockHealthRatios['inStock'] ?? 0.0,
              color: const Color(0xFF047857),
            ),
            const SizedBox(height: 12),
            _buildHealthRow(
              label: 'Low Stock',
              count: stockHealth['lowStock'] ?? 0,
              percent: stockHealthPercentages['lowStock'] ?? '0%',
              ratio: stockHealthRatios['lowStock'] ?? 0.0,
              color: const Color(0xFFD97706),
            ),
            const SizedBox(height: 12),
            Tooltip(
              message:
                  'Active tracked SKUs with zero available units at the selected location.',
              child: _buildHealthRow(
                label: 'Out of Stock',
                count: stockHealth['outOfStock'] ?? 0,
                percent: stockHealthPercentages['outOfStock'] ?? '0%',
                ratio: stockHealthRatios['outOfStock'] ?? 0.0,
                color: const Color(0xFFDC2626),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHealthRow({
    required String label,
    required int count,
    required String percent,
    required double ratio,
    required Color color,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF4B5563),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Text(
                  count > 0 ? '$count SKUs' : '0',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1F2937),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  percent,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: ratio.clamp(0.0, 1.0),
            minHeight: 6,
            backgroundColor: const Color(0xFFF1F5F9),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}
