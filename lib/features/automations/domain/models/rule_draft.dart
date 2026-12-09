import 'package:flutter/material.dart';

import 'automation_action.dart';
import 'automation_condition.dart';
import 'automation_rule.dart';

/// Single flow step rendered dynamically in the Left Panel of Create Automation.
class RuleDraftFlowStep {
  const RuleDraftFlowStep({
    required this.stepNumber,
    required this.badgeLabel,
    required this.badgeBg,
    required this.badgeColor,
    required this.icon,
    required this.conditionType,
    required this.title,
    required this.description,
  });

  final int stepNumber;
  final String badgeLabel;
  final Color badgeBg;
  final Color badgeColor;
  final IconData icon;
  final String conditionType;
  final String title;
  final String description;
}

/// Unified, reactive state model for the Create Automation view.
/// Synchronizes Left Panel (AI Assist & Parsed Flow) and Right Panel (Rule Controls).
class RuleDraft {
  RuleDraft({
    this.id,
    this.ruleName = '',
    this.description = '',
    this.triggerType = AutomationTriggerType.inventoryBelowThreshold,
    Map<String, dynamic>? triggerConfig,
    this.scheduleFrequency = 'daily',
    this.scheduleTime = '08:00',
    this.scheduleDayOfWeek = 1,
    this.scheduleTimezone = 'Asia/Kolkata',
    List<AutomationCondition>? conditions,
    List<AutomationAction>? actions,
    this.locationScope = const AutomationLocationScope(),
    this.failurePolicy = const AutomationFailurePolicy(),
    List<String>? notifications,
    bool? autoCreateDraftPo,
    bool? sendEmailNotification,
    bool? logToAuditTrail,
    this.pauseRuleOnFailures = true,
  }) : triggerConfig = triggerConfig ?? {},
       conditions = conditions ?? [],
       actions = actions != null
           ? List<AutomationAction>.from(actions)
           : <AutomationAction>[],
       notifications = notifications != null
           ? List<String>.from(notifications)
           : <String>[],
       autoCreateDraftPo = _resolveFlag(
         explicitFlag: autoCreateDraftPo,
         hasMatchingAction: (actions ?? const []).any(
           (a) => a.type == AutomationActionType.createDraftPurchaseOrder,
         ),
         flagName: 'autoCreateDraftPo',
         actionLabel: 'createDraftPurchaseOrder',
       ),
       sendEmailNotification = _resolveFlag(
         explicitFlag: sendEmailNotification,
         hasMatchingAction: (actions ?? const []).any(
           (a) =>
               a.type == AutomationActionType.emailUser ||
               a.type == AutomationActionType.emailOwner,
         ),
         flagName: 'sendEmailNotification',
         actionLabel: 'emailUser/emailOwner',
       ),
       logToAuditTrail = _resolveFlag(
         explicitFlag: logToAuditTrail,
         hasMatchingAction: (actions ?? const []).any(
           (a) => a.type == AutomationActionType.logAuditEvent,
         ),
         flagName: 'logToAuditTrail',
         actionLabel: 'logAuditEvent',
       );

  static bool _resolveFlag({
    required bool? explicitFlag,
    required bool hasMatchingAction,
    required String flagName,
    required String actionLabel,
  }) {
    if (explicitFlag == null) {
      return hasMatchingAction;
    }
    if (!explicitFlag && hasMatchingAction) {
      throw ArgumentError(
        'Contradictory RuleDraft configuration: $flagName was explicitly set to false while actions contain $actionLabel.',
      );
    }
    return explicitFlag;
  }

  String? id;
  String ruleName;
  String description;
  AutomationTriggerType triggerType;
  Map<String, dynamic> triggerConfig;

  String scheduleFrequency;
  String scheduleTime;
  int scheduleDayOfWeek;
  String scheduleTimezone;

  List<AutomationCondition> conditions;
  List<AutomationAction> actions;
  AutomationLocationScope locationScope;
  AutomationFailurePolicy failurePolicy;

  List<String> notifications;
  bool autoCreateDraftPo;
  bool sendEmailNotification;
  bool logToAuditTrail;
  bool pauseRuleOnFailures;

