import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/features/automations/data/automation_repository.dart';
import 'package:threadstock/features/automations/domain/models/automation_action.dart';
import 'package:threadstock/features/automations/domain/models/automation_rule.dart';
import 'package:threadstock/features/automations/domain/models/automation_run.dart';
import 'package:threadstock/features/automations/domain/models/automation_run_step.dart';

void main() {
  const bizA = '10000000-0000-4000-8000-000000000001';
  const bizB = '10000000-0000-4000-8000-000000000002';
  const ruleIdA = '20000000-0000-4000-8000-000000000001';
  const parentRunId = '30000000-0000-4000-8000-000000000001';
  const childRunId = '30000000-0000-4000-8000-000000000002';
  const stepIdA = '40000000-0000-4000-8000-000000000001';

  SupabaseClient createMockSupabaseClient(
    Future<http.Response> Function(http.Request request) handler,
  ) {
    final mockHttp = MockClient((request) async {
      final raw = await handler(request);
      return http.Response.bytes(
        raw.bodyBytes,
        raw.statusCode,
        request: request,
        headers: raw.headers,
        reasonPhrase: raw.reasonPhrase,
      );
    });
    return SupabaseClient(
      'https://example.supabase.co',
      'public-anon-key-for-offline-tests',
      httpClient: mockHttp,
    );
  }

  AutomationRule buildRule({String businessId = bizA, String id = ruleIdA}) {
    final now = DateTime.utc(2026, 11, 21, 12, 0, 0);
    return AutomationRule(
      id: id,
      businessId: businessId,
      name: 'Low Stock Draft PO',
      status: AutomationRuleStatus.active,
      triggerType: AutomationTriggerType.inventoryBelowThreshold,
      triggerConfig: const {'threshold': 10},
      conditions: const [],
      actions: const [
        AutomationAction(
          type: AutomationActionType.createDraftPurchaseOrder,
          quantityUnits: 25,
        ),
      ],
      locationScope: const AutomationLocationScope(isAllLocations: true),
      createdAt: now,
      updatedAt: now,
    );
  }

  group('Module 10 Stage 1 Slice 5 — Production Adapter MockClient RPC Alignment', () {
    test(
      'executeRuleOnServer calls /rest/v1/rpc/execute_automation_rule with exact 8 candidate 215500 parameters and omits p_expected_fingerprint',
      () async {
        final recorded = <http.Request>[];
        final client = createMockSupabaseClient((request) async {
          recorded.add(request);
          return http.Response(
            jsonEncode({
              'status': 'succeeded',
              'run_id': parentRunId,
              'attempt_number': 1,
              'retry_of_run_id': null,
              'idempotency_key': 'key-exec-001',
              'duplicate_delivery': false,
              'persisted': true,
              'action_results': [
                {
                  'action_index': 0,
                  'step_name': 'log_audit_event',
                  'input_snapshot': {'type': 'log_audit_event'},
                  'output_snapshot': {
                    'audit_event': 'automation_executed',
                    'rule_id': ruleIdA,
                    'run_id': parentRunId,
                  },
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final repo = AutomationRepository(client: client);
        final result = await repo.executeRuleOnServer(
          businessId: bizA,
          ruleId: ruleIdA,
          context: const {'available_qty': 4},
          idempotencyKey: '  key-exec-001  ',
          isDryRun: false,
          triggerType: 'inventory_below_threshold',
        );

        expect(recorded.length, equals(1));
        expect(recorded.first.method, equals('POST'));
        expect(
          recorded.first.url.path,
          endsWith('/rest/v1/rpc/execute_automation_rule'),
        );

        final body = jsonDecode(recorded.first.body) as Map<String, dynamic>;
        expect(
          body.keys.toSet(),
          equals({
            'p_business_id',
            'p_rule_id',
            'p_trigger_context',
            'p_idempotency_key',
            'p_dry_run',
            'p_trigger_type',
            'p_is_retry',
            'p_retry_of_run_id',
          }),
        );
        expect(body.containsKey('p_expected_fingerprint'), isFalse);
        expect(body['p_business_id'], equals(bizA));
        expect(body['p_rule_id'], equals(ruleIdA));
        expect(body['p_trigger_context'], equals({'available_qty': 4}));
        expect(body['p_idempotency_key'], equals('key-exec-001'));
        expect(body['p_dry_run'], isFalse);
        expect(body['p_trigger_type'], equals('inventory_below_threshold'));
        expect(body['p_is_retry'], isFalse);
        expect(body['p_retry_of_run_id'], isNull);

        expect(result['status'], equals('succeeded'));
        expect(result['run_id'], equals(parentRunId));
        expect(result['attempt_number'], equals(1));
      },
    );

    test(
      'executeRuleOnServer dispatches explicit retry payload and preserves duplicate_delivery, rejected_inactive, rolled_back, and attempt_number responses',
      () async {
        final recorded = <http.Request>[];
        final responses = <Map<String, dynamic>>[
          {
            'status': 'failed',
            'run_id': parentRunId,
            'attempt_number': 1,
            'retry_of_run_id': null,
            'idempotency_key': 'key-rb-1',
            'rolled_back': true,
            'duplicate_delivery': false,
            'persisted': true,
          },
          {
            'status': 'succeeded',
            'run_id': childRunId,
            'attempt_number': 2,
            'retry_of_run_id': parentRunId,
            'idempotency_key': 'key-rb-1',
            'duplicate_delivery': true,
            'persisted': true,
          },
          {
            'status': 'rejected_inactive',
            'persisted': false,
            'rule_id': ruleIdA,
            'rule_status': 'paused',
            'idempotency_key': 'key-paused-1',
          },
        ];
        var callIndex = 0;

        final client = createMockSupabaseClient((request) async {
          recorded.add(request);
          final payload = responses[callIndex++];
          return http.Response(
            jsonEncode(payload),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final repo = AutomationRepository(client: client);

        final failedRes = await repo.executeRuleOnServer(
          businessId: bizA,
          ruleId: ruleIdA,
          context: const {'batch': 1},
          idempotencyKey: 'key-rb-1',
        );
        expect(failedRes['status'], equals('failed'));
        expect(failedRes['rolled_back'], isTrue);
        expect(failedRes['attempt_number'], equals(1));

        final retryRes = await repo.executeRuleOnServer(
          businessId: bizA,
          ruleId: ruleIdA,
          context: const {'batch': 1},
          idempotencyKey: 'key-rb-1',
          isRetry: true,
          retryOfRunId: parentRunId,
        );
        expect(retryRes['status'], equals('succeeded'));
        expect(retryRes['duplicate_delivery'], isTrue);
        expect(retryRes['attempt_number'], equals(2));
        expect(retryRes['run_id'], equals(childRunId));

        final retryBody = jsonDecode(recorded[1].body) as Map<String, dynamic>;
        expect(retryBody['p_is_retry'], isTrue);
        expect(retryBody['p_retry_of_run_id'], equals(parentRunId));
        expect(retryBody.containsKey('p_expected_fingerprint'), isFalse);

        final inactiveRes = await repo.executeRuleOnServer(
          businessId: bizA,
          ruleId: ruleIdA,
          context: const {},
          idempotencyKey: 'key-paused-1',
        );
        expect(inactiveRes['status'], equals('rejected_inactive'));
        expect(inactiveRes['persisted'], isFalse);
      },
    );

    test(
      'executeRuleOnServer validates businessId, idempotencyKey, and explicit retry-parent constraints before HTTP dispatch',
      () async {
        final recorded = <http.Request>[];
        final client = createMockSupabaseClient((request) async {
          recorded.add(request);
          return http.Response('{}', 200);
        });
        final repo = AutomationRepository(client: client);

        // Invalid businessId
        await expectLater(
          () => repo.executeRuleOnServer(
            businessId: 'not-a-uuid',
            ruleId: ruleIdA,
            context: const {},
            idempotencyKey: 'key-1',
          ),
          throwsA(
            isA<AutomationRepositoryException>().having(
              (e) => e.kind,
              'kind',
              AutomationErrorKind.validation,
            ),
          ),
        );

        // Missing idempotencyKey for non-dry-run
        await expectLater(
          () => repo.executeRuleOnServer(
            businessId: bizA,
            ruleId: ruleIdA,
            context: const {},
            idempotencyKey: '   ',
          ),
          throwsA(
            isA<AutomationRepositoryException>().having(
              (e) => e.code,
              'code',
              'MISSING_IDEMPOTENCY_KEY',
            ),
          ),
        );

        // isRetry=true without retryOfRunId
        await expectLater(
          () => repo.executeRuleOnServer(
            businessId: bizA,
            ruleId: ruleIdA,
            context: const {},
            idempotencyKey: 'key-1',
            isRetry: true,
          ),
          throwsA(
            isA<AutomationRepositoryException>().having(
              (e) => e.code,
              'code',
              'MISSING_RETRY_PARENT_RUN_ID',
            ),
          ),
        );

        // isRetry=true with invalid UUID retryOfRunId
        await expectLater(
          () => repo.executeRuleOnServer(
            businessId: bizA,
            ruleId: ruleIdA,
            context: const {},
            idempotencyKey: 'key-1',
            isRetry: true,
            retryOfRunId: 'bad-parent',
          ),
          throwsA(
            isA<AutomationRepositoryException>().having(
              (e) => e.kind,
              'kind',
              AutomationErrorKind.validation,
            ),
          ),
        );

        // isRetry=false with unexpected retryOfRunId
        await expectLater(
          () => repo.executeRuleOnServer(
            businessId: bizA,
            ruleId: ruleIdA,
            context: const {},
            idempotencyKey: 'key-1',
            isRetry: false,
            retryOfRunId: parentRunId,
          ),
          throwsA(
            isA<AutomationRepositoryException>().having(
              (e) => e.code,
              'code',
              'UNEXPECTED_RETRY_PARENT_RUN_ID',
            ),
          ),
        );

        // isRetry=true combined with isDryRun=true
        await expectLater(
          () => repo.executeRuleOnServer(
            businessId: bizA,
            ruleId: ruleIdA,
            context: const {},
            idempotencyKey: 'key-1',
            isDryRun: true,
            isRetry: true,
            retryOfRunId: parentRunId,
          ),
          throwsA(
            isA<AutomationRepositoryException>().having(
              (e) => e.code,
              'code',
              'INVALID_RETRY_DRY_RUN',
            ),
          ),
        );

        expect(recorded, isEmpty);
      },
    );

    test(
      'testRunRuleOnServer calls /rest/v1/rpc/test_run_automation_rule with p_business_id, p_rule, p_trigger_context and preserves exact candidate 215500 blocked preview response',
      () async {
        final recorded = <http.Request>[];
        final expectedPreview = <String, dynamic>{
          'dry_run': true,
          'persisted': false,
          'status': 'blocked_authorization_or_entity',
          'would_execute': false,
          'location_allowed': true,
          'trigger_matched': true,
          'trigger_reason': null,
          'conditions_passed': true,
          'has_unsupported_conditions': false,
          'has_invalid_actions': false,
          'condition_results': <dynamic>[],
          'proposed_actions': <dynamic>[
            <String, dynamic>{
              'type': 'create_draft_purchase_order',
              'quantity_units': 25,
              'is_supported': true,
              'is_complete': true,
              'is_executable': false,
              'missing_or_invalid_fields': <dynamic>[],
              'blocked_reasons': <dynamic>['caller_profile_missing'],
            },
          ],
          'unsupported_actions': <dynamic>[],
          'incomplete_actions': <dynamic>[],
          'blocked_actions': <dynamic>[
            <String, dynamic>{
              'type': 'create_draft_purchase_order',
              'blocked_reasons': <dynamic>['caller_profile_missing'],
            },
          ],
        };

        final client = createMockSupabaseClient((request) async {
          recorded.add(request);
          return http.Response(
            jsonEncode(expectedPreview),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final repo = AutomationRepository(client: client);
        final rule = buildRule(businessId: bizA);
        final preview = await repo.testRunRuleOnServer(
          businessId: bizA,
          rule: rule,
          context: const {'available_qty': 2},
        );

        expect(recorded.length, equals(1));
        expect(recorded.first.method, equals('POST'));
        expect(
          recorded.first.url.path,
          endsWith('/rest/v1/rpc/test_run_automation_rule'),
        );

        final body = jsonDecode(recorded.first.body) as Map<String, dynamic>;
        expect(
          body.keys.toSet(),
          equals({'p_business_id', 'p_rule', 'p_trigger_context'}),
        );
        expect(body.containsKey('p_rule_definition'), isFalse);
        expect(body['p_business_id'], equals(bizA));
        expect(body['p_rule'], isA<Map<String, dynamic>>());
        expect(body['p_trigger_context'], equals({'available_qty': 2}));

        expect(preview, equals(expectedPreview));
        expect(preview['dry_run'], isTrue);
        expect(preview['persisted'], isFalse);
        expect(preview['would_execute'], isFalse);
        expect(preview['status'], equals('blocked_authorization_or_entity'));

        final blockedActions = preview['blocked_actions'] as List<dynamic>;
        expect(blockedActions.length, equals(1));
        final firstBlocked = blockedActions.first as Map<String, dynamic>;
        expect(firstBlocked['type'], equals('create_draft_purchase_order'));
        expect(
          firstBlocked['blocked_reasons'],
          equals(['caller_profile_missing']),
        );

        final proposedActions = preview['proposed_actions'] as List<dynamic>;
        expect(proposedActions.length, equals(1));
        final firstProposed = proposedActions.first as Map<String, dynamic>;
        expect(firstProposed['is_supported'], isTrue);
        expect(firstProposed['is_complete'], isTrue);
        expect(firstProposed['is_executable'], isFalse);
        expect(
          firstProposed['blocked_reasons'],
          equals(['caller_profile_missing']),
        );
      },
    );

    test(
      'testRunRuleOnServer rejects mismatched tenant context before HTTP dispatch',
      () async {
        final recorded = <http.Request>[];
        final client = createMockSupabaseClient((request) async {
          recorded.add(request);
          return http.Response('{}', 200);
        });

        final repo = AutomationRepository(client: client);
        final foreignRule = buildRule(businessId: bizB);

        await expectLater(
          () => repo.testRunRuleOnServer(
            businessId: bizA,
            rule: foreignRule,
            context: const {},
          ),
          throwsA(
            isA<AutomationRepositoryException>()
                .having(
                  (e) => e.kind,
                  'kind',
                  AutomationErrorKind.authorization,
                )
                .having((e) => e.code, 'code', 'TENANT_CONTEXT_MISMATCH'),
          ),
        );

        expect(recorded, isEmpty);
      },
    );

    test(
      'recordRun fails truthfully with zero HTTP calls on production adapter',
      () async {
        final recorded = <http.Request>[];
        final client = createMockSupabaseClient((request) async {
          recorded.add(request);
          return http.Response('{}', 201);
        });

        final repo = AutomationRepository(client: client);
        final now = DateTime.utc(2026, 11, 21, 12, 0, 0);
        final run = AutomationRun(
          id: parentRunId,
          businessId: bizA,
          automationRuleId: ruleIdA,
          ruleVersion: 1,
          triggerType: 'manual_test',
          triggerContext: const {},
          status: AutomationRunStatus.succeeded,
          startedAt: now,
          createdAt: now,
        );
        final step = AutomationRunStep(
          id: stepIdA,
          automationRunId: parentRunId,
          stepIndex: 1,
          stepType: AutomationStepType.action,
          stepName: 'log_audit_event',
          status: AutomationStepStatus.succeeded,
          startedAt: now,
        );

        await expectLater(
          () => repo.recordRun(run, [step]),
          throwsA(
            isA<AutomationRepositoryException>()
                .having(
                  (e) => e.kind,
                  'kind',
                  AutomationErrorKind.authorization,
                )
                .having(
                  (e) => e.code,
                  'code',
                  'DIRECT_RUN_PERSISTENCE_UNSUPPORTED',
                ),
          ),
        );

        expect(recorded, isEmpty);
      },
    );
  });
}
