import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/business/current_business_service.dart';
import '../domain/models/automation_rule.dart';
import '../domain/models/automation_run.dart';
import '../domain/models/automation_run_step.dart';

/// Typed failure categories for [AutomationRepository] operations.
enum AutomationErrorKind {
  authentication,
  authorization,
  configuration,
  schema,
  transport,
  malformedResponse,
  validation,
  notFound,
  unknown,
}

/// Typed exception surfaced by [AutomationRepository] for all backend,
/// configuration, validation, and response-contract failures.
class AutomationRepositoryException implements Exception {
  const AutomationRepositoryException({
    required this.kind,
    required this.message,
    this.code,
    this.partialPersistence = false,
    this.persistedRunId,
  });

  final AutomationErrorKind kind;
  final String message;
  final String? code;

  /// True when a multi-step write (e.g. [AutomationRepository.recordRun])
  /// confirmed an earlier write (the parent `automation_runs` row) before a
  /// subsequent write (`automation_run_steps`) failed or returned an invalid
  /// confirmation. No automatic rollback or blind retry is performed.
  final bool partialPersistence;

  /// Populated when [partialPersistence] is true and a parent run row was
  /// already confirmed persisted before step persistence failed.
  final String? persistedRunId;

  bool get isAuthenticationError => kind == AutomationErrorKind.authentication;
  bool get isAuthorizationError => kind == AutomationErrorKind.authorization;
  bool get isConfigurationError => kind == AutomationErrorKind.configuration;
  bool get isSchemaError => kind == AutomationErrorKind.schema;
  bool get isTransportError => kind == AutomationErrorKind.transport;
  bool get isMalformedResponse => kind == AutomationErrorKind.malformedResponse;
  bool get isValidationError => kind == AutomationErrorKind.validation;
  bool get isNotFound => kind == AutomationErrorKind.notFound;

  @override
  String toString() {
    final codePart = code != null && code!.isNotEmpty ? ', code=$code' : '';
    final partialPart = partialPersistence
        ? ', partialPersistence=true, persistedRunId=$persistedRunId'
        : '';
    return 'AutomationRepositoryException(${kind.name}$codePart$partialPart): $message';
  }
}

/// Explicit backend data-source contract for [AutomationRepository].
///
/// Production uses [_SupabaseAutomationDataSource]. Offline tests must inject
/// an explicit fake/stub implementation or a [SupabaseClient] backed by a mock
/// HTTP transport rather than relying on a null client.
abstract class AutomationDataSource {
  Future<dynamic> listRules(String businessId);

  Future<dynamic> getRule(String businessId, String ruleId);

  Future<dynamic> insertRule(Map<String, dynamic> payload);

  Future<dynamic> updateRule({
    required String businessId,
    required String ruleId,
    required Map<String, dynamic> updates,
  });

  Future<dynamic> updateRuleStatus({
    required String businessId,
    required String ruleId,
    required Map<String, dynamic> updates,
  });

  Future<dynamic> listRunsForBusiness(String businessId, {required int limit});

  Future<dynamic> getRun(String businessId, String runId);

  Future<dynamic> listRunsForRule(String businessId, String ruleId);

  Future<dynamic> listRunSteps(String businessId, String runId);

  Future<dynamic> insertRun(Map<String, dynamic> runPayload);

  Future<dynamic> insertRunSteps(List<Map<String, dynamic>> stepPayloads);

  Future<dynamic> executeRuleRpc(Map<String, dynamic> params);

  Future<dynamic> testRunRuleRpc(Map<String, dynamic> params);
}

class _SupabaseAutomationDataSource implements AutomationDataSource {
  const _SupabaseAutomationDataSource(this._client);

  final SupabaseClient _client;

  @override
  Future<dynamic> listRules(String businessId) {
    return _client
        .from('automation_rules')
        .select()
        .eq('business_id', businessId)
        .order('created_at', ascending: false)
        .limit(200);
  }

  @override
  Future<dynamic> getRule(String businessId, String ruleId) {
    return _client
        .from('automation_rules')
        .select()
        .eq('business_id', businessId)
        .eq('id', ruleId)
        .limit(1);
  }

  @override
  Future<dynamic> insertRule(Map<String, dynamic> payload) {
    return _client.from('automation_rules').insert(payload).select();
  }

  @override
  Future<dynamic> updateRule({
    required String businessId,
    required String ruleId,
    required Map<String, dynamic> updates,
  }) {
    return _client
        .from('automation_rules')
        .update(updates)
        .eq('business_id', businessId)
        .eq('id', ruleId)
        .select();
  }

  @override
  Future<dynamic> updateRuleStatus({
    required String businessId,
    required String ruleId,
    required Map<String, dynamic> updates,
  }) {
    return _client
        .from('automation_rules')
        .update(updates)
        .eq('business_id', businessId)
        .eq('id', ruleId)
        .select();
  }

  @override
  Future<dynamic> listRunsForBusiness(String businessId, {required int limit}) {
    return _client
        .from('automation_runs')
        .select('*, automation_rules(name)')
        .eq('business_id', businessId)
        .order('started_at', ascending: false)
        .limit(limit);
  }

  @override
  Future<dynamic> getRun(String businessId, String runId) {
    return _client
        .from('automation_runs')
        .select('*, automation_rules(name)')
        .eq('business_id', businessId)
        .eq('id', runId)
        .limit(1);
  }

  @override
  Future<dynamic> listRunsForRule(String businessId, String ruleId) {
    return _client
        .from('automation_runs')
        .select()
        .eq('business_id', businessId)
        .eq('automation_rule_id', ruleId)
        .order('created_at', ascending: false)
        .limit(200);
  }

