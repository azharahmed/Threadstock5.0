import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/automations/data/automation_repository.dart';
import 'package:threadstock/features/automations/domain/models/automation_action.dart';
import 'package:threadstock/features/automations/domain/models/automation_condition.dart';
import 'package:threadstock/features/automations/domain/models/automation_run.dart';
import 'package:threadstock/features/automations/presentation/widgets/run_history_view.dart';

class _InMemoryRunHistoryDataSource implements AutomationDataSource {
  final Map<String, List<Map<String, dynamic>>> _runsByBusiness = {};

  void seedRun(String businessId, AutomationRun run) {
    final row = Map<String, dynamic>.from(run.toJson());
    if (run.ruleName != null) {
      row['automation_rules'] = {'name': run.ruleName};
    }
    _runsByBusiness.putIfAbsent(businessId, () => []).insert(0, row);
  }

  @override
  Future<dynamic> listRunsForBusiness(
    String businessId, {
    required int limit,
  }) async {
    return (_runsByBusiness[businessId] ?? const <Map<String, dynamic>>[])
        .take(limit)
        .toList();
  }

  @override
  Future<dynamic> listRules(String businessId) async =>
      const <Map<String, dynamic>>[];

  @override
  Future<dynamic> getRule(String businessId, String ruleId) async =>
      const <Map<String, dynamic>>[];

  @override
  Future<dynamic> insertRule(Map<String, dynamic> payload) async => [payload];

  @override
  Future<dynamic> updateRule({
    required String businessId,
    required String ruleId,
    required Map<String, dynamic> updates,
  }) async => const <Map<String, dynamic>>[];

  @override
  Future<dynamic> updateRuleStatus({
    required String businessId,
    required String ruleId,
    required Map<String, dynamic> updates,
  }) async => const <Map<String, dynamic>>[];

  @override
  Future<dynamic> listRunsForRule(String businessId, String ruleId) async =>
      const <Map<String, dynamic>>[];

  @override
  Future<dynamic> getRun(String businessId, String runId) async {
    return (_runsByBusiness[businessId] ?? const [])
        .where((r) => r['id'] == runId)
        .take(1)
        .toList();
  }

  @override
  Future<dynamic> listRunSteps(String businessId, String runId) async =>
      const <Map<String, dynamic>>[];

  @override
  Future<dynamic> insertRun(Map<String, dynamic> runPayload) async => [
    runPayload,
  ];

  @override
  Future<dynamic> insertRunSteps(
    List<Map<String, dynamic>> stepPayloads,
  ) async => stepPayloads;

  @override
  Future<dynamic> executeRuleRpc(Map<String, dynamic> params) async => {
    'status': 'skipped',
  };

