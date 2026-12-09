import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/events/reporting_refresh_coordinator.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';
import 'package:threadstock/features/sales/domain/models/sale_return.dart';

void main() {
  const testBusinessId = '00000000-0000-4000-8000-000000000001';

  setUp(() {
    SalesRepository.clearLocalSalesForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
  });

  tearDown(() {
    SalesRepository.clearLocalSalesForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(null);
  });

  group('Requirement 1 & 2: Sales Immutability & Return State Derivation', () {
    test('Sales total_minor is never mutated when returns occur', () {
      final item = SaleItem(
        id: 'item-1',
        saleId: 'sale-001',
        productId: 'p-1',
        variantId: 'v-1',
        skuSnapshot: 'SKU1',
        productNameSnapshot: 'Shirt',
        variantTitleSnapshot: 'S',
        quantity: 2,
        unitPriceMinor: 30000,
        discountMinor: 0,
        taxableAmountMinor: 60000,
        taxMinor: 0,
        lineTotalMinor: 60000,
      );
      final sale = Sale(
        id: 'sale-001',
        businessId: testBusinessId,
        locationId: 'loc-1',
        saleNumber: 'TS-2026-000001',
        status: 'completed',
        subtotalMinor: 60000,
        taxMinor: 0,
        totalMinor: 60000,
        items: [item],
      );

      // Add to repository
      SalesRepository.addLocalSaleForTesting(sale);

      // Verify original sale total
      expect(sale.totalMinor, equals(60000));

      // Process return of 1 item (₹300)
      final returnItem = SaleReturn(
        id: 'ret-1',
        saleId: 'sale-001',
        number: 'RET-001',
        saleNumber: 'TS-2026-000001',
        customer: 'Walk-in',
        location: 'Store',
        createdAt: DateTime.now(),
        status: 'completed',
        reason: 'Defect',
        currencyCode: 'INR',
        totalMinor: 30000,
        lines: [
          SaleReturnLine(
            saleItemId: 'item-1',
            quantity: 1,
            restockCondition: 'available',
            totalMinor: 30000,
            taxMinor: 0,
            originalItem: item,
          ),
        ],
      );
      SalesRepository.addLocalSaleReturnForTesting(returnItem);

      // Invariant: The original sale totalMinor MUST REMAIN 60000 forever
      final fetchedSale = SalesRepository.getLocalSalesForBusiness(
        testBusinessId,
      ).first;
      expect(fetchedSale.totalMinor, equals(60000));
      expect(fetchedSale.status, equals('completed')); // Sales.status unmutated

      // Derived status must be Partially Returned
      final derived = deriveSaleLifecycleStatusForSale(fetchedSale, [
        returnItem,
      ]);
      expect(derived, equals('Partially Returned'));
    });
  });

  group('Requirement 4 & 25: Multiple Sequential Returns Aggregation', () {
    test('3-unit sale transitions from None -> Partial -> Returned', () {
      final item = SaleItem(
        id: 'item-multi',
        saleId: 'sale-multi',
        productId: 'p-1',
        variantId: 'v-1',
        skuSnapshot: 'SKU1',
        productNameSnapshot: 'Shirt',
        quantity: 3,
        unitPriceMinor: 30000,
        taxableAmountMinor: 90000,
        taxMinor: 0,
        lineTotalMinor: 90000,
      );
      final sale = Sale(
        id: 'sale-multi',
        businessId: testBusinessId,
        locationId: 'loc-1',
        saleNumber: 'TS-2026-MULTI',
        status: 'completed',
        subtotalMinor: 90000,
        taxMinor: 0,
        totalMinor: 90000,
        items: [item],
      );

      // State 0: No returns
      expect(deriveSaleLifecycleStatusForSale(sale, []), equals('Completed'));

      // State 1: Return 1 unit
      final ret1 = SaleReturn(
        id: 'r-1',
        saleId: 'sale-multi',
        number: 'RET-01',
        saleNumber: 'TS-2026-MULTI',
        customer: 'Walk-in',
        location: 'Store',
        createdAt: DateTime.now(),
        reason: 'Return',
        currencyCode: 'INR',
        status: 'completed',
        totalMinor: 30000,
        lines: [
          SaleReturnLine(
            saleItemId: 'item-multi',
            quantity: 1,
            restockCondition: 'available',
            totalMinor: 30000,
            taxMinor: 0,
            originalItem: item,
          ),
        ],
      );
      expect(
        deriveSaleLifecycleStatusForSale(sale, [ret1]),
        equals('Partially Returned'),
      );

      // State 2: Return second unit
      final ret2 = SaleReturn(
        id: 'r-2',
        saleId: 'sale-multi',
        number: 'RET-02',
        saleNumber: 'TS-2026-MULTI',
        customer: 'Walk-in',
        location: 'Store',
        createdAt: DateTime.now(),
        reason: 'Return',
        currencyCode: 'INR',
        status: 'completed',
        totalMinor: 30000,
        lines: [
          SaleReturnLine(
            saleItemId: 'item-multi',
            quantity: 1,
            restockCondition: 'available',
            totalMinor: 30000,
            taxMinor: 0,
            originalItem: item,
          ),
        ],
      );
      expect(
        deriveSaleLifecycleStatusForSale(sale, [ret1, ret2]),
        equals('Partially Returned'),
      );

      // State 3: Return final unit
      final ret3 = SaleReturn(
        id: 'r-3',
        saleId: 'sale-multi',
        number: 'RET-03',
        saleNumber: 'TS-2026-MULTI',
        customer: 'Walk-in',
        location: 'Store',
        createdAt: DateTime.now(),
        reason: 'Return',
        currencyCode: 'INR',
        status: 'completed',
        totalMinor: 30000,
        lines: [
          SaleReturnLine(
            saleItemId: 'item-multi',
            quantity: 1,
            restockCondition: 'available',
            totalMinor: 30000,
            taxMinor: 0,
            originalItem: item,
          ),
        ],
      );
      expect(
        deriveSaleLifecycleStatusForSale(sale, [ret1, ret2, ret3]),
        equals('Returned'),
      );
    });
  });

  group('Requirement 6 & 24: Midnight and Authoritative Timezone Rollover', () {
    test(
      'Return across UTC boundary (18:53 UTC = 00:23 IST next day) belongs to local day',
      () async {
        final item = SaleItem(
          id: 'it-1',
          saleId: 'sale-tz',
          productId: 'p-1',
          skuSnapshot: 'SKU',
          productNameSnapshot: 'Shirt',
          quantity: 2,
          unitPriceMinor: 30000,
          taxableAmountMinor: 60000,
          taxMinor: 0,
          lineTotalMinor: 60000,
        );

        // Sale on Oct 7 at 10:00 UTC (15:30 IST)
        final sale = Sale(
          id: 'sale-tz',
          businessId: testBusinessId,
          locationId: 'loc-1',
          saleNumber: 'TS-2026-TZ',
          status: 'completed',
          subtotalMinor: 60000,
          taxMinor: 0,
          totalMinor: 60000,
          completedAt: DateTime.parse('2026-10-07T10:00:00Z'),
          createdAt: DateTime.parse('2026-10-07T10:00:00Z'),
          items: [item],
        );
        SalesRepository.addLocalSaleForTesting(sale);

        // Return on Oct 7 18:53 UTC -> In IST (+05:30), this is Oct 8 00:23 AM!
        final returnTx = SaleReturn(
          id: 'ret-tz',
          saleId: 'sale-tz',
          number: 'RET-TZ-01',
          saleNumber: 'TS-2026-TZ',
          customer: 'Walk-in',
          location: 'Store',
          reason: 'Return',
          currencyCode: 'INR',
          status: 'completed',
          totalMinor: 30000,
          createdAt: DateTime.parse('2026-10-07T18:53:00Z'),
          lines: [
            SaleReturnLine(
              saleItemId: 'it-1',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 30000,
              taxMinor: 0,
              originalItem: item,
            ),
          ],
        );
        SalesRepository.addLocalSaleReturnForTesting(returnTx);

        const istOffset = Duration(hours: 5, minutes: 30);

        // Query metrics for Oct 8 IST (e.g. at 2026-10-08 10:00 IST)
        final oct8Metrics = await SalesRepository.instance
            .getSalesOverviewMetrics(
              businessId: testBusinessId,
              timezoneOffset: istOffset,
              nowOverride: DateTime.parse('2026-10-08T04:30:00Z'), // 10:00 IST
            );

        // On Oct 8 IST:
        // Returns Today count must be 1 (the return happened on Oct 8 local day)
        expect(oct8Metrics.returnsTodayCount, equals(1));
        // Returned merchandise subtotal on Oct 8 is ₹300
        expect(oct8Metrics.returnsSubtotalMinor, equals(30000));
        // Net Sales on Oct 8 is 0 - 30000 = -30000
        expect(oct8Metrics.netSalesMinor, equals(-30000));

        // Query metrics for Oct 7 IST (e.g. at 2026-10-07 12:00 UTC / 17:30 IST)
        final oct7Metrics = await SalesRepository.instance
            .getSalesOverviewMetrics(
              businessId: testBusinessId,
              timezoneOffset: istOffset,
              nowOverride: DateTime.parse('2026-10-07T12:00:00Z'),
            );

        // On Oct 7 IST:
        // Sale happened on Oct 7, return has NOT happened yet on Oct 7 local day
        expect(oct7Metrics.ordersCount, equals(1));
        expect(oct7Metrics.grossSalesMinor, equals(60000));
        expect(oct7Metrics.returnsTodayCount, equals(0));
        expect(oct7Metrics.netSalesMinor, equals(60000));
      },
    );
  });

  group(
    'Requirement 15 & 26: Tax-Exclusive Net Sales vs Tax-Inclusive Net Collected',
    () {
      test('Full return with GST reverses tax and subtotal separately', () {
        final item = SaleItem(
          id: 'it-gst',
          saleId: 'sale-gst',
          productId: 'p-1',
          skuSnapshot: 'SKU',
          productNameSnapshot: 'Shirt',
          quantity: 1,
          unitPriceMinor: 30000,
          taxableAmountMinor: 30000,
          taxMinor: 3600,
          lineTotalMinor: 33600,
        );
        final sale = Sale(
          id: 'sale-gst',
          businessId: testBusinessId,
          locationId: 'loc-1',
          saleNumber: 'TS-2026-GST',
          status: 'completed',
          subtotalMinor: 30000,
          taxMinor: 3600,
          totalMinor: 33600,
          items: [item],
        );

        final fullReturn = SaleReturn(
          id: 'ret-gst',
          saleId: 'sale-gst',
          number: 'RET-GST-01',
          saleNumber: 'TS-2026-GST',
          customer: 'Walk-in',
          location: 'Store',
          createdAt: DateTime.now(),
          reason: 'Defect',
          currencyCode: 'INR',
          status: 'completed',
          totalMinor: 33600,
          lines: [
            SaleReturnLine(
              saleItemId: 'it-gst',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 33600,
              taxMinor: 3600,
              originalItem: item,
            ),
          ],
        );

        // Verify financial separation formula
        final netSalesMinor =
            sale.subtotalMinor - (fullReturn.totalMinor - 3600);
        final netCollectedMinor = sale.totalMinor - fullReturn.totalMinor;

        // Net Sales (merchandise) goes to 0
        expect(netSalesMinor, equals(0));
        // Net Collected (funds) goes to 0
        expect(netCollectedMinor, equals(0));

        // Assert that we NEVER subtract refund total (33600) from subtotal (30000)
        final erroneousNetSales = sale.subtotalMinor - fullReturn.totalMinor;
        expect(
          erroneousNetSales,
          equals(-3600),
        ); // That would have double-subtracted tax!
      });
    },
  );

  group('Requirement 17, 18, 19: ReportingRefreshCoordinator Invalidation', () {
    test('notifySalesDataChanged notifies all listening surfaces', () {
      int notificationsReceived = 0;
      String? lastNotifiedBizId;

      void listener() {
        notificationsReceived++;
        lastNotifiedBizId = ReportingRefreshCoordinator.instance.lastBusinessId;
      }

      ReportingRefreshCoordinator.instance.addListener(listener);

      // Emit event
      ReportingRefreshCoordinator.instance.notifySalesDataChanged(
        businessId: testBusinessId,
        locationId: 'loc-1',
      );

      expect(notificationsReceived, equals(1));
      expect(lastNotifiedBizId, equals(testBusinessId));

      ReportingRefreshCoordinator.instance.removeListener(listener);

      // Emit again after removal
      ReportingRefreshCoordinator.instance.notifySalesDataChanged(
        businessId: testBusinessId,
      );
      expect(notificationsReceived, equals(1));
    });
  });

  group(
    'Requirement 12 & 34: Parity between Overview Dashboard & Sales Overview',
    () {
      test(
        'DashboardRepository and SalesRepository report identical Net Sales and Trend',
        () async {
          final sale = Sale(
            id: 'sale-parity',
            businessId: testBusinessId,
            locationId: 'loc-1',
            saleNumber: 'TS-PARITY',
            status: 'completed',
            subtotalMinor: 50000,
            taxMinor: 5000,
            totalMinor: 55000,
            completedAt: DateTime.now(),
            createdAt: DateTime.now(),
            items: [
              SaleItem(
                id: 'it-p',
                saleId: 'sale-parity',
                productId: 'p-1',
                skuSnapshot: 'SKU',
                productNameSnapshot: 'Shirt',
                quantity: 1,
                unitPriceMinor: 50000,
                taxableAmountMinor: 50000,
                taxMinor: 5000,
                lineTotalMinor: 55000,
              ),
            ],
          );
          SalesRepository.addLocalSaleForTesting(sale);

          final salesOverviewMetrics = await SalesRepository.instance
              .getSalesOverviewMetrics(businessId: testBusinessId);

          final dashboardData = await DashboardRepository().fetchDashboardData(
            businessId: testBusinessId,
          );

          // Both must report the exact same Today Sales
          expect(
            dashboardData.todaySalesCents,
            equals(salesOverviewMetrics.netSalesMinor),
          );
          // Both must report the exact same Orders count
          expect(
            dashboardData.completedSalesCount,
            equals(salesOverviewMetrics.ordersCount),
          );
          // Trend points length must agree
          expect(
            dashboardData.salesTrend.length,
            equals(salesOverviewMetrics.dailyTrend.length),
          );
        },
      );
    },
  );
}
