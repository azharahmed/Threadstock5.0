import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/events/reporting_refresh_coordinator.dart';
import 'package:threadstock/core/network/realtime_sync_service.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/inventory_change_notifier.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_inventory_summary.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';

import 'helpers/test_supabase_harness.dart';

class _StubProductRepo extends ProductRepository {
  List<Product> items = [];

  @override
  Future<List<Product>> getProducts({String? businessId}) async => items;
}

class _StubInventoryRepo extends InventoryRepository {
  int summaryFetchCount = 0;
  int availableQty = 10;

  @override
  Future<Map<String, ProductInventorySummary>> getProductInventorySummaries({
    String? businessId,
    String? locationId,
    List<Product>? preloadedProducts,
  }) async {
    summaryFetchCount++;
    return {
      'prod-rt-1': ProductInventorySummary(
        productId: 'prod-rt-1',
        variantCount: 1,
        availableQty: availableQty,
        committedQty: 0,
        stockStatus: StockStatus.inStock,
      ),
    };
  }

  @override
  Future<Map<String, Map<String, int>>> getCrossLocationStock({
    String? businessId,
    List<Product>? preloadedProducts,
    String? productId,
  }) async =>
      const {};
}

class _StubLocationRepo extends LocationRepository {
  @override
  Future<List<StockLocation>> getLocations({
    String? businessId,
    bool onlyActive = true,
    bool requireFresh = false,
  }) async =>
      const [];
}

void main() {
  const bizId = '11111111-1111-4111-8111-111111111111';
  const otherBizId = '22222222-2222-4222-8222-222222222222';
  const locId = '33333333-3333-4333-8333-333333333333';

  setUp(() async {
    await TestSupabaseHarness.ensureHermetic();
    RealtimeSyncService.instance.resetForTesting();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    CurrentBusinessService.instance.resetForTesting();
  });

  tearDown(() {
    RealtimeSyncService.instance.resetForTesting();
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.resetForTesting();
  });

  group('RealtimeSyncService debounced event dispatch', () {
    test('coalesces burst inventory_balances events into a single notification', () async {
      RealtimeSyncService.instance.debounceDuration =
          const Duration(milliseconds: 40);
      RealtimeSyncService.instance.setConnectedForTesting(
        connected: true,
        businessId: bizId,
      );

      var inventoryTicks = 0;
      var salesTicks = 0;
      void onInv() => inventoryTicks++;
      void onSales() => salesTicks++;
      InventoryChangeNotifier.instance.addListener(onInv);
      SalesChangeNotifier.instance.addListener(onSales);
      addTearDown(() {
        InventoryChangeNotifier.instance.removeListener(onInv);
        SalesChangeNotifier.instance.removeListener(onSales);
      });

      // Simulate 5 rapid inventory_balances updates from a multi-line checkout
      for (var i = 0; i < 5; i++) {
        RealtimeSyncService.instance.handleRealtimeEvent(
          table: 'inventory_balances',
          businessId: bizId,
          locationId: locId,
        );
      }

      expect(inventoryTicks, 0, reason: 'Debounce must defer immediate dispatch');
      await Future<void>.delayed(const Duration(milliseconds: 90));

      expect(RealtimeSyncService.instance.totalEventsReceived, 5);
      expect(inventoryTicks, 1, reason: '5 burst updates must coalesce into 1 refresh');
      expect(salesTicks, 0);
    });

    test('sales Realtime event notifies sales, inventory, and reporting coordinator', () async {
      RealtimeSyncService.instance.debounceDuration =
          const Duration(milliseconds: 30);
      RealtimeSyncService.instance.setConnectedForTesting(
        connected: true,
        businessId: bizId,
      );

      var invTicks = 0;
      var salesTicks = 0;
      var reportingTicks = 0;
      void onInv() => invTicks++;
      void onSales() => salesTicks++;
      void onReport() => reportingTicks++;

      InventoryChangeNotifier.instance.addListener(onInv);
      SalesChangeNotifier.instance.addListener(onSales);
      ReportingRefreshCoordinator.instance.addListener(onReport);
      addTearDown(() {
        InventoryChangeNotifier.instance.removeListener(onInv);
        SalesChangeNotifier.instance.removeListener(onSales);
        ReportingRefreshCoordinator.instance.removeListener(onReport);
      });

      RealtimeSyncService.instance.handleRealtimeEvent(
        table: 'sales',
        businessId: bizId,
        locationId: locId,
      );

      await Future<void>.delayed(const Duration(milliseconds: 70));

      expect(invTicks, 1);
      expect(salesTicks, 1);
      expect(reportingTicks, 1);
      expect(ReportingRefreshCoordinator.instance.lastBusinessId, bizId);
      expect(ReportingRefreshCoordinator.instance.lastLocationId, locId);
    });

    test('ignores cross-tenant Realtime events for non-active business', () async {
      RealtimeSyncService.instance.debounceDuration =
          const Duration(milliseconds: 20);
      RealtimeSyncService.instance.setConnectedForTesting(
        connected: true,
        businessId: bizId,
      );

      var invTicks = 0;
      void onInv() => invTicks++;
      InventoryChangeNotifier.instance.addListener(onInv);
      addTearDown(() => InventoryChangeNotifier.instance.removeListener(onInv));

      RealtimeSyncService.instance.handleRealtimeEvent(
        table: 'inventory_balances',
        businessId: otherBizId,
        locationId: locId,
      );

      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(invTicks, 0);
      expect(RealtimeSyncService.instance.totalEventsReceived, 0);
    });
  });

  group('InventoryProductsView Realtime-first sync', () {
    setUpAll(TestSupabaseHarness.initialize);

    testWidgets(
      'suppresses 30s polling when Realtime is connected and refreshes immediately on Realtime event',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        RealtimeSyncService.instance.debounceDuration =
            const Duration(milliseconds: 100);
        RealtimeSyncService.instance.setConnectedForTesting(
          connected: true,
          businessId: bizId,
        );

        final productRepo = _StubProductRepo()
          ..items = [
            Product(
              id: 'prod-rt-1',
              businessId: bizId,
              name: 'Realtime Silk Blazer',
              status: 'active',
              trackStockLevels: true,
            ),
          ];
        final inventoryRepo = _StubInventoryRepo()..availableQty = 10;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: InventoryProductsView(
                businessId: bizId,
                locationId: locId,
                productRepository: productRepo,
                inventoryRepository: inventoryRepo,
                locationRepository: _StubLocationRepo(),
                supplierRepository: SupplierRepository(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Realtime Silk Blazer'), findsOneWidget);
        expect(find.text('10'), findsWidgets);
        final initialFetchCount = inventoryRepo.summaryFetchCount;

        // Advance 65 seconds (> 2 polling intervals): NO blind polling fetches should fire!
        inventoryRepo.availableQty = 7;
        await tester.pump(const Duration(seconds: 65));
        await tester.pumpAndSettle();
        expect(
          inventoryRepo.summaryFetchCount,
          initialFetchCount,
          reason: '30s polling timer must stay inactive while Realtime is connected',
        );

        // Now deliver a Realtime inventory_balances event -> debounced refresh updates stock to 7
        RealtimeSyncService.instance.handleRealtimeEvent(
          table: 'inventory_balances',
          businessId: bizId,
          locationId: locId,
        );
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pumpAndSettle();

        expect(inventoryRepo.summaryFetchCount, greaterThan(initialFetchCount));
        expect(find.text('7'), findsWidgets);
      },
    );
  });
}
