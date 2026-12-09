import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product_image_item.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/domain/services/product_image_resolver.dart';
import 'package:threadstock/features/inventory/presentation/widgets/create_new_product_view.dart';
import 'helpers/test_supabase_harness.dart';

class MockProductMediaRepository extends ProductMediaRepository {
  List<ProductImageItem> mockPickedFiles = [];

  @override
  Future<List<ProductImageItem>> pickImages({bool allowMultiple = true}) async {
    return mockPickedFiles;
  }
}

void main() {
  setUpAll(() async {
    await TestSupabaseHarness.initialize();
  });

  setUp(() {
    CategoryRepository.clearLocalState();
    ProductMediaRepository.clearLocalState();
    LocationRepository.clearLocalState();
  });

  tearDown(() {
    LocationRepository.clearLocalState();
  });

  final dummyBytes = Uint8List.fromList([
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
    0x00,
    0x0D,
    0x49,
    0x48,
    0x44,
    0x52,
    0x00,
    0x00,
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x01,
    0x08,
    0x06,
    0x00,
    0x00,
    0x00,
    0x1F,
    0x15,
    0xC4,
    0x89,
    0x00,
    0x00,
    0x00,
    0x0A,
    0x49,
    0x44,
    0x41,
    0x54,
    0x78,
    0x9C,
    0x63,
    0x00,
    0x01,
    0x00,
    0x00,
    0x05,
    0x00,
    0x01,
    0x0D,
    0x0A,
    0x2D,
    0xB4,
    0x00,
    0x00,
    0x00,
    0x00,
    0x49,
    0x45,
    0x4E,
    0x44,
    0xAE,
    0x42,
    0x60,
    0x82,
  ]);

  Future<void> pumpDesktop(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1920, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: home));
    await tester.pumpAndSettle();
  }

  group('THREADSTOCK 5.0 — PRODUCT IMAGERY INHERITANCE UX & RESOLUTION TESTS', () {
    const blackOptionId = 'opt_val_black_001';
    const whiteOptionId = 'opt_val_white_002';
    final now = DateTime(2026, 10, 10);

    final generalImage = ProductImageItem(
      id: 'img_general_sweater',
      name: 'sweater.jpg',
      size: 2048,
      createdAt: now,
      remoteUrl: 'https://images.threadstock.com/sweater.jpg',
      colorOptionValueId: null,
      isPrimary: true,
      sortOrder: 0,
    );

    final blackCustomImage = ProductImageItem(
      id: 'img_black_sweater',
      name: 'sweater_black.jpg',
      size: 2048,
      createdAt: now,
      remoteUrl: 'https://images.threadstock.com/sweater_black.jpg',
      colorOptionValueId: blackOptionId,
      isPrimary: false,
      isColorPrimary: true,
      sortOrder: 0,
    );

    final whiteCustomImage = ProductImageItem(
      id: 'img_white_sweater',
      name: 'sweater_white.jpg',
      size: 2048,
      createdAt: now,
      remoteUrl: 'https://images.threadstock.com/sweater_white.jpg',
      colorOptionValueId: whiteOptionId,
      isPrimary: false,
      isColorPrimary: true,
      sortOrder: 0,
    );

    // =========================================================================
    // TEST 1: 1 color + 1 size: General image exists, Black image absent
    // → Black / XS resolves General image
    // =========================================================================
    test(
      '1. 1 color + 1 size: Black / XS resolves General primary when Black has no media',
      () {
        final allMedia = [generalImage];

        final variantBlackXs = ProductVariant(
          id: 'var_black_xs',
          productId: 'prod_sweater_1',
          sku: 'SWTR-BLK-XS',
          color: 'Black',
          colorOptionValueId: blackOptionId,
          size: 'XS',
          costPriceCents: 1500,
          retailPriceCents: 3500,
          status: 'active',
          createdAt: now,
          updatedAt: now,
        );

        final resolvedImage = ProductImageResolver.resolveForVariant(
          images: allMedia,
          variant: variantBlackXs,
        );

        expect(resolvedImage, isNotNull);
        expect(resolvedImage!.id, equals(generalImage.id));
        expect(
          resolvedImage.remoteUrl,
          equals('https://images.threadstock.com/sweater.jpg'),
        );
      },
    );

    // =========================================================================
    // TEST 2: 1 color + multiple sizes: Black-specific image exists
    // → every Black size resolves Black image
    // =========================================================================
    test(
      '2. 1 color + multiple sizes: all Black sizes resolve same Black image without duplicate records',
      () {
        final allMedia = [generalImage, blackCustomImage];

        final sizes = ['XS', 'S', 'M', 'L', 'XL'];
        for (final sz in sizes) {
          final variant = ProductVariant(
            id: 'var_black_$sz',
            productId: 'prod_sweater_1',
            sku: 'SWTR-BLK-$sz',
            color: 'Black',
            colorOptionValueId: blackOptionId,
            size: sz,
            costPriceCents: 1500,
            retailPriceCents: 3500,
            status: 'active',
            createdAt: now,
            updatedAt: now,
          );

          final resolvedImage = ProductImageResolver.resolveForVariant(
            images: allMedia,
            variant: variant,
          );

          expect(resolvedImage, isNotNull);
          expect(resolvedImage!.id, equals(blackCustomImage.id));
          expect(resolvedImage.colorOptionValueId, equals(blackOptionId));
        }

        // Exactly 1 Black-specific image row exists, serving all sizes
        final blackImagesCount = allMedia
            .where((img) => img.colorOptionValueId == blackOptionId)
            .length;
        expect(blackImagesCount, equals(1));
      },
    );

    // =========================================================================
    // TEST 3: 2 colors: General exists, Black absent, White custom image
    // → Black uses General, White uses White
    // =========================================================================
    test(
      '3. 2 colors: Black uses General fallback, White uses White custom image',
      () {
        final allMedia = [generalImage, whiteCustomImage];

        final variantBlackXs = ProductVariant(
          id: 'var_black_xs',
          productId: 'prod_sweater_1',
          sku: 'SWTR-BLK-XS',
          color: 'Black',
          colorOptionValueId: blackOptionId,
          size: 'XS',
          costPriceCents: 1500,
          retailPriceCents: 3500,
          status: 'active',
          createdAt: now,
          updatedAt: now,
        );

        final variantWhiteXs = ProductVariant(
          id: 'var_white_xs',
          productId: 'prod_sweater_1',
          sku: 'SWTR-WHT-XS',
          color: 'White',
          colorOptionValueId: whiteOptionId,
          size: 'XS',
          costPriceCents: 1500,
          retailPriceCents: 3500,
          status: 'active',
          createdAt: now,
          updatedAt: now,
        );

        final resolvedBlack = ProductImageResolver.resolveForVariant(
          images: allMedia,
          variant: variantBlackXs,
        );
        final resolvedWhite = ProductImageResolver.resolveForVariant(
          images: allMedia,
          variant: variantWhiteXs,
        );

        expect(resolvedBlack, isNotNull);
        expect(resolvedBlack!.id, equals(generalImage.id));
        expect(
          resolvedBlack.remoteUrl,
          equals('https://images.threadstock.com/sweater.jpg'),
        );

        expect(resolvedWhite, isNotNull);
        expect(resolvedWhite!.id, equals(whiteCustomImage.id));
        expect(
          resolvedWhite.remoteUrl,
          equals('https://images.threadstock.com/sweater_white.jpg'),
        );
      },
    );

    // =========================================================================
    // TEST 4: Delete color-specific media → returns to General fallback
    // =========================================================================
    test(
      '4. Delete color-specific media: variant automatically falls back to General',
      () {
        final mediaList = <ProductImageItem>[generalImage, blackCustomImage];

        final variantBlackXs = ProductVariant(
          id: 'var_black_xs',
          productId: 'prod_sweater_1',
          sku: 'SWTR-BLK-XS',
          color: 'Black',
          colorOptionValueId: blackOptionId,
          size: 'XS',
          costPriceCents: 1500,
          retailPriceCents: 3500,
          status: 'active',
          createdAt: now,
          updatedAt: now,
        );

        // Initially Black resolves Black-specific image
        expect(
          ProductImageResolver.resolveForVariant(
            images: mediaList,
            variant: variantBlackXs,
          )?.id,
          equals(blackCustomImage.id),
        );

        // User deletes the Black-specific image
        mediaList.removeWhere((img) => img.id == blackCustomImage.id);

        // Immediately falls back to General image
        final fallbackImage = ProductImageResolver.resolveForVariant(
          images: mediaList,
          variant: variantBlackXs,
        );
        expect(fallbackImage, isNotNull);
        expect(fallbackImage!.id, equals(generalImage.id));
        expect(fallbackImage.isPrimary, isTrue);
      },
    );

    // =========================================================================
    // TEST 5: Non-variant product → General only
    // =========================================================================
    test(
      '5. Non-variant product: resolves Product Primary from General media only',
      () {
        final allMedia = [generalImage];

        final primary = ProductImageResolver.resolveVariantPrimaryImage(
          images: allMedia,
          colorOptionValueId: null,
        );

        expect(primary, isNotNull);
        expect(primary!.id, equals(generalImage.id));
        expect(primary.colorOptionValueId, isNull);
      },
    );

    // =========================================================================
    // TEST 6: No duplicate product_media rows
    // =========================================================================
    test(
      '6. Verifies no duplicate product_media rows created for visual inheritance',
      () {
        final images = <ProductImageItem>[generalImage];

        // Requesting resolution for 3 different sizes of Black
        final resXs = ProductImageResolver.resolveVariantPrimaryImage(
          images: images,
          colorOptionValueId: blackOptionId,
        );
        final resS = ProductImageResolver.resolveVariantPrimaryImage(
          images: images,
          colorOptionValueId: blackOptionId,
        );
        final resM = ProductImageResolver.resolveVariantPrimaryImage(
          images: images,
          colorOptionValueId: blackOptionId,
        );

        expect(resXs?.id, equals(generalImage.id));
        expect(resS?.id, equals(generalImage.id));
        expect(resM?.id, equals(generalImage.id));

        // The media list count remains exactly 1 — zero duplicates
        expect(images.length, equals(1));
        expect(images.first.id, equals(generalImage.id));
      },
    );

    // =========================================================================
    // TEST 7: WIDGET UX: 1 Color + 1 Size shows 'Inherited' badge & General fallback
    // =========================================================================
    testWidgets(
      '7. UI: 1 variant (Black/XS) shows General (1) and Black (Inherited) — not warning 0',
      (tester) async {
        final mockRepo = MockProductMediaRepository();
        mockRepo.mockPickedFiles = [
          ProductImageItem(
            id: 'mock_gen_1',
            name: 'sweater.jpg',
            size: 1024,
            createdAt: now,
            bytes: dummyBytes,
            isPrimary: true,
            colorOptionValueId: null,
          ),
        ];

        await pumpDesktop(
          tester,
          Scaffold(body: CreateNewProductView(mediaRepository: mockRepo)),
        );

        // 1. Upload 1 General image
        await tester.tap(find.text('Upload general image'));
        await tester.pumpAndSettle();

        // 2. Enable Variants
        final switchFinder = find.byKey(const ValueKey('has_variants_switch'));
        await tester.ensureVisible(switchFinder);
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        // 3. Select Black color
        final blackChip = find.widgetWithText(FilterChip, 'Black');
        await tester.ensureVisible(blackChip);
        await tester.tap(blackChip);
        await tester.pumpAndSettle();

        // 4. Select XS size
        final xsChip = find.widgetWithText(FilterChip, 'XS');
        await tester.ensureVisible(xsChip);
        await tester.tap(xsChip);
        await tester.pumpAndSettle();

        // 5. Generate variants
        final generateBtn = find.byKey(const ValueKey('add_variant_button'));
        await tester.ensureVisible(generateBtn);
        await tester.tap(generateBtn);
        await tester.pumpAndSettle();

        // Verify variant count is strictly 1
        expect(find.text('Configured Variants (1)'), findsOneWidget);
        expect(find.text('Black / XS'), findsOneWidget);

        // Verify Imagery tab state:
        // Scroll back to Product Imagery
        final imageryHeader = find.text('Product Imagery');
        await tester.ensureVisible(imageryHeader);

        // General tab has 1 image
        expect(find.text('General Product Images'), findsOneWidget);
        expect(find.text('1'), findsWidgets);

        // Black tab does NOT show warning '0'
        expect(find.text('Black Images'), findsOneWidget);
        expect(
          find.descendant(
            of: find.widgetWithText(FilterChip, 'Black Images'),
            matching: find.text('Inherited'),
          ),
          findsOneWidget,
        );

        // Tap Black Images tab
        final blackTab = find.text('Black Images');
        await tester.ensureVisible(blackTab);
        await tester.tap(blackTab);
        await tester.pumpAndSettle();

        // Inside Black tab:
        // 1. Explains that General images are currently used
        expect(
          find.textContaining(
            'General product images are currently used for Black',
          ),
          findsOneWidget,
        );
        // 2. Shows visual inheritance pill
        expect(find.text('Using General Product Image'), findsOneWidget);
        expect(find.text('Inherited for Black'), findsOneWidget);
        // 3. Button offers override without duplicate upload
        expect(find.text('Add Black Override Image'), findsOneWidget);
        expect(find.text('Manage General Images'), findsOneWidget);
      },
    );

    // =========================================================================
    // TEST 8: WIDGET UX: Uploading override replaces inherited preview, deleting restores it
    // =========================================================================
    testWidgets(
      '8. UI: Uploading Black override displays Black Primary; deleting restores Inherited',
      (tester) async {
        final mockRepo = MockProductMediaRepository();
        mockRepo.mockPickedFiles = [
          ProductImageItem(
            id: 'mock_gen_1',
            name: 'general.jpg',
            size: 1024,
            createdAt: now,
            bytes: dummyBytes,
            isPrimary: true,
            colorOptionValueId: null,
          ),
        ];

        await pumpDesktop(
          tester,
          Scaffold(body: CreateNewProductView(mediaRepository: mockRepo)),
        );

        // Upload general image
        await tester.tap(find.text('Upload general image'));
        await tester.pumpAndSettle();

        // Enable variants + Select Black
        final switchFinder = find.byKey(const ValueKey('has_variants_switch'));
        await tester.ensureVisible(switchFinder);
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        final blackChip = find.widgetWithText(FilterChip, 'Black');
        await tester.ensureVisible(blackChip);
        await tester.tap(blackChip);
        await tester.pumpAndSettle();

        // Scroll back to Product Imagery and switch to Black Images tab
        final blackTab = find.text('Black Images');
        await tester.ensureVisible(blackTab);
        await tester.tap(blackTab);
        await tester.pumpAndSettle();
        expect(find.text('Using General Product Image'), findsOneWidget);

        // Now prepare mock for Black override image upload
        mockRepo.mockPickedFiles = [
          ProductImageItem(
            id: 'mock_black_custom',
            name: 'black_custom.jpg',
            size: 1024,
            createdAt: now,
            bytes: dummyBytes,
            isColorPrimary: true,
            colorOptionValueId: 'black', // Will be set by view
          ),
        ];

        // Click Add Black Override Image
        await tester.tap(find.text('Add Black Override Image'));
        await tester.pumpAndSettle();

        // Inherited pill should now be gone, replaced by custom Color Primary
        expect(find.text('Using General Product Image'), findsNothing);
        expect(find.text('★ Color Primary'), findsOneWidget);
        expect(
          find.textContaining(
            'Overriding General Product Images for all Black variants',
          ),
          findsOneWidget,
        );

        // Now delete the Black override image
        final deleteIcon = find.byIcon(Icons.delete_outline_rounded);
        expect(deleteIcon, findsOneWidget);
        await tester.tap(deleteIcon);
        await tester.pumpAndSettle();

        // Automatically falls back to General inheritance!
        expect(find.text('Using General Product Image'), findsOneWidget);
        expect(find.text('Inherited for Black'), findsOneWidget);
        expect(find.text('Inherited'), findsOneWidget);
      },
    );

    // =========================================================================
    // TEST 9: WIDGET UX: Non-variant product hides color tabs completely
    // =========================================================================
    testWidgets(
      '9. UI: Non-variant product shows only General Product Images (no color tabs)',
      (tester) async {
        await pumpDesktop(tester, const Scaffold(body: CreateNewProductView()));

        // Variants switch is OFF by default
        expect(find.text('Product Imagery'), findsOneWidget);
        expect(find.text('General Product Images'), findsNothing);
        expect(find.text('Black Images'), findsNothing);
        expect(find.text('No general images yet'), findsOneWidget);
      },
    );
  });
}
