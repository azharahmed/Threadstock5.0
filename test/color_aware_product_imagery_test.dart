import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product_image_item.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/domain/services/product_image_resolver.dart';
import 'package:threadstock/features/inventory/presentation/widgets/product_details_view.dart';

void main() {
  setUp(() {
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
  });

  group('THREADSTOCK — COLOR-AWARE PRODUCT IMAGERY TESTS', () {
    const greyColorOptionId = 'col_opt_grey_123';
    const offWhiteColorOptionId = 'col_opt_offwhite_456';
    final now = DateTime(2026, 10, 8);

    final generalPrimaryImage = ProductImageItem(
      id: 'img_general_primary',
      name: 'general_primary.jpg',
      size: 1024,
      createdAt: now,
      remoteUrl: 'https://images.threadstock.com/general_primary.jpg',
      isPrimary: true,
      colorOptionValueId: null,
      sortOrder: 0,
    );

    final generalLifestyleImage = ProductImageItem(
      id: 'img_general_lifestyle',
      name: 'general_lifestyle.jpg',
      size: 1024,
      createdAt: now,
      remoteUrl: 'https://images.threadstock.com/general_lifestyle.jpg',
      isPrimary: false,
      colorOptionValueId: null,
      sortOrder: 1,
    );

    final greyPrimaryImage = ProductImageItem(
      id: 'img_grey_primary',
      name: 'grey_front.jpg',
      size: 1024,
      createdAt: now,
      remoteUrl: 'https://images.threadstock.com/grey_front.jpg',
      colorOptionValueId: greyColorOptionId,
      isPrimary: false,
      isColorPrimary: true,
      sortOrder: 0,
    );

    final greyBackImage = ProductImageItem(
      id: 'img_grey_back',
      name: 'grey_back.jpg',
      size: 1024,
      createdAt: now,
      remoteUrl: 'https://images.threadstock.com/grey_back.jpg',
      colorOptionValueId: greyColorOptionId,
      isPrimary: false,
      isColorPrimary: false,
      sortOrder: 1,
    );

    final offWhitePrimaryImage = ProductImageItem(
      id: 'img_offwhite_primary',
      name: 'offwhite_front.jpg',
      size: 1024,
      createdAt: now,
      remoteUrl: 'https://images.threadstock.com/offwhite_front.jpg',
      colorOptionValueId: offWhiteColorOptionId,
      isPrimary: false,
      isColorPrimary: true,
      sortOrder: 0,
    );

    final offWhiteDetailImage = ProductImageItem(
      id: 'img_offwhite_detail',
      name: 'offwhite_fabric.jpg',
      size: 1024,
      createdAt: now,
      remoteUrl: 'https://images.threadstock.com/offwhite_fabric.jpg',
      colorOptionValueId: offWhiteColorOptionId,
      isPrimary: false,
      isColorPrimary: false,
      sortOrder: 1,
    );

    // =========================================================================
    // ACCEPTANCE CRITERIA 26: Hierarchy & Color Image Inheritance
    // =========================================================================
    test(
      'AC 26: All size variants inherit imagery associated with their color',
      () {
        final List<ProductImageItem> allMedia = [
          generalPrimaryImage,
          generalLifestyleImage,
          greyPrimaryImage,
          greyBackImage,
          offWhitePrimaryImage,
          offWhiteDetailImage,
        ];

        // Grey Variants: XL, XXL
        final greyVariants = [
          const ProductVariant(
            id: 'v_grey_xl',
            productId: 'prod_hoodie',
            sku: 'TS-HOOD-GRY-XL',
            color: 'Grey',
            colorOptionValueId: greyColorOptionId,
            size: 'XL',
          ),
          const ProductVariant(
            id: 'v_grey_xxl',
            productId: 'prod_hoodie',
            sku: 'TS-HOOD-GRY-XXL',
            color: 'Grey',
            colorOptionValueId: greyColorOptionId,
            size: 'XXL',
          ),
        ];

        // Off White Variants: XS, S, M, L, XL, XXL
        final offWhiteSizes = ['XS', 'S', 'M', 'L', 'XL', 'XXL'];
        final offWhiteVariants = offWhiteSizes.map((sz) {
          return ProductVariant(
            id: 'v_offwhite_$sz',
            productId: 'prod_hoodie',
            sku: 'TS-HOOD-OFF-$sz',
            color: 'Off White',
            colorOptionValueId: offWhiteColorOptionId,
            size: sz,
          );
        }).toList();

        // 1. Verify every Grey variant resolves the Grey primary image
        for (final v in greyVariants) {
          final resolvedPrimary =
              ProductImageResolver.resolveVariantPrimaryImage(
                images: allMedia,
                colorOptionValueId: v.colorOptionValueId,
                colorName: v.color,
              );
          expect(resolvedPrimary, isNotNull);
          expect(resolvedPrimary!.id, equals('img_grey_primary'));
          expect(
            resolvedPrimary.remoteUrl,
            equals('https://images.threadstock.com/grey_front.jpg'),
          );

          final resolvedAll = ProductImageResolver.resolveVariantImages(
            images: allMedia,
            colorOptionValueId: v.colorOptionValueId,
            colorName: v.color,
          );
          expect(resolvedAll.length, equals(2));
          expect(resolvedAll[0].id, equals('img_grey_primary'));
          expect(resolvedAll[1].id, equals('img_grey_back'));
        }

        // 2. Verify every Off White variant resolves the Off White primary image
        for (final v in offWhiteVariants) {
          final resolvedPrimary =
              ProductImageResolver.resolveVariantPrimaryImage(
                images: allMedia,
                colorOptionValueId: v.colorOptionValueId,
                colorName: v.color,
              );
          expect(resolvedPrimary, isNotNull);
          expect(resolvedPrimary!.id, equals('img_offwhite_primary'));
          expect(
            resolvedPrimary.remoteUrl,
            equals('https://images.threadstock.com/offwhite_front.jpg'),
          );

          final resolvedAll = ProductImageResolver.resolveVariantImages(
            images: allMedia,
            colorOptionValueId: v.colorOptionValueId,
            colorName: v.color,
          );
          expect(resolvedAll.length, equals(2));
          expect(resolvedAll[0].id, equals('img_offwhite_primary'));
          expect(resolvedAll[1].id, equals('img_offwhite_detail'));
        }

        // 3. Size changes within the same color do NOT change the image
        final offWhiteXsImage = ProductImageResolver.resolveVariantImageUrl(
          images: allMedia,
          colorOptionValueId: offWhiteVariants[0].colorOptionValueId,
          colorName: offWhiteVariants[0].color,
        );
        final offWhiteMImage = ProductImageResolver.resolveVariantImageUrl(
          images: allMedia,
          colorOptionValueId: offWhiteVariants[2].colorOptionValueId,
          colorName: offWhiteVariants[2].color,
        );
        expect(offWhiteXsImage, equals(offWhiteMImage));
      },
    );

    // =========================================================================
    // ACCEPTANCE CRITERIA 27: Deterministic Fallback Behavior
    // =========================================================================
    test(
      'AC 27: If a color has no images, fallback to general primary image deterministically',
      () {
        // Media has General primary and Off White image, but NO Grey image
        final List<ProductImageItem> partialMedia = [
          generalPrimaryImage,
          generalLifestyleImage,
          offWhitePrimaryImage,
        ];

        // Off White resolves its own image
        final offWhiteResolved =
            ProductImageResolver.resolveVariantPrimaryImage(
              images: partialMedia,
              colorOptionValueId: offWhiteColorOptionId,
              colorName: 'Off White',
            );
        expect(offWhiteResolved, isNotNull);
        expect(offWhiteResolved!.id, equals('img_offwhite_primary'));

        // Grey variants must fallback to General primary image
        final greyResolved = ProductImageResolver.resolveVariantPrimaryImage(
          images: partialMedia,
          colorOptionValueId: greyColorOptionId,
          colorName: 'Grey',
        );
        expect(greyResolved, isNotNull);
        expect(greyResolved!.id, equals('img_general_primary'));
        expect(
          greyResolved.remoteUrl,
          equals('https://images.threadstock.com/general_primary.jpg'),
        );

        final greyImages = ProductImageResolver.resolveVariantImages(
          images: partialMedia,
          colorOptionValueId: greyColorOptionId,
          colorName: 'Grey',
        );
        // Fallback returns general images
        expect(greyImages.length, equals(2));
        expect(greyImages[0].id, equals('img_general_primary'));
      },
    );

    // =========================================================================
    // Fallback when NO general primary exists
    // =========================================================================
    test(
      'Requirement 9: Product card without color selection falls back to first color primary if no product primary exists',
      () {
        final List<ProductImageItem> noOverallPrimaryMedia = [
          generalLifestyleImage, // isPrimary: false
          greyPrimaryImage, // isColorPrimary: true
          offWhitePrimaryImage, // isColorPrimary: true
        ];

        final resolved = ProductImageResolver.resolveVariantPrimaryImage(
          images: noOverallPrimaryMedia,
        );
        expect(resolved, isNotNull);
        // Fallback picks first color primary deterministically
        expect(resolved!.id, equals('img_grey_primary'));
      },
    );

    // =========================================================================
    // Fallback when images list is empty
    // =========================================================================
    test('Empty media returns null safely without throwing', () {
      final resolved = ProductImageResolver.resolveVariantPrimaryImage(
        images: const [],
        colorOptionValueId: greyColorOptionId,
      );
      expect(resolved, isNull);

      final resolvedUrl = ProductImageResolver.resolveVariantImageUrl(
        images: const [],
        colorOptionValueId: greyColorOptionId,
      );
      expect(resolvedUrl, isNull);
    });

    // =========================================================================
    // ProductImageItem copyWith tests
    // =========================================================================
    test(
      'ProductImageItem handles colorOptionValueId, isColorPrimary, and clearColor',
      () {
        final item = ProductImageItem(
          id: 'img_test_1',
          name: 'test.jpg',
          size: 1024,
          createdAt: now,
          storagePath: 'products/123/img1.jpg',
        );

        final withColor = item.copyWith(
          colorOptionValueId: 'col_grey_1',
          isColorPrimary: true,
        );
        expect(withColor.colorOptionValueId, equals('col_grey_1'));
        expect(withColor.isColorPrimary, isTrue);

        final cleared = withColor.copyWith(clearColor: true);
        expect(cleared.colorOptionValueId, isNull);
        expect(cleared.isColorPrimary, isFalse);
      },
    );

    // =========================================================================
    // Widget Test: ProductDetailsView Color Switching
    // =========================================================================
    testWidgets(
      'Requirement 13: ProductDetailsView displays color chips and allows switching gallery by color',
      (tester) async {
        final productRepo = ProductRepository();
        final now = DateTime(2026, 10, 8);
        final prod = await productRepo.publishProduct(
          productId: 'prod_color_test',
          businessId: 'biz_color_test',
          name: 'Premium Cotton Hoodie',
          brandId: 'b_1',
          categoryId: 'c_1',
          supplierId: 's_1',
          taxCategory: 'Standard',
          sku: 'TS-HOOD-001',
          retailPriceCents: 249900,
          costPriceCents: 120000,
          images: [
            ProductImageItem(
              id: 'img_gen_1',
              name: 'gen.jpg',
              size: 1024,
              createdAt: now,
              remoteUrl: 'https://images.threadstock.com/general.jpg',
              isPrimary: true,
            ),
            ProductImageItem(
              id: 'img_grey_1',
              name: 'grey.jpg',
              size: 1024,
              createdAt: now,
              colorOptionValueId: 'col_opt_grey',
              remoteUrl: 'https://images.threadstock.com/grey.jpg',
              isColorPrimary: true,
            ),
            ProductImageItem(
              id: 'img_off_1',
              name: 'off.jpg',
              size: 1024,
              createdAt: now,
              colorOptionValueId: 'col_opt_offwhite',
              remoteUrl: 'https://images.threadstock.com/offwhite.jpg',
              isColorPrimary: true,
            ),
          ],
        );

        await productRepo.createVariant(
          productId: prod.id,
          businessId: 'biz_color_test',
          sku: 'TS-HOOD-GRY-XL',
          color: 'Grey',
          colorOptionValueId: 'col_opt_grey',
          size: 'XL',
          costPriceCents: 120000,
          retailPriceCents: 249900,
        );

        await productRepo.createVariant(
          productId: prod.id,
          businessId: 'biz_color_test',
          sku: 'TS-HOOD-OFF-M',
          color: 'Off White',
          colorOptionValueId: 'col_opt_offwhite',
          size: 'M',
          costPriceCents: 120000,
          retailPriceCents: 249900,
        );

        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ProductDetailsView(
                productId: prod.id,
                businessId: 'biz_color_test',
                productRepository: productRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Color selector chips are rendered
        expect(find.text('All'), findsOneWidget);
        expect(find.text('Grey'), findsOneWidget);
        expect(find.text('Off White'), findsOneWidget);

        // Tap Grey chip
        await tester.tap(find.text('Grey'));
        await tester.pumpAndSettle();

        // Tap All chip
        await tester.tap(find.text('All'));
        await tester.pumpAndSettle();
      },
    );
  });
}
