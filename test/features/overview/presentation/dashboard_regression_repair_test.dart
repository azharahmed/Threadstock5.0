// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';
import 'package:threadstock/features/overview/domain/dashboard_layout_service.dart';
import 'package:threadstock/features/overview/presentation/widgets/dashboard_grid.dart';
import 'package:threadstock/features/overview/presentation/widgets/dashboard_widgets/global_search_widget.dart';
import 'package:threadstock/features/overview/presentation/widgets/dashboard_widgets/quick_actions_widget.dart';
import 'package:threadstock/features/overview/presentation/widgets/dashboard_widgets/customers_snapshot_widget.dart';
import 'package:threadstock/features/overview/presentation/widgets/dashboard_widgets/purchasing_snapshot_widget.dart';
import 'package:threadstock/features/overview/presentation/widgets/dashboard_widgets/ai_insight_widget.dart';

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
      {'type': 'customer', 'title': 'Azhar Ahmed', 'time': '1h ago'},
    ],
    aiInsight: 'Sales are up 12% compared to last week.',
    supplierCount: 8,
    pendingTransfersCount: 2,
    pendingTransfersDisplay: '2 transfers',
  );

  setUp(() async {
    AppPreferencesService.resetForTesting();
    AuthorizationService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      permissions: AuthorizationService.allCatalogPermissions,
    );
    await DashboardLayoutService.instance.resetToDefault();
  });

  group('GlobalSearchWidget Interaction & Focus', () {
    testWidgets('TextField receives click, keyboard focus, and typing', (
      tester,
    ) async {
      String? submittedQuery;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GlobalSearchWidget(onSearch: (q) => submittedQuery = q),
          ),
        ),
      );

      final searchField = find.byType(TextField);
      expect(searchField, findsOneWidget);

      // Tap to focus
      await tester.tap(searchField);
      await tester.pump();

      // Type text: Product1
      await tester.enterText(searchField, 'Product1');
      await tester.pump();
      expect(find.text('Product1'), findsOneWidget);

      // Type text: Azhar
      await tester.enterText(searchField, 'Azhar');
      await tester.pump();
      expect(find.text('Azhar'), findsOneWidget);

      // Type text: TS-2026-000001
      await tester.enterText(searchField, 'TS-2026-000001');
      await tester.pump();
      expect(find.text('TS-2026-000001'), findsOneWidget);

      // Clear button tap
      final clearIcon = find.byIcon(Icons.close_rounded);
      expect(clearIcon, findsOneWidget);
      await tester.tap(clearIcon);
      await tester.pump();
      expect(find.text('TS-2026-000001'), findsNothing);

      // Submit search query
      await tester.enterText(searchField, 'Linen Shirt');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(submittedQuery, 'Linen Shirt');
    });

    testWidgets('Ctrl+K keyboard shortcut and chip tap requests focus', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: GlobalSearchWidget())),
      );

      final ctrlKChip = find.text('Ctrl+K');
      expect(ctrlKChip, findsOneWidget);

      await tester.tap(ctrlKChip);
      await tester.pump();

      // TextField has focus
      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.focusNode?.hasFocus, isTrue);
    });
  });

  group('QuickActionsWidget Functional Verification', () {
    testWidgets('all action buttons respond to clicks and invoke callbacks', (
      tester,
    ) async {
      bool newSaleCalled = false;
      bool addProductCalled = false;
      bool adjustStockCalled = false;
      bool createPOCalled = false;
      bool transferCalled = false;
      bool addCustomerCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QuickActionsWidget(
              onNewSale: () => newSaleCalled = true,
              onAddProduct: () => addProductCalled = true,
              onAdjustStock: () => adjustStockCalled = true,
              onCreatePO: () => createPOCalled = true,
              onCreateTransfer: () => transferCalled = true,
              onAddCustomer: () => addCustomerCalled = true,
            ),
          ),
        ),
      );

      await tester.tap(find.text('New Sale'));
      expect(newSaleCalled, isTrue);

      await tester.tap(find.text('Add Product'));
      expect(addProductCalled, isTrue);

      await tester.tap(find.text('Adjust Stock'));
      expect(adjustStockCalled, isTrue);

      await tester.tap(find.text('Create PO'));
      expect(createPOCalled, isTrue);

      await tester.tap(find.text('Transfer'));
      expect(transferCalled, isTrue);

      await tester.tap(find.text('Add Customer'));
      expect(addCustomerCalled, isTrue);
    });
  });

  group('DashboardGrid Semantics and Layout Integrity', () {
    testWidgets(
      'restores full 5-row approved default layout with all 14 widgets',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final layoutService = DashboardLayoutService.instance;
        await layoutService.resetToDefault();

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: DashboardGrid(data: mockData)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Row 1: Search & Quick Actions
        expect(find.text('Search ThreadStock'), findsOneWidget);
        expect(find.text('Quick Actions'), findsOneWidget);

        // Row 2: Today's Sales, Total Stock, Low-Stock SKUs, Pending Transfers
        expect(find.text("Today's Sales"), findsOneWidget);
        expect(find.text('Total Stock'), findsOneWidget);
        expect(find.text('Low-Stock SKUs'), findsOneWidget);
        expect(find.text('Pending Transfers'), findsOneWidget);

        // Row 3: Sales Trend & Recent Activity
        expect(find.text('Sales Trend'), findsOneWidget);
        expect(find.text('Recent Activity'), findsOneWidget);

        // Row 4: Stock Health, Inventory Snapshot, Top Categories
        expect(find.text('Stock Health'), findsOneWidget);
        expect(find.text('Inventory Snapshot'), findsOneWidget);
        expect(find.text('Top Categories'), findsOneWidget);

        // Row 5: Customers, Purchasing, ThreadStock AI
        expect(find.byType(CustomersSnapshotWidget), findsOneWidget);
        expect(find.byType(PurchasingSnapshotWidget), findsOneWidget);
        expect(find.byType(AiInsightWidget), findsOneWidget);
      },
    );

    testWidgets(
      'customize mode drag handle works with ZERO semantics assertions',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final layoutService = DashboardLayoutService.instance;
        await layoutService.resetToDefault();

        // Enter customize mode
        layoutService.setCustomizing(true);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: DashboardGrid(data: mockData)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Customize Overview Dashboard'), findsOneWidget);
        expect(find.text('Reset to Default'), findsOneWidget);

        // Drag indicator handles are present
        final dragHandles = find.byIcon(Icons.drag_indicator_rounded);
        expect(dragHandles, findsWidgets);

        // Initiate a drag on the first handle
        final firstHandle = dragHandles.first;
        final gesture = await tester.startGesture(
          tester.getCenter(firstHandle),
        );
        await tester.pump();
        await gesture.moveBy(const Offset(100, 50));
        await tester.pump();

        // Cancel drag
        await gesture.cancel();
        await tester.pumpAndSettle();

        // Exit customize mode
        layoutService.setCustomizing(false);
        await tester.pumpAndSettle();

        expect(find.text('Customize Overview Dashboard'), findsNothing);
        expect(find.text('Search ThreadStock'), findsOneWidget);
      },
    );

    testWidgets(
      'removing widget via red close button updates layout state and can be reset',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final layoutService = DashboardLayoutService.instance;
        await layoutService.resetToDefault();
        layoutService.setCustomizing(true);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: DashboardGrid(data: mockData)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Count initial widgets
        expect(layoutService.currentLayout.length, 14);

        // Click remove button on a removable widget
        final removeButtons = find.byIcon(Icons.close_rounded);
        expect(removeButtons, findsWidgets);

        await tester.tap(removeButtons.first);
        await tester.pumpAndSettle();

        // Layout has 13 widgets now
        expect(layoutService.currentLayout.length, 13);

        // Click Reset to Default
        await tester.tap(find.text('Reset to Default'));
        await tester.pumpAndSettle();

        // Restored to 14
        expect(layoutService.currentLayout.length, 14);
      },
    );
  });
}
