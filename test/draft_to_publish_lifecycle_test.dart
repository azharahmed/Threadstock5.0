import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/inventory/data/brand_repository.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/presentation/pages/inventory_page.dart';
import 'package:threadstock/features/inventory/presentation/widgets/create_new_product_view.dart';

void main() {
  late BrandRepository brandRepo;
  late CategoryRepository categoryRepo;
  late SupplierRepository supplierRepo;
  late ProductRepository productRepo;
  late ProductMediaRepository mediaRepo;

  setUp(() {
    BrandRepository.clearLocalState();
    CategoryRepository.clearLocalState();
    SupplierRepository.clearLocalState();
    ProductRepository.clearLocalState();
    ProductMediaRepository.clearLocalState();
    LocationRepository.clearLocalState();

    AuthorizationService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);

    brandRepo = BrandRepository();
    categoryRepo = CategoryRepository();
    supplierRepo = SupplierRepository();
    mediaRepo = ProductMediaRepository();
    productRepo = ProductRepository(mediaRepository: mediaRepo);
  });

  Future<void> pumpDesktop(WidgetTester tester, Widget widget) async {
    tester.view.physicalSize = const Size(1920, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
    await tester.pumpAndSettle();
  }

  Future<void> populateCompleteFields(
    WidgetTester tester, {
    required String name,
    required String brandName,
    required String categoryName,
    required String supplierName,
    String? price,
    String? cost,
    String? sku,
  }) async {
    // Fill title
    final nameField = find.widgetWithText(TextField, 'Enter product title');
    await tester.enterText(nameField, name);
    await tester.pumpAndSettle();

    // Select Brand
    final brandDropdown = find.text('Select brand');
    if (brandDropdown.evaluate().isNotEmpty) {
      await tester.tap(brandDropdown, warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(find.text(brandName).last, warnIfMissed: false);
      await tester.pumpAndSettle();
    }

    // Select Category
    final categoryDropdown = find.text('Select category');
    if (categoryDropdown.evaluate().isNotEmpty) {
      await tester.tap(categoryDropdown, warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(find.text(categoryName).last, warnIfMissed: false);
      await tester.pumpAndSettle();
    }

    // Select Supplier
    final supplierDropdown = find.text('Select supplier');
    if (supplierDropdown.evaluate().isNotEmpty) {
      await tester.tap(supplierDropdown, warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(find.text(supplierName).last, warnIfMissed: false);
      await tester.pumpAndSettle();
    }

    // Select Tax Category
    final taxDropdown = find.text('Select tax category');
    if (taxDropdown.evaluate().isNotEmpty) {
      await tester.tap(taxDropdown, warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Apparel Standard (12% GST)').last,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
    }

    // Pricing
    final costField = find
        .byWidgetPredicate(
          (w) => w is TextField && w.decoration?.prefixText == '₹ ',
        )
        .first;
    await tester.enterText(costField, cost ?? '500');

    final priceField = find
        .byWidgetPredicate(
          (w) => w is TextField && w.decoration?.prefixText == '₹ ',
        )
        .last;
    await tester.enterText(priceField, price ?? '1200');
    await tester.pumpAndSettle();

    // SKU
    final autoGen = find.widgetWithText(OutlinedButton, 'Auto-generate');
    if (autoGen.evaluate().isNotEmpty) {
      await tester.tap(autoGen);
      await tester.pumpAndSettle();
    }
  }

  group('Draft -> Publish Lifecycle Comprehensive Verification', () {
    testWidgets(
      '1. Save Draft returns & retains product ID, updates page title to Edit Draft and button to Save Changes',
      (tester) async {
        Product? capturedDraft;

        await pumpDesktop(
          tester,
          CreateNewProductView(
            brandRepository: brandRepo,
            categoryRepository: categoryRepo,
            supplierRepository: supplierRepo,
            productRepository: productRepo,
            mediaRepository: mediaRepo,
            onDraftSaved: (prod) => capturedDraft = prod,
          ),
        );

        // Initial UI
        expect(find.text('Create New Product'), findsOneWidget);
        expect(
          find.widgetWithText(OutlinedButton, 'Save Draft'),
          findsOneWidget,
        );

        // Enter product title
        final nameField = find.widgetWithText(TextField, 'Enter product title');
        await tester.enterText(nameField, 'Product1');
        await tester.pumpAndSettle();

        // Tap Save Draft
        await tester.tap(find.widgetWithText(OutlinedButton, 'Save Draft'));
        await tester.pumpAndSettle();

        // Assert draft saved
        expect(find.text('Draft saved'), findsOneWidget);
        expect(capturedDraft, isNotNull);
        expect(capturedDraft!.id, isNotEmpty);
        expect(capturedDraft!.name, 'Product1');
        expect(capturedDraft!.status, 'draft');

        // Verify page title and button changed to reflect editing state
        expect(find.text('Edit Draft'), findsOneWidget);
        expect(
          find.widgetWithText(OutlinedButton, 'Save Changes'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '2. Repeat Save Draft performs UPDATE on same UUID (database row count stays 1)',
      (tester) async {
        await pumpDesktop(
          tester,
          CreateNewProductView(
            brandRepository: brandRepo,
            categoryRepository: categoryRepo,
            supplierRepository: supplierRepo,
            productRepository: productRepo,
            mediaRepository: mediaRepo,
          ),
        );

        // Enter Product1
        final nameField = find.widgetWithText(TextField, 'Enter product title');
        await tester.enterText(nameField, 'Product1');
        await tester.pumpAndSettle();

        // First Save Draft
        await tester.tap(find.widgetWithText(OutlinedButton, 'Save Draft'));
        await tester.pumpAndSettle();

        final productsFirstSave = await productRepo.getProducts();
        expect(productsFirstSave.length, 1);
        final firstId = productsFirstSave.first.id;
        expect(productsFirstSave.first.name, 'Product1');

        // Modify description
        final descField = find.widgetWithText(
          TextField,
          'Add a detailed product description...',
        );
        if (descField.evaluate().isNotEmpty) {
          await tester.enterText(descField, 'Updated description text');
          await tester.pumpAndSettle();
        }

        // Tap Save Changes (subsequent Save Draft)
        final saveChangesBtn = find.widgetWithText(
          OutlinedButton,
          'Save Changes',
        );
        expect(saveChangesBtn, findsOneWidget);
        await tester.tap(saveChangesBtn);
        await tester.pumpAndSettle();

        // Verify row count is still 1 and same UUID is preserved
        final productsSecondSave = await productRepo.getProducts();
        expect(productsSecondSave.length, 1);
        expect(productsSecondSave.first.id, firstId);
        expect(productsSecondSave.first.status, 'draft');
      },
    );

    testWidgets(
      '3. Exact Reproduction: Save Draft -> continue editing on same page -> Publish Product performs UPDATE (row count = 1, same UUID, status = active, NO 23505)',
      (tester) async {
        await brandRepo.createBrand(name: 'Brand Alpha');
        await categoryRepo.createCategory(name: 'Category Alpha');
        await supplierRepo.createSupplier(name: 'Supplier Alpha');

        bool publishSucceeded = false;

        await pumpDesktop(
          tester,
          CreateNewProductView(
            brandRepository: brandRepo,
            categoryRepository: categoryRepo,
            supplierRepository: supplierRepo,
            productRepository: productRepo,
            mediaRepository: mediaRepo,
            onPublishSuccess: (prod) => publishSucceeded = true,
          ),
        );

        // Fill all fields for Product1
        await populateCompleteFields(
          tester,
          name: 'Product1',
          brandName: 'Brand Alpha',
          categoryName: 'Category Alpha',
          supplierName: 'Supplier Alpha',
          price: '1999',
          cost: '999',
        );

        // 1. Save Draft
        await tester.tap(find.widgetWithText(OutlinedButton, 'Save Draft'));
        await tester.pumpAndSettle();

        final draftList = await productRepo.getProducts();
        expect(draftList.length, 1);
        final draftId = draftList.first.id;
        expect(draftList.first.status, 'draft');

        // 2. Continue editing on the same page without navigating away
        // Click Publish Product
        final publishBtn = find.widgetWithText(
          ElevatedButton,
          'Publish Product',
        );
        expect(publishBtn, findsOneWidget);
        await tester.tap(publishBtn);
        await tester.pumpAndSettle();

        // 3. Assert success: row count stays 1, same UUID, status active/published
        final allProducts = await productRepo.getProducts();
        expect(allProducts.length, 1);
        expect(allProducts.first.id, draftId);
        expect(allProducts.first.status, 'active');
        expect(allProducts.first.name, 'Product1');
        expect(publishSucceeded, isTrue);

        // Assert no error snackbars or 23505 duplicate key exceptions
        expect(find.textContaining('duplicate key'), findsNothing);
        expect(find.textContaining('23505'), findsNothing);
      },
    );

    testWidgets(
      '4. Variants and SKUs are safely reconciled without duplicate child records',
      (tester) async {
        final draft = await productRepo.saveDraft(
          name: 'Multi Variant Draft',
          sku: 'BASE-SKU-1',
          retailPriceCents: 120000,
          costPriceCents: 60000,
        );

        final initialVariants = ProductRepository.getFallbackVariants(draft.id);
        expect(initialVariants.length, 1);
        final originalVarId = initialVariants.first.id;

        // Publish existing draft with same SKU
        final published = await productRepo.publishProduct(
          productId: draft.id,
          name: 'Multi Variant Draft',
          brandId: 'brand-1',
          categoryId: 'cat-1',
          supplierId: 'sup-1',
          taxCategory: 'standard',
          sku: 'BASE-SKU-1',
          retailPriceCents: 120000,
          costPriceCents: 60000,
        );

        expect(published.id, draft.id);

        final all = await productRepo.getProducts();
        expect(all.length, 1);

        final variantsAfterPublish = ProductRepository.getFallbackVariants(
          draft.id,
        );
        expect(variantsAfterPublish.length, 1);
        expect(variantsAfterPublish.first.id, originalVarId);
        expect(variantsAfterPublish.first.sku, 'BASE-SKU-1');
      },
    );

    testWidgets(
      '5. Reopen draft test: Inventory -> Draft -> Edit -> Publish Product publishes same UUID',
      (tester) async {
        final brand = await brandRepo.createBrand(name: 'Brand Beta');
        final cat = await categoryRepo.createCategory(name: 'Category Beta');
        final sup = await supplierRepo.createSupplier(name: 'Supplier Beta');

        // Pre-create draft product with complete fields
        final initialDraft = await productRepo.saveDraft(
          name: 'Existing Saved Draft',
          brandId: brand.id,
          categoryId: cat.id,
          supplierId: sup.id,
          taxCategory: 'Apparel Standard (12% GST)',
          sku: 'EX-DRAFT-1',
          retailPriceCents: 250000,
          costPriceCents: 120000,
        );

        bool published = false;

        await pumpDesktop(
          tester,
          CreateNewProductView(
            initialProductId: initialDraft.id,
            brandRepository: brandRepo,
            categoryRepository: categoryRepo,
            supplierRepository: supplierRepo,
            productRepository: productRepo,
            mediaRepository: mediaRepo,
            onPublishSuccess: (prod) => published = true,
          ),
        );

        // Verify title indicates editing existing product
        expect(find.text('Edit Draft'), findsOneWidget);

        // Tap Publish Product
        final publishBtn = find.widgetWithText(
          ElevatedButton,
          'Publish Product',
        );
        await tester.tap(publishBtn);
        await tester.pumpAndSettle();

        expect(published, isTrue);

        final list = await productRepo.getProducts();
        expect(list.length, 1);
        expect(list.first.id, initialDraft.id);
        expect(list.first.status, 'active');
      },
    );

    testWidgets(
      '6. True Duplicate Name Test: creating a brand-new product with existing name maps 23505 to inline Product Name error',
      (tester) async {
        await brandRepo.createBrand(name: 'Brand Gamma');
        await categoryRepo.createCategory(name: 'Category Gamma');
        await supplierRepo.createSupplier(name: 'Supplier Gamma');

        // Pre-create Product1
        await productRepo.saveDraft(name: 'Product1');

        await pumpDesktop(
          tester,
          CreateNewProductView(
            brandRepository: brandRepo,
            categoryRepository: categoryRepo,
            supplierRepository: supplierRepo,
            productRepository: productRepo,
            mediaRepository: mediaRepo,
          ),
        );

        // Try creating another NEW product named Product1 with valid fields
        await populateCompleteFields(
          tester,
          name: 'Product1',
          brandName: 'Brand Gamma',
          categoryName: 'Category Gamma',
          supplierName: 'Supplier Gamma',
          price: '1500',
          cost: '800',
        );

        // Tap Publish Product
        final publishBtn = find.widgetWithText(
          ElevatedButton,
          'Publish Product',
        );
        await tester.tap(publishBtn);
        await tester.pumpAndSettle();

        // Assert inline error message specifically for Product Name
        expect(
          find.text(
            'A product named "Product1" already exists. Choose a different product name.',
          ),
          findsOneWidget,
        );

        // Assert raw generic error or raw 23505 is NOT displayed to user
        expect(find.textContaining('PostgrestException'), findsNothing);
        expect(find.textContaining('23505'), findsNothing);
      },
    );

    testWidgets(
      '7. Double-click protection disables buttons while operation is in flight',
      (tester) async {
        await pumpDesktop(
          tester,
          CreateNewProductView(
            brandRepository: brandRepo,
            categoryRepository: categoryRepo,
            supplierRepository: supplierRepo,
            productRepository: productRepo,
            mediaRepository: mediaRepo,
          ),
        );

        final nameField = find.widgetWithText(TextField, 'Enter product title');
        await tester.enterText(nameField, 'Async Double Click Test');
        await tester.pumpAndSettle();

        // Tap Save Draft
        final saveDraftFinder = find.byKey(
          const Key('create_product_save_draft_button'),
        );
        final publishFinder = find.byKey(
          const Key('create_product_publish_button'),
        );
        expect(saveDraftFinder, findsOneWidget);
        expect(publishFinder, findsOneWidget);

        // Tap twice rapidly
        await tester.tap(saveDraftFinder);
        await tester.tap(saveDraftFinder);
        await tester.pumpAndSettle();

        // Exactly one save executed
        expect(find.text('Draft saved'), findsOneWidget);
        final list = await productRepo.getProducts();
        expect(list.length, 1);
      },
    );

    testWidgets(
      '8. InventoryPage retains session key and synchronizes title on draft save',
      (tester) async {
        String? currentTitle;

        await pumpDesktop(
          tester,
          InventoryPage(
            initialMode: InventoryPageMode.createProduct,
            onTitleChanged: (t) => currentTitle = t,
          ),
        );

        // Form is visible
        expect(find.text('Create New Product'), findsOneWidget);
        final nameField = find.widgetWithText(TextField, 'Enter product title');
        expect(nameField, findsOneWidget);
        await tester.enterText(nameField, 'Session Retained Draft');
        await tester.pumpAndSettle();

        // Save Draft
        await tester.tap(find.widgetWithText(OutlinedButton, 'Save Draft'));
        await tester.pumpAndSettle();

        // Success snackbar
        expect(find.text('Draft saved'), findsOneWidget);

        // Form still retains text without re-initializing/clearing
        expect(find.text('Session Retained Draft'), findsOneWidget);
        expect(find.text('Edit Draft'), findsOneWidget);
        expect(currentTitle, 'Edit Product');
      },
    );
  });
}
