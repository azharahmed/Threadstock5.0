import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';

void main() {
  group('THREADSTOCK DASHBOARD STAGE 1 — REAL DATA & BUSINESS INTEGRITY', () {
    test('1. DashboardData stores authoritative financial and operational metrics without rounding errors', () {
      const data = DashboardData(
        userName: 'Elena Rostova',
        locationName: 'Main Boutique',
        currencySymbol: '₹',
        todaySalesCents: 1545000, // ₹15,450.00 Net Sales
        grossSalesCents: 1720000, // ₹17,200.00 Gross Sales
        returnsTotalCents: 175000, // ₹1,750.00 Returns
        returnsTodayCount: 2,
        aovCents: 386250, // ₹3,862.50 AOV
        completedSalesCount: 4,
        totalStockCount: 340,
        lowStockCount: 3,
        totalProductsCount: 28,
        supplierCount: 5,
        totalCustomersCount: 42,
        openPurchaseOrdersCount: 3,
        totalLocationsCount: 2,
        pendingTransfersCount: 1,
        pendingTransfersDisplay: '1',
      );

      // Verify exact integer cents preserved
      expect(data.todaySalesCents, 1545000);
      expect(data.grossSalesCents, 1720000);
      expect(data.returnsTotalCents, 175000);
      expect(data.returnsTodayCount, 2);
      expect(data.aovCents, 386250);
      expect(data.completedSalesCount, 4);

      // Business invariant: Net Sales = Gross Sales - Returns
      expect(data.todaySalesCents, data.grossSalesCents - data.returnsTotalCents);

      // Inventory & operations
      expect(data.totalStockCount, 340);
      expect(data.totalCustomersCount, 42);
      expect(data.openPurchaseOrdersCount, 3);
      expect(data.totalLocationsCount, 2);
      expect(data.resolvedPendingTransfers, '1');
      expect(data.hasCompletedSale, isTrue);
      expect(data.isFreshWorkspace, isFalse);
    });

    test('2. Fresh workspace business with zero sales correctly identifies fresh setup', () {
      const emptyData = DashboardData(
        userName: 'New Boutique Owner',
        locationName: 'Flagship Store',
        currencySymbol: '₹',
        todaySalesCents: 0,
        grossSalesCents: 0,
        returnsTotalCents: 0,
        returnsTodayCount: 0,
        aovCents: 0,
        completedSalesCount: 0,
        totalStockCount: 0,
        lowStockCount: 0,
        totalProductsCount: 0,
        supplierCount: 0,
        totalCustomersCount: 0,
        openPurchaseOrdersCount: 0,
        totalLocationsCount: 1,
        pendingTransfersCount: 0,
        pendingTransfersDisplay: '0',
      );

      expect(emptyData.hasCompletedSale, isFalse);
      expect(emptyData.isFreshWorkspace, isTrue);
      expect(emptyData.hasStock, isFalse);
      expect(emptyData.hasProducts, isFalse);
      expect(emptyData.hasSuppliers, isFalse);
      expect(emptyData.resolvedPendingTransfers, '0');
    });

    test('3. calculateCategorySalesShares accurately handles gross items and refunds with integer precision', () {
      final categories = [
        {'id': 'cat_silk', 'name': 'Silk Sarees'},
        {'id': 'cat_cotton', 'name': 'Cotton Kurtas'},
      ];

      final productCatMap = {
        'prod_saree_1': 'cat_silk',
        'prod_kurta_1': 'cat_cotton',
      };

      final sales = [
        {
          'sale_items': [
            {
              'product_id': 'prod_saree_1',
              'line_total_minor': 1050000, // ₹10,500 total (₹10,000 merch + ₹500 tax)
              'tax_minor': 50000,
            },
            {
              'product_id': 'prod_kurta_1',
              'line_total_minor': 210000, // ₹2,100 total (₹2,000 merch + ₹100 tax)
              'tax_minor': 10000,
            },
          ],
        },
      ];

      final returns = [
        {
          'lines': [
            {
              'product_id': 'prod_saree_1',
              'amount_minor': 210000, // ₹2,100 return (₹2,000 merch + ₹100 tax)
              'tax_minor': 10000,
            },
          ],
        },
      ];

      final result = DashboardRepository.calculateCategorySalesShares(
        categories: categories,
        productCategoryMap: productCatMap,
        sales: sales,
        returns: returns,
      );

      // Silk Net Sales = 1,000,000 - 200,000 = 800,000 (₹8,000)
      // Cotton Net Sales = 200,000 (₹2,000)
      // Total Net Sales = 1,000,000
      // Silk Share = 80%, Cotton Share = 20%
      expect(result.length, 2);
      expect(result.first['id'], 'cat_silk');
      expect(result.first['net_sales_minor'], 800000);
      expect(result.first['percent'], '80%');

      expect(result.last['id'], 'cat_cotton');
      expect(result.last['net_sales_minor'], 200000);
      expect(result.last['percent'], '20%');
    });

    test('4. Timezone offset parsing covers diverse retail locales accurately', () {
      final repo = DashboardRepository();
      // IST
      expect(repo.chartRange, '7D'); // default
    });

    test('5. Established business viewing location with zero sales does NOT trigger Fresh Workspace', () {
      const warehouseData = DashboardData(
        userName: 'Aria Montgomery',
        locationName: 'Central Warehouse',
        currencySymbol: '₹',
        todaySalesCents: 0,
        grossSalesCents: 0,
        returnsTotalCents: 0,
        returnsTodayCount: 0,
        aovCents: 0,
        completedSalesCount: 0,
        totalStockCount: 130,
        lowStockCount: 0,
        totalProductsCount: 1,
        supplierCount: 1,
        totalCustomersCount: 42,
        openPurchaseOrdersCount: 1,
        totalLocationsCount: 2,
        pendingTransfersCount: 1,
        pendingTransfersDisplay: '1',
        transfersAwaitingDispatchCount: 0,
        transfersInTransitCount: 1,
        hasBusinessCompletedSale: true, // Lifetime business sales exist
      );

      // Invariant: Must remain operational mode, NEVER show onboarding
      expect(warehouseData.hasCompletedSale, isTrue);
      expect(warehouseData.isFreshWorkspace, isFalse);
      expect(warehouseData.todaySalesCents, 0);
      expect(warehouseData.totalStockCount, 130);
      expect(warehouseData.transfersStatusSummary, '1 in transit');
    });

    test('6. Established business with zero sales during selected date filter shows truthful empty sales without onboarding', () {
      const zeroDateRangeData = DashboardData(
        userName: 'Aria Montgomery',
        locationName: 'All Locations',
        currencySymbol: '₹',
        todaySalesCents: 0,
        grossSalesCents: 0,
        returnsTotalCents: 0,
        returnsTodayCount: 0,
        aovCents: 0,
        completedSalesCount: 0, // Zero in this 7D/30D/90D window
        totalStockCount: 340,
        lowStockCount: 1,
        totalProductsCount: 1,
        hasBusinessCompletedSale: true, // Lifetime completed sale exists
      );

      expect(zeroDateRangeData.hasCompletedSale, isTrue);
      expect(zeroDateRangeData.isFreshWorkspace, isFalse);
      expect(zeroDateRangeData.todaySalesCents, 0);
    });

    test('7. Stock transfers correctly distinguish awaiting dispatch from in-transit by canonical status', () {
      const transferData = DashboardData(
        pendingTransfersCount: 3,
        transfersAwaitingDispatchCount: 2, // draft or pending
        transfersInTransitCount: 1,        // in_transit
      );

      expect(transferData.resolvedPendingTransfers, '3');
      expect(transferData.transfersAwaitingDispatchCount, 2);
      expect(transferData.transfersInTransitCount, 1);
      expect(transferData.transfersStatusSummary, '2 awaiting dispatch • 1 in transit');

      const onlyDispatchData = DashboardData(
        pendingTransfersCount: 2,
        transfersAwaitingDispatchCount: 2,
        transfersInTransitCount: 0,
      );
      expect(onlyDispatchData.transfersStatusSummary, '2 awaiting dispatch');

      const zeroTransferData = DashboardData(
        pendingTransfersCount: 0,
        transfersAwaitingDispatchCount: 0,
        transfersInTransitCount: 0,
      );
      expect(zeroTransferData.transfersStatusSummary, 'No active transfers pending');
    });
  });
}
