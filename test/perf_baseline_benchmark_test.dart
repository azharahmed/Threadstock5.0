import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/network/supabase_pagination.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_inventory_summary.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';

import 'helpers/test_supabase_harness.dart';

class _BenchProductRepo extends ProductRepository {
  _BenchProductRepo(this.products);
  final List<Product> products;

  @override
  Future<List<Product>> getProducts({String? businessId}) async => products;
}

class _BenchInventoryRepo extends InventoryRepository {
  _BenchInventoryRepo(this.summaries);
  final Map<String, ProductInventorySummary> summaries;

  @override
  Future<Map<String, ProductInventorySummary>> getProductInventorySummaries({
    String? businessId,
    String? locationId,
    List<Product>? preloadedProducts,
  }) async =>
      summaries;

  @override
  Future<Map<String, Map<String, int>>> getCrossLocationStock({
    String? businessId,
    List<Product>? preloadedProducts,
    String? productId,
  }) async =>
      const {};
}

class _BenchLocationRepo extends LocationRepository {
  @override
  Future<List<StockLocation>> getLocations({
    String? businessId,
    bool onlyActive = true,
    bool requireFresh = false,
  }) async =>
      const [];
}

void main() {
  const bizId = '00000000-0000-4000-8000-00000000c001';

  setUp(() async {
    await TestSupabaseHarness.ensureHermetic();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    CurrentBusinessService.instance.resetForTesting();
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.resetForTesting();
  });

  group('Performance Baselines (10K SKU pagination & 1K-product catalog UI)', () {
    test('paginates 10,000 SKUs across 20 deterministic 500-row pages within budget', () async {
      final dataset = List.generate(
        10000,
        (i) => <String, dynamic>{
          'id': 'sku-${i.toString().padLeft(5, '0')}',
          'variant_id': 'var-$i',
          'available_qty': i % 60,
        },
      );

      final sw = Stopwatch()..start();
      var pagesFetched = 0;
      final rows = await SupabasePagination.fetchAllPaged(
        (from, to) async {
          pagesFetched++;
          if (from >= dataset.length) return const <Map<String, dynamic>>[];
          final end = (to + 1).clamp(0, dataset.length);
          return dataset.sublist(from, end);
        },
        tag: 'PerfBenchmark',
        entity: 'sku_10k',
        pageSize: 500,
      );
      sw.stop();

      // ignore: avoid_print
      print(
        '[PERF_BASELINE] 10,000-SKU pagination: ${rows.length} rows in '
        '$pagesFetched pages (${sw.elapsedMilliseconds}ms)',
      );

      expect(rows.length, 10000);
      expect(pagesFetched, 21); // 20 full pages + 1 empty terminator
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });

    testWidgets(
      'renders 1,000-product (6,000-SKU) InventoryProductsView and filters without jank/overflow',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final products = List.generate(
          1000,
          (i) => Product(
            id: 'bench-prod-$i',
            businessId: bizId,
            name: 'Atelier Garment ${i.toString().padLeft(4, '0')}',
            status: 'active',
            trackStockLevels: true,
            lowStockThreshold: 10,
          ),
        );
        final summaries = {
          for (var i = 0; i < products.length; i++)
            products[i].id: ProductInventorySummary(
              productId: products[i].id,
              variantCount: 6,
              availableQty: i % 50,
              committedQty: i % 4,
              damagedQty: 0,
              stockStatus: (i % 50 == 0)
                  ? StockStatus.outOfStock
                  : (i % 50 <= 10 ? StockStatus.lowStock : StockStatus.inStock),
              trackStockLevels: true,
              lowStockThreshold: 10,
            ),
        };

        final mountSw = Stopwatch()..start();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: InventoryProductsView(
                businessId: bizId,
                productRepository: _BenchProductRepo(products),
                inventoryRepository: _BenchInventoryRepo(summaries),
                locationRepository: _BenchLocationRepo(),
                supplierRepository: SupplierRepository(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        mountSw.stop();

        expect(find.text('Showing 1–50 of 1000 products'), findsOneWidget);
        expect(find.textContaining('Atelier Garment '), findsWidgets);

        // Verify next-page pagination navigation works
        await tester.ensureVisible(find.byIcon(Icons.chevron_right_rounded));
        await tester.tap(find.byIcon(Icons.chevron_right_rounded));
        await tester.pumpAndSettle();
        expect(find.text('Showing 51–100 of 1000 products'), findsOneWidget);

        // Measure filter switch latency across 1,000 products
        final filterSw = Stopwatch()..start();
        await tester.ensureVisible(find.text('All Statuses').first);
        await tester.tap(find.text('All Statuses').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Low Stock').last);
        await tester.pumpAndSettle();
        filterSw.stop();

        // ignore: avoid_print
        print(
          '[PERF_BASELINE] InventoryProductsView 1,000 products (6,000 SKUs): '
          'mount=${mountSw.elapsedMilliseconds}ms, filter=${filterSw.elapsedMilliseconds}ms',
        );

        expect(tester.takeException(), isNull);
        expect(mountSw.elapsedMilliseconds, lessThan(10000));
        expect(filterSw.elapsedMilliseconds, lessThan(5000));
      },
    );
  });
}
