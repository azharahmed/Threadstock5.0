import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/app/widgets/command_palette_dialog.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/automations/data/automation_repository.dart';
import 'package:threadstock/features/automations/domain/models/automation_action.dart';
import 'package:threadstock/features/automations/domain/models/automation_condition.dart';
import 'package:threadstock/features/automations/domain/models/automation_rule.dart';
import 'package:threadstock/features/automations/domain/models/automation_run.dart';
import 'package:threadstock/features/automations/domain/services/automation_ai_parser.dart';
import 'package:threadstock/features/automations/presentation/pages/automations_page.dart';
import 'package:threadstock/features/automations/presentation/widgets/create_automation_view.dart';
import 'package:threadstock/features/automations/presentation/widgets/low_stock_auto_reorder_view.dart';
import 'package:threadstock/features/automations/presentation/widgets/run_automation_dialog.dart';
import 'package:threadstock/features/automations/presentation/widgets/run_detail_view.dart';
import 'package:threadstock/features/automations/presentation/widgets/run_history_view.dart';

class _DismissalObserver extends NavigatorObserver {
  final List<Route<dynamic>> poppedRoutes = [];

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    poppedRoutes.add(route);
  }
}

class _Slice6FakeDataSource implements AutomationDataSource {
  Future<dynamic> Function(String businessId)? onListRules;
  Future<dynamic> Function(String businessId, String ruleId)? onGetRule;
  Future<dynamic> Function(Map<String, dynamic> payload)? onInsertRule;
  Future<dynamic> Function({
    required String businessId,
    required String ruleId,
    required Map<String, dynamic> updates,
  })?
  onUpdateRuleStatus;
  Future<dynamic> Function(Map<String, dynamic> params)? onExecuteRuleRpc;
  Future<dynamic> Function(Map<String, dynamic> params)? onTestRunRuleRpc;
  Future<dynamic> Function(String businessId, String runId)? onGetRun;
  Future<dynamic> Function(String businessId, String runId)? onListRunSteps;
  Future<dynamic> Function(String businessId, {required int limit})?
  onListRunsForBusiness;

  final List<Map<String, dynamic>> insertedRules = [];
  final List<Map<String, dynamic>> statusUpdates = [];
  final List<Map<String, dynamic>> executeCalls = [];
  final List<Map<String, dynamic>> previewCalls = [];

  @override
  Future<dynamic> listRules(String businessId) async =>
      onListRules != null ? await onListRules!(businessId) : const <dynamic>[];

  @override
  Future<dynamic> getRule(String businessId, String ruleId) async =>
      onGetRule != null
      ? await onGetRule!(businessId, ruleId)
      : const <dynamic>[];

  @override
  Future<dynamic> insertRule(Map<String, dynamic> payload) async {
    insertedRules.add(Map<String, dynamic>.from(payload));
    return onInsertRule != null ? await onInsertRule!(payload) : [payload];
  }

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
  }) async {
    statusUpdates.add({'business_id': businessId, 'id': ruleId, ...updates});
    return onUpdateRuleStatus != null
        ? await onUpdateRuleStatus!(
            businessId: businessId,
            ruleId: ruleId,
            updates: updates,
          )
        : const <dynamic>[];
  }

  @override
  Future<dynamic> listRunsForBusiness(
    String businessId, {
    required int limit,
  }) async => onListRunsForBusiness != null
      ? await onListRunsForBusiness!(businessId, limit: limit)
      : const <dynamic>[];

  @override
  Future<dynamic> getRun(String businessId, String runId) async =>
      onGetRun != null ? await onGetRun!(businessId, runId) : const <dynamic>[];

  @override
  Future<dynamic> listRunsForRule(String businessId, String ruleId) async =>
      const <dynamic>[];

  @override
  Future<dynamic> listRunSteps(String businessId, String runId) async =>
      onListRunSteps != null
      ? await onListRunSteps!(businessId, runId)
      : const <dynamic>[];

  @override
  Future<dynamic> insertRun(Map<String, dynamic> runPayload) async =>
      throw UnimplementedError();

  @override
  Future<dynamic> insertRunSteps(
    List<Map<String, dynamic>> stepPayloads,
  ) async => throw UnimplementedError();

  @override
  Future<dynamic> executeRuleRpc(Map<String, dynamic> params) async {
    executeCalls.add(Map<String, dynamic>.from(params));
    return onExecuteRuleRpc != null
        ? await onExecuteRuleRpc!(params)
        : const <String, dynamic>{};
  }

  @override
  Future<dynamic> testRunRuleRpc(Map<String, dynamic> params) async {
    previewCalls.add(Map<String, dynamic>.from(params));
    return onTestRunRuleRpc != null
        ? await onTestRunRuleRpc!(params)
        : const <String, dynamic>{};
  }
}

