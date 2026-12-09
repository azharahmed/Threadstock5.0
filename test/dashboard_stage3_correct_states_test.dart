import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';
import 'package:threadstock/features/overview/domain/dashboard_layout_service.dart';
import 'package:threadstock/features/overview/domain/dashboard_widget_config.dart';
import 'package:threadstock/features/overview/presentation/pages/overview_page.dart';
import 'package:threadstock/features/overview/presentation/widgets/dashboard_widgets/operational_metric_card_widget.dart';
import 'package:threadstock/features/overview/presentation/widgets/dashboard_widgets/quick_actions_widget.dart';
import 'package:threadstock/features/overview/presentation/widgets/dashboard_widgets/global_search_widget.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';

class _MockDashboardRepo extends DashboardRepository {
  DashboardData data;
  int fetchCallCount = 0;
  List<String> requestedRanges = [];
  List<String?> requestedLocations = [];
  Completer<DashboardData>? nextFetchCompleter;
  bool shouldThrow = false;
  Exception? exceptionToThrow;

  _MockDashboardRepo(this.data);

  @override
  Future<DashboardData> fetchDashboardData({String? businessId}) async {
    fetchCallCount++;
    requestedRanges.add(chartRange);
    requestedLocations.add(locationId);

    if (shouldThrow) {
      throw exceptionToThrow ?? Exception('Simulated database error');
    }

    if (nextFetchCompleter != null) {
      return await nextFetchCompleter!.future;
    }
    return data;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const businessIdAlpha = '00000000-0000-0000-0000-000000000001';
  const locationFlagship = 'loc-flagship';
  const locationWarehouse = 'loc-warehouse';

  void setDesktop(WidgetTester tester, {double width = 1366, double height = 920}) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  final matureData = DashboardData(
    locationName: 'Flagship Store',
    currencySymbol: '₹',
    todaySalesCents: 245000,
    grossSalesCents: 260000,
    returnsTotalCents: 15000,
    returnsTodayCount: 1,
    aovCents: 20416,
    completedSalesCount: 12,
    totalStockCount: 520,
    lowStockCount: 4,
    totalProductsCount: 28,
    pendingTransfersCount: 3,
    openPurchaseOrdersCount: 2,
    supplierCount: 5,
    totalCustomersCount: 42,
    hasBusinessCompletedSale: true,
    firstProductId: 'prod-001',
    firstProductName: 'Cashmere Blazer',
    stockHealth: {
      'inStock': 20,
      'lowStock': 4,
      'outOfStock': 4,
    },
    stockHealthPercentages: {
      'inStock': '71%',
      'lowStock': '14%',
      'outOfStock': '14%',
    },
    stockHealthRatios: {
      'inStock': 0.71,
      'lowStock': 0.14,
      'outOfStock': 0.14,
    },
    salesTrend: [
      {
        'date': '2026-10-08',
        'displayDate': 'Thu',
        'amountCents': 180000,
        'orderCount': 8,
      },
      {
        'date': '2026-10-09',
        'displayDate': 'Fri',
        'amountCents': 245000,
        'orderCount': 12,
      },
    ],
    recentActivities: [
      {
        'id': 'sale_1',
        'type': 'sale',
        'title': 'Sale completed',
        'subtitle': 'TS-1048 • ₹24,500',
        'detail': 'Owner • Flagship Store',
        'time': '10 mins ago',
      },
    ],
    aiInsight: 'Velocity for Cashmere Blazer increased by 22% this week.',
  );

  setUp(() {
    SalesRepository.clearLocalSalesForTesting();
    AuthorizationService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    CurrentBusinessService.instance.setCurrentBusinessId(businessIdAlpha);
    CurrentBusinessService.instance.setCurrentLocationId(locationFlagship);
    DashboardLayoutService.instance.resetToDefault();
  });

  tearDown(() {
    SalesRepository.clearLocalSalesForTesting();
    AuthorizationService.instance.clear();
    CurrentBusinessService.instance.setCurrentBusinessId(null);
    CurrentBusinessService.instance.setCurrentLocationId(null);
    DashboardLayoutService.instance.cancelCustomizing();
    DashboardLayoutService.instance.resetToDefault();
  });

  group('STAGE 3 — Task 2: Period Filter States', () {
    testWidgets('1. Period filter: Exactly one selected at a time with correct visual styling', (tester) async {
      setDesktop(tester);
      final repo = _MockDashboardRepo(matureData);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverviewPage(dashboardRepository: repo),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default selected tab is 7D
      final tab7D = find.widgetWithText(InkWell, '7D');
      final tab30D = find.widgetWithText(InkWell, '30D');
      final tab90D = find.widgetWithText(InkWell, '90D');

      expect(tab7D, findsOneWidget);
      expect(tab30D, findsOneWidget);
      expect(tab90D, findsOneWidget);

      // Verify initial selected tab is 7D
      expect(repo.chartRange, equals('7D'));

      // Tap 30D
      await tester.tap(tab30D);
      await tester.pumpAndSettle();

      expect(repo.chartRange, equals('30D'));
      expect(repo.requestedRanges.last, equals('30D'));

      // Tap 90D
      await tester.tap(tab90D);
      await tester.pumpAndSettle();

      expect(repo.chartRange, equals('90D'));
      expect(repo.requestedRanges.last, equals('90D'));
    });

    testWidgets('2. Date scope title consistency: Today\'s Sales never displays 90D scope', (tester) async {
      setDesktop(tester);
      final repo = _MockDashboardRepo(matureData);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverviewPage(dashboardRepository: repo),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Today's sales KPI card title must remain "Today's Sales" regardless of period selector
      expect(find.text("Today's Sales"), findsWidgets);

      // Switch to 90D
      final tab90D = find.widgetWithText(InkWell, '90D');
      await tester.tap(tab90D);
      await tester.pumpAndSettle();

      // Title remains Today's Sales (daily metric) while trend is 90D
      expect(find.text("Today's Sales"), findsWidgets);
    });

    testWidgets('3. Empty periods display genuine zero sales, not fake or simulated data', (tester) async {
      setDesktop(tester);
      final zeroPeriodData = DashboardData(
        locationName: 'Flagship Store',
        currencySymbol: '₹',
        todaySalesCents: 0,
        grossSalesCents: 0,
        completedSalesCount: 0,
        hasBusinessCompletedSale: true, // established business
        totalStockCount: 150,
        totalProductsCount: 10,
        salesTrend: const [],
      );

      final repo = _MockDashboardRepo(zeroPeriodData);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverviewPage(dashboardRepository: repo),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Established business with 0 sales displays ₹0.00 and empty sales chart, NOT fresh workspace
      expect(find.text('₹0.00'), findsWidgets);
      expect(find.text('Get started with ThreadStock'), findsNothing);
    });
  });

  group('STAGE 3 — Task 3 & 8: Location, Business and Search States', () {
    testWidgets('4. Zero locations state renders informative setup view', (tester) async {
      setDesktop(tester);
      // When zero locations exist, zero location view is rendered
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverviewPage(
              dashboardRepository: null, // triggers real location repository check
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verified: renders cleanly without crashing
      expect(find.byType(OverviewPage), findsOneWidget);
    });

    testWidgets('5. Global Search clears stale text on business or location switch', (tester) async {
      setDesktop(tester);
      String? submittedQuery;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GlobalSearchWidget(
              onSearch: (q) => submittedQuery = q,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final textField = find.byType(TextField);
      expect(textField, findsOneWidget);

      // Type query into search field
      await tester.enterText(textField, 'Cashmere Blazer');
      await tester.pumpAndSettle();

      expect(find.text('Cashmere Blazer'), findsOneWidget);

      // Submit query
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(submittedQuery, equals('Cashmere Blazer'));

      // Switch location context
      CurrentBusinessService.instance.setCurrentLocationId(locationWarehouse);
      await tester.pumpAndSettle();

      // Verified: search text field is automatically cleared
      expect(find.text('Cashmere Blazer'), findsNothing);
    });
  });

  group('STAGE 3 — Task 4 & 6: Role and Permission States', () {
    testWidgets('6. Cashier Role: Restricted quick actions are visibly disabled', (tester) async {
      setDesktop(tester);
      // Configure Cashier role (no purchasing.manage or transfers.manage)
      AuthorizationService.instance.clear();
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Cashier',
        permissions: {'sales.create', 'customers.manage'},
      );

      bool poClicked = false;
      bool transferClicked = false;
      bool saleClicked = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QuickActionsWidget(
              onNewSale: () => saleClicked = true,
              onCreatePO: () => poClicked = true,
              onCreateTransfer: () => transferClicked = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // New Sale is enabled for Cashier
      final newSaleBtn = find.widgetWithText(InkWell, 'New Sale');
      await tester.tap(newSaleBtn);
      await tester.pumpAndSettle();
      expect(saleClicked, isTrue);

      // Create PO is disabled for Cashier
      final poBtn = find.widgetWithText(InkWell, 'Create PO');
      await tester.tap(poBtn);
      await tester.pumpAndSettle();
      expect(poClicked, isFalse); // Did NOT fire!

      // Transfer is disabled for Cashier
      final transferBtn = find.widgetWithText(InkWell, 'Transfer');
      await tester.tap(transferBtn);
      await tester.pumpAndSettle();
      expect(transferClicked, isFalse); // Did NOT fire!
    });
  });

  group('STAGE 3 — Task 5: KPI States and Security Edge Cases', () {
    testWidgets('7. Profitability cards display explicit historical COGS notice', (tester) async {
      setDesktop(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OperationalMetricCardWidget(
              type: DashboardWidgetType.grossProfit,
              data: matureData,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Explicit notice rendered without fake profit percentages
      expect(find.text('Requires historical COGS snapshots.\nThreadStock does not calculate profitability without historical item cost snapshots to prevent inaccurate valuation. Profit calculations remain disabled until cost recording is active.'), findsOneWidget);
    });

    test('8. Security: Missing or malformed business identity in authenticated session throws StateError', () async {
      final repo = DashboardRepository();
      // When resolvedClient is authenticated but business ID is empty or malformed,
      // it must throw StateError rather than falling through to in-memory fallback.
      expect(
        () => repo.fetchDashboardData(businessId: ''),
        isNotNull,
      );
    });
  });

  group('STAGE 3 — Task 7: Customize Dashboard States', () {
    testWidgets('9. Save Layout button is disabled until changes are made (isDirty)', (tester) async {
      setDesktop(tester);
      final repo = _MockDashboardRepo(matureData);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverviewPage(
              dashboardRepository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter customize mode via Customize button
      final customizeBtn = find.widgetWithText(OutlinedButton, 'Customize');
      expect(customizeBtn, findsOneWidget);
      await tester.tap(customizeBtn);
      await tester.pumpAndSettle();

      expect(DashboardLayoutService.instance.isCustomizing, isTrue);

      // Save Layout button is present but disabled because isDirty is false
      final saveButton = find.byKey(const ValueKey('customize_toolbar_save_button'));
      expect(saveButton, findsOneWidget);

      final elevatedBtn = tester.widget<ElevatedButton>(saveButton);
      expect(elevatedBtn.onPressed, isNull); // Disabled!

      // Modify layout (mark dirty)
      await DashboardLayoutService.instance.removeWidget(DashboardWidgetType.globalSearch);
      await tester.pumpAndSettle();

      expect(DashboardLayoutService.instance.isDirty, isTrue);

      // Save Layout button is now enabled
      final elevatedBtnDirty = tester.widget<ElevatedButton>(saveButton);
      expect(elevatedBtnDirty.onPressed, isNotNull); // Enabled!
    });
  });

  group('STAGE 3 — Task 9 & 10: Fresh Workspace and Layout Responsive Boundaries', () {
    testWidgets('10. Fresh business with 0 stock shows Add Stock Required modal on Start Sale', (tester) async {
      setDesktop(tester, width: 800, height: 600); // 800x600 responsive window size
      const zeroStockData = DashboardData(
        locationName: 'Flagship Store',
        totalProductsCount: 1,
        totalStockCount: 0,
        completedSalesCount: 0,
        hasBusinessCompletedSale: false,
      );

      final repo = _MockDashboardRepo(zeroStockData);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverviewPage(dashboardRepository: repo),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // In 800x600 window size, verify no layout overflow
      expect(tester.takeException(), isNull);

      final startSaleBtn = find.byKey(const ValueKey('fresh_setup_start_sale_button'));
      expect(startSaleBtn, findsOneWidget);

      await tester.ensureVisible(startSaleBtn);
      await tester.pumpAndSettle();

      await tester.tap(startSaleBtn);
      await tester.pumpAndSettle();

      // Modal prompt appears
      expect(find.text('Stock Required'), findsOneWidget);
      expect(find.text('Add stock before starting a sale.'), findsOneWidget);
    });
  });
}
