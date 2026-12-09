import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/features/automations/data/automation_repository.dart';
import 'package:threadstock/features/automations/domain/models/automation_action.dart';
import 'package:threadstock/features/automations/domain/models/automation_condition.dart';
import 'package:threadstock/features/automations/domain/models/automation_rule.dart';
import 'package:threadstock/features/automations/domain/models/automation_run.dart';
import 'package:threadstock/features/automations/domain/models/automation_run_step.dart';
import 'package:threadstock/features/automations/presentation/pages/automations_page.dart';
import 'package:threadstock/features/automations/presentation/widgets/low_stock_auto_reorder_view.dart';
import 'package:threadstock/features/automations/presentation/widgets/run_detail_view.dart';
import 'package:threadstock/features/automations/presentation/widgets/run_history_view.dart';

class _Slice3bFakeDataSource implements AutomationDataSource {
  Future<dynamic> Function(String businessId)? onListRules;
  Future<dynamic> Function(String businessId, String ruleId)? onGetRule;
  Future<dynamic> Function(String businessId, int limit)? onListRunsForBusiness;
  Future<dynamic> Function(String businessId, String runId)? onGetRun;
  Future<dynamic> Function(String businessId, String ruleId)? onListRunsForRule;
  Future<dynamic> Function(String businessId, String runId)? onListRunSteps;

  int readCount = 0;

  @override
  Future<dynamic> listRules(String businessId) async {
    readCount++;
    return onListRules != null
        ? await onListRules!(businessId)
        : const <dynamic>[];
  }

  @override
  Future<dynamic> getRule(String businessId, String ruleId) async {
    readCount++;
    return onGetRule != null
        ? await onGetRule!(businessId, ruleId)
        : const <dynamic>[];
  }

  @override
  Future<dynamic> insertRule(Map<String, dynamic> payload) async => [payload];

  @override
  Future<dynamic> updateRule({
    required String businessId,
    required String ruleId,
    required Map<String, dynamic> updates,
  }) async => const <dynamic>[];

  @override
  Future<dynamic> updateRuleStatus({
    required String businessId,
    required String ruleId,
    required Map<String, dynamic> updates,
  }) async => const <dynamic>[];

  @override
  Future<dynamic> listRunsForBusiness(
    String businessId, {
    required int limit,
  }) async {
    readCount++;
    return onListRunsForBusiness != null
        ? await onListRunsForBusiness!(businessId, limit)
        : const <dynamic>[];
  }

  @override
  Future<dynamic> getRun(String businessId, String runId) async {
    readCount++;
    if (onGetRun != null) {
      return await onGetRun!(businessId, runId);
    }
    if (onListRunsForBusiness != null) {
      final all = await onListRunsForBusiness!(businessId, 100);
      if (all is List) {
        for (final row in all) {
          if (row is Map && row['id'] == runId) return [row];
        }
      }
    }
    return const <dynamic>[];
  }

  @override
  Future<dynamic> listRunsForRule(String businessId, String ruleId) async {
    readCount++;
    return onListRunsForRule != null
        ? await onListRunsForRule!(businessId, ruleId)
        : const <dynamic>[];
  }

  @override
  Future<dynamic> listRunSteps(String businessId, String runId) async {
    readCount++;
    return onListRunSteps != null
        ? await onListRunSteps!(businessId, runId)
        : const <dynamic>[];
  }

  @override
  Future<dynamic> insertRun(Map<String, dynamic> runPayload) async => [
    runPayload,
  ];

  @override
  Future<dynamic> insertRunSteps(
    List<Map<String, dynamic>> stepPayloads,
  ) async => stepPayloads;

  @override
  Future<dynamic> executeRuleRpc(Map<String, dynamic> params) async =>
      const <String, dynamic>{};

  @override
  Future<dynamic> testRunRuleRpc(Map<String, dynamic> params) async =>
      const <String, dynamic>{};
}

