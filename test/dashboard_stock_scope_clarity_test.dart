import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/inventory/domain/inventory_change_notifier.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';
import 'package:threadstock/features/overview/presentation/pages/overview_page.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';

class _MockLocationRepository extends LocationRepository {
  final List<StockLocation> locations;
  _MockLocationRepository(this.locations);

  @override
  Future<List<StockLocation>> getLocations({
    String? businessId,
    bool onlyActive = true,
    bool requireFresh = false,
  }) async {
    return locations;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('THREADSTOCK DASHBOARD STOCK SCOPE CLARITY TESTS', () {
    const testBusinessId = 'e7c1462e-0478-4f5b-8b97-7c8bc3580bec';
    const locWinstId = 'loc-winst-sai-kalyan-uuid';
    const locFcdId = 'loc-fcd-uuid';

    late _MockLocationRepository testLocationRepo;

    setUp(() {
      AppPreferencesService.resetForTesting();
      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
      ProductRepository.clearLocalState();
      CurrentBusinessService.instance.clear();

      final biz = Business(
        id: testBusinessId,
        ownerUserId: 'user-001',
        legalName: 'ThreadStock Test Apparel',
        countryCode: 'IN',
        currencyCode: 'INR',
        businessType: 'Retail',
        locationRange: '1',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
      CurrentBusinessService.instance.setCurrentBusiness(biz);

      // Configure Locations: winst sai kalyan and fcd
      testLocationRepo = _MockLocationRepository([
        StockLocation(
          id: locWinstId,
          businessId: testBusinessId,
          name: 'winst sai kalyan',
          locationType: 'warehouse',
          status: 'active',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
        StockLocation(
          id: locFcdId,
          businessId: testBusinessId,
          name: 'fcd',
          locationType: 'retail_store',
          status: 'active',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      ]);

      // Product 1 with 2 tracked variants/SKUs
      const prodId = 'prod-apparel-1';
      const var1Id = 'var-ts-p1-48611';
      const var2Id = 'var-ts-p1-74181';

      ProductRepository.addFallbackProduct(
        Product(
          id: prodId,
          businessId: testBusinessId,
          name: 'Men Premium Tee',
          status: 'active',
          trackStockLevels: true,
          lowStockThreshold: 10,
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      );

      ProductRepository.addFallbackVariant(
        prodId,
        ProductVariant(
          id: var1Id,
          productId: prodId,
          sku: 'TS-P1-48611',
          retailPriceCents: 150000,
          costPriceCents: 80000,
          status: 'active',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      );

      ProductRepository.addFallbackVariant(
        prodId,
        ProductVariant(
          id: var2Id,
          productId: prodId,
          sku: 'TS-P1-74181',
          retailPriceCents: 150000,
          costPriceCents: 80000,
          status: 'active',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      );

      // Balances:
      // winst sai kalyan: 100 for var1, 100 for var2 (Total = 200)
      // fcd: 0 for var1, 0 for var2 (Total = 0)
      ProductRepository.setFallbackInventory('${var1Id}_$locWinstId', 100);
      ProductRepository.setFallbackInventory('${var2Id}_$locWinstId', 100);
      ProductRepository.setFallbackInventory('${var1Id}_$locFcdId', 0);
      ProductRepository.setFallbackInventory('${var2Id}_$locFcdId', 0);

      SalesRepository.clearLocalSalesForTesting();
      SalesRepository.addLocalSaleForTesting(
        Sale(
          id: 'sale-test-1',
          businessId: testBusinessId,
          locationId: locWinstId,
          saleNumber: 'SL-001',
          status: 'completed',
          subtotalMinor: 50000,
          totalMinor: 50000,
          completedAt: DateTime.now(),
        ),
      );
    });

    tearDown(() {
      AuthorizationService.instance.resetForTesting();
      AppPreferencesService.resetForTesting();
      ProductRepository.clearLocalState();
      SalesRepository.clearLocalSalesForTesting();
      CurrentBusinessService.instance.clear();
    });

    testWidgets(
      '1. Location scope fcd: Total Stock = 0, Out of Stock = 2 SKUs, indicators visible',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        CurrentBusinessService.instance.setCurrentLocationId(locFcdId);

        final repo = DashboardRepository(locationRepository: testLocationRepo);
        repo.locationId = locFcdId;

        final data = await repo.fetchDashboardData(businessId: testBusinessId);

        // Verify repository calculations for fcd scope
        expect(data.locationName, 'fcd');
        expect(data.totalStockCount, 0);
        expect(data.stockHealth['inStock'], 0);
        expect(data.stockHealth['lowStock'], 0);
        expect(data.stockHealth['outOfStock'], 2);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: OverviewPage(dashboardRepository: repo)),
          ),
        );
        await tester.pumpAndSettle();

        // Explicit page-level indicator
        expect(find.text('Viewing inventory for: fcd'), findsOneWidget);

        // Metric titles explicit scope
        expect(find.text('Total Stock'), findsOneWidget);
        expect(find.text('— fcd'), findsWidgets);
        expect(find.text('Stock Health'), findsOneWidget);

        // Value assertions for fcd
        expect(find.text('0'), findsWidgets);
        expect(
          find.text('2 SKUs'),
          findsOneWidget,
        ); // Out of Stock 2 SKUs, NOT plain 2!

        // Card contextual indicators
        expect(find.textContaining('Available sellable units'), findsWidgets);
      },
    );

    testWidgets(
      '2. Location scope All Locations: Total Stock = 200, In Stock = 2 SKUs, Out of Stock = 0',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        CurrentBusinessService.instance.setCurrentLocationId('all');

        final repo = DashboardRepository(locationRepository: testLocationRepo);
        repo.locationId = 'all';

        final data = await repo.fetchDashboardData(businessId: testBusinessId);

        // Verify repository aggregation across all active locations
        expect(data.locationName, 'All Locations');
        expect(data.totalStockCount, 200);
        expect(data.stockHealth['inStock'], 2);
        expect(data.stockHealth['lowStock'], 0);
        expect(data.stockHealth['outOfStock'], 0);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: OverviewPage(dashboardRepository: repo)),
          ),
        );
        await tester.pumpAndSettle();

        // Page-level indicator
        expect(
          find.text('Viewing inventory for: All Locations'),
          findsOneWidget,
        );

        // Scope label
        expect(find.text('— All Locations'), findsWidgets);

        // Aggregated Total Stock = 200
        expect(find.text('200'), findsOneWidget);

        // In Stock = 2 SKUs
        expect(find.text('2 SKUs'), findsOneWidget);
      },
    );

    testWidgets(
      '3. Missing balance row at selected location is treated as available = 0',
      (tester) async {
        // Add a third variant with NO entry in fallback inventory for fcd
        const var3Id = 'var-ts-p1-99999';
        ProductRepository.addFallbackVariant(
          'prod-apparel-1',
          ProductVariant(
            id: var3Id,
            productId: 'prod-apparel-1',
            sku: 'TS-P1-99999',
            retailPriceCents: 150000,
            costPriceCents: 80000,
            status: 'active',
            createdAt: DateTime(2026, 1, 1),
            updatedAt: DateTime(2026, 1, 1),
          ),
        );

        final repo = DashboardRepository(locationRepository: testLocationRepo);
        repo.locationId = locFcdId;

        final data = await repo.fetchDashboardData(businessId: testBusinessId);

        // All 3 variants must be classified as Out of Stock (0)
        expect(data.stockHealth['outOfStock'], 3);
        expect(data.totalStockCount, 0);
      },
    );

    testWidgets('business switch hides old dashboard while new data loads', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1426, 893);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final business = CurrentBusinessService.instance;
      final harborRead = Completer<DashboardData>();
      var fetchCount = 0;
      final repo = _ScopeTransitionRepository(() async {
        if (fetchCount++ == 0) {
          return const DashboardData(userName: 'Reader', locationName: 'Birch');
        }
        return harborRead.future;
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: OverviewPage(dashboardRepository: repo)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Viewing inventory for: Birch'), findsOneWidget);

      business.setCurrentBusinessId('32d0f096-6c69-468a-9c0f-82eb0235b011');
      await tester.pump();
      expect(find.text('Viewing inventory for: Birch'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      harborRead.complete(
        const DashboardData(userName: 'Reader', locationName: 'Harbor'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Viewing inventory for: Harbor'), findsOneWidget);
    });

    testWidgets(
      '4. Live refresh: triggers re-fetch on inventory mutation and location change',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        int fetchCount = 0;
        final countingRepo = _ScopeTestCountingRepo(() {
          fetchCount++;
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: OverviewPage(dashboardRepository: countingRepo),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(fetchCount, 1);

        // Event 1: Stock adjustment / mutation / transfer / sale completion
        InventoryChangeNotifier.instance.notifyInventoryChanged();
        await tester.pumpAndSettle();
        expect(fetchCount, 2);

        // Event 2: Location change
        CurrentBusinessService.instance.setCurrentLocationId(
          'loc-winst-sai-kalyan-uuid',
        );
        await tester.pumpAndSettle();
        expect(fetchCount, 3);

        // Event 3: Switch to All Locations
        CurrentBusinessService.instance.setCurrentLocationId('all');
        await tester.pumpAndSettle();
        expect(fetchCount, 4);
      },
    );
  });
}

class _ScopeTransitionRepository extends DashboardRepository {
  _ScopeTransitionRepository(this.fetch);

  final Future<DashboardData> Function() fetch;

  @override
  Future<DashboardData> fetchDashboardData({String? businessId}) => fetch();
}

class _ScopeTestCountingRepo extends DashboardRepository {
  final VoidCallback onFetch;
  _ScopeTestCountingRepo(this.onFetch);

  @override
  Future<DashboardData> fetchDashboardData({String? businessId}) async {
    onFetch();
    final activeLoc =
        locationId ?? CurrentBusinessService.instance.currentLocationId;
    final isAll =
        activeLoc == null || activeLoc == 'all' || activeLoc == 'All Locations';
    return DashboardData(
      userName: 'Azhar',
      locationName: isAll ? 'All Locations' : 'fcd',
      totalStockCount: isAll ? 200 : 0,
      stockHealth: {
        'inStock': isAll ? 2 : 0,
        'lowStock': 0,
        'outOfStock': isAll ? 0 : 2,
      },
      stockHealthPercentages: {
        'inStock': isAll ? '100%' : '0%',
        'lowStock': '0%',
        'outOfStock': isAll ? '0%' : '100%',
      },
      stockHealthRatios: {
        'inStock': isAll ? 1.0 : 0.0,
        'lowStock': 0.0,
        'outOfStock': isAll ? 0.0 : 1.0,
      },
    );
  }
}
