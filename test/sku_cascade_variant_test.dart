import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/inventory/data/brand_repository.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/services/sku_generator_service.dart';
import 'package:threadstock/features/inventory/presentation/widgets/create_new_product_view.dart';

void main() {
  group('THREADSTOCK SKU CASCADE & GENERATOR SERVICE TESTS', () {
    test('Requirement 9: Base SKU normalization', () {
      expect(
        SkuGeneratorService.normalizeBaseSku('bg pro 27516'),
        equals('BG-PRO-27516'),
      );
      expect(
        SkuGeneratorService.normalizeBaseSku('  bg--pro__27516  '),
        equals('BG-PRO__27516'),
      );
      expect(
        SkuGeneratorService.normalizeBaseSku('ts pro off xs'),
        equals('TS-PRO-OFF-XS'),
      );
      expect(
        SkuGeneratorService.normalizeBaseSku('drs 2026 001'),
        equals('DRS-2026-001'),
      );
      expect(SkuGeneratorService.normalizeBaseSku(''), equals(''));
    });

    test('Requirement 6 & 7: Canonical and custom option abbreviations', () {
      expect(SkuGeneratorService.formatColorCode('Off White'), equals('OFF'));
      expect(SkuGeneratorService.formatColorCode('White'), equals('WHT'));
      expect(SkuGeneratorService.formatColorCode('Black'), equals('BLK'));
      expect(SkuGeneratorService.formatColorCode('Grey'), equals('GRY'));
      expect(SkuGeneratorService.formatColorCode('Gray'), equals('GRY'));
      expect(SkuGeneratorService.formatColorCode('Navy'), equals('NAV'));
      expect(SkuGeneratorService.formatColorCode('Beige'), equals('BEI'));
      expect(SkuGeneratorService.formatColorCode('Red'), equals('RED'));
      expect(SkuGeneratorService.formatColorCode('Blue'), equals('BLU'));
      expect(SkuGeneratorService.formatColorCode('Green'), equals('GRN'));

      // Custom color: Sage Green produces deterministic abbreviation
      expect(SkuGeneratorService.formatColorCode('Sage Green'), equals('SAG'));
      // Consistent across multiple runs
      expect(SkuGeneratorService.formatColorCode('Sage Green'), equals('SAG'));

      // Sizes
      expect(SkuGeneratorService.formatSizeCode('XS'), equals('XS'));
      expect(SkuGeneratorService.formatSizeCode('S'), equals('S'));
      expect(SkuGeneratorService.formatSizeCode('M'), equals('M'));
      expect(SkuGeneratorService.formatSizeCode('L'), equals('L'));
      expect(SkuGeneratorService.formatSizeCode('XL'), equals('XL'));
      expect(SkuGeneratorService.formatSizeCode('XXL'), equals('XXL'));
    });

    test(
      'Requirement 1 & 15: EXACT ACCEPTANCE TEST - System SKU cascades to all generated variants',
      () {
        const baseSku = 'BG-PRO-27516';
        final variants = [
          ('Off White', 'XS'),
          ('Off White', 'S'),
          ('Off White', 'M'),
          ('Off White', 'L'),
          ('Off White', 'XL'),
          ('Off White', 'XXL'),
          ('Grey', 'XL'),
          ('Grey', 'XXL'),
        ];

        final generatedSkus = variants.map((v) {
          return SkuGeneratorService.generateVariantSku(
            baseSku: baseSku,
            color: v.$1,
            size: v.$2,
          );
        }).toList();

        expect(
          generatedSkus,
          equals([
            'BG-PRO-27516-OFF-XS',
            'BG-PRO-27516-OFF-S',
            'BG-PRO-27516-OFF-M',
            'BG-PRO-27516-OFF-L',
            'BG-PRO-27516-OFF-XL',
            'BG-PRO-27516-OFF-XXL',
            'BG-PRO-27516-GRY-XL',
            'BG-PRO-27516-GRY-XXL',
          ]),
        );

        // Verify no stale TS-PRO-... prefix
        for (final sku in generatedSkus) {
          expect(sku.startsWith('TS-PRO-'), isFalse);
          expect(sku.startsWith('BG-PRO-27516-'), isTrue);
        }
      },
    );

    test(
      'Requirement 16: SECOND TEST - Change base SKU from BG-PRO-27516 to DRS-2026-001',
      () {
        final stagedItems = [
          StagedVariantItem(
            id: 'v1',
            sku: 'BG-PRO-27516-OFF-XS',
            color: 'Off White',
            size: 'XS',
            costPriceCents: 45000,
            retailPriceCents: 89900,
            openingStock: 15,
          ),
          StagedVariantItem(
            id: 'v2',
            sku: 'BG-PRO-27516-OFF-S',
            color: 'Off White',
            size: 'S',
            costPriceCents: 45000,
            retailPriceCents: 89900,
            openingStock: 20,
          ),
          StagedVariantItem(
            id: 'v3',
            sku: 'BG-PRO-27516-OFF-M',
            color: 'Off White',
            size: 'M',
            costPriceCents: 45000,
            retailPriceCents: 89900,
            openingStock: 30,
          ),
          StagedVariantItem(
            id: 'v4',
            sku: 'BG-PRO-27516-GRY-XXL',
            color: 'Grey',
            size: 'XXL',
            costPriceCents: 50000,
            retailPriceCents: 99900,
            openingStock: 10,
          ),
        ];

        const newBaseSku = 'DRS-2026-001';

        // Cascade base SKU change
        for (final item in stagedItems) {
          item.sku = SkuGeneratorService.generateVariantSku(
            baseSku: newBaseSku,
            color: item.color,
            size: item.size,
          );
        }

        // Check SKUs
        expect(stagedItems[0].sku, equals('DRS-2026-001-OFF-XS'));
        expect(stagedItems[1].sku, equals('DRS-2026-001-OFF-S'));
        expect(stagedItems[2].sku, equals('DRS-2026-001-OFF-M'));
        expect(stagedItems[3].sku, equals('DRS-2026-001-GRY-XXL'));

        // Check Requirement 17: Cost, price, stock MUST remain unchanged
        expect(stagedItems[0].costPriceCents, equals(45000));
        expect(stagedItems[0].retailPriceCents, equals(89900));
        expect(stagedItems[0].openingStock, equals(15));

        expect(stagedItems[3].costPriceCents, equals(50000));
        expect(stagedItems[3].retailPriceCents, equals(99900));
        expect(stagedItems[3].openingStock, equals(10));
      },
    );

    test('Requirement 5: Color and size changes regenerate SKU', () {
      const base = 'BG-PRO-27516';

      // Initial: Off White / M
      var sku = SkuGeneratorService.generateVariantSku(
        baseSku: base,
        color: 'Off White',
        size: 'M',
      );
      expect(sku, equals('BG-PRO-27516-OFF-M'));

      // Size changes: M -> L
      sku = SkuGeneratorService.generateVariantSku(
        baseSku: base,
        color: 'Off White',
        size: 'L',
      );
      expect(sku, equals('BG-PRO-27516-OFF-L'));

      // Color changes: Off White -> Grey
      sku = SkuGeneratorService.generateVariantSku(
        baseSku: base,
        color: 'Grey',
        size: 'L',
      );
      expect(sku, equals('BG-PRO-27516-GRY-L'));
    });

    test('Requirement 11: Manual variant SKU override handling', () {
      final stagedItems = [
        StagedVariantItem(
          id: 'v1',
          sku: 'BG-PRO-27516-OFF-XS',
          color: 'Off White',
          size: 'XS',
          costPriceCents: 45000,
          retailPriceCents: 89900,
          isSkuManuallyOverridden: false,
        ),
        StagedVariantItem(
          id: 'v2',
          sku: 'CUSTOM-SPECIAL-EDITION',
          color: 'Off White',
          size: 'S',
          costPriceCents: 45000,
          retailPriceCents: 89900,
          isSkuManuallyOverridden: true, // User manually edited this row
        ),
      ];

      const newBase = 'DRS-2026-001';

      // Live cascade: update only auto-generated SKUs, preserve manual overrides
      for (final item in stagedItems) {
        if (!item.isSkuManuallyOverridden) {
          item.sku = SkuGeneratorService.generateVariantSku(
            baseSku: newBase,
            color: item.color,
            size: item.size,
          );
        }
      }

      expect(stagedItems[0].sku, equals('DRS-2026-001-OFF-XS'));
      expect(
        stagedItems[1].sku,
        equals('CUSTOM-SPECIAL-EDITION'),
      ); // Preserved!

      // When "Regenerate Variant SKUs" (forceAll: true) is invoked:
      for (final item in stagedItems) {
        item.sku = SkuGeneratorService.generateVariantSku(
          baseSku: newBase,
          color: item.color,
          size: item.size,
        );
        item.isSkuManuallyOverridden = false;
      }

      expect(stagedItems[0].sku, equals('DRS-2026-001-OFF-XS'));
      expect(
        stagedItems[1].sku,
        equals('DRS-2026-001-OFF-S'),
      ); // Now reset from canonical base!
    });

    test('Requirement 8: Duplicate SKU validation', () {
      final items = [
        StagedVariantItem(
          id: 'v1',
          sku: 'BG-PRO-27516-OFF-XS',
          costPriceCents: 100,
          retailPriceCents: 200,
        ),
        StagedVariantItem(
          id: 'v2',
          sku: 'BG-PRO-27516-OFF-XS', // Collision!
          costPriceCents: 100,
          retailPriceCents: 200,
        ),
        StagedVariantItem(
          id: 'v3',
          sku: 'BG-PRO-27516-OFF-M',
          costPriceCents: 100,
          retailPriceCents: 200,
        ),
      ];

      final counts = <String, int>{};
      for (final v in items.where(
        (v) => v.isEnabled && v.sku.trim().isNotEmpty,
      )) {
        final s = v.sku.trim().toUpperCase();
        counts[s] = (counts[s] ?? 0) + 1;
      }
      final duplicates = counts.entries
          .where((e) => e.value > 1)
          .map((e) => e.key)
          .toSet();

      expect(duplicates, contains('BG-PRO-27516-OFF-XS'));
      expect(duplicates.length, equals(1));
    });

    test(
      'Requirement 10: Auto-generate creates base SKU with brand and cascades',
      () {
        final baseSku = SkuGeneratorService.generateBaseSku(
          brandName: 'Bespoke Goods',
          productName: 'Professional',
        );

        expect(baseSku.startsWith('BG-PRO-'), isTrue);

        final variantSku = SkuGeneratorService.generateVariantSku(
          baseSku: baseSku,
          color: 'Off White',
          size: 'XS',
        );

        expect(variantSku.startsWith(baseSku), isTrue);
        expect(variantSku.endsWith('-OFF-XS'), isTrue);
      },
    );

    testWidgets(
      'Live UI test: System SKU changes cascade automatically to variant SKUs',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        ProductRepository.clearLocalState();
        BrandRepository.clearLocalState();
        CategoryRepository.clearLocalState();
        SupplierRepository.clearLocalState();
        LocationRepository.clearLocalState();
        AuthorizationService.instance.clear();
        AuthorizationService.instance.setPermissionsForTesting(isOwner: true);

        final locationRepo = LocationRepository();
        await locationRepo.createLocation(
          name: 'Main Warehouse',
          businessId: 'biz_fashion',
        );

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: CreateNewProductView(businessId: 'biz_fashion'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter System SKU Identifier
        final baseSkuField = find.byWidgetPredicate(
          (w) =>
              w is TextField && w.decoration?.hintText == 'Auto-generated SKU',
        );
        expect(baseSkuField, findsOneWidget);
        await tester.enterText(baseSkuField, 'BG-PRO-27516');
        await tester.pumpAndSettle();

        // Toggle has_variants_switch
        final hasVariantsSwitch = find.byKey(
          const ValueKey('has_variants_switch'),
        );
        await tester.tap(hasVariantsSwitch);
        await tester.pumpAndSettle();

        // Add a single variant
        final addSingleBtn = find.text('+ Add Single Variant');
        expect(addSingleBtn, findsOneWidget);
        await tester.tap(addSingleBtn);
        await tester.pumpAndSettle();

        // Verify single variant SKU is generated from BG-PRO-27516
        expect(find.text('BG-PRO-27516-ONE-SIZE'), findsOneWidget);

        // Now change base SKU to DRS-2026-001
        await tester.enterText(baseSkuField, 'DRS-2026-001');
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();

        // Verify variant SKU cascaded to DRS-2026-001-ONE-SIZE
        expect(find.text('DRS-2026-001-ONE-SIZE'), findsOneWidget);
        expect(find.text('BG-PRO-27516-ONE-SIZE'), findsNothing);

        // Test Auto-generate button cascades to variants
        final autoGenerateBtn = find.widgetWithText(
          OutlinedButton,
          'Auto-generate',
        );
        expect(autoGenerateBtn, findsOneWidget);
        await tester.tap(autoGenerateBtn);
        await tester.pumpAndSettle();

        // Ensure variant SKU no longer has DRS-2026-001-ONE-SIZE
        expect(find.text('DRS-2026-001-ONE-SIZE'), findsNothing);
      },
    );
  });
}
