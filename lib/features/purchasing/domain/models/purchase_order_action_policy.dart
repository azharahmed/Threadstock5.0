import '../../../../core/auth/authorization_service.dart';
import 'purchase_order_detail.dart';

/// Distinct user actions that can be performed on a Purchase Order.
enum PurchaseOrderActionType {
  viewDetails,
  edit,
  submitOrder,
  approve,
  reject,
  receiveItems,
  returnToSupplier,
  cancel,
}

/// Canonical action policy governing Purchase Order lifecycle transitions.
///
/// Invariants:
/// - Permissions are secondary to lifecycle status. A user with `purchasing.manage`
///   cannot perform actions prohibited by the current PO status.
/// - Received POs (100% received, 0 remaining) must NEVER expose approval,
///   rejection, or receiving actions.
/// - Draft POs must not allow receiving or approvals unless transitioned.
/// - Status action matrix is shared consistently across full PO detail and side panel.
class PurchaseOrderActionPolicy {
  final String status;
  final String normalizedStatus;
  final int orderedQuantity;
  final int receivedQuantity;
  final int remainingQuantity;
  final bool hasManagePermission;
  final bool hasReceivePermission;
  final bool hasViewPermission;

  final bool canViewDetails;
  final bool canEdit;
  final bool canSubmitOrder;
  final bool canApprove;
  final bool canReject;
  final bool canReceiveItems;
  final bool canReturnToSupplier;
  final bool canCancel;

  final String? receiveDisabledReason;
  final String? statusInconsistencyWarning;

  const PurchaseOrderActionPolicy({
    required this.status,
    required this.normalizedStatus,
    required this.orderedQuantity,
    required this.receivedQuantity,
    required this.remainingQuantity,
    required this.hasManagePermission,
    required this.hasReceivePermission,
    required this.hasViewPermission,
    required this.canViewDetails,
    required this.canEdit,
    required this.canSubmitOrder,
    required this.canApprove,
    required this.canReject,
    required this.canReceiveItems,
    required this.canReturnToSupplier,
    required this.canCancel,
    this.receiveDisabledReason,
    this.statusInconsistencyWarning,
  });

  /// Normalizes any status string or alias into the canonical 7 statuses:
  /// draft, awaiting_approval, ordered, in_transit, partially_received, received, cancelled.
  static String normalizeStatus(String raw) {
    final s = raw.trim().toLowerCase().replaceAll(' ', '_');
    switch (s) {
      case 'draft':
        return 'draft';
      case 'awaiting_approval':
      case 'pending_approval':
      case 'pending':
        return 'awaiting_approval';
      case 'ordered':
        return 'ordered';
      case 'in_transit':
      case 'arrived':
        return 'in_transit';
      case 'partially_received':
        return 'partially_received';
      case 'received':
        return 'received';
      case 'cancelled':
      case 'rejected':
        return 'cancelled';
      default:
        return s;
    }
  }

