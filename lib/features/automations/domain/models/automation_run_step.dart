enum AutomationStepType {
  trigger,
  condition,
  action;

  static AutomationStepType fromString(String val) {
    switch (val.toLowerCase()) {
      case 'condition':
        return AutomationStepType.condition;
      case 'action':
        return AutomationStepType.action;
      case 'trigger':
      default:
        return AutomationStepType.trigger;
    }
  }

  String toDbString() => name;
}

enum AutomationStepStatus {
  succeeded,
  failed,
  skipped;

  static AutomationStepStatus fromString(String val) {
    switch (val.toLowerCase()) {
      case 'failed':
        return AutomationStepStatus.failed;
      case 'skipped':
        return AutomationStepStatus.skipped;
      case 'succeeded':
      default:
        return AutomationStepStatus.succeeded;
    }
  }

  String toDbString() => name;
}

/// Detailed step execution trace within an automation run.
class AutomationRunStep {
  const AutomationRunStep({
    required this.id,
    required this.automationRunId,
    required this.stepIndex,
    required this.stepType,
    required this.stepName,
    required this.status,
    this.inputSnapshot = const {},
    this.outputSnapshot = const {},
    this.errorMessage,
    required this.startedAt,
    this.completedAt,
  });

  final String id;
  final String automationRunId;
  final int stepIndex;
  final AutomationStepType stepType;
  final String stepName;
  final AutomationStepStatus status;
  final Map<String, dynamic> inputSnapshot;
  final Map<String, dynamic> outputSnapshot;
  final String? errorMessage;
  final DateTime startedAt;
  final DateTime? completedAt;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'automation_run_id': automationRunId,
      'step_index': stepIndex,
      'step_type': stepType.toDbString(),
      'step_name': stepName,
      'status': status.toDbString(),
      'input_snapshot': inputSnapshot,
      'output_snapshot': outputSnapshot,
      if (errorMessage != null) 'error_message': errorMessage,
      'started_at': startedAt.toIso8601String(),
      if (completedAt != null) 'completed_at': completedAt!.toIso8601String(),
    };
  }

  factory AutomationRunStep.fromJson(Map<String, dynamic> json) {
    return AutomationRunStep(
      id: json['id']?.toString() ?? '',
      automationRunId: json['automation_run_id']?.toString() ?? '',
      stepIndex: (json['step_index'] as num?)?.toInt() ?? 1,
      stepType: AutomationStepType.fromString(
        json['step_type']?.toString() ?? 'trigger',
      ),
      stepName: json['step_name']?.toString() ?? '',
      status: AutomationStepStatus.fromString(
        json['status']?.toString() ?? 'succeeded',
      ),
      inputSnapshot: json['input_snapshot'] is Map
          ? Map<String, dynamic>.from(json['input_snapshot'] as Map)
          : {},
      outputSnapshot: json['output_snapshot'] is Map
          ? Map<String, dynamic>.from(json['output_snapshot'] as Map)
          : {},
      errorMessage: json['error_message']?.toString(),
      startedAt: json['started_at'] != null
          ? DateTime.tryParse(json['started_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      completedAt: json['completed_at'] != null
          ? DateTime.tryParse(json['completed_at'].toString())
          : null,
    );
  }
}
