import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/automations/data/automation_repository.dart';
import 'package:threadstock/features/automations/domain/services/automation_ai_parser.dart';
import 'package:threadstock/features/automations/presentation/widgets/create_automation_view.dart';

class _PreviewFakeDataSource implements AutomationDataSource {
  @override
  Future<dynamic> testRunRuleRpc(Map<String, dynamic> params) async => {
    'dry_run': true,
    'persisted': false,
    'status': 'would_execute',
    'would_execute': true,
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
        'type': 'log_audit_event',
        'is_supported': true,
        'is_complete': true,
        'is_executable': true,
        'blocked_reasons': <String>[],
      },
    ],
    'blocked_actions': <dynamic>[],
  };

  @override
  Future<dynamic> executeRuleRpc(Map<String, dynamic> params) async =>
      const <String, dynamic>{};
  @override
  Future<dynamic> getRule(String businessId, String ruleId) async =>
      const <dynamic>[];
  @override
  Future<dynamic> getRun(String businessId, String runId) async =>
      const <dynamic>[];
  @override
  Future<dynamic> insertRule(Map<String, dynamic> payload) async => [payload];
  @override
  Future<dynamic> insertRun(Map<String, dynamic> runPayload) async =>
      throw UnimplementedError();
  @override
  Future<dynamic> insertRunSteps(List<Map<String, dynamic>> stepPayloads) async =>
      throw UnimplementedError();
  @override
  Future<dynamic> listRules(String businessId) async => const <dynamic>[];
  @override
  Future<dynamic> listRunSteps(String businessId, String runId) async =>
      const <dynamic>[];
  @override
  Future<dynamic> listRunsForBusiness(
    String businessId, {
    required int limit,
  }) async => const <dynamic>[];
  @override
  Future<dynamic> listRunsForRule(String businessId, String ruleId) async =>
      const <dynamic>[];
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
}

void main() {
  const testBizId = '11111111-1111-4111-8111-111111111111';
  const testUserId = '99999999-1111-4111-8111-111111111111';

  Widget buildTestableWidget(Widget child) {
    return MaterialApp(home: Scaffold(body: child));
  }

  CreateAutomationView buildViewWithContext() => CreateAutomationView(
    businessId: testBizId,
    userId: testUserId,
    userPermissions: const ['settings.manage'],
    isOwner: false,
    repository: AutomationRepository(dataSource: _PreviewFakeDataSource()),
    parserContextLoader: (_) async =>
        const AutomationParserContext(businessId: testBizId),
  );

  group('CreateAutomationView UI Tests', () {
    testWidgets('renders Create Automation screen with dual-panel layout', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(buildTestableWidget(buildViewWithContext()));
      await tester.pumpAndSettle();

      expect(find.text('Create Automation'), findsOneWidget);
      expect(
        find.text('Describe what you want to automate...'),
        findsOneWidget,
      );
      expect(find.text('AI Assist'), findsOneWidget);
      expect(find.text('Rule Settings & Controls'), findsOneWidget);
      expect(find.text('Save & Activate'), findsOneWidget);
      expect(find.text('Test Run'), findsOneWidget);
      expect(find.text('Save Draft'), findsOneWidget);
    });

    testWidgets(
      '"say hi to owner" displays clarification chips, does NOT fabricate stock/transfer steps, and preserves unsupported warning after schedule selection',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(buildTestableWidget(buildViewWithContext()));
        await tester.pumpAndSettle();

        final promptField = find.byType(TextField).first;
        await tester.enterText(promptField, 'say hi to owner');
        await tester.pumpAndSettle();

        final aiAssistBtn = find.text('AI Assist');
        await tester.tap(aiAssistBtn);
        await tester.pumpAndSettle();

        expect(find.text('When should this message be sent?'), findsOneWidget);
        expect(find.text('Run manually'), findsOneWidget);
        expect(find.text('Daily at 09:00 AM'), findsOneWidget);
        expect(find.text('Weekly on Monday at 09:00 AM'), findsOneWidget);

        expect(find.text('Stock Coverage Limit'), findsNothing);
        expect(find.text('Regional Stock Availability Check'), findsNothing);
        expect(find.text('Draft Transfer & Dispatch'), findsNothing);

        await tester.tap(find.text('Daily at 09:00 AM'));
        await tester.pumpAndSettle();

        expect(find.text('When should this message be sent?'), findsNothing);
        expect(find.text('Owner Greeting'), findsOneWidget);
        expect(
          find.byKey(const Key('unsupported_channel_banner')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'manual toggle of Auto-create draft PO dynamically updates flow steps without AI',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(buildTestableWidget(buildViewWithContext()));
        await tester.pumpAndSettle();

        // Starts clean with no fabricated draft PO action
        expect(
          find.textContaining('Create Draft Purchase Order'),
          findsNothing,
        );

        // Toggle Auto-create draft PO ON
        final checkbox = find.byType(Checkbox).first;
        await tester.ensureVisible(checkbox);
        await tester.pumpAndSettle();
        await tester.tap(checkbox);
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Create Draft Purchase Order'),
          findsOneWidget,
        );

        // Toggle it back OFF
        await tester.tap(checkbox);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Create Draft Purchase Order'),
          findsNothing,
        );
      },
    );

    testWidgets('Test Run button opens non-mutating Dry Run preview dialog', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(buildTestableWidget(buildViewWithContext()));
      await tester.pumpAndSettle();

      final testRunBtn = find.text('Test Run');
      await tester.ensureVisible(testRunBtn);
      await tester.pumpAndSettle();
      await tester.tap(testRunBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('preview_confirm_button')));
      await tester.pumpAndSettle();

      expect(
        find.text('Authoritative Server Preview (Dry Run)'),
        findsOneWidget,
      );
      expect(
        find.textContaining('would_execute: true'),
        findsOneWidget,
      );
      expect(find.text('Done'), findsOneWidget);

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(
        find.text('Authoritative Server Preview (Dry Run)'),
        findsNothing,
      );
    });
  });
}
