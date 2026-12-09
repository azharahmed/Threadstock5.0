import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product_inventory_summary.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';

void main() {
  setUp(() {
    ProductRepository.clearLocalState();
    CategoryRepository.clearLocalState();
    SupplierRepository.clearLocalState();
    LocationRepository.clearLocalState();
    SalesRepository.clearLocalSalesForTesting();
    AuthorizationService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    CurrentBusinessService.instance.setCurrentBusinessId('biz_launch_grid');
    CurrentBusinessService.instance.setCurrentInventoryLocationId('loc_winst');
  });

  tearDown(() {
    ProductRepository.clearLocalState();
    SalesRepository.clearLocalSalesForTesting();
  });

  group('THREADSTOCK INVENTORY SALES 30D & COMMITTED COLUMN REMOVAL', () {
    test(
      '1. Sell-through % calculation on ProductInventorySummary matches authoritative formula',
      () {
        // 2 sold, 68 available -> 2 / (2 + 68) = 2/70 = 2.857% -> 3%
        final summary1 = ProductInventorySummary(
          productId: 'product1',
          variantCount: 7,
          availableQty: 68,
          committedQty: 5, // backend committed_qty preserved
          stockStatus: StockStatus.inStock,
          sales30d: 2,
        );
        expect(summary1.sales30d, 2);
        expect(summary1.committedQty, 5);
        expect(summary1.sellThroughPct, 3);

        // 3 sold, 67 available -> 3 / 70 = 4.28% -> 4%
        final summary2 = ProductInventorySummary(
          productId: 'product1',
          variantCount: 7,
          availableQty: 67,
          committedQty: 5,
          stockStatus: StockStatus.inStock,
          sales30d: 3,
        );
        expect(summary2.sellThroughPct, 4);

        // 0 sold, 50 available -> 0%
        final summary3 = ProductInventorySummary(
          productId: 'prod_zero',
          variantCount: 1,
          availableQty: 50,
          committedQty: 0,
          stockStatus: StockStatus.inStock,
          sales30d: 0,
        );
        expect(summary3.sellThroughPct, 0);

        // 0 sold, 0 available -> 0% (no division by zero)
        final summary4 = ProductInventorySummary(
          productId: 'prod_empty',
          variantCount: 1,
          availableQty: 0,
          committedQty: 0,
          stockStatus: StockStatus.outOfStock,
          sales30d: 0,
        );
        expect(summary4.sellThroughPct, 0);
      },
    );

    test(
      '2. Authoritative Sales 30D aggregation correctly detects TS-2026-000001 (qty 2)',
      () async {
        final inventoryRepo = InventoryRepository();

        // Add completed sale TS-2026-000001 with 2 items for product1 at loc_winst
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale_1',
            businessId: 'biz_launch_grid',
            locationId: 'loc_winst',
            saleNumber: 'TS-2026-000001',
            status: 'completed',
            subtotalMinor: 20000,
            totalMinor: 20000,
            createdAt: DateTime.now().subtract(const Duration(days: 2)),
            completedAt: DateTime.now().subtract(const Duration(days: 2)),
            items: const [
              SaleItem(
                id: 'item_1',
                saleId: 'sale_1',
                productId: 'product1',
                variantId: 'var_white_s',
                skuSnapshot: 'TS-P1-WHT-S',
                productNameSnapshot: 'product1',
                variantTitleSnapshot: 'White / S',
                quantity: 1,
                unitPriceMinor: 10000,
                taxableAmountMinor: 10000,
                lineTotalMinor: 10000,
              ),
              SaleItem(
                id: 'item_2',
                saleId: 'sale_1',
                productId: 'product1',
                variantId: 'var_white_xs',
                skuSnapshot: 'TS-P1-WHT-XS',
                productNameSnapshot: 'product1',
                variantTitleSnapshot: 'White / XS',
                quantity: 1,
                unitPriceMinor: 10000,
                taxableAmountMinor: 10000,
                lineTotalMinor: 10000,
              ),
            ],
          ),
        );

        final salesMap = await inventoryRepo.getProductSales30d(
          businessId: 'biz_launch_grid',
          locationId: 'loc_winst',
        );

        expect(salesMap['product1'], 2);
      },
    );

    test(
      '3. Non-completed sales (held, cancelled, draft) and sales older than 30 days are excluded',
      () async {
        final inventoryRepo = InventoryRepository();

        // 1. Completed sale (qty 2)
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale_completed',
            businessId: 'biz_launch_grid',
            locationId: 'loc_winst',
            saleNumber: 'TS-2026-000001',
            status: 'completed',
            subtotalMinor: 20000,
            totalMinor: 20000,
            createdAt: DateTime.now().subtract(const Duration(days: 1)),
            completedAt: DateTime.now().subtract(const Duration(days: 1)),
            items: const [
              SaleItem(
                id: 'si_c1',
                saleId: 'sale_completed',
                productId: 'product1',
                skuSnapshot: 'TS-P1',
                productNameSnapshot: 'product1',
                quantity: 2,
                unitPriceMinor: 10000,
                taxableAmountMinor: 10000,
                lineTotalMinor: 20000,
              ),
            ],
          ),
        );

        // 2. Held sale (should be excluded)
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale_held',
            businessId: 'biz_launch_grid',
            locationId: 'loc_winst',
            saleNumber: 'TS-HELD-001',
            status: 'held',
            subtotalMinor: 10000,
            totalMinor: 10000,
            items: const [
              SaleItem(
                id: 'si_held',
                saleId: 'sale_held',
                productId: 'product1',
                skuSnapshot: 'TS-P1',
                productNameSnapshot: 'product1',
                quantity: 5,
                unitPriceMinor: 10000,
                taxableAmountMinor: 10000,
                lineTotalMinor: 50000,
              ),
            ],
          ),
        );

        // 3. Cancelled sale (should be excluded)
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale_cancelled',
            businessId: 'biz_launch_grid',
            locationId: 'loc_winst',
            saleNumber: 'TS-CANC-001',
            status: 'cancelled',
            subtotalMinor: 10000,
            totalMinor: 10000,
            items: const [
              SaleItem(
                id: 'si_canc',
                saleId: 'sale_cancelled',
                productId: 'product1',
                skuSnapshot: 'TS-P1',
                productNameSnapshot: 'product1',
                quantity: 3,
                unitPriceMinor: 10000,
                taxableAmountMinor: 10000,
                lineTotalMinor: 30000,
              ),
            ],
          ),
        );

        // 4. Draft sale (should be excluded)
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale_draft',
            businessId: 'biz_launch_grid',
            locationId: 'loc_winst',
            saleNumber: 'TS-DRAFT-001',
            status: 'draft',
            subtotalMinor: 10000,
            totalMinor: 10000,
            items: const [
              SaleItem(
                id: 'si_draft',
                saleId: 'sale_draft',
                productId: 'product1',
                skuSnapshot: 'TS-P1',
                productNameSnapshot: 'product1',
                quantity: 4,
                unitPriceMinor: 10000,
                taxableAmountMinor: 10000,
                lineTotalMinor: 40000,
              ),
            ],
          ),
        );

        // 5. Old sale older than 30 days (40 days ago - should be excluded)
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale_old',
            businessId: 'biz_launch_grid',
            locationId: 'loc_winst',
            saleNumber: 'TS-OLD-001',
            status: 'completed',
            subtotalMinor: 10000,
            totalMinor: 10000,
            createdAt: DateTime.now().subtract(const Duration(days: 40)),
            completedAt: DateTime.now().subtract(const Duration(days: 40)),
            items: const [
              SaleItem(
                id: 'si_old',
                saleId: 'sale_old',
                productId: 'product1',
                skuSnapshot: 'TS-P1',
                productNameSnapshot: 'product1',
                quantity: 10,
                unitPriceMinor: 10000,
                taxableAmountMinor: 10000,
                lineTotalMinor: 100000,
              ),
            ],
          ),
        );

        final salesMap = await inventoryRepo.getProductSales30d(
          businessId: 'biz_launch_grid',
          locationId: 'loc_winst',
        );

        // Only the completed sale of qty 2 must be included!
        expect(salesMap['product1'], 2);
      },
    );

    test(
      '4. Location scope isolation: selected location vs All Locations',
      () async {
        final inventoryRepo = InventoryRepository();

        // Sale at Winst sai kalyan (qty 2)
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale_winst',
            businessId: 'biz_launch_grid',
            locationId: 'loc_winst',
            saleNumber: 'TS-WINST-01',
            status: 'completed',
            subtotalMinor: 20000,
            totalMinor: 20000,
            createdAt: DateTime.now().subtract(const Duration(days: 1)),
            completedAt: DateTime.now().subtract(const Duration(days: 1)),
            items: const [
              SaleItem(
                id: 'si_w1',
                saleId: 'sale_winst',
                productId: 'product1',
                skuSnapshot: 'TS-P1',
                productNameSnapshot: 'product1',
                quantity: 2,
                unitPriceMinor: 10000,
                taxableAmountMinor: 10000,
                lineTotalMinor: 20000,
              ),
            ],
          ),
        );

        // Sale at second location Downtown (qty 5)
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale_downtown',
            businessId: 'biz_launch_grid',
            locationId: 'loc_downtown',
            saleNumber: 'TS-DOWN-01',
            status: 'completed',
            subtotalMinor: 50000,
            totalMinor: 50000,
            createdAt: DateTime.now().subtract(const Duration(days: 2)),
            completedAt: DateTime.now().subtract(const Duration(days: 2)),
            items: const [
              SaleItem(
                id: 'si_d1',
                saleId: 'sale_downtown',
                productId: 'product1',
                skuSnapshot: 'TS-P1',
                productNameSnapshot: 'product1',
                quantity: 5,
                unitPriceMinor: 10000,
                taxableAmountMinor: 10000,
                lineTotalMinor: 50000,
              ),
            ],
          ),
        );

        // 1. Scoped to Winst sai kalyan: must return 2
        final winstSales = await inventoryRepo.getProductSales30d(
          businessId: 'biz_launch_grid',
          locationId: 'loc_winst',
        );
        expect(winstSales['product1'], 2);

        // 2. Scoped to Downtown: must return 5
        final downtownSales = await inventoryRepo.getProductSales30d(
          businessId: 'biz_launch_grid',
          locationId: 'loc_downtown',
        );
        expect(downtownSales['product1'], 5);

        // 3. Scoped to All Locations (null / 'all'): must return 2 + 5 = 7
        final allSales = await inventoryRepo.getProductSales30d(
          businessId: 'biz_launch_grid',
          locationId: 'all',
        );
        expect(allSales['product1'], 7);
      },
    );

    testWidgets(
      '5. Inventory table UI: Committed column removed and Sales 30D shows 2',
      (tester) async {
        final productRepo = ProductRepository();
        final inventoryRepo = InventoryRepository();
        final locationRepo = LocationRepository();
        final categoryRepo = CategoryRepository();
        final supplierRepo = SupplierRepository();

        // Seed location
        LocationRepository.setLocationsForTesting('biz_launch_grid', [
          const StockLocation(
            id: 'loc_winst',
            businessId: 'biz_launch_grid',
            name: 'Winst sai kalyan',
          ),
        ]);

        // Publish product1 with 68 available units
        await productRepo.publishProduct(
          productId: 'product1',
          businessId: 'biz_launch_grid',
          name: 'product1',
          brandId: 'brand_1',
          categoryId: 'cat_1',
          supplierId: 'sup_1',
          taxCategory: 'Standard',
          costPriceCents: 1000,
          retailPriceCents: 2000,
          sku: 'TS-P1-001',
          trackStockLevels: true,
          locationId: 'loc_winst',
          openingStock: 68,
        );

        // Completed sale TS-2026-000001 (qty 2)
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale_1',
            businessId: 'biz_launch_grid',
            locationId: 'loc_winst',
            saleNumber: 'TS-2026-000001',
            status: 'completed',
            subtotalMinor: 20000,
            totalMinor: 20000,
            createdAt: DateTime.now().subtract(const Duration(days: 1)),
            completedAt: DateTime.now().subtract(const Duration(days: 1)),
            items: const [
              SaleItem(
                id: 'si_1',
                saleId: 'sale_1',
                productId: 'product1',
                variantId: 'var_1',
                skuSnapshot: 'TS-P1-WHT-S',
                productNameSnapshot: 'product1',
                quantity: 1,
                unitPriceMinor: 10000,
                taxableAmountMinor: 10000,
                lineTotalMinor: 10000,
              ),
              SaleItem(
                id: 'si_2',
                saleId: 'sale_1',
                productId: 'product1',
                variantId: 'var_2',
                skuSnapshot: 'TS-P1-WHT-XS',
                productNameSnapshot: 'product1',
                quantity: 1,
                unitPriceMinor: 10000,
                taxableAmountMinor: 10000,
                lineTotalMinor: 10000,
              ),
            ],
          ),
        );

        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: InventoryProductsView(
                businessId: 'biz_launch_grid',
                locationId: 'loc_winst',
                productRepository: productRepo,
                inventoryRepository: inventoryRepo,
                locationRepository: locationRepo,
                categoryRepository: categoryRepo,
                supplierRepository: supplierRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Verify Committed is removed from table header
        expect(find.text('Product'), findsWidgets);
        expect(find.text('Variants'), findsWidgets);
        expect(find.text('Available'), findsWidgets);
        expect(
          find.text('Committed'),
          findsNothing,
        ); // Committed column REMOVED
        expect(find.text('Incoming'), findsWidgets);
        expect(find.text('Sales 30D'), findsWidgets);
        expect(find.text('Sell-through %'), findsWidgets);
        expect(find.text('Status'), findsWidgets);

        // 2. Verify row content: Available = 68, Sales 30D = 2, Sell-through = 3%
        expect(find.text('product1'), findsWidgets);
        expect(find.text('68'), findsWidgets); // Available
        expect(find.text('2'), findsWidgets); // Sales 30D
        expect(
          find.text('3%'),
          findsWidgets,
        ); // Sell-through % (2 / 70 * 100 = 3%)
        expect(find.text('In Stock'), findsWidgets);
      },
    );

    testWidgets(
      '6. Subsequent sale completes -> Sales 30D updates from 2 to 3 and Available decreases',
      (tester) async {
        final productRepo = ProductRepository();
        final inventoryRepo = InventoryRepository();
        final locationRepo = LocationRepository();
        final categoryRepo = CategoryRepository();
        final supplierRepo = SupplierRepository();

        LocationRepository.setLocationsForTesting('biz_launch_grid', [
          const StockLocation(
            id: 'loc_winst',
            businessId: 'biz_launch_grid',
            name: 'Winst sai kalyan',
          ),
        ]);

        await productRepo.publishProduct(
          productId: 'product1',
          businessId: 'biz_launch_grid',
          name: 'product1',
          brandId: 'brand_1',
          categoryId: 'cat_1',
          supplierId: 'sup_1',
          taxCategory: 'Standard',
          costPriceCents: 1000,
          retailPriceCents: 2000,
          sku: 'TS-P1-001',
          trackStockLevels: true,
          locationId: 'loc_winst',
          openingStock: 68,
        );

        // Initial sale: TS-2026-000001 (qty 2)
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale_1',
            businessId: 'biz_launch_grid',
            locationId: 'loc_winst',
            saleNumber: 'TS-2026-000001',
            status: 'completed',
            subtotalMinor: 20000,
            totalMinor: 20000,
            createdAt: DateTime.now().subtract(const Duration(days: 1)),
            completedAt: DateTime.now().subtract(const Duration(days: 1)),
            items: const [
              SaleItem(
                id: 'si_1',
                saleId: 'sale_1',
                productId: 'product1',
                skuSnapshot: 'TS-P1',
                productNameSnapshot: 'product1',
                quantity: 2,
                unitPriceMinor: 10000,
                taxableAmountMinor: 10000,
                lineTotalMinor: 20000,
              ),
            ],
          ),
        );

        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: InventoryProductsView(
                businessId: 'biz_launch_grid',
                locationId: 'loc_winst',
                productRepository: productRepo,
                inventoryRepository: inventoryRepo,
                locationRepository: locationRepo,
                categoryRepository: categoryRepo,
                supplierRepository: supplierRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('2'), findsWidgets); // Initial Sales 30D = 2
        expect(find.text('68'), findsWidgets); // Initial Available = 68

        // Another sale completes: 1 unit sold, stock decreases by 1
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale_2',
            businessId: 'biz_launch_grid',
            locationId: 'loc_winst',
            saleNumber: 'TS-2026-000002',
            status: 'completed',
            subtotalMinor: 10000,
            totalMinor: 10000,
            createdAt: DateTime.now(),
            completedAt: DateTime.now(),
            items: const [
              SaleItem(
                id: 'si_2',
                saleId: 'sale_2',
                productId: 'product1',
                skuSnapshot: 'TS-P1',
                productNameSnapshot: 'product1',
                quantity: 1,
                unitPriceMinor: 10000,
                taxableAmountMinor: 10000,
                lineTotalMinor: 10000,
              ),
            ],
          ),
        );
        // Decrement available stock in local fallback
        ProductRepository.setFallbackInventory('product1_loc_winst', 67);
        final variants = ProductRepository.getFallbackVariants('product1');
        for (final v in variants) {
          ProductRepository.setFallbackInventory('${v.id}_loc_winst', 67);
        }

        // Invalidation triggers refresh without app restart
        SalesChangeNotifier.instance.notifySalesChanged();
        await tester.pumpAndSettle();

        // Sales 30D is now 3, Available is 67, Sell-through is 4%
        expect(find.text('3'), findsWidgets);
        expect(find.text('67'), findsWidgets);
        expect(find.text('4%'), findsWidgets);
      },
    );
  });
}
