import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/inventory/data/brand_repository.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/presentation/widgets/create_new_product_view.dart';

void main() {
  group('CreateNewProductView Sticky Header Suite', () {
    late BrandRepository brandRepo;
    late CategoryRepository categoryRepo;
    late ProductMediaRepository mediaRepo;
    late ProductRepository productRepo;
    late SupplierRepository supplierRepo;
    late LocationRepository locationRepo;

    setUp(() {
      brandRepo = BrandRepository();
      categoryRepo = CategoryRepository();
      mediaRepo = ProductMediaRepository();
      productRepo = ProductRepository();
      supplierRepo = SupplierRepository();
      locationRepo = LocationRepository();
    });

    Widget buildTestWidget({Size surfaceSize = const Size(1920, 1080)}) {
      return MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: surfaceSize.width,
            height: surfaceSize.height,
            child: CreateNewProductView(
              businessId: 'test_biz_sticky',
              brandRepository: brandRepo,
              categoryRepository: categoryRepo,
              mediaRepository: mediaRepo,
              productRepository: productRepo,
              supplierRepository: supplierRepo,
              locationRepository: locationRepo,
            ),
          ),
        ),
      );
    }

    testWidgets(
      'Header elements remain fixed and visible while form scrolls underneath',
      (tester) async {
        tester.view.physicalSize = const Size(1366, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          buildTestWidget(surfaceSize: const Size(1366, 768)),
        );
        await tester.pumpAndSettle();

        // 1. Initial State: All header elements visible
        expect(find.text('Back'), findsOneWidget);
        expect(find.text('Create New Product'), findsOneWidget);
        expect(
          find.text(
            'Add product details, pricing, and inventory settings to your catalog.',
          ),
          findsOneWidget,
        );
        expect(find.text('Save Draft'), findsOneWidget);
        expect(find.text('Publish Product'), findsOneWidget);

        // Header AnimatedContainer at top offset: border transparent, no shadow
        final animatedContainers = tester
            .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
            .toList();
        final stickyContainer = animatedContainers.firstWhere(
          (c) =>
              (c.decoration as BoxDecoration?)?.color ==
              const Color(0xFFFDFBF7),
        );
        final initialDec = stickyContainer.decoration as BoxDecoration;
        expect(
          (initialDec.border as Border?)?.bottom.color,
          Colors.transparent,
        );
        expect(initialDec.boxShadow?.isEmpty ?? true, isTrue);

        // 2. Scroll the form content down by 300px
        final scrollableFinder = find.byType(SingleChildScrollView);
        expect(scrollableFinder, findsOneWidget);

        await tester.drag(scrollableFinder, const Offset(0, -300));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // 3. Confirm all header items are STILL completely visible and in place
        expect(find.text('Back'), findsOneWidget);
        expect(find.text('Create New Product'), findsOneWidget);
        expect(
          find.text(
            'Add product details, pricing, and inventory settings to your catalog.',
          ),
          findsOneWidget,
        );
        expect(find.text('Save Draft'), findsOneWidget);
        expect(find.text('Publish Product'), findsOneWidget);

        // 4. Confirm subtle warm border and light shadow are activated on scroll
        final scrolledContainer = tester
            .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
            .firstWhere(
              (c) =>
                  (c.decoration as BoxDecoration?)?.color ==
                  const Color(0xFFFDFBF7),
            );
        final scrolledDec = scrolledContainer.decoration as BoxDecoration;
        expect(
          (scrolledDec.border as Border?)?.bottom.color,
          const Color(0xFFE5E7EB),
        );
        expect(scrolledDec.boxShadow?.isNotEmpty, isTrue);
        expect(scrolledDec.boxShadow!.first.blurRadius, 14.0);

        // 5. Scroll back to top (offset 0)
        await tester.drag(scrollableFinder, const Offset(0, 400));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Confirm border and shadow fade away smoothly
        final topContainer = tester
            .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
            .firstWhere(
              (c) =>
                  (c.decoration as BoxDecoration?)?.color ==
                  const Color(0xFFFDFBF7),
            );
        final topDec = topContainer.decoration as BoxDecoration;
        expect((topDec.border as Border?)?.bottom.color, Colors.transparent);
        expect(topDec.boxShadow?.isEmpty ?? true, isTrue);
      },
    );

    testWidgets('Responsive desktop viewports: 1920x1080, 1600x900, 1366x768', (
      tester,
    ) async {
      final resolutions = [
        const Size(1920, 1080),
        const Size(1600, 900),
        const Size(1366, 768),
      ];

      for (final size in resolutions) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(buildTestWidget(surfaceSize: size));
        await tester.pumpAndSettle();

        // Verify Title on Left, Actions on Right
        final titleRect = tester.getRect(find.text('Create New Product'));
        final saveDraftRect = tester.getRect(find.text('Save Draft'));
        final publishRect = tester.getRect(find.text('Publish Product'));

        expect(titleRect.left, lessThan(saveDraftRect.left));
        expect(saveDraftRect.left, lessThan(publishRect.left));
        expect(titleRect.top, isNonNegative);

        // Confirm buttons are horizontally aligned
        expect((saveDraftRect.top - publishRect.top).abs(), lessThan(5.0));
      }

      tester.view.resetPhysicalSize();
    });
  });
}
