import '../exceptions/purchasing_exceptions.dart';

/// Single line item representing historical receipt data for a purchase order.
class PurchaseOrderReceiptLine {
  final String id;
  final String receiptId;
  final String purchaseOrderLineId;
  final String variantId;
  final int quantity;
  final int unitCostCents;

  // Enriched presentation fields (read-only metadata)
  final String? productName;
  final String? sku;
  final String? color;
  final String? size;

  PurchaseOrderReceiptLine({
    required this.id,
    required this.receiptId,
    required this.purchaseOrderLineId,
    required this.variantId,
    required this.quantity,
    required this.unitCostCents,
    this.productName,
    this.sku,
    this.color,
    this.size,
  }) {
    if (id.isEmpty) {
      throw const PurchasingDataValidationException(
        userMessage: 'Receipt line ID cannot be empty.',
      );
    }
    if (receiptId.isEmpty) {
      throw const PurchasingDataValidationException(
        userMessage: 'Receipt ID cannot be empty.',
      );
    }
    if (quantity <= 0) {
      throw PurchasingDataValidationException(
        userMessage:
            'Receipt quantity must be greater than zero (got $quantity).',
      );
    }
    if (unitCostCents < 0) {
      throw PurchasingDataValidationException(
        userMessage: 'Unit cost cents cannot be negative (got $unitCostCents).',
      );
    }
  }

  factory PurchaseOrderReceiptLine.fromJson(
    Map<String, dynamic> json, {
    String? productName,
    String? sku,
    String? color,
    String? size,
  }) {
    return PurchaseOrderReceiptLine(
      id: json['id']?.toString() ?? '',
      receiptId: json['receipt_id']?.toString() ?? '',
      purchaseOrderLineId: json['purchase_order_line_id']?.toString() ?? '',
      variantId: json['variant_id']?.toString() ?? '',
      quantity: (json['quantity'] as num?)?.toInt() ?? 0,
      unitCostCents: (json['unit_cost_cents'] as num?)?.toInt() ?? 0,
      productName: productName,
      sku: sku,
      color: color,
      size: size,
    );
  }
}

/// Historical receipt header record representing one physical receiving session.
class PurchaseOrderReceipt {
  final String id;
  final String purchaseOrderId;
  final String destinationLocationId;
  final String? destinationLocationName;
  final String? receivedBy;
  final String? receivedByName;
  final DateTime receivedAt;
  final List<PurchaseOrderReceiptLine> lines;

  PurchaseOrderReceipt({
    required this.id,
    required this.purchaseOrderId,
    required this.destinationLocationId,
    this.destinationLocationName,
    this.receivedBy,
    this.receivedByName,
    required this.receivedAt,
    required this.lines,
  }) {
    if (id.isEmpty) {
      throw const PurchasingDataValidationException(
        userMessage: 'Receipt ID cannot be empty.',
      );
    }
    if (purchaseOrderId.isEmpty) {
      throw const PurchasingDataValidationException(
        userMessage: 'Purchase order ID cannot be empty.',
      );
    }
    if (destinationLocationId.isEmpty) {
      throw const PurchasingDataValidationException(
        userMessage: 'Destination location ID cannot be empty.',
      );
    }
  }

  int get totalQuantityReceived => lines.fold(0, (sum, l) => sum + l.quantity);

  int get totalQuantity => totalQuantityReceived;

  int get totalValueCents =>
      lines.fold(0, (sum, l) => sum + (l.quantity * l.unitCostCents));

  factory PurchaseOrderReceipt.fromJson(
    Map<String, dynamic> json, {
    String? destinationLocationName,
    String? receivedByName,
    List<PurchaseOrderReceiptLine>? lines,
  }) {
    DateTime parsedReceivedAt;
    try {
      parsedReceivedAt = DateTime.parse(json['received_at'].toString());
    } catch (_) {
      parsedReceivedAt = DateTime.now();
    }

    return PurchaseOrderReceipt(
      id: json['id']?.toString() ?? '',
      purchaseOrderId: json['purchase_order_id']?.toString() ?? '',
      destinationLocationId: json['destination_location_id']?.toString() ?? '',
      destinationLocationName:
          destinationLocationName ??
          (json['locations'] is Map
              ? json['locations']['name']?.toString()
              : null),
      receivedBy: json['received_by']?.toString(),
      receivedByName:
          receivedByName ??
          (json['profiles'] is Map
              ? json['profiles']['full_name']?.toString()
              : null),
      receivedAt: parsedReceivedAt,
      lines: lines ?? const [],
    );
  }
}
