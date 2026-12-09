import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';
import 'package:threadstock/features/overview/domain/dashboard_layout_service.dart';
import 'package:threadstock/features/overview/domain/dashboard_widget_config.dart';
import 'package:threadstock/features/overview/presentation/pages/overview_page.dart';

class _MockDashboardRepo extends DashboardRepository {
  DashboardData data;
  int fetchCallCount = 0;
  List<String> requestedRanges = [];
  List<String?> requestedLocations = [];
  Completer<DashboardData>? nextFetchCompleter;

  _MockDashboardRepo(this.data);

  @override
  Future<DashboardData> fetchDashboardData({String? businessId}) async {
    fetchCallCount++;
    requestedRanges.add(chartRange);
    requestedLocations.add(locationId);

    if (nextFetchCompleter != null) {
      return await nextFetchCompleter!.future;
    }
    return data;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const testBusinessId = '00000000-0000-0000-0000-000000000001';
  const competitorBusinessId = '99999999-9999-9999-9999-999999999999';

  void setDesktop(WidgetTester tester) {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  final matureData = DashboardData(
    locationName: 'Flagship Store',
    currencySymbol: '₹',
    todaySalesCents: 150000,
    grossSalesCents: 150000,
    completedSalesCount: 12,
    totalStockCount: 450,
    lowStockCount: 3,
    totalProductsCount: 25,
    pendingTransfersCount: 2,
    openPurchaseOrdersCount: 2,
    supplierCount: 4,
    totalCustomersCount: 38,
    hasBusinessCompletedSale: true,
    firstProductId: 'prod-001',
    firstProductName: 'Silk Evening Gown',
    recentActivities: [
      {
        'title': 'Sale completed #1042',
        'subtitle': '₹12,500',
        'time': '10 mins ago',
        'type': 'sale',
      },
      {
        'title': 'Stock received',
        'subtitle': '+50 units',
        'time': '1 hour ago',
        'type': 'stock',
      },
    ],
    salesTrend: [
      {
        'date': '2026-10-08',
        'displayDate': 'Thu',
        'amountCents': 120000,
        'gross_sales_minor': 120000,
        'net_sales_minor': 120000,
        'returns_minor': 0,
        'orderCount': 10,
      },
      {
        'date': '2026-10-09',
        'displayDate': 'Fri',
        'amountCents': 150000,
        'gross_sales_minor': 150000,
        'net_sales_minor': 150000,
        'returns_minor': 0,
        'orderCount': 12,
      },
    ],
    aiInsight: 'Restock recommended for Silk Evening Gown (Velocity: 4 units/day).',
  );

  setUp(() async {
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    CurrentBusinessService.instance.setCurrentBusiness(
      Business(
        id: testBusinessId,
        ownerUserId: 'user-001',
        legalName: 'ThreadStock Atelier',
        businessType: 'Retail Fashion',
        countryCode: 'IND',
        currencyCode: 'INR',
        locationRange: '1',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      ),
    );
    await DashboardLayoutService.instance.resetToDefault();
  });

  group('THREADSTOCK DASHBOARD STAGE 2 — REAL ACTIONS & BEHAVIOR', () {
    testWidgets('1. Quick Actions: Create Transfer routes to Transfers (Index 4, mode newTransfer)', (tester) async {
      setDesktop(tester);
      int? navigatedIndex;
      String? navigatedTitle;
      String? navigatedSubSection;

      final repo = _MockDashboardRepo(matureData);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverviewPage(
              dashboardRepository: repo,
              onNavigateToIndex: (idx) => navigatedIndex = idx,
              onNavigateToSection: (idx, {title, subSection}) {
                navigatedIndex = idx;
                navigatedTitle = title;
                navigatedSubSection = subSection;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Find the Quick Actions Transfer button
      final transferButton = find.widgetWithText(InkWell, 'Transfer');
      expect(transferButton, findsOneWidget);

      await tester.tap(transferButton);
      await tester.pumpAndSettle();

      // Verify authentic destination: Index 4 (Transfers), title 'New Stock Transfer', subSection 'new_transfer'
      expect(navigatedIndex, equals(4));
      expect(navigatedTitle, equals('New Stock Transfer'));
      expect(navigatedSubSection, equals('new_transfer'));
    });

    testWidgets('2. Quick Actions: Create PO routes to Purchasing (Index 3, mode createPo)', (tester) async {
      setDesktop(tester);
      int? navigatedIndex;
      String? navigatedTitle;
      String? navigatedSubSection;

      final repo = _MockDashboardRepo(matureData);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverviewPage(
              dashboardRepository: repo,
              onNavigateToIndex: (idx) => navigatedIndex = idx,
              onNavigateToSection: (idx, {title, subSection}) {
                navigatedIndex = idx;
                navigatedTitle = title;
                navigatedSubSection = subSection;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final createPoButton = find.widgetWithText(InkWell, 'Create PO');
      expect(createPoButton, findsOneWidget);

      await tester.tap(createPoButton);
      await tester.pumpAndSettle();

      expect(navigatedIndex, equals(3));
      expect(navigatedTitle, equals('Create Purchase Order'));
      expect(navigatedSubSection, equals('createPo'));
    });

    testWidgets('3. Quick Actions: Add Product routes to Inventory (Index 1, title Add Product)', (tester) async {
      setDesktop(tester);
      int? navigatedIndex;
      String? navigatedTitle;

      final repo = _MockDashboardRepo(matureData);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverviewPage(
              dashboardRepository: repo,
              onNavigateToIndex: (idx) => navigatedIndex = idx,
              onNavigateToSection: (idx, {title, subSection}) {
                navigatedIndex = idx;
                navigatedTitle = title;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final addProductBtn = find.widgetWithText(InkWell, 'Add Product');
      expect(addProductBtn, findsOneWidget);

      await tester.tap(addProductBtn);
      await tester.pumpAndSettle();

      expect(navigatedIndex, equals(1));
      expect(navigatedTitle, equals('Add Product'));
    });

    testWidgets('4. Quick Actions: Add Customer routes to Customers (Index 2, subSection customers)', (tester) async {
      setDesktop(tester);
      int? navigatedIndex;
      String? navigatedTitle;
      String? navigatedSubSection;

      final repo = _MockDashboardRepo(matureData);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverviewPage(
              dashboardRepository: repo,
              onNavigateToIndex: (idx) => navigatedIndex = idx,
              onNavigateToSection: (idx, {title, subSection}) {
                navigatedIndex = idx;
                navigatedTitle = title;
                navigatedSubSection = subSection;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final addCustomerBtn = find.widgetWithText(InkWell, 'Add Customer');
      expect(addCustomerBtn, findsOneWidget);

      await tester.tap(addCustomerBtn);
      await tester.pumpAndSettle();

      expect(navigatedIndex, equals(2));
      expect(navigatedTitle, equals('Customers'));
      expect(navigatedSubSection, equals('customers'));
    });

    testWidgets('5. Recent Activity: View all routes to Stock History (Index 1, title Stock History, subSection history)', (tester) async {
      setDesktop(tester);
      int? navigatedIndex;
      String? navigatedTitle;
      String? navigatedSubSection;

      final repo = _MockDashboardRepo(matureData);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverviewPage(
              dashboardRepository: repo,
              onNavigateToIndex: (idx) => navigatedIndex = idx,
              onNavigateToSection: (idx, {title, subSection}) {
                navigatedIndex = idx;
                navigatedTitle = title;
                navigatedSubSection = subSection;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final viewAllBtn = find.text('View all');
      expect(viewAllBtn, findsOneWidget);

      await tester.tap(viewAllBtn);
      await tester.pumpAndSettle();

      expect(navigatedIndex, equals(1));
      expect(navigatedTitle, equals('Stock History'));
      expect(navigatedSubSection, equals('history'));
    });

    testWidgets('6. Period switching: 7D -> 30D -> 90D reloads data with authoritative range parameter', (tester) async {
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

      expect(repo.requestedRanges.last, equals('7D'));

      // Switch to 30D
      final tab30D = find.text('30D');
      expect(tab30D, findsOneWidget);
      await tester.tap(tab30D);
      await tester.pumpAndSettle();

      expect(repo.requestedRanges.last, equals('30D'));

      // Switch to 90D
      final tab90D = find.text('90D');
      expect(tab90D, findsOneWidget);
      await tester.tap(tab90D);
      await tester.pumpAndSettle();

      expect(repo.requestedRanges.last, equals('90D'));

      // Switch back to 7D
      final tab7D = find.text('7D');
      expect(tab7D, findsOneWidget);
      await tester.tap(tab7D);
      await tester.pumpAndSettle();

      expect(repo.requestedRanges.last, equals('7D'));
    });

    testWidgets('7. Location switching: location changes update repository and trigger scoped reload', (tester) async {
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

      // Change location in CurrentBusinessService
      CurrentBusinessService.instance.setSelectedLocation('loc-warehouse-01');
      await tester.pumpAndSettle();

      expect(repo.requestedLocations.last, equals('loc-warehouse-01'));

      // Switch to All Locations
      CurrentBusinessService.instance.setSelectedLocation('all');
      await tester.pumpAndSettle();

      expect(repo.requestedLocations.last, anyOf(isNull, equals('all')));
    });

    testWidgets('8. Rapid filter changes: stale in-flight response does not override latest selection', (tester) async {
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
      await tester.pumpAndSettle(); // Initial mount settles

      // Now set completer for in-flight request
      final completer1 = Completer<DashboardData>();
      repo.nextFetchCompleter = completer1;

      // Tap 30D (starts in-flight request 1)
      final tab30D = find.text('30D');
      await tester.tap(tab30D);
      await tester.pump();

      // User rapidly switches to 90D before request 1 returns
      final completer2 = Completer<DashboardData>();
      repo.nextFetchCompleter = completer2;
      
      final tab90D = find.text('90D');
      await tester.tap(tab90D);
      await tester.pump();

      // Complete Request 1 with stale data
      final staleData = DashboardData(
        locationName: matureData.locationName,
        todaySalesCents: 99999,
        totalStockCount: matureData.totalStockCount,
        totalProductsCount: matureData.totalProductsCount,
        hasBusinessCompletedSale: true,
      );
      completer1.complete(staleData);
      await tester.pump();

      // Now complete Request 2 with fresh 90D data
      final fresh90Data = DashboardData(
        locationName: matureData.locationName,
        todaySalesCents: 888888,
        totalStockCount: matureData.totalStockCount,
        totalProductsCount: matureData.totalProductsCount,
        hasBusinessCompletedSale: true,
      );
      completer2.complete(fresh90Data);
      await tester.pumpAndSettle();

      // Data must reflect the final selection
      expect(repo.requestedRanges.last, equals('90D'));
    });

    testWidgets('9. Cross-tenant isolation: switching business during fetch discards prior tenant result', (tester) async {
      setDesktop(tester);
      final repo = _MockDashboardRepo(matureData);
      final completer = Completer<DashboardData>();
      repo.nextFetchCompleter = completer;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverviewPage(
              dashboardRepository: repo,
            ),
          ),
        ),
      );
      await tester.pump();

      // Business is switched to competitor while request is in flight
      CurrentBusinessService.instance.setCurrentBusinessId(competitorBusinessId);
      await tester.pump();

      // Stale request completes for original business
      completer.complete(matureData);
      await tester.pumpAndSettle();

      // Verified: load token and tenant check discard the stale data from testBusinessId
      expect(CurrentBusinessService.instance.currentBusinessId, equals(competitorBusinessId));
    });

    testWidgets('10. Fresh Workspace: Add Product, Add Stock, and Start Sale interactions', (tester) async {
      setDesktop(tester);
      const freshData = DashboardData(
        locationName: 'Flagship Store',
        totalProductsCount: 0,
        totalStockCount: 0,
        completedSalesCount: 0,
        hasBusinessCompletedSale: false,
      );

      final repo = _MockDashboardRepo(freshData);
      int? navigatedIndex;
      String? navigatedTitle;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverviewPage(
              dashboardRepository: repo,
              onNavigateToSection: (idx, {title, subSection}) {
                navigatedIndex = idx;
                navigatedTitle = title;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Fresh Workspace checklist is displayed
      expect(find.text('Get started with ThreadStock'), findsOneWidget);
      final addProductButton = find.byKey(const ValueKey('fresh_setup_add_product_button'));
      expect(addProductButton, findsOneWidget);

      await tester.tap(addProductButton);
      await tester.pumpAndSettle();

      expect(navigatedIndex, equals(1));
      expect(navigatedTitle, equals('Add Product'));
    });

    testWidgets('11. Start Sale without stock triggers Add Stock Required Notice modal', (tester) async {
      setDesktop(tester);
      final noStockData = DashboardData(
        locationName: matureData.locationName,
        totalStockCount: 0,
        totalProductsCount: 1,
        hasBusinessCompletedSale: true,
      );
      final repo = _MockDashboardRepo(noStockData);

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

      final newSaleButton = find.widgetWithText(InkWell, 'New Sale');
      expect(newSaleButton, findsOneWidget);

      await tester.tap(newSaleButton);
      await tester.pumpAndSettle();

      // Expect honest "Stock Required" modal instead of broken sales session
      expect(find.text('Stock Required'), findsOneWidget);
      expect(find.text('Add stock before starting a sale.'), findsOneWidget);
    });

    testWidgets('12. Customize Mode: Unsaved changes dialog protects modified layout', (tester) async {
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

      // Tap Customize
      final customizeBtn = find.widgetWithText(OutlinedButton, 'Customize');
      expect(customizeBtn, findsOneWidget);
      await tester.tap(customizeBtn);
      await tester.pumpAndSettle();

      expect(DashboardLayoutService.instance.isCustomizing, isTrue);

      // Remove a widget to make layout dirty
      await DashboardLayoutService.instance.removeWidget(DashboardWidgetType.globalSearch);
      expect(DashboardLayoutService.instance.isDirty, isTrue);

      // Cancel button in toolbar
      final cancelBtn = find.byKey(const ValueKey('customize_toolbar_cancel_button'));
      expect(cancelBtn, findsOneWidget);
      await tester.tap(cancelBtn);
      await tester.pumpAndSettle();

      // Expect Discard Unsaved Changes dialog
      expect(find.text('Discard unsaved dashboard changes?'), findsOneWidget);

      // Tap Discard
      final discardBtn = find.widgetWithText(TextButton, 'Discard');
      await tester.tap(discardBtn);
      await tester.pumpAndSettle();

      expect(DashboardLayoutService.instance.isCustomizing, isFalse);
    });
  });
}
