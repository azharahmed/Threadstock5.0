// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class ShrinkageInvestigationView extends StatelessWidget {
  const ShrinkageInvestigationView({
    super.key,
    this.onBackToAnomalies,
    this.onNavigateToInventory,
    this.onNavigateToAutomations,
  });

  final VoidCallback? onBackToAnomalies;
  final VoidCallback? onNavigateToInventory;
  final VoidCallback? onNavigateToAutomations;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Header with back button
          Row(
            children: [
              if (onBackToAnomalies != null)
                IconButton(
                  onPressed: onBackToAnomalies,
                  icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF181512)),
                  tooltip: 'Back to Anomalies',
                ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Shrinkage Investigation',
                    style: GoogleFonts.inter(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181512),
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Root-cause reconciliation of physical inventory count variances.',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      color: const Color(0xFF6E665A),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 24),

          // 2. Truthful Honest State Card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFEADBCA)),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF4EA),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFEADBCA)),
                  ),
                  child: const Icon(
                    Icons.pending_actions_outlined,
                    size: 28,
                    color: Color(0xFF946A36),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Shrinkage Tracking Unavailable',
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181512),
                  ),
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Text(
                    'Physical stocktake reconciliation and discrepancy investigation workflows are not currently connected to live cycle count ledgers. Conduct a physical inventory audit in Inventory to identify book-to-physical variances.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF6B6358),
                      height: 1.45,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                if (onNavigateToInventory != null)
                  ElevatedButton.icon(
                    onPressed: onNavigateToInventory,
                    icon: const Icon(Icons.inventory_2_outlined, size: 16),
                    label: Text(
                      'Return to Inventory',
                      style: GoogleFonts.inter(fontSize: 13),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF181512),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
