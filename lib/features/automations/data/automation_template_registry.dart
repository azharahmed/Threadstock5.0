import '../domain/models/automation_action.dart';
import '../domain/models/automation_condition.dart';
import '../domain/models/automation_rule.dart';
import '../domain/models/rule_draft.dart';

/// Explicit readiness classification for an [AutomationTemplate].
enum AutomationTemplateReadiness {
  /// All actions are supported in this environment and no unresolved tenant
  /// entities are required before activation.
  readyToActivate,

  /// All actions are supported in this environment, but tenant-specific
  /// entities (e.g. supplier, quantity, source/destination locations) must be
  /// selected before activation.
  requiresConfiguration,

  /// Template includes one or more actions (e.g. in-app notification or email)
  /// that are unsupported in this environment. May be inspected or saved as a
  /// draft only; cannot be activated.
  containsUnsupportedActions,
}

class AutomationTemplate {
  const AutomationTemplate({
    required this.id,
    required this.title,
    required this.description,
    required this.ruleDraft,
    this.requiredEntityFields = const [],
  });

  final String id;
  final String title;
  final String description;
  final RuleDraft ruleDraft;

  /// Unresolved tenant-scoped fields that must be supplied before activation.
  final List<String> requiredEntityFields;

  /// Supported actions configured in this template.
  List<AutomationActionType> get supportedActions => ruleDraft.actions
      .where((a) => a.type.isSupportedInEnvironment)
      .map((a) => a.type)
      .toList(growable: false);

  /// Unsupported actions configured in this template (preserved honestly,
  /// never silently replaced with `logAuditEvent`).
  List<AutomationActionType> get unsupportedActions => ruleDraft.actions
      .where((a) => !a.type.isSupportedInEnvironment)
      .map((a) => a.type)
      .toList(growable: false);

  bool get hasUnsupportedActions => unsupportedActions.isNotEmpty;

  bool get requiresTenantConfiguration => requiredEntityFields.isNotEmpty;

  AutomationTemplateReadiness get readiness {
    if (hasUnsupportedActions) {
      return AutomationTemplateReadiness.containsUnsupportedActions;
    }
    if (requiresTenantConfiguration) {
      return AutomationTemplateReadiness.requiresConfiguration;
    }
    return AutomationTemplateReadiness.readyToActivate;
  }

  /// True ONLY when every action is supported in this environment, no
  /// unresolved tenant entities are missing, and at least one action exists.
  bool get isReadyToActivate =>
      readiness == AutomationTemplateReadiness.readyToActivate &&
      ruleDraft.actions.isNotEmpty;

  /// Human-readable capability status for honest presentation.
  String get capabilitySummary {
    switch (readiness) {
      case AutomationTemplateReadiness.readyToActivate:
        return 'Supported in this environment (ready to configure and activate).';
      case AutomationTemplateReadiness.requiresConfiguration:
        return 'Incomplete draft: requires tenant configuration (${requiredEntityFields.join(', ')}) before activation.';
      case AutomationTemplateReadiness.containsUnsupportedActions:
        final names = unsupportedActions.map((a) => a.toDbString()).join(', ');
        return 'Unsupported channel ($names): draft only; cannot be activated in this environment.';
    }
  }
}

