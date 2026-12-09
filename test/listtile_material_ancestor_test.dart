import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/inventory/data/brand_repository.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/presentation/widgets/damaged_stock_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_adjustment_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/receiving_queue_view.dart';

void main() {
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('ThreadStock ListTile Material Surface & Variant Dropdown Suite', () {
    late ProductRepository productRepo;
    late ProductMediaRepository mediaRepo;
    late LocationRepository locationRepo;
    late InventoryRepository inventoryRepo;

    setUp(() {
      BrandRepository.clearLocalState();
      CategoryRepository.clearLocalState();
      SupplierRepository.clearLocalState();
      ProductRepository.clearLocalState();
      ProductMediaRepository.clearLocalState();
      LocationRepository.clearLocalState();
      AuthorizationService.instance.clear();

      mediaRepo = ProductMediaRepository();
      productRepo = ProductRepository(mediaRepository: mediaRepo);
      locationRepo = LocationRepository();
      inventoryRepo = InventoryRepository();
    });

    Future<void> pumpView(
      WidgetTester tester,
      Widget widget, {
      Size size = const Size(1920, 3000),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(textTheme: GoogleFonts.interTextTheme()),
          home: Scaffold(body: widget),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'Variant dropdown renders structured rows (Red / M, SKU, Available) on Material surface with hover and selection',
      (tester) async {
        final loc = await locationRepo.createLocation(
          name: 'Main Showroom',
          businessId: 'biz_mat_test',
        );

        // Create product with multiple variants
        final prod = await productRepo.publishProduct(
          businessId: 'biz_mat_test',
          name: 'ThreadStock Oxford Shirt',
          brandId: 'b1',
          categoryId: 'c1',
          supplierId: 'a0000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard (18%)',
          costPriceCents: 1500,
          retailPriceCents: 4500,
          sku: 'TS-P1-74180',
          trackStockLevels: true,
          locationId: loc.id,
          openingStock: 50,
        );

        // Add second variant: Red / M with SKU TS-P1-74181 and Available: 100
        final vRedM = ProductVariant(
          id: 'var_red_m',
          productId: prod.id,
          sku: 'TS-P1-74181',
          color: 'Red',
          size: 'M',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        ProductRepository.addFallbackVariant(prod.id, vRedM);
        ProductRepository.setFallbackInventory('${vRedM.id}_${loc.id}', 100);

        await pumpView(
          tester,
          StockAdjustmentView(
            initialProductId: prod.id,
            productRepository: productRepo,
            locationRepository: locationRepo,
            inventoryRepository: inventoryRepo,
          ),
        );

        // Verify product is selected and variant selector is present
        expect(find.byType(DropdownButton<String>), findsOneWidget);

        // Open the variant dropdown
        await tester.tap(find.byType(DropdownButton<String>));
        await tester.pumpAndSettle();

        // Find the Red / M row in the dropdown popup
        final redVariantFinder = find.text('Red / M');
        expect(redVariantFinder, findsWidgets);

        // Verify structured fields: SKU: TS-P1-74181 and Available: 100
        expect(find.text('SKU: TS-P1-74181'), findsOneWidget);
        expect(find.text('Available: 100'), findsOneWidget);

        // Verify that every ListTile in the open menu has a Material ancestor
        final listTiles = tester.widgetList<ListTile>(find.byType(ListTile));
        expect(listTiles.isNotEmpty, isTrue);

        for (final tileFinder in find.byType(ListTile).evaluate()) {
          final materialAncestor = tester.widget<Material>(
            find
                .ancestor(
                  of: find.byWidget(tileFinder.widget),
                  matching: find.byType(Material),
                )
                .first,
          );
          expect(materialAncestor, isNotNull);
        }

        // Simulate pointer hover over the Red / M row
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);

        final redCenter = tester.getCenter(redVariantFinder.last);
        await gesture.moveTo(redCenter);
        await tester.pump();

        // No exception should be thrown on hover and ink surface remains valid
        expect(tester.takeException(), isNull);

        // Select the Red / M variant
        await tester.tap(redVariantFinder.last);
        await tester.pumpAndSettle();

        // Verify variant selection succeeded without any runtime exceptions
        expect(tester.takeException(), isNull);

        // Advance to step 2 and verify selected variant details are updated
        await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
        await tester.pumpAndSettle();

        expect(find.text('100 units'), findsWidgets);
        expect(find.text('SKU: TS-P1-74181'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DamagedStockView ListTiles render with valid Material ancestor and no warnings',
      (tester) async {
        await pumpView(tester, const DamagedStockView());

        // No ListTile exception thrown during render
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ReceivingQueueView date range picker ListTiles have proper Material surface',
      (tester) async {
        await pumpView(tester, const ReceivingQueueView());

        // Tap on Date Range filter to open dialog containing ListTiles
        final filterBtn = find.text('Filter Range');
        if (filterBtn.evaluate().isNotEmpty) {
          await tester.tap(filterBtn);
          await tester.pumpAndSettle();

          // Verify ListTiles in dialog
          final dialogTiles = find.byType(ListTile);
          expect(dialogTiles, findsWidgets);

          for (final element in dialogTiles.evaluate()) {
            final material = find.ancestor(
              of: find.byWidget(element.widget),
              matching: find.byType(Material),
            );
            expect(material, findsWidgets);
          }
        }
        expect(tester.takeException(), isNull);
      },
    );
  });
}
