import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/money/money_minor.dart';
import 'package:threadstock/features/insights/domain/models/insights_models.dart';
import 'package:threadstock/features/inventory/data/stock_ageing_repository.dart';
import 'package:threadstock/features/inventory/presentation/widgets/damaged_stock_view.dart';
import 'package:threadstock/features/sales/presentation/active_sale_session.dart';
import 'package:threadstock/features/sales/presentation/widgets/new_sale_view.dart';

void main() {
  group('MoneyMinor exact integer arithmetic', () {
    test('zero floating-point drift across 10,000 fractional transactions', () {
      // In IEEE 754 double arithmetic, summing 0.10 ten thousand times drifts
      // away from exact 1000.00; integer minor units remain exact.
      const count = 10000;
      const unitMinor = 33; // ₹0.33
      final rows = List<int>.filled(count, unitMinor);
      final exactTotalMinor = MoneyMinor.sum(rows);

      expect(exactTotalMinor, equals(330000)); // Exact ₹3,300.00
      expect(MoneyMinor.formatWholeOrExact(exactTotalMinor), equals('₹3,300'));
      expect(MoneyMinor.formatWholeOrExact(330045), equals('₹3300.45'));
    });

    test('basis-point calculation & share percentages use exact integers', () {
      // 1.8% (180 bps) of ₹1,000.00 (100,000 minor) = ₹18.00 (1,800 minor)
      expect(MoneyMinor.applyBasisPoints(100000, 180), equals(1800));
      // 1.8% of ₹123.45 (12,345 minor) = 222.21 -> rounds to 222 minor
      expect(MoneyMinor.applyBasisPoints(12345, 180), equals(222));
      expect(MoneyMinor.sharePercentRounded(2500, 10000), equals(25));
      expect(MoneyMinor.sharePercentRounded(1, 3), equals(33));
      expect(MoneyMinor.sharePercentRounded(0, 0), equals(0));
    });

    test('Indian compact and K/L formatting match exact minor inputs', () {
      expect(MoneyMinor.formatIndianCompact(1250000000), equals('₹1.3Cr'));
      expect(MoneyMinor.formatIndianCompact(35000000), equals('₹3.5L'));
      expect(MoneyMinor.formatIndianCompact(1245000), equals('₹12,450'));
      expect(MoneyMinor.formatIndianCompact(45000), equals('₹450'));

      expect(MoneyMinor.formatCompactK(12500000), equals('₹1.25L'));
      expect(MoneyMinor.formatCompactK(1250000), equals('₹12.5K'));
      expect(MoneyMinor.formatCompactK(45099), equals('₹450.99'));
    });
  });

  group('Analytics & UI models integer minor-unit totals', () {
    tearDown(StockAgeingRepository.clearCacheForTesting);

    test('StockAgeingRepository compiles exact integer bucket & basis totals', () async {
      const bizId = '11111111-1111-4111-8111-111111111111';
      final items = <StockAgeingItem>[
        StockAgeingItem(
          productId: 'p1',
          variantId: 'v1',
          name: 'Silk Scarf',
          sku: 'SKU-1',
          category: 'Accessories',
          ageDays: 15,
          qty: 3,
          valueMinor: 9999,
          numericValue: 99.99,
          valueFormatted: '₹100',
          location: 'Main',
          riskLevel: 'Fresh',
          riskBg: Colors.green,
          riskColor: Colors.green,
          monthlyCarryingCost: '₹2 / mo',
          aiSuggestion: '',
          costPriceCents: 3333,
          retailPriceCents: 5000,
          hasCostPrice: true,
        ),
        StockAgeingItem(
          productId: 'p2',
          variantId: 'v2',
          name: 'Linen Blazer',
          sku: 'SKU-2',
          category: 'Outerwear',
          ageDays: 210,
          qty: 7,
          valueMinor: 23331,
          numericValue: 233.31,
          valueFormatted: '₹233',
          location: 'Main',
          riskLevel: 'Critical',
          riskBg: Colors.red,
          riskColor: Colors.red,
          monthlyCarryingCost: '₹4 / mo',
          aiSuggestion: '',
          costPriceCents: 3333,
          retailPriceCents: 7500,
          hasCostPrice: true,
        ),
      ];

      StockAgeingRepository.setLocalStockForTesting(
        '$bizId::all',
        items,
        businessId: bizId,
        locationId: 'all',
      );

      final summary = await StockAgeingRepository(
        businessId: bizId,
      ).loadStockAgeing(businessId: bizId, locationId: 'all');

      expect(summary.totalValueMinor, equals(33330));
      expect(summary.bucket0to30Minor, equals(9999));
      expect(summary.bucket180PlusMinor, equals(23331));
      expect(summary.totalCostBasisMinor, equals(33330));
      expect(summary.totalRetailBasisMinor, equals(3 * 5000 + 7 * 7500));
      expect(
        summary.bucket0to30Minor +
            summary.bucket31to90Minor +
            summary.bucket91to180Minor +
            summary.bucket180PlusMinor,
        equals(summary.totalValueMinor),
      );
    });

    test('DeadStockAnalysisModel & DamagedStockRecord expose exact minor units', () {
      const deadModel = DeadStockAnalysisModel(
        period: 'Past 90 Days',
        thresholdDays: 90,
        totalStagnantUnits: 12,
        totalStagnantValue: 1234.56,
        totalKnownValuationMinor: 123456,
        categoryStagnantUnits: {'Dresses': 12},
        stagnantItems: [
          DeadStockProductItem(
            productId: 'p1',
            variantId: 'v1',
            name: 'Evening Dress',
            sku: 'DR-1',
            category: 'Dresses',
            ageDays: 120,
            onHandQty: 12,
            numericValue: 1234.56,
            valuationMinor: 123456,
            unitCostMinor: 10288,
            locationName: 'Flagship',
          ),
        ],
        hasDeadStock: true,
      );

      expect(deadModel.totalStagnantValueMinor, equals(123456));
      expect(deadModel.stagnantItems.first.effectiveValueMinor, equals(123456));

      final damaged = DamagedStockRecord(
        balanceId: 'b1',
        productId: 'p1',
        productName: 'Cashmere Sweater',
        variantId: 'v1',
        variantTitle: 'Ivory / M',
        sku: 'CS-M',
        locationId: 'loc-1',
        locationName: 'Flagship',
        damagedQty: 3,
        status: 'Damaged',
        reason: 'Snagged yarn',
        reportedOn: DateTime.utc(2026, 12, 9),
        unitCost: 1499.99,
        lossValue: 4499.97,
        unitCostMinor: 149999,
        lossValueMinor: 449997,
      );

      expect(damaged.effectiveUnitCostMinor, equals(149999));
      expect(damaged.effectiveLossValueMinor, equals(449997));
    });

    test('ActiveSaleSession and SalesDiscountCalculator use exact minor-unit sums', () {
      final session = ActiveSaleSession.instance;
      addTearDown(session.clear);

      session.clear();
      session.lines = const [
        ActiveCartLine(
          productId: 'p1',
          title: 'Silk Ribbon',
          sku: 'SR-1',
          variantSubtitle: 'One Size',
          unitPriceMinor: 33, // ₹0.33
          quantity: 3,
          stockCount: 50,
        ),
        ActiveCartLine(
          productId: 'p2',
          title: 'Linen Scarf',
          sku: 'LS-1',
          variantSubtitle: 'One Size',
          unitPriceMinor: 1999, // ₹19.99
          quantity: 7,
          stockCount: 50,
        ),
      ];
      session.discountType = 'percentage';
      session.discountInput = 10;

      // Exact: 99 + 13993 = 14092 paise (₹140.92); 10% = 1409 paise; total = 12683 paise
      expect(session.subtotalMinor, equals(14092));
      expect(session.discountAmountMinor, equals(1409));
      expect(session.totalMinor, equals(12683));
      expect(session.subtotal, equals(140.92));
      expect(session.discountAmount, equals(14.09));
      expect(session.total, equals(126.83));

      final payload = session.itemPayload();
      expect(payload[0]['unit_price_minor'], equals(33));
      expect(
        (payload[0]['taxable_amount_minor'] as int) +
            (payload[0]['discount_minor'] as int),
        equals(99),
      );
      expect(payload[1]['unit_price_minor'], equals(1999));
      expect(
        (payload[1]['taxable_amount_minor'] as int) +
            (payload[1]['discount_minor'] as int),
        equals(13993),
      );

      expect(
        SalesDiscountCalculator.calculateDiscountMinor(
          subtotalMinor: 14092,
          type: SalesDiscountType.percentage,
          inputValue: 10,
        ),
        equals(1409),
      );
      expect(
        SalesDiscountCalculator.calculateDiscountMinor(
          subtotalMinor: 14092,
          type: SalesDiscountType.flat,
          inputValue: 200.0,
        ),
        equals(14092),
      );
    });
  });
}
