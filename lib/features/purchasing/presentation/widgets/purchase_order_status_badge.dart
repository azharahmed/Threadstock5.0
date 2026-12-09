import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Reusable status badge for Purchase Orders supporting all 7 lifecycle statuses:
/// - draft
/// - awaiting_approval
/// - ordered
/// - in_transit
/// - partially_received
/// - received
/// - cancelled
class PurchaseOrderStatusBadge extends StatelessWidget {
  const PurchaseOrderStatusBadge({
    super.key,
    required this.status,
    this.textStyle,
    this.padding,
  });

  final String status;
  final TextStyle? textStyle;
  final EdgeInsetsGeometry? padding;

  static (String label, Color bg, Color text, Color border) _resolveStatus(
    String raw,
  ) {
    final normalized = raw.trim().toLowerCase().replaceAll(' ', '_');
    switch (normalized) {
      case 'draft':
        return (
          'Draft',
          const Color(0xFFF5F1EB),
          const Color(0xFF6B6358),
          const Color(0xFFE2D9CC),
        );
      case 'awaiting_approval':
      case 'pending_approval':
      case 'pending':
        return (
          'Awaiting Approval',
          const Color(0xFFFBF4E6),
          const Color(0xFF9A6B2F),
          const Color(0xFFEED8B5),
        );
      case 'ordered':
        return (
          'Ordered',
          const Color(0xFFEBF2FA),
          const Color(0xFF2C5E8A),
          const Color(0xFFC7DDF0),
        );
      case 'in_transit':
        return (
          'In Transit',
          const Color(0xFFF0EDF8),
          const Color(0xFF654FA0),
          const Color(0xFFDCD4F0),
        );
      case 'partially_received':
        return (
          'Partially Received',
          const Color(0xFFFFF3E6),
          const Color(0xFFB56A18),
          const Color(0xFFF7D8B5),
        );
      case 'received':
        return (
          'Received',
          const Color(0xFFEBF7EE),
          const Color(0xFF236E3F),
          const Color(0xFFBEE4C8),
        );
      case 'cancelled':
      case 'rejected':
        return (
          'Cancelled',
          const Color(0xFFFBF0EF),
          const Color(0xFFA6392D),
          const Color(0xFFF0CAC5),
        );
      default:
        final formatted = raw
            .replaceAll('_', ' ')
            .split(' ')
            .map(
              (w) =>
                  w.isNotEmpty ? '${w[0].toUpperCase()}${w.substring(1)}' : w,
            )
            .join(' ');
        return (
          formatted.isEmpty ? '—' : formatted,
          const Color(0xFFF5F1EB),
          const Color(0xFF6B6358),
          const Color(0xFFE2D9CC),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final (label, bg, textColor, border) = _resolveStatus(status);

    return Container(
      padding:
          padding ?? const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border, width: 1.0),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style:
            textStyle ??
            GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: textColor,
              letterSpacing: 0.1,
            ),
      ),
    );
  }
}
