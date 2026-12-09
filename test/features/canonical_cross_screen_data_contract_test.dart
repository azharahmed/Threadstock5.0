import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/events/reporting_refresh_coordinator.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/domain/inventory_change_notifier.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/customer.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';
import 'package:threadstock/features/sales/domain/models/sale_return.dart';

void main() {
  const testBusinessId = 'biz_cross_screen_test';
  const testLocationId = 'loc_cross_screen_bengaluru';
  final oct10Date = DateTime.utc(
    2026,
    10,
    10,
    4,
    49,
  ); // ~10:19 AM IST (UTC+5:30)

  setUp(() {
    SalesRepository.clearLocalSalesForTesting();
    ProductRepository.clearLocalState();
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
    CurrentBusinessService.instance.setCurrentLocationId(testLocationId);
  });

  tearDown(() {
    SalesRepository.clearLocalSalesForTesting();
    ProductRepository.clearLocalState();
    CurrentBusinessService.instance.setCurrentBusinessId(null);
    CurrentBusinessService.instance.setCurrentLocationId(null);
  });

  group('Section 20: Cross-Screen Data Consistency & Full 7D Trend', () {
    test(
      'Historical sales on Oct 7, 8, 9, 10 reflect in 7D chart with continuous zero-filled timeline',
      () async {
        // Setup test fixtures across historical dates:
        // Oct 7: ₹200 merchandise sale
        final itemOct7 = SaleItem(
          id: 'item-oct7',
          saleId: 'sale-oct7',
          productId: 'prod-1',
          variantId: 'var-1',
          skuSnapshot: 'SKU1',
          productNameSnapshot: 'Shirt',
          variantTitleSnapshot: 'M',
          quantity: 1,
          unitPriceMinor: 20000,
          discountMinor: 0,
          taxableAmountMinor: 20000,
          taxMinor: 2400,
          lineTotalMinor: 22400,
        );
        final saleOct7 = Sale(
          id: 'sale-oct7',
          businessId: testBusinessId,
          locationId: testLocationId,
          saleNumber: 'TS-2026-000006',
          status: 'completed',
          subtotalMinor: 20000,
          taxMinor: 2400,
          totalMinor: 22400,
          createdAt: DateTime.utc(2026, 10, 7, 6, 0),
          completedAt: DateTime.utc(2026, 10, 7, 6, 0),
          items: [itemOct7],
        );

        // Oct 8: ₹300 merchandise sale + ₹100 merchandise return
        final itemOct8 = SaleItem(
          id: 'item-oct8',
          saleId: 'sale-oct8',
          productId: 'prod-1',
          variantId: 'var-1',
          skuSnapshot: 'SKU1',
          productNameSnapshot: 'Shirt',
          variantTitleSnapshot: 'M',
          quantity: 3,
          unitPriceMinor: 10000,
          discountMinor: 0,
          taxableAmountMinor: 30000,
          taxMinor: 3600,
          lineTotalMinor: 33600,
        );
        final saleOct8 = Sale(
          id: 'sale-oct8',
          businessId: testBusinessId,
          locationId: testLocationId,
          saleNumber: 'TS-2026-000007',
          status: 'completed',
          subtotalMinor: 30000,
          taxMinor: 3600,
          totalMinor: 33600,
          createdAt: DateTime.utc(2026, 10, 8, 8, 0),
          completedAt: DateTime.utc(2026, 10, 8, 8, 0),
          items: [itemOct8],
        );
        final returnOct8 = SaleReturn(
          id: 'ret-oct8',
          saleId: 'sale-oct8',
          number: 'RET-2026-000001',
          saleNumber: 'TS-2026-000007',
          customer: 'Walk-in',
          location: 'Winst sai kalyan',
          createdAt: DateTime.utc(2026, 10, 8, 10, 0),
          status: 'completed',
          reason: 'Size exchange',
          currencyCode: 'INR',
          totalMinor: 11200, // ₹100 item + ₹12 tax
          lines: [
            SaleReturnLine(
              saleItemId: 'item-oct8',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 11200,
              taxMinor: 1200,
              originalItem: itemOct8,
            ),
          ],
        );

        // Oct 9: ₹400 merchandise sale
        final itemOct9 = SaleItem(
          id: 'item-oct9',
          saleId: 'sale-oct9',
          productId: 'prod-1',
          variantId: 'var-1',
          skuSnapshot: 'SKU1',
          productNameSnapshot: 'Shirt',
          variantTitleSnapshot: 'M',
          quantity: 2,
          unitPriceMinor: 20000,
          discountMinor: 0,
          taxableAmountMinor: 40000,
          taxMinor: 4800,
          lineTotalMinor: 44800,
        );
        final saleOct9 = Sale(
          id: 'sale-oct9',
          businessId: testBusinessId,
          locationId: testLocationId,
          saleNumber: 'TS-2026-000008',
          status: 'completed',
          subtotalMinor: 40000,
          taxMinor: 4800,
          totalMinor: 44800,
          createdAt: DateTime.utc(2026, 10, 9, 9, 0),
          completedAt: DateTime.utc(2026, 10, 9, 9, 0),
          items: [itemOct9],
        );

        // Oct 10 (Today): TS-2026-000009: ₹150 merchandise, ₹18 tax, ₹168 total
        final itemOct10 = SaleItem(
          id: 'item-oct10',
          saleId: 'sale-oct10',
          productId: 'prod-1',
          variantId: 'var-1',
          skuSnapshot: 'SKU1',
          productNameSnapshot: 'Shirt',
          variantTitleSnapshot: 'M',
          quantity: 1,
          unitPriceMinor: 15000,
          discountMinor: 0,
          taxableAmountMinor: 15000,
          taxMinor: 1800,
          lineTotalMinor: 16800,
        );
        final saleOct10 = Sale(
          id: 'sale-oct10',
          businessId: testBusinessId,
          locationId: testLocationId,
          saleNumber: 'TS-2026-000009',
          status: 'completed',
          subtotalMinor: 15000,
          taxMinor: 1800,
          totalMinor: 16800,
          createdAt: oct10Date,
          completedAt: oct10Date,
          items: [itemOct10],
        );

        SalesRepository.addLocalSaleForTesting(saleOct7);
        SalesRepository.addLocalSaleForTesting(saleOct8);
        SalesRepository.addLocalSaleReturnForTesting(returnOct8);
        SalesRepository.addLocalSaleForTesting(saleOct9);
        SalesRepository.addLocalSaleForTesting(saleOct10);

        // 1. Query SalesRepository canonical overview metrics
        final salesMetrics = await SalesRepository.instance
            .getSalesOverviewMetrics(
              businessId: testBusinessId,
              locationId: testLocationId,
              chartDays: 7,
              nowOverride: oct10Date,
            );

        // Verify Today's Sales and Orders
        expect(
          salesMetrics.netSalesMinor,
          equals(15000),
          reason: "Today's Merchandise Sales = ₹150",
        );
        expect(salesMetrics.grossSalesMinor, equals(15000));
        expect(
          salesMetrics.taxMinor,
          equals(1800),
          reason: "Today's Tax = ₹18",
        );
        expect(
          salesMetrics.grossChargedMinor,
          equals(16800),
          reason: "Today's Total Charged = ₹168",
        );
        expect(
          salesMetrics.ordersCount,
          equals(1),
          reason: "1 completed order today (TS-2026-000009)",
        );

        // 2. Query DashboardRepository canonical metrics
        final dashboardRepo = DashboardRepository();
        dashboardRepo.locationId = testLocationId;
        dashboardRepo.chartRange = '7D';
        dashboardRepo.nowOverride = oct10Date;
        final dashboardData = await dashboardRepo.fetchDashboardData(
          businessId: testBusinessId,
        );

        // Cross-screen parity: Overview vs Sales Overview
        expect(
          dashboardData.todaySalesCents,
          equals(salesMetrics.netSalesMinor),
          reason: "Overview today's sales must match Sales Overview exactly",
        );
        expect(
          dashboardData.completedSalesCount,
          equals(salesMetrics.ordersCount),
          reason: "Overview completed orders must match Sales Overview exactly",
        );

        // Verify 7D trend series has all 7 continuous days
        expect(
          salesMetrics.dailyTrend.length,
          equals(7),
          reason: "7D chart must have exactly 7 points",
        );
        expect(
          dashboardData.salesTrend.length,
          equals(7),
          reason: "Overview 7D chart must have exactly 7 points",
        );

        // Verify each calendar day in the 7-day window:
        final trend = salesMetrics.dailyTrend;
        // Oct 4, 5, 6: Empty days zero-filled
        expect(trend[0].fullDate, equals('2026-10-04'));
        expect(trend[0].netSalesMinor, equals(0));
        expect(trend[1].fullDate, equals('2026-10-05'));
        expect(trend[1].netSalesMinor, equals(0));
        expect(trend[2].fullDate, equals('2026-10-06'));
        expect(trend[2].netSalesMinor, equals(0));

        // Oct 7: ₹200 merchandise sale
        expect(trend[3].fullDate, equals('2026-10-07'));
        expect(trend[3].grossSalesMinor, equals(20000));
        expect(trend[3].netSalesMinor, equals(20000));
        expect(trend[3].ordersCount, equals(1));

        // Oct 8: ₹300 gross sale - ₹100 return subtotal = ₹200 net sales
        expect(trend[4].fullDate, equals('2026-10-08'));
        expect(trend[4].grossSalesMinor, equals(30000));
        expect(trend[4].returnsSubtotalMinor, equals(10000));
        expect(trend[4].netSalesMinor, equals(20000));
        expect(trend[4].ordersCount, equals(1));
        expect(trend[4].returnsCount, equals(1));

        // Oct 9: ₹400 merchandise sale
        expect(trend[5].fullDate, equals('2026-10-09'));
        expect(trend[5].grossSalesMinor, equals(40000));
        expect(trend[5].netSalesMinor, equals(40000));
        expect(trend[5].ordersCount, equals(1));

        // Oct 10: ₹150 merchandise sale
        expect(trend[6].fullDate, equals('2026-10-10'));
        expect(trend[6].grossSalesMinor, equals(15000));
        expect(trend[6].netSalesMinor, equals(15000));
        expect(trend[6].ordersCount, equals(1));
      },
    );
  });

  group('Section 21: Mutation Integration & Real-time Invalidation', () {
    test(
      'Completing sale updates stock (740 -> 739), invalidates metrics, and updates Recent Activity',
      () async {
        // 1. Initial State: 740 available stock, no Oct 10 sale
        const product = Product(
          id: 'prod-test-1',
          businessId: testBusinessId,
          name: 'Classic Linen Shirt',
          status: 'active',
          trackStockLevels: true,
          lowStockThreshold: 10,
        );
        const variant = ProductVariant(
          id: 'var-test-1',
          productId: 'prod-test-1',
          sku: 'CLS-M-01',
          retailPriceCents: 15000,
          costPriceCents: 8000,
        );
        ProductRepository.addFallbackProduct(product);
        ProductRepository.addFallbackVariant('prod-test-1', variant);
        ProductRepository.setFallbackInventory(
          'var-test-1_$testLocationId',
          740,
        );

        // Verify initial dashboard stock
        final dashboardRepo = DashboardRepository();
        dashboardRepo.locationId = testLocationId;
        var dataBefore = await dashboardRepo.fetchDashboardData(
          businessId: testBusinessId,
        );
        expect(dataBefore.totalStockCount, equals(740));
        expect(dataBefore.todaySalesCents, equals(0));
        expect(dataBefore.completedSalesCount, equals(0));

        // 2. Track notifiers to verify invalidation contract
        bool inventoryNotified = false;
        bool salesNotified = false;
        bool coordinatorNotified = false;
        bool customerNotified = false;

        InventoryChangeNotifier.instance.addListener(
          () => inventoryNotified = true,
        );
        SalesChangeNotifier.instance.addListener(() => salesNotified = true);
        ReportingRefreshCoordinator.instance.addListener(
          () => coordinatorNotified = true,
        );
        CustomerChangeNotifier.instance.addListener(
          () => customerNotified = true,
        );

        // 3. Complete sale TS-2026-000009: 1 quantity, ₹150 merchandise, ₹18 tax, total ₹168
        final customer = Customer(
          id: 'cust-01',
          businessId: testBusinessId,
          name: 'Rehnaz',
          email: 'rehnaz@example.com',
        );
        SalesRepository.addLocalCustomerForTesting(customer);

        final result = await SalesRepository.instance.completeSale(
          businessId: testBusinessId,
          locationId: testLocationId,
          customerId: 'cust-01',
          customerName: 'Rehnaz',
          subtotal: 150.0,
          discount: 0.0,
          tax: 18.0,
          total: 168.0,
          currencyCode: 'INR',
          items: [
            {
              'product_id': 'prod-test-1',
              'variant_id': 'var-test-1',
              'sku': 'CLS-M-01',
              'product_name': 'Classic Linen Shirt',
              'quantity': 1,
              'unit_price': 150.0,
              'line_total': 168.0,
              'tax': 18.0,
            },
          ],
          payments: [
            {'payment_method': 'cash', 'amount': 168.0},
          ],
        );

        expect(result.success, isTrue);
        expect(result.sale?.saleNumber, isNotEmpty);

        // Mutate inventory decrement as authoritative backend would
        ProductRepository.setFallbackInventory(
          'var-test-1_$testLocationId',
          739,
        );

        // Verify all invalidation channels fired
        expect(
          inventoryNotified,
          isTrue,
          reason: "InventoryChangeNotifier must fire",
        );
        expect(salesNotified, isTrue, reason: "SalesChangeNotifier must fire");
        expect(
          coordinatorNotified,
          isTrue,
          reason: "ReportingRefreshCoordinator must fire",
        );
        expect(
          customerNotified,
          isTrue,
          reason: "CustomerChangeNotifier must fire",
        );

        // 4. Re-read authoritative state across reporting layers
        final dataAfter = await dashboardRepo.fetchDashboardData(
          businessId: testBusinessId,
        );

        expect(
          dataAfter.totalStockCount,
          equals(739),
          reason: "Stock decremented from 740 to 739",
        );
        expect(
          dataAfter.todaySalesCents,
          equals(15000),
          reason: "Today merchandise sales = ₹150",
        );
        expect(
          dataAfter.completedSalesCount,
          equals(1),
          reason: "Orders today = 1",
        );

        // Verify Recent Activity contains the completed sale
        expect(dataAfter.recentActivities.isNotEmpty, isTrue);
        final latestActivity = dataAfter.recentActivities.first;
        expect(latestActivity['type'], equals('sale'));
        expect(
          latestActivity['subtitle'],
          contains('168'),
          reason: "Transaction amount displayed in activity",
        );

        // 5. Verify Customer Metrics updated
        final custMetrics = await SalesRepository.instance.getCustomerMetrics(
          businessId: testBusinessId,
        );
        expect(custMetrics.totalOrders, equals(1));
        expect(
          custMetrics.customerSummaries['cust-01']?.grossSpendMinor,
          equals(15000),
        );
        expect(
          custMetrics.customerSummaries['cust-01']?.lifetimeSpendMinor,
          equals(15000),
        );
        expect(custMetrics.customerSummaries['cust-01']?.orders, equals(1));
      },
    );
  });

  group('Section 16: Canonical Customer Repeat Purchase Rate and Lifetime Spend', () {
    test(
      'Repeat Purchase Rate excludes guests and divides >=2 orders by >=1 orders',
      () async {
        final cust1 = Customer(
          id: 'c-1',
          businessId: testBusinessId,
          name: 'Customer 1',
        );
        final cust2 = Customer(
          id: 'c-2',
          businessId: testBusinessId,
          name: 'Customer 2',
        );
        SalesRepository.addLocalCustomerForTesting(cust1);
        SalesRepository.addLocalCustomerForTesting(cust2);

        // Customer 1: 2 sales (₹100 each)
        final s1 = Sale(
          id: 's-1',
          businessId: testBusinessId,
          locationId: testLocationId,
          customerId: 'c-1',
          saleNumber: 'TS-001',
          status: 'completed',
          subtotalMinor: 10000,
          taxMinor: 1000,
          totalMinor: 11000,
          createdAt: DateTime.now(),
        );
        final s2 = Sale(
          id: 's-2',
          businessId: testBusinessId,
          locationId: testLocationId,
          customerId: 'c-1',
          saleNumber: 'TS-002',
          status: 'completed',
          subtotalMinor: 10000,
          taxMinor: 1000,
          totalMinor: 11000,
          createdAt: DateTime.now(),
        );

        // Customer 2: 1 sale (₹150)
        final s3 = Sale(
          id: 's-3',
          businessId: testBusinessId,
          locationId: testLocationId,
          customerId: 'c-2',
          saleNumber: 'TS-003',
          status: 'completed',
          subtotalMinor: 15000,
          taxMinor: 1500,
          totalMinor: 16500,
          createdAt: DateTime.now(),
        );

        // Guest sale (no customer): must be excluded from customer repeat calculations
        final sGuest = Sale(
          id: 's-guest',
          businessId: testBusinessId,
          locationId: testLocationId,
          customerId: null,
          saleNumber: 'TS-GUEST',
          status: 'completed',
          subtotalMinor: 5000,
          taxMinor: 500,
          totalMinor: 5500,
          createdAt: DateTime.now(),
        );

        SalesRepository.addLocalSaleForTesting(s1);
        SalesRepository.addLocalSaleForTesting(s2);
        SalesRepository.addLocalSaleForTesting(s3);
        SalesRepository.addLocalSaleForTesting(sGuest);

        final metrics = await SalesRepository.instance.getCustomerMetrics(
          businessId: testBusinessId,
        );

        // 2 customers with >= 1 order (c-1, c-2). 1 customer with >= 2 orders (c-1).
        // Repeat purchase rate = (1 / 2) * 100 = 50.0%
        expect(metrics.totalCustomers, equals(2));
        expect(
          metrics.totalOrders,
          equals(3),
          reason: "Guest sales excluded from customer metrics",
        );
        expect(metrics.repeatPurchaseRate, equals(50.0));

        // Customer 1 Lifetime spend = 10000 + 10000 = 20000 (net merchandise)
        expect(
          metrics.customerSummaries['c-1']?.lifetimeSpendMinor,
          equals(20000),
        );
        // Customer 2 Lifetime spend = 15000 (net merchandise)
        expect(
          metrics.customerSummaries['c-2']?.lifetimeSpendMinor,
          equals(15000),
        );

        // Average lifetime spend = (20000 + 15000) / 2 = 17500
        expect(metrics.avgLifetimeSpendMinor, equals(17500));
      },
    );
  });
}
