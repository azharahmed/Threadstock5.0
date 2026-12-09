import 'dart:math' as math;

import '../../../../core/business/current_business_service.dart';
import 'automation_action.dart';
import 'automation_condition.dart';

enum AutomationRuleStatus {
  draft,
  active,
  paused,
  disabled,
  archived;

  static AutomationRuleStatus fromString(String val) {
    switch (val.toLowerCase()) {
      case 'active':
        return AutomationRuleStatus.active;
      case 'paused':
        return AutomationRuleStatus.paused;
      case 'disabled':
        return AutomationRuleStatus.disabled;
      case 'archived':
        return AutomationRuleStatus.archived;
      case 'draft':
      default:
        return AutomationRuleStatus.draft;
    }
  }

  String toDbString() => name;

  String toDisplayName() {
    switch (this) {
      case AutomationRuleStatus.draft:
        return 'Draft';
      case AutomationRuleStatus.active:
        return 'Active';
      case AutomationRuleStatus.paused:
        return 'Paused';
      case AutomationRuleStatus.disabled:
        return 'Disabled';
      case AutomationRuleStatus.archived:
        return 'Archived';
    }
  }
}

enum AutomationTriggerType {
  manualTest,
  scheduled,
  inventoryBelowThreshold,
  inventoryOutOfStock,
  inventoryLowStock,
  saleCompleted,
  returnCompleted,
  poCreated,
  poOrdered,
  poPartiallyReceived,
  poReceived,
  transferCreated,
  transferShipped,
  transferReceived;

  static AutomationTriggerType fromString(String val) {
    switch (val.toLowerCase()) {
      case 'manual_test':
        return AutomationTriggerType.manualTest;
      case 'scheduled':
        return AutomationTriggerType.scheduled;
      case 'inventory_below_threshold':
        return AutomationTriggerType.inventoryBelowThreshold;
      case 'inventory_out_of_stock':
        return AutomationTriggerType.inventoryOutOfStock;
      case 'inventory_low_stock':
        return AutomationTriggerType.inventoryLowStock;
      case 'sale_completed':
        return AutomationTriggerType.saleCompleted;
      case 'return_completed':
        return AutomationTriggerType.returnCompleted;
      case 'po_created':
        return AutomationTriggerType.poCreated;
      case 'po_ordered':
        return AutomationTriggerType.poOrdered;
      case 'po_partially_received':
        return AutomationTriggerType.poPartiallyReceived;
      case 'po_received':
        return AutomationTriggerType.poReceived;
      case 'transfer_created':
        return AutomationTriggerType.transferCreated;
      case 'transfer_shipped':
        return AutomationTriggerType.transferShipped;
      case 'transfer_received':
        return AutomationTriggerType.transferReceived;
      default:
        return AutomationTriggerType.inventoryBelowThreshold;
    }
  }

  String toDbString() {
    switch (this) {
      case AutomationTriggerType.manualTest:
        return 'manual_test';
      case AutomationTriggerType.scheduled:
        return 'scheduled';
      case AutomationTriggerType.inventoryBelowThreshold:
        return 'inventory_below_threshold';
      case AutomationTriggerType.inventoryOutOfStock:
        return 'inventory_out_of_stock';
      case AutomationTriggerType.inventoryLowStock:
        return 'inventory_low_stock';
      case AutomationTriggerType.saleCompleted:
        return 'sale_completed';
      case AutomationTriggerType.returnCompleted:
        return 'return_completed';
      case AutomationTriggerType.poCreated:
        return 'po_created';
      case AutomationTriggerType.poOrdered:
        return 'po_ordered';
      case AutomationTriggerType.poPartiallyReceived:
        return 'po_partially_received';
      case AutomationTriggerType.poReceived:
        return 'po_received';
      case AutomationTriggerType.transferCreated:
        return 'transfer_created';
      case AutomationTriggerType.transferShipped:
        return 'transfer_shipped';
      case AutomationTriggerType.transferReceived:
        return 'transfer_received';
    }
  }

