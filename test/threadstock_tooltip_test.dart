import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/widgets/threadstock_tooltip.dart';

void main() {
  group('ThreadStockTooltip Component & Registry Tests', () {
    testWidgets(
      '1. ThreadStockTooltip provides semantic Tooltip and preserves message',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: ThreadStockTooltip.fromKey(
                  TooltipKey.todaysSales,
                  child: const Text('Today Sales KPI'),
                ),
              ),
            ),
          ),
        );

        // Verify Tooltip widget exists for screen readers and test finders
        expect(find.byType(Tooltip), findsOneWidget);
        final tooltip = tester.widget<Tooltip>(find.byType(Tooltip));
        expect(
          tooltip.message,
          equals(
            "Total value of completed sales today at the selected location.",
          ),
        );
        expect(find.text('Today Sales KPI'), findsOneWidget);
      },
    );

    testWidgets(
      '2. Registry contains canonical definitions with semantic icons & accents',
      (tester) async {
        final sales = ThreadStockTooltipRegistry.get(TooltipKey.todaysSales);
        expect(sales.accent, equals(TooltipAccent.sales));
        expect(sales.icon, equals(Icons.trending_up_rounded));

        final stock = ThreadStockTooltipRegistry.get(TooltipKey.totalStock);
        expect(stock.accent, equals(TooltipAccent.inventory));
        expect(stock.icon, equals(Icons.inventory_2_outlined));

        final low = ThreadStockTooltipRegistry.get(TooltipKey.lowStockSkus);
        expect(low.accent, equals(TooltipAccent.warning));

        final po = ThreadStockTooltipRegistry.get(TooltipKey.purchaseOrder);
        expect(po.accent, equals(TooltipAccent.purchasing));

        final ai = ThreadStockTooltipRegistry.get(TooltipKey.threadStockAi);
        expect(ai.accent, equals(TooltipAccent.ai));
      },
    );

    testWidgets('3. Disabled action factory formats reason cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ThreadStockTooltip.disabled(
                title: 'Add Stock',
                reason: 'You need inventory.adjust permission to change stock.',
                child: const ElevatedButton(
                  onPressed: null,
                  child: Text('Add Stock Disabled'),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(Tooltip), findsOneWidget);
      final tooltip = tester.widget<Tooltip>(find.byType(Tooltip));
      expect(
        tooltip.message,
        equals('You need inventory.adjust permission to change stock.'),
      );
    });
  });
}