/// Registry of operational automation templates for ThreadStock.
///
/// Templates distinguish supported actions from unsupported notification/email
/// channels and leave tenant-specific entities explicitly unresolved until
/// configured by the operator.
class AutomationTemplateRegistry {
  static final List<AutomationTemplate> templates = [
    // 1. Low Stock Audit Log (Supported, ready to activate)
    AutomationTemplate(
      id: 'low_stock_audit_log',
      title: 'Low Stock Audit Log',
      description:
          'Records an immutable compliance audit entry when item balance falls below 10 units.',
      ruleDraft: RuleDraft(
        ruleName: 'Low Stock Threshold Audit Log',
        description:
            'Logs an immutable audit event when SKU inventory drops below minimum buffer.',
        triggerType: AutomationTriggerType.inventoryBelowThreshold,
        triggerConfig: {'threshold': 10},
        actions: [
          const AutomationAction(type: AutomationActionType.logAuditEvent),
        ],
        autoCreateDraftPo: false,
        sendEmailNotification: false,
        logToAuditTrail: true,
      ),
    ),

    // 2. Low Stock Alert (Contains unsupported notification channel — draft only)
    AutomationTemplate(
      id: 'low_stock_alert',
      title: 'Low Stock Alert (Notification Unavailable)',
      description:
          'Draft template for in-app low-stock notifications below 10 units. Notification delivery is not supported in this environment.',
      ruleDraft: RuleDraft(
        ruleName: 'Low Stock Threshold Alert',
        description:
            'In-app alert template when SKU inventory drops below 10 units (notification channel unavailable in this environment).',
        triggerType: AutomationTriggerType.inventoryBelowThreshold,
        triggerConfig: {'threshold': 10},
        actions: [
          const AutomationAction(
            type: AutomationActionType.notifyUser,
            message: 'Stock has fallen below 10 units at current location.',
          ),
        ],
        autoCreateDraftPo: false,
        sendEmailNotification: false,
        logToAuditTrail: false,
      ),
    ),

    // 3. Out-of-Stock Alert (Contains unsupported notification channel — draft only)
    AutomationTemplate(
      id: 'out_of_stock_alert',
      title: 'Out-of-Stock Alert (Notification Unavailable)',
      description:
          'Draft template for owner stockout alerts at 0 units. Owner notification delivery is not supported in this environment.',
      ruleDraft: RuleDraft(
        ruleName: 'Critical Out-of-Stock Alert',
        description:
            'Owner alert template on complete stockout (notification channel unavailable in this environment).',
        triggerType: AutomationTriggerType.inventoryOutOfStock,
        actions: [
          const AutomationAction(
            type: AutomationActionType.notifyOwner,
            message:
                'Item has completely stocked out (0 available units). Immediate replenishment needed.',
          ),
        ],
        autoCreateDraftPo: false,
        sendEmailNotification: false,
        logToAuditTrail: false,
      ),
    ),

    // 4. Daily Inventory Summary (Contains unsupported notification channel + pending cron)
    AutomationTemplate(
      id: 'daily_inventory_summary',
      title: 'Daily Inventory Summary (Notification Unavailable)',
      description:
          'Scheduled daily 08:00 audit summary template. Includes an unsupported notification action; cron runner is pending.',
      ruleDraft: RuleDraft(
        ruleName: 'Daily Inventory Audit Summary',
        description:
            'Daily 08:00 stock audit template (in-app notification unsupported; cron runner pending).',
        triggerType: AutomationTriggerType.scheduled,
        scheduleFrequency: 'daily',
        scheduleTime: '08:00',
        actions: [
          const AutomationAction(
            type: AutomationActionType.notifyUser,
            message: 'Daily morning stock balance audit completed.',
          ),
          const AutomationAction(type: AutomationActionType.logAuditEvent),
        ],
        autoCreateDraftPo: false,
        sendEmailNotification: false,
        logToAuditTrail: true,
      ),
    ),

    // 5. Draft Replenishment PO (Supported action, incomplete — requires tenant supplier & quantity)
    AutomationTemplate(
      id: 'draft_replenishment_po',
      title: 'Draft Replenishment PO',
      description:
          'Drafts a Purchase Order for manager approval when stock drops below 15 units. Requires selecting a tenant supplier and quantity before activation.',
      requiredEntityFields: const ['supplier', 'quantity'],
      ruleDraft: RuleDraft(
        ruleName: 'Draft Replenishment Purchase Order',
        description:
            'Drafts a PO for human approval when stock drops below 15 units. Supplier and quantity must be configured.',
        triggerType: AutomationTriggerType.inventoryBelowThreshold,
        triggerConfig: {'threshold': 15},
        actions: [
          const AutomationAction(
            type: AutomationActionType.createDraftPurchaseOrder,
          ),
        ],
        autoCreateDraftPo: true,
        sendEmailNotification: false,
        logToAuditTrail: false,
      ),
    ),

    // 6. Draft Inter-Location Transfer (Supported action, incomplete — requires tenant locations & quantity)
    AutomationTemplate(
      id: 'draft_inter_location_transfer',
      title: 'Draft Inter-Location Transfer',
      description:
          'Drafts an inter-location stock transfer for review when surplus conditions are met. Requires selecting tenant source location, destination location, and quantity before activation.',
      requiredEntityFields: const [
        'source_location',
        'destination_location',
        'quantity',
      ],
      ruleDraft: RuleDraft(
        ruleName: 'Inter-Location Stock Rebalance Transfer',
        description:
            'Drafts a stock transfer for review when surplus exceeds threshold. Source and destination locations must be configured.',
        triggerType: AutomationTriggerType.inventoryBelowThreshold,
        conditions: [
          const AutomationCondition(
            field: 'regional_surplus',
            operator: ConditionOperator.greaterThan,
            value: 100,
            reserveBuffer: 20,
            label: 'Primary Warehouse Surplus Check',
          ),
        ],
        actions: [
          const AutomationAction(
            type: AutomationActionType.createDraftTransfer,
          ),
        ],
        autoCreateDraftPo: false,
        sendEmailNotification: false,
        logToAuditTrail: false,
      ),
    ),

    // 7. PO Received Notification (Contains unsupported notification channel — draft only)
    AutomationTemplate(
      id: 'po_received_notification',
      title: 'PO Received Notification (Notification Unavailable)',
      description:
          'Draft template for PO receiving alerts. Includes an unsupported in-app notification action alongside audit logging.',
      ruleDraft: RuleDraft(
        ruleName: 'Purchase Order Receiving Notification',
        description:
            'PO receiving template with audit logging (in-app notification unavailable in this environment).',
        triggerType: AutomationTriggerType.poReceived,
        actions: [
          const AutomationAction(
            type: AutomationActionType.notifyUser,
            message:
                'Purchase order received. Inbound stock added to available ledger.',
          ),
          const AutomationAction(type: AutomationActionType.logAuditEvent),
        ],
        autoCreateDraftPo: false,
        sendEmailNotification: false,
        logToAuditTrail: true,
      ),
    ),
  ];

  static AutomationTemplate? getById(String id) {
    try {
      return templates.firstWhere((t) => t.id == id);
    } catch (_) {
      return null;
    }
  }
}