  /// Computes the effective action list synchronized with boolean controls,
  /// ensuring [toAutomationRule] and [flowSteps] stay strictly consistent
  /// without fabricating tenant-specific entities or quantities.
  List<AutomationAction> _effectiveActions() {
    final effective = <AutomationAction>[...actions];

    if (autoCreateDraftPo) {
      if (!effective.any(
        (a) => a.type == AutomationActionType.createDraftPurchaseOrder,
      )) {
        effective.add(
          const AutomationAction(
            type: AutomationActionType.createDraftPurchaseOrder,
          ),
        );
      }
    } else {
      effective.removeWhere(
        (a) => a.type == AutomationActionType.createDraftPurchaseOrder,
      );
    }

    if (logToAuditTrail) {
      if (!effective.any((a) => a.type == AutomationActionType.logAuditEvent)) {
        effective.add(
          const AutomationAction(type: AutomationActionType.logAuditEvent),
        );
      }
    } else {
      effective.removeWhere(
        (a) => a.type == AutomationActionType.logAuditEvent,
      );
    }

    if (!sendEmailNotification) {
      effective.removeWhere(
        (a) =>
            a.type == AutomationActionType.emailUser ||
            a.type == AutomationActionType.emailOwner,
      );
    }

    return effective;
  }

  RuleDraft copy() {
    final syncedActions = _effectiveActions();
    return RuleDraft(
      id: id,
      ruleName: ruleName,
      description: description,
      triggerType: triggerType,
      triggerConfig: Map<String, dynamic>.from(triggerConfig),
      scheduleFrequency: scheduleFrequency,
      scheduleTime: scheduleTime,
      scheduleDayOfWeek: scheduleDayOfWeek,
      scheduleTimezone: scheduleTimezone,
      conditions: List<AutomationCondition>.from(conditions),
      actions: syncedActions,
      locationScope: locationScope,
      failurePolicy: failurePolicy,
      notifications: List<String>.from(notifications),
      autoCreateDraftPo: autoCreateDraftPo,
      sendEmailNotification: sendEmailNotification,
      logToAuditTrail: logToAuditTrail,
      pauseRuleOnFailures: pauseRuleOnFailures,
    );
  }

  /// Converts the draft to a validated domain [AutomationRule].
  AutomationRule toAutomationRule({
    required String businessId,
    String? id,
    String? userId,
    AutomationRuleStatus status = AutomationRuleStatus.draft,
  }) {
    final effectiveActions = _effectiveActions();

    final resolvedId = (id != null && id.trim().isNotEmpty)
        ? id.trim()
        : (this.id != null && this.id!.trim().isNotEmpty)
        ? this.id!.trim()
        : AutomationRule.generateRuleId();

    final now = DateTime.now();
    return AutomationRule(
      id: resolvedId,
      businessId: businessId,
      name: ruleName.trim().isEmpty
          ? 'Untitled Automation Rule'
          : ruleName.trim(),
      description: description,
      status: status,
      triggerType: triggerType,
      triggerConfig: Map<String, dynamic>.from(triggerConfig),
      conditions: List<AutomationCondition>.from(conditions),
      actions: effectiveActions,
      scheduleConfig: triggerType == AutomationTriggerType.scheduled
          ? AutomationScheduleConfig(
              frequency: scheduleFrequency,
              time: scheduleTime,
              dayOfWeek: scheduleDayOfWeek,
              timezone: scheduleTimezone,
            )
          : null,
      locationScope: locationScope,
      failurePolicy: failurePolicy.copyWith(autoPause: pauseRuleOnFailures),
      version: 1,
      createdBy: userId,
      createdAt: now,
      updatedAt: now,
      activatedAt: status == AutomationRuleStatus.active ? now : null,
    );
  }

