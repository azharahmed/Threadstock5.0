// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';
import 'package:threadstock/features/overview/domain/dashboard_layout_service.dart';
import 'package:threadstock/features/overview/domain/dashboard_widget_config.dart';
import 'package:threadstock/features/overview/presentation/widgets/dashboard_grid.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const mockData = DashboardData(
    userName: 'Azhar',
    locationName: 'Main Store',
    currencySymbol: '₹',
    todaySalesCents: 450000,
    totalStockCount: 120,
    lowStockCount: 4,
    completedSalesCount: 15,
    totalProductsCount: 25,
    stockHealth: {'inStock': 100, 'lowStock': 15, 'outOfStock': 5},
    stockHealthPercentages: {
      'inStock': '83.3%',
      'lowStock': '12.5%',
      'outOfStock': '4.2%',
    },
    stockHealthRatios: {
      'inStock': 0.833,
      'lowStock': 0.125,
      'outOfStock': 0.042,
    },
    topCategories: [
      {'name': 'Shirts', 'count': 45},
      {'name': 'Pants', 'count': 30},
    ],
    salesTrend: [
      {'date': 'Mon', 'amount': 50000},
      {'date': 'Tue', 'amount': 70000},
    ],
    recentActivities: [
      {'type': 'sale', 'title': 'Sale #101', 'time': '10m ago'},
    ],
    aiInsight: 'Sales are steady.',
    supplierCount: 8,
    pendingTransfersCount: 2,
    pendingTransfersDisplay: '2 transfers',
  );

  setUp(() async {
    AppPreferencesService.resetForTesting(businessId: 'biz-test-123');
    CurrentBusinessService.instance.setCurrentBusinessId('biz-test-123');
    AuthorizationService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      permissions: AuthorizationService.allCatalogPermissions,
    );
    final layoutService = DashboardLayoutService.instance;
    await layoutService.resetToDefault(
      businessId: 'biz-test-123',
      userId: 'owner',
    );
  });

  group('Draft Customization Architecture & Save Layout Button', () {
    testWidgets(
      'Save Layout button is disabled initially when clean and enabled when dirty',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final layoutService = DashboardLayoutService.instance;
        layoutService.setCustomizing(true);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: DashboardGrid(data: mockData)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Initially clean
        expect(layoutService.isDirty, isFalse);
        final saveButtonFinder = find.widgetWithText(
          ElevatedButton,
          'Save Layout',
        );
        expect(saveButtonFinder, findsOneWidget);
        final saveBtn = tester.widget<ElevatedButton>(saveButtonFinder);
        expect(saveBtn.onPressed, isNull); // Disabled!

        // Remove a widget -> draft changes, isDirty becomes true
        final removeButtons = find.byIcon(Icons.close_rounded);
        expect(removeButtons, findsWidgets);
        await tester.tap(removeButtons.first);
        await tester.pumpAndSettle();

        expect(layoutService.isDirty, isTrue);
        final enabledSaveBtn = tester.widget<ElevatedButton>(saveButtonFinder);
        expect(enabledSaveBtn.onPressed, isNotNull); // Enabled!
      },
    );

    testWidgets(
      'Cancel button restores persisted layout and discards draft changes',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final layoutService = DashboardLayoutService.instance;
        layoutService.setCustomizing(true);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: DashboardGrid(data: mockData)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(layoutService.currentLayout.length, 14);

        // Remove a widget
        final removeButtons = find.byIcon(Icons.close_rounded);
        await tester.tap(removeButtons.first);
        await tester.pumpAndSettle();

        expect(layoutService.currentLayout.length, 13);
        expect(layoutService.isDirty, isTrue);

        // Click Cancel -> dialog prompts to discard
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(find.text('Discard unsaved dashboard changes?'), findsOneWidget);
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();

        // Restored previous saved layout (14 widgets) and exited customize mode
        expect(layoutService.currentLayout.length, 14);
        expect(layoutService.isCustomizing, isFalse);
        expect(layoutService.isDirty, isFalse);
      },
    );

    testWidgets(
      'Save Layout persists draft to storage, shows toast, and exits customize mode',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final layoutService = DashboardLayoutService.instance;
        layoutService.setCustomizing(true);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: DashboardGrid(data: mockData)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Remove a widget
        final removeButtons = find.byIcon(Icons.close_rounded);
        await tester.tap(removeButtons.first);
        await tester.pumpAndSettle();

        expect(layoutService.currentLayout.length, 13);
        expect(layoutService.isDirty, isTrue);

        // Click Save Layout
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save Layout'));
        await tester.pumpAndSettle();

        expect(find.text('Layout saved'), findsOneWidget);
        expect(layoutService.isCustomizing, isFalse);
        expect(layoutService.isDirty, isFalse);

        // Verify persisted layout has 13 widgets
        expect(layoutService.currentLayout.length, 13);
        final stored = AppPreferencesService.instance.getDashboardLayout(
          'biz-test-123',
          userId: 'owner',
        );
        expect(stored?.length, 13);
      },
    );

    testWidgets(
      'Reset to Default modifies draft only and requires Save Layout to persist',
      (tester) async {
        final layoutService = DashboardLayoutService.instance;
        // Start with custom 13 widgets
        layoutService.setCustomizing(true);
        await layoutService.removeWidget(DashboardWidgetType.aiInsight);
        await layoutService.saveCurrentLayout(
          businessId: 'biz-test-123',
          userId: 'owner',
        );
        expect(layoutService.currentLayout.length, 13);

        // Enter customize mode again
        layoutService.setCustomizing(true);
        expect(layoutService.isDirty, isFalse);

        // Reset to Default in customize mode
        await layoutService.resetToDefault(
          businessId: 'biz-test-123',
          userId: 'owner',
        );
        expect(layoutService.isDirty, isTrue);
        expect(layoutService.currentLayout.length, 14);

        // Cancel instead of save
        layoutService.cancelCustomizing();
        // Should revert back to the saved 13-widget layout!
        expect(layoutService.currentLayout.length, 13);
      },
    );

    testWidgets('Persistence is scoped per business and user ID', (
      tester,
    ) async {
      final layoutService = DashboardLayoutService.instance;

      // Save custom layout for User 1 in Business A
      layoutService.setCustomizing(true);
      await layoutService.removeWidget(DashboardWidgetType.aiInsight);
      await layoutService.saveCurrentLayout(
        businessId: 'biz-A',
        userId: 'user-1',
      );

      // Load for User 2 in Business A
      await layoutService.loadLayout(businessId: 'biz-A', userId: 'user-2');
      // User 2 should have the default layout (14 widgets), not User 1's custom layout
      expect(layoutService.currentLayout.length, 14);

      // Load for User 1 in Business B
      await layoutService.loadLayout(businessId: 'biz-B', userId: 'user-1');
      // User 1 in Business B gets default layout (14 widgets)
      expect(layoutService.currentLayout.length, 14);

      // Load for User 1 in Business A
      await layoutService.loadLayout(businessId: 'biz-A', userId: 'user-1');
      // User 1's custom layout (13 widgets) is intact
      expect(layoutService.currentLayout.length, 13);
    });
  });

  group('Drag Auto-Scroll Execution & Viewport Edge Zones', () {
    testWidgets(
      'Auto-scrolls downward when dragging widget near bottom viewport edge and stops on end',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final scrollController = ScrollController();
        final layoutService = DashboardLayoutService.instance;
        layoutService.setCustomizing(true);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                controller: scrollController,
                child: DashboardGrid(
                  data: mockData,
                  scrollController: scrollController,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(scrollController.offset, 0.0);

        // Find first card item
        final cardFinder = find.byType(DashboardGridCardItem);
        expect(cardFinder, findsWidgets);
        final firstCard = tester.widget<DashboardGridCardItem>(
          cardFinder.first,
        );

        // Trigger drag update into bottom edge zone (Y = 760 in 800px viewport)
        firstCard.onDragUpdate?.call(const Offset(500, 760));
        await tester.pump(const Duration(milliseconds: 100));

        // Scroll position must have moved downward!
        expect(scrollController.offset, greaterThan(0.0));

        // Release drag
        firstCard.onDragEnd?.call();
        await tester.pumpAndSettle();

        final offsetAfterDrop = scrollController.offset;
        await tester.pump(const Duration(milliseconds: 100));
        // Auto-scrolling must have stopped immediately after drag end!
        expect(scrollController.offset, equals(offsetAfterDrop));
      },
    );

    testWidgets(
      'Auto-scrolls upward when dragging widget near top viewport edge',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final scrollController = ScrollController();
        final layoutService = DashboardLayoutService.instance;
        layoutService.setCustomizing(true);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                controller: scrollController,
                child: DashboardGrid(
                  data: mockData,
                  scrollController: scrollController,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Scroll down first
        scrollController.jumpTo(300.0);
        await tester.pumpAndSettle();
        expect(scrollController.offset, 300.0);

        final cardFinder = find.byType(DashboardGridCardItem);
        expect(cardFinder, findsWidgets);
        final firstCard = tester.widget<DashboardGridCardItem>(
          cardFinder.first,
        );

        // Trigger drag update into top edge zone (Y = 20 in 800px viewport)
        firstCard.onDragUpdate?.call(const Offset(500, 20));
        await tester.pump(const Duration(milliseconds: 100));

        // Scroll offset should have scrolled upward (decreased from 300)
        expect(scrollController.offset, lessThan(300.0));

        // End drag
        firstCard.onDragEnd?.call();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Visual edge cues appear during active auto-scroll and disappear on stop',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final scrollController = ScrollController();
        final layoutService = DashboardLayoutService.instance;
        layoutService.setCustomizing(true);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                controller: scrollController,
                child: DashboardGrid(
                  data: mockData,
                  scrollController: scrollController,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Initially no chevron indicator
        expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsNothing);

        final cardFinder = find.byType(DashboardGridCardItem);
        expect(cardFinder, findsWidgets);
        final firstCard = tester.widget<DashboardGridCardItem>(
          cardFinder.first,
        );

        // Move into bottom zone
        firstCard.onDragUpdate?.call(const Offset(500, 770));
        await tester.pump();

        // Downward cue is visible
        expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsOneWidget);

        // Move out of edge zone (to center of viewport Y = 400)
        firstCard.onDragUpdate?.call(const Offset(500, 400));
        await tester.pump();

        // Downward cue disappeared
        expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsNothing);

        firstCard.onDragEnd?.call();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Auto-scrolls upward when pointer is at or above sticky toolbar (pointerY <= viewportTop)',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final scrollController = ScrollController();
        final layoutService = DashboardLayoutService.instance;
        layoutService.setCustomizing(true);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  // Sticky toolbar container occupying top 60px
                  const SizedBox(height: 60, width: double.infinity),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: scrollController,
                      child: DashboardGrid(
                        data: mockData,
                        scrollController: scrollController,
                        hasExternalToolbar: true,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Scroll down 400px
        scrollController.jumpTo(400.0);
        await tester.pumpAndSettle();
        expect(scrollController.offset, 400.0);

        final cardFinder = find.byType(DashboardGridCardItem);
        expect(cardFinder, findsWidgets);
        final firstCard = tester.widget<DashboardGridCardItem>(
          cardFinder.first,
        );

        // Viewport starts at Y = 60. Pointer at Y = 40 is ON/ABOVE the sticky toolbar!
        firstCard.onDragUpdate?.call(const Offset(500, 40));
        await tester.pump(const Duration(milliseconds: 100));

        // Must scroll upward even though pointer is above viewportTop
        expect(scrollController.offset, lessThan(400.0));

        firstCard.onDragEnd?.call();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Does not jitter or overscroll when already at top (minScrollExtent)',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final scrollController = ScrollController();
        final layoutService = DashboardLayoutService.instance;
        layoutService.setCustomizing(true);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                controller: scrollController,
                child: DashboardGrid(
                  data: mockData,
                  scrollController: scrollController,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(scrollController.offset, 0.0);

        final cardFinder = find.byType(DashboardGridCardItem);
        final firstCard = tester.widget<DashboardGridCardItem>(
          cardFinder.first,
        );

        // Pointer in top zone when already at 0.0
        firstCard.onDragUpdate?.call(const Offset(500, 10));
        await tester.pump(const Duration(milliseconds: 100));

        // Offset must stay exactly 0.0 without jitter
        expect(scrollController.offset, 0.0);

        firstCard.onDragEnd?.call();
        await tester.pumpAndSettle();
      },
    );
  });
}
