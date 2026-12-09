import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/features/automations/data/automation_repository.dart';
import 'package:threadstock/features/automations/domain/models/automation_action.dart';
import 'package:threadstock/features/automations/domain/models/automation_rule.dart';
import 'package:threadstock/features/automations/domain/models/automation_run.dart';
import 'package:threadstock/features/automations/domain/models/automation_run_step.dart';
import 'package:threadstock/features/automations/domain/models/rule_draft.dart';

class _FakeAutomationDataSource implements AutomationDataSource {
  Future<dynamic> Function(String businessId)? onListRules;
  Future<dynamic> Function(String businessId, String ruleId)? onGetRule;
  Future<dynamic> Function(Map<String, dynamic> payload)? onInsertRule;
  Future<dynamic> Function({
    required String businessId,
    required String ruleId,
    required Map<String, dynamic> updates,
  })?
  onUpdateRule;
  Future<dynamic> Function({
    required String businessId,
    required String ruleId,
    required Map<String, dynamic> updates,
  })?
  onUpdateRuleStatus;
  Future<dynamic> Function(String businessId, int limit)? onListRunsForBusiness;
  Future<dynamic> Function(String businessId, String runId)? onGetRun;
  Future<dynamic> Function(String businessId, String ruleId)? onListRunsForRule;
  Future<dynamic> Function(String businessId, String runId)? onListRunSteps;
  Future<dynamic> Function(Map<String, dynamic> runPayload)? onInsertRun;
  Future<dynamic> Function(List<Map<String, dynamic>> stepPayloads)?
  onInsertRunSteps;
  Future<dynamic> Function(Map<String, dynamic> params)? onExecuteRuleRpc;
  Future<dynamic> Function(Map<String, dynamic> params)? onTestRunRuleRpc;

  final List<String> calls = [];

  @override
  Future<dynamic> listRules(String businessId) async {
    calls.add('listRules:$businessId');
    return onListRules != null
        ? await onListRules!(businessId)
        : const <Map<String, dynamic>>[];
  }

  @override
  Future<dynamic> getRule(String businessId, String ruleId) async {
    calls.add('getRule:$businessId:$ruleId');
    return onGetRule != null
        ? await onGetRule!(businessId, ruleId)
        : const <Map<String, dynamic>>[];
  }

  @override
  Future<dynamic> insertRule(Map<String, dynamic> payload) async {
    calls.add('insertRule:${payload['business_id']}:${payload['id']}');
    return onInsertRule != null ? await onInsertRule!(payload) : [payload];
  }

  @override
  Future<dynamic> updateRule({
    required String businessId,
    required String ruleId,
    required Map<String, dynamic> updates,
  }) async {
    calls.add('updateRule:$businessId:$ruleId');
    return onUpdateRule != null
        ? await onUpdateRule!(
            businessId: businessId,
            ruleId: ruleId,
            updates: updates,
          )
        : const <Map<String, dynamic>>[];
  }

  @override
  Future<dynamic> updateRuleStatus({
    required String businessId,
    required String ruleId,
    required Map<String, dynamic> updates,
  }) async {
    calls.add('updateRuleStatus:$businessId:$ruleId');
    return onUpdateRuleStatus != null
        ? await onUpdateRuleStatus!(
            businessId: businessId,
            ruleId: ruleId,
            updates: updates,
          )
        : const <Map<String, dynamic>>[];
  }

  @override
  Future<dynamic> listRunsForBusiness(
    String businessId, {
    required int limit,
  }) async {
    calls.add('listRunsForBusiness:$businessId:$limit');
    return onListRunsForBusiness != null
        ? await onListRunsForBusiness!(businessId, limit)
        : const <Map<String, dynamic>>[];
  }

  @override
  Future<dynamic> getRun(String businessId, String runId) async {
    calls.add('getRun:$businessId:$runId');
    return onGetRun != null
        ? await onGetRun!(businessId, runId)
        : const <Map<String, dynamic>>[];
  }

  @override
  Future<dynamic> listRunsForRule(String businessId, String ruleId) async {
    calls.add('listRunsForRule:$businessId:$ruleId');
    return onListRunsForRule != null
        ? await onListRunsForRule!(businessId, ruleId)
        : const <Map<String, dynamic>>[];
  }

  @override
  Future<dynamic> listRunSteps(String businessId, String runId) async {
    calls.add('listRunSteps:$businessId:$runId');
    return onListRunSteps != null
        ? await onListRunSteps!(businessId, runId)
        : const <Map<String, dynamic>>[];
  }

  @override
  Future<dynamic> insertRun(Map<String, dynamic> runPayload) async {
    calls.add('insertRun:${runPayload['business_id']}:${runPayload['id']}');
    return onInsertRun != null ? await onInsertRun!(runPayload) : [runPayload];
  }

  @override
  Future<dynamic> insertRunSteps(
    List<Map<String, dynamic>> stepPayloads,
  ) async {
    calls.add('insertRunSteps:${stepPayloads.length}');
    return onInsertRunSteps != null
        ? await onInsertRunSteps!(stepPayloads)
        : stepPayloads;
  }

  @override
  Future<dynamic> executeRuleRpc(Map<String, dynamic> params) async {
    calls.add('executeRuleRpc:${params['p_rule_id']}');
    return onExecuteRuleRpc != null
        ? await onExecuteRuleRpc!(params)
        : {'status': 'succeeded'};
  }

  @override
  Future<dynamic> testRunRuleRpc(Map<String, dynamic> params) async {
    calls.add('testRunRuleRpc');
    return onTestRunRuleRpc != null
        ? await onTestRunRuleRpc!(params)
        : {'is_dry_run': true, 'would_trigger': false};
  }
}

