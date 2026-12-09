import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/widgets/threadstock_hover_row.dart';
import 'package:threadstock/features/catalog/presentation/pages/catalog_manager_page.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/presentation/providers/category_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const businessId = '0a5bf60e-c2d9-4dda-a341-92609fdb3af0';
  const locationId = '9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d';

  setUp(() async {
    CategoryRepository.clearLocalState();
    LocationRepository.clearTestingLocations();
    ProductRepository.clearLocalState();
    CategoryProvider.resetSharedInstance();

    CurrentBusinessService.instance.setCurrentBusinessId(businessId);
    CurrentBusinessService.instance.setCurrentLocationId(locationId);

    LocationRepository.setLocationsForTesting(businessId, [
      const StockLocation(
        id: locationId,
        businessId: businessId,
        name: 'Winst sai kalyan',
        status: 'active',
      ),
    ]);
  });

  tearDown(() {
    CategoryRepository.clearLocalState();
    LocationRepository.clearTestingLocations();
    ProductRepository.clearLocalState();
    CategoryProvider.resetSharedInstance();
  });

  Future<void> seedTestData() async {
    final catRepo = CategoryRepository();
    // 3 categories
    final c1 = await catRepo.createCategory(
      name: 'Category1',
      businessId: businessId,
    );
    await catRepo.createCategory(
      name: 'Category2',
      businessId: businessId,
    );
    final c3 = await catRepo.createCategory(
      name: 'Category3',
      businessId: businessId,
    );

    // Products for Category1: 5 products, total 17 variants, suppliers: sup_1, sup_2
    final prodRepo = ProductRepository();
    final p1_1 = await prodRepo.saveDraft(
      businessId: businessId,
      name: 'Category1 Product 1',
      categoryId: c1.id,
      supplierId: 'sup_1',
    );
    final p1_2 = await prodRepo.saveDraft(
      businessId: businessId,
      name: 'Category1 Product 2',
      categoryId: c1.id,
      supplierId: 'sup_1',
    );
    final p1_3 = await prodRepo.saveDraft(
      businessId: businessId,
      name: 'Category1 Product 3',
      categoryId: c1.id,
      supplierId: 'sup_2',
    );
    final p1_4 = await prodRepo.saveDraft(
      businessId: businessId,
      name: 'Category1 Product 4',
      categoryId: c1.id,
      supplierId: 'sup_2',
    );
    final p1_5 = await prodRepo.saveDraft(
      businessId: businessId,
      name: 'Category1 Product 5',
      categoryId: c1.id,
      supplierId: 'sup_2',
    );

    // Set fallback variants for Category 1 products to sum to 17 variants: 4 + 3 + 4 + 3 + 3 = 17
    void addVariants(String prodId, int count) {
      for (int i = 0; i < count; i++) {
        ProductRepository.addFallbackVariant(
          prodId,
          ProductVariant(
            id: 'var_${prodId}_$i',
            productId: prodId,
            sku: 'SKU_${prodId}_$i',
            retailPriceCents: 1000,
            costPriceCents: 500,
          ),
        );
      }
    }

    addVariants(p1_1.id, 4);
    addVariants(p1_2.id, 3);
    addVariants(p1_3.id, 4);
    addVariants(p1_4.id, 3);
    addVariants(p1_5.id, 3);

    // Category 2: 0 products, 0 variants

    // Category 3: 1 product, 1 variant
    final p3_1 = await prodRepo.saveDraft(
      businessId: businessId,
      name: 'Product4',
      categoryId: c3.id,
      supplierId: 'sup_3',
    );
    addVariants(p3_1.id, 1);
  }

  Widget createWidgetUnderTest() {
    return const MaterialApp(
      home: Scaffold(
        body: CatalogManagerPage(),
      ),
    );
  }

  group('Catalog Manager UI Density & Category Inspector Redesign', () {
    testWidgets('1. Content-height table: card fits content and removes dead view toggles', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await seedTestData();
      await tester.pumpWidget(createWidgetUnderTest());
      await tester.pumpAndSettle();

      // Verify all 3 categories render
      expect(find.text('Category1'), findsOneWidget);
      expect(find.text('Category2'), findsOneWidget);
      expect(find.text('Category3'), findsOneWidget);

      // Verify dead list/grid view toggle icons are REMOVED
      expect(find.byIcon(Icons.format_list_bulleted_rounded), findsNothing);
      expect(find.byIcon(Icons.grid_view_rounded), findsNothing);

      // Verify table columns: Category, Products, Variants, Status, Updated, Actions
      expect(find.text('Category'), findsOneWidget);
      expect(find.text('Products'), findsOneWidget);
      expect(find.text('Variants'), findsOneWidget);
      expect(find.text('Status'), findsWidgets);
      expect(find.text('Updated'), findsOneWidget);
      expect(find.text('Actions'), findsOneWidget);

      // Find the main categories card container
      final cardFinder = find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).color == Colors.white,
      );
      expect(cardFinder, findsWidgets);

      // Height of table card must be compact (much less than viewport height of 800)
      final RenderBox cardBox = tester.renderObject(cardFinder.first);
      expect(cardBox.size.height, lessThan(450));
    });

    testWidgets('2. Category1 selected: inspector displays 5 Products, 17 Variants, suppliers, and location inventory', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await seedTestData();
      await tester.pumpWidget(createWidgetUnderTest());
      await tester.pumpAndSettle();

      // Select Category1
      await tester.tap(find.text('Category1'));
      await tester.pumpAndSettle();

      // Inspector panel should be visible
      expect(find.text('Category Inspector'), findsOneWidget);

      // CATALOG INFORMATION header and real counts
      expect(find.text('CATALOG INFORMATION'), findsOneWidget);
      expect(find.text('5'), findsWidgets); // 5 products (row cell + inspector metric)
      expect(find.text('17'), findsWidgets); // 17 variants (row cell + inspector metric)
      expect(find.text('2'), findsWidgets); // 2 distinct suppliers (sup_1, sup_2)

      // INVENTORY AT current location clearly labeled
      expect(find.text('INVENTORY AT WINST SAI KALYAN'), findsOneWidget);
      expect(find.text('Available Units'), findsOneWidget);
      expect(find.text('Low Stock Products'), findsOneWidget);
      expect(find.text('Out of Stock Products'), findsOneWidget);

      // Products preview (shows up to 4 products + "+ 1 more products" overflow label)
      expect(find.text('PRODUCTS IN THIS CATEGORY'), findsOneWidget);
      expect(find.textContaining('Category1 Product '), findsNWidgets(4));
      expect(find.text('+ 1 more products'), findsOneWidget);

      // Actions
      expect(find.text('Edit Category'), findsOneWidget);
    });

    testWidgets('3. Category2 selected: compact empty-category state with + Add Product', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await seedTestData();
      await tester.pumpWidget(createWidgetUnderTest());
      await tester.pumpAndSettle();

      // Select Category2 (0 products, 0 variants)
      await tester.tap(find.text('Category2'));
      await tester.pumpAndSettle();

      // Inspector panel
      expect(find.text('Category Inspector'), findsOneWidget);

      // Empty category state
      expect(find.text('0 Products  •  0 Variants'), findsOneWidget);
      expect(find.text('This category currently has no products.'), findsOneWidget);
      expect(find.text('Add Product'), findsOneWidget);

      // Location inventory must NOT be manufactured
      expect(find.text('INVENTORY AT WINST SAI KALYAN'), findsNothing);
      expect(find.text('PRODUCTS IN THIS CATEGORY'), findsNothing);
    });

    testWidgets('4. Category3 selected: reflects 1 Product, 1 Variant', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await seedTestData();
      await tester.pumpWidget(createWidgetUnderTest());
      await tester.pumpAndSettle();

      // Select Category3
      await tester.tap(find.text('Category3'));
      await tester.pumpAndSettle();

      expect(find.text('Category Inspector'), findsOneWidget);
      expect(find.text('CATALOG INFORMATION'), findsOneWidget);
      expect(find.text('Product4'), findsOneWidget);
      expect(find.text('1'), findsWidgets);
    });

    testWidgets('5. Search match and search empty states', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await seedTestData();
      await tester.pumpWidget(createWidgetUnderTest());
      await tester.pumpAndSettle();

      // Search matches Category1
      await tester.enterText(find.byType(TextField), 'Category1');
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ThreadStockHoverRow, 'Category1'), findsOneWidget);
      expect(find.widgetWithText(ThreadStockHoverRow, 'Category2'), findsNothing);
      expect(find.widgetWithText(ThreadStockHoverRow, 'Category3'), findsNothing);

      // Search with 0 matches
      await tester.enterText(find.byType(TextField), 'NonExistentXYZ');
      await tester.pumpAndSettle();

      // Search field and table headers remain visible
      expect(find.text('NonExistentXYZ'), findsOneWidget);
      expect(find.text('Category'), findsOneWidget);
      expect(find.text('Products'), findsOneWidget);

      // Search empty message shown inside table
      expect(find.text('No categories match your search.'), findsOneWidget);
      expect(find.text('Try a different search term or clear the filter.'), findsOneWidget);
      // Must NOT show true empty page state
      expect(find.text('No categories yet'), findsNothing);
    });

    testWidgets('6. True-empty category state when business has 0 categories', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // No categories created
      await tester.pumpWidget(createWidgetUnderTest());
      await tester.pumpAndSettle();

      // True empty state displayed
      expect(find.text('No categories yet'), findsOneWidget);
      expect(find.text('Create categories to organize your product catalog.'), findsOneWidget);

      // Exactly ONE + Add Category CTA
      expect(find.text('+ Add Category'), findsOneWidget);

      // Table headers must NOT be rendered
      expect(find.text('Category'), findsNothing);
    });

    testWidgets('7. Row selection styling: warm background and left accent line', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await seedTestData();
      await tester.pumpWidget(createWidgetUnderTest());
      await tester.pumpAndSettle();

      // Category1 row before selection
      final rowFinder = find.byType(ThreadStockHoverRow);
      expect(rowFinder, findsNWidgets(3));

      // Tap first row
      await tester.tap(find.text('Category1'));
      await tester.pumpAndSettle();

      final firstRow = tester.widget<ThreadStockHoverRow>(rowFinder.first);
      expect(firstRow.isSelected, isTrue);
      expect(firstRow.showLeftAccent, isTrue);
    });

    testWidgets('8. Responsive: mobile width avoids horizontal overflow', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await seedTestData();
      await tester.pumpWidget(createWidgetUnderTest());
      await tester.pumpAndSettle();

      // Tap Category1 on mobile
      await tester.tap(find.text('Category1'));
      await tester.pumpAndSettle();

      // Verify no exceptions / overflow errors
      expect(tester.takeException(), isNull);
      expect(find.text('Category Inspector'), findsOneWidget);
    });
  });
}
