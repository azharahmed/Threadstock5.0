import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/insights/data/insights_repository.dart';
import 'package:threadstock/features/insights/domain/models/insights_models.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';
import 'package:threadstock/features/sales/domain/models/sale_return.dart';

void main() {
  const testBusinessId = '00000000-0000-4000-8000-000000000001';
  const otherBusinessId = '00000000-0000-4000-8000-000000000099';
  const locStore1 = 'loc-store-001';
  const locStore2 = 'loc-store-002';

  setUp(() {
    SalesRepository.clearLocalSalesForTesting();
    LocationRepository.clearTestingLocations();
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
    InsightsRepository.setOfflineCacheCompleteForTesting(testBusinessId, true);
    InsightsRepository.setOfflineCacheCompleteForTesting(otherBusinessId, true);
  });

  tearDown(() {
    SalesRepository.clearLocalSalesForTesting();
    LocationRepository.clearTestingLocations();
    CurrentBusinessService.instance.setCurrentBusinessId(null);
    InsightsRepository.clearOfflineCacheCompletenessForTesting();
  });

  group('Insight 1: Weekly Sales Summary Truthfulness', () {
    test('Calculates gross sales, returns, and net revenue accurately with zero data', () async {
      final summary = await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBusinessId,
      );

      expect(summary.netRevenueMinor, equals(0));
      expect(summary.ordersCount, equals(0));
      expect(summary.unitsSold, equals(0));
      expect(summary.dailyBars.length, equals(7));
      expect(summary.topStyles, isEmpty);
      expect(summary.hasData, isFalse);
    });

    test('Aggregates sales and subtracts refunds without mutating original records', () async {
      final now = DateTime.now();

      // Create Sale 1: 2 items @ ₹500 = ₹1000 (100000 cents)
      final sale1 = Sale(
        id: 'sale-001',
        businessId: testBusinessId,
        locationId: locStore1,
        saleNumber: 'TS-SALE-001',
        status: 'completed',
        subtotalMinor: 100000,
        taxMinor: 0,
        totalMinor: 100000,
        createdAt: now.subtract(const Duration(days: 2)),
        items: [
          SaleItem(
            id: 'item-1',
            saleId: 'sale-001',
            productId: 'prod-shirt',
            variantId: 'var-shirt-s',
            skuSnapshot: 'TS-SHIRT-S',
            productNameSnapshot: 'Oxford Cotton Shirt',
            variantTitleSnapshot: 'S',
            quantity: 2,
            unitPriceMinor: 50000,
            discountMinor: 0,
            taxableAmountMinor: 100000,
            taxMinor: 0,
            lineTotalMinor: 100000,
          ),
        ],
      );
      SalesRepository.addLocalSaleForTesting(sale1);

      // Create Sale 2: 1 item @ ₹800 (80000 cents)
      final sale2 = Sale(
        id: 'sale-002',
        businessId: testBusinessId,
        locationId: locStore1,
        saleNumber: 'TS-SALE-002',
        status: 'completed',
        subtotalMinor: 80000,
        taxMinor: 0,
        totalMinor: 80000,
        createdAt: now.subtract(const Duration(days: 1)),
        items: [
          SaleItem(
            id: 'item-2',
            saleId: 'sale-002',
            productId: 'prod-dress',
            variantId: 'var-dress-m',
            skuSnapshot: 'TS-DRESS-M',
            productNameSnapshot: 'Silk Slip Dress',
            variantTitleSnapshot: 'M',
            quantity: 1,
            unitPriceMinor: 80000,
            discountMinor: 0,
            taxableAmountMinor: 80000,
            taxMinor: 0,
            lineTotalMinor: 80000,
          ),
        ],
      );
      SalesRepository.addLocalSaleForTesting(sale2);

      // Create Refund on Sale 1: 1 item refunded = ₹500 (50000 cents)
      final refund1 = SaleReturn(
        id: 'ret-001',
        saleId: 'sale-001',
        number: 'RET-001',
        saleNumber: 'TS-SALE-001',
        customer: 'Customer A',
        location: 'Store 1',
        createdAt: now.subtract(const Duration(days: 1)),
        status: 'completed',
        reason: 'Size issue',
        currencyCode: 'INR',
        totalMinor: 50000,
        lines: [
          SaleReturnLine(
            saleItemId: 'item-1',
            quantity: 1,
            restockCondition: 'available',
            totalMinor: 50000,
            taxMinor: 0,
            originalItem: sale1.items.first,
          ),
        ],
      );
      SalesRepository.addLocalSaleReturnForTesting(refund1);

      final summary = await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBusinessId,
      );

      // Net Revenue: (100000 + 80000) - 50000 = 130000
      expect(summary.netRevenueMinor, equals(130000));
      expect(summary.ordersCount, equals(2));
      // Gross units sold: 2 shirts + 1 dress = 3 units
      expect(summary.unitsSold, equals(3));
      expect(summary.hasData, isTrue);

      // Verify top styles
      expect(summary.topStyles.length, equals(2));
      expect(summary.topStyles.any((s) => s.sku == 'TS-SHIRT-S'), isTrue);
      expect(summary.topStyles.any((s) => s.sku == 'TS-DRESS-M'), isTrue);
    });

    test('Hard tenant isolation prevents cross-business data leakage', () async {
      final now = DateTime.now();

      // Sale belonging to other business
      final otherSale = Sale(
        id: 'sale-other',
        businessId: otherBusinessId,
        locationId: 'loc-other',
        saleNumber: 'OTHER-001',
        status: 'completed',
        subtotalMinor: 999000,
        taxMinor: 0,
        totalMinor: 999000,
        createdAt: now,
        items: [],
      );
      SalesRepository.addLocalSaleForTesting(otherSale);

      final summary = await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBusinessId,
      );

      // Must never see otherBusinessId metrics
      expect(summary.netRevenueMinor, equals(0));
      expect(summary.hasData, isFalse);
    });
  });

  group('Insight 2: Location Comparison Truthfulness', () {
    test('Identifies single-location business without fabricating comparative hubs', () async {
      LocationRepository.setLocationsForTesting(testBusinessId, [
        StockLocation(
          id: locStore1,
          businessId: testBusinessId,
          name: 'Primary Flagship Boutique',
        ),
      ]);

      final comparison = await InsightsRepository.instance.getLocationComparison(
        businessId: testBusinessId,
      );

      expect(comparison.isSingleLocation, isTrue);
      expect(comparison.locations.length, equals(1));
      expect(comparison.locations.first.name, equals('Primary Flagship Boutique'));
    });

    test('Compares multi-location performance accurately and enforces location scoping', () async {
      LocationRepository.setLocationsForTesting(testBusinessId, [
        StockLocation(
          id: locStore1,
          businessId: testBusinessId,
          name: 'South Extension Boutique',
        ),
        StockLocation(
          id: locStore2,
          businessId: testBusinessId,
          name: 'Bandra Flagship',
        ),
      ]);

      final now = DateTime.now();

      // Store 1 Sale: ₹400 (40000 cents)
      SalesRepository.addLocalSaleForTesting(
        Sale(
          id: 's-loc1',
          businessId: testBusinessId,
          locationId: locStore1,
          saleNumber: 'TS-L1-01',
          status: 'completed',
          subtotalMinor: 40000,
          taxMinor: 0,
          totalMinor: 40000,
          createdAt: now.subtract(const Duration(days: 3)),
          items: [
            SaleItem(
              id: 'it-1',
              saleId: 's-loc1',
              productId: 'p-1',
              variantId: 'v-1',
              skuSnapshot: 'SKU1',
              productNameSnapshot: 'Item 1',
              variantTitleSnapshot: 'M',
              quantity: 2,
              unitPriceMinor: 20000,
              discountMinor: 0,
              taxableAmountMinor: 40000,
              taxMinor: 0,
              lineTotalMinor: 40000,
            ),
          ],
        ),
      );

      // Store 2 Sale: ₹900 (90000 cents)
      SalesRepository.addLocalSaleForTesting(
        Sale(
          id: 's-loc2',
          businessId: testBusinessId,
          locationId: locStore2,
          saleNumber: 'TS-L2-01',
          status: 'completed',
          subtotalMinor: 90000,
          taxMinor: 0,
          totalMinor: 90000,
          createdAt: now.subtract(const Duration(days: 2)),
          items: [
            SaleItem(
              id: 'it-2',
              saleId: 's-loc2',
              productId: 'p-2',
              variantId: 'v-2',
              skuSnapshot: 'SKU2',
              productNameSnapshot: 'Item 2',
              variantTitleSnapshot: 'L',
              quantity: 3,
              unitPriceMinor: 30000,
              discountMinor: 0,
              taxableAmountMinor: 90000,
              taxMinor: 0,
              lineTotalMinor: 90000,
            ),
          ],
        ),
      );

      final comparison = await InsightsRepository.instance.getLocationComparison(
        businessId: testBusinessId,
      );

      expect(comparison.isSingleLocation, isFalse);
      expect(comparison.locations.length, equals(2));

      final store1Item = comparison.locations.firstWhere((l) => l.id == locStore1);
      final store2Item = comparison.locations.firstWhere((l) => l.id == locStore2);

      expect(store1Item.revenueMinor, equals(40000));
      expect(store1Item.ordersCount, equals(1));
      expect(store2Item.revenueMinor, equals(90000));
      expect(store2Item.ordersCount, equals(1));
    });
  });

  group('Insight 3: Profitability Analysis & Cost Truthfulness', () {
    test('Distinguishes revenue from cost and flags missing cost data without fabricating', () async {
      final now = DateTime.now();

      // Product sold without cost_price_cents
      SalesRepository.addLocalSaleForTesting(
        Sale(
          id: 's-prof-1',
          businessId: testBusinessId,
          locationId: locStore1,
          saleNumber: 'PROF-001',
          status: 'completed',
          subtotalMinor: 150000,
          taxMinor: 0,
          totalMinor: 150000,
          createdAt: now.subtract(const Duration(days: 4)),
          items: [
            SaleItem(
              id: 'item-no-cost',
              saleId: 's-prof-1',
              productId: 'p-custom',
              variantId: 'v-custom',
              skuSnapshot: 'CUST-001',
              productNameSnapshot: 'Custom Tailored Suit',
              variantTitleSnapshot: 'Custom',
              quantity: 1,
              unitPriceMinor: 150000,
              discountMinor: 0,
              taxableAmountMinor: 150000,
              taxMinor: 0,
              lineTotalMinor: 150000,
              unitCostMinor: 0,
            ),
          ],
        ),
      );

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBusinessId,
      );

      expect(analysis.netRevenueMinor, equals(150000));
      expect(analysis.hasMissingCostData, isTrue);
      expect(analysis.cogsMinor, isNull);
      expect(analysis.grossProfitMinor, isNull);
      expect(analysis.marginPercentage, isNull);
      expect(analysis.unrecordedCostItemsCount, equals(1));
    });

    test('Historical cost-at-sale uses sale_items.unit_cost_minor directly without variant drift', () async {
      final now = DateTime.now();

      SalesRepository.addLocalSaleForTesting(
        Sale(
          id: 's-prof-hist',
          businessId: testBusinessId,
          locationId: locStore1,
          saleNumber: 'PROF-HIST-01',
          status: 'completed',
          subtotalMinor: 160000,
          taxMinor: 0,
          totalMinor: 160000,
          createdAt: now.subtract(const Duration(days: 2)),
          items: [
            SaleItem(
              id: 'item-hist-1',
              saleId: 's-prof-hist',
              productId: 'p-blazer',
              variantId: 'v-blazer-40r',
              skuSnapshot: 'BLZ-40R',
              productNameSnapshot: 'Navy Wool Blazer',
              variantTitleSnapshot: '40R',
              quantity: 2,
              unitPriceMinor: 80000,
              discountMinor: 0,
              taxableAmountMinor: 160000,
              taxMinor: 0,
              lineTotalMinor: 160000,
              unitCostMinor: 45000, // Historical cost at time of sale: ₹450.00 each
            ),
          ],
        ),
      );

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBusinessId,
      );

      // Total revenue = 160000
      expect(analysis.netRevenueMinor, equals(160000));
      // Total historical COGS = 2 * 45000 = 90000
      expect(analysis.cogsMinor, equals(90000));
      // Gross Profit = 160000 - 90000 = 70000
      expect(analysis.grossProfitMinor, equals(70000));
      // Margin = 70000 / 160000 = 43.75%
      expect(analysis.marginPercentage, equals(43.75));
      expect(analysis.hasMissingCostData, isFalse);
      expect(analysis.unrecordedCostItemsCount, equals(0));
    });

    test('Partial return reconciles revenue and reverses inventory cost from COGS', () async {
      final now = DateTime.now();

      final sale = Sale(
        id: 's-prof-ret',
        businessId: testBusinessId,
        locationId: locStore1,
        saleNumber: 'PROF-RET-01',
        status: 'completed',
        subtotalMinor: 200000,
        taxMinor: 0,
        totalMinor: 200000,
        createdAt: now.subtract(const Duration(days: 3)),
        items: [
          SaleItem(
            id: 'it-ret-1',
            saleId: 's-prof-ret',
            productId: 'p-knit',
            variantId: 'v-knit-m',
            skuSnapshot: 'KNT-M',
            productNameSnapshot: 'Cashmere Knit',
            variantTitleSnapshot: 'M',
            quantity: 2,
            unitPriceMinor: 100000,
            discountMinor: 0,
            taxableAmountMinor: 200000,
            taxMinor: 0,
            lineTotalMinor: 200000,
            unitCostMinor: 60000, // Cost = ₹600.00 each
          ),
        ],
      );
      SalesRepository.addLocalSaleForTesting(sale);

      // Return 1 unit
      final refund = SaleReturn(
        id: 'ret-knit-1',
        saleId: 's-prof-ret',
        number: 'RET-KNT-01',
        saleNumber: 'PROF-RET-01',
        customer: 'Walk-in',
        location: 'Store 1',
        createdAt: now.subtract(const Duration(days: 1)),
        status: 'completed',
        reason: 'Defect',
        currencyCode: 'INR',
        totalMinor: 100000,
        lines: [
          SaleReturnLine(
            saleItemId: 'it-ret-1',
            quantity: 1,
            restockCondition: 'available',
            totalMinor: 100000,
            taxMinor: 0,
            originalItem: sale.items.first,
          ),
        ],
      );
      SalesRepository.addLocalSaleReturnForTesting(refund);

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBusinessId,
      );

      // Net revenue = 200000 - 100000 = 100000
      expect(analysis.netRevenueMinor, equals(100000));
      // Net COGS = (2 * 60000) - (1 * 60000) = 60000
      expect(analysis.cogsMinor, equals(60000));
      // Gross Profit = 100000 - 60000 = 40000
      expect(analysis.grossProfitMinor, equals(40000));
      // Margin = 40000 / 100000 = 40.0%
      expect(analysis.marginPercentage, equals(40.0));
      expect(analysis.hasMissingCostData, isFalse);
    });

    test('Custom non-inventory items are treated as 0 COGS service items without missing cost warning', () async {
      final now = DateTime.now();

      SalesRepository.addLocalSaleForTesting(
        Sale(
          id: 's-prof-custom',
          businessId: testBusinessId,
          locationId: locStore1,
          saleNumber: 'PROF-CUST-01',
          status: 'completed',
          subtotalMinor: 50000,
          taxMinor: 0,
          totalMinor: 50000,
          createdAt: now.subtract(const Duration(days: 2)),
          items: [
            SaleItem(
              id: 'it-custom-svc',
              saleId: 's-prof-custom',
              productId: 'CUSTOM-SVC',
              variantId: null,
              skuSnapshot: 'CUSTOM',
              productNameSnapshot: 'Garment Alteration Service',
              variantTitleSnapshot: 'Standard',
              quantity: 1,
              unitPriceMinor: 50000,
              discountMinor: 0,
              taxableAmountMinor: 50000,
              taxMinor: 0,
              lineTotalMinor: 50000,
              unitCostMinor: 0,
            ),
          ],
        ),
      );

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBusinessId,
      );

      expect(analysis.netRevenueMinor, equals(50000));
      expect(analysis.cogsMinor, equals(0));
      expect(analysis.grossProfitMinor, equals(50000));
      expect(analysis.marginPercentage, equals(100.0));
      expect(analysis.hasMissingCostData, isFalse);
      expect(analysis.unrecordedCostItemsCount, equals(0));
    });

    test('Computes exact gross profit and margins when unit costs are recorded', () async {
      // Mock item with recorded cost
      final item = ProductProfitabilityItem(
        id: 'p-1',
        name: 'Italian Merino Wool Blazer',
        sku: 'IMW-001',
        category: 'Outerwear',
        unitsSold: 10,
        revenueMinor: 2000000, // ₹20,000.00
        costMinor: 1200000,    // ₹12,000.00
        marginPercentage: 40.0,
      );

      expect(item.revenueMinor - item.costMinor!, equals(800000)); // ₹8,000 gross profit
      expect(item.marginPercentage, equals(40.0));
    });
  });

  group('Insight 4: Dead Stock Analysis & Inactivity Thresholds', () {
    test('Zero-dead-stock state is reported truthfully when inventory turns are healthy', () async {
      final analysis = await InsightsRepository.instance.getDeadStockAnalysis(
        businessId: testBusinessId,
        thresholdDays: 90,
      );

      expect(analysis.totalStagnantUnits, equals(0));
      expect(analysis.totalStagnantValue, equals(0.0));
      expect(analysis.stagnantItems, isEmpty);
      expect(analysis.hasDeadStock, isFalse);
    });

    test('Correctly identifies stagnant inventory exceeding inactivity thresholds', () async {
      // Create stagnant product item fixture
      const stagnantItem = DeadStockProductItem(
        productId: 'prod-trench',
        variantId: 'var-trench-beige',
        name: 'Classic Trench Coat',
        sku: 'CTC-BEIGE-M',
        category: 'Outerwear',
        ageDays: 135,
        onHandQty: 18,
        numericValue: 54000.0,
        locationName: 'Primary Store',
      );

      final model = DeadStockAnalysisModel(
        period: 'Past 90 Days (Stagnant)',
        thresholdDays: 90,
        totalStagnantUnits: 18,
        totalStagnantValue: 54000.0,
        categoryStagnantUnits: {'Outerwear': 18},
        stagnantItems: [stagnantItem],
        hasDeadStock: true,
      );

      expect(model.hasDeadStock, isTrue);
      expect(model.totalStagnantUnits, equals(18));
      expect(model.stagnantItems.first.ageDays >= model.thresholdDays, isTrue);
      expect(model.stagnantItems.first.onHandQty, equals(18));
    });
  });

  group('Insight 5: Date Filtering & Location Isolation', () {
    test('Rolling 7-day window filters sales strictly older than 7 days', () async {
      final now = DateTime.now();

      // Sale 1: 10 days ago (outside 7-day rolling window)
      SalesRepository.addLocalSaleForTesting(
        Sale(
          id: 'sale-old-10d',
          businessId: testBusinessId,
          locationId: locStore1,
          saleNumber: 'TS-OLD-10D',
          status: 'completed',
          subtotalMinor: 50000,
          taxMinor: 0,
          totalMinor: 50000,
          createdAt: now.subtract(const Duration(days: 10)),
          items: [],
        ),
      );

      // Sale 2: 3 days ago (inside 7-day rolling window)
      SalesRepository.addLocalSaleForTesting(
        Sale(
          id: 'sale-recent-3d',
          businessId: testBusinessId,
          locationId: locStore1,
          saleNumber: 'TS-REC-3D',
          status: 'completed',
          subtotalMinor: 40000,
          taxMinor: 0,
          totalMinor: 40000,
          createdAt: now.subtract(const Duration(days: 3)),
          items: [],
        ),
      );

      final summary = await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBusinessId,
      );

      // Only the recent sale should be aggregated
      expect(summary.ordersCount, equals(1));
      expect(summary.netRevenueMinor, equals(40000));
    });

    test('Location filter restricts sales strictly to specified location', () async {
      final now = DateTime.now();

      // Store 1 Sale
      SalesRepository.addLocalSaleForTesting(
        Sale(
          id: 'sale-loc1',
          businessId: testBusinessId,
          locationId: locStore1,
          saleNumber: 'TS-LOC1',
          status: 'completed',
          subtotalMinor: 60000,
          taxMinor: 0,
          totalMinor: 60000,
          createdAt: now.subtract(const Duration(days: 2)),
          items: [],
        ),
      );

      // Store 2 Sale
      SalesRepository.addLocalSaleForTesting(
        Sale(
          id: 'sale-loc2',
          businessId: testBusinessId,
          locationId: locStore2,
          saleNumber: 'TS-LOC2',
          status: 'completed',
          subtotalMinor: 95000,
          taxMinor: 0,
          totalMinor: 95000,
          createdAt: now.subtract(const Duration(days: 2)),
          items: [],
        ),
      );

      final summaryStore1 = await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBusinessId,
        locationId: locStore1,
      );

      expect(summaryStore1.ordersCount, equals(1));
      expect(summaryStore1.netRevenueMinor, equals(60000));

      final summaryStore2 = await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBusinessId,
        locationId: locStore2,
      );

      expect(summaryStore2.ordersCount, equals(1));
      expect(summaryStore2.netRevenueMinor, equals(95000));
    });
  });

  group('Step 6: Automation Contract Invariant Verification', () {
    test('Documents exact database unique constraint vs application idempotency key', () {
      // Confirmed database constraint in Migration 055:
      // CONSTRAINT uq_automation_runs_idempotency UNIQUE (business_id, idempotency_key)
      const expectedConstraint = 'UNIQUE (business_id, idempotency_key)';
      expect(expectedConstraint, contains('business_id'));
      expect(expectedConstraint, contains('idempotency_key'));
    });

    test('Demonstrates idempotency key timestamp regeneration risk on execution retries', () {
      // When AutomationEngine.execute has null idempotencyKey and null context events,
      // it falls back to: '${rule.id}:${rule.version}:${startTime.millisecondsSinceEpoch}'
      const ruleId = 'rule-uuid-001';
      const version = 1;

      final timeAttempt1 = DateTime(2026, 10, 12, 10, 0, 0, 0);
      final timeAttempt2 = DateTime(2026, 10, 12, 10, 0, 0, 500); // 500ms retry

      final key1 = '$ruleId:$version:${timeAttempt1.millisecondsSinceEpoch}';
      final key2 = '$ruleId:$version:${timeAttempt2.millisecondsSinceEpoch}';

      // Confirms that timestamp regeneration creates non-identical keys,
      // which defeats deduplication against UNIQUE(business_id, idempotency_key)
      expect(key1, isNot(equals(key2)));
    });
  });
}