  @override
  Future<dynamic> listRunSteps(String businessId, String runId) {
    return _client
        .from('automation_run_steps')
        .select('*, automation_runs!inner(business_id)')
        .eq('automation_run_id', runId)
        .eq('automation_runs.business_id', businessId)
        .order('step_index', ascending: true)
        .limit(200);
  }

  @override
  Future<dynamic> insertRun(Map<String, dynamic> runPayload) {
    return Future<dynamic>.error(
      const AutomationRepositoryException(
        kind: AutomationErrorKind.authorization,
        code: 'DIRECT_RUN_PERSISTENCE_UNSUPPORTED',
        message:
            'Direct client inserts into automation_runs are unsupported for authenticated clients. Use execute_automation_rule RPC instead.',
      ),
    );
  }

  @override
  Future<dynamic> insertRunSteps(List<Map<String, dynamic>> stepPayloads) {
    return Future<dynamic>.error(
      const AutomationRepositoryException(
        kind: AutomationErrorKind.authorization,
        code: 'DIRECT_RUN_PERSISTENCE_UNSUPPORTED',
        message:
            'Direct client inserts into automation_run_steps are unsupported for authenticated clients. Use execute_automation_rule RPC instead.',
      ),
    );
  }

  @override
  Future<dynamic> executeRuleRpc(Map<String, dynamic> params) {
    return _client.rpc('execute_automation_rule', params: params);
  }

  @override
  Future<dynamic> testRunRuleRpc(Map<String, dynamic> params) {
    return _client.rpc('test_run_automation_rule', params: params);
  }
}

/// Repository managing automation rules, executions, and step-level audit trails.
///
/// Enforces fail-closed backend persistence and tenant scoping on client reads
/// and writes. Client-side tenant checks are defense-in-depth only and do NOT
/// substitute for authoritative server-side PostgreSQL RLS policies.
///
/// Hard rule deletion (`deleteRule`) is intentionally deferred pending an
/// explicit retention decision because `automation_runs` and
/// `automation_run_steps` reference `automation_rules(id)` with
/// `ON DELETE CASCADE`.
class AutomationRepository {
  AutomationRepository({this.client, AutomationDataSource? dataSource})
    : _injectedDataSource = dataSource;

  final SupabaseClient? client;
  final AutomationDataSource? _injectedDataSource;

  static final AutomationRepository instance = AutomationRepository();

  AutomationDataSource? _testDataSource;

  // Tenant-partitioned cache updated strictly after confirmed backend reads/writes.
  final Map<String, List<AutomationRule>> _businessRulesCache = {};

  @visibleForTesting
  void setDataSourceForTesting(AutomationDataSource? dataSource) {
    _testDataSource = dataSource;
  }

  @visibleForTesting
  List<AutomationRule>? cachedRulesForTesting(String businessId) {
    final list = _businessRulesCache[businessId];
    return list == null ? null : List<AutomationRule>.unmodifiable(list);
  }

  @visibleForTesting
  void clearCacheForTesting() {
    _businessRulesCache.clear();
  }

  @visibleForTesting
  static void resetForTesting() {
    instance._businessRulesCache.clear();
    instance._testDataSource = null;
  }

  AutomationDataSource _requireDataSource() {
    if (_testDataSource != null) return _testDataSource!;
    if (_injectedDataSource != null) return _injectedDataSource;
    if (client != null) return _SupabaseAutomationDataSource(client!);
    try {
      return _SupabaseAutomationDataSource(Supabase.instance.client);
    } catch (_) {
      throw const AutomationRepositoryException(
        kind: AutomationErrorKind.configuration,
        code: 'SUPABASE_NOT_INITIALIZED',
        message:
            'Automation backend is not configured: Supabase client is not initialized.',
      );
    }
  }

  void _requireValidUuid(String value, String fieldName) {
    if (!CurrentBusinessService.isValidUuid(value)) {
      throw AutomationRepositoryException(
        kind: AutomationErrorKind.validation,
        code: 'INVALID_UUID',
        message: 'Invalid $fieldName: expected a valid UUID.',
      );
    }
  }

  /// Lists all automation rules for a business.
  ///
  /// Returns an empty list when the backend query succeeds with zero rows.
  /// Never seeds fabricated default rules or swallows errors.
  Future<List<AutomationRule>> listRules(String businessId) async {
    _requireValidUuid(businessId, 'businessId');
    final ds = _requireDataSource();

    try {
      final response = await ds.listRules(businessId);
      final rows = _parseRowList(response, 'listRules');
      final rules = <AutomationRule>[];
      for (final row in rows) {
        final rule = _parseRuleRow(row, expectedBusinessId: businessId);
        rules.add(rule);
      }
      _businessRulesCache[businessId] = List<AutomationRule>.from(rules);
      return rules;
    } catch (e) {
      throw _classifyError(e, 'listRules');
    }
  }

  /// Retrieves a specific automation rule by ID within [businessId].
  ///
  /// Returns `null` when the backend query succeeds with zero matching rows.
  Future<AutomationRule?> getRule(String businessId, String ruleId) async {
    _requireValidUuid(businessId, 'businessId');
    _requireValidUuid(ruleId, 'ruleId');
    final ds = _requireDataSource();

    try {
      final response = await ds.getRule(businessId, ruleId);
      final rows = _parseRowList(response, 'getRule');
      if (rows.isEmpty) {
        return null;
      }
      final rule = _parseRuleRow(
        rows.first,
        expectedBusinessId: businessId,
        expectedRuleId: ruleId,
      );
      return rule;
    } catch (e) {
      throw _classifyError(e, 'getRule');
    }
  }