  String toDisplayName() {
    switch (this) {
      case AutomationTriggerType.manualTest:
        return 'Manual Execution';
      case AutomationTriggerType.scheduled:
        return 'Scheduled Time / Interval (Cron runner pending)';
      case AutomationTriggerType.inventoryBelowThreshold:
        return 'Stock Depletion: Threshold';
      case AutomationTriggerType.inventoryOutOfStock:
        return 'Stock Out: Critical Alert';
      case AutomationTriggerType.inventoryLowStock:
        return 'Low Stock Velocity Alert';
      case AutomationTriggerType.saleCompleted:
        return 'POS Sale Completed';
      case AutomationTriggerType.returnCompleted:
        return 'Customer Return Processed';
      case AutomationTriggerType.poCreated:
        return 'Purchase Order Created';
      case AutomationTriggerType.poOrdered:
        return 'Purchase Order Placed';
      case AutomationTriggerType.poPartiallyReceived:
        return 'PO Partial Receiving';
      case AutomationTriggerType.poReceived:
        return 'PO Fully Received';
      case AutomationTriggerType.transferCreated:
        return 'Stock Transfer Drafted';
      case AutomationTriggerType.transferShipped:
        return 'Stock Transfer Dispatched';
      case AutomationTriggerType.transferReceived:
        return 'Stock Transfer Received';
    }
  }
}

class AutomationScheduleConfig {
  const AutomationScheduleConfig({
    this.frequency = 'daily',
    this.time = '08:00',
    this.dayOfWeek = 1,
    this.timezone = 'UTC',
  });

  final String frequency; // 'daily', 'weekly', 'monthly', 'once'
  final String time; // 'HH:mm' 24h
  final int dayOfWeek; // 1 = Monday ... 7 = Sunday
  final String timezone;

  Map<String, dynamic> toJson() {
    return {
      'frequency': frequency,
      'time': time,
      'day_of_week': dayOfWeek,
      'timezone': timezone,
    };
  }

  factory AutomationScheduleConfig.fromJson(Map<String, dynamic> json) {
    return AutomationScheduleConfig(
      frequency: json['frequency']?.toString() ?? 'daily',
      time: json['time']?.toString() ?? '08:00',
      dayOfWeek: (json['day_of_week'] as num?)?.toInt() ?? 1,
      timezone: json['timezone']?.toString() ?? 'UTC',
    );
  }

  DateTime calculateNextRun({DateTime? fromTime}) {
    final now = fromTime ?? DateTime.now();
    final parts = time.split(':');
    final hour = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 8 : 8;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;

    var candidate = DateTime(now.year, now.month, now.day, hour, minute);

    if (frequency == 'daily') {
      if (candidate.isBefore(now)) {
        candidate = candidate.add(const Duration(days: 1));
      }
      return candidate;
    } else if (frequency == 'weekly') {
      while (candidate.weekday != dayOfWeek || candidate.isBefore(now)) {
        candidate = candidate.add(const Duration(days: 1));
      }
      return candidate;
    }
    return candidate;
  }
}

class AutomationFailurePolicy {
  const AutomationFailurePolicy({
    this.maxConsecutiveFailures = 3,
    this.autoPause = true,
    this.consecutiveFailureCount = 0,
  });

  final int maxConsecutiveFailures;
  final bool autoPause;
  final int consecutiveFailureCount;

  AutomationFailurePolicy copyWith({
    int? maxConsecutiveFailures,
    bool? autoPause,
    int? consecutiveFailureCount,
  }) {
    return AutomationFailurePolicy(
      maxConsecutiveFailures:
          maxConsecutiveFailures ?? this.maxConsecutiveFailures,
      autoPause: autoPause ?? this.autoPause,
      consecutiveFailureCount:
          consecutiveFailureCount ?? this.consecutiveFailureCount,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'max_consecutive_failures': maxConsecutiveFailures,
      'auto_pause': autoPause,
      'consecutive_failure_count': consecutiveFailureCount,
    };
  }

