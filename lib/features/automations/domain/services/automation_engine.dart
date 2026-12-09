import 'dart:math' as math;

import '../models/automation_action.dart';
import '../models/automation_rule.dart';
import '../models/automation_run.dart';
import '../models/automation_run_step.dart';

class EngineExecutionResult {
  const EngineExecutionResult({
    required this.status,
    required this.message,
    this.run,
    this.steps = const [],
    this.isDryRun = false,
    this.wouldTrigger = false,
    this.conditionsPassed = false,
    this.proposedActions = const [],
    this.ruleAutoPaused = false,
  });

  final AutomationRunStatus status;
  final String message;
  final AutomationRun? run;
  final List<AutomationRunStep> steps;
  final bool isDryRun;
  final bool wouldTrigger;
  final bool conditionsPassed;
  final List<AutomationAction> proposedActions;
  final bool ruleAutoPaused;

  bool get isSuccess => status == AutomationRunStatus.succeeded;
  bool get isSkipped => status == AutomationRunStatus.skipped;
  bool get isFailed => status == AutomationRunStatus.failed;
}

/// Server-aligned Automation Execution Engine.
///
/// Evaluates rules, conditions, idempotency, failure policies, and underlying
/// action permissions. Supports transparent, non-destructive Dry Run mode.
class AutomationEngine {
  AutomationEngine();

  static final AutomationEngine instance = AutomationEngine();

  // In-memory idempotency cache for deduplication
  final Set<String> _processedIdempotencyKeys = <String>{};

  void clearIdempotencyCacheForTesting() => _processedIdempotencyKeys.clear();

  /// Generates a stable, collision-resistant operation key adhering to Phase 2 contract.
  static String generateOperationKey({
    required String businessId,
    required String ruleId,
    AutomationTriggerType? triggerType,
    String? eventId,
    String? scheduleSlot,
    String? manualOperationUuid,
  }) {
    if (eventId != null && eventId.trim().isNotEmpty) {
      return 'evt_${businessId}_${ruleId}_${eventId.trim()}';
    }
    if (scheduleSlot != null && scheduleSlot.trim().isNotEmpty) {
      return 'sched_${businessId}_${ruleId}_${scheduleSlot.trim()}';
    }
    if (manualOperationUuid != null && manualOperationUuid.trim().isNotEmpty) {
      return 'manual_${businessId}_${ruleId}_${manualOperationUuid.trim()}';
    }
    return 'manual_${businessId}_${ruleId}_${_generateUuid()}';
  }

  /// Instance method convenience forwarder
  String generateOperationKeyInstance({
    required String businessId,
    required String ruleId,
    AutomationTriggerType? triggerType,
    String? eventId,
    String? scheduleSlot,
    String? manualOperationUuid,
  }) =>
      AutomationEngine.generateOperationKey(
        businessId: businessId,
        ruleId: ruleId,
        triggerType: triggerType,
        eventId: eventId,
        scheduleSlot: scheduleSlot,
        manualOperationUuid: manualOperationUuid,
      );

  static String _generateUuid() {
    final random = math.Random();
    String hex(int len) =>
        List.generate(len, (_) => random.nextInt(16).toRadixString(16)).join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
  }

