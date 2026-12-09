import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/inventory/data/stock_ageing_repository.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_ageing_report_view.dart';
import 'package:threadstock/core/widgets/threadstock_tooltip.dart';

class MockStockAgeingRepository extends StockAgeingRepository {
  final StockAgeingSummary customSummary;
  MockStockAgeingRepository(this.customSummary);

  @override
  Future<StockAgeingSummary> loadStockAgeing({
    String? locationId,
    String? businessId,
  }) async {
    return customSummary;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final testItems = [
    const StockAgeingItem(
      productId: 'prod-1',
      variantId: 'var-1',
      name: 'Product 1',
      color: 'Red',
      size: 'M',
      material: 'Cotton',
      sku: 'TS-P1-74181',
      category: 'Apparel',
      location: 'winst sai kalyan',
      ageDays: 45,
      qty: 12,
      numericValue: 1200.0,
      valueFormatted: '₹1,200',
      riskLevel: 'Moderate',
      riskBg: Color(0xFFFEF3C7),
      riskColor: Color(0xFF92400E),
      monthlyCarryingCost: '₹120',
      aiSuggestion: 'Monitor sell-through rate closely.',
      damageStatus: 'Sellable',
    ),
    const StockAgeingItem(
      productId: 'prod-1',
      variantId: 'var-2',
      name: 'Product 1',
      color: null,
      size: null,
      material: null,
      sku: 'TS-P1-48611',
      category: 'Apparel',
      location: 'winst sai kalyan',
      ageDays: 190,
      qty: 4,
      numericValue: 480.0,
      valueFormatted: '₹480',
      riskLevel: 'Critical',
      riskBg: Color(0xFFFEE2E2),
      riskColor: Color(0xFF991B1B),
      monthlyCarryingCost: '₹95',
      aiSuggestion: 'Schedule immediate markdown plan.',
      damageStatus: 'Quarantine (Defective)',
    ),
  ];

  final testSummary = StockAgeingSummary(
    items: testItems,
    totalValue: 1680.0,
    totalUnits: 16,
    trackedSkus: 2,
    bucket0to30Value: 0,
    bucket31to90Value: 1200.0,
    bucket91to180Value: 0,
    bucket180PlusValue: 480.0,
    categoryDistribution: {'Apparel': 1680.0},
    categories: ['All Categories', 'Apparel'],
  );

  group('StockAgeingItem variant identity unit tests', () {
    test('variantDisplayTitle formats color/size/material correctly', () {
      final itemWithMaterial = testItems[0];
      expect(itemWithMaterial.variantDisplayTitle, 'Red / M • Cotton');

      const itemWithoutMaterial = StockAgeingItem(
        productId: 'prod-1',
        variantId: 'var-3',
        name: 'Product 1',
        color: 'Blue',
        size: 'L',
        sku: 'TS-P1-999',
        category: 'Apparel',
        location: 'Main Store',
        ageDays: 10,
        qty: 5,
        numericValue: 400.0,
        valueFormatted: '₹400',
        riskLevel: 'Fresh',
        riskBg: Color(0xFFDCFCE7),
        riskColor: Color(0xFF166534),
        monthlyCarryingCost: '₹20',
        aiSuggestion: 'Stock healthy.',
      );
      expect(itemWithoutMaterial.variantDisplayTitle, 'Blue / L');
    });

    test(
      'variantDisplayTitle falls back to Default Variant if no attributes',
      () {
        final defaultItem = testItems[1];
        expect(defaultItem.variantDisplayTitle, 'Default Variant');
      },
    );
  });

  group('StockAgeingReportView widget tests', () {
    testWidgets(
      'renders distinct variant column and attributes in table and inspector',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final mockRepo = MockStockAgeingRepository(testSummary);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: StockAgeingReportView(repository: mockRepo)),
          ),
        );

        await tester.pumpAndSettle();

        // Check Table Columns
        expect(find.text('Product'), findsWidgets);
        expect(find.text('Variant'), findsWidgets);
        expect(find.text('SKU'), findsWidgets);
        expect(find.text('Category'), findsWidgets);
        expect(find.text('Age'), findsWidgets);
        expect(find.text('Qty'), findsWidgets);
        expect(find.text('Value'), findsWidgets);
        expect(find.text('Risk Level'), findsWidgets);

        // Check that both variants appear with distinct variant titles
        expect(find.text('Red / M • Cotton'), findsWidgets);
        expect(find.text('Default Variant'), findsWidgets);

        // Check that SKUs are rendered distinctly
        expect(find.text('TS-P1-74181'), findsWidgets);
        expect(find.text('TS-P1-48611'), findsWidgets);

        // Verify Tooltips are present
        expect(find.byType(ThreadStockTooltip), findsWidgets);

        // Tap on the first row (item 1: Red / M • Cotton)
        final firstRowFinder = find.text('TS-P1-74181');
        await tester.tap(firstRowFinder);
        await tester.pumpAndSettle();

        // Verify Right-side Inspector shows item 1 details
        expect(find.text('Ageing Product Inspector'), findsOneWidget);
        expect(find.text('Product 1'), findsWidgets);
        expect(find.text('Red / M • Cotton'), findsWidgets);
        expect(find.text('Days Stagnant'), findsOneWidget);
        expect(find.text('Stock Value'), findsOneWidget);
        expect(find.text('Carrying Cost'), findsWidgets);
        expect(find.text('Damage/Quarantine Status'), findsOneWidget);
        expect(find.text('Sellable'), findsOneWidget);

        // Now tap on the second row (item 2: Default Variant)
        final secondRowFinder = find.text('TS-P1-48611');
        await tester.tap(secondRowFinder);
        await tester.pumpAndSettle();

        // Inspector must immediately refresh to show item 2 details
        expect(find.text('Default Variant'), findsWidgets);
        expect(find.text('Quarantine (Defective)'), findsOneWidget);
        expect(find.text('190 Days'), findsWidgets);
      },
    );
  });
}
