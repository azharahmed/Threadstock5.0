enum AutomationActionType {
  notifyUser,
  notifyOwner,
  emailUser,
  emailOwner,
  createDraftPurchaseOrder,
  createDraftTransfer,
  logAuditEvent;

  static AutomationActionType fromString(String val) {
    switch (val.toLowerCase()) {
      case 'notify_user':
        return AutomationActionType.notifyUser;
      case 'notify_owner':
        return AutomationActionType.notifyOwner;
      case 'email_user':
        return AutomationActionType.emailUser;
      case 'email_owner':
        return AutomationActionType.emailOwner;
      case 'create_draft_purchase_order':
      case 'create_draft_po':
        return AutomationActionType.createDraftPurchaseOrder;
      case 'create_draft_transfer':
        return AutomationActionType.createDraftTransfer;
      case 'log_audit_event':
      case 'audit_trail':
        return AutomationActionType.logAuditEvent;
      default:
        return AutomationActionType.notifyUser;
    }
  }

  String toDbString() {
    switch (this) {
      case AutomationActionType.notifyUser:
        return 'notify_user';
      case AutomationActionType.notifyOwner:
        return 'notify_owner';
      case AutomationActionType.emailUser:
        return 'email_user';
      case AutomationActionType.emailOwner:
        return 'email_owner';
      case AutomationActionType.createDraftPurchaseOrder:
        return 'create_draft_purchase_order';
      case AutomationActionType.createDraftTransfer:
        return 'create_draft_transfer';
      case AutomationActionType.logAuditEvent:
        return 'log_audit_event';
    }
  }

  String toDisplayName() {
    switch (this) {
      case AutomationActionType.notifyUser:
        return 'Send in-app notification to user (Unsupported in V1 - no notification table)';
      case AutomationActionType.notifyOwner:
        return 'Send in-app notification to business owner (Unsupported in V1 - no notification table)';
      case AutomationActionType.emailUser:
        return 'Send email to user (Provider not configured)';
      case AutomationActionType.emailOwner:
        return 'Send email to business owner (Provider not configured)';
      case AutomationActionType.createDraftPurchaseOrder:
        return 'Create Draft Purchase Order (Requires approval)';
      case AutomationActionType.createDraftTransfer:
        return 'Create Draft Stock Transfer (Requires approval)';
      case AutomationActionType.logAuditEvent:
        return 'Record audit log entry';
    }
  }

  /// Minimum permission required for user to activate an automation performing this action.
  String? get requiredPermission {
    switch (this) {
      case AutomationActionType.createDraftPurchaseOrder:
        return 'purchasing.manage';
      case AutomationActionType.createDraftTransfer:
        return 'transfers.manage';
      case AutomationActionType.emailUser:
      case AutomationActionType.emailOwner:
      case AutomationActionType.notifyUser:
      case AutomationActionType.notifyOwner:
      case AutomationActionType.logAuditEvent:
        return null;
    }
  }

  /// Whether this action is supported and available in the current project environment.
  bool get isSupportedInEnvironment {
    switch (this) {
      case AutomationActionType.emailUser:
      case AutomationActionType.emailOwner:
      case AutomationActionType.notifyUser:
      case AutomationActionType.notifyOwner:
        return false; // Email and notification channels unsupported in V1
      case AutomationActionType.createDraftPurchaseOrder:
      case AutomationActionType.createDraftTransfer:
      case AutomationActionType.logAuditEvent:
        return true;
    }
  }
}

/// Represents an executable action configured in an automation rule.
class AutomationAction {
  const AutomationAction({
    required this.type,
    this.message,
    this.recipientRole,
    this.supplierId,
    this.supplierName,
    this.quantityFormula,
    this.quantityUnits,
    this.sourceLocationId,
    this.sourceLocationName,
    this.destinationLocationId,
    this.destinationLocationName,
    this.variantId,
    this.variantName,
    this.extraPayload = const {},
  });

  final AutomationActionType type;
  final String? message;
  final String? recipientRole;

  // Parameters for draft purchase order creation
  final String? supplierId;
  final String? supplierName;
  final String? quantityFormula;
  final int? quantityUnits;

  // Parameters for draft stock transfer creation
  final String? sourceLocationId;
  final String? sourceLocationName;
  final String? destinationLocationId;
  final String? destinationLocationName;
  final String? variantId;
  final String? variantName;

  final Map<String, dynamic> extraPayload;

  Map<String, dynamic> toJson() {
    return {
      'type': type.toDbString(),
      if (message != null) 'message': message,
      if (recipientRole != null) 'recipient_role': recipientRole,
      if (supplierId != null) 'supplier_id': supplierId,
      if (supplierName != null) 'supplier_name': supplierName,
      if (quantityFormula != null) 'quantity_formula': quantityFormula,
      if (quantityUnits != null) 'quantity_units': quantityUnits,
      if (sourceLocationId != null) 'source_location_id': sourceLocationId,
      if (sourceLocationName != null)
        'source_location_name': sourceLocationName,
      if (destinationLocationId != null)
        'destination_location_id': destinationLocationId,
      if (destinationLocationName != null)
        'destination_location_name': destinationLocationName,
      if (variantId != null) 'variant_id': variantId,
      if (variantName != null) 'variant_name': variantName,
      if (extraPayload.isNotEmpty) 'extra_payload': extraPayload,
    };
  }

  factory AutomationAction.fromJson(Map<String, dynamic> json) {
    return AutomationAction(
      type: AutomationActionType.fromString(
        json['type']?.toString() ?? 'notify_user',
      ),
      message: json['message']?.toString(),
      recipientRole: json['recipient_role']?.toString(),
      supplierId: json['supplier_id']?.toString(),
      supplierName: json['supplier_name']?.toString(),
      quantityFormula: json['quantity_formula']?.toString(),
      quantityUnits: switch (json['quantity_units']) {
        int value => value,
        String value => int.tryParse(value.trim(), radix: 10),
        _ => null,
      },
      sourceLocationId: json['source_location_id']?.toString(),
      sourceLocationName: json['source_location_name']?.toString(),
      destinationLocationId: json['destination_location_id']?.toString(),
      destinationLocationName: json['destination_location_name']?.toString(),
      variantId: json['variant_id']?.toString(),
      variantName: json['variant_name']?.toString(),
      extraPayload: json['extra_payload'] is Map
          ? Map<String, dynamic>.from(json['extra_payload'] as Map)
          : {},
    );
  }
}