  /// Persists (creates or updates) an automation rule on the backend.
  ///
  /// Uses tenant-safe separate write paths:
  /// - New rules: `INSERT` without conflict merge (prevents cross-tenant
  ///   primary-key hijack; a conflicting ID owned by another tenant fails
  ///   with a unique-violation error `23505`).
  /// - Existing rules: `UPDATE` filtered by both `business_id` and `id` with
  ///   immutable ownership fields (`id`, `business_id`, `created_at`,
  ///   `created_by`) stripped from the update payload.
  ///
  /// Reports success and updates the tenant cache ONLY after backend
  /// confirmation returns exactly one matching persisted row.
  Future<AutomationRule> saveRule(AutomationRule rule) async {
    _requireValidUuid(rule.businessId, 'businessId');
    _requireValidUuid(rule.id, 'ruleId');

    final validationErrors = rule.isActive
        ? rule.validateForActivation()
        : rule.validateForDraft();
    if (validationErrors.isNotEmpty) {
      throw AutomationRepositoryException(
        kind: AutomationErrorKind.validation,
        code: 'RULE_VALIDATION_FAILED',
        message: validationErrors.join(' '),
      );
    }

    final ds = _requireDataSource();

    try {
      final existing = await getRule(rule.businessId, rule.id);
      AutomationRule ruleToSave = rule;
      final dynamic response;

      if (existing == null) {
        response = await ds.insertRule(ruleToSave.toJson());
      } else {
        final isVersionBump =
            existing.isActive &&
            (existing.triggerType != rule.triggerType ||
                existing.conditions.length != rule.conditions.length ||
                existing.actions.length != rule.actions.length);

        ruleToSave = rule.copyWith(
          version: isVersionBump ? existing.version + 1 : existing.version,
          updatedAt: DateTime.now().toUtc(),
        );

        final updates = Map<String, dynamic>.from(ruleToSave.toJson())
          ..remove('id')
          ..remove('business_id')
          ..remove('created_at')
          ..remove('created_by');

        response = await ds.updateRule(
          businessId: ruleToSave.businessId,
          ruleId: ruleToSave.id,
          updates: updates,
        );
      }

      final rows = _parseRowList(response, 'saveRule');
      if (rows.isEmpty) {
        throw AutomationRepositoryException(
          kind: AutomationErrorKind.notFound,
          code: existing == null ? 'ZERO_ROWS_PERSISTED' : 'ZERO_ROWS_UPDATED',
          message: existing == null
              ? 'Backend did not confirm persisted automation rule row on insert.'
              : 'No automation rule updated for ruleId=${ruleToSave.id} within businessId=${ruleToSave.businessId}.',
        );
      }
      if (rows.length != 1) {
        throw AutomationRepositoryException(
          kind: AutomationErrorKind.malformedResponse,
          code: 'UNEXPECTED_ROW_COUNT',
          message:
              'Expected exactly 1 confirmed automation rule row on save, got ${rows.length}.',
        );
      }

      final persisted = _parseRuleRow(
        rows.first,
        expectedBusinessId: ruleToSave.businessId,
        expectedRuleId: ruleToSave.id,
        expectedStatus: ruleToSave.status,
      );

      _upsertCacheRule(persisted);
      return persisted;
    } catch (e) {
      throw _classifyError(e, 'saveRule');
    }
  }

  /// Updates the status of an automation rule (e.g. pause, resume, archive)
  /// strictly scoped by [businessId] and [ruleId].
  ///
  /// When transitioning to [AutomationRuleStatus.active], loads the persisted
  /// rule within [businessId] and runs [AutomationRule.validateForActivation]
  /// BEFORE dispatching the status update. Missing or invalid rules are
  /// rejected without sending a status write.
  ///
  /// Throws [AutomationRepositoryException] with [AutomationErrorKind.notFound]
  /// if zero rows are updated, without mutating the cache.
  Future<AutomationRule> updateStatus(
    String businessId,
    String ruleId,
    AutomationRuleStatus newStatus,
  ) async {
    _requireValidUuid(businessId, 'businessId');
    _requireValidUuid(ruleId, 'ruleId');
    final ds = _requireDataSource();

    try {
      if (newStatus == AutomationRuleStatus.active) {
        final existing = await getRule(businessId, ruleId);
        if (existing == null) {
          throw AutomationRepositoryException(
            kind: AutomationErrorKind.notFound,
            code: 'RULE_NOT_FOUND',
            message:
                'Cannot activate missing automation rule ruleId=$ruleId within businessId=$businessId.',
          );
        }
        final activationErrors = existing.validateForActivation();
        if (activationErrors.isNotEmpty) {
          throw AutomationRepositoryException(
            kind: AutomationErrorKind.validation,
            code: 'RULE_ACTIVATION_VALIDATION_FAILED',
            message: activationErrors.join(' '),
          );
        }
      }

      final nowIso = DateTime.now().toUtc().toIso8601String();
      final updates = <String, dynamic>{
        'status': newStatus.toDbString(),
        'updated_at': nowIso,
        if (newStatus == AutomationRuleStatus.active) 'activated_at': nowIso,
        if (newStatus == AutomationRuleStatus.paused) 'paused_at': nowIso,
      };

      final response = await ds.updateRuleStatus(
        businessId: businessId,
        ruleId: ruleId,
        updates: updates,
      );
      final rows = _parseRowList(response, 'updateStatus');
      if (rows.isEmpty) {
        throw AutomationRepositoryException(
          kind: AutomationErrorKind.notFound,
          code: 'ZERO_ROWS_UPDATED',
          message:
              'No automation rule updated for ruleId=$ruleId within businessId=$businessId.',
        );
      }
      if (rows.length != 1) {
        throw AutomationRepositoryException(
          kind: AutomationErrorKind.malformedResponse,
          code: 'UNEXPECTED_ROW_COUNT',
          message:
              'Expected exactly 1 confirmed automation rule row on status update, got ${rows.length}.',
        );
      }

      final persisted = _parseRuleRow(
        rows.first,
        expectedBusinessId: businessId,
        expectedRuleId: ruleId,
        expectedStatus: newStatus,
      );

      _upsertCacheRule(persisted);
      return persisted;
    } catch (e) {
      throw _classifyError(e, 'updateStatus');
    }
  }

