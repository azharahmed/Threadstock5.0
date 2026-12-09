import '../exceptions/purchasing_exceptions.dart';
import 'purchase_order_line_detail.dart';

/// Authoritative domain model representing a Purchase Order with lines and relations.
class PurchaseOrderDetail {
  final String id;
  final String poNumber;
  final String businessId;
  final String? supplierId;
  final String? supplierName;
  final String? destinationLocationId;
  final String? destinationLocationName;
  final String status;
  final String? expectedDeliveryDate;
  final String? reference;
  final String? notes;
  final int totalAmountCents;
  final String? createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final List<PurchaseOrderLineDetail> lines;

  PurchaseOrderDetail({
    required this.id,
    required this.poNumber,
    required this.businessId,
    this.supplierId,
    this.supplierName,
    this.destinationLocationId,
    this.destinationLocationName,
    required this.status,
    this.expectedDeliveryDate,
    this.reference,
    this.notes,
    required this.totalAmountCents,
    this.createdBy,
    this.createdAt,
    this.updatedAt,
    required this.lines,
  }) {
    if (id.isEmpty) {
      throw const PurchasingDataValidationException(
        userMessage: 'Purchase order ID cannot be empty.',
      );
    }
    if (poNumber.isEmpty) {
      throw const PurchasingDataValidationException(
        userMessage: 'Purchase order number cannot be empty.',
      );
    }
    if (businessId.isEmpty) {
      throw const PurchasingDataValidationException(
        userMessage: 'Business ID cannot be empty.',
      );
    }
    if (totalAmountCents < 0) {
      throw PurchasingDataValidationException(
        userMessage:
            'Total amount cents cannot be negative (got $totalAmountCents).',
      );
    }
  }

  int get totalOrderedQuantity =>
      lines.fold(0, (sum, l) => sum + l.orderedQuantity);

  int get totalReceivedQuantity =>
      lines.fold(0, (sum, l) => sum + l.receivedQuantity);

  int get totalRemainingQuantity =>
      lines.fold(0, (sum, l) => sum + l.remainingQuantity);

  bool get isFullyReceived =>
      lines.isNotEmpty && lines.every((l) => l.remainingQuantity == 0);

  bool get isReceivable =>
      status == 'ordered' ||
      status == 'in_transit' ||
      status == 'partially_received';

  factory PurchaseOrderDetail.fromJson(
    Map<String, dynamic> json, {
    String? supplierName,
    String? destinationLocationName,
    String? createdBy,
    List<PurchaseOrderLineDetail>? resolvedLines,
  }) {
    final id = json['id']?.toString() ?? '';
    final poNumber = json['po_number']?.toString() ?? '';
    final businessId = json['business_id']?.toString() ?? '';
    final status = json['status']?.toString() ?? 'draft';
    final totalAmount = (json['total_amount_cents'] as num?)?.toInt() ?? 0;

    DateTime? parseDate(dynamic val) {
      if (val == null) return null;
      try {
        return DateTime.parse(val.toString());
      } catch (_) {
        return null;
      }
    }

    final resolvedCreator = createdBy ??
        (json['profiles'] is Map
            ? json['profiles']['full_name']?.toString()
            : null) ??
        json['created_by_name']?.toString() ??
        (json['created_by'] != null &&
                !json['created_by'].toString().contains('-')
            ? json['created_by']?.toString()
            : null);

    return PurchaseOrderDetail(
      id: id,
      poNumber: poNumber,
      businessId: businessId,
      supplierId: json['supplier_id']?.toString(),
      supplierName:
          supplierName ??
          (json['suppliers'] is Map
              ? json['suppliers']['name']?.toString()
              : null),
      destinationLocationId: json['destination_location_id']?.toString(),
      destinationLocationName:
          destinationLocationName ??
          (json['locations'] is Map
              ? json['locations']['name']?.toString()
              : null),
      status: status,
      expectedDeliveryDate: json['expected_delivery_date']?.toString(),
      reference: json['reference']?.toString(),
      notes: json['notes']?.toString(),
      totalAmountCents: totalAmount,
      createdBy: resolvedCreator,
      createdAt: parseDate(json['created_at']),
      updatedAt: parseDate(json['updated_at']),
      lines: resolvedLines ?? const [],
    );
  }
}
