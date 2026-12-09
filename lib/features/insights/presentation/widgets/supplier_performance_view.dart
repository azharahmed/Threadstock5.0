// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class SupplierPerformanceView extends StatelessWidget {
  final VoidCallback? onNavigateToPurchasing;
  final VoidCallback? onNavigateToSuppliers;

  const SupplierPerformanceView({
    super.key,
    this.onNavigateToPurchasing,
    this.onNavigateToSuppliers,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Header
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Supplier Performance',
                    style: GoogleFonts.inter(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181512),
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Vendor lead times, fulfillment reliability, and receiving defect rates.',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF6E665A),
                    ),
                  ),
                ],
              ),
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
                  Icons.local_shipping_outlined,
                  size: 28,
                  color: Color(0xFF946A36),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Analytics unavailable',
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
                  'Automated vendor scorecard calculations require historical purchase orders with completed receiving inspections and lead-time timestamps to generate fulfillment ratings.',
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
                  if (onNavigateToPurchasing != null)
                    OutlinedButton.icon(
                      onPressed: onNavigateToPurchasing,
                      icon: const Icon(Icons.shopping_bag_outlined, size: 16),
                      label: Text(
                        'View Purchase Orders',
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
                  if (onNavigateToPurchasing != null && onNavigateToSuppliers != null)
                    const SizedBox(width: 12),
                  if (onNavigateToSuppliers != null)
                    ElevatedButton.icon(
                      onPressed: onNavigateToSuppliers,
                      icon: const Icon(Icons.business_outlined, size: 16),
                      label: Text(
                        'Supplier Directory',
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
    );
  }
}