  /// Populates draft from existing [AutomationRule].
  factory RuleDraft.fromRule(AutomationRule rule) {
    return RuleDraft(
      id: rule.id,
      ruleName: rule.name,
      description: rule.description ?? '',
      triggerType: rule.triggerType,
      triggerConfig: Map<String, dynamic>.from(rule.triggerConfig),
      scheduleFrequency: rule.scheduleConfig?.frequency ?? 'daily',
      scheduleTime: rule.scheduleConfig?.time ?? '08:00',
      scheduleDayOfWeek: rule.scheduleConfig?.dayOfWeek ?? 1,
      scheduleTimezone: rule.scheduleConfig?.timezone ?? 'Asia/Kolkata',
      conditions: List<AutomationCondition>.from(rule.conditions),
      actions: List<AutomationAction>.from(rule.actions),
      locationScope: rule.locationScope,
      failurePolicy: rule.failurePolicy,
      autoCreateDraftPo: rule.actions.any(
        (a) => a.type == AutomationActionType.createDraftPurchaseOrder,
      ),
      sendEmailNotification: rule.actions.any(
        (a) =>
            a.type == AutomationActionType.emailUser ||
            a.type == AutomationActionType.emailOwner,
      ),
      logToAuditTrail: rule.actions.any(
        (a) => a.type == AutomationActionType.logAuditEvent,
      ),
      pauseRuleOnFailures: rule.failurePolicy.autoPause,
    );
  }

