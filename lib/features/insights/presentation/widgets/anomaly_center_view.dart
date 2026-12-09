// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AnomalyCenterView extends StatelessWidget {
  const AnomalyCenterView({
    super.key,
    this.onNavigateToInventory,
    this.onNavigateToAutomations,
    this.onLaunchDeepInvestigation,
  });

  final VoidCallback? onNavigateToInventory;
  final VoidCallback? onNavigateToAutomations;
  final VoidCallback? onLaunchDeepInvestigation;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Anomaly Center',
                    style: GoogleFonts.inter(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181512),
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Real-time discrepancy detection and loss-prevention telemetry.',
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
                    Icons.sensors_off_outlined,
                    size: 28,
                    color: Color(0xFF8D6433),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Discrepancy Detection Not Configured',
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
                    'Continuous automated anomaly detection and real-time ledger variance telemetry are currently offline for this tenant. Anomaly rules must be configured and deployed via Automation Engine before discrepancy alerts can be reported.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF6B6358),
                      height: 1.45,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (onNavigateToInventory != null)
                      OutlinedButton.icon(
                        onPressed: onNavigateToInventory,
                        icon: const Icon(Icons.inventory_2_outlined, size: 16),
                        label: Text(
                          'Inspect Stock Balances',
                          style: GoogleFonts.inter(fontSize: 13),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF181512),
                          side: const BorderSide(color: Color(0xFFE5DACD)),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                        ),
                      ),
                    if (onNavigateToInventory != null && onNavigateToAutomations != null)
                      const SizedBox(width: 12),
                    if (onNavigateToAutomations != null)
                      ElevatedButton.icon(
                        onPressed: onNavigateToAutomations,
                        icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                        label: Text(
                          'View Automation Rules',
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
              ],
            ),
          ),
        ],
      ),
    );
  }
}
