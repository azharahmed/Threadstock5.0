import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/inventory/data/brand_repository.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/data/variant_option_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/presentation/widgets/create_new_product_view.dart';

void main() {
  setUp(() {
    VariantOptionRepository.clearCacheForTesting();
    BrandRepository.clearLocalState();
    ProductRepository.clearLocalState();
    CategoryRepository.clearLocalState();
    SupplierRepository.clearLocalState();
    LocationRepository.clearLocalState();
    AuthorizationService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    CurrentBusinessService.instance.setCurrentBusiness(
      Business(
        id: 'biz_launchgrid',
        ownerUserId: 'user_123',
        legalName: 'Launch Grid Fashion',
        businessType: 'Retail',
        countryCode: 'IN',
        currencyCode: 'INR',
        locationRange: '1-5',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      ),
    );
  });

  tearDown(() {
    VariantOptionRepository.clearCacheForTesting();
  });

  group('THREADSTOCK REUSABLE VARIANT OPTION LIBRARY - UNIT TESTS', () {
    test('1. System defaults are provided out of the box', () async {
      final repo = VariantOptionRepository.instance;
      final colors = await repo.getOptionValues(
        businessId: 'biz_launchgrid',
        optionType: 'color',
      );
      final sizes = await repo.getOptionValues(
        businessId: 'biz_launchgrid',
        optionType: 'size',
      );

      final colorNames = colors.map((c) => c.value).toList();
      expect(
        colorNames,
        containsAll(['Black', 'White', 'Navy', 'Grey', 'Beige', 'Red', 'Blue']),
      );

      final sizeNames = sizes.map((s) => s.value).toList();
      expect(sizeNames, containsAll(['XS', 'S', 'M', 'L', 'XL', 'XXL']));
    });

    test('2. Custom color persists and normalizes duplicates', () async {
      final repo = VariantOptionRepository.instance;

      // Add "Off White"
      final saved1 = await repo.saveOptionValue(
        businessId: 'biz_launchgrid',
        optionType: 'color',
        rawValue: 'Off White',
      );
      expect(saved1.value, equals('Off White'));
      expect(saved1.normalizedValue, equals('off white'));
      expect(saved1.businessId, equals('biz_launchgrid'));

      // Check option library has "Off White"
      var colors = await repo.getOptionValues(
        businessId: 'biz_launchgrid',
        optionType: 'color',
      );
      expect(colors.map((c) => c.value), contains('Off White'));

      // Enter duplicate variations: "off white", "OFF WHITE", "Off  White"
      final saved2 = await repo.saveOptionValue(
        businessId: 'biz_launchgrid',
        optionType: 'color',
        rawValue: 'off white',
      );
      final saved3 = await repo.saveOptionValue(
        businessId: 'biz_launchgrid',
        optionType: 'color',
        rawValue: 'OFF WHITE',
      );
      final saved4 = await repo.saveOptionValue(
        businessId: 'biz_launchgrid',
        optionType: 'color',
        rawValue: 'Off   White',
      );

      expect(saved2.id, equals(saved1.id));
      expect(saved3.id, equals(saved1.id));
      expect(saved4.id, equals(saved1.id));

      colors = await repo.getOptionValues(
        businessId: 'biz_launchgrid',
        optionType: 'color',
      );
      final offWhiteCount = colors
          .where((c) => c.normalizedValue == 'off white')
          .length;
      expect(
        offWhiteCount,
        equals(1),
        reason: 'Must not create duplicate rows for normalized matches',
      );
    });

    test('3. Custom size persists and normalizes duplicates', () async {
      final repo = VariantOptionRepository.instance;

      final saved1 = await repo.saveOptionValue(
        businessId: 'biz_launchgrid',
        optionType: 'size',
        rawValue: '32W/34L',
      );
      expect(saved1.value, equals('32W/34L'));
      expect(saved1.normalizedValue, equals('32w/34l'));

      final saved2 = await repo.saveOptionValue(
        businessId: 'biz_launchgrid',
        optionType: 'size',
        rawValue: '  32w/34l  ',
      );
      expect(saved2.id, equals(saved1.id));

      final sizes = await repo.getOptionValues(
        businessId: 'biz_launchgrid',
        optionType: 'size',
      );
      final matchCount = sizes
          .where((s) => s.normalizedValue == '32w/34l')
          .length;
      expect(matchCount, equals(1));
    });

    test(
      '4. Business scoping isolates custom options between businesses',
      () async {
        final repo = VariantOptionRepository.instance;

        // Add "Sage Green" for Launch Grid
        await repo.saveOptionValue(
          businessId: 'biz_launchgrid',
          optionType: 'color',
          rawValue: 'Sage Green',
        );

        // Fetch options for another business
        final otherColors = await repo.getOptionValues(
          businessId: 'biz_other_store',
          optionType: 'color',
        );
        expect(otherColors.map((c) => c.value), isNot(contains('Sage Green')));

        // Launch Grid still has it
        final launchGridColors = await repo.getOptionValues(
          businessId: 'biz_launchgrid',
          optionType: 'color',
        );
        expect(launchGridColors.map((c) => c.value), contains('Sage Green'));
      },
    );

    test('5. Archiving custom option removes it from active library', () async {
      final repo = VariantOptionRepository.instance;

      final saved = await repo.saveOptionValue(
        businessId: 'biz_launchgrid',
        optionType: 'color',
        rawValue: 'Temporary Color',
      );

      var colors = await repo.getOptionValues(
        businessId: 'biz_launchgrid',
        optionType: 'color',
      );
      expect(colors.map((c) => c.value), contains('Temporary Color'));

      await repo.archiveOptionValue(
        businessId: 'biz_launchgrid',
        id: saved.id,
        optionType: 'color',
      );

      colors = await repo.getOptionValues(
        businessId: 'biz_launchgrid',
        optionType: 'color',
        forceRefresh: true,
      );
      expect(colors.map((c) => c.value), isNot(contains('Temporary Color')));
    });
  });

  group('THREADSTOCK REUSABLE VARIANT OPTION LIBRARY - WIDGET FLOW TESTS', () {
    testWidgets(
      '6. Full Lifecycle: Add Off White -> deselect retains chip -> Product B shows Off White available',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        LocationRepository.setLocationsForTesting('biz_launchgrid', [
          const StockLocation(
            id: 'loc_main',
            businessId: 'biz_launchgrid',
            name: 'Flagship Store',
            locationType: 'retail',
          ),
        ]);

        // STEP 1: Render Create Product A
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: CreateNewProductView(
                key: ValueKey('product_a'),
                businessId: 'biz_launchgrid',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enable variants switch
        final variantsSwitch = find.byKey(
          const ValueKey('has_variants_switch'),
        );
        expect(variantsSwitch, findsOneWidget);
        await tester.scrollUntilVisible(
          variantsSwitch,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(variantsSwitch);
        await tester.pumpAndSettle();

        // Check default colors are visible
        expect(find.text('Black'), findsOneWidget);
        expect(find.text('White'), findsOneWidget);
        expect(find.text('Off White'), findsNothing);

        // Find the custom color text field
        final colorInput = find.widgetWithText(
          TextField,
          'Add custom color (e.g. Charcoal or comma-separated)',
        );
        expect(colorInput, findsOneWidget);
        await tester.scrollUntilVisible(
          colorInput,
          200,
          scrollable: find.byType(Scrollable).first,
        );

        // Type "Off White" and tap "+ Add Color"
        await tester.enterText(colorInput, 'Off White');
        final addColorBtn = find.text('+ Add Color');
        await tester.tap(addColorBtn);
        await tester.pumpAndSettle();

        // "Off White" should now exist and be selected in options Wrap
        final offWhiteChip = find.descendant(
          of: find.byType(Wrap),
          matching: find.widgetWithText(FilterChip, 'Off White'),
        );
        expect(offWhiteChip, findsOneWidget);
        FilterChip chipWidget = tester.widget(offWhiteChip);
        expect(
          chipWidget.selected,
          isTrue,
          reason: 'Off White must be selected after adding',
        );

        // STEP 2: Deselect "Off White"
        await tester.tap(offWhiteChip);
        await tester.pumpAndSettle();

        // "Off White" MUST REMAIN VISIBLE but unselected
        expect(
          offWhiteChip,
          findsOneWidget,
          reason: 'Deselecting must NOT remove the chip from available options',
        );
        chipWidget = tester.widget(offWhiteChip);
        expect(
          chipWidget.selected,
          isFalse,
          reason: 'Off White must now be unselected',
        );

        // STEP 3: Add duplicate "off white" -> selects existing without duplicating
        await tester.enterText(colorInput, 'off white');
        await tester.tap(addColorBtn);
        await tester.pumpAndSettle();

        expect(find.text('Off White'), findsWidgets);
        chipWidget = tester.widget(offWhiteChip);
        expect(
          chipWidget.selected,
          isTrue,
          reason: 'Entering duplicate off white must re-select Off White',
        );

        // STEP 4: Add custom size "32W/34L"
        final sizeInput = find.widgetWithText(
          TextField,
          'Add custom size (e.g. 42 or 32W/34L)',
        );
        expect(sizeInput, findsOneWidget);
        await tester.scrollUntilVisible(
          sizeInput,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(sizeInput, '32W/34L');
        final addSizeBtn = find.text('+ Add Size');
        await tester.tap(addSizeBtn);
        await tester.pumpAndSettle();

        final sizeChip = find.widgetWithText(FilterChip, '32W/34L');
        expect(sizeChip, findsOneWidget);
        FilterChip sizeChipWidget = tester.widget(sizeChip);
        expect(sizeChipWidget.selected, isTrue);

        // Deselect size
        await tester.tap(sizeChip);
        await tester.pumpAndSettle();
        expect(
          sizeChip,
          findsOneWidget,
          reason: 'Deselecting size must keep chip visible',
        );
        sizeChipWidget = tester.widget(sizeChip);
        expect(sizeChipWidget.selected, isFalse);

        // STEP 5: Create Product B (new view instance for same business)
        // Pump fresh CreateNewProductView
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: CreateNewProductView(
                key: ValueKey('product_b'),
                businessId: 'biz_launchgrid',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enable variants switch
        final variantsSwitchB = find.byKey(
          const ValueKey('has_variants_switch'),
        );
        await tester.scrollUntilVisible(
          variantsSwitchB,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(variantsSwitchB);
        await tester.pumpAndSettle();

        // "Off White" and "32W/34L" must be ALREADY visible in Product B!
        final offWhiteProductB = find.descendant(
          of: find.byType(Wrap),
          matching: find.widgetWithText(FilterChip, 'Off White'),
        );
        expect(
          offWhiteProductB,
          findsOneWidget,
          reason: 'Off White must be available when creating Product B',
        );
        final chipB = tester.widget<FilterChip>(offWhiteProductB);
        expect(
          chipB.selected,
          isFalse,
          reason: 'Off White should start unselected for Product B',
        );

        final sizeProductB = find.widgetWithText(FilterChip, '32W/34L');
        expect(
          sizeProductB,
          findsOneWidget,
          reason: '32W/34L must be available when creating Product B',
        );

        // Select "Off White" in Product B with one click
        await tester.tap(offWhiteProductB);
        await tester.pumpAndSettle();
        final chipBSelected = tester.widget<FilterChip>(offWhiteProductB);
        expect(chipBSelected.selected, isTrue);
      },
    );

    testWidgets(
      '7. Edit existing product: available values from library, selected values from variants',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // Pre-save custom color Burgundy in business library
        await VariantOptionRepository.instance.saveOptionValue(
          businessId: 'biz_launchgrid',
          optionType: 'color',
          rawValue: 'Burgundy',
        );

        // Create an existing product with Black and White variants
        final brandRepo = BrandRepository();
        final categoryRepo = CategoryRepository();
        final supplierRepo = SupplierRepository();
        final productRepo = ProductRepository();

        final brand = await brandRepo.createBrand(
          name: 'Launch Grid Apparel',
          businessId: 'biz_launchgrid',
        );
        final category = await categoryRepo.createCategory(
          name: 'Tops',
          businessId: 'biz_launchgrid',
        );
        final supplier = await supplierRepo.createSupplier(
          name: 'Supplier Mills',
          businessId: 'biz_launchgrid',
        );

        final prod = await productRepo.publishProduct(
          productId: 'prod_existing',
          businessId: 'biz_launchgrid',
          name: 'Classic Tee',
          brandId: brand.id,
          categoryId: category.id,
          supplierId: supplier.id,
          taxCategory: 'Standard',
          costPriceCents: 1000,
          retailPriceCents: 2000,
          sku: 'TS-TEE-BASE',
          trackStockLevels: true,
        );

        // Add variants Black / M and White / L
        ProductRepository.addFallbackVariant(
          prod.id,
          ProductVariant(
            id: 'v_1',
            productId: prod.id,
            sku: 'TS-TEE-BLK-M',
            color: 'Black',
            size: 'M',
            costPriceCents: 1000,
            retailPriceCents: 2000,
          ),
        );
        ProductRepository.addFallbackVariant(
          prod.id,
          ProductVariant(
            id: 'v_2',
            productId: prod.id,
            sku: 'TS-TEE-WHT-L',
            color: 'White',
            size: 'L',
            costPriceCents: 1000,
            retailPriceCents: 2000,
          ),
        );

        // Open edit product view
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CreateNewProductView(
                key: const ValueKey('edit_product'),
                initialProductId: prod.id,
                businessId: 'biz_launchgrid',
                brandRepository: brandRepo,
                categoryRepository: categoryRepo,
                supplierRepository: supplierRepo,
                productRepository: productRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Check chips: Black and White should be selected
        final blackChip = find.descendant(
          of: find.byType(Wrap),
          matching: find.widgetWithText(FilterChip, 'Black'),
        );
        final whiteChip = find.descendant(
          of: find.byType(Wrap),
          matching: find.widgetWithText(FilterChip, 'White'),
        );
        final burgundyChip = find.descendant(
          of: find.byType(Wrap),
          matching: find.widgetWithText(FilterChip, 'Burgundy'),
        );

        expect(blackChip, findsOneWidget);
        expect(whiteChip, findsOneWidget);
        expect(burgundyChip, findsOneWidget);

        expect(tester.widget<FilterChip>(blackChip).selected, isTrue);
        expect(tester.widget<FilterChip>(whiteChip).selected, isTrue);
        expect(
          tester.widget<FilterChip>(burgundyChip).selected,
          isFalse,
          reason:
              'Burgundy is available from business library but not selected for this product',
        );
      },
    );
  });
}