  /// Executes an automation rule authoritatively via PostgreSQL RPC `execute_automation_rule`.
  ///
  /// Matches validated Slice 4 candidate `215500` contract:
  /// `execute_automation_rule(p_business_id, p_rule_id, p_trigger_context,
  /// p_idempotency_key, p_dry_run, p_trigger_type, p_is_retry, p_retry_of_run_id)`.
  ///
  /// Never executes direct client inserts into `automation_runs`.
  Future<Map<String, dynamic>> executeRuleOnServer({
    required String businessId,
    required String ruleId,
    required Map<String, dynamic> context,
    String? idempotencyKey,
    bool isDryRun = false,
    String? triggerType,
    bool isRetry = false,
    String? retryOfRunId,
  }) async {
    _requireValidUuid(businessId, 'businessId');
    _requireValidUuid(ruleId, 'ruleId');

    final trimmedKey = idempotencyKey?.trim();
    if (!isDryRun && (trimmedKey == null || trimmedKey.isEmpty)) {
      throw const AutomationRepositoryException(
        kind: AutomationErrorKind.validation,
        code: 'MISSING_IDEMPOTENCY_KEY',
        message: 'Idempotency key is required for non-dry-run execution.',
      );
    }

    final trimmedRetryOfRunId = retryOfRunId?.trim();
    if (isRetry) {
      if (isDryRun) {
        throw const AutomationRepositoryException(
          kind: AutomationErrorKind.validation,
          code: 'INVALID_RETRY_DRY_RUN',
          message: 'Retry execution cannot be combined with dry-run mode.',
        );
      }
      if (trimmedRetryOfRunId == null || trimmedRetryOfRunId.isEmpty) {
        throw const AutomationRepositoryException(
          kind: AutomationErrorKind.validation,
          code: 'MISSING_RETRY_PARENT_RUN_ID',
          message: 'retryOfRunId is required when isRetry is true.',
        );
      }
      _requireValidUuid(trimmedRetryOfRunId, 'retryOfRunId');
    } else if (trimmedRetryOfRunId != null && trimmedRetryOfRunId.isNotEmpty) {
      throw const AutomationRepositoryException(
        kind: AutomationErrorKind.validation,
        code: 'UNEXPECTED_RETRY_PARENT_RUN_ID',
        message: 'retryOfRunId must be omitted unless isRetry is true.',
      );
    }

    final trimmedTriggerType = triggerType?.trim();
    if (triggerType != null &&
        (trimmedTriggerType == null || trimmedTriggerType.isEmpty)) {
      throw const AutomationRepositoryException(
        kind: AutomationErrorKind.validation,
        code: 'INVALID_TRIGGER_TYPE',
        message: 'triggerType cannot be blank when provided.',
      );
    }

    final ds = _requireDataSource();

    try {
      final response = await ds.executeRuleRpc({
        'p_business_id': businessId,
        'p_rule_id': ruleId,
        'p_trigger_context': context,
        'p_idempotency_key':
            (trimmedKey == null || trimmedKey.isEmpty) ? null : trimmedKey,
        'p_dry_run': isDryRun,
        'p_trigger_type': trimmedTriggerType,
        'p_is_retry': isRetry,
        'p_retry_of_run_id': isRetry ? trimmedRetryOfRunId : null,
      });
      final outcome = _parseObjectMap(response, 'executeRuleOnServer');
      if (isDryRun) {
        _validatePreview(outcome);
      } else {
        _validateExecution(
          outcome,
          ruleId: ruleId,
          key: trimmedKey!,
          retryParentId: isRetry ? trimmedRetryOfRunId : null,
        );
      }
      return outcome;
    } catch (e) {
      throw _classifyError(e, 'executeRuleOnServer');
    }
  }

  /// Runs a truthful dry-run preview via PostgreSQL RPC `test_run_automation_rule`.
  ///
  /// Matches validated Slice 4 candidate `215500` contract:
  /// `test_run_automation_rule(p_business_id, p_rule, p_trigger_context)`.
  Future<Map<String, dynamic>> testRunRuleOnServer({
    required String businessId,
    required AutomationRule rule,
    required Map<String, dynamic> context,
  }) async {
    _requireValidUuid(businessId, 'businessId');
    _requireValidUuid(rule.businessId, 'rule.businessId');
    _requireValidUuid(rule.id, 'ruleId');
    if (rule.businessId != businessId) {
      throw const AutomationRepositoryException(
        kind: AutomationErrorKind.authorization,
        code: 'TENANT_CONTEXT_MISMATCH',
        message:
            'Rule businessId does not match the requested businessId context.',
      );
    }
    final ds = _requireDataSource();

    try {
      final response = await ds.testRunRuleRpc({
        'p_business_id': businessId,
        'p_rule': rule.toJson(),
        'p_trigger_context': context,
      });
      final preview = _parseObjectMap(response, 'testRunRuleOnServer');
      _validatePreview(preview);
      return preview;
    } catch (e) {
      throw _classifyError(e, 'testRunRuleOnServer');
    }
  }

