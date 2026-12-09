import 'package:flutter/material.dart';
import 'supplier.dart';

/// Represents a single recent purchase order summary for a supplier.
class SupplierRecentOrder {
  final String id;
  final String poNumber;
  final String status;
  final String rawStatus;
  final String date;
  final int totalUnits;
  final int totalAmountCents;
  final Color statusBg;
  final Color statusColor;

  const SupplierRecentOrder({
    required this.id,
    required this.poNumber,
    required this.status,
    required this.rawStatus,
    required this.date,
    this.totalUnits = 0,
    this.totalAmountCents = 0,
    this.statusBg = const Color(0xFFF1F5F9),
    this.statusColor = const Color(0xFF64748B),
  });

  String get formattedUnits => totalUnits == 1 ? '1 unit' : '$totalUnits units';

  String get formattedTotal {
    final amount = totalAmountCents / 100;
    if (amount >= 10000000) {
      return '₹${(amount / 10000000).toStringAsFixed(1)}Cr';
    }
    if (amount >= 100000) {
      return '₹${(amount / 100000).toStringAsFixed(1)}L';
    }
    if (amount == amount.roundToDouble()) {
      return '₹${amount.toInt()}';
    }
    return '₹${amount.toStringAsFixed(2)}';
  }

  static (Color bg, Color text) resolveStatusColors(String rawStatus) {
    final normalized = rawStatus.trim().toLowerCase().replaceAll(' ', '_');
    switch (normalized) {
      case 'draft':
        return (const Color(0xFFF5F1EB), const Color(0xFF6B6358));
      case 'awaiting_approval':
      case 'pending_approval':
      case 'pending':
        return (const Color(0xFFFBF4E6), const Color(0xFF9A6B2F));
      case 'ordered':
        return (const Color(0xFFEBF2FA), const Color(0xFF2C5E8A));
      case 'in_transit':
        return (const Color(0xFFF0EDF8), const Color(0xFF654FA0));
      case 'partially_received':
        return (const Color(0xFFFFF3E6), const Color(0xFFB56A18));
      case 'received':
        return (const Color(0xFFEBF7EE), const Color(0xFF236E3F));
      case 'cancelled':
      case 'rejected':
        return (const Color(0xFFFBF0EF), const Color(0xFFA6392D));
      default:
        return (const Color(0xFFF1F5F9), const Color(0xFF64748B));
    }
  }

  static String formatDisplayStatus(String rawStatus) {
    final normalized = rawStatus.trim().toLowerCase().replaceAll(' ', '_');
    switch (normalized) {
      case 'draft':
        return 'Draft';
      case 'awaiting_approval':
      case 'pending_approval':
      case 'pending':
        return 'Awaiting Approval';
      case 'ordered':
        return 'Ordered';
      case 'in_transit':
        return 'In Transit';
      case 'partially_received':
        return 'Partially Received';
      case 'received':
        return 'Received';
      case 'cancelled':
      case 'rejected':
        return 'Cancelled';
      default:
        return rawStatus.isEmpty ? '—' : rawStatus;
    }
  }
}

/// Typed supplier summary model shared across Directory table and Selected Partner details panel.
class SupplierSummary {
  final Supplier supplier;
  final int activePoCount;
  final int totalPoCount;
  final int receivedPoCount;
  final double? rating;
  final String ratingStatus;
  final bool preferred;
  final String leadTime;
  final List<SupplierRecentOrder> recentOrders;

  const SupplierSummary({
    required this.supplier,
    required this.activePoCount,
    required this.totalPoCount,
    required this.receivedPoCount,
    this.rating,
    this.ratingStatus = 'Not rated',
    this.preferred = false,
    this.leadTime = '—',
    this.recentOrders = const [],
  });

  String get activePosLabel => '$activePoCount Active';

  /// Canonical active purchasing statuses:
  /// awaiting_approval, ordered, in_transit, partially_received
  /// Do NOT count: draft, received, cancelled
  static const Set<String> canonicalActiveStatuses = {
    'awaiting_approval',
    'pending_approval',
    'pending',
    'ordered',
    'in_transit',
    'partially_received',
  };

  static const Set<String> canonicalInactiveStatuses = {
    'draft',
    'received',
    'cancelled',
    'rejected',
  };

  static bool isStatusActive(String? status) {
    if (status == null) return false;
    final normalized = status.trim().toLowerCase().replaceAll(' ', '_');
    return canonicalActiveStatuses.contains(normalized);
  }

  static bool isStatusReceived(String? status) {
    if (status == null) return false;
    final normalized = status.trim().toLowerCase().replaceAll(' ', '_');
    return normalized == 'received';
  }

  /// Builds a [SupplierSummary] by aggregating real purchase order rows for the given [supplier].
  static SupplierSummary fromSupplierAndOrders({
    required Supplier supplier,
    required List<Map<String, dynamic>> orders,
  }) {
    final supplierOrders = orders.where((po) {
      final suppObj = po['suppliers'] as Map<String, dynamic>?;
      final suppId = suppObj?['id']?.toString() ?? po['supplier_id']?.toString() ?? '';
      return suppId == supplier.id;
    }).toList();

    int activeCount = 0;
    int receivedCount = 0;
    final recentOrders = <SupplierRecentOrder>[];

    for (final po in supplierOrders) {
      final rawStatus = (po['status'] as String? ?? 'draft').trim();
      if (isStatusActive(rawStatus)) {
        activeCount++;
      } else if (isStatusReceived(rawStatus)) {
        receivedCount++;
      }

      final poId = po['id']?.toString() ?? '';
      final poNum = po['po_number']?.toString() ??
          (poId.isNotEmpty ? 'PO-${poId.substring(0, 8).toUpperCase()}' : '—');
      final createdAtStr = po['created_at']?.toString() ?? '';
      final date = createdAtStr.contains('T')
          ? createdAtStr.split('T').first
          : createdAtStr;

      final lines = (po['lines'] as List?) ??
          (po['purchase_order_lines'] as List?) ??
          [];
      int units = 0;
      for (final line in lines) {
        if (line is Map) {
          units += (line['quantity'] as num?)?.toInt() ?? 0;
        }
      }

      final totalCents = (po['total_amount_cents'] as num?)?.toInt() ?? 0;
      final displayStatus = SupplierRecentOrder.formatDisplayStatus(rawStatus);
      final (bg, textColor) = SupplierRecentOrder.resolveStatusColors(rawStatus);

      recentOrders.add(
        SupplierRecentOrder(
          id: poId,
          poNumber: poNum,
          status: displayStatus,
          rawStatus: rawStatus,
          date: date.isNotEmpty ? date : '—',
          totalUnits: units,
          totalAmountCents: totalCents,
          statusBg: bg,
          statusColor: textColor,
        ),
      );
    }

    return SupplierSummary(
      supplier: supplier,
      activePoCount: activeCount,
      totalPoCount: supplierOrders.length,
      receivedPoCount: receivedCount,
      rating: null,
      ratingStatus: 'Not rated',
      preferred: false,
      leadTime: '—',
      recentOrders: recentOrders,
    );
  }
}