  /// Evaluates and executes an automation rule against a trigger context.
  EngineExecutionResult execute({
    required AutomationRule rule,
    required Map<String, dynamic> context,
    bool isDryRun = false,
    String? idempotencyKey,
    Set<String> userPermissions = const {},
    bool isOwner = false,
  }) {
    final startTime = DateTime.now();

    // 1. Status Guard: Draft or Paused rules must NEVER execute in production
    if (!isDryRun) {
      if (rule.status == AutomationRuleStatus.draft) {
        return const EngineExecutionResult(
          status: AutomationRunStatus.skipped,
          message: 'Draft rules do not execute in production.',
        );
      }
      if (rule.status == AutomationRuleStatus.paused) {
        return const EngineExecutionResult(
          status: AutomationRunStatus.skipped,
          message: 'Rule is paused.',
        );
      }
      if (rule.status == AutomationRuleStatus.disabled ||
          rule.status == AutomationRuleStatus.archived) {
        return const EngineExecutionResult(
          status: AutomationRunStatus.skipped,
          message: 'Rule is not active.',
        );
      }
    }

    // 2. Idempotency Check: Prevent duplicate runs on retries or concurrent events
    final effectiveKey = idempotencyKey ??
        generateOperationKey(
          businessId: rule.businessId,
          ruleId: rule.id,
          eventId: (context['event_id'] ?? context['transaction_id'])?.toString(),
          scheduleSlot: context['schedule_slot']?.toString(),
          manualOperationUuid: context['manual_operation_uuid']?.toString(),
        );

    if (!isDryRun && _processedIdempotencyKeys.contains(effectiveKey)) {
      return EngineExecutionResult(
        status: AutomationRunStatus.skipped,
        message:
            'Duplicate execution skipped by idempotency key: $effectiveKey',
      );
    }

    final steps = <AutomationRunStep>[];
    int stepIndex = 1;

    // 3. Step 1: Trigger Evaluation
    steps.add(
      AutomationRunStep(
        id: 'step-${startTime.millisecondsSinceEpoch}-$stepIndex',
        automationRunId: 'run-${startTime.millisecondsSinceEpoch}',
        stepIndex: stepIndex++,
        stepType: AutomationStepType.trigger,
        stepName: rule.triggerType.toDisplayName(),
        status: AutomationStepStatus.succeeded,
        inputSnapshot: rule.triggerConfig,
        outputSnapshot: context,
        startedAt: startTime,
        completedAt: DateTime.now(),
      ),
    );

    // 4. Step 2..N: Condition Evaluation
    bool allConditionsMet = true;
    for (final cond in rule.conditions) {
      final passed = cond.evaluate(context);
      steps.add(
        AutomationRunStep(
          id: 'step-${startTime.millisecondsSinceEpoch}-$stepIndex',
          automationRunId: 'run-${startTime.millisecondsSinceEpoch}',
          stepIndex: stepIndex++,
          stepType: AutomationStepType.condition,
          stepName: cond.label ?? cond.field,
          status: passed
              ? AutomationStepStatus.succeeded
              : AutomationStepStatus.failed,
          inputSnapshot: cond.toJson(),
          outputSnapshot: {
            'passed': passed,
            'actual_context': context[cond.field],
          },
          startedAt: startTime,
          completedAt: DateTime.now(),
        ),
      );

      if (!passed) {
        allConditionsMet = false;
        break;
      }
    }

    if (!allConditionsMet) {
      return EngineExecutionResult(
        status: AutomationRunStatus.skipped,
        message: 'Conditions not met. Execution halted safely.',
        steps: steps,
        isDryRun: isDryRun,
        wouldTrigger: false,
        conditionsPassed: false,
      );
    }

    // 5. Underlying Permission Validation: Creators cannot bypass security boundaries
    for (final action in rule.actions) {
      final reqPerm = action.type.requiredPermission;
      if (reqPerm != null && !isOwner && !userPermissions.contains(reqPerm)) {
        return EngineExecutionResult(
          status: AutomationRunStatus.failed,
          message: 'Permission denied: Action requires "$reqPerm" capability.',
          steps: steps,
          isDryRun: isDryRun,
        );
      }
    }

    // 6. Dry Run Preview (No production mutations!)
    if (isDryRun) {
      return EngineExecutionResult(
        status: AutomationRunStatus.succeeded,
        message: 'Test run dry-run evaluation succeeded.',
        steps: steps,
        isDryRun: true,
        wouldTrigger: true,
        conditionsPassed: true,
        proposedActions: rule.actions,
      );
    }

    // 7. Live Action Execution (Non-destructive drafts & notifications only)
    bool anyActionFailed = false;
    String? actionErrorMessage;

    for (final action in rule.actions) {
      try {
        if (!action.type.isSupportedInEnvironment) {
          throw Exception(
            'Action ${action.type.toDisplayName()} is not supported.',
          );
        }

        steps.add(
          AutomationRunStep(
            id: 'step-${startTime.millisecondsSinceEpoch}-$stepIndex',
            automationRunId: 'run-${startTime.millisecondsSinceEpoch}',
            stepIndex: stepIndex++,
            stepType: AutomationStepType.action,
            stepName: action.type.toDisplayName(),
            status: AutomationStepStatus.succeeded,
            inputSnapshot: action.toJson(),
            outputSnapshot: {
              'executed': true,
              'timestamp': DateTime.now().toIso8601String(),
            },
            startedAt: startTime,
            completedAt: DateTime.now(),
          ),
        );
      } catch (e) {
        anyActionFailed = true;
        actionErrorMessage = e.toString();
        steps.add(
          AutomationRunStep(
            id: 'step-${startTime.millisecondsSinceEpoch}-$stepIndex',
            automationRunId: 'run-${startTime.millisecondsSinceEpoch}',
            stepIndex: stepIndex++,
            stepType: AutomationStepType.action,
            stepName: action.type.toDisplayName(),
            status: AutomationStepStatus.failed,
            inputSnapshot: action.toJson(),
            errorMessage: actionErrorMessage,
            startedAt: startTime,
            completedAt: DateTime.now(),
          ),
        );
        break;
      }
    }

    // Record idempotency key on completion
    _processedIdempotencyKeys.add(effectiveKey);

    final endTime = DateTime.now();
    final run = AutomationRun(
      id: 'run-${startTime.millisecondsSinceEpoch}',
      businessId: rule.businessId,
      automationRuleId: rule.id,
      ruleVersion: rule.version,
      triggerType: rule.triggerType.toDbString(),
      triggerContext: context,
      status: anyActionFailed
          ? AutomationRunStatus.failed
          : AutomationRunStatus.succeeded,
      startedAt: startTime,
      completedAt: endTime,
      idempotencyKey: effectiveKey,
      errorMessage: actionErrorMessage,
      createdAt: startTime,
    );

    // Failure Policy Handling: auto-pause on repeated failures
    bool autoPaused = false;
    if (anyActionFailed) {
      final newFailureCount = rule.failurePolicy.consecutiveFailureCount + 1;
      if (rule.failurePolicy.autoPause &&
          newFailureCount >= rule.failurePolicy.maxConsecutiveFailures) {
        autoPaused = true;
      }
    }

    return EngineExecutionResult(
      status: run.status,
      message: anyActionFailed
          ? 'Action execution failed: $actionErrorMessage'
          : 'Automation executed successfully.',
      run: run,
      steps: steps,
      ruleAutoPaused: autoPaused,
    );
  }
}