  /// Dynamically computes the step cards for the Left Panel based on the current configuration.
  /// Never fabricates unrelated workflows, thresholds, or tenant entities.
  List<RuleDraftFlowStep> get flowSteps {
    final steps = <RuleDraftFlowStep>[];
    int stepCounter = 1;

    // Step 1: Trigger
    String triggerDesc;
    IconData triggerIcon;
    switch (triggerType) {
      case AutomationTriggerType.manualTest:
        triggerDesc = 'Evaluated in Test Run or Run Now.';
        triggerIcon = Icons.science_outlined;
        break;
      case AutomationTriggerType.scheduled:
        triggerDesc =
            'Configured schedule: $scheduleFrequency at $scheduleTime $scheduleTimezone.';
        triggerIcon = Icons.schedule_rounded;
        break;
      case AutomationTriggerType.inventoryBelowThreshold:
        final threshold = triggerConfig['threshold'];
        final loc =
            triggerConfig['location_name'] ??
            (locationScope.isAllLocations
                ? 'all locations'
                : (locationScope.locationNames.isNotEmpty
                      ? locationScope.locationNames.join(', ')
                      : 'unconfigured location'));
        final prod = triggerConfig['product_name'] ?? 'monitored items';
        triggerDesc = threshold != null
            ? 'Checks whether stock for $prod is below $threshold units at $loc.'
            : 'Threshold not configured yet for $prod at $loc.';
        triggerIcon = Icons.inventory_2_outlined;
        break;
      case AutomationTriggerType.inventoryOutOfStock:
        triggerDesc =
            'Checks whether available stock is zero.';
        triggerIcon = Icons.warning_amber_rounded;
        break;
      case AutomationTriggerType.inventoryLowStock:
        triggerDesc =
            'Checks stock against the location’s low-stock threshold.';
        triggerIcon = Icons.trending_down_rounded;
        break;
      case AutomationTriggerType.saleCompleted:
        triggerDesc = 'Uses a completed POS sale as trigger input.';
        triggerIcon = Icons.point_of_sale_rounded;
        break;
      case AutomationTriggerType.returnCompleted:
        triggerDesc = 'Uses a recorded return or refund as trigger input.';
        triggerIcon = Icons.assignment_return_outlined;
        break;
      case AutomationTriggerType.poCreated:
      case AutomationTriggerType.poOrdered:
      case AutomationTriggerType.poPartiallyReceived:
      case AutomationTriggerType.poReceived:
        triggerDesc =
            'Purchase event input: ${triggerType.toDisplayName()}.';
        triggerIcon = Icons.receipt_long_outlined;
        break;
      case AutomationTriggerType.transferCreated:
      case AutomationTriggerType.transferShipped:
      case AutomationTriggerType.transferReceived:
        triggerDesc =
            'Transfer event input: ${triggerType.toDisplayName()}.';
        triggerIcon = Icons.local_shipping_outlined;
        break;
    }

    steps.add(
      RuleDraftFlowStep(
        stepNumber: stepCounter++,
        badgeLabel: 'Trigger',
        badgeBg: const Color(0xFFFEF3C7),
        badgeColor: const Color(0xFFB45309),
        icon: triggerIcon,
        conditionType: 'TRIGGER EVENT',
        title: triggerType.toDisplayName(),
        description: triggerDesc,
      ),
    );

    // Step 2..N: Conditions
    for (final cond in conditions) {
      String condTitle = cond.label ?? 'Validation Condition';
      String condDesc =
          '${cond.field} ${cond.operator.toDisplayString()} ${cond.value}';

      if (cond.field == 'regional_surplus') {
        condTitle = 'Regional Stock Availability Check';
        condDesc =
            'Checks if secondary locations have excess surplus > ${cond.value} units after reserve buffer (${cond.reserveBuffer} units).';
      } else if (cond.field == 'projected_stock_coverage_days') {
        condTitle = 'Projected Stock Coverage';
        condDesc =
            'Calculates available stock divided by daily sales velocity over ${cond.lookbackDays ?? 30} days (< ${cond.value} days).';
      }

      steps.add(
        RuleDraftFlowStep(
          stepNumber: stepCounter++,
          badgeLabel: 'Validate',
          badgeBg: const Color(0xFFEFF6FF),
          badgeColor: const Color(0xFF2563EB),
          icon: Icons.filter_alt_outlined,
          conditionType: 'RULE CONDITION',
          title: condTitle,
          description: condDesc,
        ),
      );
    }

    // Step N+1..M: Actions (strictly synchronized with toAutomationRule)
    final effectiveActions = _effectiveActions();

    for (final act in effectiveActions) {
      String actTitle = act.type.toDisplayName();
      String actDesc;
      IconData actIcon = Icons.flash_on_rounded;

      switch (act.type) {
        case AutomationActionType.notifyUser:
        case AutomationActionType.notifyOwner:
          actIcon = Icons.notifications_off_outlined;
          actDesc =
              'Unsupported in this environment: ${act.message ?? 'in-app notification delivery is not configured.'}';
          break;
        case AutomationActionType.emailUser:
        case AutomationActionType.emailOwner:
          actIcon = Icons.mail_outline_rounded;
          actDesc =
              'Email action disabled: transactional email provider not configured.';
          break;
        case AutomationActionType.createDraftPurchaseOrder:
          actIcon = Icons.note_add_outlined;
          final hasSupplier =
              act.supplierId != null ||
              (act.supplierName != null && act.supplierName!.trim().isNotEmpty);
          final hasQuantity =
              (act.quantityUnits != null && act.quantityUnits! > 0) ||
              (act.quantityFormula != null &&
                  act.quantityFormula!.trim().isNotEmpty);
          if (!hasSupplier || !hasQuantity) {
            actDesc =
                'Draft PO incomplete: select a tenant supplier and replenishment quantity (Requires manager approval).';
          } else {
            final qty = act.quantityUnits != null
                ? '${act.quantityUnits} units'
                : act.quantityFormula!;
            final sup = act.supplierName ?? act.supplierId!;
            actDesc =
                'Formulates a draft PO for $qty from $sup (Requires manager approval).';
          }
          break;
        case AutomationActionType.createDraftTransfer:
          actIcon = Icons.local_shipping_outlined;
          final hasSource =
              act.sourceLocationId != null ||
              (act.sourceLocationName != null &&
                  act.sourceLocationName!.trim().isNotEmpty);
          final hasDest =
              act.destinationLocationId != null ||
              (act.destinationLocationName != null &&
                  act.destinationLocationName!.trim().isNotEmpty);
          final hasQty = act.quantityUnits != null && act.quantityUnits! > 0;
          if (!hasSource || !hasDest || !hasQty) {
            actDesc =
                'Draft stock transfer incomplete: select tenant source location, destination location, and transfer quantity (Requires review).';
          } else {
            final src = act.sourceLocationName ?? act.sourceLocationId!;
            final dst =
                act.destinationLocationName ?? act.destinationLocationId!;
            actDesc =
                'Prepares a draft stock transfer for ${act.quantityUnits} units from $src to $dst (Requires review).';
          }
          break;
        case AutomationActionType.logAuditEvent:
          actIcon = Icons.history_rounded;
          actDesc =
              'Persists immutable execution entry to compliance audit trail.';
          break;
      }

      steps.add(
        RuleDraftFlowStep(
          stepNumber: stepCounter++,
          badgeLabel: 'Action',
          badgeBg: const Color(0xFFECFDF5),
          badgeColor: const Color(0xFF059669),
          icon: actIcon,
          conditionType: 'DISPATCH ACTION',
          title: actTitle,
          description: actDesc,
        ),
      );
    }

    return steps;
  }
}
