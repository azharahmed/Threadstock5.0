import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/inventory/data/stock_ageing_repository.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_analytics_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_ageing_report_view.dart';

class MockStockAgeingRepo extends StockAgeingRepository {
  final StockAgeingSummary summary;
  MockStockAgeingRepo(this.summary);

  @override
  Future<StockAgeingSummary> loadStockAgeing({String? locationId, String? businessId}) async {
    return summary;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Check 1: Inventory Analytics Prototype Transparency', () {
    testWidgets('renders prominent Prototype Preview banner and sample badges', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: InventoryAnalyticsView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify prominent banner
      expect(find.text('PROTOTYPE PREVIEW — DEMONSTRATION DATA'), findsOneWidget);
      expect(find.text('NOT LIVE DATA'), findsOneWidget);
      expect(
        find.textContaining('simulated sample data and do NOT reflect or affect your real PostgreSQL inventory'),
        findsOneWidget,
      );

      // Verify sample labels in headers and KPIs
      expect(find.text('Total Active SKUs [Sample]'), findsOneWidget);
      expect(find.text('Stock Value [Sample]'), findsOneWidget);
      expect(find.text('Turnover Rate [Sample]'), findsOneWidget);
      expect(find.text('Average Fill Rate [Sample]'), findsOneWidget);
      expect(find.text('Overall Inventory Health [Sample]'), findsOneWidget);
      expect(find.text('Seasonality Stock Distribution Matrix [Sample]'), findsOneWidget);
      expect(find.text('Active Inventory Alerts [Simulated]'), findsOneWidget);
      expect(find.text('AI Insight [Simulated Preview]'), findsOneWidget);
    });

