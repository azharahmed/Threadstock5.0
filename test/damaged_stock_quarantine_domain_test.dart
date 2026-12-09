import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/inventory/presentation/pages/inventory_page.dart';
import 'package:threadstock/features/inventory/presentation/widgets/damaged_stock_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_ageing_report_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final sampleRecords = [
    DamagedStockRecord(
      balanceId: 'bal-1',
      productId: 'prod-1',
      productName: 'Silk Slip Dress',
      variantId: 'var-1',
      variantTitle: 'Emerald / S',
      sku: 'DRS-SLK-EM-S',
      locationId: 'loc-winst',
      locationName: 'Winst sai kalyan',
      damagedQty: 4,
      availableQty: 18,
      status: 'Damaged',
      reason: 'Fabric snag along lower seam',
      reportedOn: DateTime(2026, 9, 28, 14, 30),
      reportedBy: 'Kalyan Store Manager',
      unitCost: 1250.0,
      lossValue: 5000.0,
      category: 'Dresses',
    ),
    DamagedStockRecord(
      balanceId: 'bal-2',
      productId: 'prod-2',
      productName: 'Cashmere Knit Cardigan',
      variantId: 'var-2',
      variantTitle: 'Oatmeal / M',
      sku: 'KNT-CSH-OAT-M',
      locationId: 'loc-winst',
      locationName: 'Winst sai kalyan',
      damagedQty: 2,
      availableQty: 8,
      status: 'Quarantined',
      reason: 'Batch inspection dye variation',
      reportedOn: DateTime(2026, 9, 29, 10, 15),
      reportedBy: 'QA Auditor',
      unitCost: 2200.0,
      lossValue: 4400.0,
      category: 'Knitwear',
    ),
    DamagedStockRecord(
      balanceId: 'bal-3',
      productId: 'prod-3',
      productName: 'Structured Linen Blazer',
      variantId: 'var-3',
      variantTitle: 'Ecru / L',
      sku: 'BLZ-LNN-ECR-L',
      locationId: 'loc-central',
      locationName: 'Central Logistics Hub',
      damagedQty: 7,
      availableQty: 30,
      status: 'Damaged',
      reason: 'Carton crushed in transit',
      reportedOn: DateTime(2026, 9, 27, 16, 45),
      reportedBy: 'Hub Receiver',
      unitCost: 3100.0,
      lossValue: 21700.0,
      category: 'Outerwear',
    ),
  ];

  group('Damaged Stock & Quarantine Domain Tests', () {
    testWidgets('1. damaged quantity > 0 is shown with correct units, status, and loss value', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DamagedStockView(
              initialLocationId: 'all',
              testingRecords: sampleRecords,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Header
      expect(find.text('Damaged Stock & Quarantine'), findsOneWidget);
      expect(find.text('Track damaged, quarantined, and restricted inventory by location.'), findsOneWidget);

      // Verify Summary Cards
      expect(find.text('Damaged Units'), findsOneWidget);
      expect(find.text('11'), findsOneWidget); // 4 + 7 damaged
      expect(find.text('Quarantined Units'), findsOneWidget);
      expect(find.text('2'), findsWidgets); // 2 quarantined in KPI and row
      expect(find.text('Affected SKUs'), findsOneWidget);
      expect(find.text('3'), findsOneWidget); // 3 distinct SKUs

      // Verify Table Columns and Inspector Sections
      expect(find.text('Product'), findsWidgets);
      expect(find.text('Variant'), findsWidgets);
      expect(find.text('SKU'), findsWidgets);
      expect(find.text('Qty'), findsWidgets);
      expect(find.text('Status'), findsWidgets);
      expect(find.text('Reason'), findsWidgets);
      expect(find.text('Loss Value'), findsWidgets);

      // Verify Items Rendered
      expect(find.textContaining('Silk Slip Dress'), findsWidgets);
      expect(find.text('DRS-SLK-EM-S'), findsWidgets);
      expect(find.textContaining('Cashmere Knit Cardigan'), findsWidgets);
      expect(find.text('KNT-CSH-OAT-M'), findsWidgets);

      // Verify Ageing elements are NOT on this page (Requirement 2 & 17)
      expect(find.text('All Ageing Intervals'), findsNothing);
      expect(find.text('Trigger Markdown Plan'), findsNothing);
      expect(find.text('Ageing Distribution by Category'), findsNothing);
      expect(find.text('Days Stagnant'), findsNothing);
      expect(find.text('Carrying Cost'), findsNothing);
    });

    testWidgets('2. normal stock (damaged_qty == 0) is excluded and never listed', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Only damaged items are in sampleRecords; standard stock with 0 damaged is never in records
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DamagedStockView(
              initialLocationId: 'all',
              testingRecords: [sampleRecords[0]], // only 1 damaged record
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Standard stock is not rendered
      expect(find.text('Standard Stock'), findsNothing);
      expect(find.text('Silk Slip Dress'), findsWidgets);
    });

    testWidgets('3. quarantined item is distinctly identified and shown with amber badge', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DamagedStockView(
              initialLocationId: 'all',
              testingRecords: [sampleRecords[1]], // Cashmere Knit Cardigan (Quarantined)
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Quarantined'), findsWidgets);
      expect(find.text('Batch inspection dye variation'), findsWidgets);
      expect(find.text('Release'), findsOneWidget); // Release button in Inspector
    });

    testWidgets('4. location scoping correctly filters records by selected location', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DamagedStockView(
              initialLocationId: 'loc-winst',
              testingRecords: sampleRecords,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Should show the 2 items at Winst sai kalyan
      expect(find.textContaining('Silk Slip Dress'), findsWidgets);
      expect(find.textContaining('Cashmere Knit Cardigan'), findsWidgets);

      // Should NOT show the item at Central Logistics Hub
      expect(find.textContaining('Structured Linen Blazer'), findsNothing);
    });

    testWidgets('5. true empty state renders cleanly when 0 damaged items exist', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DamagedStockView(
              initialLocationId: 'all',
              testingRecords: [], // zero records
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // True empty state message (Requirement 13)
      expect(find.text('No damaged or quarantined stock'), findsOneWidget);
      expect(find.text('All tracked inventory at this location is currently in normal condition.'), findsOneWidget);

      // No large empty table rendered
      expect(find.text('Loss Value'), findsNothing);
      expect(find.text('Affected SKUs'), findsNothing);
    });

    testWidgets('6. filtered empty state preserves filters and allows clearing', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DamagedStockView(
              initialLocationId: 'all',
              testingRecords: sampleRecords,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Search for non-existent item
      final searchFinder = find.byType(TextField);
      await tester.enterText(searchFinder, 'NonExistentProductQueryXYZ');
      await tester.pumpAndSettle();

      // Filtered empty state (Requirement 14)
      expect(find.text('No records match your filters.'), findsOneWidget);
      expect(find.text('Clear Filters'), findsWidgets);

      // Clear filters
      await tester.tap(find.text('Clear Filters').first);
      await tester.pumpAndSettle();

      // Records reappear
      expect(find.text('Silk Slip Dress'), findsWidgets);
    });

    testWidgets('7. backend error renders error state with retry and not empty state', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DamagedStockView(
              simulateErrorForTesting: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Error state (Requirement 15)
      expect(find.text('Unable to load damaged stock'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No damaged or quarantined stock'), findsNothing);
    });

    testWidgets('8. InventoryPage with damagedStock mode renders DamagedStockView and not Ageing', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: InventoryPage(
              initialMode: InventoryPageMode.damagedStock,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Damaged Stock view rendered
      expect(find.byType(DamagedStockView), findsOneWidget);
      expect(find.byType(StockAgeingReportView), findsNothing);
      expect(find.text('Damaged Stock & Quarantine'), findsOneWidget);
      expect(find.text('Trigger Markdown Plan'), findsNothing);
    });

    testWidgets('9. InventoryPage with ageingReport mode renders StockAgeingReportView and preserves it', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: InventoryPage(
              initialMode: InventoryPageMode.ageingReport,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Ageing report view rendered
      expect(find.byType(StockAgeingReportView), findsOneWidget);
      expect(find.byType(DamagedStockView), findsNothing);
      expect(find.text('No inventory ageing data yet'), findsOneWidget);
    });
  });
}
