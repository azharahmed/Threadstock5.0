import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/automations/domain/models/automation_action.dart';
import 'package:threadstock/features/automations/domain/models/automation_condition.dart';
import 'package:threadstock/features/automations/domain/models/automation_rule.dart';

void main() {
  group('Automation Domain Contracts (Server-Authoritative V1)', () {
    test(
      'stock coverage condition avoids division by zero when average daily sales is 0',
      () {
        const condition = AutomationCondition(
          field: 'projected_stock_coverage_days',
          operator: ConditionOperator.lessThan,
          value: 14,
          lookbackDays: 30,
        );

        // available_qty = 100, averageDailySales = 0 -> evaluates safely to false
        expect(
          condition.evaluate({'available_qty': 100, 'average_daily_sales': 0.0}),
          isFalse,
        );

        // available_qty = 10, averageDailySales = 2/day -> 5 days coverage < 14
        expect(
          condition.evaluate({'available_qty': 10, 'average_daily_sales': 2.0}),
          isTrue,
        );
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

        // 110 - 20 = 90 (< 100 threshold) -> false
        expect(
          surplusCondition.evaluate({
            'source_available': 110,
            'reserve_buffer': 20,
          }),
          isFalse,
        );

        // 150 - 20 = 130 (> 100 threshold) -> true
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
      'action permission metadata requires explicit purchasing and transfer capabilities',
      () {
        expect(
          AutomationActionType.createDraftPurchaseOrder.requiredPermission,
          equals('purchasing.manage'),
        );
        expect(
          AutomationActionType.createDraftTransfer.requiredPermission,
          equals('transfers.manage'),
        );
        expect(
          AutomationActionType.createDraftPurchaseOrder.isSupportedInEnvironment,
          isTrue,
        );
        expect(
          AutomationActionType.createDraftTransfer.isSupportedInEnvironment,
          isTrue,
        );
      },
    );

    test('email and notification actions are marked unsupported honestly in V1', () {
      expect(AutomationActionType.emailOwner.isSupportedInEnvironment, isFalse);
      expect(AutomationActionType.emailUser.isSupportedInEnvironment, isFalse);
      expect(AutomationActionType.notifyOwner.isSupportedInEnvironment, isFalse);
      expect(AutomationActionType.notifyUser.isSupportedInEnvironment, isFalse);
    });

    test('failure policy serializes auto-pause configuration faithfully', () {
      const policy = AutomationFailurePolicy(
        maxConsecutiveFailures: 3,
        autoPause: true,
        consecutiveFailureCount: 2,
      );

      final roundTripped = AutomationFailurePolicy.fromJson(policy.toJson());
      expect(roundTripped.maxConsecutiveFailures, equals(3));
      expect(roundTripped.autoPause, isTrue);
      expect(roundTripped.consecutiveFailureCount, equals(2));
    });
  });
}