void main() {
  const bizA = '11111111-1111-4111-8111-111111111111';
  const bizB = '22222222-2222-4222-8222-222222222222';
  const ruleIdA = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  const ruleIdB = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
  const runIdA = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
  const runIdB = 'c1c1c1c1-c1c1-4c1c-8c1c-c1c1c1c1c1c1';
  const stepIdA = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
  const locId1 = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee';
  const locId2 = 'ffffffff-ffff-4fff-8fff-ffffffffffff';

  final uuidV4Pattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  AutomationRule buildSampleRule({
    String id = ruleIdA,
    String businessId = bizA,
    String name = 'Audit Event Rule',
    AutomationRuleStatus status = AutomationRuleStatus.active,
    AutomationTriggerType triggerType =
        AutomationTriggerType.inventoryBelowThreshold,
    AutomationScheduleConfig? scheduleConfig,
    List<AutomationAction> actions = const [
      AutomationAction(type: AutomationActionType.logAuditEvent),
    ],
  }) {
    final now = DateTime.utc(2026, 11, 21, 1, 0, 0);
    return AutomationRule(
      id: id,
      businessId: businessId,
      name: name,
      status: status,
      triggerType: triggerType,
      triggerConfig: const {'threshold': 10},
      actions: actions,
      scheduleConfig: scheduleConfig,
      locationScope: const AutomationLocationScope(
        isAllLocations: false,
        locationIds: [locId1],
        locationNames: ['Central Warehouse'],
      ),
      createdAt: now,
      updatedAt: now,
    );
  }

  AutomationRun buildSampleRun({
    String id = runIdA,
    String businessId = bizA,
    String ruleId = ruleIdA,
  }) {
    final now = DateTime.utc(2026, 11, 21, 1, 0, 0);
    return AutomationRun(
      id: id,
      businessId: businessId,
      automationRuleId: ruleId,
      ruleVersion: 1,
      triggerType: 'manual_test',
      status: AutomationRunStatus.succeeded,
      startedAt: now,
      createdAt: now,
      ruleName: 'Sample Rule',
    );
  }

  AutomationRunStep buildSampleStep({
    String id = stepIdA,
    String runId = runIdA,
    int stepIndex = 1,
  }) {
    return AutomationRunStep(
      id: id,
      automationRunId: runId,
      stepIndex: stepIndex,
      stepType: AutomationStepType.action,
      stepName: 'log_audit_event',
      status: AutomationStepStatus.succeeded,
      startedAt: DateTime.utc(2026, 11, 21, 1, 0, 0),
    );
  }

  test('Stage 5 never caches a rule with the wrong confirmed status', () async {
    final active = buildSampleRule(status: AutomationRuleStatus.active);
    final source = _FakeAutomationDataSource()
      ..onListRules = (_) async {
        return [active.toJson()];
      }
      ..onGetRule = (_, _) async {
        return [active.toJson()];
      }
      ..onUpdateRule = ({required businessId, required ruleId, required updates}) async {
        return [active.toJson()];
      }
      ..onUpdateRuleStatus = ({required businessId, required ruleId, required updates}) async {
        return [active.toJson()];
      };
    final repository = AutomationRepository(dataSource: source);
    await repository.listRules(active.businessId);
    final malformed = isA<AutomationRepositoryException>().having(
      (error) => error.kind,
      'kind',
      AutomationErrorKind.malformedResponse,
    );
    await expectLater(
      repository.saveRule(active.copyWith(status: AutomationRuleStatus.draft)),
      throwsA(malformed),
    );
    await expectLater(
      repository.updateStatus(active.businessId, active.id, AutomationRuleStatus.paused),
      throwsA(malformed),
    );
    expect(repository.cachedRulesForTesting(active.businessId)?.single.status, active.status);
  });

  group('Module 10 Stage 2 — Activation validation', () {
    for (final trigger in [
      AutomationTriggerType.inventoryBelowThreshold,
      AutomationTriggerType.inventoryLowStock,
    ]) {
      test('${trigger.name} requires a finite positive threshold', () {
        final rule = buildSampleRule(triggerType: trigger);
        for (final config in <Map<String, dynamic>>[
          {},
          {'threshold': null},
          {'threshold': '5'},
          {'threshold': true},
          {'threshold': 0},
          {'threshold': -1},
          {'threshold': double.nan},
          {'threshold': double.infinity},
        ]) {
          final incomplete = rule.copyWith(triggerConfig: config);
          expect(incomplete.validateForDraft(), isEmpty);
          expect(
            incomplete.validateForActivation(),
            contains('Enter a stock threshold greater than zero.'),
            reason: 'Invalid trigger configuration: $config',
          );
        }
        expect(
          rule
              .copyWith(triggerConfig: {'threshold': 0.25})
              .validateForActivation(),
          isEmpty,
        );
      });
    }

    test(
      'draft PO activation requires resolved fields and an integer quantity',
      () {
        final rule = buildSampleRule(
          actions: const [
            AutomationAction(
              type: AutomationActionType.createDraftPurchaseOrder,
              supplierName: 'Supplier name only',
              variantId: 'invalid',
              quantityFormula: 'reorder point',
            ),
          ],
        );
        expect(rule.validateForDraft(), isEmpty);
        expect(
          rule.validateForActivation(),
          containsAll([
            'Choose a supplier for the draft purchase order.',
            'Choose a product variant for the draft purchase order.',
            'Choose a destination location for the draft purchase order.',
            'Enter a whole-number quantity from 1 to 2,147,483,647 for the draft purchase order.',
          ]),
        );
      },
    );

    test('draft transfer activation checks both locations and the quantity', () {
      final rule = buildSampleRule(
        actions: const [
          AutomationAction(
            type: AutomationActionType.createDraftTransfer,
            sourceLocationName: 'Warehouse name only',
            destinationLocationId: 'invalid',
            quantityUnits: 0,
          ),
        ],
      );
      expect(rule.validateForDraft(), isEmpty);
      expect(
        rule.validateForActivation(),
        containsAll([
          'Choose a source location for the draft transfer.',
          'Choose a destination location for the draft transfer.',
          'Choose a product variant for the draft transfer.',
          'Enter a whole-number quantity from 1 to 2,147,483,647 for the draft transfer.',
        ]),
      );

      final sameLocation = rule.copyWith(
        actions: [
          AutomationAction(
            type: AutomationActionType.createDraftTransfer,
            sourceLocationId: locId1,
            destinationLocationId: locId1.toUpperCase(),
            variantId: ruleIdA,
            quantityUnits: 1,
          ),
        ],
      );
      expect(
        sameLocation.validateForActivation(),
        contains(
          'Choose different source and destination locations for the draft transfer.',
        ),
      );
    });

    test(
      'document actions accept the PostgreSQL integer boundary without run context',
      () {
        for (final type in [
          AutomationActionType.createDraftPurchaseOrder,
          AutomationActionType.createDraftTransfer,
        ]) {
          for (final quantity in [-1, 0, 1, 2147483647, 2147483648]) {
            final rule = buildSampleRule(
              actions: [
                AutomationAction(
                  type: type,
                  supplierId: ruleIdA,
                  variantId: ruleIdA,
                  sourceLocationId: locId1,
                  destinationLocationId: locId2,
                  quantityUnits: quantity,
                ),
              ],
            );
            final errors = rule.validateForActivation();
            if (quantity == 1 || quantity == 2147483647) {
              expect(errors, isEmpty);
            } else {
              expect(errors.single, contains('whole-number quantity'));
            }
          }
        }
      },
    );

    test(
      'persisted document quantities cannot be rounded into valid integers',
      () {
        AutomationAction storedAction(Object quantity) =>
            AutomationAction.fromJson({
              'type': 'create_draft_purchase_order',
              'supplier_id': ruleIdA,
              'destination_location_id': locId1,
              'variant_id': ruleIdA,
              'quantity_units': quantity,
            });

        for (final raw in [1.0, 1.5, '1.5', '0x10', true]) {
          final rule = buildSampleRule(actions: [storedAction(raw)]);
          expect(rule.validateForDraft(), isEmpty);
          expect(
            rule.validateForActivation().single,
            contains('whole-number quantity'),
          );
        }
        expect(storedAction(' +12 ').quantityUnits, 12);
      },
    );

    test(
      'explicit location scopes need valid location IDs before activation',
      () {
        final rule = buildSampleRule();
        expect(
          rule
              .copyWith(
                locationScope: const AutomationLocationScope(
                  isAllLocations: false,
                ),
              )
              .validateForActivation(),
          contains('Choose at least one location for this rule.'),
        );
        expect(
          rule
              .copyWith(
                locationScope: const AutomationLocationScope(
                  locationIds: ['invalid'],
                ),
              )
              .validateForActivation(),
          contains('Review the locations selected for this rule.'),
        );
      },
    );

    test(
      'saves and edits an incomplete draft but sends no active save',
      () async {
        Map<String, dynamic>? savedRow;
        final draft = buildSampleRule(
          status: AutomationRuleStatus.draft,
        ).copyWith(triggerConfig: {});
        final ds = _FakeAutomationDataSource()
          ..onGetRule = (_, _) async {
            return [if (savedRow != null) savedRow!];
          }
          ..onInsertRule = (payload) async {
            savedRow = payload;
            return [payload];
          }
          ..onUpdateRule =
              ({required businessId, required ruleId, required updates}) async {
                final edited = {...savedRow!, ...updates};
                savedRow = edited;
                return [edited];
              };
        final repo = AutomationRepository(dataSource: ds);

        final saved = await repo.saveRule(draft);
        final edited = await repo.saveRule(
          saved.copyWith(name: 'Edited draft'),
        );
        expect(edited.id, draft.id);
        expect(edited.name, 'Edited draft');
        expect(edited.status, AutomationRuleStatus.draft);
        expect(ds.calls, [
          'getRule:$bizA:$ruleIdA',
          'insertRule:$bizA:$ruleIdA',
          'getRule:$bizA:$ruleIdA',
          'updateRule:$bizA:$ruleIdA',
        ]);

        ds.calls.clear();
        await expectLater(
          repo.saveRule(edited.copyWith(status: AutomationRuleStatus.active)),
          throwsA(
            isA<AutomationRepositoryException>()
                .having((e) => e.kind, 'kind', AutomationErrorKind.validation)
                .having(
                  (e) => e.message,
                  'message',
                  contains('stock threshold'),
                ),
          ),
        );
        expect(ds.calls, isEmpty);
      },
    );

    test(
      'repository blocks activating a draft or resuming an invalid rule before the status write',
      () async {
        for (final status in [
          AutomationRuleStatus.draft,
          AutomationRuleStatus.paused,
        ]) {
          final rule = buildSampleRule(
            status: status,
          ).copyWith(triggerConfig: {});
          final ds = _FakeAutomationDataSource()
            ..onGetRule = (_, _) async {
              return [rule.toJson()];
            }
            ..onUpdateRuleStatus =
                ({
                  required businessId,
                  required ruleId,
                  required updates,
                }) async => [
                  {...rule.toJson(), ...updates},
                ];
          final repo = AutomationRepository(dataSource: ds);

          await expectLater(
            repo.updateStatus(bizA, ruleIdA, AutomationRuleStatus.active),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having(
                    (e) => e.code,
                    'code',
                    'RULE_ACTIVATION_VALIDATION_FAILED',
                  )
                  .having(
                    (e) => e.message,
                    'message',
                    contains('stock threshold'),
                  ),
            ),
          );
          expect(ds.calls, ['getRule:$bizA:$ruleIdA']);
        }
      },
    );
  });

  group('Module 10 Stage 1 Slice 1 — Missing Configuration & Empty Results', () {
    test(
      'fails explicitly with configuration error when no backend is configured',
      () async {
        final repo =
            AutomationRepository(); // No client, no injected dataSource, Supabase uninitialized

        await expectLater(
          () => repo.listRules(bizA),
          throwsA(
            isA<AutomationRepositoryException>()
                .having(
                  (e) => e.kind,
                  'kind',
                  AutomationErrorKind.configuration,
                )
                .having((e) => e.code, 'code', 'SUPABASE_NOT_INITIALIZED'),
          ),
        );

        await expectLater(
          () => repo.listRunsForBusiness(bizA),
          throwsA(
            isA<AutomationRepositoryException>().having(
              (e) => e.kind,
              'kind',
              AutomationErrorKind.configuration,
            ),
          ),
        );

        await expectLater(
          () => repo.saveRule(buildSampleRule()),
          throwsA(
            isA<AutomationRepositoryException>().having(
              (e) => e.kind,
              'kind',
              AutomationErrorKind.configuration,
            ),
          ),
        );

        await expectLater(
          () => repo.executeRuleOnServer(
            businessId: bizA,
            ruleId: ruleIdA,
            context: const {},
            idempotencyKey: 'key-1',
          ),
          throwsA(
            isA<AutomationRepositoryException>().having(
              (e) => e.kind,
              'kind',
              AutomationErrorKind.configuration,
            ),
          ),
        );
      },
    );

    test(
      'successful empty queries return empty lists/null without fabricated default rules',
      () async {
        final fakeDs = _FakeAutomationDataSource();
        final repo = AutomationRepository(dataSource: fakeDs);

        final rules = await repo.listRules(bizA);
        expect(rules, isEmpty);
        expect(repo.cachedRulesForTesting(bizA), isEmpty);

        final singleRule = await repo.getRule(bizA, ruleIdA);
        expect(singleRule, isNull);

        final runs = await repo.listRunsForBusiness(bizA);
        expect(runs, isEmpty);

        final ruleRuns = await repo.listRuns(bizA, ruleIdA);
        expect(ruleRuns, isEmpty);

        final steps = await repo.listRunSteps(bizA, runIdA);
        expect(steps, isEmpty);
      },
    );
  });

  group(
    'Module 10 Stage 1 Slice 1 — Distinguishable Typed Errors & Credential Redaction',
    () {
      test(
        'distinguishes authentication, authorization, schema, transport, and malformed errors',
        () async {
          final fakeDs = _FakeAutomationDataSource();
          final repo = AutomationRepository(dataSource: fakeDs);

          // 1. Authentication failure (PGRST301 / JWT) + redacts embedded JWT
          fakeDs.onListRules = (_) => throw const PostgrestException(
            message:
                'JWT expired for Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.sigvalue123',
            code: 'PGRST301',
          );
          await expectLater(
            () => repo.listRules(bizA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having(
                    (e) => e.kind,
                    'kind',
                    AutomationErrorKind.authentication,
                  )
                  .having((e) => e.code, 'code', 'PGRST301')
                  .having(
                    (e) => e.message,
                    'message',
                    isNot(contains('eyJhbGciOiJIUzI1NiJ9')),
                  )
                  .having((e) => e.message, 'message', contains('[REDACTED]')),
            ),
          );

          // 2. Authorization failure (42501 RLS violation)
          fakeDs.onListRules = (_) => throw const PostgrestException(
            message: 'new row violates row-level security policy',
            code: '42501',
          );
          await expectLater(
            () => repo.listRules(bizA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having(
                    (e) => e.kind,
                    'kind',
                    AutomationErrorKind.authorization,
                  )
                  .having((e) => e.code, 'code', '42501'),
            ),
          );

          // 3. Schema error (PGRST205 missing table)
          fakeDs.onListRules = (_) => throw const PostgrestException(
            message:
                'Could not find the table public.automation_rules in the schema cache',
            code: 'PGRST205',
          );
          await expectLater(
            () => repo.listRules(bizA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having((e) => e.kind, 'kind', AutomationErrorKind.schema)
                  .having((e) => e.code, 'code', 'PGRST205'),
            ),
          );

          // 4. Transport error (SocketException / TimeoutException) + redacts secret/DSN
          fakeDs.onListRules = (_) => throw const SocketException(
            'Connection refused to postgresql://postgres:supersecret@127.0.0.1:55322/postgres sb_secret_abc123',
          );
          await expectLater(
            () => repo.listRules(bizA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having((e) => e.kind, 'kind', AutomationErrorKind.transport)
                  .having(
                    (e) => e.message,
                    'message',
                    isNot(contains('supersecret')),
                  )
                  .having(
                    (e) => e.message,
                    'message',
                    isNot(contains('sb_secret_abc123')),
                  ),
            ),
          );

          fakeDs.onListRules = (_) =>
              throw TimeoutException('Request timed out');
          await expectLater(
            () => repo.listRules(bizA),
            throwsA(
              isA<AutomationRepositoryException>().having(
                (e) => e.kind,
                'kind',
                AutomationErrorKind.transport,
              ),
            ),
          );

          // 5. Malformed response (non-List / non-UUID row)
          fakeDs.onListRules = (_) async => 'unexpected-string-payload';
          await expectLater(
            () => repo.listRules(bizA),
            throwsA(
              isA<AutomationRepositoryException>().having(
                (e) => e.kind,
                'kind',
                AutomationErrorKind.malformedResponse,
              ),
            ),
          );

          fakeDs.onListRules = (_) async => [
            {'id': 'not-a-uuid', 'business_id': bizA, 'name': 'Bad Row'},
          ];
          await expectLater(
            () => repo.listRules(bizA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having(
                    (e) => e.kind,
                    'kind',
                    AutomationErrorKind.malformedResponse,
                  )
                  .having((e) => e.code, 'code', 'INVALID_RULE_ROW'),
            ),
          );
        },
      );
    },
  );

  group(
    'Module 10 Stage 1 Slice 1 — Tenant-Safe Rule Saves (Insert vs Scoped Update)',
    () {
      test(
        'new rule uses insertRule (no merge) and fails on cross-tenant PK conflict (23505)',
        () async {
          final fakeDs = _FakeAutomationDataSource();
          final repo = AutomationRepository(dataSource: fakeDs);
          final newRule = buildSampleRule(id: ruleIdB, businessId: bizA);

          // Existing lookup in bizA finds nothing (ruleIdB belongs to bizB in DB)
          fakeDs.onGetRule = (_, _) async => const <Map<String, dynamic>>[];
          // Insert hits PK conflict 23505
          fakeDs.onInsertRule = (_) => throw const PostgrestException(
            message:
                'duplicate key value violates unique constraint "automation_rules_pkey"',
            code: '23505',
          );

          await expectLater(
            () => repo.saveRule(newRule),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having((e) => e.kind, 'kind', AutomationErrorKind.validation)
                  .having((e) => e.code, 'code', '23505'),
            ),
          );
          expect(fakeDs.calls, contains('insertRule:$bizA:$ruleIdB'));
          expect(
            fakeDs.calls.where((c) => c.startsWith('updateRule:')),
            isEmpty,
          );
          expect(repo.cachedRulesForTesting(bizA), isNull);
        },
      );

      test(
        'new rule fails without mutating cache when insert returns zero rows',
        () async {
          final fakeDs = _FakeAutomationDataSource();
          final repo = AutomationRepository(dataSource: fakeDs);
          final rule = buildSampleRule();

          fakeDs.onGetRule = (_, _) async => const <Map<String, dynamic>>[];
          fakeDs.onInsertRule = (_) async => const <Map<String, dynamic>>[];

          await expectLater(
            () => repo.saveRule(rule),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having((e) => e.kind, 'kind', AutomationErrorKind.notFound)
                  .having((e) => e.code, 'code', 'ZERO_ROWS_PERSISTED'),
            ),
          );
          expect(repo.cachedRulesForTesting(bizA), isNull);

          // Confirmed insert updates cache
          fakeDs.onInsertRule = (payload) async => [payload];
          final saved = await repo.saveRule(rule);
          expect(saved.id, equals(ruleIdA));
          expect(repo.cachedRulesForTesting(bizA)?.length, equals(1));
        },
      );

      test(
        'existing rule uses scoped updateRule, strips ownership fields, and rejects zero-row updates',
        () async {
          final fakeDs = _FakeAutomationDataSource();
          final repo = AutomationRepository(dataSource: fakeDs);
          final existing = buildSampleRule(name: 'Original Name');
          final edited = existing.copyWith(name: 'Updated Name');

          fakeDs.onListRules = (_) async => [existing.toJson()];
          await repo.listRules(bizA);

          fakeDs.onGetRule = (_, _) async => [existing.toJson()];
          Map<String, dynamic>? capturedUpdates;
          String? capturedBiz;
          String? capturedRuleId;

          // Zero-row update must fail and preserve original cache entry
          fakeDs.onUpdateRule =
              ({
                required String businessId,
                required String ruleId,
                required Map<String, dynamic> updates,
              }) async {
                capturedBiz = businessId;
                capturedRuleId = ruleId;
                capturedUpdates = updates;
                return const <Map<String, dynamic>>[];
              };

          await expectLater(
            () => repo.saveRule(edited),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having((e) => e.kind, 'kind', AutomationErrorKind.notFound)
                  .having((e) => e.code, 'code', 'ZERO_ROWS_UPDATED'),
            ),
          );
          expect(capturedBiz, equals(bizA));
          expect(capturedRuleId, equals(ruleIdA));
          expect(capturedUpdates!.containsKey('id'), isFalse);
          expect(capturedUpdates!.containsKey('business_id'), isFalse);
          expect(capturedUpdates!.containsKey('created_at'), isFalse);
          expect(capturedUpdates!.containsKey('created_by'), isFalse);
          expect(
            repo.cachedRulesForTesting(bizA)?.first.name,
            equals('Original Name'),
          );

          // Confirmed update mutates cache
          fakeDs.onUpdateRule =
              ({
                required String businessId,
                required String ruleId,
                required Map<String, dynamic> updates,
              }) async => [
                {...existing.toJson(), ...updates},
              ];
          final persisted = await repo.saveRule(edited);
          expect(persisted.name, equals('Updated Name'));
          expect(
            repo.cachedRulesForTesting(bizA)?.first.name,
            equals('Updated Name'),
          );
        },
      );
    },
  );

  group(
    'Module 10 Stage 1 Slice 1 — Activation-Validation Guard on updateStatus',
    () {
      test('rejects missing rule before dispatching status update', () async {
        final fakeDs = _FakeAutomationDataSource();
        final repo = AutomationRepository(dataSource: fakeDs);

        fakeDs.onGetRule = (_, _) async => const <Map<String, dynamic>>[];

        await expectLater(
          () => repo.updateStatus(bizA, ruleIdA, AutomationRuleStatus.active),
          throwsA(
            isA<AutomationRepositoryException>()
                .having((e) => e.kind, 'kind', AutomationErrorKind.notFound)
                .having((e) => e.code, 'code', 'RULE_NOT_FOUND'),
          ),
        );
        expect(
          fakeDs.calls.where((c) => c.startsWith('updateRuleStatus:')),
          isEmpty,
        );
      });

      test(
        'rejects activating persisted draft with unsupported notification action before write',
        () async {
          final fakeDs = _FakeAutomationDataSource();
          final repo = AutomationRepository(dataSource: fakeDs);
          final notifyDraft = buildSampleRule(
            status: AutomationRuleStatus.draft,
            actions: const [
              AutomationAction(
                type: AutomationActionType.notifyUser,
                message: 'Notify owner',
              ),
            ],
          );

          fakeDs.onGetRule = (_, _) async => [notifyDraft.toJson()];

          await expectLater(
            () => repo.updateStatus(bizA, ruleIdA, AutomationRuleStatus.active),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having((e) => e.kind, 'kind', AutomationErrorKind.validation)
                  .having(
                    (e) => e.code,
                    'code',
                    'RULE_ACTIVATION_VALIDATION_FAILED',
                  )
                  .having(
                    (e) => e.message,
                    'message',
                    contains('not supported'),
                  ),
            ),
          );
          expect(
            fakeDs.calls.where((c) => c.startsWith('updateRuleStatus:')),
            isEmpty,
          );
        },
      );

      test(
        'rejects activating incomplete scheduled rule (null scheduleConfig) before write',
        () async {
          final fakeDs = _FakeAutomationDataSource();
          final repo = AutomationRepository(dataSource: fakeDs);
          final incompleteScheduled = buildSampleRule(
            status: AutomationRuleStatus.draft,
            triggerType: AutomationTriggerType.scheduled,
            scheduleConfig: null,
          );

          fakeDs.onGetRule = (_, _) async => [incompleteScheduled.toJson()];

          await expectLater(
            () => repo.updateStatus(bizA, ruleIdA, AutomationRuleStatus.active),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having((e) => e.kind, 'kind', AutomationErrorKind.validation)
                  .having(
                    (e) => e.code,
                    'code',
                    'RULE_ACTIVATION_VALIDATION_FAILED',
                  )
                  .having(
                    (e) => e.message,
                    'message',
                    contains('schedule configuration'),
                  ),
            ),
          );
          expect(
            fakeDs.calls.where((c) => c.startsWith('updateRuleStatus:')),
            isEmpty,
          );
        },
      );

      test(
        'updateStatus throws notFound on zero-row update without mutating cache',
        () async {
          final fakeDs = _FakeAutomationDataSource();
          final repo = AutomationRepository(dataSource: fakeDs);
          final activeRule = buildSampleRule(
            status: AutomationRuleStatus.active,
          );

          fakeDs.onListRules = (_) async => [activeRule.toJson()];
          await repo.listRules(bizA);

          fakeDs.onUpdateRuleStatus =
              ({
                required String businessId,
                required String ruleId,
                required Map<String, dynamic> updates,
              }) async => const <Map<String, dynamic>>[];

          await expectLater(
            () => repo.updateStatus(bizA, ruleIdA, AutomationRuleStatus.paused),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having((e) => e.kind, 'kind', AutomationErrorKind.notFound)
                  .having((e) => e.code, 'code', 'ZERO_ROWS_UPDATED'),
            ),
          );
          expect(
            repo.cachedRulesForTesting(bizA)?.first.status,
            AutomationRuleStatus.active,
          );

          fakeDs.onUpdateRuleStatus =
              ({
                required String businessId,
                required String ruleId,
                required Map<String, dynamic> updates,
              }) async => [
                activeRule
                    .copyWith(status: AutomationRuleStatus.paused)
                    .toJson(),
              ];

          final paused = await repo.updateStatus(
            bizA,
            ruleIdA,
            AutomationRuleStatus.paused,
          );
          expect(paused.status, AutomationRuleStatus.paused);
          expect(
            repo.cachedRulesForTesting(bizA)?.first.status,
            AutomationRuleStatus.paused,
          );
        },
      );
    },
  );

  group(
    'Module 10 Stage 1 Slice 5 — recordRun Direct Persistence Disabled',
    () {
      test(
        'recordRun fails truthfully with DIRECT_RUN_PERSISTENCE_UNSUPPORTED without calling data source',
        () async {
          final fakeDs = _FakeAutomationDataSource();
          final repo = AutomationRepository(dataSource: fakeDs);
          final run = buildSampleRun();
          final step1 = buildSampleStep(
            id: stepIdA,
            runId: runIdA,
            stepIndex: 1,
          );

          await expectLater(
            () => repo.recordRun(run, [step1]),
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
          expect(fakeDs.calls, isEmpty);
        },
      );
    },
  );

  group(
    'Module 10 Stage 1 Slice 1 — Fail-Closed Step Tenant Evidence & Cross-Tenant Isolation',
    () {
      test(
        'rejects invalid UUID context before dispatching to backend',
        () async {
          final fakeDs = _FakeAutomationDataSource();
          final repo = AutomationRepository(dataSource: fakeDs);

          await expectLater(
            () => repo.listRules('biz-default'),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having((e) => e.kind, 'kind', AutomationErrorKind.validation)
                  .having((e) => e.code, 'code', 'INVALID_UUID'),
            ),
          );
          await expectLater(
            () => repo.getRule(bizA, 'rule-12345'),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having((e) => e.kind, 'kind', AutomationErrorKind.validation)
                  .having((e) => e.code, 'code', 'INVALID_UUID'),
            ),
          );
          expect(fakeDs.calls, isEmpty);
        },
      );

      test(
        'listRunSteps fails closed on missing, null, malformed, or cross-tenant parent data and invalid UUIDs',
        () async {
          final fakeDs = _FakeAutomationDataSource();
          final repo = AutomationRepository(dataSource: fakeDs);
          final validStep = buildSampleStep(id: stepIdA, runId: runIdA);

          // 1. Missing automation_runs key
          fakeDs.onListRunSteps = (_, _) async => [validStep.toJson()];
          await expectLater(
            () => repo.listRunSteps(bizA, runIdA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having(
                    (e) => e.kind,
                    'kind',
                    AutomationErrorKind.malformedResponse,
                  )
                  .having((e) => e.code, 'code', 'MISSING_STEP_TENANT_CONTEXT'),
            ),
          );

          // 2. Null automation_runs value
          fakeDs.onListRunSteps = (_, _) async => [
            {...validStep.toJson(), 'automation_runs': null},
          ];
          await expectLater(
            () => repo.listRunSteps(bizA, runIdA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having(
                    (e) => e.kind,
                    'kind',
                    AutomationErrorKind.malformedResponse,
                  )
                  .having((e) => e.code, 'code', 'MISSING_STEP_TENANT_CONTEXT'),
            ),
          );

          // 3. Null business_id inside automation_runs
          fakeDs.onListRunSteps = (_, _) async => [
            {
              ...validStep.toJson(),
              'automation_runs': {'business_id': null},
            },
          ];
          await expectLater(
            () => repo.listRunSteps(bizA, runIdA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having(
                    (e) => e.kind,
                    'kind',
                    AutomationErrorKind.malformedResponse,
                  )
                  .having((e) => e.code, 'code', 'INVALID_STEP_TENANT_CONTEXT'),
            ),
          );

          // 4. Malformed (non-UUID) business_id inside automation_runs
          fakeDs.onListRunSteps = (_, _) async => [
            {
              ...validStep.toJson(),
              'automation_runs': {'business_id': 'not-a-uuid'},
            },
          ];
          await expectLater(
            () => repo.listRunSteps(bizA, runIdA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having(
                    (e) => e.kind,
                    'kind',
                    AutomationErrorKind.malformedResponse,
                  )
                  .having((e) => e.code, 'code', 'INVALID_STEP_TENANT_CONTEXT'),
            ),
          );

          // 5. Cross-tenant business_id inside automation_runs
          fakeDs.onListRunSteps = (_, _) async => [
            {
              ...validStep.toJson(),
              'automation_runs': {'business_id': bizB},
            },
          ];
          await expectLater(
            () => repo.listRunSteps(bizA, runIdA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having(
                    (e) => e.kind,
                    'kind',
                    AutomationErrorKind.authorization,
                  )
                  .having((e) => e.code, 'code', 'CROSS_TENANT_DATA_DETECTED'),
            ),
          );

          // 6. Invalid step UUID
          fakeDs.onListRunSteps = (_, _) async => [
            {
              ...validStep.toJson(),
              'id': 'step-bad-id',
              'automation_runs': {'business_id': bizA},
            },
          ];
          await expectLater(
            () => repo.listRunSteps(bizA, runIdA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having(
                    (e) => e.kind,
                    'kind',
                    AutomationErrorKind.malformedResponse,
                  )
                  .having((e) => e.code, 'code', 'INVALID_STEP_ROW'),
            ),
          );

          // 7. Mismatched parent automation_run_id
          fakeDs.onListRunSteps = (_, _) async => [
            {
              ...validStep.toJson(),
              'automation_run_id': runIdB,
              'automation_runs': {'business_id': bizA},
            },
          ];
          await expectLater(
            () => repo.listRunSteps(bizA, runIdA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having(
                    (e) => e.kind,
                    'kind',
                    AutomationErrorKind.malformedResponse,
                  )
                  .having((e) => e.code, 'code', 'STEP_RUN_ID_MISMATCH'),
            ),
          );

          // 8. Valid step with matching joined business_id succeeds
          fakeDs.onListRunSteps = (_, _) async => [
            {
              ...validStep.toJson(),
              'automation_runs': {'business_id': bizA},
            },
          ];
          final steps = await repo.listRunSteps(bizA, runIdA);
          expect(steps.length, equals(1));
          expect(steps.first.id, equals(stepIdA));
        },
      );

      test(
        'rejects cross-tenant rule/run rows and isolates per-tenant caches',
        () async {
          final fakeDs = _FakeAutomationDataSource();
          final repo = AutomationRepository(dataSource: fakeDs);

          final ruleA = buildSampleRule(
            id: ruleIdA,
            businessId: bizA,
            name: 'Tenant A Rule',
          );
          final ruleB = buildSampleRule(
            id: ruleIdB,
            businessId: bizB,
            name: 'Tenant B Rule',
          );

          fakeDs.onListRules = (businessId) async {
            if (businessId == bizA) return [ruleA.toJson()];
            if (businessId == bizB) return [ruleB.toJson()];
            return const <Map<String, dynamic>>[];
          };

          final listA = await repo.listRules(bizA);
          final listB = await repo.listRules(bizB);
          expect(listA.map((r) => r.id), equals([ruleIdA]));
          expect(listB.map((r) => r.id), equals([ruleIdB]));
          expect(
            repo.cachedRulesForTesting(bizA)?.map((r) => r.id),
            equals([ruleIdA]),
          );
          expect(
            repo.cachedRulesForTesting(bizB)?.map((r) => r.id),
            equals([ruleIdB]),
          );

          fakeDs.onGetRule = (_, _) async => [ruleB.toJson()];
          await expectLater(
            () => repo.getRule(bizA, ruleIdB),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having(
                    (e) => e.kind,
                    'kind',
                    AutomationErrorKind.authorization,
                  )
                  .having((e) => e.code, 'code', 'CROSS_TENANT_DATA_DETECTED'),
            ),
          );

          final foreignRun = buildSampleRun(
            id: runIdA,
            businessId: bizB,
            ruleId: ruleIdB,
          );
          fakeDs.onListRunsForBusiness = (_, _) async => [foreignRun.toJson()];
          await expectLater(
            () => repo.listRunsForBusiness(bizA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having(
                    (e) => e.kind,
                    'kind',
                    AutomationErrorKind.authorization,
                  )
                  .having((e) => e.code, 'code', 'CROSS_TENANT_DATA_DETECTED'),
            ),
          );
        },
      );
    },
  );

  group(
    'Module 10 Stage 1 Slice 1 — Production SupabaseClient Adapter (Mock HTTP Transport)',
    () {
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
        final client = SupabaseClient(
          'https://mock.threadstock.local',
          'sb_publishable_offline_test_key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: mockHttp,
        );
        addTearDown(client.dispose);
        return client;
      }

      test(
        'saveRule sends plain POST (no conflict merge) for new rules and handles 409/23505 conflict',
        () async {
          final recorded = <http.Request>[];
          final client = createMockSupabaseClient((request) async {
            recorded.add(request);
            if (request.method == 'GET' &&
                request.url.path.endsWith('/rest/v1/automation_rules')) {
              return http.Response(
                jsonEncode([]),
                200,
                headers: {'content-type': 'application/json'},
              );
            }
            if (request.method == 'POST' &&
                request.url.path.endsWith('/rest/v1/automation_rules')) {
              return http.Response(
                jsonEncode({
                  'code': '23505',
                  'message':
                      'duplicate key value violates unique constraint "automation_rules_pkey"',
                  'details': 'Key (id)=($ruleIdB) already exists.',
                }),
                409,
                headers: {'content-type': 'application/json'},
              );
            }
            return http.Response('Unexpected request', 500);
          });

          final repo = AutomationRepository(client: client);
          final newRule = buildSampleRule(id: ruleIdB, businessId: bizA);

          await expectLater(
            () => repo.saveRule(newRule),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having((e) => e.kind, 'kind', AutomationErrorKind.validation)
                  .having((e) => e.code, 'code', '23505'),
            ),
          );

          expect(recorded.length, equals(2));
          // 1. Scoped existence check
          expect(recorded[0].method, equals('GET'));
          expect(
            recorded[0].url.queryParameters['business_id'],
            equals('eq.$bizA'),
          );
          expect(recorded[0].url.queryParameters['id'], equals('eq.$ruleIdB'));
          // 2. Plain INSERT without merge-duplicates
          expect(recorded[1].method, equals('POST'));
          final preferHeader =
              recorded[1].headers['Prefer'] ??
              recorded[1].headers['prefer'] ??
              '';
          expect(preferHeader, contains('return=representation'));
          expect(preferHeader, isNot(contains('resolution=merge-duplicates')));
          final body = jsonDecode(recorded[1].body) as Map<String, dynamic>;
          expect(body['id'], equals(ruleIdB));
          expect(body['business_id'], equals(bizA));
        },
      );

      test(
        'saveRule sends scoped PATCH (business_id + id) without ownership keys for existing rules',
        () async {
          final recorded = <http.Request>[];
          final existing = buildSampleRule(
            id: ruleIdA,
            businessId: bizA,
            name: 'Before',
          );
          final edited = existing.copyWith(name: 'After');

          final client = createMockSupabaseClient((request) async {
            recorded.add(request);
            if (request.method == 'GET') {
              return http.Response(
                jsonEncode([existing.toJson()]),
                200,
                headers: {'content-type': 'application/json'},
              );
            }
            if (request.method == 'PATCH') {
              final patchBody =
                  jsonDecode(request.body) as Map<String, dynamic>;
              return http.Response(
                jsonEncode([
                  {...existing.toJson(), ...patchBody},
                ]),
                200,
                headers: {'content-type': 'application/json'},
              );
            }
            return http.Response('Unexpected', 500);
          });

          final repo = AutomationRepository(client: client);
          final persisted = await repo.saveRule(edited);

          expect(persisted.name, equals('After'));
          expect(recorded.length, equals(2));
          expect(recorded[1].method, equals('PATCH'));
          expect(recorded[1].url.path, endsWith('/rest/v1/automation_rules'));
          expect(
            recorded[1].url.queryParameters['business_id'],
            equals('eq.$bizA'),
          );
          expect(recorded[1].url.queryParameters['id'], equals('eq.$ruleIdA'));
          final patchPayload =
              jsonDecode(recorded[1].body) as Map<String, dynamic>;
          expect(patchPayload.containsKey('id'), isFalse);
          expect(patchPayload.containsKey('business_id'), isFalse);
          expect(patchPayload.containsKey('created_at'), isFalse);
          expect(patchPayload.containsKey('created_by'), isFalse);
          expect(patchPayload['name'], equals('After'));
        },
      );

      test(
        'updateStatus(active) blocks invalid draft before sending PATCH over HTTP',
        () async {
          final recorded = <http.Request>[];
          final invalidDraft = buildSampleRule(
            status: AutomationRuleStatus.draft,
            triggerType: AutomationTriggerType.scheduled,
            scheduleConfig: null,
          );

          final client = createMockSupabaseClient((request) async {
            recorded.add(request);
            if (request.method == 'GET') {
              return http.Response(
                jsonEncode([invalidDraft.toJson()]),
                200,
                headers: {'content-type': 'application/json'},
              );
            }
            return http.Response('PATCH should not be sent', 500);
          });

          final repo = AutomationRepository(client: client);
          await expectLater(
            () => repo.updateStatus(bizA, ruleIdA, AutomationRuleStatus.active),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having((e) => e.kind, 'kind', AutomationErrorKind.validation)
                  .having(
                    (e) => e.code,
                    'code',
                    'RULE_ACTIVATION_VALIDATION_FAILED',
                  ),
            ),
          );
          expect(recorded.length, equals(1));
          expect(recorded.single.method, equals('GET'));
        },
      );

      test(
        'listRunSteps sends inner-join tenant filter and fails closed when joined business_id is omitted',
        () async {
          final recorded = <http.Request>[];
          final step = buildSampleStep(id: stepIdA, runId: runIdA);

          final client = createMockSupabaseClient((request) async {
            recorded.add(request);
            // Simulate server returning step row without joined automation_runs
            return http.Response(
              jsonEncode([step.toJson()]),
              200,
              headers: {'content-type': 'application/json'},
            );
          });

          final repo = AutomationRepository(client: client);
          await expectLater(
            () => repo.listRunSteps(bizA, runIdA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having(
                    (e) => e.kind,
                    'kind',
                    AutomationErrorKind.malformedResponse,
                  )
                  .having((e) => e.code, 'code', 'MISSING_STEP_TENANT_CONTEXT'),
            ),
          );

          expect(recorded.length, equals(1));
          final qp = recorded.single.url.queryParameters;
          expect(recorded.single.method, equals('GET'));
          expect(
            recorded.single.url.path,
            endsWith('/rest/v1/automation_run_steps'),
          );
          expect(qp['select'], contains('automation_runs!inner(business_id)'));
          expect(qp['automation_run_id'], equals('eq.$runIdA'));
          expect(qp['automation_runs.business_id'], equals('eq.$bizA'));
          expect(qp['order'], startsWith('step_index.asc'));
        },
      );

      test(
        'recordRun fails closed without sending direct POSTs to automation_runs or automation_run_steps',
        () async {
          final recorded = <http.Request>[];
          final run = buildSampleRun();
          final step = buildSampleStep(id: stepIdA, runId: runIdA);

          final client = createMockSupabaseClient((request) async {
            recorded.add(request);
            return http.Response('Unexpected', 500);
          });

          final repo = AutomationRepository(client: client);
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

      test(
        'classifies real PostgREST HTTP 401/403/404 error responses cleanly',
        () async {
          var attempt = 0;
          final client = createMockSupabaseClient((request) async {
            attempt++;
            if (attempt == 1) {
              return http.Response(
                jsonEncode({'code': 'PGRST301', 'message': 'JWT expired'}),
                401,
                headers: {'content-type': 'application/json'},
              );
            }
            if (attempt == 2) {
              return http.Response(
                jsonEncode({'code': '42501', 'message': 'permission denied'}),
                403,
                headers: {'content-type': 'application/json'},
              );
            }
            return http.Response(
              jsonEncode({
                'code': 'PGRST205',
                'message':
                    'Could not find the table public.automation_rules in the schema cache',
              }),
              404,
              headers: {'content-type': 'application/json'},
            );
          });

          final repo = AutomationRepository(client: client);

          await expectLater(
            () => repo.listRules(bizA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having(
                    (e) => e.kind,
                    'kind',
                    AutomationErrorKind.authentication,
                  )
                  .having((e) => e.code, 'code', 'PGRST301'),
            ),
          );
          await expectLater(
            () => repo.listRules(bizA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having(
                    (e) => e.kind,
                    'kind',
                    AutomationErrorKind.authorization,
                  )
                  .having((e) => e.code, 'code', '42501'),
            ),
          );
          await expectLater(
            () => repo.listRules(bizA),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having((e) => e.kind, 'kind', AutomationErrorKind.schema)
                  .having((e) => e.code, 'code', 'PGRST205'),
            ),
          );
        },
      );
    },
  );

  group(
    'Module 10 Stage 1 Slice 1 — UUID v4, Serialization, Validation & Location Scope',
    () {
      test(
        'RuleDraft generates valid RFC 4122 UUID v4 for new rules and preserves persisted IDs',
        () {
          final newDraft = RuleDraft(
            ruleName: 'New Draft Rule',
            actions: const [
              AutomationAction(type: AutomationActionType.logAuditEvent),
            ],
            autoCreateDraftPo: false,
          );
          final generatedRule1 = newDraft.toAutomationRule(businessId: bizA);
          final generatedRule2 = newDraft.toAutomationRule(businessId: bizA);

          expect(uuidV4Pattern.hasMatch(generatedRule1.id), isTrue);
          expect(uuidV4Pattern.hasMatch(generatedRule2.id), isTrue);
          expect(generatedRule1.id, isNot(equals(generatedRule2.id)));

          final existing = buildSampleRule(id: ruleIdA);
          final roundTripDraft = RuleDraft.fromRule(existing).copy();
          final roundTripRule = roundTripDraft.toAutomationRule(
            businessId: bizA,
          );
          expect(roundTripRule.id, equals(ruleIdA));
        },
      );

      test(
        'AutomationRun.toJson omits rule_name while fromJson retains joined rule name',
        () {
          final run = buildSampleRun();

          final writeJson = run.toJson();
          expect(writeJson.containsKey('rule_name'), isFalse);
          expect(writeJson.containsKey('rule_name_snapshot'), isFalse);

          final parsedFromJoined = AutomationRun.fromJson({
            ...writeJson,
            'automation_rules': {'name': 'Joined Rule Name'},
          });
          expect(parsedFromJoined.ruleName, equals('Joined Rule Name'));
        },
      );

      test(
        'unsupported notification actions remain unsupported and draft validation stays distinct from activation',
        () async {
          final notifyDraft = RuleDraft(
            ruleName: 'Draft With Notify',
            actions: const [
              AutomationAction(
                type: AutomationActionType.notifyUser,
                message: 'Alert',
              ),
            ],
            autoCreateDraftPo: false,
            logToAuditTrail: false,
          );
          final draftRule = notifyDraft.toAutomationRule(
            businessId: bizA,
            status: AutomationRuleStatus.draft,
          );

          expect(draftRule.actions.length, equals(1));
          expect(draftRule.actions.first.type, AutomationActionType.notifyUser);
          expect(
            draftRule.actions.first.type.isSupportedInEnvironment,
            isFalse,
          );

          expect(draftRule.validateForDraft(), isEmpty);
          expect(draftRule.validateForActivation(), isNotEmpty);

          final fakeDs = _FakeAutomationDataSource();
          final repo = AutomationRepository(dataSource: fakeDs);
          final savedDraft = await repo.saveRule(draftRule);
          expect(savedDraft.status, AutomationRuleStatus.draft);

          final activeNotifyRule = draftRule.copyWith(
            status: AutomationRuleStatus.active,
          );
          await expectLater(
            () => repo.saveRule(activeNotifyRule),
            throwsA(
              isA<AutomationRepositoryException>()
                  .having((e) => e.kind, 'kind', AutomationErrorKind.validation)
                  .having((e) => e.code, 'code', 'RULE_VALIDATION_FAILED'),
            ),
          );
        },
      );

      test(
        'AutomationLocationScope preserves location_ids without adding singular location_id',
        () {
          const scope = AutomationLocationScope(
            isAllLocations: false,
            locationIds: [locId1, locId2],
            locationNames: ['Central Warehouse', 'Flagship Store'],
          );
          final json = scope.toJson();

          expect(json['is_all_locations'], isFalse);
          expect(json['location_ids'], equals([locId1, locId2]));
          expect(
            json['location_names'],
            equals(['Central Warehouse', 'Flagship Store']),
          );
          expect(json.containsKey('location_id'), isFalse);
        },
      );

      test(
        'getRun returns matching run, returns null when absent, and rejects cross-tenant or mismatched ID rows',
        () async {
          final runA = buildSampleRun(
            id: runIdA,
            businessId: bizA,
            ruleId: ruleIdA,
          );
          final foreignRun = buildSampleRun(
            id: runIdA,
            businessId: bizB,
            ruleId: ruleIdB,
          );

          // 1. Existing run
          final dsOk = _FakeAutomationDataSource()
            ..onGetRun = (biz, id) async => [runA.toJson()];
          final fetched = await AutomationRepository(
            dataSource: dsOk,
          ).getRun(bizA, runIdA);
          expect(fetched, isNotNull);
          expect(fetched!.id, equals(runIdA));
          expect(fetched.businessId, equals(bizA));

          // 2. Genuinely absent run
          final dsEmpty = _FakeAutomationDataSource()
            ..onGetRun = (_, _) async => const <Map<String, dynamic>>[];
          expect(
            await AutomationRepository(
              dataSource: dsEmpty,
            ).getRun(bizA, runIdA),
            isNull,
          );

          // 3. Cross-tenant row rejected
          final dsForeign = _FakeAutomationDataSource()
            ..onGetRun = (_, _) async => [foreignRun.toJson()];
          await expectLater(
            () => AutomationRepository(
              dataSource: dsForeign,
            ).getRun(bizA, runIdA),
            throwsA(
              isA<AutomationRepositoryException>().having(
                (e) => e.kind,
                'kind',
                AutomationErrorKind.authorization,
              ),
            ),
          );
        },
      );

      test(
        'Production SupabaseClient adapter getRun filters by BOTH business_id and id with limit=1',
        () async {
          final recorded = <http.Request>[];
          final runA = buildSampleRun(
            id: runIdA,
            businessId: bizA,
            ruleId: ruleIdA,
          );
          final mockHttp = MockClient((request) async {
            recorded.add(request);
            return http.Response.bytes(
              utf8.encode(jsonEncode([runA.toJson()])),
              200,
              request: request,
              headers: {'content-type': 'application/json'},
            );
          });
          final client = SupabaseClient(
            'https://mock.threadstock.local',
            'sb_publishable_offline_test_key',
            authOptions: const AuthClientOptions(autoRefreshToken: false),
            httpClient: mockHttp,
          );
          addTearDown(client.dispose);

          final result = await AutomationRepository(
            client: client,
          ).getRun(bizA, runIdA);
          expect(result, isNotNull);
          expect(result!.id, equals(runIdA));
          expect(recorded.length, equals(1));
          expect(recorded.single.method, equals('GET'));
          expect(
            recorded.single.url.path,
            endsWith('/rest/v1/automation_runs'),
          );
          expect(
            recorded.single.url.queryParameters['business_id'],
            equals('eq.$bizA'),
          );
          expect(
            recorded.single.url.queryParameters['id'],
            equals('eq.$runIdA'),
          );
          expect(recorded.single.url.queryParameters['limit'], equals('1'));
        },
      );
    },
  );
}