  factory AutomationFailurePolicy.fromJson(Map<String, dynamic> json) {
    return AutomationFailurePolicy(
      maxConsecutiveFailures:
          (json['max_consecutive_failures'] as num?)?.toInt() ?? 3,
      autoPause: json['auto_pause'] as bool? ?? true,
      consecutiveFailureCount:
          (json['consecutive_failure_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class AutomationLocationScope {
  const AutomationLocationScope({
    this.isAllLocations = true,
    this.locationIds = const [],
    this.locationNames = const [],
  });

  final bool isAllLocations;
  final List<String> locationIds;
  final List<String> locationNames;

  Map<String, dynamic> toJson() {
    return {
      'is_all_locations': isAllLocations,
      'location_ids': locationIds,
      'location_names': locationNames,
    };
  }

  factory AutomationLocationScope.fromJson(Map<String, dynamic> json) {
    return AutomationLocationScope(
      isAllLocations: json['is_all_locations'] as bool? ?? true,
      locationIds:
          (json['location_ids'] as List?)?.map((e) => e.toString()).toList() ??
          [],
      locationNames:
          (json['location_names'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
    );
  }
}

/// The authoritative domain model for a ThreadStock automation rule.
class AutomationRule {
  const AutomationRule({
    required this.id,
    required this.businessId,
    required this.name,
    this.description,
    this.status = AutomationRuleStatus.draft,
    required this.triggerType,
    this.triggerConfig = const {},
    this.conditions = const [],
    this.actions = const [],
    this.scheduleConfig,
    this.locationScope = const AutomationLocationScope(),
    this.failurePolicy = const AutomationFailurePolicy(),
    this.version = 1,
    this.createdBy,
    this.updatedBy,
    required this.createdAt,
    required this.updatedAt,
    this.activatedAt,
    this.pausedAt,
    this.lastRunAt,
    this.lastRunStatus,
  });

  final String id;
  final String businessId;
  final String name;
  final String? description;
  final AutomationRuleStatus status;
  final AutomationTriggerType triggerType;
  final Map<String, dynamic> triggerConfig;
  final List<AutomationCondition> conditions;
  final List<AutomationAction> actions;
  final AutomationScheduleConfig? scheduleConfig;
  final AutomationLocationScope locationScope;
  final AutomationFailurePolicy failurePolicy;
  final int version;
  final String? createdBy;
  final String? updatedBy;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? activatedAt;
  final DateTime? pausedAt;
  final DateTime? lastRunAt;
  final String? lastRunStatus;

  bool get isActive => status == AutomationRuleStatus.active;
  bool get isDraft => status == AutomationRuleStatus.draft;
  bool get isPaused => status == AutomationRuleStatus.paused;

  /// Generates a cryptographically random RFC 4122 UUID v4 for new rules.
  static String generateRuleId() {
    final random = math.Random.secure();
    String hex(int len) =>
        List.generate(len, (_) => random.nextInt(16).toRadixString(16)).join();
    final p1 = hex(8);
    final p2 = hex(4);
    final p3 = '4${hex(3)}';
    final p4 = (8 + random.nextInt(4)).toRadixString(16) + hex(3);
    final p5 = hex(12);
    return '$p1-$p2-$p3-$p4-$p5';
  }

  /// Validates structural integrity required to save a work-in-progress draft.
  ///
  /// Distinct from [validateForActivation] / [validate]: drafts may be saved
  /// while actions or unsupported channels are still being edited, without
  /// silently substituting unsupported actions.
  List<String> validateForDraft() {
    final errors = <String>[];

    if (!CurrentBusinessService.isValidUuid(id)) {
      errors.add('Rule ID must be a valid UUID.');
    }

    if (!CurrentBusinessService.isValidUuid(businessId)) {
      errors.add('Business ID must be a valid UUID.');
    }

    if (name.trim().isEmpty) {
      errors.add('Rule name cannot be empty.');
    }

    return errors;
  }

  /// Validates full activation requirements before activating a rule.
  List<String> validateForActivation() => validate();

  /// Checks activation structure against the executor contract.
  /// Permissions, entity state, and runtime inputs are checked on the server.
  List<String> validate() {
    final errors = <String>[];

    if (name.trim().isEmpty) {
      errors.add('Rule name cannot be empty.');
    }

    if (actions.isEmpty) {
      errors.add('At least one action must be configured.');
    }

    if (triggerType == AutomationTriggerType.scheduled &&
        scheduleConfig == null) {
      errors.add('Scheduled trigger requires a valid schedule configuration.');
    }

    if (triggerType == AutomationTriggerType.inventoryBelowThreshold ||
        triggerType == AutomationTriggerType.inventoryLowStock) {
      final threshold = triggerConfig['threshold'];
      if (threshold is! num || !threshold.isFinite || threshold <= 0) {
        errors.add('Enter a stock threshold greater than zero.');
      }
    }

    if (!locationScope.isAllLocations && locationScope.locationIds.isEmpty) {
      errors.add('Choose at least one location for this rule.');
    }
    if (locationScope.locationIds.any(
      (id) => !CurrentBusinessService.isValidUuid(id),
    )) {
      errors.add('Review the locations selected for this rule.');
    }

    for (final action in actions) {
      if (!action.type.isSupportedInEnvironment) {
        errors.add(
          'Action "${action.type.toDisplayName()}" is not supported in this environment.',
        );
        continue;
      }

      final isPurchaseOrder =
          action.type == AutomationActionType.createDraftPurchaseOrder;
      if (!isPurchaseOrder &&
          action.type != AutomationActionType.createDraftTransfer) {
        continue;
      }

      final document = isPurchaseOrder
          ? 'draft purchase order'
          : 'draft transfer';
      if (isPurchaseOrder &&
          !CurrentBusinessService.isValidUuid(action.supplierId)) {
        errors.add('Choose a supplier for the $document.');
      }
      if (!CurrentBusinessService.isValidUuid(action.variantId)) {
        errors.add('Choose a product variant for the $document.');
      }

      final destination = action.destinationLocationId?.trim().toLowerCase();
      final hasDestination = CurrentBusinessService.isValidUuid(destination);
      if (!hasDestination) {
        errors.add('Choose a destination location for the $document.');
      }
      if (!isPurchaseOrder) {
        final source = action.sourceLocationId?.trim().toLowerCase();
        if (!CurrentBusinessService.isValidUuid(source)) {
          errors.add('Choose a source location for the draft transfer.');
        } else if (hasDestination && source == destination) {
          errors.add(
            'Choose different source and destination locations for the draft transfer.',
          );
        }
      }

      final quantity = action.quantityUnits;
      if (quantity == null || quantity <= 0 || quantity > 2147483647) {
        errors.add(
          'Enter a whole-number quantity from 1 to 2,147,483,647 for the $document.',
        );
      }
    }

    return errors;
  }

  AutomationRule copyWith({
    String? id,
    String? businessId,
    String? name,
    String? description,
    AutomationRuleStatus? status,
    AutomationTriggerType? triggerType,
    Map<String, dynamic>? triggerConfig,
    List<AutomationCondition>? conditions,
    List<AutomationAction>? actions,
    AutomationScheduleConfig? scheduleConfig,
    AutomationLocationScope? locationScope,
    AutomationFailurePolicy? failurePolicy,
    int? version,
    String? createdBy,
    String? updatedBy,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? activatedAt,
    DateTime? pausedAt,
    DateTime? lastRunAt,
    String? lastRunStatus,
  }) {
    return AutomationRule(
      id: id ?? this.id,
      businessId: businessId ?? this.businessId,
      name: name ?? this.name,
      description: description ?? this.description,
      status: status ?? this.status,
      triggerType: triggerType ?? this.triggerType,
      triggerConfig: triggerConfig ?? this.triggerConfig,
      conditions: conditions ?? this.conditions,
      actions: actions ?? this.actions,
      scheduleConfig: scheduleConfig ?? this.scheduleConfig,
      locationScope: locationScope ?? this.locationScope,
      failurePolicy: failurePolicy ?? this.failurePolicy,
      version: version ?? this.version,
      createdBy: createdBy ?? this.createdBy,
      updatedBy: updatedBy ?? this.updatedBy,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      activatedAt: activatedAt ?? this.activatedAt,
      pausedAt: pausedAt ?? this.pausedAt,
      lastRunAt: lastRunAt ?? this.lastRunAt,
      lastRunStatus: lastRunStatus ?? this.lastRunStatus,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'business_id': businessId,
      'name': name,
      if (description != null) 'description': description,
      'status': status.toDbString(),
      'trigger_type': triggerType.toDbString(),
      'trigger_config': triggerConfig,
      'conditions': conditions.map((c) => c.toJson()).toList(),
      'actions': actions.map((a) => a.toJson()).toList(),
      if (scheduleConfig != null) 'schedule_config': scheduleConfig!.toJson(),
      'location_scope': locationScope.toJson(),
      'failure_policy': failurePolicy.toJson(),
      'version': version,
      if (createdBy != null) 'created_by': createdBy,
      if (updatedBy != null) 'updated_by': updatedBy,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      if (activatedAt != null) 'activated_at': activatedAt!.toIso8601String(),
      if (pausedAt != null) 'paused_at': pausedAt!.toIso8601String(),
      if (lastRunAt != null) 'last_run_at': lastRunAt!.toIso8601String(),
      if (lastRunStatus != null) 'last_run_status': lastRunStatus,
    };
  }

  factory AutomationRule.fromJson(Map<String, dynamic> json) {
    return AutomationRule(
      id: json['id']?.toString() ?? '',
      businessId: json['business_id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      description: json['description']?.toString(),
      status: AutomationRuleStatus.fromString(
        json['status']?.toString() ?? 'draft',
      ),
      triggerType: AutomationTriggerType.fromString(
        json['trigger_type']?.toString() ?? 'inventory_below_threshold',
      ),
      triggerConfig: json['trigger_config'] is Map
          ? Map<String, dynamic>.from(json['trigger_config'] as Map)
          : {},
      conditions:
          (json['conditions'] as List?)
              ?.map(
                (e) => AutomationCondition.fromJson(
                  Map<String, dynamic>.from(e as Map),
                ),
              )
              .toList() ??
          [],
      actions:
          (json['actions'] as List?)
              ?.map(
                (e) => AutomationAction.fromJson(
                  Map<String, dynamic>.from(e as Map),
                ),
              )
              .toList() ??
          [],
      scheduleConfig: json['schedule_config'] is Map
          ? AutomationScheduleConfig.fromJson(
              Map<String, dynamic>.from(json['schedule_config'] as Map),
            )
          : null,
      locationScope: json['location_scope'] is Map
          ? AutomationLocationScope.fromJson(
              Map<String, dynamic>.from(json['location_scope'] as Map),
            )
          : const AutomationLocationScope(),
      failurePolicy: json['failure_policy'] is Map
          ? AutomationFailurePolicy.fromJson(
              Map<String, dynamic>.from(json['failure_policy'] as Map),
            )
          : const AutomationFailurePolicy(),
      version: (json['version'] as num?)?.toInt() ?? 1,
      createdBy: json['created_by']?.toString(),
      updatedBy: json['updated_by']?.toString(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      activatedAt: json['activated_at'] != null
          ? DateTime.tryParse(json['activated_at'].toString())
          : null,
      pausedAt: json['paused_at'] != null
          ? DateTime.tryParse(json['paused_at'].toString())
          : null,
      lastRunAt: json['last_run_at'] != null
          ? DateTime.tryParse(json['last_run_at'].toString())
          : null,
      lastRunStatus: json['last_run_status']?.toString(),
    );
  }
}