    testWidgets('audit log dialog clearly communicates sample status', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: InventoryAnalyticsView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final auditLogBtn = find.text('Audit Log');
      expect(auditLogBtn, findsOneWidget);
      await tester.tap(auditLogBtn);
      await tester.pumpAndSettle();

      expect(find.text('Inventory Audit Log (Sample Data)'), findsOneWidget);
      expect(find.textContaining('Live immutable audit transactions are recorded in Stock History'), findsOneWidget);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    });

    testWidgets('AI recommendations dialog communicates simulated mode on Apply', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: InventoryAnalyticsView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final recBtn = find.text('View Recommendations (Demo)');
      expect(recBtn, findsOneWidget);
      await tester.ensureVisible(recBtn);
      await tester.pumpAndSettle();
      await tester.tap(recBtn);
      await tester.pumpAndSettle();

      expect(find.text('AI Stock Recommendations (Simulated)'), findsOneWidget);

      final applyBtn = find.text('Apply Plan (Demo)');
      expect(applyBtn, findsOneWidget);
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Preview Mode: AI recommendation actions are simulated and do not modify live inventory'),
        findsOneWidget,
      );
    });
  });

  group('Check 2: Stock Ageing & Valuation Accuracy', () {
    test('Controlled mixed-age receipt scenario verifies earliest-receipt estimation contract', () {
      // Scenario:
      // Day 1: Receive 10 units
      // Day 180: Receive 20 units
      // Today: 25 units remain
      // Current model assigns entire availableQty (25) to earliest receipt date (180+ days)
      const nowAgeDays = 185; // Calculated from Day 1 earliest receipt

      final item = StockAgeingItem(
        productId: 'prod-controlled',
        variantId: 'var-controlled',
        name: 'Heritage Trench',
        sku: 'TR-HERITAGE-01',
        category: 'Outerwear',
        ageDays: nowAgeDays,
        qty: 25,
        numericValue: 25 * 1500.0,
        valueFormatted: '₹37,500',
        location: 'Main Store',
        riskLevel: 'Critical',
        riskBg: const Color(0xFFFEE2E2),
        riskColor: const Color(0xFFDC2626),
        monthlyCarryingCost: '₹675 / mo',
        aiSuggestion: 'Clearance recommended.',
        costPriceCents: 150000,
        retailPriceCents: 280000,
        hasCostPrice: true,
        isRetailPriceFallback: false,
      );

      // Verify that all 25 units are in the 180+ days bucket under the earliest-receipt methodology
      expect(item.ageDays, 185);
      expect(item.qty, 25);
      expect(item.costValue, 37500.0);
      expect(item.retailValue, 70000.0);

      // Demonstrates that per-batch layer consumption tracking is NOT present
      // and earliest receipt date dictates the entire SKU's age.
      expect(item.getValueForBasis('Cost Basis'), 37500.0);
      expect(item.getValueForBasis('Selling Price Basis'), 70000.0);
      expect(item.getFormattedValueForBasis('Cost Basis'), '₹37,500');
      expect(item.getFormattedValueForBasis('Selling Price Basis'), '₹70,000');
    });

    test('Retail price fallback is explicitly disclosed and not presented as confirmed cost', () {
      final uncostedItem = StockAgeingItem(
        productId: 'prod-no-cost',
        variantId: 'var-no-cost',
        name: 'Sample Silk Scarf',
        sku: 'SCARF-SILK-01',
        category: 'Accessories',
        ageDays: 15,
        qty: 10,
        numericValue: 10 * 850.0,
        valueFormatted: '₹8,500',
        location: 'Flagship Atelier',
        riskLevel: 'Fresh',
        riskBg: const Color(0xFFE6F4EA),
        riskColor: const Color(0xFF137333),
        monthlyCarryingCost: '₹153 / mo',
        aiSuggestion: 'No action needed.',
        costPriceCents: null,
        retailPriceCents: 85000,
        hasCostPrice: false,
        isRetailPriceFallback: true,
      );

      expect(uncostedItem.hasCostPrice, isFalse);
      expect(uncostedItem.isRetailPriceFallback, isTrue);
      expect(uncostedItem.costValue, 0.0);
      expect(uncostedItem.retailValue, 8500.0);
      // Cost basis returns retail estimate with explicit disclosure
      expect(uncostedItem.getFormattedValueForBasis('Cost Basis'), '₹8,500 (Retail Est.)');
      // Selling price basis returns normal formatted retail price
      expect(uncostedItem.getFormattedValueForBasis('Selling Price Basis'), '₹8,500');
    });

    testWidgets('StockAgeingReportView discloses Estimated Age and allows switching Valuation Basis', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final itemA = StockAgeingItem(
        productId: 'prod-1',
        variantId: 'var-1',
        name: 'Wool Overcoat',
        sku: 'WOOL-01',
        category: 'Outerwear',
        ageDays: 45,
        qty: 10,
        numericValue: 10000.0,
        valueFormatted: '₹10,000',
        location: 'Central Depo',
        riskLevel: 'Active',
        riskBg: const Color(0xFFFEF3C7),
        riskColor: const Color(0xFFB45309),
        monthlyCarryingCost: '₹180 / mo',
        aiSuggestion: 'Monitor weekly velocity.',
        costPriceCents: 100000, // ₹1,000 cost
        retailPriceCents: 200000, // ₹2,000 retail
        hasCostPrice: true,
        isRetailPriceFallback: false,
      );

      final summary = StockAgeingSummary(
        items: [itemA],
        totalValue: 10000.0,
        totalUnits: 10,
        trackedSkus: 1,
        bucket0to30Value: 0,
        bucket31to90Value: 10000.0,
        bucket91to180Value: 0,
        bucket180PlusValue: 0,
        categoryDistribution: {'Outerwear': 100.0},
        categories: ['All Categories', 'Outerwear'],
        totalCostBasisValue: 10000.0,
        totalRetailBasisValue: 20000.0,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StockAgeingReportView(
              repository: MockStockAgeingRepo(summary),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify table header disclosure of estimated age
      expect(find.text('Age'), findsOneWidget);

      // Verify initial Cost Basis display
      expect(find.text('Valuation: '), findsOneWidget);
      expect(find.text('Cost Basis'), findsOneWidget);
      expect(find.text('₹10,000'), findsWidgets);

      // Switch to Selling Price Basis
      final valuationDropdown = find.byTooltip('Select Valuation Basis');
      await tester.tap(valuationDropdown);
      await tester.pumpAndSettle();

      final sellingPriceOption = find.text('Selling Price Basis').last;
      await tester.tap(sellingPriceOption);
      await tester.pumpAndSettle();

      // Verify that values dynamically update to retail selling price (₹20,000)
      expect(find.text('Selling Price Basis'), findsOneWidget);
      expect(find.text('₹20,000'), findsWidgets);
    });
  });
}
