import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/events/reporting_refresh_coordinator.dart';
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/inventory/domain/inventory_change_notifier.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';
import 'package:threadstock/features/overview/domain/dashboard_layout_service.dart';
import 'package:threadstock/features/overview/domain/dashboard_widget_config.dart';
import 'package:threadstock/features/overview/presentation/pages/overview_page.dart';
import 'package:threadstock/features/overview/presentation/widgets/dashboard_grid.dart';

class _SettlementTestDashboardRepository extends DashboardRepository {
  DashboardData data;
  int fetchCount = 0;

  _SettlementTestDashboardRepository(this.data);

  @override
  Future<DashboardData> fetchDashboardData({String? businessId}) async {
    fetchCount++;
    return data;
  }
}

void main() {
  const testBusinessId = 'e7c1462e-0478-4f5b-8b97-7c8bc3580bec';
  const testLocId = 'loc-winst-kalyan-01';

  final auth = AuthorizationService.instance;
  final biz = CurrentBusinessService.instance;
  final layout = DashboardLayoutService.instance;

  final matureData = DashboardData(
    userName: 'Owner Azhar',
    locationName: 'Winst sai kalyan',
    currencySymbol: '₹',
    todaySalesCents: 150000,
    completedSalesCount: 8,
    totalStockCount: 450,
    lowStockCount: 3,
    pendingTransfersCount: 1,
    pendingTransfersDisplay: '1',
    salesTrend: const [
      {'date': '2026-10-09', 'amountCents': 100000, 'label': 'Fri'},
      {'date': '2026-10-10', 'amountCents': 150000, 'label': 'Sat'},
    ],
    stockHealth: const {'inStock': 400, 'lowStock': 30, 'outOfStock': 20},
    stockHealthPercentages: const {
      'inStock': '88.9%',
      'lowStock': '6.7%',
      'outOfStock': '4.4%',
    },
    stockHealthRatios: const {
      'inStock': 0.889,
      'lowStock': 0.067,
      'outOfStock': 0.044,
    },
    topCategories: const [
      {'name': 'Shirts', 'unitsSold': 25, 'revenue': 45000},
    ],
    recentActivities: const [
      {
        'id': 'act-1',
        'type': 'sale',
        'title': 'Sale TS-2026-000008',
        'timestamp': '10 mins ago',
      },
    ],
  );

  setUp(() async {
    auth.resetForTesting();
    auth.setPermissionsForTesting(isOwner: true, roleName: 'Owner');

    biz.setCurrentBusiness(
      Business(
        id: testBusinessId,
        ownerUserId: 'user-azhar',
        legalName: 'ThreadStock Luxe',
        businessType: 'Retail Fashion',
        countryCode: 'IND',
        currencyCode: 'INR',
        locationRange: '1',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
    biz.setCurrentLocationId(testLocId);

    await layout.resetToDefault();
  });

  tearDown(() {
    auth.resetForTesting();
    biz.clear();
  });

  group('THREADSTOCK DASHBOARD SETTLEMENT & LOOP PREVENTION REGRESSION TESTS', () {
    testWidgets(
      '1. Overview settles cleanly on load without continuous frames or rebuild loops',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _SettlementTestDashboardRepository(matureData);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: OverviewPage(dashboardRepository: repo)),
          ),
        );

        // First frame triggers load
        await tester.pump();
        // Settle all initial async futures and state mutations
        await tester.pumpAndSettle();

        // Expect fetch count bounded to initial loading
        expect(repo.fetchCount, equals(1));

        // Expect exactly 14 authorized widgets for Owner
        final authorized = layout.getAuthorizedWidgets();
        expect(authorized.length, equals(14));

        // Expect DashboardGrid is mounted
        expect(find.byType(DashboardGrid), findsOneWidget);

        // Verify that idle frames schedule NO new frames (strictly idle)
        expect(tester.binding.hasScheduledFrame, isFalse);

        // Pump 5 extra idle frames — fetchCount must remain 1
        for (int i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(repo.fetchCount, equals(1));
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );

    testWidgets(
      '2. Triggering legitimate system events causes bounded reload and then settles',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _SettlementTestDashboardRepository(matureData);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: OverviewPage(dashboardRepository: repo)),
          ),
        );
        await tester.pumpAndSettle();
        expect(repo.fetchCount, equals(1));

        // A. Location Switch (Winst sai kalyan -> Elegant)
        biz.setCurrentLocationId('loc-elegant-02');
        await tester.pumpAndSettle();
        expect(repo.fetchCount, equals(2));
        expect(tester.binding.hasScheduledFrame, isFalse);

        // B. Inventory Refresh (e.g. stock adjustment completed)
        InventoryChangeNotifier.instance.notifyInventoryChanged();
        await tester.pumpAndSettle();
        expect(repo.fetchCount, equals(3));
        expect(tester.binding.hasScheduledFrame, isFalse);

        // C. Reporting / Sales Refresh (e.g. sale completed)
        ReportingRefreshCoordinator.instance.notifySalesDataChanged(
          businessId: testBusinessId,
          locationId: 'loc-elegant-02',
        );
        await tester.pumpAndSettle();
        expect(repo.fetchCount, equals(4));
        expect(tester.binding.hasScheduledFrame, isFalse);

        // Verify it remains strictly idle afterward
        for (int i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(repo.fetchCount, equals(4));
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );

    testWidgets(
      '3. Dashboard Customization: drag, hide, show, save each update once and settle',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _SettlementTestDashboardRepository(matureData);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: OverviewPage(dashboardRepository: repo)),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Enter customize mode
        layout.setCustomizing(true);
        await tester.pumpAndSettle();
        expect(layout.isCustomizing, isTrue);
        expect(tester.binding.hasScheduledFrame, isFalse);

        // 2. Remove a removable widget (e.g. globalSearch)
        await layout.removeWidget(DashboardWidgetType.globalSearch);
        await tester.pumpAndSettle();
        expect(layout.isDirty, isTrue);
        expect(
          layout.getDisplayWidgets().any(
            (w) => w.type == DashboardWidgetType.globalSearch,
          ),
          isFalse,
        );
        expect(tester.binding.hasScheduledFrame, isFalse);

        // 3. Save layout
        final saved = await layout.saveCurrentLayout();
        await tester.pumpAndSettle();
        expect(saved, isTrue);
        expect(layout.isCustomizing, isFalse);
        expect(layout.isDirty, isFalse);
        expect(layout.hasUserSavedLayout, isTrue);
        expect(tester.binding.hasScheduledFrame, isFalse);

        // Remains idle without continuous save/reload
        for (int i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );

    testWidgets(
      '4. Navigation 10x (Overview -> Other -> Overview) has no listener multiplication or runaway rebuilds',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _SettlementTestDashboardRepository(matureData);

        final pageKey = GlobalKey();
        var showOverview = true;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              return MaterialApp(
                home: Scaffold(
                  body: Column(
                    children: [
                      ElevatedButton(
                        onPressed: () =>
                            setState(() => showOverview = !showOverview),
                        child: const Text('Toggle'),
                      ),
                      Expanded(
                        child: showOverview
                            ? OverviewPage(
                                key: pageKey,
                                dashboardRepository: repo,
                              )
                            : const Center(
                                child: Text('Inventory Page Placeholder'),
                              ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();
        expect(repo.fetchCount, equals(1));

        // Toggle back and forth 10 times
        for (int i = 0; i < 10; i++) {
          // Switch to Inventory
          await tester.tap(find.text('Toggle'));
          await tester.pumpAndSettle();
          expect(find.text('Inventory Page Placeholder'), findsOneWidget);

          // Switch back to Overview
          await tester.tap(find.text('Toggle'));
          await tester.pumpAndSettle();
          expect(find.byType(DashboardGrid), findsOneWidget);
        }

        // Each return to Overview executes exactly 1 load (1 initial + 10 switches = 11 total fetches)
        expect(repo.fetchCount, equals(11));
        expect(tester.binding.hasScheduledFrame, isFalse);

        // Must settle and remain idle
        for (int i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(repo.fetchCount, equals(11));
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );
  });
}
