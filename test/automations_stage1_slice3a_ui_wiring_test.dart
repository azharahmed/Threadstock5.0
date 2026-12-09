import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/automations/data/automation_repository.dart';
import 'package:threadstock/features/automations/domain/models/automation_action.dart';
import 'package:threadstock/features/automations/domain/models/automation_rule.dart';
import 'package:threadstock/features/automations/domain/services/automation_ai_parser.dart';
import 'package:threadstock/features/automations/presentation/pages/automations_page.dart';
import 'package:threadstock/features/automations/presentation/widgets/create_automation_view.dart';

class _TestAutomationDataSource implements AutomationDataSource {
  Future<dynamic> Function(String businessId)? onListRules;
  Future<dynamic> Function(String businessId, String ruleId)? onGetRule;
  Future<dynamic> Function(Map<String, dynamic> payload)? onInsertRule;
  Future<dynamic> Function({
    required String businessId,
    required String ruleId,
    required Map<String, dynamic> updates,
  })?
  onUpdateRule;

  Future<dynamic> Function(Map<String, dynamic> params)? onTestRunRuleRpc;

  final List<Map<String, dynamic>> insertedPayloads = [];
  final List<Map<String, dynamic>> updatedPayloads = [];
  final List<Map<String, dynamic>> testRunRpcParams = [];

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
    insertedPayloads.add(Map<String, dynamic>.from(payload));
    return onInsertRule != null ? await onInsertRule!(payload) : [payload];
  }

  @override
  Future<dynamic> updateRule({
    required String businessId,
    required String ruleId,
    required Map<String, dynamic> updates,
  }) async {
    updatedPayloads.add({'business_id': businessId, 'id': ruleId, ...updates});
    return onUpdateRule != null
        ? await onUpdateRule!(
            businessId: businessId,
            ruleId: ruleId,
            updates: updates,
          )
        : const <dynamic>[];
  }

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
  }) async => const <dynamic>[];

  @override
  Future<dynamic> getRun(String businessId, String runId) async =>
      const <dynamic>[];

  @override
  Future<dynamic> listRunsForRule(String businessId, String ruleId) async =>
      const <dynamic>[];

  @override
  Future<dynamic> listRunSteps(String businessId, String runId) async =>
      const <dynamic>[];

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
  Future<dynamic> testRunRuleRpc(Map<String, dynamic> params) async {
    testRunRpcParams.add(Map<String, dynamic>.from(params));
    return onTestRunRuleRpc != null
        ? await onTestRunRuleRpc!(params)
        : const <String, dynamic>{
            'dry_run': true,
            'persisted': false,
            'would_execute': false,
            'status': 'blocked_authorization_or_entity',
            'conditions_passed': true,
            'has_unsupported_conditions': false,
            'has_invalid_actions': false,
            'condition_results': [],
            'unsupported_actions': [],
            'incomplete_actions': [],
            'location_allowed': true,
            'trigger_matched': true,
            'proposed_actions': [
              {
                'type': 'create_draft_purchase_order',
                'is_supported': true,
                'is_complete': true,
                'is_executable': false,
                'blocked_reasons': ['permission_denied:purchasing.manage'],
              },
            ],
            'blocked_actions': [
              {
                'type': 'create_draft_purchase_order',
                'blocked_reasons': ['permission_denied:purchasing.manage'],
              },
            ],
          };
  }
}

