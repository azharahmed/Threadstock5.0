enum AutomationRunStatus {
  queued,
  running,
  succeeded,
  failed,
  skipped;

  static AutomationRunStatus fromString(String val) {
    switch (val.toLowerCase()) {
      case 'running':
        return AutomationRunStatus.running;
      case 'succeeded':
        return AutomationRunStatus.succeeded;
      case 'failed':
        return AutomationRunStatus.failed;
      case 'skipped':
        return AutomationRunStatus.skipped;
      case 'queued':
      default:
        return AutomationRunStatus.queued;
    }
  }

  String toDbString() => name;

  String toDisplayName() {
    switch (this) {
      case AutomationRunStatus.queued:
        return 'Queued';
      case AutomationRunStatus.running:
        return 'Running';
      case AutomationRunStatus.succeeded:
        return 'Succeeded';
      case AutomationRunStatus.failed:
        return 'Failed';
      case AutomationRunStatus.skipped:
        return 'Skipped';
    }
  }
}

/// Immutable record of an automation run execution.
class AutomationRun {
  const AutomationRun({
    required this.id,
    required this.businessId,
    required this.automationRuleId,
    required this.ruleVersion,
    required this.triggerType,
    this.triggerContext = const {},
    this.status = AutomationRunStatus.queued,
    required this.startedAt,
    this.completedAt,
    this.errorCode,
    this.errorMessage,
    this.idempotencyKey,
    this.initiatedBy,
    required this.createdAt,
    this.ruleName,
  });

  final String id;
  final String businessId;
  final String automationRuleId;
  final int ruleVersion;
  final String triggerType;
  final Map<String, dynamic> triggerContext;
  final AutomationRunStatus status;
  final DateTime startedAt;
  final DateTime? completedAt;
  final String? errorCode;
  final String? errorMessage;
  final String? idempotencyKey;
  final String? initiatedBy;
  final DateTime createdAt;
  final String? ruleName;

  Duration? get duration => completedAt?.difference(startedAt);

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'business_id': businessId,
      'automation_rule_id': automationRuleId,
      'rule_version': ruleVersion,
      'trigger_type': triggerType,
      'trigger_context': triggerContext,
      'status': status.toDbString(),
      'started_at': startedAt.toIso8601String(),
      if (completedAt != null) 'completed_at': completedAt!.toIso8601String(),
      if (errorCode != null) 'error_code': errorCode,
      if (errorMessage != null) 'error_message': errorMessage,
      if (idempotencyKey != null) 'idempotency_key': idempotencyKey,
      if (initiatedBy != null) 'initiated_by': initiatedBy,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory AutomationRun.fromJson(Map<String, dynamic> json) {
    return AutomationRun(
      id: json['id']?.toString() ?? '',
      businessId: json['business_id']?.toString() ?? '',
      automationRuleId: json['automation_rule_id']?.toString() ?? '',
      ruleVersion: (json['rule_version'] as num?)?.toInt() ?? 1,
      triggerType: json['trigger_type']?.toString() ?? 'manual_test',
      triggerContext: json['trigger_context'] is Map
          ? Map<String, dynamic>.from(json['trigger_context'] as Map)
          : {},
      status: AutomationRunStatus.fromString(
        json['status']?.toString() ?? 'queued',
      ),
      startedAt: json['started_at'] != null
          ? DateTime.tryParse(json['started_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      completedAt: json['completed_at'] != null
          ? DateTime.tryParse(json['completed_at'].toString())
          : null,
      errorCode: json['error_code']?.toString(),
      errorMessage: json['error_message']?.toString(),
      idempotencyKey: json['idempotency_key']?.toString(),
      initiatedBy: json['initiated_by']?.toString(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      ruleName:
          json['rule_name_snapshot']?.toString() ??
          json['rule_name']?.toString() ??
          (json['automation_rules'] is Map
              ? json['automation_rules']['name']?.toString()
              : null),
    );
  }
}