void main() {
  const bizA = '11111111-1111-4111-8111-111111111111';
  const bizB = '22222222-2222-4222-8222-222222222222';
  const userA = '99999999-1111-4111-8111-111111111111';
  const ruleA1 = 'aaaaaaaa-1111-4111-8111-111111111111';
  const ruleB1 = 'bbbbbbbb-1111-4222-8222-222222222222';
  const runA1 = '10101010-1111-4111-8111-111111111111';
  const runA2 = '20202020-1111-4111-8111-111111111111';
  const runB1 = '30303030-2222-4222-8222-222222222222';
  const step1Id = '40404040-1111-4111-8111-111111111111';
  const step2Id = '50505050-1111-4111-8111-111111111111';

  Widget wrap(Widget child) => MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );

  AutomationRun buildRun({
    required String id,
    required String businessId,
    required String ruleId,
    String ruleName = 'Silk Reorder Rule',
    AutomationRunStatus status = AutomationRunStatus.failed,
    String? errorCode,
    String? errorMessage,
    Map<String, dynamic> triggerContext = const {},
  }) {
    final started = DateTime.utc(2026, 11, 20, 10, 0, 0);
    return AutomationRun(
      id: id,
      businessId: businessId,
      automationRuleId: ruleId,
      ruleName: ruleName,
      ruleVersion: 2,
      triggerType: 'inventory_below_threshold',
      triggerContext: triggerContext,
      status: status,
      startedAt: started,
      completedAt: started.add(const Duration(milliseconds: 1200)),
      errorCode: errorCode,
      errorMessage: errorMessage,
      createdAt: started,
    );
  }

  AutomationRule buildLowStockRule({
    required String id,
    required String businessId,
    required String name,
    AutomationRuleStatus status = AutomationRuleStatus.draft,
  }) {
    final now = DateTime.utc(2026, 11, 20, 9, 0, 0);
    return AutomationRule(
      id: id,
      businessId: businessId,
      name: name,
      description: 'Draft low-stock threshold rule for boutique stock.',
      status: status,
      triggerType: AutomationTriggerType.inventoryBelowThreshold,
      triggerConfig: const {'threshold': 8},
      conditions: const [
        AutomationCondition(
          field: 'available_qty',
          operator: ConditionOperator.lessThan,
          value: 8,
          label: 'Available Qty',
        ),
      ],
      actions: const [
        AutomationAction(type: AutomationActionType.createDraftPurchaseOrder),
      ],
      createdAt: now,
      updatedAt: now,
    );
  }

  Map<String, dynamic> runRow(AutomationRun run) => {
    ...run.toJson(),
    if (run.ruleName != null) 'automation_rules': {'name': run.ruleName},
  };

  Map<String, dynamic> stepRow(AutomationRunStep step, String businessId) => {
    ...step.toJson(),
    'automation_runs': {'business_id': businessId},
  };

  group('Module 10 Stage 1 Slice 3B — RunDetailView', () {
    testWidgets(
      'renders real run, tenant-scoped steps, related runs, and keeps retry/diagnostics unavailable without fabricated copy',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final realRun = buildRun(
          id: runA1,
          businessId: bizA,
          ruleId: ruleA1,
          ruleName: 'Boutique Silk Reorder',
          status: AutomationRunStatus.failed,
          errorCode: 'ERR_REAL_SUPPLIER_504',
          errorMessage: 'Persisted backend error message',
          triggerContext: const {'sku': 'SILK-RED-S', 'available_qty': 2},
        );
        final relatedRun = buildRun(
          id: runA2,
          businessId: bizA,
          ruleId: ruleA1,
          ruleName: 'Boutique Silk Reorder',
          status: AutomationRunStatus.succeeded,
        );
        final step1 = AutomationRunStep(
          id: step1Id,
          automationRunId: runA1,
          stepIndex: 1,
          stepType: AutomationStepType.trigger,
          stepName: 'Inventory Threshold Check',
          status: AutomationStepStatus.succeeded,
          startedAt: DateTime.utc(2026, 11, 20, 10, 0, 0),
          completedAt: DateTime.utc(2026, 11, 20, 10, 0, 1),
        );
        final step2 = AutomationRunStep(
          id: step2Id,
          automationRunId: runA1,
          stepIndex: 2,
          stepType: AutomationStepType.action,
          stepName: 'Draft Purchase Order Step',
          status: AutomationStepStatus.failed,
          errorMessage: 'Step failed due to upstream policy',
          startedAt: DateTime.utc(2026, 11, 20, 10, 0, 1),
          completedAt: DateTime.utc(2026, 11, 20, 10, 0, 2),
        );

        final ds = _Slice3bFakeDataSource();
        ds.onListRunsForBusiness = (biz, _) async =>
            biz == bizA ? [realRun.toJson(), relatedRun.toJson()] : const [];
        ds.onListRunSteps = (biz, runId) async =>
            (biz == bizA && runId == runA1)
            ? [stepRow(step2, bizA), stepRow(step1, bizA)]
            : const [];

        await tester.pumpWidget(
          wrap(
            RunDetailView(
              runId: runA1,
              repository: AutomationRepository(dataSource: ds),
              businessIdOverride: bizA,
              userIdOverride: userA,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Real persisted data rendered
        expect(
          find.textContaining('Persisted backend error message'),
          findsOneWidget,
        );
        expect(find.text('ERR_REAL_SUPPLIER_504'), findsOneWidget);
        expect(find.text('Step 1: Inventory Threshold Check'), findsOneWidget);
        expect(find.text('Step 2: Draft Purchase Order Step'), findsOneWidget);
        expect(find.text('Step failed due to upstream policy'), findsOneWidget);
        expect(find.text('SILK-RED-S'), findsOneWidget);
        expect(find.textContaining('RUN-20202020'), findsOneWidget);

        // Zero fabricated legacy copy
        expect(find.textContaining('RUN-1847'), findsNothing);
        expect(find.textContaining('RUN-1846'), findsNothing);
        expect(find.textContaining('Arrind Mills'), findsNothing);
        expect(find.textContaining('ETMEOUT_SUPPLIER_API'), findsNothing);
        expect(find.textContaining('Sep 15, 2026'), findsNothing);

        // Retry requires verified management authorization; Diagnostics remain unavailable
        final retryBtn = tester.widget<ElevatedButton>(
          find.byKey(const Key('run_detail_retry_button')),
        );
        expect(retryBtn.onPressed, isNull);
        expect(find.text('Diagnostics Unavailable'), findsOneWidget);
      },
    );

    testWidgets(
      'shows truthful missing-selection, not-found, tenant-mismatch, empty-steps, and authorization-error states',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final ds = _Slice3bFakeDataSource();
        final repo = AutomationRepository(dataSource: ds);

        // 1. Missing selection
        await tester.pumpWidget(
          wrap(
            RunDetailView(
              repository: repo,
              businessIdOverride: bizA,
              userIdOverride: userA,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('run_detail_missing_selection_state')),
          findsOneWidget,
        );

        // 2. Run not found in tenant
        await tester.pumpWidget(
          wrap(
            RunDetailView(
              runId: runA1,
              repository: repo,
              businessIdOverride: bizA,
              userIdOverride: userA,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('run_detail_not_found_state')),
          findsOneWidget,
        );

        // 3. Cross-tenant selectedRun rejected
        final foreignRun = buildRun(
          id: runB1,
          businessId: bizB,
          ruleId: ruleB1,
        );
        await tester.pumpWidget(
          wrap(
            RunDetailView(
              runId: runB1,
              selectedRun: foreignRun,
              repository: repo,
              businessIdOverride: bizA,
              userIdOverride: userA,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('run_detail_tenant_mismatch_state')),
          findsOneWidget,
        );

        // 4. Authorization error surfaced truthfully
        final dsErr = _Slice3bFakeDataSource()
          ..onListRunsForBusiness = (_, _) async {
            throw const PostgrestException(
              message: 'permission denied',
              code: '42501',
            );
          };
        await tester.pumpWidget(
          wrap(
            RunDetailView(
              runId: runA1,
              repository: AutomationRepository(dataSource: dsErr),
              businessIdOverride: bizA,
              userIdOverride: userA,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('run_detail_error_state')), findsOneWidget);
        expect(find.text('Access Denied'), findsOneWidget);
      },
    );

    testWidgets(
      'discards stale run-selection and tenant-switch completions and reloads on repository replacement',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final slowRunA1Steps = Completer<List<Map<String, dynamic>>>();
        final run1 = buildRun(
          id: runA1,
          businessId: bizA,
          ruleId: ruleA1,
          status: AutomationRunStatus.failed,
          errorMessage: 'Stale Run A1 Error',
        );
        final run2 = buildRun(
          id: runA2,
          businessId: bizA,
          ruleId: ruleA1,
          status: AutomationRunStatus.succeeded,
        );

        final ds1 = _Slice3bFakeDataSource();
        ds1.onListRunsForBusiness = (_, _) async => [
          run1.toJson(),
          run2.toJson(),
        ];
        ds1.onListRunSteps = (_, runId) {
          if (runId == runA1) return slowRunA1Steps.future;
          return Future.value([
            stepRow(
              AutomationRunStep(
                id: step2Id,
                automationRunId: runA2,
                stepIndex: 1,
                stepType: AutomationStepType.trigger,
                stepName: 'Fresh Run A2 Step',
                status: AutomationStepStatus.succeeded,
                startedAt: DateTime.utc(2026, 11, 20, 10, 0, 0),
              ),
              bizA,
            ),
          ]);
        };

        var activeRunId = runA1;
        var activeBiz = bizA;
        var activeRepo = AutomationRepository(dataSource: ds1);
        late StateSetter setHost;

        await tester.pumpWidget(
          wrap(
            StatefulBuilder(
              builder: (context, setState) {
                setHost = setState;
                return RunDetailView(
                  runId: activeRunId,
                  repository: activeRepo,
                  businessIdOverride: activeBiz,
                  userIdOverride: userA,
                );
              },
            ),
          ),
        );
        await tester.pump();
        expect(
          find.byKey(const Key('run_detail_loading_state')),
          findsOneWidget,
        );

        // Switch selection to runA2 before runA1 steps finish
        setHost(() => activeRunId = runA2);
        await tester.pumpAndSettle();
        expect(find.text('Step 1: Fresh Run A2 Step'), findsOneWidget);

        // Complete stale runA1 steps -> MUST be discarded!
        slowRunA1Steps.complete([
          stepRow(
            AutomationRunStep(
              id: step1Id,
              automationRunId: runA1,
              stepIndex: 1,
              stepType: AutomationStepType.trigger,
              stepName: 'Stale Run A1 Step',
              status: AutomationStepStatus.failed,
              startedAt: DateTime.utc(2026, 11, 20, 10, 0, 0),
            ),
            bizA,
          ),
        ]);
        await tester.pumpAndSettle();
        expect(find.text('Step 1: Fresh Run A2 Step'), findsOneWidget);
        expect(find.text('Step 1: Stale Run A1 Step'), findsNothing);

        // Replace repository with same biz/run -> reloads from new repo
        final ds2 = _Slice3bFakeDataSource();
        ds2.onListRunsForBusiness = (_, _) async => [run2.toJson()];
        ds2.onListRunSteps = (_, _) async => [
          stepRow(
            AutomationRunStep(
              id: step2Id,
              automationRunId: runA2,
              stepIndex: 1,
              stepType: AutomationStepType.action,
              stepName: 'Replaced Repo Step',
              status: AutomationStepStatus.succeeded,
              startedAt: DateTime.utc(2026, 11, 20, 10, 0, 0),
            ),
            bizA,
          ),
        ];
        setHost(() => activeRepo = AutomationRepository(dataSource: ds2));
        await tester.pumpAndSettle();
        expect(find.text('Step 1: Replaced Repo Step'), findsOneWidget);

        // Switch tenant to bizB -> immediately clears bizA data
        setHost(() => activeBiz = bizB);
        await tester.pumpAndSettle();
        expect(find.text('Step 1: Replaced Repo Step'), findsNothing);
      },
    );
  });

  group('Module 10 Stage 1 Slice 3B — LowStockAutoReorderView & Page Wiring', () {
    testWidgets(
      'renders real low-stock rule & runs, shows PO/financial KPIs as Unavailable, and disables pause/delete/recommendations',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final rule = buildLowStockRule(
          id: ruleA1,
          businessId: bizA,
          name: 'Boutique Knitwear Reorder',
          status: AutomationRuleStatus.draft,
        );
        final okRun = buildRun(
          id: runA1,
          businessId: bizA,
          ruleId: ruleA1,
          status: AutomationRunStatus.succeeded,
        );
        final failRun = buildRun(
          id: runA2,
          businessId: bizA,
          ruleId: ruleA1,
          status: AutomationRunStatus.failed,
          errorMessage: 'Insufficient supplier config',
        );

        final ds = _Slice3bFakeDataSource();
        ds.onListRules = (biz) async =>
            biz == bizA ? [rule.toJson()] : const [];
        ds.onListRunsForRule = (biz, rId) async =>
            (biz == bizA && rId == ruleA1)
            ? [okRun.toJson(), failRun.toJson()]
            : const [];

        await tester.pumpWidget(
          wrap(
            LowStockAutoReorderView(
              repository: AutomationRepository(dataSource: ds),
              businessIdOverride: bizA,
              userIdOverride: userA,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Real rule & derived KPIs
        expect(find.text('Boutique Knitwear Reorder'), findsOneWidget);
        expect(find.text('DRAFT'), findsOneWidget);
        expect(find.text('2 Runs'), findsOneWidget);
        expect(find.text('50%'), findsOneWidget);
        expect(find.text('1 failed of 2'), findsOneWidget);
        expect(find.text('Insufficient supplier config'), findsOneWidget);

        // Unavailable PO / financial metrics
        expect(find.text('Unavailable'), findsNWidgets(2));
        expect(find.text('Financial totals unavailable'), findsOneWidget);

        // Zero fabricated legacy numbers/copy
        expect(find.text('47 Runs'), findsNothing);
        expect(find.text('12 POs'), findsNothing);
        expect(find.textContaining('3,40,000'), findsNothing);
        expect(find.textContaining('PO-2891'), findsNothing);
        expect(find.text('Store Admin'), findsNothing);
        expect(find.text('Within budget'), findsNothing);

        // Toggle status requires management auth; Delete and Recommendations remain disabled
        final pauseBtn = tester.widget<OutlinedButton>(
          find.byKey(const Key('low_stock_toggle_status_button')),
        );
        expect(pauseBtn.onPressed, isNull);
        final deleteBtn = tester.widget<OutlinedButton>(
          find.byKey(const Key('low_stock_delete_unavailable_button')),
        );
        expect(deleteBtn.onPressed, isNull);
        expect(find.text('Recommendations Unavailable'), findsOneWidget);
      },
    );

    testWidgets(
      'handles empty, error, tenant-mismatch, tenant-switch race, and AutomationsPage missing-run wiring truthfully',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        // 1. Empty tenant
        final emptyRepo = AutomationRepository(
          dataSource: _Slice3bFakeDataSource(),
        );
        await tester.pumpWidget(
          wrap(
            LowStockAutoReorderView(
              repository: emptyRepo,
              businessIdOverride: bizA,
              userIdOverride: userA,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('low_stock_empty_state')), findsOneWidget);

        // 2. Foreign selectedRule rejected
        final foreignRule = buildLowStockRule(
          id: ruleB1,
          businessId: bizB,
          name: 'Foreign Rule',
        );
        await tester.pumpWidget(
          wrap(
            LowStockAutoReorderView(
              selectedRule: foreignRule,
              repository: emptyRepo,
              businessIdOverride: bizA,
              userIdOverride: userA,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('low_stock_tenant_mismatch_state')),
          findsOneWidget,
        );

        // 3. Tenant switch during pending load discards stale Tenant A response
        final slowTenantA = Completer<List<Map<String, dynamic>>>();
        final tenantBRule = buildLowStockRule(
          id: ruleB1,
          businessId: bizB,
          name: 'Tenant B Low Stock',
        );
        final raceDs = _Slice3bFakeDataSource()
          ..onListRules = (biz) {
            if (biz == bizA) return slowTenantA.future;
            return Future.value([tenantBRule.toJson()]);
          };
        var activeBiz = bizA;
        late StateSetter setHost;

        await tester.pumpWidget(
          wrap(
            StatefulBuilder(
              builder: (context, setState) {
                setHost = setState;
                return LowStockAutoReorderView(
                  repository: AutomationRepository(dataSource: raceDs),
                  businessIdOverride: activeBiz,
                  userIdOverride: userA,
                );
              },
            ),
          ),
        );
        await tester.pump();
        expect(
          find.byKey(const Key('low_stock_loading_state')),
          findsOneWidget,
        );

        setHost(() => activeBiz = bizB);
        await tester.pumpAndSettle();
        expect(find.text('Tenant B Low Stock'), findsOneWidget);

        slowTenantA.complete([
          buildLowStockRule(
            id: ruleA1,
            businessId: bizA,
            name: 'Stale Tenant A Rule',
          ).toJson(),
        ]);
        await tester.pumpAndSettle();
        expect(find.text('Tenant B Low Stock'), findsOneWidget);
        expect(find.text('Stale Tenant A Rule'), findsNothing);

        // 4. AutomationsPage in runDetail mode with no selected run never defaults to RUN-1847
        await tester.pumpWidget(
          MaterialApp(
            home: AutomationsPage(
              initialMode: AutomationsViewMode.runDetail,
              repository: emptyRepo,
              businessIdOverride: bizA,
              userIdOverride: userA,
              userPermissionsOverride: const {'settings.manage'},
              isOwnerOverride: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('run_detail_missing_selection_state')),
          findsOneWidget,
        );
        expect(find.textContaining('RUN-1847'), findsNothing);
      },
    );

    testWidgets(
      'RunDetailView resolves an older run outside the latest-100 business history window via getRun',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        const olderRunId = '60606060-1111-4111-8111-111111111111';
        final olderRun = buildRun(
          id: olderRunId,
          businessId: bizA,
          ruleId: ruleA1,
          ruleName: 'Historical Reorder Rule',
          status: AutomationRunStatus.succeeded,
        );
        final ds = _Slice3bFakeDataSource();
        // Latest-100 list does NOT include olderRunId!
        ds.onListRunsForBusiness = (_, _) async => [
          buildRun(
            id: runA2,
            businessId: bizA,
            ruleId: ruleA1,
            status: AutomationRunStatus.succeeded,
          ).toJson(),
        ];
        ds.onGetRun = (biz, id) async =>
            (biz == bizA && id == olderRunId) ? [runRow(olderRun)] : const [];
        ds.onListRunSteps = (biz, id) async => (biz == bizA && id == olderRunId)
            ? [
                stepRow(
                  AutomationRunStep(
                    id: step1Id,
                    automationRunId: olderRunId,
                    stepIndex: 1,
                    stepType: AutomationStepType.trigger,
                    stepName: 'Older Run Trigger Step',
                    status: AutomationStepStatus.succeeded,
                    startedAt: DateTime.utc(2026, 10, 1, 8, 0, 0),
                  ),
                  bizA,
                ),
              ]
            : const [];

        await tester.pumpWidget(
          wrap(
            RunDetailView(
              runId: olderRunId,
              repository: AutomationRepository(dataSource: ds),
              businessIdOverride: bizA,
              userIdOverride: userA,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('run_detail_not_found_state')),
          findsNothing,
        );
        expect(find.text('Historical Reorder Rule'), findsOneWidget);
        expect(find.text('Step 1: Older Run Trigger Step'), findsOneWidget);
      },
    );

    testWidgets(
      'gates RunDetailView, LowStockAutoReorderView, and RunHistoryView on valid user UUID, clears on logout, and guards same-business user switches',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        const userB = '88888888-2222-4222-8222-222222222222';

        // 1. Missing/invalid userId dispatches ZERO reads across all three views
        final zeroReadDs = _Slice3bFakeDataSource();
        final zeroRepo = AutomationRepository(dataSource: zeroReadDs);

        await tester.pumpWidget(
          wrap(
            RunDetailView(
              runId: runA1,
              repository: zeroRepo,
              businessIdOverride: bizA,
              userIdOverride: 'not-a-uuid',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Sign-In & Business Context Required'),
          findsOneWidget,
        );
        expect(zeroReadDs.readCount, equals(0));

        await tester.pumpWidget(
          wrap(
            LowStockAutoReorderView(
              repository: zeroRepo,
              businessIdOverride: bizA,
              userIdOverride: '',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Sign-In & Business Context Required'),
          findsOneWidget,
        );
        expect(zeroReadDs.readCount, equals(0));

        await tester.pumpWidget(
          wrap(
            RunHistoryView(
              repository: zeroRepo,
              businessIdOverride: bizA,
              userIdOverride: null,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('run_history_auth_context_required_state')),
          findsOneWidget,
        );
        expect(zeroReadDs.readCount, equals(0));

        // 2. Logout while business remains selected clears data immediately & dispatches zero new reads
        final run1 = buildRun(
          id: runA1,
          businessId: bizA,
          ruleId: ruleA1,
          ruleName: 'Active User Rule',
          status: AutomationRunStatus.succeeded,
        );
        final logoutDs = _Slice3bFakeDataSource();
        logoutDs.onListRunsForBusiness = (_, _) async => [runRow(run1)];
        String? activeUser = userA;
        late StateSetter setHost;

        await tester.pumpWidget(
          wrap(
            StatefulBuilder(
              builder: (context, setState) {
                setHost = setState;
                return RunHistoryView(
                  repository: AutomationRepository(dataSource: logoutDs),
                  businessIdOverride: bizA,
                  userIdOverride: activeUser,
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Active User Rule'), findsWidgets);
        final readsBeforeLogout = logoutDs.readCount;

        // Logout (userId becomes null while bizA stays selected)
        setHost(() => activeUser = null);
        await tester.pumpAndSettle();
        expect(find.text('Active User Rule'), findsNothing);
        expect(
          find.byKey(const Key('run_history_auth_context_required_state')),
          findsOneWidget,
        );
        expect(logoutDs.readCount, equals(readsBeforeLogout));

        // 3. Same-business user switch during a pending read discards stale user A response
        final slowUserARead = Completer<List<Map<String, dynamic>>>();
        final userBRun = buildRun(
          id: runA2,
          businessId: bizA,
          ruleId: ruleA1,
          ruleName: 'User B Fresh Rule',
          status: AutomationRunStatus.succeeded,
        );
        final switchDs = _Slice3bFakeDataSource();
        var callNum = 0;
        switchDs.onListRunsForBusiness = (_, _) {
          callNum++;
          if (callNum == 1) return slowUserARead.future;
          return Future.value([runRow(userBRun)]);
        };

        String? switchUser = userA;
        late StateSetter setSwitchHost;
        await tester.pumpWidget(
          wrap(
            StatefulBuilder(
              builder: (context, setState) {
                setSwitchHost = setState;
                return RunHistoryView(
                  key: const ValueKey('same_biz_user_switch'),
                  repository: AutomationRepository(dataSource: switchDs),
                  businessIdOverride: bizA,
                  userIdOverride: switchUser,
                );
              },
            ),
          ),
        );
        await tester.pump();

        // Switch user within SAME business bizA before user A's read completes
        setSwitchHost(() => switchUser = userB);
        await tester.pumpAndSettle();
        expect(find.text('User B Fresh Rule'), findsWidgets);

        // Complete stale user A read -> MUST be discarded!
        slowUserARead.complete([
          buildRun(
            id: runA1,
            businessId: bizA,
            ruleId: ruleA1,
            ruleName: 'Stale User A Rule',
            status: AutomationRunStatus.failed,
          ).toJson(),
        ]);
        await tester.pumpAndSettle();
        expect(find.text('User B Fresh Rule'), findsWidgets);
        expect(find.text('Stale User A Rule'), findsNothing);
      },
    );

    testWidgets(
      'RunHistoryView renders Queued/Running statuses and unknown durations truthfully and AutomationsPage navigates from history & low-stock activity to RunDetailView',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final now = DateTime.now().toUtc();
        final queuedRun = AutomationRun(
          id: runA1,
          businessId: bizA,
          automationRuleId: ruleA1,
          ruleName: 'Queued Job Rule',
          ruleVersion: 1,
          triggerType: 'scheduled',
          status: AutomationRunStatus.queued,
          startedAt: now.subtract(const Duration(minutes: 2)),
          completedAt: null,
          createdAt: now.subtract(const Duration(minutes: 2)),
        );
        final runningRun = AutomationRun(
          id: runA2,
          businessId: bizA,
          automationRuleId: ruleA1,
          ruleName: 'Running Job Rule',
          ruleVersion: 1,
          triggerType: 'manual_test',
          status: AutomationRunStatus.running,
          startedAt: now.subtract(const Duration(minutes: 1)),
          completedAt: null,
          createdAt: now.subtract(const Duration(minutes: 1)),
        );
        const completedNoDurationId = '70707070-1111-4111-8111-111111111111';
        final completedNoDuration = AutomationRun(
          id: completedNoDurationId,
          businessId: bizA,
          automationRuleId: ruleA1,
          ruleName: 'Unknown Duration Rule',
          ruleVersion: 1,
          triggerType: 'inventory_below_threshold',
          status: AutomationRunStatus.succeeded,
          startedAt: now.subtract(const Duration(minutes: 5)),
          completedAt: null,
          createdAt: now.subtract(const Duration(minutes: 5)),
        );

        final lowStockRule = buildLowStockRule(
          id: ruleA1,
          businessId: bizA,
          name: 'Nav Low Stock Rule',
        );

        final ds = _Slice3bFakeDataSource();
        ds.onListRules = (_) async => [lowStockRule.toJson()];
        ds.onListRunsForBusiness = (_, _) async => [
          queuedRun.toJson(),
          runningRun.toJson(),
          completedNoDuration.toJson(),
        ];
        ds.onListRunsForRule = (_, _) async => [completedNoDuration.toJson()];
        ds.onGetRun = (_, id) async {
          if (id == runA1) return [queuedRun.toJson()];
          if (id == completedNoDurationId)
            return [completedNoDuration.toJson()];
          return const [];
        };
        ds.onListRunSteps = (_, id) async => [
          stepRow(
            AutomationRunStep(
              id: step1Id,
              automationRunId: id,
              stepIndex: 1,
              stepType: AutomationStepType.trigger,
              stepName: 'Navigated Step for $id',
              status: AutomationStepStatus.succeeded,
              startedAt: now,
            ),
            bizA,
          ),
        ];

        final repo = AutomationRepository(dataSource: ds);

        // 1. RunHistoryView renders Queued, Running, and unknown completed duration truthfully
        await tester.pumpWidget(
          MaterialApp(
            home: AutomationsPage(
              initialMode: AutomationsViewMode.runHistory,
              repository: repo,
              businessIdOverride: bizA,
              userIdOverride: userA,
              userPermissionsOverride: const {'settings.manage'},
              isOwnerOverride: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Queued'), findsWidgets);
        expect(find.text('Queued (Awaiting Execution)'), findsOneWidget);
        expect(find.text('Running'), findsWidgets);
        expect(find.text('Execution In Progress'), findsOneWidget);
        expect(find.text('< 0.1s'), findsNothing);
        expect(find.text('—'), findsWidgets);

        // 2. Tap RUN-10101010 in RunHistoryView -> navigates to RunDetailView for that exact run!
        await tester.tap(find.text('RUN-10101010'));
        await tester.pumpAndSettle();
        expect(find.text('Step 1: Navigated Step for $runA1'), findsOneWidget);

        // 3. Navigate from LowStockAutoReorderView activity row -> RunDetailView!
        await tester.pumpWidget(
          MaterialApp(
            home: AutomationsPage(
              key: const ValueKey('low_stock_nav_page'),
              initialMode: AutomationsViewMode.lowStockAutoReorder,
              repository: repo,
              businessIdOverride: bizA,
              userIdOverride: userA,
              userPermissionsOverride: const {'settings.manage'},
              isOwnerOverride: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('inventory_below_threshold'));
        await tester.pumpAndSettle();
        expect(
          find.text('Step 1: Navigated Step for $completedNoDurationId'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'RunDetailView discards stale related-runs failures across selection/tenant/user switches and disposal, and reports current-session failures truthfully',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        const userB = '88888888-2222-4222-8222-222222222222';
        final run1 = buildRun(
          id: runA1,
          businessId: bizA,
          ruleId: ruleA1,
          ruleName: 'Run A1 Stale Rule',
          status: AutomationRunStatus.succeeded,
        );
        final run2 = buildRun(
          id: runA2,
          businessId: bizA,
          ruleId: ruleA1,
          ruleName: 'Run A2 Active Rule',
          status: AutomationRunStatus.succeeded,
        );
        final runB = buildRun(
          id: runB1,
          businessId: bizB,
          ruleId: ruleB1,
          ruleName: 'Tenant B Rule',
          status: AutomationRunStatus.succeeded,
        );

        // 1. Stale related-runs failure after switching selected run, user, and tenant (stable repo)
        final pendingRelatedA = Completer<List<Map<String, dynamic>>>();
        var relatedCallCount = 0;
        final ds = _Slice3bFakeDataSource();
        ds.onGetRun = (biz, id) async {
          if (biz == bizA && id == runA1) return [runRow(run1)];
          if (biz == bizA && id == runA2) return [runRow(run2)];
          if (biz == bizB && id == runB1) return [runRow(runB)];
          return const [];
        };
        ds.onListRunSteps = (biz, id) async => [
          stepRow(
            AutomationRunStep(
              id: step1Id,
              automationRunId: id,
              stepIndex: 1,
              stepType: AutomationStepType.trigger,
              stepName: 'Step for $id',
              status: AutomationStepStatus.succeeded,
              startedAt: DateTime.utc(2026, 11, 20, 10, 0, 0),
            ),
            biz,
          ),
        ];
        ds.onListRunsForBusiness = (biz, _) {
          relatedCallCount++;
          if (relatedCallCount == 1) return pendingRelatedA.future;
          return Future.value(const <Map<String, dynamic>>[]);
        };
        final stableRepo = AutomationRepository(dataSource: ds);

        var activeBiz = bizA;
        var activeUser = userA;
        var activeRunId = runA1;
        late StateSetter setHost;

        await tester.pumpWidget(
          wrap(
            StatefulBuilder(
              builder: (context, setState) {
                setHost = setState;
                return RunDetailView(
                  runId: activeRunId,
                  repository: stableRepo,
                  businessIdOverride: activeBiz,
                  userIdOverride: activeUser,
                );
              },
            ),
          ),
        );
        // Pump so getRun + listRunSteps resolve and listRunsForBusiness(bizA) is pending
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(relatedCallCount, equals(1));

        // Switch selected run & user within bizA
        setHost(() {
          activeRunId = runA2;
          activeUser = userB;
        });
        await tester.pumpAndSettle();
        expect(find.text('Step 1: Step for $runA2'), findsOneWidget);

        // Fail the stale Run A1 related-runs request -> must NOT restore Run A1!
        pendingRelatedA.completeError(Exception('stale network timeout'));
        await tester.pumpAndSettle();
        expect(find.text('Step 1: Step for $runA2'), findsOneWidget);
        expect(find.text('Step 1: Step for $runA1'), findsNothing);
        expect(find.text('Run A1 Stale Rule'), findsNothing);

        // Switch tenant to bizB -> verify tenant switch stays intact
        setHost(() {
          activeBiz = bizB;
          activeRunId = runB1;
        });
        await tester.pumpAndSettle();
        expect(find.text('Step 1: Step for $runB1'), findsOneWidget);

        // 2. Dispose while related-runs request is pending, then fail it -> no framework exception!
        final pendingDisposeRelated = Completer<List<Map<String, dynamic>>>();
        final dsDispose = _Slice3bFakeDataSource();
        dsDispose.onGetRun = (_, _) async => [runRow(run1)];
        dsDispose.onListRunSteps = (_, _) async => const [];
        dsDispose.onListRunsForBusiness = (_, _) =>
            pendingDisposeRelated.future;

        await tester.pumpWidget(
          wrap(
            RunDetailView(
              key: const ValueKey('dispose_related_test'),
              runId: runA1,
              repository: AutomationRepository(dataSource: dsDispose),
              businessIdOverride: bizA,
              userIdOverride: userA,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Dispose widget tree
        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        pendingDisposeRelated.completeError(Exception('failed after dispose'));
        await tester.pump();
        expect(tester.takeException(), isNull);

        // 3. Current-session non-auth related-runs failure shows "Related runs unavailable" (not empty)
        final dsTransportErr = _Slice3bFakeDataSource();
        dsTransportErr.onGetRun = (_, _) async => [runRow(run1)];
        dsTransportErr.onListRunSteps = (_, _) async => [
          stepRow(
            AutomationRunStep(
              id: step1Id,
              automationRunId: runA1,
              stepIndex: 1,
              stepType: AutomationStepType.trigger,
              stepName: 'Still Visible Step',
              status: AutomationStepStatus.succeeded,
              startedAt: DateTime.utc(2026, 11, 20, 10, 0, 0),
            ),
            bizA,
          ),
        ];
        dsTransportErr.onListRunsForBusiness = (_, _) async {
          throw Exception('socket timeout');
        };

        await tester.pumpWidget(
          wrap(
            RunDetailView(
              key: const ValueKey('related_unavailable_test'),
              runId: runA1,
              repository: AutomationRepository(dataSource: dsTransportErr),
              businessIdOverride: bizA,
              userIdOverride: userA,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Step 1: Still Visible Step'), findsOneWidget);
        expect(
          find.byKey(const Key('run_detail_related_runs_unavailable')),
          findsOneWidget,
        );
        expect(find.text('Related runs unavailable'), findsOneWidget);
        expect(
          find.text('No related runs recorded for this rule.'),
          findsNothing,
        );

        // 4. Current-session authorization failure on related runs preserves Access Denied (not silently empty)
        final dsAuthzErr = _Slice3bFakeDataSource();
        dsAuthzErr.onGetRun = (_, _) async => [runRow(run1)];
        dsAuthzErr.onListRunSteps = (_, _) async => const [];
        dsAuthzErr.onListRunsForBusiness = (_, _) async {
          throw const PostgrestException(
            message: 'permission denied',
            code: '42501',
          );
        };

        await tester.pumpWidget(
          wrap(
            RunDetailView(
              key: const ValueKey('related_authz_err_test'),
              runId: runA1,
              repository: AutomationRepository(dataSource: dsAuthzErr),
              businessIdOverride: bizA,
              userIdOverride: userA,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('run_detail_error_state')), findsOneWidget);
        expect(find.text('Access Denied'), findsOneWidget);
      },
    );
  });
}