  void _validateExecution(
    Map<String, dynamic> outcome, {
    required String ruleId,
    required String key,
    required String? retryParentId,
  }) {
    const unconfirmed = AutomationRepositoryException(
      kind: AutomationErrorKind.malformedResponse,
      code: 'UNCONFIRMED_EXECUTION',
      message: 'The execution response did not confirm the submitted request.',
    );
    if (outcome['idempotency_key'] != key) throw unconfirmed;

    final status = outcome['status'];
    final duplicate = outcome['duplicate_delivery'];
    final rolledBack = outcome['rolled_back'];
    if (status == 'rejected_inactive') {
      const inactiveStatuses = {'draft', 'paused', 'disabled', 'archived'};
      if (outcome['persisted'] != false ||
          outcome['rule_id'] != ruleId.toLowerCase() ||
          !inactiveStatuses.contains(outcome['rule_status']) ||
          outcome['run_id'] != null ||
          outcome['retry_of_run_id'] != null ||
          outcome['attempt_number'] != null ||
          outcome['action_results'] != null ||
          (duplicate != null && duplicate != false) ||
          (rolledBack != null && rolledBack != false)) {
        throw unconfirmed;
      }
      return;
    }

    final runId = outcome['run_id'];
    final parentId = outcome['retry_of_run_id'];
    final attempt = outcome['attempt_number'];
    final actionResults = outcome['action_results'];
    const terminal = {'succeeded', 'skipped', 'failed'};
    const inProgress = {'queued', 'running'};
    if (outcome['persisted'] != true ||
        runId is! String ||
        !CurrentBusinessService.isValidUuid(runId) ||
        duplicate is! bool ||
        attempt is! int ||
        attempt < 1 ||
        !outcome.containsKey('retry_of_run_id') ||
        (!terminal.contains(status) &&
            !(duplicate && inProgress.contains(status))) ||
        (rolledBack != null && rolledBack is! bool) ||
        (status != 'failed' && rolledBack == true) ||
        (status == 'failed' && !duplicate && rolledBack != true) ||
        (status != 'succeeded' && actionResults != null) ||
        (status == 'succeeded' &&
            !duplicate &&
            (!_isObjectList(actionResults) ||
                (actionResults as List).isEmpty))) {
      throw unconfirmed;
    }

    if (parentId == null) {
      if (attempt != 1 || retryParentId != null) throw unconfirmed;
      return;
    }
    // Re-delivery of Run Now can return the latest retry child for the key.
    if (parentId is! String ||
        !CurrentBusinessService.isValidUuid(parentId) ||
        parentId.toLowerCase() == runId.toLowerCase() ||
        attempt < 2 ||
        (retryParentId == null && !duplicate) ||
        (retryParentId != null &&
            parentId.toLowerCase() != retryParentId.toLowerCase())) {
      throw unconfirmed;
    }
  }

  void _validatePreview(Map<String, dynamic> preview) {
    const unconfirmed = AutomationRepositoryException(
      kind: AutomationErrorKind.malformedResponse,
      code: 'UNCONFIRMED_PREVIEW',
      message: 'The server did not confirm a consistent simulation result.',
    );
    if (preview['dry_run'] != true ||
        preview['persisted'] != false ||
        preview['location_allowed'] is! bool ||
        preview['trigger_matched'] is! bool ||
        preview['conditions_passed'] is! bool ||
        preview['has_unsupported_conditions'] is! bool ||
        preview['has_invalid_actions'] is! bool ||
        (preview['trigger_reason'] != null &&
            preview['trigger_reason'] is! String) ||
        preview['run_id'] != null ||
        !_isObjectList(preview['condition_results']) ||
        !_isObjectList(preview['proposed_actions']) ||
        !_isObjectList(preview['unsupported_actions']) ||
        !_isObjectList(preview['incomplete_actions']) ||
        !_isObjectList(preview['blocked_actions'])) {
      throw unconfirmed;
    }

    final hasActionGaps =
        preview['has_invalid_actions'] == true ||
        (preview['unsupported_actions'] as List).isNotEmpty ||
        (preview['incomplete_actions'] as List).isNotEmpty;
    final hasBlockedActions = (preview['blocked_actions'] as List).isNotEmpty;
    final eligible =
        !hasActionGaps &&
        !hasBlockedActions &&
        preview['location_allowed'] == true &&
        preview['trigger_matched'] == true &&
        preview['conditions_passed'] == true &&
        preview['has_unsupported_conditions'] == false;
    final status = switch ((hasActionGaps, hasBlockedActions, eligible)) {
      (true, _, _) => 'blocked_unsupported_or_incomplete',
      (_, true, _) => 'blocked_authorization_or_entity',
      (_, _, true) => 'would_execute',
      _ => 'skipped',
    };
    final proposedActions = (preview['proposed_actions'] as List).cast<Map>();
    if (preview['status'] != status ||
        preview['would_execute'] != eligible ||
        (proposedActions.isEmpty && preview['has_invalid_actions'] != true)) {
      throw unconfirmed;
    }
    for (final action in proposedActions) {
      final supported = action['is_supported'];
      final complete = action['is_complete'];
      final executable = action['is_executable'];
      if (supported is! bool ||
          complete is! bool ||
          executable is! bool ||
          (executable && (!supported || !complete)) ||
          (eligible && !executable)) {
        throw unconfirmed;
      }
    }
  }

  bool _isObjectList(Object? value) =>
      value is List && value.every((item) => item is Map<String, dynamic>);

