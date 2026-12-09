import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/inventory/data/brand_repository.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';

void main() {
  late CategoryRepository categoryRepo;
  late SupplierRepository supplierRepo;
  late ProductRepository productRepo;
  late ProductMediaRepository mediaRepo;
  late LocationRepository locationRepo;

  setUp(() {
    BrandRepository.clearLocalState();
    CategoryRepository.clearLocalState();
    SupplierRepository.clearLocalState();
    ProductRepository.clearLocalState();
    ProductMediaRepository.clearLocalState();
    LocationRepository.clearLocalState();

    AuthorizationService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);

    categoryRepo = CategoryRepository();
    supplierRepo = SupplierRepository();
    mediaRepo = ProductMediaRepository();
    productRepo = ProductRepository(mediaRepository: mediaRepo);
    locationRepo = LocationRepository();
  });

  Future<void> pumpDesktop(WidgetTester tester, Widget widget) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
    await tester.pumpAndSettle();
  }

  group('ThreadStock Draft Product in Inventory Lifecycle', () {
    testWidgets(
      '1. Draft product shows "Draft" badge, Edit button, and 0 in stock KPIs (NOT Out of Stock)',
      (tester) async {
        // Save a draft product
        final draftProd = await productRepo.saveDraft(
          name: 'Product1 Draft',
          sku: 'SKU-DRAFT-1',
          trackStockLevels: true,
        );

        expect(draftProd.status, 'draft');
        expect(draftProd.isDraft, isTrue);

        String? editedProductId;

        await pumpDesktop(
          tester,
          InventoryProductsView(
            productRepository: productRepo,
            categoryRepository: categoryRepo,
            supplierRepository: supplierRepo,
            locationRepository: locationRepo,
            onEditProduct: (id) => editedProductId = id,
          ),
        );

        // 1. Verify Draft row displays "Product1 Draft"
        expect(find.text('Product1 Draft'), findsOneWidget);

        // 2. Status column must show Draft. Only the KPI card header says 'Out of Stock', row badge does not.
        expect(find.text('Draft'), findsWidgets);
        expect(
          find.text('Out of Stock'),
          findsOneWidget,
        ); // Only KPI card header

        // 3. Edit button is rendered next to the Draft badge
        final editButton = find.text('Edit');
        expect(editButton, findsOneWidget);

        await tester.tap(editButton);
        await tester.pumpAndSettle();
        expect(editedProductId, draftProd.id);

        // 4. Verify stock KPIs: In Stock = 0, Low Stock = 0, Out of Stock = 0
        // Total Styles = 1 (with "0 units total • 1 draft")
        expect(find.text('Total Styles'), findsOneWidget);
        expect(find.text('0 units total • 1 draft'), findsOneWidget);
        expect(find.text('In Stock'), findsOneWidget);
        expect(find.text('Low Stock'), findsOneWidget);
      },
    );

    testWidgets(
      '2. Publishing a draft transitions status to active and reflects real stock (Out of Stock when qty is 0)',
      (tester) async {
        // 1. Create a draft product
        final draftProd = await productRepo.saveDraft(
          name: 'Product1',
          sku: 'SKU-PROD-1',
          trackStockLevels: true,
        );
        expect(draftProd.isDraft, isTrue);

        await pumpDesktop(
          tester,
          InventoryProductsView(
            productRepository: productRepo,
            categoryRepository: categoryRepo,
            supplierRepository: supplierRepo,
            locationRepository: locationRepo,
          ),
        );

        // Should initially show Draft (1 for row, Out of Stock only in KPI card)
        expect(find.text('Product1'), findsOneWidget);
        expect(find.text('Draft'), findsWidgets);
        expect(find.text('Out of Stock'), findsOneWidget);

        // 2. Publish the draft product (quantity is 0)
        final publishedProd = await productRepo.publishProduct(
          productId: draftProd.id,
          name: 'Product1',
          sku: 'SKU-PROD-1',
          brandId: 'brand-1',
          categoryId: 'cat-1',
          supplierId: '00000000-0000-0000-0000-000000000001',
          taxCategory: 'Standard',
          retailPriceCents: 100000,
          costPriceCents: 25000,
          trackStockLevels: true,
          openingStock: 0,
        );

        expect(publishedProd.status, 'active');
        expect(publishedProd.isDraft, isFalse);

        // Re-pump inventory
        await pumpDesktop(
          tester,
          InventoryProductsView(
            key: const ValueKey('reloaded_inv'),
            productRepository: productRepo,
            categoryRepository: categoryRepo,
            supplierRepository: supplierRepo,
            locationRepository: locationRepo,
          ),
        );

        // Now that product is published and quantity is 0, status must be Out of Stock (Row badge + KPI card)
        expect(find.text('Product1'), findsOneWidget);
        expect(find.text('Out of Stock'), findsNWidgets(2));
      },
    );

    testWidgets(
      '3. Draft row exposes Edit Product, Publish Product, and Delete Draft in popup menu',
      (tester) async {
        final draftProd = await productRepo.saveDraft(
          name: 'Draft Accessories',
          sku: 'SKU-ACC-01',
        );
        expect(draftProd.id, isNotEmpty);

        await pumpDesktop(
          tester,
          InventoryProductsView(
            productRepository: productRepo,
            categoryRepository: categoryRepo,
            supplierRepository: supplierRepo,
            locationRepository: locationRepo,
          ),
        );

        // Open 3-dot menu
        final moreMenu = find.byIcon(Icons.more_horiz_rounded).first;
        await tester.tap(moreMenu);
        await tester.pumpAndSettle();

        // Check popup options
        expect(
          find.widgetWithText(PopupMenuItem<String>, 'Edit Product'),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(PopupMenuItem<String>, 'Publish Product'),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(PopupMenuItem<String>, 'Delete Draft'),
          findsOneWidget,
        );

        // Operational options should not be shown for a draft
        expect(
          find.widgetWithText(PopupMenuItem<String>, 'Adjust Stock'),
          findsNothing,
        );
        expect(
          find.widgetWithText(PopupMenuItem<String>, 'Add Variant'),
          findsNothing,
        );
      },
    );
  });
}
