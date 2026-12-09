import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';
import 'package:threadstock/features/overview/presentation/widgets/dashboard_widgets/top_categories_widget.dart';
import 'package:threadstock/features/settings/presentation/widgets/add_location_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/new_stock_transfer_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('1. TOP CATEGORIES — Sales-Based Metric Contract', () {
    final categories = [
      {'id': 'cat-1', 'name': 'Category1'},
      {'id': 'cat-2', 'name': 'Category2'},
      {'id': 'cat-3', 'name': 'Category3'},
    ];

    final productCategoryMap = {
      'p-1': 'cat-1', // product1 -> Category1
      'p-2': 'cat-1', // Product 2 -> Category1
      'p-3': 'cat-1', // Product3 -> Category1
      'p-4': 'cat-3', // Product4 -> Category3
    };

    test(
      'Product4 exists in Category3 but zero sales -> Category3 receives 0% share',
      () {
        // Completed sale only for Category1 (Product 1)
        final sales = [
          {
            'id': 'sale-1',
            'status': 'completed',
            'sale_items': [
              {'product_id': 'p-1', 'line_total_minor': 10000, 'tax_minor': 0},
            ],
          },
        ];

        final result = DashboardRepository.calculateCategorySalesShares(
          categories: categories,
          productCategoryMap: productCategoryMap,
          sales: sales,
        );

        final cat1 = result.firstWhere((c) => c['name'] == 'Category1');
        final cat2 = result.firstWhere((c) => c['name'] == 'Category2');
        final cat3 = result.firstWhere((c) => c['name'] == 'Category3');

        // Category1 has 100% of sales
        expect(cat1['count'], equals(10000));
        expect(cat1['percent'], equals('100%'));

        // Category3 has a product (Product4) but 0 sales -> exactly 0%
        expect(cat3['count'], equals(0));
        expect(cat3['percent'], equals('0%'));

        // Category2 has no sales -> 0%
        expect(cat2['count'], equals(0));
        expect(cat2['percent'], equals('0%'));
      },
    );

    test(
      'Multiple category sales compute correct proportional percentages',
      () {
        final sales = [
          {
            'id': 'sale-1',
            'status': 'completed',
            'sale_items': [
              {
                'product_id': 'p-1',
                'line_total_minor': 30000,
                'tax_minor': 0,
              }, // Cat1: 300
              {
                'product_id': 'p-4',
                'line_total_minor': 10000,
                'tax_minor': 0,
              }, // Cat3: 100
            ],
          },
        ];

        final result = DashboardRepository.calculateCategorySalesShares(
          categories: categories,
          productCategoryMap: productCategoryMap,
          sales: sales,
        );

        final cat1 = result.firstWhere((c) => c['name'] == 'Category1');
        final cat3 = result.firstWhere((c) => c['name'] == 'Category3');

        expect(cat1['count'], equals(30000));
        expect(cat1['percent'], equals('75%'));

        expect(cat3['count'], equals(10000));
        expect(cat3['percent'], equals('25%'));
      },
    );

    test('Return reduces category net sales correctly', () {
      final sales = [
        {
          'id': 'sale-1',
          'status': 'completed',
          'sale_items': [
            {
              'product_id': 'p-1',
              'line_total_minor': 20000,
              'tax_minor': 0,
            }, // Cat1: 200
            {
              'product_id': 'p-4',
              'line_total_minor': 20000,
              'tax_minor': 0,
            }, // Cat3: 200
          ],
        },
      ];

      // Return 100 on Category1 (p-1)
      final returns = [
        {
          'id': 'ret-1',
          'lines': [
            {'product_id': 'p-1', 'total_minor': 10000, 'tax_minor': 0},
          ],
        },
      ];

      final result = DashboardRepository.calculateCategorySalesShares(
        categories: categories,
        productCategoryMap: productCategoryMap,
        sales: sales,
        returns: returns,
      );

      final cat1 = result.firstWhere((c) => c['name'] == 'Category1');
      final cat3 = result.firstWhere((c) => c['name'] == 'Category3');

      // Net Cat1 = 20000 - 10000 = 10000
      // Net Cat3 = 20000
      // Total = 30000 -> Cat1: 33%, Cat3: 67%
      expect(cat1['count'], equals(10000));
      expect(cat3['count'], equals(20000));
      expect(cat1['percent'], equals('33%'));
      expect(cat3['percent'], equals('67%'));
    });

    testWidgets(
      'TopCategoriesWidget displays sales subtitle, top share label, and empty state',
      (tester) async {
        // 1. Honest empty state when no sales
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: TopCategoriesWidget(categories: [])),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Top Categories'), findsOneWidget);
        expect(find.text('Sales share • Last 30 days'), findsOneWidget);
        expect(find.text('No category sales in this period'), findsOneWidget);

        // 2. Active sales: Category1 100%, Category3 0%
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: TopCategoriesWidget(
                categories: [
                  {'name': 'Category1', 'count': 10000, 'percent': '100%'},
                  {'name': 'Category3', 'count': 0, 'percent': '0%'},
                  {'name': 'Category2', 'count': 0, 'percent': '0%'},
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Category1'), findsOneWidget);
        expect(find.text('Category3'), findsOneWidget);
        expect(find.text('Category2'), findsOneWidget);

        // Row percentage and center label
        expect(find.text('0%'), findsNWidgets(2));
        expect(find.text('100%'), findsNWidgets(2)); // center top share + row
        expect(find.text('Top share'), findsOneWidget);

        // CustomPaint is present for the donut
        expect(find.byType(CustomPaint), findsWidgets);
      },
    );
  });

  group(
    '2. INVENTORY — Newest Product First by Default & Sort Preservation',
    () {
      final now = DateTime(2026, 10, 10, 12, 0);

      final rowP1 = InventoryProductRow(
        id: 'p-1',
        name: 'product1',
        sku: 'SKU-01',
        categoryName: 'Category1',
        categoryId: 'cat-1',
        supplierName: 'Supplier 1',
        supplierId: 'sup-1',
        season: 'Autumn 2026',
        createdAt: now.subtract(const Duration(hours: 4)),
        updatedAt: now.subtract(const Duration(hours: 4)),
        imagePath: '',
        variantsCount: 1,
        available: 10,
        committed: 0,
        incoming: 0,
        sales30d: 5,
        sellThroughPct: 50,
        status: 'In Stock',
        statusType: InventoryProductStatusType.healthy,
      );

      final rowP2 = InventoryProductRow(
        id: 'p-2',
        name: 'Product 2',
        sku: 'SKU-02',
        categoryName: 'Category1',
        categoryId: 'cat-1',
        supplierName: 'Supplier 1',
        supplierId: 'sup-1',
        season: 'Autumn 2026',
        createdAt: now.subtract(const Duration(hours: 3)),
        updatedAt: now.subtract(const Duration(hours: 3)),
        imagePath: '',
        variantsCount: 1,
        available: 10,
        committed: 0,
        incoming: 0,
        sales30d: 0,
        sellThroughPct: 0,
        status: 'In Stock',
        statusType: InventoryProductStatusType.healthy,
      );

      final rowP3 = InventoryProductRow(
        id: 'p-3',
        name: 'Product3',
        sku: 'SKU-03',
        categoryName: 'Category1',
        categoryId: 'cat-1',
        supplierName: 'Supplier 1',
        supplierId: 'sup-1',
        season: 'Autumn 2026',
        createdAt: now.subtract(const Duration(hours: 2)),
        updatedAt: now.subtract(const Duration(hours: 2)),
        imagePath: '',
        variantsCount: 1,
        available: 200,
        committed: 0,
        incoming: 0,
        sales30d: 0,
        sellThroughPct: 0,
        status: 'In Stock',
        statusType: InventoryProductStatusType.healthy,
      );

      final rowP4 = InventoryProductRow(
        id: 'p-4',
        name: 'Product4',
        sku: 'SKU-04',
        categoryName: 'Category3',
        categoryId: 'cat-3',
        supplierName: 'Supplier 1',
        supplierId: 'sup-1',
        season: 'Autumn 2026',
        createdAt: now.subtract(const Duration(hours: 1)),
        updatedAt: now.subtract(const Duration(hours: 1)),
        imagePath: '',
        variantsCount: 1,
        available: 50,
        committed: 0,
        incoming: 0,
        sales30d: 0,
        sellThroughPct: 0,
        status: 'In Stock',
        statusType: InventoryProductStatusType.healthy,
      );

      test(
        'Initial sort (Newest Added / created_at DESC) puts Product4 first',
        () {
          final list = [rowP1, rowP2, rowP3, rowP4];

          // Sort by dateAdded descending (Newest Added)
          final sortedNewest = List<InventoryProductRow>.from(list)
            ..sort((a, b) {
              final aDate =
                  a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
              final bDate =
                  b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
              return bDate.compareTo(aDate);
            });

          expect(sortedNewest.first.name, equals('Product4'));
          expect(sortedNewest.map((p) => p.name).toList(), [
            'Product4',
            'Product3',
            'Product 2',
            'product1',
          ]);
        },
      );

      test('Oldest Added sort puts product1 first', () {
        final list = [rowP1, rowP2, rowP3, rowP4];

        // Sort by dateAdded ascending (Oldest Added)
        final sortedOldest = List<InventoryProductRow>.from(list)
          ..sort((a, b) {
            final aDate = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            final bDate = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            return aDate.compareTo(bDate);
          });

        expect(sortedOldest.first.name, equals('product1'));
        expect(sortedOldest.map((p) => p.name).toList(), [
          'product1',
          'Product 2',
          'Product3',
          'Product4',
        ]);
      });

      test('Alphabetical sorts (A → Z and Z → A) still work correctly', () {
        final list = [rowP1, rowP2, rowP3, rowP4];

        final sortedAtoZ = List<InventoryProductRow>.from(
          list,
        )..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

        expect(sortedAtoZ.map((p) => p.name).toList(), [
          'Product 2',
          'product1',
          'Product3',
          'Product4',
        ]);

        final sortedZtoA = List<InventoryProductRow>.from(
          list,
        )..sort((a, b) => b.name.toLowerCase().compareTo(a.name.toLowerCase()));

        expect(sortedZtoA.map((p) => p.name).toList(), [
          'Product4',
          'Product3',
          'product1',
          'Product 2',
        ]);
      });

      testWidgets(
        'InventoryProductsView opens with Newest Added and notifies sort change',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1000);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() => tester.view.resetPhysicalSize());

          InventorySortColumn? selectedCol;
          bool? selectedAsc;

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: InventoryProductsView(
                  initialSortColumn: InventorySortColumn.dateAdded,
                  initialSortAscending: false,
                  onSortChanged: (col, asc) {
                    selectedCol = col;
                    selectedAsc = asc;
                  },
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Dropdown displays Newest Added by default
          expect(find.text('Newest Added'), findsOneWidget);

          // Open sort dropdown
          await tester.tap(find.text('Newest Added'));
          await tester.pumpAndSettle();

          // Dropdown contains all expected options
          expect(find.text('Oldest Added'), findsOneWidget);
          expect(find.text('Product A → Z'), findsOneWidget);
          expect(find.text('Product Z → A'), findsOneWidget);

          // Select 'Product A → Z'
          await tester.tap(find.text('Product A → Z').last);
          await tester.pumpAndSettle();

          expect(selectedCol, equals(InventorySortColumn.product));
          expect(selectedAsc, equals(true));
        },
      );
    },
  );

  group('3. TRANSFERS — Canonical Location Creation Flow', () {
    const testBusinessId = 'test-biz-loc-01';

    setUp(() {
      CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
      LocationRepository.setLocationsForTesting(testBusinessId, [
        const StockLocation(
          id: 'loc-1',
          businessId: testBusinessId,
          name: 'Winst sai kalyan',
          locationType: 'warehouse',
          status: 'active',
        ),
      ]);
    });

    tearDown(() {
      CurrentBusinessService.instance.setCurrentBusinessId(null);
      LocationRepository.clearTestingLocations();
    });

    testWidgets(
      'Renders warning banner when < 2 active locations with clean labels',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: NewStockTransferView())),
        );
        await tester.pumpAndSettle();

        // Warning text
        expect(
          find.text('Transfers require at least two active locations.'),
          findsOneWidget,
        );

        // Clean buttons without duplicate plus signs
        expect(
          find.byKey(const Key('add_another_location_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('add_location_action_btn')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('to_location_add_btn')), findsOneWidget);

        expect(find.text('+ + Add Location'), findsNothing);
        expect(find.text('Add Location'), findsWidgets);
        expect(find.text('Add Another Location'), findsOneWidget);
      },
    );

    testWidgets(
      'Both Add Location buttons open canonical AddLocationView dialog',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: NewStockTransferView())),
        );
        await tester.pumpAndSettle();

        // 1. Click banner 'Add Another Location'
        await tester.tap(find.byKey(const Key('add_another_location_btn')));
        await tester.pumpAndSettle();

        expect(find.byType(AddLocationView), findsOneWidget);

        // Cancel returns to transfer view
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(find.byType(AddLocationView), findsNothing);

        // 2. Click card header 'Add Location'
        await tester.tap(find.byKey(const Key('add_location_action_btn')));
        await tester.pumpAndSettle();

        expect(find.byType(AddLocationView), findsOneWidget);

        // Cancel returns to transfer view
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(find.byType(AddLocationView), findsNothing);
      },
    );

    testWidgets('Cancel preserves draft transfer fields', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: NewStockTransferView())),
      );
      await tester.pumpAndSettle();

      // Fill in dispatch notes
      final notesFinder = find.byType(TextField).first;
      await tester.enterText(notesFinder, 'Urgent transfer for boutique store');
      await tester.pumpAndSettle();

      expect(find.text('Urgent transfer for boutique store'), findsOneWidget);

      // Open Add Location dialog
      await tester.tap(find.byKey(const Key('add_another_location_btn')));
      await tester.pumpAndSettle();

      // Click Cancel
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Draft notes remain untouched
      expect(find.text('Urgent transfer for boutique store'), findsOneWidget);
    });
  });
}
