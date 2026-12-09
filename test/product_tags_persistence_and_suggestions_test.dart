import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/inventory/data/brand_repository.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/presentation/widgets/create_new_product_view.dart';

void main() {
  late BrandRepository brandRepo;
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

    brandRepo = BrandRepository();
    categoryRepo = CategoryRepository();
    supplierRepo = SupplierRepository();
    mediaRepo = ProductMediaRepository();
    productRepo = ProductRepository(mediaRepository: mediaRepo);
    locationRepo = LocationRepository();
  });

  Future<void> pumpDesktop(WidgetTester tester, Widget widget) async {
    tester.view.physicalSize = const Size(1920, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
    await tester.pumpAndSettle();
  }

  group('Product Model & Tag Normalization', () {
    test(
      'Product.fromJson parses List of tags and normalizes case-insensitively',
      () {
        final json = {
          'id': 'p1',
          'business_id': 'biz_1',
          'name': 'Test Product',
          'tags': ['Summer', ' summer ', 'SUMMER', 'Formal', ''],
        };
        final prod = Product.fromJson(json);
        expect(prod.tags, equals(['Summer', 'Formal']));
      },
    );

    test(
      'Product.fromJson handles PostgreSQL text array string representation',
      () {
        final json = {
          'id': 'p2',
          'business_id': 'biz_1',
          'name': 'Array String Product',
          'tags': '{summer,formal,blazer}',
        };
        final prod = Product.fromJson(json);
        expect(prod.tags, equals(['summer', 'formal', 'blazer']));
      },
    );

    test(
      'ProductRepository.normalizeTags enforces trimming, deduplication, and max limit',
      () {
        final normalized = ProductRepository.normalizeTags([
          '  Summer  ',
          'summer',
          'SUMMER',
          '   ',
          'Formal',
          'Cotton',
        ]);
        expect(normalized, equals(['Summer', 'Formal', 'Cotton']));
      },
    );
  });

  group('ProductRepository Tag Persistence', () {
    test('saveDraft persists tags on create and update', () async {
      final draft = await productRepo.saveDraft(
        businessId: 'biz_a',
        name: 'Draft Blazer',
        tags: ['Formal', 'Blazer', 'Premium'],
      );

      expect(draft.tags, equals(['Formal', 'Blazer', 'Premium']));

      // Reopen / get product details
      final fetched = await productRepo.getProduct(draft.id);
      expect(fetched, isNotNull);
      expect(fetched!.tags, equals(['Formal', 'Blazer', 'Premium']));

      // Update draft with modified tags
      final updatedDraft = await productRepo.saveDraft(
        productId: draft.id,
        businessId: 'biz_a',
        name: 'Draft Blazer Updated',
        tags: ['Formal', 'Blazer', 'Silk'],
      );
      expect(updatedDraft.tags, equals(['Formal', 'Blazer', 'Silk']));

      final refetched = await productRepo.getProduct(draft.id);
      expect(refetched!.tags, equals(['Formal', 'Blazer', 'Silk']));
    });

    test('publishProduct persists tags on active products', () async {
      final brand = await brandRepo.createBrand(
        businessId: 'biz_a',
        name: 'Test Brand',
      );
      final category = await categoryRepo.createCategory(
        businessId: 'biz_a',
        name: 'Test Category',
      );
      final supplier = await supplierRepo.createSupplier(
        businessId: 'biz_a',
        name: 'Test Supplier',
      );

      final published = await productRepo.publishProduct(
        businessId: 'biz_a',
        name: 'Published Shirt',
        brandId: brand.id,
        categoryId: category.id,
        supplierId: supplier.id,
        taxCategory: 'Standard',
        sku: 'TS-SHIRT-001',
        costPriceCents: 1000,
        retailPriceCents: 2500,
        tags: ['Casual', 'Summer', 'Linen'],
      );

      expect(published.tags, equals(['Casual', 'Summer', 'Linen']));

      final details = await productRepo.getProductDetails(published.id);
      final fetchedProd = details?['product'] as Product?;
      expect(fetchedProd, isNotNull);
      expect(fetchedProd!.tags, equals(['Casual', 'Summer', 'Linen']));
    });

    test('updateProduct updates tags in database', () async {
      final draft = await productRepo.saveDraft(
        businessId: 'biz_a',
        name: 'Initial Product',
        tags: ['OldTag'],
      );

      final updated = await productRepo.updateProduct(
        draft.copyWith(tags: ['NewTag1', 'NewTag2']),
      );

      expect(updated.tags, equals(['NewTag1', 'NewTag2']));
      final refetched = await productRepo.getProduct(draft.id);
      expect(refetched!.tags, equals(['NewTag1', 'NewTag2']));
    });
  });

  group('Most-Used Tag Suggestions & Business Scoping', () {
    test(
      'Calculates most used tags ordered by usage count desc and tag name asc',
      () async {
        // Product A: Formal, Premium
        await productRepo.saveDraft(
          businessId: 'biz_1',
          name: 'Product A',
          tags: ['Formal', 'Premium'],
        );

        // Product B: Formal, Summer
        await productRepo.saveDraft(
          businessId: 'biz_1',
          name: 'Product B',
          tags: ['Formal', 'Summer'],
        );

        // Product C: Formal, Summer, Cotton
        await productRepo.saveDraft(
          businessId: 'biz_1',
          name: 'Product C',
          tags: ['Formal', 'Summer', 'Cotton'],
        );

        // Product for another business: Winter (should NOT leak)
        await productRepo.saveDraft(
          businessId: 'biz_2',
          name: 'Product X',
          tags: ['Winter', 'Formal'],
        );

        final suggestionsBiz1 = await productRepo.getMostUsedTags(
          businessId: 'biz_1',
        );
        // Formal: 3, Summer: 2, Cotton: 1, Premium: 1 (Cotton < Premium alphabetically)
        expect(
          suggestionsBiz1,
          equals(['Formal', 'Summer', 'Cotton', 'Premium']),
        );
        expect(suggestionsBiz1.contains('Winter'), isFalse);

        final suggestionsBiz2 = await productRepo.getMostUsedTags(
          businessId: 'biz_2',
        );
        expect(suggestionsBiz2, equals(['Formal', 'Winter']));
        expect(suggestionsBiz2.contains('Summer'), isFalse);
      },
    );

    test('Empty state when no tags exist in the business', () async {
      final suggestions = await productRepo.getMostUsedTags(
        businessId: 'empty_biz',
      );
      expect(suggestions, isEmpty);
    });
  });

  group('CreateNewProductView Workspace Tags UI', () {
    testWidgets(
      'Empty state shows "+ Add Tag" without empty "Most used" heading',
      (tester) async {
        await pumpDesktop(
          tester,
          CreateNewProductView(
            businessId: 'biz_new',
            productRepository: productRepo,
            brandRepository: brandRepo,
            categoryRepository: categoryRepo,
            supplierRepository: supplierRepo,
            locationRepository: locationRepo,
          ),
        );

        expect(find.text('Workspace Tags'), findsOneWidget);
        expect(
          find.text('+ Add Tag'),
          findsNothing,
        ); // Text is 'Add Tag' with plus icon
        expect(find.text('Add Tag'), findsOneWidget);
        expect(find.text('Most used'), findsNothing);
      },
    );

    testWidgets('Brand new product shows Most used suggestions from business', (
      tester,
    ) async {
      // Seed business tags
      await productRepo.saveDraft(
        businessId: 'biz_styled',
        name: 'P1',
        tags: ['Summer', 'Formal'],
      );
      await productRepo.saveDraft(
        businessId: 'biz_styled',
        name: 'P2',
        tags: ['Summer', 'Cotton'],
      );

      await pumpDesktop(
        tester,
        CreateNewProductView(
          businessId: 'biz_styled',
          productRepository: productRepo,
          brandRepository: brandRepo,
          categoryRepository: categoryRepo,
          supplierRepository: supplierRepo,
          locationRepository: locationRepo,
        ),
      );

      expect(find.text('Workspace Tags'), findsOneWidget);
      expect(find.text('Most used'), findsOneWidget);
      expect(find.text('Summer'), findsOneWidget);
      expect(find.text('Cotton'), findsOneWidget);
      expect(find.text('Formal'), findsOneWidget);

      // Clicking suggestion chip adds it and removes it from suggestions
      await tester.tap(find.text('Summer'));
      await tester.pumpAndSettle();

      // Now Summer is selected (with close icon)
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      // Summer is no longer in suggestions list (only selected chip)
      expect(find.text('Summer'), findsOneWidget);

      // Other suggestions remain
      expect(find.text('Cotton'), findsOneWidget);
      expect(find.text('Formal'), findsOneWidget);

      // Removing Summer makes it reappear in suggestions
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.close_rounded), findsNothing);
      expect(find.text('Summer'), findsOneWidget);
    });

    testWidgets(
      'Edit Product loads existing tags and excludes them from suggestions',
      (tester) async {
        // Seed existing product with tags
        final existing = await productRepo.saveDraft(
          businessId: 'biz_edit',
          name: 'Existing Blazer',
          tags: ['formal', 'blazer'],
        );

        // Another product with summer & formal
        await productRepo.saveDraft(
          businessId: 'biz_edit',
          name: 'Other Product',
          tags: ['summer', 'formal', 'workwear'],
        );

        await pumpDesktop(
          tester,
          CreateNewProductView(
            businessId: 'biz_edit',
            initialProductId: existing.id,
            productRepository: productRepo,
            brandRepository: brandRepo,
            categoryRepository: categoryRepo,
            supplierRepository: supplierRepo,
            locationRepository: locationRepo,
          ),
        );

        // Both existing tags should be rendered as selected chips with close icons
        expect(find.text('formal'), findsOneWidget);
        expect(find.text('blazer'), findsOneWidget);
        expect(find.byIcon(Icons.close_rounded), findsNWidgets(2));

        // Suggestions should NOT repeat formal or blazer
        expect(find.text('Most used'), findsOneWidget);
        expect(find.text('summer'), findsOneWidget);
        expect(find.text('workwear'), findsOneWidget);
        // 'blazer' should only appear once (in selected chips, not in suggestions)
        expect(find.text('blazer'), findsOneWidget);
      },
    );

    testWidgets('Adding custom tag via dialog works and normalizes', (
      tester,
    ) async {
      await pumpDesktop(
        tester,
        CreateNewProductView(
          businessId: 'biz_custom',
          productRepository: productRepo,
          brandRepository: brandRepo,
          categoryRepository: categoryRepo,
          supplierRepository: supplierRepo,
          locationRepository: locationRepo,
        ),
      );

      // Tap Add Tag button
      await tester.tap(find.text('Add Tag'));
      await tester.pumpAndSettle();

      expect(find.text('Add Workspace Tag'), findsOneWidget);

      // Enter custom tag
      await tester.enterText(find.byType(TextField).last, '  Capsule 2026  ');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Add Tag'));
      await tester.pumpAndSettle();

      // Tag added and trimmed
      expect(find.text('Capsule 2026'), findsOneWidget);
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    });
  });
}
