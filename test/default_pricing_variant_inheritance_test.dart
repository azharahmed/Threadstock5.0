import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/collection_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/presentation/widgets/create_new_product_view.dart';

void main() {
  setUp(() {
    ProductRepository.clearLocalState();
    CategoryRepository.clearLocalState();
    CollectionRepository.clearLocalState();
    SupplierRepository.clearLocalState();
    LocationRepository.clearLocalState();
    AuthorizationService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);

    LocationRepository.setLocationsForTesting('biz_01', [
      const StockLocation(
        id: 'loc_main',
        businessId: 'biz_01',
        name: 'Main Location',
        locationType: 'warehouse',
      ),
    ]);
  });

  group('Default Pricing <-> Variant Pricing Inheritance Suite', () {
    test(
      'StagedVariantItem calculates margin according to (Price - Cost) / Price * 100',
      () {
        final variant = StagedVariantItem(
          id: 'v1',
          sku: 'TS-PRD-BLK-XS',
          color: 'Black',
          size: 'XS',
          costPriceCents: 25000,
          retailPriceCents: 100000,
        );

        expect(variant.costPriceCents, 25000);
        expect(variant.retailPriceCents, 100000);
        // (100000 - 25000) / 100000 * 100 = 75.0%
        expect(variant.marginPercentage, 75.0);
      },
    );

    testWidgets(
      'Full workflow: Default pricing inheritance, override behavior, reset, bulk action, and SKU format',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CreateNewProductView(
                businessId: 'biz_01',
                locationRepository: LocationRepository(),
                productRepository: ProductRepository(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Enter Product Title
        final nameFinder = find.byWidgetPredicate(
          (w) =>
              w is TextField && w.decoration?.hintText == 'Enter product title',
        );
        expect(nameFinder, findsOneWidget);
        await tester.enterText(nameFinder, 'Classic Blazer');
        await tester.pumpAndSettle();

        // 1b. Enter System SKU Identifier
        final skuFinder = find.byWidgetPredicate(
          (w) =>
              w is TextField && w.decoration?.hintText == 'Auto-generated SKU',
        );
        expect(skuFinder, findsOneWidget);
        await tester.enterText(skuFinder, 'TS-CB');
        await tester.pumpAndSettle();

        // 2. Set Default Unit Cost: 250 and Default Selling Price: 1000
        final defaultCostInput = find.byKey(
          const ValueKey('default_cost_input'),
        );
        final defaultRetailInput = find.byKey(
          const ValueKey('default_retail_input'),
        );
        expect(defaultCostInput, findsOneWidget);
        expect(defaultRetailInput, findsOneWidget);
        await tester.enterText(defaultCostInput, '250');
        await tester.enterText(defaultRetailInput, '1000');
        await tester.pumpAndSettle();

        // 3. Enable Variants toggle
        final variantToggle = find.byKey(const ValueKey('has_variants_switch'));
        expect(variantToggle, findsOneWidget);
        await tester.ensureVisible(variantToggle);
        await tester.tap(variantToggle);
        await tester.pumpAndSettle();

        // 4. Select attributes: Colors Black and White, Sizes XS and S
        final blackChip = find.text('Black');
        final whiteChip = find.text('White');
        final xsChip = find.text('XS');
        final sChip = find.text('S');

        await tester.ensureVisible(blackChip);
        await tester.tap(blackChip);
        await tester.pumpAndSettle();

        await tester.ensureVisible(whiteChip);
        await tester.tap(whiteChip);
        await tester.pumpAndSettle();

        await tester.ensureVisible(xsChip);
        await tester.tap(xsChip);
        await tester.pumpAndSettle();

        await tester.ensureVisible(sChip);
        await tester.tap(sChip);
        await tester.pumpAndSettle();

        // 5. Click "Add Variant"
        final generateBtn = find.byWidgetPredicate(
          (w) =>
              w is Text &&
              (w.data == 'Add Variant' || w.data == 'Generate Variants'),
        );
        await tester.ensureVisible(generateBtn);
        await tester.tap(generateBtn);
        await tester.pumpAndSettle();

        // Verify generated variant SKUs follow TS-{PROD}-{ATTR1}-{ATTR2}
        // For "Classic Blazer", PROD is CB. Colors BLK, WHT. Sizes XS, S.
        expect(find.text('TS-CB-BLK-XS'), findsOneWidget);
        expect(find.text('TS-CB-BLK-S'), findsOneWidget);
        expect(find.text('TS-CB-WHT-XS'), findsOneWidget);
        expect(find.text('TS-CB-WHT-S'), findsOneWidget);

        // Verify generated variants initially inherited:
        // Cost: 250.00, Price: 1000.00, Margin: 75%
        expect(find.text('250.00'), findsNWidgets(4));
        expect(find.text('1000.00'), findsNWidgets(4));
        // In variant table rows, all 4 show Inherited badge
        expect(find.text('Inherited'), findsNWidgets(4));

        // 6. Change Default Selling Price BEFORE overrides: 1000 -> 1200
        // In Default Pricing section, change retail price to 1200
        await tester.enterText(defaultRetailInput, '1200');
        await tester.pumpAndSettle();

        // Verify all 4 variants automatically updated to 1200.00
        expect(find.text('1200.00'), findsNWidgets(4));
        expect(find.text('Inherited'), findsNWidgets(4));

        // 7. Override behavior: Edit Black / XS price manually to 1500
        final rowPriceFields = find.byWidgetPredicate(
          (w) => w is TextField && w.controller?.text == '1200.00',
        );
        expect(rowPriceFields, findsNWidgets(4));
        await tester.enterText(rowPriceFields.at(0), '1500');
        await tester.pumpAndSettle();

        // Black / XS should now show Custom badge
        expect(find.text('Custom'), findsOneWidget);
        expect(find.text('Inherited'), findsNWidgets(3));

        // 8. Change Default Selling Price again to 1100
        await tester.enterText(defaultRetailInput, '1100');
        await tester.pumpAndSettle();

        // The 3 non-overridden variants update to 1100.00, while Black / XS stays 1500
        expect(find.text('1100.00'), findsNWidgets(3));
        expect(find.text('1500'), findsOneWidget);

        // 9. Reset to default on the overridden row
        final resetBtn = find.byKey(const ValueKey('reset_defaults_Black_XS'));
        expect(resetBtn, findsOneWidget);
        await tester.ensureVisible(resetBtn);
        await tester.tap(resetBtn);
        await tester.pumpAndSettle();

        // All 4 should now be back to default 1100.00 and all Inherited
        expect(find.text('1100.00'), findsNWidgets(4));
        expect(find.text('Inherited'), findsNWidgets(4));
        expect(find.text('Custom'), findsNothing);

        // 10. Override two variants, then use bulk action "Apply Defaults to All Variants"
        final resetRowPriceFields = find.byWidgetPredicate(
          (w) => w is TextField && w.controller?.text == '1100.00',
        );
        expect(resetRowPriceFields, findsNWidgets(4));
        await tester.ensureVisible(resetRowPriceFields.at(0));
        await tester.enterText(resetRowPriceFields.at(0), '1400');
        await tester.enterText(resetRowPriceFields.at(1), '1600');
        await tester.pumpAndSettle();

        expect(find.text('Custom'), findsNWidgets(2));

        final applyAllBtn = find.byKey(const ValueKey('apply_defaults_button'));
        expect(applyAllBtn, findsOneWidget);
        await tester.ensureVisible(applyAllBtn);
        await tester.tap(applyAllBtn);
        await tester.pumpAndSettle();

        // Check confirmation dialog
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Apply Defaults to All Variants'),
          ),
          findsOneWidget,
        );
        expect(
          find.text('This will overwrite 2 custom variant prices. Continue?'),
          findsOneWidget,
        );

        // Tap Continue
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        // Verify all variants restored to default (1100.00) and overrides cleared
        expect(find.text('1100.00'), findsNWidgets(4));
        expect(find.text('Inherited'), findsNWidgets(4));
        expect(find.text('Custom'), findsNothing);
      },
    );
  });
}
