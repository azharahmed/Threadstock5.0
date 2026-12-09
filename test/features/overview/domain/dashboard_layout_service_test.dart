import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/overview/domain/dashboard_layout_service.dart';
import 'package:threadstock/features/overview/domain/dashboard_widget_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DashboardWidgetConfig', () {
    test('default layout contains all 14 defined widgets in correct order', () {
      final layout = DashboardWidgetRegistry.defaultLayout;
      expect(layout.length, 14);
      // Row 1
      expect(layout[0].type, DashboardWidgetType.globalSearch);
      expect(layout[0].columns, 8);
      expect(layout[1].type, DashboardWidgetType.quickActions);
      expect(layout[1].columns, 4);
      // Row 2
      expect(layout[2].type, DashboardWidgetType.netSales);
      expect(layout[2].columns, 3);
      expect(layout[3].type, DashboardWidgetType.totalStock);
      expect(layout[3].columns, 3);
      expect(layout[4].type, DashboardWidgetType.lowStock);
      expect(layout[4].columns, 3);
      expect(layout[5].type, DashboardWidgetType.pendingTransfers);
      expect(layout[5].columns, 3);
      // Row 3
      expect(layout[6].type, DashboardWidgetType.salesTrend);
      expect(layout[6].columns, 8);
      expect(layout[7].type, DashboardWidgetType.recentActivity);
      expect(layout[7].columns, 4);
      // Row 4
      expect(layout[8].type, DashboardWidgetType.stockHealth);
      expect(layout[8].columns, 5);
      expect(layout[9].type, DashboardWidgetType.inventorySnapshot);
      expect(layout[9].columns, 4);
      expect(layout[10].type, DashboardWidgetType.topCategories);
      expect(layout[10].columns, 3);
      // Row 5
      expect(layout[11].type, DashboardWidgetType.customersSnapshot);
      expect(layout[11].columns, 4);
      expect(layout[12].type, DashboardWidgetType.purchasingSnapshot);
      expect(layout[12].columns, 4);
      expect(layout[13].type, DashboardWidgetType.aiInsight);
      expect(layout[13].columns, 4);
    });

    test('serializes and deserializes correctly', () {
      const config = DashboardWidgetConfig(
        type: DashboardWidgetType.globalSearch,
        order: 0,
        visible: true,
        columns: 8,
      );
      final json = config.toJson();
      final revived = DashboardWidgetConfig.fromJson(json);
      expect(revived.type, DashboardWidgetType.globalSearch);
      expect(revived.order, 0);
      expect(revived.visible, true);
      expect(revived.columns, 8);
    });
  });

  group('DashboardLayoutService', () {
    final service = DashboardLayoutService.instance;

    setUp(() async {
      await service.resetToDefault();
    });

    test('reorders widgets correctly', () async {
      final initialFirst = service.currentLayout[0].type;
      final initialSecond = service.currentLayout[1].type;

      await service.reorder(0, 2);

      expect(service.currentLayout[0].type, initialSecond);
      expect(service.currentLayout[1].type, initialFirst);
    });

    test('removes removable widget completely from layout', () async {
      await service.removeWidget(DashboardWidgetType.globalSearch);
      expect(
        service.currentLayout.any(
          (c) => c.type == DashboardWidgetType.globalSearch,
        ),
        isFalse,
      );
      expect(
        service.getDisplayWidgets().any(
          (c) => c.type == DashboardWidgetType.globalSearch,
        ),
        isFalse,
      );
    });

    test('restores removed widget via insertWidget (Undo)', () async {
      await service.removeWidget(DashboardWidgetType.globalSearch);
      expect(
        service.currentLayout.any(
          (c) => c.type == DashboardWidgetType.globalSearch,
        ),
        isFalse,
      );

      await service.insertWidget(
        const DashboardWidgetConfig(
          type: DashboardWidgetType.globalSearch,
          columns: 8,
          order: 0,
        ),
        atIndex: 0,
      );
      expect(
        service.currentLayout.any(
          (c) => c.type == DashboardWidgetType.globalSearch,
        ),
        isTrue,
      );
      expect(
        service.currentLayout.first.type,
        DashboardWidgetType.globalSearch,
      );
    });

    test('resets back to default layout', () async {
      await service.removeWidget(DashboardWidgetType.globalSearch);
      await service.reorder(0, 5);
      await service.resetToDefault();

      expect(service.currentLayout.length, 14);
      expect(service.currentLayout[0].type, DashboardWidgetType.globalSearch);
      expect(service.currentLayout[0].visible, true);
    });

    test(
      'validates layout correctly rejecting corrupted or incomplete configurations',
      () {
        // Valid default layout
        expect(
          DashboardLayoutService.isLayoutValid(
            DashboardWidgetRegistry.defaultLayout,
          ),
          isTrue,
        );

        // Corrupted layout with only 2 widgets
        expect(
          DashboardLayoutService.isLayoutValid([
            const DashboardWidgetConfig(
              type: DashboardWidgetType.globalSearch,
              order: 0,
              columns: 8,
            ),
            const DashboardWidgetConfig(
              type: DashboardWidgetType.quickActions,
              order: 1,
              columns: 4,
            ),
          ]),
          isFalse,
        );

        // Layout with duplicate types
        expect(
          DashboardLayoutService.isLayoutValid([
            const DashboardWidgetConfig(
              type: DashboardWidgetType.globalSearch,
              order: 0,
              columns: 8,
            ),
            const DashboardWidgetConfig(
              type: DashboardWidgetType.globalSearch,
              order: 1,
              columns: 8,
            ),
            const DashboardWidgetConfig(
              type: DashboardWidgetType.quickActions,
              order: 2,
              columns: 4,
            ),
            const DashboardWidgetConfig(
              type: DashboardWidgetType.netSales,
              order: 3,
              columns: 3,
            ),
            const DashboardWidgetConfig(
              type: DashboardWidgetType.totalStock,
              order: 4,
              columns: 3,
            ),
          ]),
          isFalse,
        );
      },
    );
  });
}
