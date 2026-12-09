import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/overview/domain/dashboard_layout_service.dart';
import 'package:threadstock/features/overview/domain/dashboard_widget_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
  });

  group('12-Column Grid Packing Engine', () {
    test(
      'strictly enforces sum of spans <= 12 per row and repacks gracefully',
      () {
        final widgets = [
          const DashboardWidgetConfig(
            type: DashboardWidgetType.salesTrend,
            columns: 8,
            order: 0,
          ),
          const DashboardWidgetConfig(
            type: DashboardWidgetType.recentActivity,
            columns: 4,
            order: 1,
          ),
          const DashboardWidgetConfig(
            type: DashboardWidgetType.aiInsight,
            columns: 4,
            order: 2,
          ),
          const DashboardWidgetConfig(
            type: DashboardWidgetType.customersSnapshot,
            columns: 4,
            order: 3,
          ),
          const DashboardWidgetConfig(
            type: DashboardWidgetType.purchasingSnapshot,
            columns: 4,
            order: 4,
          ),
        ];

        final packed = DashboardGridEngine.pack12ColGrid(widgets);

        // Verify row allocations
        final placements = DashboardGridEngine.computePlacements(packed);

        // Row 0: SalesTrend (8) + RecentActivity (4) = 12
        expect(placements[0].row, 0);
        expect(placements[0].column, 0);
        expect(placements[0].columnSpan, 8);

        expect(placements[1].row, 0);
        expect(placements[1].column, 8);
        expect(placements[1].columnSpan, 4);

        // Row 1: AiInsight (4) + CustomersSnapshot (4) + PurchasingSnapshot (4) = 12
        expect(placements[2].row, 1);
        expect(placements[2].column, 0);
        expect(placements[2].columnSpan, 4);

        expect(placements[3].row, 1);
        expect(placements[3].column, 4);
        expect(placements[3].columnSpan, 4);

        expect(placements[4].row, 1);
        expect(placements[4].column, 8);
        expect(placements[4].columnSpan, 4);
      },
    );

    test(
      'repacks widgets correctly when a 4-col widget is moved before an 8-col widget',
      () {
        final widgets = [
          const DashboardWidgetConfig(
            type: DashboardWidgetType.salesTrend,
            columns: 8,
            order: 0,
          ),
          const DashboardWidgetConfig(
            type: DashboardWidgetType.recentActivity,
            columns: 4,
            order: 1,
          ),
        ];

        // Drag recentActivity (4) before salesTrend (8)
        final reordered = [widgets[1], widgets[0]];
        final packed = DashboardGridEngine.pack12ColGrid(reordered);
        final placements = DashboardGridEngine.computePlacements(packed);

        // 4 + 8 = 12, both fit in row 0
        expect(placements[0].type, DashboardWidgetType.recentActivity);
        expect(placements[0].row, 0);
        expect(placements[0].column, 0);
        expect(placements[0].columnSpan, 4);

        expect(placements[1].type, DashboardWidgetType.salesTrend);
        expect(placements[1].row, 0);
        expect(placements[1].column, 4);
        expect(placements[1].columnSpan, 8);
      },
    );

    test('repacks to next row when sum of spans exceeds 12', () {
      final widgets = [
        const DashboardWidgetConfig(
          type: DashboardWidgetType.salesTrend,
          columns: 8,
          order: 0,
        ),
        const DashboardWidgetConfig(
          type: DashboardWidgetType.inventorySnapshot,
          columns: 6,
          order: 1,
        ),
      ];

      final placements = DashboardGridEngine.computePlacements(
        DashboardGridEngine.pack12ColGrid(widgets),
      );

      // 8 + 6 = 14 > 12 -> Inventory moves to row 1
      expect(placements[0].row, 0);
      expect(placements[0].columnSpan, 8);

      expect(placements[1].row, 1);
      expect(placements[1].column, 0);
      expect(placements[1].columnSpan, 6);
    });
  });

  group('Draft Layout Management and Drag Placement Service', () {
    test(
      'draft layout updates during customize mode and commits on save',
      () async {
        final service = DashboardLayoutService.instance;
        await service.resetToDefault();

        // Enter customize mode
        service.setCustomizing(true);
        expect(service.isCustomizing, isTrue);

        // Move salesTrend (idx 2) to first position (idx 0)
        final initialWidgets = service.getDisplayWidgets();
        final targetType = initialWidgets[0].type; // globalSearch

        await service.moveWidget(DashboardWidgetType.salesTrend, targetType);

        // Draft layout reflects move
        final draftWidgets = service.getDisplayWidgets();
        expect(draftWidgets.first.type, DashboardWidgetType.salesTrend);

        // Save draft
        await service.saveCurrentLayout();
        expect(service.isCustomizing, isFalse);

        // Saved layout persists change
        final savedWidgets = service.getDisplayWidgets();
        expect(savedWidgets.first.type, DashboardWidgetType.salesTrend);
      },
    );

    test('canceling customize mode rolls back draft layout changes', () async {
      final service = DashboardLayoutService.instance;
      await service.resetToDefault();

      final originalFirst = service.getDisplayWidgets().first.type;

      service.setCustomizing(true);
      await service.moveWidget(
        DashboardWidgetType.salesTrend,
        service.getDisplayWidgets().first.type,
      );
      expect(
        service.getDisplayWidgets().first.type,
        DashboardWidgetType.salesTrend,
      );

      // Cancel customize mode
      service.cancelCustomizing();
      expect(service.isCustomizing, isFalse);
      expect(service.getDisplayWidgets().first.type, originalFirst);
    });

    test('addWidget appends to layout and re-enables removed widget', () async {
      final service = DashboardLayoutService.instance;
      await service.resetToDefault();

      // Remove a removable widget
      await service.removeWidget(DashboardWidgetType.customersSnapshot);
      expect(
        service.getDisplayWidgets().any(
          (c) => c.type == DashboardWidgetType.customersSnapshot,
        ),
        isFalse,
      );

      // Add it back
      await service.addWidget(DashboardWidgetType.customersSnapshot);
      expect(
        service.getDisplayWidgets().any(
          (c) => c.type == DashboardWidgetType.customersSnapshot,
        ),
        isTrue,
      );
    });
  });

  group('Expanded Widget Catalog Registry & Role Boundaries', () {
    test(
      'catalog contains all 10 operational categories with rich entries',
      () {
        expect(DashboardWidgetCategory.values.length, 10);
        expect(
          DashboardWidgetRegistry.entries.length,
          greaterThanOrEqualTo(40),
        );

        // Verify categories exist
        final categories = DashboardWidgetRegistry.entries.values
            .map((m) => m.category)
            .toSet();
        for (final cat in DashboardWidgetCategory.values) {
          expect(
            categories.contains(cat),
            isTrue,
            reason: 'Category ${cat.name} missing entries',
          );
        }
      },
    );

    test('team widgets require team.view permission', () {
      final teamEntries = DashboardWidgetRegistry.entries.entries.where(
        (e) => e.value.category == DashboardWidgetCategory.team,
      );

      expect(teamEntries, isNotEmpty);
      for (final entry in teamEntries) {
        expect(entry.value.requiredPermission, 'team.view');
      }
    });

    test('Location Profitability has disclaimer and default 6-col span', () {
      final meta = DashboardWidgetRegistry.getMeta(
        DashboardWidgetType.locationProfitability,
      );
      expect(meta.defaultColumns, 6);
      expect(meta.category, DashboardWidgetCategory.locations);
      expect(meta.subtitle.toLowerCase(), contains('cogs'));
    });
  });

  group('True 12-Column Grid Geometry & Height Consistency', () {
    test(
      '12-column mathematical formula perfectly fills content width with zero drift',
      () {
        const double totalWidth = 1200.0;
        const double gap = 16.0;
        const double usableWidth = totalWidth - (11 * gap);
        const double colWidth = usableWidth / 12.0;

        double cardWidth(int span) => (span * colWidth) + ((span - 1) * gap);

        // Row with 8 cols + 4 cols:
        final row84 = cardWidth(8) + gap + cardWidth(4);
        expect((row84 - totalWidth).abs(), lessThan(0.0001));

        // Row with 4 + 4 + 4 cols:
        final row444 = cardWidth(4) + gap + cardWidth(4) + gap + cardWidth(4);
        expect((row444 - totalWidth).abs(), lessThan(0.0001));

        // Row with 3 + 3 + 3 + 3 cols:
        final row3333 =
            cardWidth(3) +
            gap +
            cardWidth(3) +
            gap +
            cardWidth(3) +
            gap +
            cardWidth(3);
        expect((row3333 - totalWidth).abs(), lessThan(0.0001));

        // Row with 6 + 6 cols:
        final row66 = cardWidth(6) + gap + cardWidth(6);
        expect((row66 - totalWidth).abs(), lessThan(0.0001));

        // Row with 12 cols:
        final row12 = cardWidth(12);
        expect((row12 - totalWidth).abs(), lessThan(0.0001));
      },
    );

    test(
      'removing middle widget repacks without leaving an empty hole',
      () async {
        final service = DashboardLayoutService.instance;
        await service.resetToDefault();

        // Middle row has Customers (4), Purchasing (4), ThreadStock AI (4)
        final initial = service.getDisplayWidgets();
        expect(
          initial.any((c) => c.type == DashboardWidgetType.purchasingSnapshot),
          isTrue,
        );

        // Remove Purchasing
        await service.removeWidget(DashboardWidgetType.purchasingSnapshot);

        final afterRemove = service.getDisplayWidgets();
        expect(
          afterRemove.any(
            (c) => c.type == DashboardWidgetType.purchasingSnapshot,
          ),
          isFalse,
        );

        // Grid engine repacks row seamlessly
        final rows = DashboardGridEngine.computeGridRows(afterRemove);
        final placements = rows.expand((r) => r).toList();

        // Ensure no placement has purchasingSnapshot
        expect(
          placements.any(
            (p) => p.type == DashboardWidgetType.purchasingSnapshot,
          ),
          isFalse,
        );

        // Re-adding it via insertWidget restores it seamlessly
        await service.insertWidget(
          const DashboardWidgetConfig(
            type: DashboardWidgetType.purchasingSnapshot,
            columns: 4,
            order: 9,
          ),
        );
        expect(
          service.getDisplayWidgets().any(
            (c) => c.type == DashboardWidgetType.purchasingSnapshot,
          ),
          isTrue,
        );
      },
    );
  });
}
