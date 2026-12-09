import '../exceptions/purchasing_exceptions.dart';

/// Minimal, server-authoritative request payload for receiving a purchase order line.
///
/// NOTE: Never include destinationLocationId, variantId, SKU, unitCost, businessId,
/// or actorId here — those are derived and validated strictly on the trusted backend.
class ReceivePurchaseOrderLineInput {
  final String lineId;
  final int quantity;

  ReceivePurchaseOrderLineInput({
    required this.lineId,
    required this.quantity,
  }) {
    if (lineId.trim().isEmpty) {
      throw const PurchasingDataValidationException(
        userMessage: 'lineId cannot be empty.',
      );
    }
    if (quantity <= 0) {
      throw PurchasingDataValidationException(
        userMessage:
            'Receive quantity must be greater than zero (got $quantity).',
      );
    }
  }

  /// Serializes strictly to the minimal wire format accepted by receive_purchase_order_lines RPC.
  Map<String, dynamic> toJson() => {'line_id': lineId, 'quantity': quantity};
}