  /// Direct client persistence of `automation_runs` / `automation_run_steps` is
  /// unsupported for authenticated production clients (tables are `SELECT`-only
  /// under baseline migration `055` and validated candidate `215500`).
  ///
  /// Fails closed before issuing any backend write. Callers must use
  /// [executeRuleOnServer] (`execute_automation_rule` RPC) instead.
  Future<void> recordRun(
    AutomationRun run,
    List<AutomationRunStep> steps,
  ) async {
    throw const AutomationRepositoryException(
      kind: AutomationErrorKind.authorization,
      code: 'DIRECT_RUN_PERSISTENCE_UNSUPPORTED',
      message:
          'Direct client inserts into automation_runs and automation_run_steps are unsupported for authenticated clients. Use executeRuleOnServer (execute_automation_rule RPC) instead.',
    );
  }

  /// Lists execution history runs across all rules for [businessId].
  ///
  /// Returns an empty list when the backend query succeeds with zero rows.
  Future<List<AutomationRun>> listRunsForBusiness(
    String businessId, {
    int limit = 50,
  }) async {
    _requireValidUuid(businessId, 'businessId');
    if (limit <= 0) {
      throw const AutomationRepositoryException(
        kind: AutomationErrorKind.validation,
        code: 'INVALID_LIMIT',
        message: 'Limit must be greater than zero.',
      );
    }

    final ds = _requireDataSource();

    try {
      final response = await ds.listRunsForBusiness(businessId, limit: limit);
      final rows = _parseRowList(response, 'listRunsForBusiness');
      final runs = <AutomationRun>[];
      for (final row in rows) {
        final map = Map<String, dynamic>.from(row);
        final ruleMap = map['automation_rules'];
        if (ruleMap is Map && ruleMap['name'] != null) {
          map['rule_name_snapshot'] = ruleMap['name'];
        }
        runs.add(_parseRunRow(map, expectedBusinessId: businessId));
      }
      return runs;
    } catch (e) {
      throw _classifyError(e, 'listRunsForBusiness');
    }
  }

  /// Fetches a single automation run by [runId] strictly scoped to [businessId].
  ///
  /// Returns null when the backend query succeeds with zero rows.
  /// Rejects cross-tenant, mismatched-ID, or malformed rows.
  Future<AutomationRun?> getRun(String businessId, String runId) async {
    _requireValidUuid(businessId, 'businessId');
    _requireValidUuid(runId, 'runId');
    final ds = _requireDataSource();

    try {
      final response = await ds.getRun(businessId, runId);
      final rows = _parseRowList(response, 'getRun');
      if (rows.isEmpty) return null;
      if (rows.length > 1) {
        throw const AutomationRepositoryException(
          kind: AutomationErrorKind.malformedResponse,
          code: 'MULTIPLE_RUNS_RETURNED',
          message: 'Expected at most one automation run for the requested ID.',
        );
      }
      final map = Map<String, dynamic>.from(rows.single);
      final ruleMap = map['automation_rules'];
      if (ruleMap is Map && ruleMap['name'] != null) {
        map['rule_name_snapshot'] = ruleMap['name'];
      }
      final parsed = _parseRunRow(map, expectedBusinessId: businessId);
      if (parsed.id != runId) {
        throw const AutomationRepositoryException(
          kind: AutomationErrorKind.malformedResponse,
          code: 'RUN_ID_MISMATCH',
          message: 'Returned automation run ID does not match requested ID.',
        );
      }
      return parsed;
    } catch (e) {
      throw _classifyError(e, 'getRun');
    }
  }

  /// Lists execution history runs for [ruleId] strictly scoped to [businessId].
  Future<List<AutomationRun>> listRuns(String businessId, String ruleId) async {
    _requireValidUuid(businessId, 'businessId');
    _requireValidUuid(ruleId, 'ruleId');
    final ds = _requireDataSource();

    try {
      final response = await ds.listRunsForRule(businessId, ruleId);
      final rows = _parseRowList(response, 'listRuns');
      return rows
          .map(
            (row) => _parseRunRow(
              row,
              expectedBusinessId: businessId,
              expectedRuleId: ruleId,
            ),
          )
          .toList();
    } catch (e) {
      throw _classifyError(e, 'listRuns');
    }
  }

  /// Lists steps for [runId] strictly scoped to [businessId].
  ///
  /// Fails closed if joined parent `automation_runs.business_id` evidence is
  /// missing, null, malformed, or belongs to a different tenant, or if any
  /// step ID or parent run ID is not a valid matching UUID.
  Future<List<AutomationRunStep>> listRunSteps(
    String businessId,
    String runId,
  ) async {
    _requireValidUuid(businessId, 'businessId');
    _requireValidUuid(runId, 'runId');
    final ds = _requireDataSource();

    try {
      final response = await ds.listRunSteps(businessId, runId);
      final rows = _parseRowList(response, 'listRunSteps');
      final steps = <AutomationRunStep>[];
      for (final row in rows) {
        final joinedRun = row['automation_runs'];
        if (joinedRun is! Map) {
          throw const AutomationRepositoryException(
            kind: AutomationErrorKind.malformedResponse,
            code: 'MISSING_STEP_TENANT_CONTEXT',
            message:
                'Rejected automation_run_steps row: missing joined automation_runs tenant context.',
          );
        }
        final joinedBiz = joinedRun['business_id']?.toString() ?? '';
        if (!CurrentBusinessService.isValidUuid(joinedBiz)) {
          throw const AutomationRepositoryException(
            kind: AutomationErrorKind.malformedResponse,
            code: 'INVALID_STEP_TENANT_CONTEXT',
            message:
                'Rejected automation_run_steps row: missing or malformed joined automation_runs.business_id.',
          );
        }
        if (joinedBiz != businessId) {
          throw const AutomationRepositoryException(
            kind: AutomationErrorKind.authorization,
            code: 'CROSS_TENANT_DATA_DETECTED',
            message:
                'Rejected cross-tenant automation run step outside requested business scope.',
          );
        }

        final rawStepId = row['id']?.toString() ?? '';
        final rawParentRunId = row['automation_run_id']?.toString() ?? '';
        if (!CurrentBusinessService.isValidUuid(rawStepId) ||
            !CurrentBusinessService.isValidUuid(rawParentRunId)) {
          throw const AutomationRepositoryException(
            kind: AutomationErrorKind.malformedResponse,
            code: 'INVALID_STEP_ROW',
            message:
                'Malformed automation_run_steps row: missing valid UUID for id or automation_run_id.',
          );
        }
        if (rawParentRunId != runId) {
          throw const AutomationRepositoryException(
            kind: AutomationErrorKind.malformedResponse,
            code: 'STEP_RUN_ID_MISMATCH',
            message:
                'Malformed automation_run_steps row: parent automation_run_id did not match requested runId.',
          );
        }
        steps.add(AutomationRunStep.fromJson(row));
      }
      return steps;
    } catch (e) {
      throw _classifyError(e, 'listRunSteps');
    }
  }

