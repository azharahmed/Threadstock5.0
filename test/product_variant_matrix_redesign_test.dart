import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/inventory/data/brand_repository.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/presentation/widgets/create_new_product_view.dart';

void main() {
  setUp(() {
    ProductRepository.clearLocalState();
    BrandRepository.clearLocalState();
    CategoryRepository.clearLocalState();
    SupplierRepository.clearLocalState();
    LocationRepository.clearLocalState();
    AuthorizationService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
  });

  testWidgets(
    'Verification Test Case: Black/White, XS/S/M matrix, Black/M disabled, 165 total opening units across 5 variants',
    (tester) async {
      final brandRepo = BrandRepository();
      final categoryRepo = CategoryRepository();
      final supplierRepo = SupplierRepository();
      final locationRepo = LocationRepository();
      final mediaRepo = ProductMediaRepository();
      final productRepo = ProductRepository(mediaRepository: mediaRepo);

      await brandRepo.createBrand(
        name: 'Atelier Sartoriale',
        businessId: 'biz_fashion',
      );
      await categoryRepo.createCategory(
        name: 'Suits & Tailoring',
        businessId: 'biz_fashion',
      );
      await supplierRepo.createSupplier(
        name: 'Milano Silk Mills',
        businessId: 'biz_fashion',
      );
      final loc = await locationRepo.createLocation(
        name: 'Flagship Warehouse',
        businessId: 'biz_fashion',
      );

      tester.view.physicalSize = const Size(1920, 3500);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      bool publishedInvoked = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CreateNewProductView(
              businessId: 'biz_fashion',
              brandRepository: brandRepo,
              categoryRepository: categoryRepo,
              supplierRepository: supplierRepo,
              locationRepository: locationRepo,
              productRepository: productRepo,
              mediaRepository: mediaRepo,
              onPublishProduct: () {
                publishedInvoked = true;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter Product Title
      final nameField = find.widgetWithText(TextField, 'Enter product title');
      await tester.enterText(nameField, 'Cashmere Double-Breasted Suit');
      await tester.pumpAndSettle();

      // Select Brand
      await tester.tap(find.text('Select brand'), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Atelier Sartoriale').last,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();

      // Select Category
      await tester.tap(find.text('Select category'), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Suits & Tailoring').last,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();

      // Select Supplier
      await tester.tap(find.text('Select supplier'), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Milano Silk Mills').last,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();

      // Select Tax Category
      final taxDropdown = find.text('Select tax category');
      await tester.ensureVisible(taxDropdown);
      await tester.tap(taxDropdown, warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Apparel Standard (12% GST)').last,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();

      // Default Pricing
      final costField = find
          .byWidgetPredicate(
            (w) => w is TextField && w.decoration?.prefixText == '₹ ',
          )
          .first;
      await tester.ensureVisible(costField);
      await tester.enterText(costField, '5000');

      final priceField = find
          .byWidgetPredicate(
            (w) => w is TextField && w.decoration?.prefixText == '₹ ',
          )
          .last;
      await tester.ensureVisible(priceField);
      await tester.enterText(priceField, '12000');
      await tester.pumpAndSettle();

      // Auto-generate SKU
      final autoGenButton = find.widgetWithText(
        OutlinedButton,
        'Auto-generate',
      );
      await tester.tap(autoGenButton, warnIfMissed: false);
      await tester.pumpAndSettle();

      // Toggle "Product with Variants" switch to ON
      final hasVariantsSwitch = find.byWidgetPredicate(
        (w) => w is Switch && w.value == false,
      );
      expect(hasVariantsSwitch, findsOneWidget);
      await tester.tap(hasVariantsSwitch);
      await tester.pumpAndSettle();

      expect(find.text('Product with Variants'), findsOneWidget);

      // Select Colors: Black, White
      await tester.tap(find.widgetWithText(FilterChip, 'Black'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'White'));
      await tester.pumpAndSettle();

      // Select Sizes: XS, S, M
      await tester.tap(find.widgetWithText(FilterChip, 'XS'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'S'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'M'));
      await tester.pumpAndSettle();

      // Click "Add Variant"
      await tester.tap(
        find.byWidgetPredicate(
          (w) =>
              w is Text &&
              (w.data == 'Add Variant' || w.data == 'Generate Variants'),
        ),
      );
      await tester.pumpAndSettle();

      // Verify 6 initial combinations generated
      expect(find.text('Configured Variants (6)'), findsOneWidget);

      // Single active location should be auto-selected
      expect(find.text('Flagship Warehouse'), findsWidgets);

      // Tap Matrix cell for Black / XS to set stock 10
      // Find cells: The matrix cells display [0] initially
      // Or edit stock directly via the Variant Details table stock fields
      // In the Variant Details table, the rows are:
      // Black / XS, Black / S, Black / M, White / XS, White / S, White / M
      // Stock fields in the table have hintText '0' and are numbered
      // Disable Black / M
      await tester.tap(find.byKey(const ValueKey('disable_matrix_Black_M')));
      await tester.pumpAndSettle();

      // Now Black / M is disabled!
      expect(find.text('Configured Variants (5)'), findsOneWidget);

      // Set opening stock for the 5 enabled variants via the matrix cells:
      // Black / XS = 10
      // Black / S = 5
      // White / XS = 50
      // White / S = 50
      // White / M = 50
      await tester.enterText(
        find.byKey(const ValueKey('matrix_stock_Black_XS')),
        '10',
      );
      await tester.enterText(
        find.byKey(const ValueKey('matrix_stock_Black_S')),
        '5',
      );
      await tester.enterText(
        find.byKey(const ValueKey('matrix_stock_White_XS')),
        '50',
      );
      await tester.enterText(
        find.byKey(const ValueKey('matrix_stock_White_S')),
        '50',
      );
      await tester.enterText(
        find.byKey(const ValueKey('matrix_stock_White_M')),
        '50',
      );
      await tester.pumpAndSettle();

      // Verify Rule Summary Banner
      expect(
        find.textContaining('5 variants will be created • 165 opening units'),
        findsOneWidget,
      );

      // Verify Live Summary Card
      expect(find.text('Live Summary'), findsOneWidget);
      expect(find.text('5 active variants'), findsOneWidget);
      expect(find.text('165 opening units'), findsWidgets);
      expect(find.text('Location: Flagship Warehouse'), findsOneWidget);

      // Publish Product
      final publishButton = find.widgetWithText(
        ElevatedButton,
        'Publish Product',
      );
      await tester.ensureVisible(publishButton);
      await tester.tap(publishButton);
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('Product published'), findsOneWidget);
      expect(publishedInvoked, isTrue);

      // Verify created product in repository
      final products = ProductRepository.localFallbackProducts.values.toList();
      expect(products.isNotEmpty, isTrue);
      final publishedProduct = products.first;
      expect(publishedProduct.name, equals('Cashmere Double-Breasted Suit'));

      // Verify variants: Exactly 5 variants created, Black / M is NOT created
      final variants =
          ProductRepository.localFallbackVariants[publishedProduct.id] ?? [];
      expect(variants.length, equals(5));

      final variantTitles = variants
          .map((v) => '${v.color} / ${v.size}')
          .toList();
      expect(variantTitles, contains('Black / XS'));
      expect(variantTitles, contains('Black / S'));
      expect(variantTitles, contains('White / XS'));
      expect(variantTitles, contains('White / S'));
      expect(variantTitles, contains('White / M'));
      expect(variantTitles, isNot(contains('Black / M')));

      // Verify stock distribution for the variants at Flagship Warehouse:
      final blackXs = variants.firstWhere(
        (v) => v.color == 'Black' && v.size == 'XS',
      );
      final blackS = variants.firstWhere(
        (v) => v.color == 'Black' && v.size == 'S',
      );
      final whiteXs = variants.firstWhere(
        (v) => v.color == 'White' && v.size == 'XS',
      );
      final whiteS = variants.firstWhere(
        (v) => v.color == 'White' && v.size == 'S',
      );
      final whiteM = variants.firstWhere(
        (v) => v.color == 'White' && v.size == 'M',
      );

      expect(
        ProductRepository.localFallbackInventory['${blackXs.id}_${loc.id}'],
        equals(10),
      );
      expect(
        ProductRepository.localFallbackInventory['${blackS.id}_${loc.id}'],
        equals(5),
      );
      expect(
        ProductRepository.localFallbackInventory['${whiteXs.id}_${loc.id}'],
        equals(50),
      );
      expect(
        ProductRepository.localFallbackInventory['${whiteS.id}_${loc.id}'],
        equals(50),
      );
      expect(
        ProductRepository.localFallbackInventory['${whiteM.id}_${loc.id}'],
        equals(50),
      );

      final productTotalAtLocation = ProductRepository
          .localFallbackInventory['${publishedProduct.id}_${loc.id}'];
      expect(productTotalAtLocation, equals(165));
    },
  );
}
