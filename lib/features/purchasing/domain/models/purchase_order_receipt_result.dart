import '../exceptions/purchasing_exceptions.dart';

/// Single line item result within a Purchase Order receipt transaction.
class PurchaseOrderReceiptResultLine {
  final String lineId;
  final String variantId;
  final int quantityReceivedNow;
  final int receivedQuantity;
  final int orderedQuantity;
  final int remainingQuantity;

  PurchaseOrderReceiptResultLine({
    required this.lineId,
    required this.variantId,
    required this.quantityReceivedNow,
    required this.receivedQuantity,
    required this.orderedQuantity,
    required this.remainingQuantity,
  }) {
    if (lineId.isEmpty) {
      throw const PurchasingDataValidationException(
        userMessage: 'lineId cannot be empty in receipt result line.',
      );
    }
    if (variantId.isEmpty) {
      throw const PurchasingDataValidationException(
        userMessage: 'variantId cannot be empty in receipt result line.',
      );
    }
    if (quantityReceivedNow < 0) {
      throw PurchasingDataValidationException(
        userMessage:
            'quantityReceivedNow cannot be negative (got $quantityReceivedNow).',
      );
    }
  }

  factory PurchaseOrderReceiptResultLine.fromJson(Map<String, dynamic> json) {
    return PurchaseOrderReceiptResultLine(
      lineId: json['line_id']?.toString() ?? '',
      variantId: json['variant_id']?.toString() ?? '',
      quantityReceivedNow:
          (json['quantity_received_now'] as num?)?.toInt() ?? 0,
      receivedQuantity: (json['received_quantity'] as num?)?.toInt() ?? 0,
      orderedQuantity: (json['ordered_quantity'] as num?)?.toInt() ?? 0,
      remainingQuantity: (json['remaining_quantity'] as num?)?.toInt() ?? 0,
    );
  }
}

/// The authoritative return payload from the receive_purchase_order_lines RPC.
class PurchaseOrderReceiptResult {
  final bool success;
  final bool idempotentReplay;
  final String receiptId;
  final String purchaseOrderId;
  final String purchaseOrderStatus;
  final DateTime receivedAt;
  final String destinationLocationId;
  final List<PurchaseOrderReceiptResultLine> lines;

  PurchaseOrderReceiptResult({
    required this.success,
    required this.idempotentReplay,
    required this.receiptId,
    required this.purchaseOrderId,
    required this.purchaseOrderStatus,
    required this.receivedAt,
    required this.destinationLocationId,
    required this.lines,
  }) {
    if (receiptId.isEmpty) {
      throw const PurchasingDataValidationException(
        userMessage: 'receiptId cannot be empty in receipt result.',
      );
    }
    if (purchaseOrderId.isEmpty) {
      throw const PurchasingDataValidationException(
        userMessage: 'purchaseOrderId cannot be empty in receipt result.',
      );
    }
    if (destinationLocationId.isEmpty) {
      throw const PurchasingDataValidationException(
        userMessage: 'destinationLocationId cannot be empty in receipt result.',
      );
    }
  }

  factory PurchaseOrderReceiptResult.fromJson(Map<String, dynamic> json) {
    final success = json['success'] == true;
    final idempotent = json['idempotent_replay'] == true;
    final rId = json['receipt_id']?.toString() ?? '';
    final poId = json['purchase_order_id']?.toString() ?? '';
    final poStatus = json['purchase_order_status']?.toString() ?? 'received';
    final destLocId = json['destination_location_id']?.toString() ?? '';

    DateTime parsedReceivedAt;
    try {
      parsedReceivedAt = DateTime.parse(json['received_at'].toString());
    } catch (_) {
      parsedReceivedAt = DateTime.now();
    }

    final rawLines = json['lines'] as List? ?? [];
    final lines = rawLines
        .map(
          (l) => PurchaseOrderReceiptResultLine.fromJson(
            Map<String, dynamic>.from(l as Map),
          ),
        )
        .toList();

    return PurchaseOrderReceiptResult(
      success: success,
      idempotentReplay: idempotent,
      receiptId: rId,
      purchaseOrderId: poId,
      purchaseOrderStatus: poStatus,
      receivedAt: parsedReceivedAt,
      destinationLocationId: destLocId,
      lines: lines,
    );
  }
}