  void _upsertCacheRule(AutomationRule persisted) {
    final currentList = List<AutomationRule>.from(
      _businessRulesCache[persisted.businessId] ?? const <AutomationRule>[],
    );
    final index = currentList.indexWhere((r) => r.id == persisted.id);
    if (index >= 0) {
      currentList[index] = persisted;
    } else {
      currentList.insert(0, persisted);
    }
    _businessRulesCache[persisted.businessId] = currentList;
  }

  List<Map<String, dynamic>> _parseRowList(dynamic response, String operation) {
    if (response is! List) {
      throw AutomationRepositoryException(
        kind: AutomationErrorKind.malformedResponse,
        code: 'EXPECTED_LIST',
        message: 'Malformed backend response for $operation: expected List.',
      );
    }
    final result = <Map<String, dynamic>>[];
    for (final item in response) {
      if (item is! Map) {
        throw AutomationRepositoryException(
          kind: AutomationErrorKind.malformedResponse,
          code: 'EXPECTED_ROW_MAP',
          message:
              'Malformed backend response for $operation: expected row Map.',
        );
      }
      result.add(Map<String, dynamic>.from(item));
    }
    return result;
  }

  Map<String, dynamic> _parseObjectMap(dynamic response, String operation) {
    if (response is! Map) {
      throw AutomationRepositoryException(
        kind: AutomationErrorKind.malformedResponse,
        code: 'EXPECTED_OBJECT_MAP',
        message: 'Malformed backend response for $operation: expected Map.',
      );
    }
    return Map<String, dynamic>.from(response);
  }

  AutomationRule _parseRuleRow(
    Map<String, dynamic> row, {
    required String expectedBusinessId,
    String? expectedRuleId,
    AutomationRuleStatus? expectedStatus,
  }) {
    final rawId = row['id']?.toString() ?? '';
    final rawBiz = row['business_id']?.toString() ?? '';
    if (!CurrentBusinessService.isValidUuid(rawId) ||
        !CurrentBusinessService.isValidUuid(rawBiz)) {
      throw const AutomationRepositoryException(
        kind: AutomationErrorKind.malformedResponse,
        code: 'INVALID_RULE_ROW',
        message:
            'Malformed automation_rules row: missing valid UUID for id or business_id.',
      );
    }
    if (rawBiz != expectedBusinessId) {
      throw const AutomationRepositoryException(
        kind: AutomationErrorKind.authorization,
        code: 'CROSS_TENANT_DATA_DETECTED',
        message:
            'Rejected cross-tenant automation rule outside requested business scope.',
      );
    }
    if (expectedRuleId != null && rawId != expectedRuleId) {
      throw const AutomationRepositoryException(
        kind: AutomationErrorKind.malformedResponse,
        code: 'RULE_ID_MISMATCH',
        message:
            'Persisted automation rule ID did not match requested rule ID.',
      );
    }
    if (expectedStatus != null && row['status'] != expectedStatus.toDbString()) {
      throw const AutomationRepositoryException(
        kind: AutomationErrorKind.malformedResponse,
        code: 'RULE_STATUS_MISMATCH',
        message: 'The server did not confirm the requested automation status.',
      );
    }
    return AutomationRule.fromJson(row);
  }

  AutomationRun _parseRunRow(
    Map<String, dynamic> row, {
    required String expectedBusinessId,
    String? expectedRuleId,
    String? expectedRunId,
  }) {
    final rawId = row['id']?.toString() ?? '';
    final rawBiz = row['business_id']?.toString() ?? '';
    final rawRuleId = row['automation_rule_id']?.toString() ?? '';
    if (!CurrentBusinessService.isValidUuid(rawId) ||
        !CurrentBusinessService.isValidUuid(rawBiz) ||
        !CurrentBusinessService.isValidUuid(rawRuleId)) {
      throw const AutomationRepositoryException(
        kind: AutomationErrorKind.malformedResponse,
        code: 'INVALID_RUN_ROW',
        message:
            'Malformed automation_runs row: missing valid UUID for id, business_id, or automation_rule_id.',
      );
    }
    if (rawBiz != expectedBusinessId) {
      throw const AutomationRepositoryException(
        kind: AutomationErrorKind.authorization,
        code: 'CROSS_TENANT_DATA_DETECTED',
        message:
            'Rejected cross-tenant automation run outside requested business scope.',
      );
    }
    if (expectedRunId != null && rawId != expectedRunId) {
      throw const AutomationRepositoryException(
        kind: AutomationErrorKind.malformedResponse,
        code: 'RUN_ID_MISMATCH',
        message: 'Returned automation run ID did not match expected run ID.',
      );
    }
    if (expectedRuleId != null && rawRuleId != expectedRuleId) {
      throw const AutomationRepositoryException(
        kind: AutomationErrorKind.malformedResponse,
        code: 'RUN_RULE_ID_MISMATCH',
        message: 'Returned automation run did not match requested rule ID.',
      );
    }
    return AutomationRun.fromJson(row);
  }

