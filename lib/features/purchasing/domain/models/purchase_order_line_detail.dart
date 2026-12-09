import '../exceptions/purchasing_exceptions.dart';

/// Derived domain receiving state for a purchase order line.
enum LineReceivingState {
  awaitingReceipt,
  partiallyReceived,
  received;

  static LineReceivingState fromQuantities({
    required int ordered,
    required int received,
  }) {
    if (received <= 0) return LineReceivingState.awaitingReceipt;
    if (received < ordered) return LineReceivingState.partiallyReceived;
    return LineReceivingState.received;
  }
}

/// Authoritative domain model for a purchase order line item.
class PurchaseOrderLineDetail {
  final String id;
  final String purchaseOrderId;
  final String? productId;
  final String? variantId;
  final String productName;
  final String? sku;
  final String? barcode;
  final String? color;
  final String? size;
  final int orderedQuantity;
  final int receivedQuantity;
  final int unitCostCents;
  final int totalCostCents;
  final String? imageUrl;

  PurchaseOrderLineDetail({
    required this.id,
    required this.purchaseOrderId,
    this.productId,
    this.variantId,
    required this.productName,
    this.sku,
    this.barcode,
    this.color,
    this.size,
    required this.orderedQuantity,
    required this.receivedQuantity,
    required this.unitCostCents,
    required this.totalCostCents,
    this.imageUrl,
  }) {
    if (id.isEmpty) {
      throw const PurchasingDataValidationException(
        userMessage: 'Purchase order line ID cannot be empty.',
      );
    }
    if (purchaseOrderId.isEmpty) {
      throw const PurchasingDataValidationException(
        userMessage: 'Purchase order ID cannot be empty.',
      );
    }
    if (orderedQuantity <= 0) {
      throw PurchasingDataValidationException(
        userMessage:
            'Ordered quantity must be greater than zero (got $orderedQuantity).',
      );
    }
    if (receivedQuantity < 0) {
      throw PurchasingDataValidationException(
        userMessage:
            'Received quantity cannot be negative (got $receivedQuantity).',
      );
    }
    if (receivedQuantity > orderedQuantity) {
      throw PurchasingDataValidationException(
        userMessage:
            'Received quantity ($receivedQuantity) exceeds ordered quantity ($orderedQuantity).',
      );
    }
    if (unitCostCents < 0) {
      throw PurchasingDataValidationException(
        userMessage: 'Unit cost cents cannot be negative (got $unitCostCents).',
      );
    }
    if (totalCostCents < 0) {
      throw PurchasingDataValidationException(
        userMessage:
            'Total cost cents cannot be negative (got $totalCostCents).',
      );
    }
  }

  /// Derived remaining quantity to be received.
  int get remainingQuantity => orderedQuantity - receivedQuantity;

  /// Derived receiving state for the line.
  LineReceivingState get receivingState => LineReceivingState.fromQuantities(
    ordered: orderedQuantity,
    received: receivedQuantity,
  );

  /// Formatted variant attributes display (Color / Size or SKU).
  String get variantDisplay {
    final parts = <String>[];
    if (color != null && color!.trim().isNotEmpty) parts.add(color!.trim());
    if (size != null && size!.trim().isNotEmpty) parts.add(size!.trim());
    if (parts.isEmpty && sku != null && sku!.trim().isNotEmpty) {
      return sku!.trim();
    }
    return parts.isEmpty ? 'Standard' : parts.join(' / ');
  }

  factory PurchaseOrderLineDetail.fromJson(
    Map<String, dynamic> json, {
    String? barcode,
    String? color,
    String? size,
    String? imageUrl,
  }) {
    final id = json['id']?.toString() ?? '';
    final poId = json['purchase_order_id']?.toString() ?? '';
    final productName = json['product_name']?.toString() ?? 'Item';
    final sku = json['sku']?.toString();
    final ordQty = (json['quantity'] as num?)?.toInt() ?? 0;
    final recQty = (json['received_quantity'] as num?)?.toInt() ?? 0;
    final unitCost = (json['unit_cost_cents'] as num?)?.toInt() ?? 0;
    final totalCost =
        (json['total_cost_cents'] as num?)?.toInt() ?? (ordQty * unitCost);

    return PurchaseOrderLineDetail(
      id: id,
      purchaseOrderId: poId,
      productId: json['product_id']?.toString(),
      variantId: json['variant_id']?.toString(),
      productName: productName,
      sku: sku,
      barcode: barcode ?? json['barcode']?.toString(),
      color: color ?? json['color']?.toString(),
      size: size ?? json['size']?.toString(),
      orderedQuantity: ordQty,
      receivedQuantity: recQty,
      unitCostCents: unitCost,
      totalCostCents: totalCost,
      imageUrl: imageUrl,
    );
  }
}
