import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/inventory/data/brand_repository.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/presentation/widgets/create_new_product_view.dart';

void main() {
  setUp(() async {
    ProductRepository.clearLocalState();
    BrandRepository.clearLocalState();
    CategoryRepository.clearLocalState();
    SupplierRepository.clearLocalState();
    LocationRepository.clearLocalState();
    AuthorizationService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);

    final locationRepo = LocationRepository();
    await locationRepo.createLocation(
      name: 'Main Showroom',
      businessId: 'biz_fashion',
    );
  });

  Widget buildTestWidget() {
    return const MaterialApp(
      home: Scaffold(body: CreateNewProductView(businessId: 'biz_fashion')),
    );
  }

  testWidgets(
    '1. "Add Variant" button: exists with correct label, icon, and orange styling',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // Enable variants switch
      final hasVariantsSwitch = find.byKey(
        const ValueKey('has_variants_switch'),
      );
      expect(hasVariantsSwitch, findsOneWidget);
      await tester.tap(hasVariantsSwitch);
      await tester.pumpAndSettle();

      // Verify button is named "Add Variant" (and NOT "Generate Variants")
      final addVariantBtn = find.widgetWithText(ElevatedButton, 'Add Variant');
      expect(addVariantBtn, findsOneWidget);
      expect(find.text('Generate Variants'), findsNothing);

      // Verify orange primary button styling (Color 0xFFB45309)
      final btnWidget = tester.widget<ElevatedButton>(addVariantBtn);
      expect(
        btnWidget.style?.backgroundColor?.resolve({}),
        equals(const Color(0xFFB45309)),
      );
    },
  );

  testWidgets(
    '2 & 3. Six standard sizes (XS, S, M, L, XL, XXL) fit simultaneously on desktop without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 2500);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // Enable variants
      await tester.tap(find.byKey(const ValueKey('has_variants_switch')));
      await tester.pumpAndSettle();

      // Select Color: Beige
      await tester.tap(find.widgetWithText(FilterChip, 'Beige'));
      await tester.pumpAndSettle();

      // Select 6 standard sizes: XS, S, M, L, XL, XXL
      for (final s in ['XS', 'S', 'M', 'L', 'XL', 'XXL']) {
        await tester.tap(find.widgetWithText(FilterChip, s));
        await tester.pumpAndSettle();
      }

      // Tap "Add Variant"
      await tester.tap(find.widgetWithText(ElevatedButton, 'Add Variant'));
      await tester.pumpAndSettle();

      // Verify all 6 sizes are rendered in the matrix simultaneously
      for (final s in ['XS', 'S', 'M', 'L', 'XL', 'XXL']) {
        expect(find.text(s), findsWidgets);
      }

      // Verify Beige color label is rendered
      expect(find.text('Beige'), findsWidgets);

      // Verify NO overflow cue message is displayed because everything fits
      expect(
        find.textContaining('sizes selected • Scroll to view all'),
        findsNothing,
      );

      // Verify matrix cells for Beige / all 6 sizes are present and editable
      for (final s in ['XS', 'S', 'M', 'L', 'XL', 'XXL']) {
        expect(find.byKey(ValueKey('matrix_stock_Beige_$s')), findsOneWidget);
      }
    },
  );

  testWidgets(
    '4. Standard apparel size ordering is preserved (XS, S, M, L, XL, XXL)',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 2500);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('has_variants_switch')));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilterChip, 'Black'));
      await tester.pumpAndSettle();

      // Tap sizes in non-sorted or reverse order: XXL, S, M, XL, XS, L
      for (final s in ['XXL', 'S', 'M', 'XL', 'XS', 'L']) {
        await tester.tap(find.widgetWithText(FilterChip, s));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.widgetWithText(ElevatedButton, 'Add Variant'));
      await tester.pumpAndSettle();

      // Verify cells appear in standard logical order horizontally
      final xsPos = tester.getTopLeft(
        find.byKey(const ValueKey('matrix_stock_Black_XS')),
      );
      final sPos = tester.getTopLeft(
        find.byKey(const ValueKey('matrix_stock_Black_S')),
      );
      final mPos = tester.getTopLeft(
        find.byKey(const ValueKey('matrix_stock_Black_M')),
      );
      final lPos = tester.getTopLeft(
        find.byKey(const ValueKey('matrix_stock_Black_L')),
      );
      final xlPos = tester.getTopLeft(
        find.byKey(const ValueKey('matrix_stock_Black_XL')),
      );
      final xxlPos = tester.getTopLeft(
        find.byKey(const ValueKey('matrix_stock_Black_XXL')),
      );

      expect(xsPos.dx < sPos.dx, isTrue);
      expect(sPos.dx < mPos.dx, isTrue);
      expect(mPos.dx < lPos.dx, isTrue);
      expect(lPos.dx < xlPos.dx, isTrue);
      expect(xlPos.dx < xxlPos.dx, isTrue);
    },
  );

  testWidgets(
    '5, 6, 7 & 8. Large size sets trigger horizontal overflow with cues, sticky color column, and chevron navigation',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 2500);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('has_variants_switch')));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilterChip, 'Black'));
      await tester.pumpAndSettle();

      // Add custom sizes: XXS, XXXL, 4XL, 5XL
      final customSizeInput = find.widgetWithText(
        TextField,
        'Add custom size (e.g. 42 or 32W/34L)',
      );
      for (final cs in ['XXS', 'XXXL', '4XL', '5XL']) {
        await tester.enterText(customSizeInput, cs);
        await tester.tap(find.widgetWithText(OutlinedButton, '+ Add Size'));
        await tester.pumpAndSettle();
      }

      // Select all 10 sizes: XXS, XS, S, M, L, XL, XXL, XXXL, 4XL, 5XL
      for (final s in [
        'XXS',
        'XS',
        'S',
        'M',
        'L',
        'XL',
        'XXL',
        'XXXL',
        '4XL',
        '5XL',
      ]) {
        final chip = find.widgetWithText(FilterChip, s);
        if (!tester.widget<FilterChip>(chip).selected) {
          await tester.tap(chip);
          await tester.pumpAndSettle();
        }
      }

      await tester.tap(find.widgetWithText(ElevatedButton, 'Add Variant'));
      await tester.pumpAndSettle();

      // 10 sizes on 1000px viewport will overflow
      expect(
        find.textContaining('10 sizes selected • Scroll to view all →'),
        findsOneWidget,
      );

      // Verify chevron navigation buttons exist
      expect(
        find.byKey(const ValueKey('matrix_scroll_left_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('matrix_scroll_right_btn')),
        findsOneWidget,
      );

      // Verify sticky color column remains visible
      expect(find.text('Black'), findsWidgets);
      expect(find.text('Color \\ Size'), findsOneWidget);

      // Scroll right using chevron
      await tester.tap(find.byKey(const ValueKey('matrix_scroll_right_btn')));
      await tester.pumpAndSettle();

      // Color column must still be visible after scroll!
      expect(find.text('Black'), findsWidgets);
      expect(find.text('Color \\ Size'), findsOneWidget);
    },
  );

  testWidgets(
    '10 & 11. Cell UX: opening stock input, disable and enable controls work correctly',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 2500);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('has_variants_switch')));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilterChip, 'White'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilterChip, 'M'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Add Variant'));
      await tester.pumpAndSettle();

      // Enter quantity 1000 in matrix cell
      final stockField = find.byKey(const ValueKey('matrix_stock_White_M'));
      expect(stockField, findsOneWidget);
      await tester.enterText(stockField, '1000');
      await tester.pumpAndSettle();

      // Verify rule summary reflects 1000 opening units
      expect(
        find.textContaining('1 variants will be created • 1000 opening units'),
        findsOneWidget,
      );

      // Disable variant White / M
      await tester.tap(find.byKey(const ValueKey('disable_matrix_White_M')));
      await tester.pumpAndSettle();

      // Verify enable control appears
      final enableBtn = find.byKey(const ValueKey('enable_matrix_White_M'));
      expect(enableBtn, findsOneWidget);

      // Click to re-enable
      await tester.tap(enableBtn);
      await tester.pumpAndSettle();

      // Verify cell is enabled again
      expect(
        find.byKey(const ValueKey('matrix_stock_White_M')),
        findsOneWidget,
      );
    },
  );
}