  AutomationRepositoryException _classifyError(Object error, String operation) {
    if (error is AutomationRepositoryException) {
      return error;
    }

    if (error is PostgrestException) {
      final code = error.code?.trim();
      final lowerMsg = '${error.message} ${error.details ?? ''}'.toLowerCase();

      if (code == '42501' ||
          code == '403' ||
          lowerMsg.contains('permission denied') ||
          lowerMsg.contains('row-level security') ||
          lowerMsg.contains('access denied')) {
        return AutomationRepositoryException(
          kind: AutomationErrorKind.authorization,
          code: code ?? '42501',
          message: _sanitizeErrorMessage(
            'Authorization denied during $operation: ${error.message}',
          ),
        );
      }

      if (code == 'PGRST301' ||
          code == 'PGRST302' ||
          code == '401' ||
          lowerMsg.contains('jwt') ||
          lowerMsg.contains('unauthorized') ||
          lowerMsg.contains('authentication required') ||
          lowerMsg.contains('not authenticated')) {
        return AutomationRepositoryException(
          kind: AutomationErrorKind.authentication,
          code: code ?? '401',
          message: _sanitizeErrorMessage(
            'Authentication required during $operation: ${error.message}',
          ),
        );
      }

      if (code == '42P01' ||
          code == '42703' ||
          code == '42883' ||
          code == 'PGRST202' ||
          code == 'PGRST204' ||
          code == 'PGRST205' ||
          lowerMsg.contains('does not exist') ||
          lowerMsg.contains('could not find the table') ||
          lowerMsg.contains('schema cache')) {
        return AutomationRepositoryException(
          kind: AutomationErrorKind.schema,
          code: code,
          message: _sanitizeErrorMessage(
            'Schema error during $operation: ${error.message}',
          ),
        );
      }

      if (code == '22P02' ||
          code == '22023' ||
          code == '23502' ||
          code == '23503' ||
          code == '23505' ||
          code == '23514') {
        return AutomationRepositoryException(
          kind: AutomationErrorKind.validation,
          code: code,
          message: _sanitizeErrorMessage(
            'Database constraint/validation error during $operation: ${error.message}',
          ),
        );
      }

      return AutomationRepositoryException(
        kind: AutomationErrorKind.unknown,
        code: code,
        message: _sanitizeErrorMessage(
          'Backend error during $operation: ${error.message}',
        ),
      );
    }

    if (error is AuthException) {
      final status = error.statusCode?.trim();
      final kind = status == '403'
          ? AutomationErrorKind.authorization
          : AutomationErrorKind.authentication;
      return AutomationRepositoryException(
        kind: kind,
        code: status,
        message: _sanitizeErrorMessage(
          'Auth error during $operation: ${error.message}',
        ),
      );
    }

    if (error is FormatException || error is TypeError) {
      return AutomationRepositoryException(
        kind: AutomationErrorKind.malformedResponse,
        code: 'MALFORMED_RESPONSE',
        message: _sanitizeErrorMessage(
          'Malformed response during $operation: $error',
        ),
      );
    }

    final raw = error.toString();
    final lower = raw.toLowerCase();
    if (lower.contains('socketexception') ||
        lower.contains('clientexception') ||
        lower.contains('handshakeexception') ||
        lower.contains('timeoutexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('connection refused') ||
        lower.contains('connection closed') ||
        lower.contains('network is unreachable')) {
      return AutomationRepositoryException(
        kind: AutomationErrorKind.transport,
        code: 'TRANSPORT_ERROR',
        message: _sanitizeErrorMessage(
          'Network/transport error during $operation: $raw',
        ),
      );
    }

    return AutomationRepositoryException(
      kind: AutomationErrorKind.unknown,
      message: _sanitizeErrorMessage(
        'Unexpected error during $operation: $raw',
      ),
    );
  }

  static String _sanitizeErrorMessage(String raw) {
    var sanitized = raw;
    // Redact Bearer tokens and JWTs
    sanitized = sanitized.replaceAll(
      RegExp(r'Bearer\s+[A-Za-z0-9\-_\.=]+', caseSensitive: false),
      'Bearer [REDACTED]',
    );
    sanitized = sanitized.replaceAll(
      RegExp(r'eyJ[A-Za-z0-9\-_]+\.[A-Za-z0-9\-_]+\.[A-Za-z0-9\-_]+'),
      '[REDACTED_JWT]',
    );
    // Redact Supabase secret / service keys
    sanitized = sanitized.replaceAll(
      RegExp(r'sb_secret_[A-Za-z0-9\-_]+'),
      '[REDACTED_SECRET]',
    );
    // Redact PostgreSQL connection URIs with passwords
    sanitized = sanitized.replaceAll(
      RegExp(r'postgres(?:ql)?://[^\s]+', caseSensitive: false),
      'postgresql://[REDACTED]',
    );
    sanitized = sanitized.replaceAll(
      RegExp(r'(password|apikey|api_key)\s*[=:]\s*\S+', caseSensitive: false),
      r'$1=[REDACTED]',
    );
    return sanitized;
  }
}