void main() {
  const bizA = '11111111-1111-4111-8111-111111111111';
  const userA = '99999999-1111-4111-8111-111111111111';
  const ruleA1 = 'aaaaaaaa-1111-4111-8111-111111111111';
  const ruleA2 = 'aaaaaaaa-2222-4111-8111-111111111111';
  const runFailedId = '10101010-1111-4111-8111-111111111111';
  const runFailedId2 = '10101010-2222-4111-8111-111111111111';
  const runNewId = '20202020-2222-4222-8222-222222222222';
  const locA = 'cccccccc-1111-4111-8111-111111111111';
  const supA = 'dddddddd-1111-4111-8111-111111111111';
  const varA = 'eeeeeeee-1111-4111-8111-111111111111';
  const locB = 'cccccccc-2222-4222-8222-222222222222';
  const locC = 'cccccccc-3333-4333-8333-333333333333';
  const foreignBiz = '22222222-2222-4222-8222-222222222222';
  const runChoices = AutomationParserContext(
    businessId: bizA,
    locations: [
      AutomationTenantEntity(
        id: locA,
        businessId: bizA,
        name: 'Main Warehouse',
      ),
      AutomationTenantEntity(id: locB, businessId: bizA, name: 'City Store'),
      AutomationTenantEntity(
        id: locC,
        businessId: bizA,
        name: 'Restricted Branch',
      ),
      AutomationTenantEntity(
        id: 'cccccccc-4444-4444-8444-444444444444',
        businessId: foreignBiz,
        name: 'Foreign Store',
      ),
    ],
    suppliers: [
      AutomationTenantEntity(
        id: supA,
        businessId: bizA,
        name: 'Silk Supply Co',
      ),
    ],
    variants: [
      AutomationTenantEntity(
        id: varA,
        businessId: bizA,
        name: 'Silk Dress / M',
        sku: 'SILK-M',
      ),
    ],
  );
  Map<String, dynamic> runReceipt(
    Map<String, dynamic> params, {
    String status = 'succeeded',
    String id = runNewId,
    bool duplicate = false,
  }) => {
    'run_id': id,
    'status': status,
    'attempt_number': params['p_is_retry'] == true ? 2 : 1,
    'retry_of_run_id': params['p_retry_of_run_id'],
    'idempotency_key': params['p_idempotency_key'],
    'duplicate_delivery': duplicate,
    'persisted': true,
    if (status == 'failed' && !duplicate) 'rolled_back': true,
    if (status == 'succeeded' && !duplicate)
      'action_results': [
        {
          'action_index': 0,
          'step_name': 'log_audit_event',
          'input_snapshot': {'type': 'log_audit_event'},
          'output_snapshot': {
            'audit_event': 'automation_executed',
            'rule_id': params['p_rule_id'],
            'run_id': id,
          },
        },
      ],
  };

  final runNow = find.byKey(const Key('inspector_run_now_button'));
  final confirmRun = find.byKey(const Key('run_now_confirm_button'));
  final availableQuantity = find.byKey(const Key('run_now_available_qty'));

  Future<void> openRunNow(WidgetTester tester) async {
    await tester.ensureVisible(runNow);
    await tester.tap(runNow);
    await tester.pumpAndSettle();
  }

  Future<void> submitQuantity(WidgetTester tester, String quantity) async {
    await openRunNow(tester);
    await tester.enterText(availableQuantity, quantity);
    await tester.tap(confirmRun);
    await tester.pumpAndSettle();
  }

  Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

  Widget wrapScrollable(Widget child) => MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );

  AutomationRule buildValidRule({
    String id = ruleA1,
    String businessId = bizA,
    AutomationRuleStatus status = AutomationRuleStatus.active,
  }) {
    final now = DateTime.utc(2026, 11, 22, 10, 0);
    return AutomationRule(
      id: id,
      businessId: businessId,
      name: 'Silk Low Stock Reorder',
      status: status,
      triggerType: AutomationTriggerType.inventoryBelowThreshold,
      triggerConfig: const {'threshold': 5},
      conditions: const [],
      actions: const [
        AutomationAction(
          type: AutomationActionType.createDraftPurchaseOrder,
          variantId: varA,
          supplierId: supA,
          destinationLocationId: locA,
          quantityUnits: 20,
        ),
      ],
      locationScope: const AutomationLocationScope(
        isAllLocations: false,
        locationIds: [locA],
        locationNames: ['Main Warehouse'],
      ),
      version: 1,
      createdAt: now,
      updatedAt: now,
    );
  }

  AutomationRun buildFailedRun({
    String id = runFailedId,
    String businessId = bizA,
    String? idempotencyKey = 'manual_key_001',
    String triggerType = 'inventory_below_threshold',
    AutomationRunStatus status = AutomationRunStatus.failed,
  }) {
    return AutomationRun(
      id: id,
      businessId: businessId,
      automationRuleId: ruleA1,
      ruleName: 'Silk Low Stock Reorder',
      ruleVersion: 1,
      triggerType: triggerType,
      triggerContext: const {'available_qty': 2},
      status: status,
      startedAt: DateTime.utc(2026, 11, 22, 9, 0),
      completedAt: DateTime.utc(2026, 11, 22, 9, 0, 2),
      createdAt: DateTime.utc(2026, 11, 22, 9, 0),
      errorCode: 'ERR_UPSTREAM',
      errorMessage: 'Supplier temporarily unavailable',
      idempotencyKey: idempotencyKey,
    );
  }

  void configureShellSession({Set<String>? permissions}) {
    final prefs = Directory.systemTemp.createTempSync('automation_shell_test_');
    AppPreferencesService.resetForTesting(businessId: bizA);
    AppPreferencesService.customPrefsFilePathForTesting = prefs.uri
        .resolve('preferences.json')
        .toFilePath();
    AuthService.instance.setAuthenticatedForTesting(
      user: User(
        id: userA,
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-11-23T00:00:00Z',
      ),
    );
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: permissions == null,
      permissions: permissions,
      businessId: bizA,
      userId: userA,
    );
    CurrentBusinessService.instance.setCurrentBusinessId(bizA);
    addTearDown(() {
      AutomationRepository.resetForTesting();
      AuthService.instance.resetForTesting();
      AuthorizationService.instance.resetForTesting();
      CurrentBusinessService.instance.resetForTesting();
      AppPreferencesService.resetForTesting();
      prefs.deleteSync(recursive: true);
    });
  }

  Finder breadcrumbTitle(String title) => find.descendant(
    of: find.byWidgetPredicate(
      (widget) =>
          widget is Row &&
          widget.children.whereType<Text>().any(
            (text) => text.data == 'Automations',
          ) &&
          widget.children.whereType<Icon>().any(
            (icon) => icon.icon == Icons.chevron_right_rounded,
          ),
    ),
    matching: find.text(title),
  );

  testWidgets(
    'keeps long history names and table columns aligned as width changes',
    (tester) async {
      const longName =
          'Seasonal replenishment for the embroidered evening collection';
      final run = buildFailedRun().toJson()
        ..['rule_name'] = longName
        ..['started_at'] = DateTime.now().toUtc().toIso8601String();
      final source = _Slice6FakeDataSource()
        ..onListRunsForBusiness = (_, {required limit}) async => [run];
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        wrapScrollable(
          RunHistoryView(
            repository: AutomationRepository(dataSource: source),
            businessIdOverride: bizA,
            userIdOverride: userA,
            onSelectRun: (_) {},
          ),
        ),
      );

      for (final width in [1426.0, 1083.0, 390.0]) {
        tester.view.physicalSize = Size(width, 893);
        await tester.pumpAndSettle();
        final table = find.byType(Table);
        final nameCell = find.descendant(
          of: table,
          matching: find.text(longName),
        );
        expect(nameCell, findsOneWidget);
        expect(
          tester.getTopLeft(nameCell).dx,
          tester.getTopLeft(find.text('Automation Name')).dx,
        );
        expect(tester.widget<Text>(nameCell).overflow, TextOverflow.ellipsis);
        expect(tester.takeException(), isNull);
      }
      expect(source.executeCalls, isEmpty);
    },
  );

  testWidgets('shell breadcrumb follows a run back to Rules Workspace', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1680, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    configureShellSession();

    final rule = buildValidRule().copyWith(
      name: 'Manual audit',
      triggerType: AutomationTriggerType.manualTest,
      triggerConfig: const {},
      actions: const [
        AutomationAction(type: AutomationActionType.logAuditEvent),
      ],
      locationScope: const AutomationLocationScope(),
    );
    final source = _Slice6FakeDataSource()
      ..onListRules = (business) async {
        expect(business, bizA);
        return [rule.toJson()];
      }
      ..onExecuteRuleRpc = (params) async {
        return runReceipt(params);
      }
      ..onGetRun = (business, runId) async {
        expect(business, bizA);
        expect(runId, runNewId);
        return [
          buildFailedRun(
            id: runId,
            triggerType: rule.triggerType.toDbString(),
            status: AutomationRunStatus.succeeded,
          ).toJson(),
        ];
      };
    AutomationRepository.instance.setDataSourceForTesting(source);

    await tester.pumpWidget(const MaterialApp(home: AppShell(initialIndex: 8)));
    await tester.pumpAndSettle();

    final page = find.byType(AutomationsPage);
    final workspaceTitle = find.descendant(
      of: page,
      matching: find.text('Rules Workspace'),
    );
    final createPage = find.byType(CreateAutomationView);
    expect(createPage, findsOneWidget);
    expect(breadcrumbTitle('Create Automation'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: createPage,
        matching: find.byIcon(Icons.arrow_back_rounded),
      ),
    );
    await tester.pumpAndSettle();
    expect(workspaceTitle, findsOneWidget);

    await openRunNow(tester);
    await tester.tap(confirmRun);
    await tester.pumpAndSettle();
    expect(find.byType(RunDetailView), findsOneWidget);

    final backToRules = find.text('Open Rules Workspace');
    await tester.ensureVisible(backToRules);
    await tester.tap(backToRules);
    await tester.pumpAndSettle();

    expect(find.byType(RunDetailView), findsNothing);
    expect(workspaceTitle, findsOneWidget);
    expect(breadcrumbTitle('Create Automation'), findsNothing);
    expect(breadcrumbTitle('Rules Workspace'), findsOneWidget);
    expect(find.text('Manual audit'), findsWidgets);
    expect(source.executeCalls, hasLength(1));
  });

  testWidgets('Run History opens an existing run without execution', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1680, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    configureShellSession(permissions: const {'settings.manage'});

    final rule = buildValidRule();
    final now = DateTime.now().toUtc();
    final savedRun = {
      ...buildFailedRun().toJson(),
      'started_at': now.subtract(const Duration(seconds: 2)).toIso8601String(),
      'completed_at': now.toIso8601String(),
    };
    final openedRuns = <String>[];
    final source = _Slice6FakeDataSource()
      ..onListRules = (business) async {
        expect(business, bizA);
        return [rule.toJson()];
      }
      ..onListRunsForBusiness = (business, {required limit}) async {
        expect(business, bizA);
        return [savedRun];
      }
      ..onGetRun = (business, runId) async {
        expect(business, bizA);
        openedRuns.add(runId);
        return [savedRun];
      };
    AutomationRepository.instance.setDataSourceForTesting(source);

    await tester.pumpWidget(const MaterialApp(home: AppShell(initialIndex: 8)));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(CreateAutomationView),
        matching: find.byIcon(Icons.arrow_back_rounded),
      ),
    );
    await tester.pumpAndSettle();
    expect(breadcrumbTitle('Rules Workspace'), findsOneWidget);

    final historyButton = find.widgetWithText(OutlinedButton, 'Run History');
    expect(historyButton, findsOneWidget);
    await tester.tap(historyButton);
    await tester.pumpAndSettle();
    expect(find.byType(RunHistoryView), findsOneWidget);
    expect(breadcrumbTitle('Run History'), findsOneWidget);

    final runLink = find.descendant(
      of: find.byType(RunHistoryView),
      matching: find.byTooltip('Open run details'),
    );
    await tester.ensureVisible(runLink);
    await tester.tap(runLink);
    await tester.pumpAndSettle();
    expect(find.byType(RunDetailView), findsOneWidget);
    expect(breadcrumbTitle('Run Details'), findsOneWidget);
    expect(openedRuns, orderedEquals([runFailedId]));
    expect(
      find.text('Run failed: Supplier temporarily unavailable'),
      findsOneWidget,
    );

    final backToRules = find.text('Open Rules Workspace');
    await tester.ensureVisible(backToRules);
    await tester.tap(backToRules);
    await tester.pumpAndSettle();
    expect(find.byType(RunDetailView), findsNothing);
    expect(breadcrumbTitle('Rules Workspace'), findsOneWidget);
    expect(find.text(rule.name), findsWidgets);
    expect(source.executeCalls, isEmpty);
    expect(source.previewCalls, isEmpty);
    expect(source.statusUpdates, isEmpty);
    expect(source.insertedRules, isEmpty);
  });

  testWidgets(
    'Escape closes only the command palette and preserves the selected run',
    (tester) async {
      tester.view.physicalSize = const Size(1680, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      configureShellSession();

      final now = DateTime.now().toUtc().toIso8601String();
      final row = {
        ...buildFailedRun().toJson(),
        'started_at': now,
        'completed_at': now,
      };
      final openedRuns = <String>[];
      final source = _Slice6FakeDataSource()
        ..onListRules = (_) async {
          return [buildValidRule().toJson()];
        }
        ..onListRunsForBusiness = (_, {required limit}) async {
          return [row];
        }
        ..onGetRun = (businessId, runId) async {
          expect(businessId, bizA);
          openedRuns.add(runId);
          return [row];
        };
      AutomationRepository.instance.setDataSourceForTesting(source);

      final observer = _DismissalObserver();
      const signIn = 'Underlying sign-in route';
      await tester.pumpWidget(
        MaterialApp(
          home: const Scaffold(body: Text(signIn)),
          initialRoute: '/automations',
          routes: {'/automations': (_) => const AppShell(initialIndex: 8)},
          navigatorObservers: [observer],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(CreateAutomationView),
          matching: find.byIcon(Icons.arrow_back_rounded),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Run History'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open run details'));
      await tester.pumpAndSettle();

      final detail = find.byType(RunDetailView);
      final selectedDetail = tester.state(detail);
      final workspaceRoute = ModalRoute.of(tester.element(detail));
      await tester.tap(find.byKey(const ValueKey('top_bar_search_action')));
      await tester.pumpAndSettle();
      final palette = find.byType(CommandPaletteDialog);
      final paletteRoute = ModalRoute.of(tester.element(palette));
      expect(find.text('Find a product'), findsOneWidget);
      final searchInput = find.descendant(
        of: palette,
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(searchInput).focusNode?.hasFocus, isTrue);
      await tester.enterText(searchInput, '23503');
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(observer.poppedRoutes, [paletteRoute]);
      expect(palette, findsNothing);
      expect(find.text(signIn), findsNothing);
      expect(find.byType(AppShell), findsOneWidget);
      expect(tester.state(detail), same(selectedDetail));
      expect(ModalRoute.of(tester.element(detail)), same(workspaceRoute));
      expect(breadcrumbTitle('Run Details'), findsOneWidget);
      expect(AuthService.instance.currentUser?.id, userA);
      expect(CurrentBusinessService.instance.currentBusinessId, bizA);
      expect(openedRuns, [runFailedId]);
      expect(source.executeCalls, isEmpty);
      expect(source.previewCalls, isEmpty);
      expect(source.statusUpdates, isEmpty);
      expect(source.insertedRules, isEmpty);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  group('Module 10 Stage 5', () {
    void desktop(WidgetTester tester) {
      tester.view.physicalSize = const Size(1550, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    Widget workspace(_Slice6FakeDataSource source) => wrap(
      AutomationsPage(
        initialMode: AutomationsViewMode.rulesWorkspace,
        repository: AutomationRepository(dataSource: source),
        businessIdOverride: bizA,
        userIdOverride: userA,
        userPermissionsOverride: const {'settings.manage'},
        isOwnerOverride: true,
        parserContextLoader: (_) async => runChoices,
        availableQuantityLoader: (_, _) async => null,
      ),
    );

    testWidgets('Run Now rejects a different key and preserves its own key', (
      tester,
    ) async {
      desktop(tester);
      final source = _Slice6FakeDataSource();
      source.onListRules = (_) async => [buildValidRule().toJson()];
      source.onExecuteRuleRpc = (params) async => {
        ...runReceipt(params),
        'idempotency_key': 'unrelated-key',
      };

      await tester.pumpWidget(workspace(source));
      await tester.pumpAndSettle();
      await submitQuantity(tester, '2');
      expect(find.textContaining('couldn’t confirm the run'), findsOneWidget);
      expect(find.byType(RunDetailView), findsNothing);
      final key = source.executeCalls.single['p_idempotency_key'];

      source.onExecuteRuleRpc = (_) async => throw const PostgrestException(
        message: 'duplicate key violates another unique constraint',
        code: '23505',
      );
      await submitQuantity(tester, '2');
      expect(source.executeCalls.last['p_idempotency_key'], key);
      expect(find.byType(RunDetailView), findsNothing);
      expect(find.textContaining('couldn’t confirm the run'), findsOneWidget);

      source.onExecuteRuleRpc = (params) async => {
        ...runReceipt(params, status: 'running', duplicate: true),
        'attempt_number': 2,
        'retry_of_run_id': runFailedId,
      };
      await submitQuantity(tester, '2');
      expect(source.executeCalls.last['p_idempotency_key'], key);
      expect(find.byType(RunDetailView), findsOneWidget);
      expect(find.textContaining('already recorded'), findsOneWidget);
      expect(find.text('Automation run completed.'), findsNothing);
    });

    testWidgets(
      'Retry requires the expected parent and evidence for conflict',
      (tester) async {
        desktop(tester);
        final source = _Slice6FakeDataSource();
        source.onExecuteRuleRpc = (params) async => {
          ...runReceipt(params),
          'retry_of_run_id': runFailedId2,
        };
        final opened = <String>[];
        await tester.pumpWidget(
          wrapScrollable(
            RunDetailView(
              selectedRun: buildFailedRun(),
              repository: AutomationRepository(dataSource: source),
              businessIdOverride: bizA,
              userIdOverride: userA,
              userPermissionsOverride: const {'settings.manage'},
              onSelectRelatedRun: opened.add,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final retry = find.byKey(const Key('run_detail_retry_button'));
        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('couldn’t confirm this retry'),
          findsOneWidget,
        );
        expect(opened, isEmpty);

        source.onExecuteRuleRpc = (_) async => throw const PostgrestException(
          message: 'duplicate key violates another unique constraint',
          code: '23505',
        );
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('couldn’t confirm this retry'),
          findsOneWidget,
        );
        expect(find.textContaining('already been retried'), findsNothing);
        expect(opened, isEmpty);

        source.onExecuteRuleRpc = (_) async => throw const PostgrestException(
          message:
              'duplicate key value violates unique constraint '
              '"uq_automation_runs_single_retry_per_parent"',
          code: '23505',
        );
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('already been retried once'),
          findsOneWidget,
        );
        expect(opened, isEmpty);

        source.onExecuteRuleRpc = (params) async =>
            runReceipt(params, duplicate: true);
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(opened, [runNewId]);
        expect(
          source.executeCalls.map((call) => call['p_idempotency_key']).toSet(),
          {'manual_key_001'},
        );
      },
    );

    testWidgets(
      'unconfirmed preview displays an error rather than eligibility',
      (tester) async {
        desktop(tester);
        final source = _Slice6FakeDataSource();
        var previewed = false;
        await tester.pumpWidget(
          wrap(
            CreateAutomationView(
              businessId: bizA,
              userId: userA,
              userPermissions: const ['settings.manage'],
              repository: AutomationRepository(dataSource: source),
              parserContextLoader: (_) async => runChoices,
              onTestRun: () => previewed = true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final response in <Map<String, dynamic>>[
          {'dry_run': false, 'persisted': true},
          {'trigger_matched': false},
          {'location_allowed': null},
        ]) {
          source.onTestRunRuleRpc = (_) async => {
            'dry_run': true,
            'persisted': false,
            'status': 'would_execute',
            'would_execute': true,
            'location_allowed': true,
            'trigger_matched': true,
            'conditions_passed': true,
            'has_unsupported_conditions': false,
            'has_invalid_actions': false,
            'condition_results': [],
            'proposed_actions': [
              {
                'type': 'log_audit_event',
                'is_supported': true,
                'is_complete': true,
                'is_executable': true,
              },
            ],
            'unsupported_actions': [],
            'incomplete_actions': [],
            'blocked_actions': [],
            ...response,
          };
          await tester.ensureVisible(find.text('Test Run'));
          await tester.tap(find.text('Test Run'));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('preview_confirm_button')));
          await tester.pumpAndSettle();
          expect(find.textContaining('Server preview failed'), findsOneWidget);
          expect(find.byType(AlertDialog), findsNothing);
          expect(previewed, isFalse);
        }
      },
    );

    testWidgets(
      'history shows only confirmed loaded totals and opens real detail',
      (tester) async {
        desktop(tester);
        final load = Completer<List<Map<String, dynamic>>>();
        final source = _Slice6FakeDataSource();
        source.onListRunsForBusiness = (_, {required limit}) => load.future;
        final opened = <String>[];
        await tester.pumpWidget(
          wrapScrollable(
            RunHistoryView(
              repository: AutomationRepository(dataSource: source),
              businessIdOverride: bizA,
              userIdOverride: userA,
              onSelectRun: opened.add,
            ),
          ),
        );
        expect(find.text('Loaded Runs'), findsNothing);
        expect(
          find.textContaining('No automation runs have executed yet'),
          findsNothing,
        );

        load.completeError(const SocketException('Connection closed'));
        await tester.pumpAndSettle();
        expect(find.text('Connection Interrupted'), findsOneWidget);
        expect(find.text('Loaded Runs'), findsNothing);
        expect(
          find.textContaining('No automation runs have executed yet'),
          findsNothing,
        );

        final now = DateTime.now().toUtc().toIso8601String();
        source.onListRunsForBusiness = (_, {required limit}) async => [
          {...buildFailedRun().toJson(), 'started_at': now},
          {
            ...buildFailedRun(
              id: runNewId,
              status: AutomationRunStatus.queued,
            ).toJson(),
            'started_at': now,
            'completed_at': null,
          },
        ];
        await tester.tap(find.byTooltip('Refresh History'));
        await tester.pumpAndSettle();

        expect(find.text('Loaded Runs'), findsOneWidget);
        expect(find.text('Trigger Input'), findsOneWidget);
        expect(find.text('Available: 2 units'), findsNWidgets(2));
        expect(
          find.text('2 loaded runs · 1 finished · 1 queued or running'),
          findsOneWidget,
        );
        expect(find.text('Export Unavailable'), findsOneWidget);
        expect(find.text('Insights Unavailable'), findsOneWidget);
        await tester.tap(find.byTooltip('Open run details').first);
        expect(opened.single, runFailedId);
        expect(source.executeCalls, isEmpty);
      },
    );

    testWidgets(
      'deferred controls leave saved schedule and failure policy intact',
      (tester) async {
        desktop(tester);
        await tester.pumpWidget(
          wrap(
            CreateAutomationView(
              businessId: bizA,
              userId: userA,
              userPermissions: const ['settings.manage'],
              initialRule: buildValidRule().copyWith(
                triggerType: AutomationTriggerType.scheduled,
                scheduleConfig: const AutomationScheduleConfig(
                  frequency: 'weekly',
                  time: '09:00',
                ),
                failurePolicy: const AutomationFailurePolicy(autoPause: true),
              ),
              repository: AutomationRepository(
                dataSource: _Slice6FakeDataSource(),
              ),
              parserContextLoader: (_) async => runChoices,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Unattended execution unavailable'), findsOneWidget);
        expect(
          find.text('Configured schedule: WEEKLY at 09:00'),
          findsOneWidget,
        );
        expect(find.text('Notifications unavailable'), findsOneWidget);
        expect(find.text('+ Add Recipient'), findsNothing);
        final pause = find
            .ancestor(
              of: find.text('Automatic failure pausing unavailable'),
              matching: find.byType(Row),
            )
            .at(1);
        final checkbox = tester.widget<Checkbox>(
          find.descendant(of: pause, matching: find.byType(Checkbox)),
        );
        expect(checkbox.value, isTrue);
        expect(checkbox.onChanged, isNull);
      },
    );

    testWidgets('clipboard confirmation waits for the platform write', (
      tester,
    ) async {
      desktop(tester);
      final written = Completer<void>();
      final writes = <Object?>[];
      var failWrite = false;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          writes.add(call.arguments);
          if (failWrite) throw PlatformException(code: 'clipboard_unavailable');
          await written.future;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.pumpWidget(
        wrapScrollable(
          RunDetailView(
            selectedRun: buildFailedRun(),
            repository: AutomationRepository(
              dataSource: _Slice6FakeDataSource(),
            ),
            businessIdOverride: bizA,
            userIdOverride: userA,
            userPermissionsOverride: const {'settings.manage'},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.content_copy_outlined));
      await tester.pump();
      expect(writes, [
        {'text': 'ERR_UPSTREAM'},
      ]);
      expect(find.textContaining('Copied ERR_UPSTREAM'), findsNothing);
      written.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('Copied ERR_UPSTREAM'), findsOneWidget);
      expect(
        find.textContaining('live retry/replay execution are unavailable'),
        findsNothing,
      );
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      failWrite = true;
      await tester.tap(find.byIcon(Icons.content_copy_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Couldn’t copy the error code.'), findsOneWidget);
      expect(find.textContaining('Copied ERR_UPSTREAM'), findsNothing);
    });
  });

  group('Module 10 Stage 3 — Correct States', () {
    const signIn = 'Sign In Again';
    const denied = 'Access Denied';
    const configuration = 'Automation Backend Not Configured';
    const connection = 'Connection Interrupted';
    const unknownRetry =
        'We couldn’t confirm this retry. Try again to check its outcome.';
    const unknownRun =
        'We couldn’t confirm the run. Try again with the same details to check its outcome.';
    final rule = buildValidRule().copyWith(
      name: 'Manual audit',
      triggerType: AutomationTriggerType.manualTest,
      triggerConfig: const {},
      actions: const [
        AutomationAction(type: AutomationActionType.logAuditEvent),
      ],
      locationScope: const AutomationLocationScope(),
    );
    final retryButton = find.byKey(const Key('run_detail_retry_button'));
    final errors = [
      (
        label: 'expired sign-in',
        error: const PostgrestException(
          code: 'PGRST301',
          message: 'JWT expired',
        ),
        title: signIn,
        runMessage: 'Sign in again before running this automation.',
        retryMessage: 'Sign in again before retrying this run.',
      ),
      (
        label: 'access denial',
        error: const PostgrestException(
          code: '42501',
          message: 'Permission denied',
        ),
        title: denied,
        runMessage: 'You don’t have permission to run this automation.',
        retryMessage: 'You don’t have permission to retry this run.',
      ),
      (
        label: 'backend configuration',
        error: const AutomationRepositoryException(
          kind: AutomationErrorKind.configuration,
          message: 'Automation service unavailable.',
        ),
        title: configuration,
        runMessage:
            'Automation is unavailable. Contact your administrator to check the setup.',
        retryMessage:
            'Automation is unavailable. Contact your administrator to check the setup.',
      ),
      (
        label: 'transport',
        error: const SocketException('Connection closed'),
        title: connection,
        runMessage: unknownRun,
        retryMessage: unknownRetry,
      ),
    ];

    void useDesktopSize(WidgetTester tester) {
      tester.view.physicalSize = const Size(1680, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    Widget workspace(_Slice6FakeDataSource source) => wrap(
      AutomationsPage(
        initialMode: AutomationsViewMode.rulesWorkspace,
        businessIdOverride: bizA,
        userIdOverride: userA,
        userPermissionsOverride: const {'settings.manage'},
        repository: AutomationRepository(dataSource: source),
      ),
    );

    for (final scenario in errors) {
      testWidgets('Rules Workspace identifies ${scenario.label}', (
        tester,
      ) async {
        useDesktopSize(tester);
        final source = _Slice6FakeDataSource()
          ..onListRules = (_) async => throw scenario.error;

        await tester.pumpWidget(workspace(source));
        await tester.pumpAndSettle();

        expect(find.text(scenario.title), findsOneWidget);
        expect(find.text('No Automation Rules Yet'), findsNothing);
      });

      testWidgets('Run History identifies ${scenario.label}', (tester) async {
        useDesktopSize(tester);
        final source = _Slice6FakeDataSource()
          ..onListRunsForBusiness = (_, {required limit}) async =>
              throw scenario.error;

        await tester.pumpWidget(
          wrapScrollable(
            RunHistoryView(
              repository: AutomationRepository(dataSource: source),
              businessIdOverride: bizA,
              userIdOverride: userA,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(scenario.title), findsOneWidget);
        expect(find.text('No Automation Runs Recorded Yet'), findsNothing);
      });

      testWidgets('Run Now identifies ${scenario.label} without navigation', (
        tester,
      ) async {
        useDesktopSize(tester);
        final source = _Slice6FakeDataSource()
          ..onListRules = (_) async {
            return [rule.toJson()];
          }
          ..onExecuteRuleRpc = (_) async => throw scenario.error;

        await tester.pumpWidget(workspace(source));
        await tester.pumpAndSettle();
        await openRunNow(tester);
        await tester.tap(confirmRun);
        await tester.pumpAndSettle();

        expect(find.text(scenario.runMessage), findsOneWidget);
        expect(find.byType(RunDetailView), findsNothing);
        expect(source.executeCalls, hasLength(1));
      });

      testWidgets('Retry Run identifies ${scenario.label} without navigation', (
        tester,
      ) async {
        useDesktopSize(tester);
        final source = _Slice6FakeDataSource()
          ..onExecuteRuleRpc = (_) async => throw scenario.error;
        var refreshed = false;
        String? navigatedTo;

        await tester.pumpWidget(
          wrapScrollable(
            RunDetailView(
              selectedRun: buildFailedRun(),
              repository: AutomationRepository(dataSource: source),
              businessIdOverride: bizA,
              userIdOverride: userA,
              userPermissionsOverride: const {'settings.manage'},
              onRetryRun: () => refreshed = true,
              onSelectRelatedRun: (id) => navigatedTo = id,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(retryButton);
        await tester.tap(retryButton);
        await tester.pumpAndSettle();

        expect(find.text(scenario.retryMessage), findsOneWidget);
        if (scenario.retryMessage != unknownRetry) {
          expect(find.text(unknownRetry), findsNothing);
        }
        expect(refreshed, isFalse);
        expect(navigatedTo, isNull);
        expect(
          source.executeCalls.single['p_idempotency_key'],
          'manual_key_001',
        );
        expect(source.executeCalls.single['p_retry_of_run_id'], runFailedId);
      });
    }

    testWidgets('Run History refresh recovers after a transport error', (
      tester,
    ) async {
      useDesktopSize(tester);
      final firstLoad = Completer<List<Map<String, dynamic>>>();
      final refresh = Completer<List<Map<String, dynamic>>>();
      var loads = 0;
      final source = _Slice6FakeDataSource()
        ..onListRunsForBusiness = (business, {required limit}) {
          expect(business, bizA);
          return ++loads == 1 ? firstLoad.future : refresh.future;
        };
      final loading = find.textContaining(
        'Loading automation execution history',
      );

      await tester.pumpWidget(
        wrapScrollable(
          RunHistoryView(
            repository: AutomationRepository(dataSource: source),
            businessIdOverride: bizA,
            userIdOverride: userA,
          ),
        ),
      );
      expect(loading, findsOneWidget);
      firstLoad.completeError(const SocketException('Connection closed'));
      await tester.pumpAndSettle();

      expect(find.text(connection), findsOneWidget);
      expect(loading, findsNothing);
      expect(find.text('No Automation Runs Recorded Yet'), findsNothing);

      await tester.tap(find.byTooltip('Refresh History'));
      await tester.pump();
      expect(loading, findsOneWidget);
      expect(find.text(connection), findsNothing);
      final now = DateTime.now().toUtc();
      refresh.complete([
        {
          ...buildFailedRun(status: AutomationRunStatus.succeeded).toJson(),
          'started_at': now
              .subtract(const Duration(seconds: 1))
              .toIso8601String(),
          'completed_at': now.toIso8601String(),
          'automation_rules': {'name': 'Recovered run'},
        },
      ]);
      await tester.pumpAndSettle();

      expect(loads, 2);
      expect(loading, findsNothing);
      expect(find.text(connection), findsNothing);
      expect(find.text('Recovered run'), findsOneWidget);
    });

    testWidgets(
      'persisted Skipped run shows no success and cannot be retried',
      (tester) async {
        useDesktopSize(tester);
        final source = _Slice6FakeDataSource()
          ..onListRules = (_) async {
            return [rule.toJson()];
          }
          ..onExecuteRuleRpc = (params) async {
            return runReceipt(params, status: 'skipped');
          }
          ..onGetRun = (business, runId) async {
            expect(business, bizA);
            expect(runId, runNewId);
            return [
              buildFailedRun(
                id: runId,
                status: AutomationRunStatus.skipped,
                triggerType: 'manual_test',
              ).toJson(),
            ];
          };

        await tester.pumpWidget(workspace(source));
        await tester.pumpAndSettle();
        await openRunNow(tester);
        await tester.tap(confirmRun);
        await tester.pumpAndSettle();

        expect(find.byType(RunDetailView), findsOneWidget);
        expect(
          find.textContaining('Automation run status: Skipped'),
          findsOneWidget,
        );
        expect(
          find.text('The rule didn’t match. No draft documents were created.'),
          findsOneWidget,
        );
        expect(find.textContaining('Automation run completed'), findsNothing);
        expect(tester.widget<ElevatedButton>(retryButton).onPressed, isNull);
        expect(source.executeCalls, hasLength(1));
      },
    );

    testWidgets('persisted Disabled and Archived rules have correct controls', (
      tester,
    ) async {
      useDesktopSize(tester);
      final source = _Slice6FakeDataSource()
        ..onListRules = (_) async => [
          rule
              .copyWith(
                name: 'Disabled rule',
                status: AutomationRuleStatus.disabled,
              )
              .toJson(),
          rule
              .copyWith(
                id: ruleA2,
                name: 'Archived rule',
                status: AutomationRuleStatus.archived,
              )
              .toJson(),
        ];
      final statusButton = find.byKey(
        const Key('inspector_toggle_status_button'),
      );

      await tester.pumpWidget(workspace(source));
      await tester.pumpAndSettle();

      expect(find.text('Status: Disabled • Version 1'), findsOneWidget);
      expect(tester.widget<ElevatedButton>(runNow).onPressed, isNull);
      expect(find.text('Resume Rule'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(statusButton).onPressed, isNotNull);

      await tester.tap(find.text('Archived rule'));
      await tester.pumpAndSettle();
      expect(find.text('Status: Archived • Version 1'), findsOneWidget);
      expect(tester.widget<ElevatedButton>(runNow).onPressed, isNull);
      expect(tester.widget<OutlinedButton>(statusButton).onPressed, isNull);
      expect(source.statusUpdates, isEmpty);
      expect(source.executeCalls, isEmpty);
    });

    testWidgets(
      'shell drops a pending run after same-session grant revocation',
      (tester) async {
        useDesktopSize(tester);
        configureShellSession(permissions: const {'settings.manage'});
        final response = Completer<Map<String, dynamic>>();
        final source = _Slice6FakeDataSource()
          ..onListRules = (_) async {
            return [rule.toJson()];
          }
          ..onExecuteRuleRpc = (_) => response.future;
        AutomationRepository.instance.setDataSourceForTesting(source);
        final hiddenRun = find.byType(RunDetailView);

        await tester.pumpWidget(
          const MaterialApp(home: AppShell(initialIndex: 8)),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(CreateAutomationView),
            matching: find.byIcon(Icons.arrow_back_rounded),
          ),
        );
        await tester.pumpAndSettle();
        await openRunNow(tester);
        await tester.tap(confirmRun);
        await tester.pump();
        expect(source.executeCalls, hasLength(1));
        expect(response.isCompleted, isFalse);

        AuthorizationService.instance.setPermissionsForTesting(
          permissions: const {},
          businessId: bizA,
          userId: userA,
        );
        await tester.pumpAndSettle();
        expect(AuthService.instance.currentUser?.id, userA);
        expect(CurrentBusinessService.instance.currentBusinessId, bizA);
        expect(
          find.text("You don't have permission to view Automations."),
          findsOneWidget,
        );
        expect(find.byType(AutomationsPage), findsNothing);

        response.complete(runReceipt(source.executeCalls.single));
        await tester.pumpAndSettle();

        expect(find.text('Access Restricted'), findsOneWidget);
        expect(find.byType(AutomationsPage), findsNothing);
        expect(hiddenRun, findsNothing);
        expect(runNow, findsNothing);
        expect(find.text('Automation run completed.'), findsNothing);
        expect(tester.takeException(), isNull);
        expect(source.executeCalls, hasLength(1));
      },
    );
  });

  group('Module 10 Stage 2 — Activation and transfer UI', () {
    testWidgets(
      'Save & Activate shows the invalid field and sends no write; Save Draft still works',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final ds = _Slice6FakeDataSource();
        final incomplete = buildValidRule(
          status: AutomationRuleStatus.draft,
        ).copyWith(triggerConfig: {});
        await tester.pumpWidget(
          wrap(
            CreateAutomationView(
              businessId: bizA,
              userId: userA,
              isOwner: true,
              initialRule: incomplete,
              repository: AutomationRepository(dataSource: ds),
              parserContextLoader: (_) async => runChoices,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final activate = find.byKey(const Key('save_and_activate_button'));
        await tester.ensureVisible(activate);
        await tester.tap(activate);
        await tester.pumpAndSettle();

        expect(ds.insertedRules, isEmpty);
        expect(
          find.text('Enter a stock threshold greater than zero.'),
          findsOneWidget,
        );

        await tester.tap(find.text('Understood'));
        await tester.pumpAndSettle();
        final draft = find.byKey(const Key('save_draft_button'));
        await tester.ensureVisible(draft);
        await tester.tap(draft);
        await tester.pumpAndSettle();

        expect(ds.insertedRules.single['status'], 'draft');
        expect(ds.insertedRules.single['id'], incomplete.id);
        expect(ds.insertedRules.single['trigger_config'], isEmpty);
      },
    );

    for (final status in [
      AutomationRuleStatus.draft,
      AutomationRuleStatus.paused,
    ]) {
      testWidgets(
        'existing ${status.name} rule shows the invalid field and sends no status write',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1200);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final rule = buildValidRule(
            status: status,
          ).copyWith(triggerConfig: {});
          final ds = _Slice6FakeDataSource()
            ..onListRules = (_) async {
              return [rule.toJson()];
            }
            ..onGetRule = (_, _) async => [rule.toJson()];
          await tester.pumpWidget(
            wrap(
              AutomationsPage(
                initialMode: AutomationsViewMode.rulesWorkspace,
                businessIdOverride: bizA,
                userIdOverride: userA,
                isOwnerOverride: true,
                repository: AutomationRepository(dataSource: ds),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final toggle = find.byKey(
            const Key('inspector_toggle_status_button'),
          );
          expect(
            find.text(
              status == AutomationRuleStatus.draft
                  ? 'Activate Rule'
                  : 'Resume Rule',
            ),
            findsOneWidget,
          );
          await tester.ensureVisible(toggle);
          await tester.tap(toggle);
          await tester.pumpAndSettle();

          expect(ds.statusUpdates, isEmpty);
          expect(
            find.textContaining('Enter a stock threshold greater than zero.'),
            findsOneWidget,
          );
        },
      );
    }

    for (final (label, allowed) in [
      ('both locations', {locA, locB}),
      ('source restricted', {locB}),
      ('destination restricted', {locA}),
    ]) {
      testWidgets('transfer confirmation respects $label', (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final auth = AuthorizationService.instance;
        auth.setPermissionsForTesting(
          permissions: {'settings.manage', 'transfers.manage'},
          locationScope: 'selected',
          assignedLocationIds: allowed,
          userId: userA,
          businessId: bizA,
        );
        addTearDown(auth.resetForTesting);

        final rule = buildValidRule().copyWith(
          triggerType: AutomationTriggerType.manualTest,
          triggerConfig: const {},
          locationScope: const AutomationLocationScope(),
          actions: const [
            AutomationAction(
              type: AutomationActionType.createDraftTransfer,
              sourceLocationId: locA,
              destinationLocationId: locB,
              variantId: varA,
              quantityUnits: 8,
            ),
          ],
        );
        final ds = _Slice6FakeDataSource()
          ..onListRules = (_) async {
            return [rule.toJson()];
          }
          ..onExecuteRuleRpc = (params) async => runReceipt(params);
        await tester.pumpWidget(
          wrap(
            AutomationsPage(
              initialMode: AutomationsViewMode.rulesWorkspace,
              businessIdOverride: bizA,
              userIdOverride: userA,
              repository: AutomationRepository(dataSource: ds),
              parserContextLoader: (_) async => runChoices,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await openRunNow(tester);
        final summary = find.text(
          'Create a draft transfer for 8 units of Silk Dress / M from Main Warehouse to City Store.',
        );
        if (allowed.length == 2) {
          expect(summary, findsOneWidget);
          expect(
            find.textContaining('Draft documents require approval'),
            findsOneWidget,
          );
          expect(availableQuantity, findsNothing);
          await tester.tap(confirmRun);
          await tester.pumpAndSettle();
          expect(ds.executeCalls.single['p_trigger_context'], isEmpty);
        } else {
          expect(summary, findsNothing);
          expect(
            find.textContaining('location saved on this rule is unavailable'),
            findsOneWidget,
          );
          expect(confirmRun, findsNothing);
          expect(ds.executeCalls, isEmpty);
        }
      });
    }
  });

  group('Module 10 Stage 1 Slice 6 — Server Preview & Save/Activate', () {
    testWidgets(
      'server preview accepts explicit available_qty & location_id for matching and nonmatching low-stock scenarios without inventing values, and resets on preview-only repository change',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final ds1 = _Slice6FakeDataSource();
        var forceAuthBlocked = false;
        ds1.onTestRunRuleRpc = (params) async {
          final ctx = params['p_trigger_context'] as Map<String, dynamic>;
          final qty = ctx['available_qty'] as num?;
          final loc = ctx['location_id'] as String?;
          final locAllowed = loc == locA;
          if (forceAuthBlocked) {
            return {
              'dry_run': true,
              'persisted': false,
              'status': 'blocked_authorization_or_entity',
              'would_execute': false,
              'location_allowed': locAllowed,
              'trigger_matched': true,
              'trigger_reason': null,
              'conditions_passed': true,
              'has_unsupported_conditions': false,
              'has_invalid_actions': false,
              'condition_results': [],
              'unsupported_actions': [],
              'incomplete_actions': [],
              'proposed_actions': [
                {
                  'type': 'create_draft_purchase_order',
                  'is_supported': true,
                  'is_complete': true,
                  'is_executable': false,
                  'blocked_reasons': ['caller_profile_missing'],
                },
              ],
              'blocked_actions': [
                {
                  'type': 'create_draft_purchase_order',
                  'blocked_reasons': ['caller_profile_missing'],
                },
              ],
            };
          }
          final triggerMatched = qty != null && qty < 5;
          final wouldExec = locAllowed && triggerMatched;
          return {
            'dry_run': true,
            'persisted': false,
            'status': wouldExec ? 'would_execute' : 'skipped',
            'would_execute': wouldExec,
            'location_allowed': locAllowed,
            'trigger_matched': triggerMatched,
            'trigger_reason': triggerMatched
                ? null
                : 'available_qty is not below trigger_config.threshold',
            'conditions_passed': true,
            'has_unsupported_conditions': false,
            'has_invalid_actions': false,
            'condition_results': [],
            'unsupported_actions': [],
            'incomplete_actions': [],
            'proposed_actions': [
              {
                'type': 'create_draft_purchase_order',
                'is_supported': true,
                'is_complete': true,
                'is_executable': true,
                'blocked_reasons': <String>[],
              },
            ],
            'blocked_actions': <dynamic>[],
          };
        };
        final repo1 = AutomationRepository(dataSource: ds1);
        final rule = buildValidRule(status: AutomationRuleStatus.draft);

        await tester.pumpWidget(
          wrap(
            CreateAutomationView(
              businessId: bizA,
              userId: userA,
              userPermissions: const ['settings.manage'],
              isOwner: false,
              initialRule: rule,
              repository: repo1,
              parserContextLoader: (_) async => const AutomationParserContext(
                businessId: bizA,
                locations: [
                  AutomationTenantEntity(
                    id: locA,
                    businessId: bizA,
                    name: 'Main Warehouse',
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final previewBtn = find.byKey(const Key('preview_run_button'));

        // 1. Matching valid scenario: status=would_execute, would_execute=true
        await tester.ensureVisible(previewBtn);
        await tester.tap(previewBtn);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('preview_available_qty_input')),
          '2',
        );
        await tester.tap(find.byKey(const Key('preview_confirm_button')));
        await tester.pumpAndSettle();

        expect(ds1.previewCalls.length, equals(1));
        final ctx1 =
            ds1.previewCalls.first['p_trigger_context'] as Map<String, dynamic>;
        expect(ctx1['simulated_preview'], isTrue);
        expect(ctx1['available_qty'], equals(2));
        expect(ctx1['location_id'], equals(locA));
        expect(find.textContaining('would_execute: true'), findsOneWidget);
        expect(find.textContaining('status=would_execute'), findsOneWidget);
        expect(
          find.textContaining('Simulated Preview Inputs:'),
          findsOneWidget,
        );
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();

        // 2. Unmet trigger with valid actions: status=skipped, trigger_matched=false, truthful trigger_reason, NO invented action block
        await tester.tap(previewBtn);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('preview_available_qty_input')),
          '50',
        );
        await tester.tap(find.byKey(const Key('preview_confirm_button')));
        await tester.pumpAndSettle();

        expect(ds1.previewCalls.length, equals(2));
        expect(find.textContaining('would_execute: false'), findsOneWidget);
        expect(find.textContaining('status=skipped'), findsOneWidget);
        expect(find.textContaining('trigger_matched=false'), findsOneWidget);
        expect(
          find.textContaining(
            'available_qty is not below trigger_config.threshold',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('blocked_actions'), findsNothing);
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();

        // 3. Separate genuine authorization/entity-blocked scenario
        forceAuthBlocked = true;
        await tester.tap(previewBtn);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('preview_available_qty_input')),
          '2',
        );
        await tester.tap(find.byKey(const Key('preview_confirm_button')));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('status=blocked_authorization_or_entity'),
          findsOneWidget,
        );
        expect(find.textContaining('blocked_actions (1)'), findsOneWidget);
        expect(
          find.textContaining('blocked_reasons: caller_profile_missing'),
          findsAtLeastNWidgets(1),
        );
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        forceAuthBlocked = false;

        // 4. Preview-only repository change resets _isPreviewing & discards late completion
        final staleCompleter = Completer<Map<String, dynamic>>();
        ds1.onTestRunRuleRpc = (_) => staleCompleter.future;
        await tester.tap(previewBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('preview_confirm_button')));
        await tester.pump();
        expect(find.text('Previewing...'), findsOneWidget);

        // Swap repository ONLY (same businessId, userId, initialRule)
        final ds2 = _Slice6FakeDataSource();
        final repo2 = AutomationRepository(dataSource: ds2);
        await tester.pumpWidget(
          wrap(
            CreateAutomationView(
              businessId: bizA,
              userId: userA,
              userPermissions: const ['settings.manage'],
              isOwner: false,
              initialRule: rule,
              repository: repo2,
              parserContextLoader: (_) async =>
                  const AutomationParserContext(businessId: bizA),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Busy state must be reset immediately
        expect(find.text('Test Run'), findsOneWidget);
        expect(find.text('Previewing...'), findsNothing);

        // Stale completion from repo1 must not open preview dialog
        staleCompleter.complete({
          'dry_run': true,
          'persisted': false,
          'status': 'skipped',
          'would_execute': false,
          'location_allowed': true,
          'trigger_matched': false,
          'trigger_reason': 'Missing available quantity',
          'conditions_passed': true,
          'has_unsupported_conditions': false,
          'has_invalid_actions': false,
          'condition_results': [],
          'proposed_actions': [
            {
              'type': 'log_audit_event',
              'is_supported': true,
              'is_complete': true,
              'is_executable': true,
            },
          ],
          'unsupported_actions': [],
          'incomplete_actions': [],
          'blocked_actions': [],
        });
        await tester.pumpAndSettle();
        expect(
          find.text('Authoritative Server Preview (Dry Run)'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Save & Activate persists active rule for authorized user and blocks unauthorized user',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final ds = _Slice6FakeDataSource();
        final repo = AutomationRepository(dataSource: ds);
        final rule = buildValidRule(status: AutomationRuleStatus.draft);
        var activatedCallbackFired = false;

        await tester.pumpWidget(
          wrap(
            CreateAutomationView(
              businessId: bizA,
              userId: userA,
              userPermissions: const <String>[],
              isOwner: false,
              initialRule: rule,
              repository: repo,
              parserContextLoader: (_) async =>
                  const AutomationParserContext(businessId: bizA),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final btn = find.byKey(const Key('save_and_activate_button'));
        await tester.ensureVisible(btn);
        await tester.tap(btn);
        await tester.pumpAndSettle();
        expect(ds.insertedRules, isEmpty);

        await tester.pumpWidget(
          wrap(
            CreateAutomationView(
              businessId: bizA,
              userId: userA,
              userPermissions: const ['settings.manage'],
              isOwner: false,
              initialRule: rule,
              repository: repo,
              parserContextLoader: (_) async =>
                  const AutomationParserContext(businessId: bizA),
              onSaveAndActivate: () => activatedCallbackFired = true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(btn);
        await tester.tap(btn);
        await tester.pumpAndSettle();

        expect(ds.insertedRules.length, equals(1));
        expect(ds.insertedRules.first['status'], equals('active'));
        expect(activatedCallbackFired, isTrue);
      },
    );
  });

  group('Module 10 Stage 1 Slice 6 — Run Now, Canonical Key, Malformed & Refresh', () {
    testWidgets(
      'can safely resubmit a previous quantity when recorded stock changes after a timeout',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1100);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        final rule = buildValidRule();
        var stock = 2;
        final ds = _Slice6FakeDataSource()
          ..onListRules = (_) async {
            return [rule.toJson()];
          }
          ..onExecuteRuleRpc = (_) async =>
              throw const AutomationRepositoryException(
                kind: AutomationErrorKind.transport,
                message: 'Connection timed out',
              );
        await tester.pumpWidget(
          wrap(
            AutomationsPage(
              initialMode: AutomationsViewMode.rulesWorkspace,
              repository: AutomationRepository(dataSource: ds),
              businessIdOverride: bizA,
              userIdOverride: userA,
              isOwnerOverride: true,
              parserContextLoader: (_) async => runChoices,
              availableQuantityLoader: (_, _) async => stock,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await openRunNow(tester);
        expect(find.text('2 units · Recorded stock'), findsOneWidget);
        await tester.tap(confirmRun);
        await tester.pumpAndSettle();

        stock = 3;
        await openRunNow(tester);
        expect(find.text('3 units · Recorded stock'), findsOneWidget);
        await tester.tap(find.text('Use quantity from previous attempt'));
        await tester.pumpAndSettle();
        expect(find.text('2 units · Previous attempt'), findsOneWidget);
        await tester.tap(confirmRun);
        await tester.pumpAndSettle();
        expect(ds.executeCalls, hasLength(2));
        expect(ds.executeCalls[1], equals(ds.executeCalls[0]));
      },
    );

    testWidgets(
      'a late automatic Last Run refresh cannot replace a new business',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1100);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        final rule = buildValidRule();
        final newer = buildValidRule(
          id: ruleA2,
          businessId: foreignBiz,
        ).copyWith(name: 'New Business Rule');
        final lateRules = Completer<List<Map<String, dynamic>>>();
        var reads = 0;
        final ds = _Slice6FakeDataSource()
          ..onListRules = (business) async {
            if (business == foreignBiz) return [newer.toJson()];
            if (++reads == 1) return [rule.toJson()];
            return lateRules.future;
          }
          ..onGetRun = (_, _) async {
            return [
              buildFailedRun(
                id: runNewId,
                status: AutomationRunStatus.succeeded,
              ).toJson(),
            ];
          }
          ..onExecuteRuleRpc = (params) async => runReceipt(params);
        final repo = AutomationRepository(dataSource: ds);
        Widget page(String business) => wrap(
          AutomationsPage(
            initialMode: AutomationsViewMode.rulesWorkspace,
            repository: repo,
            businessIdOverride: business,
            userIdOverride: userA,
            isOwnerOverride: true,
            parserContextLoader: (_) async => runChoices,
            availableQuantityLoader: (_, _) async => 2,
          ),
        );
        await tester.pumpWidget(page(bizA));
        await tester.pumpAndSettle();
        await openRunNow(tester);
        await tester.tap(confirmRun);
        await tester.pumpAndSettle();
        expect(reads, 2);
        await tester.tap(find.text('Open Rules Workspace'));
        await tester.pump();
        await tester.pumpWidget(page(foreignBiz));
        await tester.pumpAndSettle();
        expect(find.text('New Business Rule'), findsWidgets);
        final time = DateTime.utc(2026, 11, 23, 8, 15);
        lateRules.complete([rule.copyWith(lastRunAt: time).toJson()]);
        await tester.pumpAndSettle();
        expect(find.text('New Business Rule'), findsWidgets);
        expect(find.text(time.toIso8601String()), findsNothing);
      },
    );

    testWidgets('confirms readable low-stock details, validates quantity, '
        'blocks duplicate taps and refreshes Last Run after execution', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final timestamp = DateTime.utc(2026, 11, 23, 7, 24, 35, 913, 736);
      var rule = buildValidRule().copyWith(
        triggerConfig: const {
          'threshold': 5,
          'variant_id': varA,
          'location_id': locA,
        },
      );
      var ruleReads = 0;
      final response = Completer<Map<String, dynamic>>();
      final ds = _Slice6FakeDataSource()
        ..onListRules = (_) async {
          ruleReads++;
          return [rule.toJson()];
        }
        ..onExecuteRuleRpc = (_) {
          return response.future;
        }
        ..onGetRun = (_, _) async => [
          buildFailedRun(
            id: runNewId,
            status: AutomationRunStatus.succeeded,
          ).toJson(),
        ];
      await tester.pumpWidget(
        wrap(
          AutomationsPage(
            initialMode: AutomationsViewMode.rulesWorkspace,
            repository: AutomationRepository(dataSource: ds),
            businessIdOverride: bizA,
            userIdOverride: userA,
            isOwnerOverride: true,
            parserContextLoader: (_) async => runChoices,
            availableQuantityLoader: (variant, location) async {
              expect(variant, varA);
              expect(location, locA);
              return null;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Never run'), findsOneWidget);

      await openRunNow(tester);
      final dialog = find.byType(AlertDialog);
      expect(
        find.descendant(
          of: dialog,
          matching: find.text('Silk Dress / M · SKU SILK-M'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text('Main Warehouse')),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          '20 units of Silk Dress / M from Silk Supply Co for delivery to Main Warehouse',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Draft documents require approval'),
        findsOneWidget,
      );
      expect(find.textContaining('JSON'), findsNothing);
      expect(find.text(varA), findsNothing);

      await tester.tap(confirmRun);
      await tester.pumpAndSettle();
      expect(find.text('Enter a quantity.'), findsOneWidget);
      for (final bad in ['-1', '2.5', 'many', '2147483648']) {
        await tester.enterText(availableQuantity, bad);
        await tester.tap(confirmRun);
        await tester.pumpAndSettle();
        expect(find.textContaining('Enter a whole number'), findsOneWidget);
      }
      expect(ds.executeCalls, isEmpty);
      expect(ds.previewCalls, isEmpty);

      await tester.enterText(availableQuantity, '2');
      await tester.tap(confirmRun);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.widget<ElevatedButton>(runNow).onPressed, isNull);
      await tester.tap(runNow);
      await tester.pump();
      expect(ds.executeCalls, hasLength(1));
      expect(ds.executeCalls.single['p_dry_run'], false);
      expect(ds.executeCalls.single['p_trigger_context'], {
        'available_qty': 2,
        'location_id': locA,
        'variant_id': varA,
      });

      rule = rule.copyWith(lastRunAt: timestamp, lastRunStatus: 'succeeded');
      response.complete(runReceipt(ds.executeCalls.single));
      await tester.pumpAndSettle();
      expect(ruleReads, 2);
      await tester.tap(find.text('Open Rules Workspace'));
      await tester.pumpAndSettle();
      expect(find.text(timestamp.toIso8601String()), findsOneWidget);
      expect(find.text('Never run'), findsNothing);
      expect(ds.executeCalls, hasLength(1));
    });

    testWidgets('limits location choices and uses a verified zero without '
        'accepting a late balance for another location', (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final auth = AuthorizationService.instance;
      auth.setPermissionsForTesting(
        permissions: {'settings.manage', 'purchasing.manage'},
        locationScope: 'selected',
        assignedLocationIds: {locA, locB},
        userId: userA,
        businessId: bizA,
      );
      addTearDown(auth.resetForTesting);
      final oldBalance = Completer<int?>();
      final lookups = <String>[];
      final rule = buildValidRule().copyWith(
        locationScope: const AutomationLocationScope(isAllLocations: true),
      );
      final ds = _Slice6FakeDataSource()
        ..onListRules = (_) async {
          return [rule.toJson()];
        }
        ..onExecuteRuleRpc = (params) async => runReceipt(params);
      await tester.pumpWidget(
        wrap(
          AutomationsPage(
            initialMode: AutomationsViewMode.rulesWorkspace,
            repository: AutomationRepository(dataSource: ds),
            businessIdOverride: bizA,
            userIdOverride: userA,
            userPermissionsOverride: const {'settings.manage'},
            parserContextLoader: (_) async => runChoices,
            availableQuantityLoader: (_, location) {
              lookups.add(location);
              return location == locA ? oldBalance.future : Future.value(0);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await openRunNow(tester);
      final location = find.byKey(const Key('run_now_location'));
      await tester.tap(location);
      await tester.pumpAndSettle();
      expect(find.text('Restricted Branch'), findsNothing);
      expect(find.text('Foreign Store'), findsNothing);
      await tester.tap(find.text('Main Warehouse').last);
      await tester.pumpAndSettle();
      expect(find.text('Checking available stock…'), findsOneWidget);
      expect(tester.widget<FilledButton>(confirmRun).onPressed, isNull);

      await tester.tap(location);
      await tester.pumpAndSettle();
      await tester.tap(find.text('City Store').last);
      await tester.pumpAndSettle();
      expect(find.text('0 units · Recorded stock'), findsOneWidget);
      expect(availableQuantity, findsNothing);
      oldBalance.complete(17);
      await tester.pumpAndSettle();
      expect(find.text('17 units · Recorded stock'), findsNothing);
      expect(lookups, [locA, locB]);
      await tester.tap(confirmRun);
      await tester.pumpAndSettle();
      expect(ds.executeCalls.single['p_trigger_context'], {
        'available_qty': 0,
        'location_id': locB,
        'variant_id': varA,
      });
    });

    testWidgets(
      'a confirmed retry reloads the inspector using the persisted result',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        final timestamp = DateTime.utc(2026, 11, 23, 8, 15);
        var rule = buildValidRule();
        var listCalls = 0;
        final ds = _Slice6FakeDataSource()
          ..onListRules = (_) async {
            listCalls++;
            return [rule.toJson()];
          }
          ..onExecuteRuleRpc = (params) async {
            final isRetry = params['p_is_retry'] == true;
            if (isRetry) {
              rule = rule.copyWith(
                lastRunAt: timestamp,
                lastRunStatus: 'succeeded',
              );
            }
            return runReceipt(
              params,
              id: isRetry ? runNewId : runFailedId,
              status: isRetry ? 'succeeded' : 'failed',
            );
          }
          ..onGetRun = (_, id) async => [
            buildFailedRun(
              id: id,
              status: id == runFailedId
                  ? AutomationRunStatus.failed
                  : AutomationRunStatus.succeeded,
            ).toJson(),
          ];
        await tester.pumpWidget(
          wrap(
            AutomationsPage(
              initialMode: AutomationsViewMode.rulesWorkspace,
              repository: AutomationRepository(dataSource: ds),
              businessIdOverride: bizA,
              userIdOverride: userA,
              isOwnerOverride: true,
              parserContextLoader: (_) async => runChoices,
              availableQuantityLoader: (_, _) async => 2,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await openRunNow(tester);
        await tester.tap(confirmRun);
        await tester.pumpAndSettle();
        expect(listCalls, 2);
        expect(
          find.text(
            'The run failed. Any changes from this run were rolled back.',
          ),
          findsOneWidget,
        );
        final retry = find.byKey(const Key('run_detail_retry_button'));
        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(ds.executeCalls.last['p_retry_of_run_id'], runFailedId);
        expect(ds.executeCalls.last['p_idempotency_key'], 'manual_key_001');
        expect(listCalls, 3);
        await tester.tap(find.text('Open Rules Workspace'));
        await tester.pumpAndSettle();
        expect(find.text(timestamp.toIso8601String()), findsOneWidget);
      },
    );

    testWidgets(
      'a changed business dismisses the form and suppresses an unfinished lookup',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        final choices = Completer<AutomationParserContext>();
        final ds = _Slice6FakeDataSource()
          ..onListRules = (business) async => [
            buildValidRule(businessId: business).toJson(),
          ];
        final repo = AutomationRepository(dataSource: ds);
        Widget page(String business) => wrap(
          AutomationsPage(
            initialMode: AutomationsViewMode.rulesWorkspace,
            repository: repo,
            businessIdOverride: business,
            userIdOverride: userA,
            isOwnerOverride: true,
            parserContextLoader: (_) => choices.future,
            availableQuantityLoader: (_, _) async =>
                throw StateError('Unexpected stock lookup'),
          ),
        );

        await tester.pumpWidget(page(bizA));
        await tester.pumpAndSettle();
        await tester.tap(runNow);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(AlertDialog), findsOneWidget);

        await tester.pumpWidget(page(foreignBiz));
        await tester.pumpAndSettle();
        choices.complete(runChoices);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Silk Supply Co'), findsNothing);
        expect(ds.executeCalls, isEmpty);
      },
    );

    testWidgets(
      'a manual activity rule uses its empty event contract with no quantity or lookup',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final rule = buildValidRule().copyWith(
          triggerType: AutomationTriggerType.manualTest,
          triggerConfig: const {},
          actions: const [
            AutomationAction(type: AutomationActionType.logAuditEvent),
          ],
          locationScope: const AutomationLocationScope(),
        );
        final ds = _Slice6FakeDataSource()
          ..onListRules = (_) async {
            return [rule.toJson()];
          }
          ..onExecuteRuleRpc = (params) async => runReceipt(params);
        await tester.pumpWidget(
          wrap(
            AutomationsPage(
              initialMode: AutomationsViewMode.rulesWorkspace,
              repository: AutomationRepository(dataSource: ds),
              businessIdOverride: bizA,
              userIdOverride: userA,
              isOwnerOverride: true,
              parserContextLoader: (_) async =>
                  throw StateError('Unexpected entity lookup'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await openRunNow(tester);
        expect(find.text('Record an activity log entry.'), findsOneWidget);
        expect(availableQuantity, findsNothing);
        await tester.tap(confirmRun);
        await tester.pumpAndSettle();
        expect(ds.executeCalls.single['p_trigger_context'], isEmpty);
        expect(ds.executeCalls.single['p_trigger_type'], 'manual_test');
      },
    );

    testWidgets(
      'Run Now retains the key on transport and malformed responses and normalizes equivalent quantities',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final activeRule = buildValidRule(status: AutomationRuleStatus.active);
        final ds = _Slice6FakeDataSource();
        ds.onListRules = (_) async => [activeRule.toJson()];
        ds.onGetRun = (_, runId) async => [
          buildFailedRun(
            id: runId,
            status: AutomationRunStatus.succeeded,
          ).toJson(),
        ];
        ds.onListRunSteps = (_, _) async => const <dynamic>[];
        final repo = AutomationRepository(dataSource: ds);

        await tester.pumpWidget(
          wrap(
            AutomationsPage(
              initialMode: AutomationsViewMode.rulesWorkspace,
              repository: repo,
              businessIdOverride: bizA,
              userIdOverride: userA,
              userPermissionsOverride: const {'settings.manage'},
              isOwnerOverride: true,
              parserContextLoader: (_) async => runChoices,
              availableQuantityLoader: (_, _) async => null,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Transport error retains idempotency key
        ds.onExecuteRuleRpc = (_) async {
          throw const AutomationRepositoryException(
            kind: AutomationErrorKind.transport,
            message: 'Connection timed out',
          );
        };
        await submitQuantity(tester, '2');
        expect(ds.executeCalls.length, equals(1));
        final originalKey =
            ds.executeCalls.first['p_idempotency_key'] as String;

        // 2. Uncertain responses MUST NOT announce success, MUST NOT navigate, and MUST retain originalKey:
        final uncertainPayloads = <Map<String, dynamic>>[
          const {
            'status': 'failed',
            'persisted': true,
          }, // failed-without-run_id
          const {'rolled_back': true}, // rolled_back-only
          const {
            'status': 'succeeded',
            'duplicate_delivery': true,
          }, // incomplete duplicate delivery (missing run_id & persisted)
          const {
            'run_id': runNewId,
            'status': 'succeeded',
            'persisted': false,
          }, // contradictory persisted=false with status=succeeded
          const {
            'run_id': runNewId,
            'status': 'succeeded',
            'persisted': true,
            'rolled_back': true,
          }, // contradictory rolled_back=true with status=succeeded
          const {
            'status': 'rejected_inactive',
            'persisted': true,
          }, // contradictory persisted=true with rejected_inactive
        ];

        var expectedCallCount = 1;
        for (final badPayload in uncertainPayloads) {
          ds.onExecuteRuleRpc = (_) async => badPayload;
          await submitQuantity(tester, '02');
          expectedCallCount++;
          expect(ds.executeCalls.length, equals(expectedCallCount));
          expect(
            ds.executeCalls.last['p_idempotency_key'],
            equals(originalKey),
          );
          expect(find.byType(RunDetailView), findsNothing);
          expect(
            find.textContaining('We couldn’t confirm the run.'),
            findsOneWidget,
          );
        }

        // 3. A different stock quantity has its own key.
        ds.onExecuteRuleRpc = (params) async => {
          'status': 'rejected_inactive',
          'persisted': false,
          'rule_id': ruleA1,
          'rule_status': 'paused',
          'idempotency_key': params['p_idempotency_key'],
        };
        await submitQuantity(tester, '3');
        expectedCallCount++;
        expect(ds.executeCalls.length, equals(expectedCallCount));
        expect(
          ds.executeCalls.last['p_idempotency_key'],
          isNot(equals(originalKey)),
        );

        // 4. The original quantity still resolves to the original run.
        ds.onExecuteRuleRpc = (params) async =>
            runReceipt(params, duplicate: true);
        await submitQuantity(tester, '2');
        expectedCallCount++;
        expect(ds.executeCalls.length, equals(expectedCallCount));
        expect(ds.executeCalls.last['p_idempotency_key'], equals(originalKey));
        expect(find.byType(RunDetailView), findsOneWidget);
      },
    );

    testWidgets('explains a rule that needs unsupported manual inputs', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      final rule = buildValidRule().copyWith(
        triggerType: AutomationTriggerType.saleCompleted,
        conditions: const [
          AutomationCondition(
            field: 'sales_channel',
            operator: ConditionOperator.equals,
            value: 'store',
          ),
        ],
      );
      final ds = _Slice6FakeDataSource()
        ..onListRules = (_) async => [rule.toJson()];
      await tester.pumpWidget(
        wrap(
          AutomationsPage(
            initialMode: AutomationsViewMode.rulesWorkspace,
            repository: AutomationRepository(dataSource: ds),
            businessIdOverride: bizA,
            userIdOverride: userA,
            isOwnerOverride: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await openRunNow(tester);
      expect(
        find.text(
          'This rule uses conditions that aren’t available in Run Now.',
        ),
        findsOneWidget,
      );
      expect(confirmRun, findsNothing);
      expect(ds.executeCalls, isEmpty);
    });

    testWidgets('keeps the confirmation usable on a narrow screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 650);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      Map<String, dynamic>? confirmedContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () async {
                  confirmedContext = await showDialog<Map<String, dynamic>>(
                    context: context,
                    builder: (_) => RunAutomationDialog(
                      rule: buildValidRule(),
                      loadChoices: () async => runChoices,
                      loadAvailableQuantity: (_, _) async => null,
                      hasLocationAccess: (id) => id == locA,
                      isCurrent: () => true,
                    ),
                  );
                },
                child: const Text('Open form'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open form'));
      await tester.pumpAndSettle();
      final title = find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Run Automation'),
          )
          .first;
      final summary = find.text('If the rule matches');
      final cancel = find.widgetWithText(TextButton, 'Cancel');
      expect(tester.getTopLeft(title).dx, tester.getTopLeft(summary).dx);
      expect(tester.getSize(cancel).height, tester.getSize(confirmRun).height);
      final cancelRect = tester.getRect(cancel);
      final confirmRect = tester.getRect(confirmRun);
      expect(cancelRect.overlaps(confirmRect), isFalse);
      if (cancelRect.top == confirmRect.top) {
        expect(cancelRect.right, lessThan(confirmRect.left));
      } else {
        expect(cancelRect.bottom, lessThan(confirmRect.top));
      }
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      await tester.pumpAndSettle();
      await tester.ensureVisible(availableQuantity);
      await tester.enterText(availableQuantity, '2');
      await tester.pumpAndSettle();
      await tester.tap(confirmRun);
      await tester.pumpAndSettle();
      expect(confirmedContext?['available_qty'], 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Run Now recognizes exact 072 rejected_inactive shape (status only, no boolean flag) and Refresh during status mutation does not permanently disable controls',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        var currentRule = buildValidRule(status: AutomationRuleStatus.active);
        final statusCompleter = Completer<List<Map<String, dynamic>>>();
        final ds = _Slice6FakeDataSource();
        ds.onListRules = (_) async => [currentRule.toJson()];
        ds.onGetRule = (_, _) async => [currentRule.toJson()];
        ds.onUpdateRuleStatus =
            ({required businessId, required ruleId, required updates}) =>
                statusCompleter.future;
        // EXACT 072 SQL shape: NO boolean 'rejected_inactive' key!
        ds.onExecuteRuleRpc = (params) async => {
          'status': 'rejected_inactive',
          'persisted': false,
          'rule_id': ruleA1,
          'rule_status': 'paused',
          'idempotency_key': params['p_idempotency_key'],
        };
        final repo = AutomationRepository(dataSource: ds);

        await tester.pumpWidget(
          wrap(
            AutomationsPage(
              initialMode: AutomationsViewMode.rulesWorkspace,
              repository: repo,
              businessIdOverride: bizA,
              userIdOverride: userA,
              userPermissionsOverride: const {'settings.manage'},
              isOwnerOverride: true,
              parserContextLoader: (_) async => runChoices,
              availableQuantityLoader: (_, _) async => null,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Exact 072 rejected_inactive response rejected truthfully without navigating
        await submitQuantity(tester, '2');
        expect(find.byType(RunDetailView), findsNothing);
        expect(
          find.textContaining(
            'This automation is inactive. Activate it before running again.',
          ),
          findsOneWidget,
        );

        // 2. Start Pause Rule mutation, then tap Refresh while mutation is in-flight!
        await tester.tap(
          find.byKey(const Key('inspector_toggle_status_button')),
        );
        await tester.pump();
        await tester.tap(find.text('Refresh'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Complete the in-flight status mutation -> MUST unlock button and update status!
        currentRule = currentRule.copyWith(status: AutomationRuleStatus.paused);
        statusCompleter.complete([currentRule.toJson()]);
        await tester.pumpAndSettle();

        expect(find.text('Resume Rule'), findsOneWidget);
        final toggleBtn = tester.widget<OutlinedButton>(
          find.byKey(const Key('inspector_toggle_status_button')),
        );
        expect(toggleBtn.onPressed, isNotNull);
      },
    );

    testWidgets(
      'LowStockAutoReorderView resets busy state on rule switch and ignores late completion from prior rule',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final rule1 = buildValidRule(
          id: ruleA1,
          status: AutomationRuleStatus.active,
        );
        final rule2 = buildValidRule(
          id: ruleA2,
          status: AutomationRuleStatus.active,
        );
        final staleStatusCompleter = Completer<List<Map<String, dynamic>>>();
        final ds = _Slice6FakeDataSource();
        ds.onUpdateRuleStatus =
            ({required businessId, required ruleId, required updates}) =>
                staleStatusCompleter.future;
        final repo = AutomationRepository(dataSource: ds);

        await tester.pumpWidget(
          wrapScrollable(
            LowStockAutoReorderView(
              selectedRule: rule1,
              repository: repo,
              businessIdOverride: bizA,
              userIdOverride: userA,
              userPermissionsOverride: const {'settings.manage'},
              isOwnerOverride: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final toggleBtn = find.byKey(
          const Key('low_stock_toggle_status_button'),
        );
        await tester.ensureVisible(toggleBtn);
        await tester.tap(toggleBtn);
        await tester.pump();

        // Switch selectedRule while status mutation for rule1 is in-flight
        await tester.pumpWidget(
          wrapScrollable(
            LowStockAutoReorderView(
              selectedRule: rule2,
              repository: repo,
              businessIdOverride: bizA,
              userIdOverride: userA,
              userPermissionsOverride: const {'settings.manage'},
              isOwnerOverride: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Button must be unlocked for rule2 immediately
        final btnAfterSwitch = tester.widget<OutlinedButton>(toggleBtn);
        expect(btnAfterSwitch.onPressed, isNotNull);

        // Late completion for rule1 must NOT mutate rule2 to paused
        staleStatusCompleter.complete([
          rule1.copyWith(status: AutomationRuleStatus.paused).toJson(),
        ]);
        await tester.pumpAndSettle();
        expect(find.text('Pause Rule'), findsOneWidget);
      },
    );
  });

  group(
    'Module 10 Stage 1 Slice 6 — Failed-Run Retry, Exact 072 Shapes & Stale Reset',
    () {
      testWidgets(
        'failed run with complete provenance dispatches exact retry payload, prevents double-tap, and navigates on valid persisted run_id',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1200);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          final retryCompleter = Completer<Map<String, dynamic>>();
          final ds = _Slice6FakeDataSource();
          ds.onExecuteRuleRpc = (_) => retryCompleter.future;
          final repo = AutomationRepository(dataSource: ds);
          String? navigatedRunId;
          var retryCallbackCount = 0;

          await tester.pumpWidget(
            wrapScrollable(
              RunDetailView(
                selectedRun: buildFailedRun(),
                repository: repo,
                businessIdOverride: bizA,
                userIdOverride: userA,
                userPermissionsOverride: const {'settings.manage'},
                isOwnerOverride: false,
                onRetryRun: () => retryCallbackCount++,
                onSelectRelatedRun: (id) => navigatedRunId = id,
              ),
            ),
          );
          await tester.pumpAndSettle();

          final retryBtn = find.byKey(const Key('run_detail_retry_button'));
          await tester.ensureVisible(retryBtn);
          await tester.tap(retryBtn);
          await tester.pump();
          // Double-tap prevented while in-flight
          await tester.tap(retryBtn);
          await tester.pump();

          expect(ds.executeCalls.length, equals(1));
          final call = ds.executeCalls.first;
          expect(call['p_business_id'], equals(bizA));
          expect(call['p_rule_id'], equals(ruleA1));
          expect(call['p_idempotency_key'], equals('manual_key_001'));
          expect(call['p_trigger_context'], equals({'available_qty': 2}));
          expect(call['p_trigger_type'], equals('inventory_below_threshold'));
          expect(call['p_is_retry'], isTrue);
          expect(call['p_retry_of_run_id'], equals(runFailedId));

          retryCompleter.complete(runReceipt(call));
          await tester.pumpAndSettle();
          expect(retryCallbackCount, equals(1));
          expect(navigatedRunId, equals(runNewId));
        },
      );

      testWidgets(
        'Retry handles exact 072 rejected_inactive shape, treats incomplete/contradictory payloads as uncertain without callbacks/navigation, and resets busy state on run switch',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1200);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          final ds = _Slice6FakeDataSource();
          final repo = AutomationRepository(dataSource: ds);
          String? navigatedRunId;
          var retryCallbackCount = 0;

          // 1. Exact 072 rejected_inactive shape on retry (NO boolean key)
          ds.onExecuteRuleRpc = (params) async => {
            'status': 'rejected_inactive',
            'persisted': false,
            'rule_id': ruleA1,
            'rule_status': 'paused',
            'idempotency_key': params['p_idempotency_key'],
          };

          await tester.pumpWidget(
            wrapScrollable(
              RunDetailView(
                selectedRun: buildFailedRun(id: runFailedId),
                repository: repo,
                businessIdOverride: bizA,
                userIdOverride: userA,
                userPermissionsOverride: const {'settings.manage'},
                isOwnerOverride: false,
                onRetryRun: () => retryCallbackCount++,
                onSelectRelatedRun: (id) => navigatedRunId = id,
              ),
            ),
          );
          await tester.pumpAndSettle();

          final retryBtn = find.byKey(const Key('run_detail_retry_button'));
          await tester.ensureVisible(retryBtn);
          await tester.tap(retryBtn);
          await tester.pumpAndSettle();

          expect(retryCallbackCount, equals(0));
          expect(navigatedRunId, isNull);
          expect(
            find.textContaining(
              'This automation is inactive. Activate it before retrying.',
            ),
            findsOneWidget,
          );

          // 2. Incomplete/contradictory retry responses fire zero callbacks, zero navigation, and keep original key
          for (final badRetry in <Map<String, dynamic>>[
            const {'status': 'failed', 'persisted': true},
            const {'rolled_back': true},
            const {'status': 'succeeded', 'duplicate_delivery': true},
            const {
              'run_id': runNewId,
              'status': 'succeeded',
              'persisted': false,
            },
          ]) {
            ds.onExecuteRuleRpc = (_) async => badRetry;
            await tester.tap(retryBtn);
            await tester.pumpAndSettle();
            expect(retryCallbackCount, equals(0));
            expect(navigatedRunId, isNull);
            expect(
              ds.executeCalls.last['p_idempotency_key'],
              equals('manual_key_001'),
            );
            expect(
              find.textContaining('We couldn’t confirm this retry.'),
              findsOneWidget,
            );
          }

          // 3. Switching selectedRun while retry is in-flight resets busy state and ignores stale completion
          final staleRetry = Completer<Map<String, dynamic>>();
          ds.onExecuteRuleRpc = (_) => staleRetry.future;
          await tester.tap(retryBtn);
          await tester.pump();
          expect(find.text('Retrying...'), findsOneWidget);

          await tester.pumpWidget(
            wrapScrollable(
              RunDetailView(
                selectedRun: buildFailedRun(id: runFailedId2),
                repository: repo,
                businessIdOverride: bizA,
                userIdOverride: userA,
                userPermissionsOverride: const {'settings.manage'},
                isOwnerOverride: false,
                onRetryRun: () => retryCallbackCount++,
                onSelectRelatedRun: (id) => navigatedRunId = id,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Retry Run'), findsOneWidget);
          staleRetry.complete(runReceipt(ds.executeCalls.last));
          await tester.pumpAndSettle();
          expect(retryCallbackCount, equals(0));
          expect(navigatedRunId, isNull);
        },
      );

      testWidgets(
        'failed run missing idempotency key disables retry and explains why retry is unavailable',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1200);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          final ds = _Slice6FakeDataSource();
          final repo = AutomationRepository(dataSource: ds);

          await tester.pumpWidget(
            wrapScrollable(
              RunDetailView(
                selectedRun: buildFailedRun(idempotencyKey: null),
                repository: repo,
                businessIdOverride: bizA,
                userIdOverride: userA,
                userPermissionsOverride: const {'settings.manage'},
                isOwnerOverride: false,
              ),
            ),
          );
          await tester.pumpAndSettle();

          final retryBtn = tester.widget<ElevatedButton>(
            find.byKey(const Key('run_detail_retry_button')),
          );
          expect(retryBtn.onPressed, isNull);
          expect(
            find.byKey(const Key('run_detail_retry_provenance_notice')),
            findsOneWidget,
          );
          expect(
            find.textContaining('missing required idempotency key provenance'),
            findsOneWidget,
          );
          expect(ds.executeCalls, isEmpty);
        },
      );
    },
  );
}
