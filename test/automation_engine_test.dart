import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/automations/domain/models/automation_action.dart';
import 'package:threadstock/features/automations/domain/models/automation_condition.dart';
import 'package:threadstock/features/automations/domain/models/automation_rule.dart';
import 'package:threadstock/features/automations/domain/models/automation_run.dart';
import 'package:threadstock/features/automations/domain/services/automation_engine.dart';

void main() {
  group('AutomationEngine Execution Tests', () {
    late AutomationEngine engine;

    setUp(() {
      engine = AutomationEngine();
    });

    test('draft rules never execute in production and are skipped safely', () {
      final rule = AutomationRule(
        id: 'rule-draft-1',
        businessId: 'biz-test',
        name: 'Draft Alert',
        status: AutomationRuleStatus.draft,
        triggerType: AutomationTriggerType.inventoryBelowThreshold,
        actions: const [
          AutomationAction(
            type: AutomationActionType.notifyUser,
            message: 'Test message',
          ),
        ],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final result = engine.execute(
        rule: rule,
        context: {'available_qty': 5, 'threshold': 10},
        isDryRun: false,
      );

      expect(result.status, equals(AutomationRunStatus.skipped));
      expect(result.message, contains('Draft rules do not execute'));
      expect(result.run, isNull);
    });

    test('paused rules never execute in production and are skipped safely', () {
      final rule = AutomationRule(
        id: 'rule-paused-1',
        businessId: 'biz-test',
        name: 'Paused Alert',
        status: AutomationRuleStatus.paused,
        triggerType: AutomationTriggerType.inventoryBelowThreshold,
        actions: const [
          AutomationAction(
            type: AutomationActionType.notifyUser,
            message: 'Test message',
          ),
        ],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final result = engine.execute(
        rule: rule,
        context: {'available_qty': 5, 'threshold': 10},
        isDryRun: false,
      );

      expect(result.status, equals(AutomationRunStatus.skipped));
      expect(result.message, contains('paused'));
    });

    test(
      'dry run simulation executes safely without mutations even on draft rules',
      () {
        final rule = AutomationRule(
          id: 'rule-dry-1',
          businessId: 'biz-test',
          name: 'Dry Run Test',
          status: AutomationRuleStatus.draft,
          triggerType: AutomationTriggerType.inventoryBelowThreshold,
          actions: const [
            AutomationAction(
              type: AutomationActionType.createDraftPurchaseOrder,
              supplierName: 'Vendor A',
              quantityUnits: 25,
            ),
            AutomationAction(
              type: AutomationActionType.notifyUser,
              message: 'Dry alert',
            ),
          ],
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        final result = engine.execute(
          rule: rule,
          context: {'available_qty': 4, 'threshold': 10},
          isDryRun: true,
          userPermissions: {'purchasing.manage'},
        );

        expect(result.status, equals(AutomationRunStatus.succeeded));
        expect(result.isDryRun, isTrue);
        expect(result.wouldTrigger, isTrue);
        expect(result.proposedActions.length, equals(2));
        expect(result.steps.length, greaterThanOrEqualTo(1));
      },
    );

    test(
      'idempotency deduplication skips duplicate execution on retried event',
      () {
        final rule = AutomationRule(
          id: 'rule-idempotent-1',
          businessId: 'biz-test',
          name: 'Active Rule',
          status: AutomationRuleStatus.active,
          triggerType: AutomationTriggerType.saleCompleted,
          actions: const [
            AutomationAction(type: AutomationActionType.logAuditEvent),
          ],
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        const idempotencyKey = 'idem-unique-key-12345';

        // First run succeeds
        final first = engine.execute(
          rule: rule,
          context: {'transaction_id': 'txn-1'},
          idempotencyKey: idempotencyKey,
        );
        expect(first.status, equals(AutomationRunStatus.succeeded));

        // Retry with same idempotency key is skipped
        final second = engine.execute(
          rule: rule,
          context: {'transaction_id': 'txn-1'},
          idempotencyKey: idempotencyKey,
        );
        expect(second.status, equals(AutomationRunStatus.skipped));
        expect(second.message, contains('Duplicate execution skipped'));
      },
    );

    test(
      'stock coverage condition avoids division by zero when average daily sales is 0',
      () {
        const condition = AutomationCondition(
          field: 'projected_stock_coverage_days',
          operator: ConditionOperator.lessThan,
          value: 14,
          lookbackDays: 30,
        );

        // available_qty = 100, but averageDailySales = 0
        final contextWithZeroSales = {
          'available_qty': 100,
          'average_daily_sales': 0.0,
        };

        // Must NOT throw divide-by-zero, evaluates safely to false (no measurable depletion)
        final passed = condition.evaluate(contextWithZeroSales);
        expect(passed, isFalse);

        // Context with positive sales velocity (available: 10, sales: 2/day -> 5 days coverage < 14)
        final contextWithDepletion = {
          'available_qty': 10,
          'average_daily_sales': 2.0,
        };
        expect(condition.evaluate(contextWithDepletion), isTrue);
      },
    );

    test(
      'regional surplus condition evaluates available minus reserve buffer correctly',
      () {
        const surplusCondition = AutomationCondition(
          field: 'regional_surplus',
          operator: ConditionOperator.greaterThan,
          value: 100,
          reserveBuffer: 20,
        );

        // Case 1: source_available = 110, reserve = 20 -> net surplus 90 (< 100 threshold) -> Fails
        expect(
          surplusCondition.evaluate({
            'source_available': 110,
            'reserve_buffer': 20,
          }),
          isFalse,
        );

        // Case 2: source_available = 150, reserve = 20 -> net surplus 130 (> 100 threshold) -> Passes
        expect(
          surplusCondition.evaluate({
            'source_available': 150,
            'reserve_buffer': 20,
          }),
          isTrue,
        );
      },
    );

    test(
      'underlying action permissions are enforced: purchasing.manage required for draft PO',
      () {
        final poRule = AutomationRule(
          id: 'rule-po-perm-1',
          businessId: 'biz-test',
          name: 'Auto PO Rule',
          status: AutomationRuleStatus.active,
          triggerType: AutomationTriggerType.inventoryBelowThreshold,
          actions: const [
            AutomationAction(
              type: AutomationActionType.createDraftPurchaseOrder,
              supplierName: 'Supplier A',
              quantityUnits: 50,
            ),
          ],
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        // User without purchasing.manage is denied
        final deniedResult = engine.execute(
          rule: poRule,
          context: {'available_qty': 2, 'threshold': 10},
          userPermissions: {'inventory.view', 'sales.view'},
          isOwner: false,
        );
        expect(deniedResult.status, equals(AutomationRunStatus.failed));
        expect(deniedResult.message, contains('Permission denied'));

        // User with purchasing.manage succeeds
        final allowedResult = engine.execute(
          rule: poRule,
          context: {'available_qty': 2, 'threshold': 10},
          userPermissions: {'purchasing.manage'},
          isOwner: false,
        );
        expect(allowedResult.status, equals(AutomationRunStatus.succeeded));
      },
    );

    test('email actions are marked unsupported honestly in V1 environment', () {
      final emailRule = AutomationRule(
        id: 'rule-email-1',
        businessId: 'biz-test',
        name: 'Email Alert',
        status: AutomationRuleStatus.active,
        triggerType: AutomationTriggerType.inventoryBelowThreshold,
        actions: const [
          AutomationAction(
            type: AutomationActionType.emailOwner,
            message: 'Stock alert',
          ),
        ],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final result = engine.execute(
        rule: emailRule,
        context: {'available_qty': 2, 'threshold': 10},
        isOwner: true,
      );

      expect(result.status, equals(AutomationRunStatus.failed));
      expect(result.message, contains('not supported'));
    });

    test(
      'failure policy flags auto-pause when consecutive failures reach threshold',
      () {
        final failingRule = AutomationRule(
          id: 'rule-fail-1',
          businessId: 'biz-test',
          name: 'Failing Rule',
          status: AutomationRuleStatus.active,
          triggerType: AutomationTriggerType.inventoryBelowThreshold,
          actions: const [
            AutomationAction(
              type: AutomationActionType.emailUser,
            ), // unsupported action triggers failure
          ],
          failurePolicy: const AutomationFailurePolicy(
            maxConsecutiveFailures: 3,
            autoPause: true,
            consecutiveFailureCount:
                2, // 2 previous failures + 1 current = 3 -> triggers auto-pause
          ),
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        final result = engine.execute(
          rule: failingRule,
          context: {'available_qty': 1, 'threshold': 5},
          isOwner: true,
        );

        expect(result.status, equals(AutomationRunStatus.failed));
        expect(result.ruleAutoPaused, isTrue);
      },
    );
  });
}
