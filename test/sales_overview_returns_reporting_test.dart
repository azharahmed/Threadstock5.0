import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';
import 'package:threadstock/features/sales/domain/models/sale_return.dart';
import 'package:threadstock/features/sales/domain/models/sales_overview_metrics.dart';
import 'package:threadstock/features/sales/presentation/pages/sales_page.dart';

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

  group('1. deriveSaleLifecycleStatus', () {
    test(
      'TS-2026-000001: ₹600 original, ₹300 refund -> Partially Returned',
      () {
        final item1 = SaleItem(
          id: 'item-1',
          saleId: 'sale-001',
          productId: 'p-1',
          variantId: 'v-1',
          skuSnapshot: 'SKU1',
          productNameSnapshot: 'Product 1',
          variantTitleSnapshot: 'White / S',
          quantity: 1,
          unitPriceMinor: 30000,
          discountMinor: 0,
          taxableAmountMinor: 30000,
          taxMinor: 0,
          lineTotalMinor: 30000,
          taxCategorySnapshot: 'standard',
        );
        final item2 = SaleItem(
          id: 'item-2',
          saleId: 'sale-001',
          productId: 'p-1',
          variantId: 'v-2',
          skuSnapshot: 'SKU2',
          productNameSnapshot: 'Product 1',
          variantTitleSnapshot: 'White / XS',
          quantity: 1,
          unitPriceMinor: 30000,
          discountMinor: 0,
          taxableAmountMinor: 30000,
          taxMinor: 0,
          lineTotalMinor: 30000,
          taxCategorySnapshot: 'standard',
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
          items: [item1, item2],
        );

        final completedReturns = [
          SaleReturn(
            id: 'ret-1',
            saleId: 'sale-001',
            number: 'RET-20261007-0001',
            saleNumber: 'TS-2026-000001',
            customer: 'Walk-in Customer',
            location: 'Main Location',
            createdAt: DateTime.parse('2026-10-07T18:53:00Z'),
            status: 'completed',
            reason: 'Return',
            currencyCode: 'INR',
            totalMinor: 30000,
            lines: [
              SaleReturnLine(
                saleItemId: 'item-1',
                quantity: 1,
                restockCondition: 'available',
                totalMinor: 30000,
                taxMinor: 0,
                originalItem: item1,
              ),
            ],
          ),
        ];

        final status = deriveSaleLifecycleStatusForSale(sale, completedReturns);
        expect(status, equals('Partially Returned'));
      },
    );

    test('TS-2026-000002: ₹336 original, no returns -> Completed', () {
      final item3 = SaleItem(
        id: 'item-3',
        saleId: 'sale-002',
        productId: 'p-1',
        variantId: 'v-1',
        skuSnapshot: 'SKU1',
        productNameSnapshot: 'Product 1',
        variantTitleSnapshot: 'White / S',
        quantity: 1,
        unitPriceMinor: 30000,
        discountMinor: 0,
        taxableAmountMinor: 30000,
        taxMinor: 3600,
        lineTotalMinor: 33600,
        taxCategorySnapshot: 'standard',
      );
      final sale = Sale(
        id: 'sale-002',
        businessId: testBusinessId,
        locationId: 'loc-1',
        saleNumber: 'TS-2026-000002',
        status: 'completed',
        subtotalMinor: 30000,
        taxMinor: 3600,
        totalMinor: 33600,
        items: [item3],
      );

      final status = deriveSaleLifecycleStatusForSale(sale, []);
      expect(status, equals('Completed'));
    });

    test('TS-2026-000003: ₹336 original, 1 qty returned -> Returned', () {
      final item4 = SaleItem(
        id: 'item-4',
        saleId: 'sale-003',
        productId: 'p-1',
        variantId: 'v-3',
        skuSnapshot: 'SKU3',
        productNameSnapshot: 'Product 1',
        variantTitleSnapshot: 'Black / XS',
        quantity: 1,
        unitPriceMinor: 30000,
        discountMinor: 0,
        taxableAmountMinor: 30000,
        taxMinor: 3600,
        lineTotalMinor: 33600,
        taxCategorySnapshot: 'standard',
      );
      final sale = Sale(
        id: 'sale-003',
        businessId: testBusinessId,
        locationId: 'loc-1',
        saleNumber: 'TS-2026-000003',
        status: 'completed',
        subtotalMinor: 30000,
        taxMinor: 3600,
        totalMinor: 33600,
        items: [item4],
      );

      final completedReturns = [
        SaleReturn(
          id: 'ret-2',
          saleId: 'sale-003',
          number: 'RET-20261008-0001',
          saleNumber: 'TS-2026-000003',
          customer: 'Walk-in Customer',
          location: 'Main Location',
          createdAt: DateTime.parse('2026-10-08T09:00:00Z'),
          status: 'completed',
          reason: 'Return',
          currencyCode: 'INR',
          totalMinor: 33600,
          lines: [
            SaleReturnLine(
              saleItemId: 'item-4',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 33600,
              taxMinor: 3600,
              originalItem: item4,
            ),
          ],
        ),
      ];

      final status = deriveSaleLifecycleStatusForSale(sale, completedReturns);
      expect(status, equals('Returned'));
    });
  });

  group('2. End-to-End Metrics Calculation with Local Business Timezone (Oct 8)', () {
    test(
      'Calculates exact financial metrics considering Oct 7 18:53 UTC as Oct 8 IST',
      () async {
        final repo = SalesRepository.instance;

        final item1 = SaleItem(
          id: 'item-1',
          saleId: 'sale-001',
          productId: 'p-1',
          variantId: 'v-1',
          skuSnapshot: 'SKU1',
          productNameSnapshot: 'Product 1',
          variantTitleSnapshot: 'White / S',
          quantity: 1,
          unitPriceMinor: 30000,
          discountMinor: 0,
          taxableAmountMinor: 30000,
          taxMinor: 0,
          lineTotalMinor: 30000,
          taxCategorySnapshot: 'standard',
        );
        final item2 = SaleItem(
          id: 'item-2',
          saleId: 'sale-001',
          productId: 'p-1',
          variantId: 'v-2',
          skuSnapshot: 'SKU2',
          productNameSnapshot: 'Product 1',
          variantTitleSnapshot: 'White / XS',
          quantity: 1,
          unitPriceMinor: 30000,
          discountMinor: 0,
          taxableAmountMinor: 30000,
          taxMinor: 0,
          lineTotalMinor: 30000,
          taxCategorySnapshot: 'standard',
        );
        final sale1 = Sale(
          id: 'sale-001',
          businessId: testBusinessId,
          locationId: 'loc-1',
          saleNumber: 'TS-2026-000001',
          status: 'completed',
          subtotalMinor: 60000,
          taxMinor: 0,
          totalMinor: 60000,
          completedAt: DateTime.parse('2026-10-07T13:00:00Z'),
          createdAt: DateTime.parse('2026-10-07T13:00:00Z'),
          items: [item1, item2],
        );

        final item3 = SaleItem(
          id: 'item-3',
          saleId: 'sale-002',
          productId: 'p-1',
          variantId: 'v-1',
          skuSnapshot: 'SKU1',
          productNameSnapshot: 'Product 1',
          variantTitleSnapshot: 'White / S',
          quantity: 1,
          unitPriceMinor: 30000,
          discountMinor: 0,
          taxableAmountMinor: 30000,
          taxMinor: 3600,
          lineTotalMinor: 33600,
          taxCategorySnapshot: 'standard',
        );
        final sale2 = Sale(
          id: 'sale-002',
          businessId: testBusinessId,
          locationId: 'loc-1',
          saleNumber: 'TS-2026-000002',
          status: 'completed',
          subtotalMinor: 30000,
          taxMinor: 3600,
          totalMinor: 33600,
          completedAt: DateTime.parse('2026-10-08T05:00:00Z'),
          createdAt: DateTime.parse('2026-10-08T05:00:00Z'),
          items: [item3],
        );

        final item4 = SaleItem(
          id: 'item-4',
          saleId: 'sale-003',
          productId: 'p-1',
          variantId: 'v-3',
          skuSnapshot: 'SKU3',
          productNameSnapshot: 'Product 1',
          variantTitleSnapshot: 'Black / XS',
          quantity: 1,
          unitPriceMinor: 30000,
          discountMinor: 0,
          taxableAmountMinor: 30000,
          taxMinor: 3600,
          lineTotalMinor: 33600,
          taxCategorySnapshot: 'standard',
        );
        final sale3 = Sale(
          id: 'sale-003',
          businessId: testBusinessId,
          locationId: 'loc-1',
          saleNumber: 'TS-2026-000003',
          status: 'completed',
          subtotalMinor: 30000,
          taxMinor: 3600,
          totalMinor: 33600,
          completedAt: DateTime.parse('2026-10-08T06:00:00Z'),
          createdAt: DateTime.parse('2026-10-08T06:00:00Z'),
          items: [item4],
        );

        // Return 1: Created 2026-10-07 18:53:00 UTC -> IST: 2026-10-08 00:23:00
        final return1 = SaleReturn(
          id: 'ret-1',
          saleId: 'sale-001',
          number: 'RET-20261007-0001',
          saleNumber: 'TS-2026-000001',
          customer: 'Walk-in Customer',
          location: 'Main Location',
          createdAt: DateTime.parse('2026-10-07T18:53:00Z'),
          status: 'completed',
          reason: 'Return',
          currencyCode: 'INR',
          totalMinor: 30000,
          lines: [
            SaleReturnLine(
              saleItemId: 'item-1',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 30000,
              taxMinor: 0,
              originalItem: item1,
            ),
          ],
        );

        // Return 2: Created 2026-10-08 08:00:00 UTC -> IST: 2026-10-08 13:30:00
        final return2 = SaleReturn(
          id: 'ret-2',
          saleId: 'sale-003',
          number: 'RET-20261008-0001',
          saleNumber: 'TS-2026-000003',
          customer: 'Walk-in Customer',
          location: 'Main Location',
          createdAt: DateTime.parse('2026-10-08T08:00:00Z'),
          status: 'completed',
          reason: 'Return',
          currencyCode: 'INR',
          totalMinor: 33600,
          lines: [
            SaleReturnLine(
              saleItemId: 'item-4',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 33600,
              taxMinor: 3600,
              originalItem: item4,
            ),
          ],
        );

        // Seed local storage
        SalesRepository.seedLocalSaleForTesting(sale1);
        SalesRepository.seedLocalSaleForTesting(sale2);
        SalesRepository.seedLocalSaleForTesting(sale3);
        SalesRepository.addLocalSaleReturnForTesting(return1);
        SalesRepository.addLocalSaleReturnForTesting(return2);

        // Query metrics targeting Oct 8, 2026 in IST (+05:30 regardless of runner OS TZ)
        final targetDate = DateTime.utc(2026, 10, 8, 6, 30, 0); // 12:00 IST
        final metrics = await repo.getSalesOverviewMetrics(
          businessId: testBusinessId,
          timezoneOffset: const Duration(hours: 5, minutes: 30),
          nowOverride: targetDate,
        );

        // Assertions matching live business reality
        expect(
          metrics.ordersCount,
          equals(2),
          reason: '2 orders completed on Oct 8: TS-2 and TS-3',
        );
        expect(
          metrics.returnsTodayCount,
          equals(2),
          reason: '2 returns on Oct 8 IST: RET-1 (00:23) and RET-2',
        );
        expect(
          metrics.refundTotalMinor,
          equals(63600),
          reason: '₹300 + ₹336 = ₹636',
        );
        expect(
          metrics.grossSalesMinor,
          equals(60000),
          reason: 'Gross merchandise: ₹300 + ₹300',
        );
        expect(
          metrics.returnsSubtotalMinor,
          equals(60000),
          reason: 'Returns subtotal: ₹300 + ₹300',
        );
        expect(
          metrics.netSalesMinor,
          equals(0),
          reason: 'Net merchandise: ₹600 - ₹600 = ₹0',
        );
        expect(
          metrics.grossChargedMinor,
          equals(67200),
          reason: 'Gross charged: ₹336 + ₹336',
        );
        expect(
          metrics.netCollectedMinor,
          equals(3600),
          reason: 'Net collected: ₹672 - ₹636 = ₹36',
        );
        expect(metrics.aovMinor, equals(33600), reason: 'AOV: ₹672 / 2 = ₹336');
      },
    );
  });

  group('3. SalesOverviewMetrics JSON Handling', () {
    test('Correctly parses RPC payload and fallback empty object', () {
      final jsonPayload = {
        'today': {
          'gross_sales_minor': 60000,
          'returns_subtotal_minor': 60000,
          'net_sales_minor': 0,
          'tax_minor': 7200,
          'refunded_tax_minor': 3600,
          'gross_charged_minor': 67200,
          'total_collected_minor': 67200,
          'refund_total_minor': 63600,
          'net_collected_minor': 3600,
          'orders_count': 2,
          'returns_today_count': 2,
          'aov_minor': 33600,
        },
        'daily_trend': [
          {
            'date': 'Oct 8',
            'full_date': '2026-10-08',
            'gross_sales_minor': 60000,
            'returns_subtotal_minor': 60000,
            'net_sales_minor': 0,
            'orders_count': 2,
            'refund_total_minor': 63600,
            'total_collected_minor': 67200,
          },
        ],
      };

      final parsed = SalesOverviewMetrics.fromJson(jsonPayload);
      expect(parsed.grossSalesMinor, 60000);
      expect(parsed.returnsSubtotalMinor, 60000);
      expect(parsed.netSalesMinor, 0);
      expect(parsed.refundTotalMinor, 63600);
      expect(parsed.netCollectedMinor, 3600);
      expect(parsed.ordersCount, 2);
      expect(parsed.returnsTodayCount, 2);
      expect(parsed.aovMinor, 33600);
      expect(parsed.dailyTrend.length, 1);
      expect(parsed.dailyTrend.first.fullDate, '2026-10-08');

      final empty = SalesOverviewMetrics.empty;
      expect(empty.ordersCount, 0);
      expect(empty.netSalesMinor, 0);
      expect(empty.returnsTodayCount, 0);
    });
  });

  group('4. UI Rendering in SalesPage', () {
    testWidgets('Renders KPI cards with derived status and table rows', (
      tester,
    ) async {
      final item1 = SaleItem(
        id: 'item-1',
        saleId: 'sale-001',
        productId: 'p-1',
        variantId: 'v-1',
        skuSnapshot: 'SKU1',
        productNameSnapshot: 'Product 1',
        variantTitleSnapshot: 'White / S',
        quantity: 1,
        unitPriceMinor: 30000,
        discountMinor: 0,
        taxableAmountMinor: 30000,
        taxMinor: 0,
        lineTotalMinor: 30000,
        taxCategorySnapshot: 'standard',
      );
      final item2 = SaleItem(
        id: 'item-2',
        saleId: 'sale-001',
        productId: 'p-1',
        variantId: 'v-2',
        skuSnapshot: 'SKU2',
        productNameSnapshot: 'Product 1',
        variantTitleSnapshot: 'White / XS',
        quantity: 1,
        unitPriceMinor: 30000,
        discountMinor: 0,
        taxableAmountMinor: 30000,
        taxMinor: 0,
        lineTotalMinor: 30000,
        taxCategorySnapshot: 'standard',
      );

      SalesRepository.seedLocalSaleForTesting(
        Sale(
          id: 'sale-001',
          businessId: testBusinessId,
          locationId: 'loc-1',
          saleNumber: 'TS-2026-000001',
          status: 'completed',
          subtotalMinor: 60000,
          taxMinor: 0,
          totalMinor: 60000,
          completedAt: DateTime.parse('2026-10-07T13:00:00Z'),
          createdAt: DateTime.parse('2026-10-07T13:00:00Z'),
          items: [item1, item2],
        ),
      );

      final item3 = SaleItem(
        id: 'item-3',
        saleId: 'sale-002',
        productId: 'p-1',
        variantId: 'v-1',
        skuSnapshot: 'SKU1',
        productNameSnapshot: 'Product 1',
        variantTitleSnapshot: 'White / S',
        quantity: 1,
        unitPriceMinor: 30000,
        discountMinor: 0,
        taxableAmountMinor: 30000,
        taxMinor: 3600,
        lineTotalMinor: 33600,
        taxCategorySnapshot: 'standard',
      );

      SalesRepository.seedLocalSaleForTesting(
        Sale(
          id: 'sale-002',
          businessId: testBusinessId,
          locationId: 'loc-1',
          saleNumber: 'TS-2026-000002',
          status: 'completed',
          subtotalMinor: 30000,
          taxMinor: 3600,
          totalMinor: 33600,
          completedAt: DateTime.parse('2026-10-08T05:00:00Z'),
          createdAt: DateTime.parse('2026-10-08T05:00:00Z'),
          items: [item3],
        ),
      );

      final item4 = SaleItem(
        id: 'item-4',
        saleId: 'sale-003',
        productId: 'p-1',
        variantId: 'v-3',
        skuSnapshot: 'SKU3',
        productNameSnapshot: 'Product 1',
        variantTitleSnapshot: 'Black / XS',
        quantity: 1,
        unitPriceMinor: 30000,
        discountMinor: 0,
        taxableAmountMinor: 30000,
        taxMinor: 3600,
        lineTotalMinor: 33600,
        taxCategorySnapshot: 'standard',
      );

      SalesRepository.seedLocalSaleForTesting(
        Sale(
          id: 'sale-003',
          businessId: testBusinessId,
          locationId: 'loc-1',
          saleNumber: 'TS-2026-000003',
          status: 'completed',
          subtotalMinor: 30000,
          taxMinor: 3600,
          totalMinor: 33600,
          completedAt: DateTime.parse('2026-10-08T06:00:00Z'),
          createdAt: DateTime.parse('2026-10-08T06:00:00Z'),
          items: [item4],
        ),
      );

      SalesRepository.addLocalSaleReturnForTesting(
        SaleReturn(
          id: 'ret-1',
          saleId: 'sale-001',
          number: 'RET-20261007-0001',
          saleNumber: 'TS-2026-000001',
          customer: 'Walk-in Customer',
          location: 'Main Location',
          createdAt: DateTime.parse('2026-10-07T18:53:00Z'),
          status: 'completed',
          reason: 'Return',
          currencyCode: 'INR',
          totalMinor: 30000,
          lines: [
            SaleReturnLine(
              saleItemId: 'item-1',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 30000,
              taxMinor: 0,
              originalItem: item1,
            ),
          ],
        ),
      );

      SalesRepository.addLocalSaleReturnForTesting(
        SaleReturn(
          id: 'ret-2',
          saleId: 'sale-003',
          number: 'RET-20261008-0001',
          saleNumber: 'TS-2026-000003',
          customer: 'Walk-in Customer',
          location: 'Main Location',
          createdAt: DateTime.parse('2026-10-08T08:00:00Z'),
          status: 'completed',
          reason: 'Return',
          currencyCode: 'INR',
          totalMinor: 33600,
          lines: [
            SaleReturnLine(
              saleItemId: 'item-4',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 33600,
              taxMinor: 3600,
              originalItem: item4,
            ),
          ],
        ),
      );

      await tester.binding.setSurfaceSize(const Size(1400, 900));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SalesPage(initialMode: SalesPageMode.overview)),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Verify KPI Labels and derived lifecycle status
      expect(find.text('NET SALES TODAY'), findsOneWidget);
      expect(find.text('RETURNS TODAY'), findsOneWidget);
      expect(find.text('ORDERS'), findsOneWidget);
      expect(find.text('AVERAGE ORDER VALUE'), findsOneWidget);

      // Verify derived statuses in the table
      expect(find.text('Partially Returned'), findsWidgets);
      expect(find.text('Returned'), findsWidgets);
      expect(find.text('Completed'), findsWidgets);
    });
  });
}