  /// Evaluates available actions based strictly on authoritative status,
  /// remaining quantity, and user permissions.
  static PurchaseOrderActionPolicy actionsFor({
    required String status,
    required int remainingQuantity,
    int orderedQuantity = 0,
    int receivedQuantity = 0,
    bool hasManagePermission = false,
    bool hasReceivePermission = false,
    bool hasViewPermission = true,
  }) {
    final normalized = normalizeStatus(status);

    // Section 9: Line/status consistency check
    String? inconsistencyWarning;
    if (normalized == 'received' && remainingQuantity > 0) {
      inconsistencyWarning =
          'Data contract inconsistency: PO is marked "received" but has $remainingQuantity remaining units.';
    }

    final canView = hasViewPermission || hasManagePermission;

    bool canEdit = false;
    bool canSubmitOrder = false;
    bool canApprove = false;
    bool canReject = false;
    bool canReceiveItems = false;
    bool canReturnToSupplier = false;
    bool canCancel = false;
    String? receiveReason;

    switch (normalized) {
      case 'draft':
        canEdit = hasManagePermission;
        canSubmitOrder = hasManagePermission;
        canCancel = hasManagePermission;
        canApprove = false; // Must NOT allow approve for draft
        canReject = false;
        canReceiveItems = false; // Must NOT allow receiving for draft
        receiveReason = 'Submit this purchase order before receiving inventory.';
        break;

      case 'awaiting_approval':
        canApprove = hasManagePermission;
        canReject = hasManagePermission;
        canCancel = hasManagePermission;
        canReceiveItems = false; // Must NOT allow receiving
        receiveReason =
            'This purchase order must be approved before inventory can be received.';
        break;

      case 'ordered':
        canApprove = false; // Approval/rejection is over
        canReject = false;
        if (remainingQuantity > 0) {
          canReceiveItems = hasReceivePermission || hasManagePermission;
          if (!canReceiveItems) {
            receiveReason =
                'You do not have permission to receive inventory (purchasing.receive required).';
          }
        } else {
          canReceiveItems = false;
          receiveReason = 'All ordered units have been received.';
        }
        break;

      case 'in_transit':
        canApprove = false;
        canReject = false;
        if (remainingQuantity > 0) {
          canReceiveItems = hasReceivePermission || hasManagePermission;
          if (!canReceiveItems) {
            receiveReason =
                'You do not have permission to receive inventory (purchasing.receive required).';
          }
        } else {
          canReceiveItems = false;
          receiveReason = 'All ordered units have been received.';
        }
        break;

      case 'partially_received':
        canApprove = false;
        canReject = false;
        if (remainingQuantity > 0) {
          canReceiveItems = hasReceivePermission || hasManagePermission;
          if (!canReceiveItems) {
            receiveReason =
                'You do not have permission to receive inventory (purchasing.receive required).';
          }
        } else {
          canReceiveItems = false;
          receiveReason = 'All ordered units have been received.';
        }
        canReturnToSupplier = hasManagePermission && receivedQuantity > 0;
        break;

      case 'received':
        canApprove = false; // Must NOT show approve
        canReject = false; // Must NOT show reject
        canReceiveItems = false; // Must NOT show receive (remaining is 0)
        receiveReason = 'All ordered units have been received.';
        canReturnToSupplier = hasManagePermission;
        break;

      case 'cancelled':
        canApprove = false;
        canReject = false;
        canReceiveItems = false;
        receiveReason = 'Cancelled purchase orders cannot receive inventory.';
        break;

      default:
        receiveReason = 'Inventory cannot be received for this purchase order.';
        break;
    }

    return PurchaseOrderActionPolicy(
      status: status,
      normalizedStatus: normalized,
      orderedQuantity: orderedQuantity,
      receivedQuantity: receivedQuantity,
      remainingQuantity: remainingQuantity,
      hasManagePermission: hasManagePermission,
      hasReceivePermission: hasReceivePermission,
      hasViewPermission: hasViewPermission,
      canViewDetails: canView,
      canEdit: canEdit,
      canSubmitOrder: canSubmitOrder,
      canApprove: canApprove,
      canReject: canReject,
      canReceiveItems: canReceiveItems,
      canReturnToSupplier: canReturnToSupplier,
      canCancel: canCancel,
      receiveDisabledReason: receiveReason,
      statusInconsistencyWarning: inconsistencyWarning,
    );
  }

  /// Convenience factory for authoritative [PurchaseOrderDetail] domain model.
  static PurchaseOrderActionPolicy forDetail(
    PurchaseOrderDetail po, {
    AuthorizationService? auth,
  }) {
    final authService = auth ?? AuthorizationService.instance;
    return actionsFor(
      status: po.status,
      remainingQuantity: po.totalRemainingQuantity,
      orderedQuantity: po.totalOrderedQuantity,
      receivedQuantity: po.totalReceivedQuantity,
      hasManagePermission: authService.can('purchasing.manage'),
      hasReceivePermission: authService.can('purchasing.receive'),
      hasViewPermission: authService.can('purchasing.view'),
    );
  }
}