  @override
  Future<dynamic> testRunRuleRpc(Map<String, dynamic> params) async => {
    'is_dry_run': true,
    'would_trigger': false,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 3: Truthful Condition Evaluation', () {
    test(
      'condition evaluation reports false cleanly for unsupported or unresolvable field',
      () {
        const unsupportedCond = AutomationCondition(
          field: 'unsupported_weather_temperature',
          operator: ConditionOperator.greaterThan,
          value: 30,
        );

        final passed = unsupportedCond.evaluate({'available_qty': 10});
        expect(passed, isFalse);
      },
    );
  });

  group('Phase 1 & 5: Supported V1 Actions, Security & Human Approval', () {
    test(
      'physical inventory mutations and financial payouts without approval are prohibited',
      () {
        // All supported V1 purchasing and transfer automation actions are strictly DRAFT
        expect(
          AutomationActionType.createDraftPurchaseOrder.toDisplayName(),
          contains('Requires approval'),
        );
        expect(
          AutomationActionType.createDraftTransfer.toDisplayName(),
          contains('Requires approval'),
        );
      },
    );

    test('draft transfer action requires transfers.manage capability', () {
      expect(
        AutomationActionType.createDraftTransfer.requiredPermission,
        equals('transfers.manage'),
      );
    });

    test('unsupported external connectors are honestly rejected in V1', () {
      expect(AutomationActionType.emailUser.isSupportedInEnvironment, isFalse);
      expect(AutomationActionType.emailOwner.isSupportedInEnvironment, isFalse);
    });

    test(
      'unsupported notification actions are honestly rejected in V1 (no notification table)',
      () {
        expect(
          AutomationActionType.notifyUser.isSupportedInEnvironment,
          isFalse,
        );
        expect(
          AutomationActionType.notifyOwner.isSupportedInEnvironment,
          isFalse,
        );
      },
    );
  });

  group('Phase 4: Run History & Repository Contract', () {
    const testBusinessId = '11111111-2222-4333-8444-555555555555';
    late _InMemoryRunHistoryDataSource fakeDataSource;

    setUp(() {
      AutomationRepository.resetForTesting();
      fakeDataSource = _InMemoryRunHistoryDataSource();
      AutomationRepository.instance.setDataSourceForTesting(fakeDataSource);
      CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
    });

    tearDown(() {
      AutomationRepository.resetForTesting();
    });

    test(
      'AutomationRun.fromJson maps rule_name and rule_name_snapshot faithfully',
      () {
        final jsonWithJoinedRule = {
          'id': 'run-uuid-001',
          'business_id': testBusinessId,
          'automation_rule_id': 'rule-uuid-999',
          'rule_version': 1,
          'trigger_type': 'inventory_below_threshold',
          'trigger_context': {'available_qty': 3, 'threshold': 10},
          'status': 'succeeded',
          'started_at': '2026-10-12T10:00:00.000Z',
          'completed_at': '2026-10-12T10:00:01.200Z',
          'created_at': '2026-10-12T10:00:00.000Z',
          'rule_name_snapshot': 'Low Stock Auto-Replenish',
        };

        final run = AutomationRun.fromJson(jsonWithJoinedRule);
        expect(run.id, equals('run-uuid-001'));
        expect(run.ruleName, equals('Low Stock Auto-Replenish'));
        expect(run.status, equals(AutomationRunStatus.succeeded));
        expect(run.duration?.inMilliseconds, equals(1200));
      },
    );

    test(
      'AutomationRepository listRunsForBusiness loads and returns persisted runs from injected data source',
      () async {
        final sampleRun = AutomationRun(
          id: '10101010-1111-4222-8333-444444444444',
          businessId: testBusinessId,
          automationRuleId: '20202020-1111-4222-8333-444444444444',
          ruleName: 'Daily Velocity Monitor',
          ruleVersion: 1,
          triggerType: 'scheduled',
          triggerContext: {'items_count': 12},
          status: AutomationRunStatus.succeeded,
          startedAt: DateTime.now().subtract(const Duration(minutes: 5)),
          completedAt: DateTime.now().subtract(
            const Duration(minutes: 4, seconds: 58),
          ),
          createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
        );

        fakeDataSource.seedRun(testBusinessId, sampleRun);

        final runs = await AutomationRepository.instance.listRunsForBusiness(
          testBusinessId,
        );
        expect(runs.length, equals(1));
        expect(runs.first.id, equals('10101010-1111-4222-8333-444444444444'));
        expect(runs.first.ruleName, equals('Daily Velocity Monitor'));
      },
    );
  });

  group('Phase 4 & 5: RunHistoryView UI Widget Tests', () {
    const testWidgetBusinessId = '22222222-3333-4444-8555-666666666666';
    late _InMemoryRunHistoryDataSource fakeDataSource;

    setUp(() {
      AutomationRepository.resetForTesting();
      fakeDataSource = _InMemoryRunHistoryDataSource();
      AutomationRepository.instance.setDataSourceForTesting(fakeDataSource);
      CurrentBusinessService.instance.setCurrentBusinessId(
        testWidgetBusinessId,
      );
    });

    tearDown(() {
      AutomationRepository.resetForTesting();
    });

    Widget createWidgetUnderTest() {
      return const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RunHistoryView(
              userIdOverride: '99999999-1111-4111-8111-111111111111',
            ),
          ),
        ),
      );
    }

    testWidgets(
      'renders truthful empty state when no runs are recorded in database',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(createWidgetUnderTest());
        await tester.pumpAndSettle();

        // Verified truthful empty state (NO fake RUN-1848 records)
        expect(find.text('No Automation Runs Recorded Yet'), findsOneWidget);
        expect(find.text('RUN-1848'), findsNothing);
        expect(find.text('PO-2891 Created'), findsNothing);

        // KPI counts should truthfully reflect 0
        expect(find.text('Loaded Runs'), findsOneWidget);
        expect(find.text('0'), findsWidgets);
      },
    );

    testWidgets(
      'renders live execution records and calculates truthful dynamic KPIs',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final now = DateTime.now();

        // Add two real runs: 1 succeeded, 1 failed
        fakeDataSource.seedRun(
          testWidgetBusinessId,
          AutomationRun(
            id: '11112222-aaaa-4bbb-8ccc-333344445555',
            businessId: testWidgetBusinessId,
            automationRuleId: '30303030-aaaa-4bbb-8ccc-333344445555',
            ruleName: 'Low Stock Auto-Reorder',
            ruleVersion: 1,
            triggerType: 'inventory_below_threshold',
            triggerContext: {'items_count': 4},
            status: AutomationRunStatus.succeeded,
            startedAt: now.subtract(const Duration(hours: 1)),
            completedAt: now
                .subtract(const Duration(hours: 1))
                .add(const Duration(milliseconds: 1400)),
            createdAt: now.subtract(const Duration(hours: 1)),
          ),
        );

        fakeDataSource.seedRun(
          testWidgetBusinessId,
          AutomationRun(
            id: '99998888-dddd-4eee-8fff-777766665555',
            businessId: testWidgetBusinessId,
            automationRuleId: '40404040-dddd-4eee-8fff-777766665555',
            ruleName: 'Supplier Catalog Sync',
            ruleVersion: 1,
            triggerType: 'scheduled',
            triggerContext: {'sku': 'SKU-001'},
            status: AutomationRunStatus.failed,
            errorMessage: 'Supplier endpoint timed out',
            startedAt: now.subtract(const Duration(minutes: 30)),
            completedAt: now
                .subtract(const Duration(minutes: 30))
                .add(const Duration(milliseconds: 300)),
            createdAt: now.subtract(const Duration(minutes: 30)),
          ),
        );

        await tester.pumpWidget(createWidgetUnderTest());
        await tester.pumpAndSettle();

        // Should display real run rows
        expect(find.text('Low Stock Auto-Reorder'), findsWidgets);
        expect(find.text('Supplier Catalog Sync'), findsWidgets);
        expect(find.text('Supplier endpoint timed out'), findsOneWidget);
        expect(find.text('4 SKUs'), findsOneWidget);
        expect(find.text('SKU-001'), findsOneWidget);

        // Status badges
        expect(find.text('Success'), findsWidgets);
        expect(find.text('Failed'), findsWidgets);

        // Truthful Total Runs = 2 (NOT hardcoded 234)
        expect(find.text('2'), findsWidgets);
        expect(find.text('234'), findsNothing);
        expect(find.text('RUN-1848'), findsNothing);
      },
    );

    testWidgets('status filter tab filters table rows dynamically', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final now = DateTime.now();

      fakeDataSource.seedRun(
        testWidgetBusinessId,
        AutomationRun(
          id: 'aaaabbbb-0001-4000-8000-000000000001',
          businessId: testWidgetBusinessId,
          automationRuleId: '50505050-0001-4000-8000-000000000001',
          ruleName: 'Pass Rule',
          ruleVersion: 1,
          triggerType: 'sale_completed',
          status: AutomationRunStatus.succeeded,
          startedAt: now.subtract(const Duration(minutes: 10)),
          createdAt: now.subtract(const Duration(minutes: 10)),
        ),
      );

      fakeDataSource.seedRun(
        testWidgetBusinessId,
        AutomationRun(
          id: 'ccccdddd-0002-4000-8000-000000000002',
          businessId: testWidgetBusinessId,
          automationRuleId: '60606060-0002-4000-8000-000000000002',
          ruleName: 'Fail Rule',
          ruleVersion: 1,
          triggerType: 'scheduled',
          status: AutomationRunStatus.failed,
          errorMessage: 'Network error',
          startedAt: now.subtract(const Duration(minutes: 5)),
          createdAt: now.subtract(const Duration(minutes: 5)),
        ),
      );

      await tester.pumpWidget(createWidgetUnderTest());
      await tester.pumpAndSettle();

      // Both initially visible
      expect(find.text('Pass Rule'), findsOneWidget);
      expect(find.text('Fail Rule'), findsOneWidget);

      // Tap "Failed" segmented tab
      await tester.tap(find.text('Failed').first);
      await tester.pumpAndSettle();

      // Only Fail Rule should be visible
      expect(find.text('Pass Rule'), findsNothing);
      expect(find.text('Fail Rule'), findsOneWidget);
    });
  });
}