void main() {
  const bizA = '11111111-1111-4111-8111-111111111111';
  const bizB = '22222222-2222-4222-8222-222222222222';
  const userA = '99999999-1111-4111-8111-111111111111';
  const ruleA1 = 'aaaaaaaa-1111-4111-8111-111111111111';
  const ruleA2 = 'aaaaaaaa-2222-4111-8111-111111111111';
  const ruleB1 = 'bbbbbbbb-1111-4222-8222-222222222222';
  const locWarehouseA = 'cccccccc-1111-4111-8111-111111111111';
  const supAlphaA = 'dddddddd-1111-4111-8111-111111111111';
  const varShirtA = 'eeeeeeee-1111-4111-8111-111111111111';

  AutomationRule buildRule({
    required String id,
    required String businessId,
    required String name,
    AutomationRuleStatus status = AutomationRuleStatus.draft,
    List<AutomationAction> actions = const [
      AutomationAction(type: AutomationActionType.logAuditEvent),
    ],
  }) {
    final now = DateTime.utc(2026, 11, 21, 13, 0, 0);
    return AutomationRule(
      id: id,
      businessId: businessId,
      name: name,
      status: status,
      triggerType: AutomationTriggerType.inventoryBelowThreshold,
      triggerConfig: const {'threshold': 10},
      actions: actions,
      createdAt: now,
      updatedAt: now,
    );
  }

  Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

  group(
    'Module 10 Stage 1 Slice 3A — AutomationsPage Real Data, States & Tenant Races',
    () {
      testWidgets(
        'renders real repository rules with derived counts and zero fabricated demo rules',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1000);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          final ds = _TestAutomationDataSource()
            ..onListRules = (_) async => [
              buildRule(
                id: ruleA1,
                businessId: bizA,
                name: 'Real Audit Rule',
                status: AutomationRuleStatus.active,
              ).toJson(),
              buildRule(
                id: ruleA2,
                businessId: bizA,
                name: 'Real Draft Rule',
                status: AutomationRuleStatus.draft,
              ).toJson(),
            ];
          final repo = AutomationRepository(dataSource: ds);

          await tester.pumpWidget(
            wrap(
              AutomationsPage(
                initialMode: AutomationsViewMode.rulesWorkspace,
                repository: repo,
                businessIdOverride: bizA,
                userIdOverride: userA,
                userPermissionsOverride: const {'settings.manage'},
                isOwnerOverride: false,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Real Audit Rule'), findsWidgets);
          expect(find.text('Real Draft Rule'), findsOneWidget);
          expect(find.text('1 active'), findsOneWidget);
          expect(find.text('Showing 2 of 2 rules'), findsOneWidget);

          // Zero fabricated demo rules/copy
          expect(find.text('Low Stock Replenishment'), findsNothing);
          expect(find.text('Price Adjustment Alert'), findsNothing);
          expect(find.text('12 active'), findsNothing);
          expect(find.textContaining('PO-DRAFT-7721'), findsNothing);
          expect(
            find.textContaining('Auto-approves transfer lots'),
            findsNothing,
          );

          // Export shows truthful unavailable message
          await tester.tap(find.text('Export Unavailable'));
          await tester.pumpAndSettle();
          expect(
            find.textContaining(
              'Export unavailable: CSV export is not configured',
            ),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'renders distinct empty, authorization, configuration, and backend-error states',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1000);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          final ds = _TestAutomationDataSource();
          final repo = AutomationRepository(dataSource: ds);

          // 1. Empty state
          ds.onListRules = (_) async => const <dynamic>[];
          await tester.pumpWidget(
            wrap(
              AutomationsPage(
                initialMode: AutomationsViewMode.rulesWorkspace,
                repository: repo,
                businessIdOverride: bizA,
                userIdOverride: userA,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('No Automation Rules Yet'), findsOneWidget);
          expect(find.text('0 active'), findsOneWidget);

          // 2. Authorization denied (42501)
          ds.onListRules = (_) => throw const PostgrestException(
            message: 'permission denied for table automation_rules',
            code: '42501',
          );
          await tester.tap(find.text('Refresh'));
          await tester.pumpAndSettle();
          expect(find.text('Access Denied'), findsOneWidget);

          // 3. Backend/schema error (PGRST205)
          ds.onListRules = (_) => throw const PostgrestException(
            message: 'Could not find the table public.automation_rules',
            code: 'PGRST205',
          );
          await tester.tap(find.text('Retry'));
          await tester.pumpAndSettle();
          expect(find.text('Unable to Load Automation Rules'), findsOneWidget);

          // 4. Configuration error (missing/invalid business context)
          await tester.pumpWidget(
            wrap(
              AutomationsPage(
                initialMode: AutomationsViewMode.rulesWorkspace,
                repository: repo,
                businessIdOverride: '',
                userIdOverride: null,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.text('Automation Backend Not Configured'),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'tenant switch clears previous rules and ignores stale async response from previous tenant',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1000);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          final slowBizACompleter = Completer<List<Map<String, dynamic>>>();
          final ds = _TestAutomationDataSource()
            ..onListRules = (businessId) {
              if (businessId == bizA) return slowBizACompleter.future;
              return Future.value([
                buildRule(
                  id: ruleB1,
                  businessId: bizB,
                  name: 'Tenant B Only Rule',
                ).toJson(),
              ]);
            };
          final repo = AutomationRepository(dataSource: ds);

          // Start on Tenant A (slow response in flight)
          await tester.pumpWidget(
            wrap(
              AutomationsPage(
                initialMode: AutomationsViewMode.rulesWorkspace,
                repository: repo,
                businessIdOverride: bizA,
                userIdOverride: userA,
              ),
            ),
          );
          await tester.pump();
          expect(find.text('Loading automation rules...'), findsOneWidget);

          // Switch to Tenant B before Tenant A finishes
          await tester.pumpWidget(
            wrap(
              AutomationsPage(
                initialMode: AutomationsViewMode.rulesWorkspace,
                repository: repo,
                businessIdOverride: bizB,
                userIdOverride: userA,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Tenant B Only Rule'), findsWidgets);

          // Now complete stale Tenant A response — MUST NOT overwrite Tenant B UI
          slowBizACompleter.complete([
            buildRule(
              id: ruleA1,
              businessId: bizA,
              name: 'Stale Tenant A Rule',
            ).toJson(),
          ]);
          await tester.pumpAndSettle();

          expect(find.text('Tenant B Only Rule'), findsWidgets);
          expect(find.text('Stale Tenant A Rule'), findsNothing);
        },
      );
    },
  );

  group(
    'Module 10 Stage 1 Slice 3A — CreateAutomationView Context, Parser, Permissions & Persistence',
    () {
      testWidgets(
        'shows incomplete context notice and blocks Save Draft when businessId/userId missing',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1200);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          final ds = _TestAutomationDataSource();
          final repo = AutomationRepository(dataSource: ds);

          await tester.pumpWidget(wrap(CreateAutomationView(repository: repo)));
          await tester.pumpAndSettle();

          expect(
            find.textContaining('Creation context incomplete'),
            findsOneWidget,
          );
          await tester.tap(find.text('Save Draft'));
          await tester.pumpAndSettle();
          expect(ds.insertedPayloads, isEmpty);
        },
      );

      testWidgets(
        'passes tenant-scoped AutomationParserContext, shows clarification/unsupported banners, and respects non-owner permissions in preview',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1200);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          final ds = _TestAutomationDataSource();
          final repo = AutomationRepository(dataSource: ds);

          await tester.pumpWidget(
            wrap(
              CreateAutomationView(
                businessId: bizA,
                userId: userA,
                userPermissions: const [
                  'settings.manage',
                ], // NO purchasing.manage
                isOwner: false,
                repository: repo,
                parserContextLoader: (_) async => const AutomationParserContext(
                  businessId: bizA,
                  locations: [
                    AutomationTenantEntity(
                      id: locWarehouseA,
                      businessId: bizA,
                      name: 'North Warehouse',
                    ),
                  ],
                  suppliers: [
                    AutomationTenantEntity(
                      id: supAlphaA,
                      businessId: bizA,
                      name: 'Alpha Looms',
                    ),
                  ],
                  variants: [
                    AutomationTenantEntity(
                      id: varShirtA,
                      businessId: bizA,
                      name: 'Silk Shirt Red / S',
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // 1. Unsupported channel banner (PO + email) — assert BOTH inline banner and SnackBar separately
          await tester.enterText(
            find.byType(TextField).first,
            'When Silk Shirt Red / S drops below 8 at North Warehouse, create a draft PO for 25 from Alpha Looms and email owner.',
          );
          await tester.tap(find.text('AI Assist'));
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: find.byKey(const Key('unsupported_channel_banner')),
              matching: find.textContaining(
                'Combined rule cannot be marked ready',
              ),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byType(SnackBar),
              matching: find.textContaining(
                'Combined rule cannot be marked ready',
              ),
            ),
            findsOneWidget,
          );

          // 2. Dry Run Preview calls authoritative test_run_automation_rule RPC
          final testRunBtn = find.text('Test Run');
          await tester.ensureVisible(testRunBtn);
          await tester.pumpAndSettle();
          await tester.tap(testRunBtn);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('preview_confirm_button')));
          await tester.pumpAndSettle();
          expect(ds.testRunRpcParams.length, equals(1));
          expect(
            find.textContaining('would_execute: false'),
            findsOneWidget,
          );
          expect(
            find.textContaining('permission_denied:purchasing.manage'),
            findsWidgets,
          );
          await tester.tap(find.text('Done'));
          await tester.pumpAndSettle();

          // 3. Save & Activate rejects incomplete/invalid draft before calling repository
          final activateBtn = find.byKey(const Key('save_and_activate_button'));
          await tester.ensureVisible(activateBtn);
          await tester.tap(activateBtn);
          await tester.pumpAndSettle();
          expect(ds.insertedPayloads, isEmpty);
        },
      );

      testWidgets(
        'confirmed draft save preserves stable UUID across retries and prevents duplicate submissions',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1200);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          var failFirst = true;
          final inFlightSave = Completer<List<Map<String, dynamic>>>();
          final ds = _TestAutomationDataSource();
          ds.onGetRule = (_, _) async => const <dynamic>[];
          ds.onInsertRule = (payload) async {
            if (failFirst) {
              failFirst = false;
              throw const PostgrestException(
                message: 'permission denied',
                code: '42501',
              );
            }
            return inFlightSave.future;
          };

          final repo = AutomationRepository(dataSource: ds);
          var onSaveDraftCount = 0;

          await tester.pumpWidget(
            wrap(
              CreateAutomationView(
                businessId: bizA,
                userId: userA,
                userPermissions: const ['settings.manage'],
                isOwner: false,
                repository: repo,
                parserContextLoader: (_) async =>
                    const AutomationParserContext(businessId: bizA),
                onSaveDraft: () => onSaveDraftCount++,
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Enter a rule name
          await tester.enterText(
            find.byType(TextField).at(1),
            'Stable Draft Rule',
          );
          await tester.pumpAndSettle();

          final saveBtn = find.text('Save Draft');
          await tester.ensureVisible(saveBtn);

          // Attempt 1: backend returns 42501 -> must NOT call onSaveDraft
          await tester.tap(saveBtn);
          await tester.pumpAndSettle();
          expect(ds.insertedPayloads.length, equals(1));
          expect(onSaveDraftCount, equals(0));

          // Attempt 2: start save, then ACTUALLY attempt a duplicate save while first is pending
          final saveButtonKey = find.byKey(const Key('save_draft_button'));
          await tester.tap(saveButtonKey);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          expect(ds.insertedPayloads.length, equals(2));

          // Button is disabled while in-flight; tapping it again must NOT dispatch a duplicate write
          expect(find.byType(CircularProgressIndicator), findsOneWidget);
          await tester.tap(saveButtonKey);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          expect(ds.insertedPayloads.length, equals(2));

          // Stable ID across retry attempts!
          expect(
            ds.insertedPayloads[1]['id'],
            equals(ds.insertedPayloads[0]['id']),
          );
          expect(ds.insertedPayloads[1]['status'], equals('draft'));

          // Confirm backend persistence
          inFlightSave.complete([ds.insertedPayloads[1]]);
          await tester.pump();
          await tester.pumpAndSettle();
          expect(onSaveDraftCount, equals(1));
        },
      );

      testWidgets(
        'editing an existing rule preserves initialRule.id and updates via tenant-scoped updateRule',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1200);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          const existingRuleId = 'aaaaaaaa-1111-4111-8111-111111111111';
          final existingRule = AutomationRule(
            id: existingRuleId,
            businessId: bizA,
            name: 'Existing Draft Rule',
            triggerType: AutomationTriggerType.inventoryBelowThreshold,
            triggerConfig: const {'threshold': 5},
            conditions: const [],
            actions: const [],
            status: AutomationRuleStatus.draft,
            createdBy: userA,
            createdAt: DateTime.utc(2026, 11, 20),
            updatedAt: DateTime.utc(2026, 11, 20),
          );

          final ds = _TestAutomationDataSource()
            ..onGetRule = (businessId, ruleId) async {
              if (businessId == bizA && ruleId == existingRuleId) {
                return [existingRule.toJson()];
              }
              return const <dynamic>[];
            }
            ..onUpdateRule =
                ({
                  required String businessId,
                  required String ruleId,
                  required Map<String, dynamic> updates,
                }) async => [
                  {...existingRule.toJson(), ...updates},
                ];

          final repo = AutomationRepository(dataSource: ds);
          var onSaveDraftCount = 0;

          await tester.pumpWidget(
            wrap(
              CreateAutomationView(
                businessId: bizA,
                userId: userA,
                userPermissions: const ['settings.manage'],
                isOwner: false,
                initialRule: existingRule,
                repository: repo,
                parserContextLoader: (_) async =>
                    const AutomationParserContext(businessId: bizA),
                onSaveDraft: () => onSaveDraftCount++,
              ),
            ),
          );
          await tester.pumpAndSettle();

          final saveBtn = find.text('Save Draft');
          await tester.ensureVisible(saveBtn);
          await tester.tap(saveBtn);
          await tester.pumpAndSettle();

          expect(ds.insertedPayloads, isEmpty);
          expect(ds.updatedPayloads.length, equals(1));
          expect(ds.updatedPayloads.single['business_id'], equals(bizA));
          expect(ds.updatedPayloads.single['id'], equals(existingRuleId));
          expect(onSaveDraftCount, equals(1));
        },
      );

      testWidgets(
        'authorization gates block create/edit/save on denied, unresolved, and revoked permissions with zero writes',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1200);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          // 1. AutomationsPage disables Create Automation and Edit Draft without settings.manage
          final dsPage = _TestAutomationDataSource()
            ..onListRules = (_) async => [
              buildRule(
                id: ruleA1,
                businessId: bizA,
                name: 'Read Only Rule',
              ).toJson(),
            ];
          final pageRepo = AutomationRepository(dataSource: dsPage);

          await tester.pumpWidget(
            wrap(
              AutomationsPage(
                initialMode: AutomationsViewMode.rulesWorkspace,
                repository: pageRepo,
                businessIdOverride: bizA,
                userIdOverride: userA,
                userPermissionsOverride: const {'inventory.view'},
                isOwnerOverride: false,
              ),
            ),
          );
          await tester.pumpAndSettle();

          final createBtn = tester.widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Create Automation'),
          );
          expect(createBtn.onPressed, isNull);
          final editBtn = tester.widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Edit Draft'),
          );
          expect(editBtn.onPressed, isNull);

          // 2. CreateAutomationView blocks Save Draft when permission is denied
          final dsDenied = _TestAutomationDataSource();
          final deniedRepo = AutomationRepository(dataSource: dsDenied);
          await tester.pumpWidget(
            wrap(
              CreateAutomationView(
                businessId: bizA,
                userId: userA,
                userPermissions: const ['inventory.view'],
                isOwner: false,
                repository: deniedRepo,
                parserContextLoader: (_) async =>
                    const AutomationParserContext(businessId: bizA),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('authorization_denied_banner')),
            findsOneWidget,
          );
          await tester.enterText(find.byType(TextField).at(1), 'Denied Rule');
          await tester.ensureVisible(
            find.byKey(const Key('save_draft_button')),
          );
          await tester.tap(find.byKey(const Key('save_draft_button')));
          await tester.pumpAndSettle();
          expect(dsDenied.insertedPayloads, isEmpty);
          expect(dsDenied.updatedPayloads, isEmpty);

          // 3. Unresolved live AuthorizationService (cleared) blocks Save Draft with zero writes
          AuthorizationService.instance.clear();
          await tester.pumpWidget(
            wrap(
              CreateAutomationView(
                businessId: bizA,
                userId: userA,
                repository: deniedRepo,
                parserContextLoader: (_) async =>
                    const AutomationParserContext(businessId: bizA),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('authorization_denied_banner')),
            findsOneWidget,
          );
          await tester.tap(find.byKey(const Key('save_draft_button')));
          await tester.pumpAndSettle();
          expect(dsDenied.insertedPayloads, isEmpty);

          // 4. Revoked permission mid-session blocks Save Draft with zero writes
          var currentPerms = const ['settings.manage'];
          late StateSetter rebuildParent;
          await tester.pumpWidget(
            wrap(
              StatefulBuilder(
                builder: (context, setState) {
                  rebuildParent = setState;
                  return CreateAutomationView(
                    businessId: bizA,
                    userId: userA,
                    userPermissions: currentPerms,
                    isOwner: false,
                    repository: deniedRepo,
                    parserContextLoader: (_) async =>
                        const AutomationParserContext(businessId: bizA),
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('authorization_denied_banner')),
            findsNothing,
          );

          rebuildParent(() => currentPerms = const ['inventory.view']);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('authorization_denied_banner')),
            findsOneWidget,
          );
          await tester.enterText(find.byType(TextField).at(1), 'Revoked Rule');
          await tester.ensureVisible(
            find.byKey(const Key('save_draft_button')),
          );
          await tester.tap(find.byKey(const Key('save_draft_button')));
          await tester.pumpAndSettle();
          expect(dsDenied.insertedPayloads, isEmpty);
        },
      );

      testWidgets(
        'isolates tenant/auth switches during pending context loads and pending saves without unlocking newer save',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1200);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          final ctxCompleterA = Completer<AutomationParserContext>();
          final ctxCompleterB = Completer<AutomationParserContext>();
          final saveCompleterA = Completer<List<Map<String, dynamic>>>();
          final saveCompleterB = Completer<List<Map<String, dynamic>>>();

          final ds = _TestAutomationDataSource();
          ds.onGetRule = (_, _) async => const <dynamic>[];
          ds.onInsertRule = (payload) {
            if (payload['business_id'] == bizA) return saveCompleterA.future;
            return saveCompleterB.future;
          };
          final repo = AutomationRepository(dataSource: ds);

          var activeBiz = bizA;
          var saveCallbacks = 0;
          late StateSetter setHostState;

          await tester.pumpWidget(
            wrap(
              StatefulBuilder(
                builder: (context, setState) {
                  setHostState = setState;
                  return CreateAutomationView(
                    businessId: activeBiz,
                    userId: userA,
                    userPermissions: const ['settings.manage'],
                    isOwner: false,
                    repository: repo,
                    parserContextLoader: (biz) => biz == bizA
                        ? ctxCompleterA.future
                        : ctxCompleterB.future,
                    onSaveDraft: () => saveCallbacks++,
                  );
                },
              ),
            ),
          );
          await tester.pump();

          // Start a pending save for Tenant A
          await tester.enterText(find.byType(TextField).at(1), 'Tenant A Rule');
          await tester.ensureVisible(
            find.byKey(const Key('save_draft_button')),
          );
          await tester.tap(find.byKey(const Key('save_draft_button')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          expect(ds.insertedPayloads.length, equals(1));
          expect(ds.insertedPayloads[0]['business_id'], equals(bizA));

          // Switch to Tenant B while Tenant A's context load & save are still pending!
          setHostState(() => activeBiz = bizB);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));

          // Busy state must reset immediately on switch, allowing Tenant B to start its own save
          expect(find.byType(CircularProgressIndicator), findsNothing);
          await tester.enterText(find.byType(TextField).at(1), 'Tenant B Rule');
          await tester.tap(find.byKey(const Key('save_draft_button')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          expect(ds.insertedPayloads.length, equals(2));
          expect(ds.insertedPayloads[1]['business_id'], equals(bizB));
          expect(find.byType(CircularProgressIndicator), findsOneWidget);

          // Now complete Tenant A's STALE context load and STALE save!
          ctxCompleterA.complete(
            const AutomationParserContext(
              businessId: bizA,
              suppliers: [
                AutomationTenantEntity(
                  id: supAlphaA,
                  businessId: bizA,
                  name: 'Stale Supplier A',
                ),
              ],
            ),
          );
          saveCompleterA.complete([ds.insertedPayloads[0]]);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));

          // Stale Tenant A completion must NOT fire callback, NOT show Tenant A toast,
          // and MUST NOT unlock Tenant B's still-pending save!
          expect(saveCallbacks, equals(0));
          expect(find.textContaining('Tenant A Rule'), findsNothing);
          expect(find.byType(CircularProgressIndicator), findsOneWidget);

          // Attempting duplicate tap for Tenant B while Tenant B is still pending must still be blocked
          await tester.tap(find.byKey(const Key('save_draft_button')));
          await tester.pump();
          expect(ds.insertedPayloads.length, equals(2));

          // Complete Tenant B's context & save -> callback fires once cleanly
          ctxCompleterB.complete(
            const AutomationParserContext(businessId: bizB),
          );
          saveCompleterB.complete([ds.insertedPayloads[1]]);
          await tester.pump();
          await tester.pumpAndSettle();
          expect(saveCallbacks, equals(1));
        },
      );

      testWidgets(
        'reloads when parserContextLoader or repository changes with unchanged business/user IDs and rejects mismatched tenant context/initialRule',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1200);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          // 1. AutomationsPage reloads when repository changes with same businessId/userId
          final ds1 = _TestAutomationDataSource()
            ..onListRules = (_) async => [
              buildRule(
                id: ruleA1,
                businessId: bizA,
                name: 'Repo One Rule',
              ).toJson(),
            ];
          final ds2 = _TestAutomationDataSource()
            ..onListRules = (_) async => [
              buildRule(
                id: ruleA2,
                businessId: bizA,
                name: 'Repo Two Rule',
              ).toJson(),
            ];
          var activePageRepo = AutomationRepository(dataSource: ds1);
          late StateSetter setPageHost;

          await tester.pumpWidget(
            wrap(
              StatefulBuilder(
                builder: (context, setState) {
                  setPageHost = setState;
                  return AutomationsPage(
                    initialMode: AutomationsViewMode.rulesWorkspace,
                    repository: activePageRepo,
                    businessIdOverride: bizA,
                    userIdOverride: userA,
                    userPermissionsOverride: const {'settings.manage'},
                    isOwnerOverride: false,
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Repo One Rule'), findsWidgets);

          setPageHost(
            () => activePageRepo = AutomationRepository(dataSource: ds2),
          );
          await tester.pumpAndSettle();
          expect(find.text('Repo Two Rule'), findsWidgets);
          expect(find.text('Repo One Rule'), findsNothing);

          // 2. CreateAutomationView reloads when parserContextLoader changes (same biz/user),
          //    and rejects mismatched parser-context businessId
          var loaderCalls = 0;
          AutomationParserContextLoader currentLoader = (_) async {
            loaderCalls++;
            // Mismatched tenant!
            return const AutomationParserContext(businessId: bizB);
          };
          late StateSetter setCreatorHost;

          await tester.pumpWidget(
            wrap(
              StatefulBuilder(
                builder: (context, setState) {
                  setCreatorHost = setState;
                  return CreateAutomationView(
                    businessId: bizA,
                    userId: userA,
                    userPermissions: const ['settings.manage'],
                    isOwner: false,
                    repository: activePageRepo,
                    parserContextLoader: currentLoader,
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(loaderCalls, equals(1));
          expect(
            find.byKey(const Key('parser_context_error_banner')),
            findsOneWidget,
          );

          // Replace loader with valid tenant loader (same bizA/userA)
          setCreatorHost(() {
            currentLoader = (_) async {
              loaderCalls++;
              return const AutomationParserContext(businessId: bizA);
            };
          });
          await tester.pumpAndSettle();
          expect(loaderCalls, equals(2));
          expect(
            find.byKey(const Key('parser_context_error_banner')),
            findsNothing,
          );

          // 3. Rejects mismatched initialRule tenant ownership & blocks save/preview
          final foreignRule = buildRule(
            id: ruleB1,
            businessId: bizB,
            name: 'Foreign Tenant Rule',
          );
          final dsForeign = _TestAutomationDataSource();
          await tester.pumpWidget(
            wrap(
              CreateAutomationView(
                businessId: bizA,
                userId: userA,
                userPermissions: const ['settings.manage'],
                isOwner: false,
                initialRule: foreignRule,
                repository: AutomationRepository(dataSource: dsForeign),
                parserContextLoader: (_) async =>
                    const AutomationParserContext(businessId: bizA),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('tenant_mismatch_banner')),
            findsOneWidget,
          );
          expect(find.text('Preview Unavailable'), findsOneWidget);
          await tester.ensureVisible(
            find.byKey(const Key('save_draft_button')),
          );
          await tester.tap(find.byKey(const Key('save_draft_button')));
          await tester.pumpAndSettle();
          expect(dsForeign.insertedPayloads, isEmpty);
          expect(dsForeign.updatedPayloads, isEmpty);
        },
      );

      testWidgets(
        'clarification selects supplier "Daily Looms" without mutating trigger, never fakes no-op success, and blocks preview without valid context',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1200);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          // 1. Missing / non-UUID userId blocks preview (no random UUID fallback)
          await tester.pumpWidget(
            wrap(
              CreateAutomationView(
                businessId: bizA,
                userId: 'user-current',
                userPermissions: const ['settings.manage'],
                isOwner: false,
                parserContextLoader: (_) async =>
                    const AutomationParserContext(businessId: bizA),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Preview Unavailable'), findsOneWidget);
          expect(find.text('Test Run'), findsNothing);
          await tester.ensureVisible(
            find.byKey(const Key('preview_run_button')),
          );
          await tester.tap(find.byKey(const Key('preview_run_button')));
          await tester.pumpAndSettle();
          expect(
            find.text('Simulate Automation Test Run (Dry Run)'),
            findsNothing,
          );

          // 2. Supplier named "Daily Looms" must resolve as supplier, NEVER switch trigger to scheduled!
          await tester.pumpWidget(
            wrap(
              CreateAutomationView(
                businessId: bizA,
                userId: userA,
                userPermissions: const ['settings.manage'],
                isOwner: false,
                parserContextLoader: (_) async => const AutomationParserContext(
                  businessId: bizA,
                  locations: [
                    AutomationTenantEntity(
                      id: locWarehouseA,
                      businessId: bizA,
                      name: 'North Warehouse',
                    ),
                  ],
                  suppliers: [
                    AutomationTenantEntity(
                      id: supAlphaA,
                      businessId: bizA,
                      name: 'Daily Looms',
                    ),
                  ],
                  variants: [
                    AutomationTenantEntity(
                      id: varShirtA,
                      businessId: bizA,
                      name: 'Silk Shirt Red / S',
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byType(TextField).first,
            'When Silk Shirt Red / S drops below 8 at North Warehouse, create a draft PO for 25 from Unknown Mill.',
          );
          await tester.tap(find.text('AI Assist'));
          await tester.pumpAndSettle();

          // Parser asks to clarify supplier and lists "Daily Looms"
          expect(find.text('Daily Looms'), findsOneWidget);
          await tester.tap(find.text('Daily Looms'));
          await tester.pumpAndSettle();

          // Must NOT report generic "Applied clarification" no-op and must NOT switch to Scheduled!
          expect(find.textContaining('Applied clarification'), findsNothing);
          expect(find.textContaining('Scheduled Time'), findsNothing);
          expect(
            find.textContaining('Updated supplier "Daily Looms"'),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'clarification keeps trigger and action variant roles isolated, refuses ambiguous dual-unresolved auto-apply, and retains distinct-location error',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1200);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          const locSohoA = 'cccccccc-2222-4111-8111-111111111111';
          const varJacketA = 'eeeeeeee-2222-4111-8111-111111111111';

          const catalogCtx = AutomationParserContext(
            businessId: bizA,
            locations: [
              AutomationTenantEntity(
                id: locWarehouseA,
                businessId: bizA,
                name: 'North Warehouse',
              ),
              AutomationTenantEntity(
                id: locSohoA,
                businessId: bizA,
                name: 'SoHo Boutique',
              ),
            ],
            suppliers: [
              AutomationTenantEntity(
                id: supAlphaA,
                businessId: bizA,
                name: 'Daily Looms',
              ),
            ],
            variants: [
              AutomationTenantEntity(
                id: varShirtA,
                businessId: bizA,
                name: 'Silk Shirt Red / S',
              ),
              AutomationTenantEntity(
                id: varJacketA,
                businessId: bizA,
                name: 'Linen Jacket Navy / M',
              ),
            ],
          );

          // 1. Known trigger SKU A + unresolved action SKU: selecting B changes ONLY action; trigger A unchanged
          final ds1 = _TestAutomationDataSource();
          await tester.pumpWidget(
            wrap(
              CreateAutomationView(
                businessId: bizA,
                userId: userA,
                userPermissions: const ['settings.manage'],
                isOwner: false,
                repository: AutomationRepository(dataSource: ds1),
                parserContextLoader: (_) async => catalogCtx,
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byType(TextField).first,
            'When Silk Shirt Red / S drops below 8 at SoHo Boutique, transfer 12 units of Unknown Widget from North Warehouse to SoHo Boutique.',
          );
          await tester.tap(find.text('AI Assist'));
          await tester.pumpAndSettle();

          await tester.tap(find.text('Linen Jacket Navy / M'));
          await tester.pumpAndSettle();

          await tester.ensureVisible(
            find.byKey(const Key('save_draft_button')),
          );
          await tester.tap(find.byKey(const Key('save_draft_button')));
          await tester.pumpAndSettle();

          expect(ds1.insertedPayloads.length, equals(1));
          final saved1 = ds1.insertedPayloads.single;
          expect(saved1['trigger_config']['variant_id'], equals(varShirtA));
          expect(saved1['actions'][0]['variant_id'], equals(varJacketA));

          // 2. Unresolved trigger SKU + known action SKU B: resolving trigger preserves action B
          final ds2 = _TestAutomationDataSource();
          await tester.pumpWidget(
            wrap(
              CreateAutomationView(
                key: const ValueKey('case2_unresolved_trigger'),
                businessId: bizA,
                userId: userA,
                userPermissions: const ['settings.manage'],
                isOwner: false,
                repository: AutomationRepository(dataSource: ds2),
                parserContextLoader: (_) async => catalogCtx,
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byType(TextField).first,
            'When Unknown Widget is out of stock at SoHo Boutique, transfer 12 units of Linen Jacket Navy / M from North Warehouse to SoHo Boutique.',
          );
          await tester.tap(find.text('AI Assist'));
          await tester.pumpAndSettle();

          await tester.tap(find.text('Silk Shirt Red / S'));
          await tester.pumpAndSettle();

          await tester.ensureVisible(
            find.byKey(const Key('save_draft_button')),
          );
          await tester.tap(find.byKey(const Key('save_draft_button')));
          await tester.pumpAndSettle();

          expect(ds2.insertedPayloads.length, equals(1));
          final saved2 = ds2.insertedPayloads.single;
          expect(saved2['trigger_config']['variant_id'], equals(varShirtA));
          expect(saved2['actions'][0]['variant_id'], equals(varJacketA));

          // 3. Both roles unresolved: refuse implicit dual-role auto-apply and require prompt refinement
          await tester.pumpWidget(
            wrap(
              CreateAutomationView(
                key: const ValueKey('case3_both_unresolved'),
                businessId: bizA,
                userId: userA,
                userPermissions: const ['settings.manage'],
                isOwner: false,
                repository: AutomationRepository(
                  dataSource: _TestAutomationDataSource(),
                ),
                parserContextLoader: (_) async => catalogCtx,
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byType(TextField).first,
            'When Unknown Widget drops below 8 at SoHo Boutique, transfer 12 units of Mystery Item from North Warehouse to SoHo Boutique.',
          );
          await tester.tap(find.text('AI Assist'));
          await tester.pumpAndSettle();

          await tester.tap(find.text('Silk Shirt Red / S'));
          await tester.pumpAndSettle();

          expect(
            find.textContaining(
              'Cannot determine whether "Silk Shirt Red / S" belongs to the trigger or action product role',
            ),
            findsOneWidget,
          );
          // Clarification warning remains visible (not cleared!)
          expect(
            find.textContaining('Transfer rule is incomplete'),
            findsOneWidget,
          );

          // 4. Unknown transfer source + known destination: selecting destination as source retains distinct-location error
          await tester.pumpWidget(
            wrap(
              CreateAutomationView(
                key: const ValueKey('case4_distinct_locations'),
                businessId: bizA,
                userId: userA,
                userPermissions: const ['settings.manage'],
                isOwner: false,
                repository: AutomationRepository(
                  dataSource: _TestAutomationDataSource(),
                ),
                parserContextLoader: (_) async => catalogCtx,
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byType(TextField).first,
            'When Silk Shirt Red / S drops below 8 at SoHo Boutique, transfer 12 units of Silk Shirt Red / S from Unknown Depot to SoHo Boutique.',
          );
          await tester.tap(find.text('AI Assist'));
          await tester.pumpAndSettle();

          // Tap destination "SoHo Boutique" as source_location
          final sohoChip = find.text('SoHo Boutique').first;
          await tester.tap(sohoChip);
          await tester.pumpAndSettle();

          expect(
            find.textContaining(
              'Source and destination locations must be distinct for a stock transfer.',
            ),
            findsWidgets,
          );
          // Must retain distinct_transfer_locations in clarification message (not report completion)
          expect(
            find.textContaining('distinct_transfer_locations'),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'replacing initialRule in the same tenant/repository invalidates pending save A and cannot unlock pending save B',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1200);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          final ruleA = buildRule(
            id: ruleA1,
            businessId: bizA,
            name: 'Editable Rule A',
          );
          final ruleB = buildRule(
            id: ruleA2,
            businessId: bizA,
            name: 'Editable Rule B',
          );

          final saveCompleterA = Completer<List<Map<String, dynamic>>>();
          final saveCompleterB = Completer<List<Map<String, dynamic>>>();

          final ds = _TestAutomationDataSource();
          ds.onGetRule = (businessId, ruleId) async {
            if (businessId == bizA && ruleId == ruleA1) {
              return [ruleA.toJson()];
            }
            if (businessId == bizA && ruleId == ruleA2) {
              return [ruleB.toJson()];
            }
            return const <dynamic>[];
          };
          ds.onUpdateRule =
              ({
                required String businessId,
                required String ruleId,
                required Map<String, dynamic> updates,
              }) {
                if (ruleId == ruleA1) return saveCompleterA.future;
                return saveCompleterB.future;
              };

          final sharedRepo = AutomationRepository(dataSource: ds);
          var activeRule = ruleA;
          var saveCallbacks = 0;
          late StateSetter setHostState;

          await tester.pumpWidget(
            wrap(
              StatefulBuilder(
                builder: (context, setState) {
                  setHostState = setState;
                  return CreateAutomationView(
                    businessId: bizA,
                    userId: userA,
                    userPermissions: const ['settings.manage'],
                    isOwner: false,
                    initialRule: activeRule,
                    repository: sharedRepo,
                    parserContextLoader: (_) async =>
                        const AutomationParserContext(businessId: bizA),
                    onSaveDraft: () => saveCallbacks++,
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          // 1. Start saving Rule A
          await tester.ensureVisible(
            find.byKey(const Key('save_draft_button')),
          );
          await tester.tap(find.byKey(const Key('save_draft_button')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          expect(ds.updatedPayloads.length, equals(1));
          expect(ds.updatedPayloads[0]['id'], equals(ruleA1));
          expect(find.byType(CircularProgressIndicator), findsOneWidget);

          // 2. Replace initialRule with Rule B in the SAME tenant & SAME repository
          setHostState(() => activeRule = ruleB);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));

          // Busy state must reset and Rule B content must be loaded
          expect(find.byType(CircularProgressIndicator), findsNothing);
          expect(find.text('Editable Rule B'), findsWidgets);

          // 3. Start saving Rule B
          await tester.tap(find.byKey(const Key('save_draft_button')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          expect(ds.updatedPayloads.length, equals(2));
          expect(ds.updatedPayloads[1]['id'], equals(ruleA2));
          expect(find.byType(CircularProgressIndicator), findsOneWidget);

          // 4. Complete STALE Rule A save -> must NOT overwrite B, NOT notify, NOT invoke callback,
          //    and MUST NOT unlock Rule B's pending save!
          saveCompleterA.complete([ruleA.toJson()]);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));

          expect(saveCallbacks, equals(0));
          expect(find.textContaining('Editable Rule A'), findsNothing);
          expect(find.text('Editable Rule B'), findsWidgets);
          expect(find.byType(CircularProgressIndicator), findsOneWidget);

          // Duplicate tap on Rule B while B is still pending must remain blocked
          await tester.tap(find.byKey(const Key('save_draft_button')));
          await tester.pump();
          expect(ds.updatedPayloads.length, equals(2));

          // 5. Complete Rule B save -> callback fires once with Rule B intact
          saveCompleterB.complete([ruleB.toJson()]);
          await tester.pump();
          await tester.pumpAndSettle();
          expect(saveCallbacks, equals(1));
          expect(find.textContaining('Editable Rule B'), findsWidgets);
        },
      );
    },
  );
}
