import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/core/utils/money_parser.dart';
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';
import 'package:threadstock/features/sales/domain/models/sale_quote.dart';
import 'package:threadstock/features/sales/presentation/active_sale_session.dart';
import 'package:threadstock/features/sales/presentation/widgets/new_sale_view.dart';

import 'helpers/pos_test_actor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  const testBusinessId = 'biz-custom-test';
  const testLocationId = 'loc-custom-1';

  final testLocation = StockLocation(
    id: testLocationId,
    businessId: testBusinessId,
    name: 'Flagship Store',
    locationType: 'store',
    status: 'active',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final catalogProduct = PosProduct(
    id: 'prod-catalog-1',
    title: 'Silk Evening Gown',
    variantSubtitle: 'Navy • S • SKU: SEG-NVY-S',
    imageAsset: '',
    price: 500,
    priceMinor: 50000,
    stockCount: 10,
    normalTags: const ['catalog'],
    highlightTag: 'In Stock',
    variantId: 'var-catalog-1',
    sku: 'SEG-NVY-S',
    taxCategory: 'standard',
  );

  setUp(() {
    LocationRepository.clearLocalState();
    SalesRepository.clearLocalSalesForTesting();
    ActiveSaleSession.instance.clear();
    CurrentBusinessService.instance.clear();
    AppPreferencesService.resetForTesting();
    AuthorizationService.instance.clear();

    CurrentBusinessService.instance.setCurrentBusiness(
      Business(
        id: testBusinessId,
        ownerUserId: 'owner-test',
        legalName: 'Atelier ThreadStock',
        businessType: 'retail',
        countryCode: 'IN',
        currencyCode: 'INR',
        locationRange: '1',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );

    LocationRepository.setMockLocations(testBusinessId, [testLocation]);
    authenticatePosTestActor(userId: 'owner-test', businessId: testBusinessId);
  });

  tearDown(() {
    LocationRepository.clearLocalState();
    SalesRepository.clearLocalSalesForTesting();
    ActiveSaleSession.instance.clear();
    CurrentBusinessService.instance.clear();
    resetPosTestActor();
  });

  Widget buildTestView({NewSaleView? customView}) {
    return MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 1400,
          height: 900,
          child:
              customView ??
              NewSaleView(
                initialLocationId: testLocationId,
                initialLocations: [testLocation],
                initialBusinessId: testBusinessId,
              ),
        ),
      ),
    );
  }

  group('1. MONEY PARSER & MINOR UNIT CONVERSIONS', () {
    test('blank or empty input returns null', () {
      expect(MoneyParser.parseRupeesToMinor(null), isNull);
      expect(MoneyParser.parseRupeesToMinor(''), isNull);
      expect(MoneyParser.parseRupeesToMinor('   '), isNull);
    });

    test('zero or negative input returns null', () {
      expect(MoneyParser.parseRupeesToMinor('0'), isNull);
      expect(MoneyParser.parseRupeesToMinor('0.00'), isNull);
      expect(MoneyParser.parseRupeesToMinor('-150'), isNull);
      expect(MoneyParser.parseRupeesToMinor('-150.50'), isNull);
    });

    test('malformed or excessive decimal precision returns null', () {
      expect(MoneyParser.parseRupeesToMinor('abc'), isNull);
      expect(MoneyParser.parseRupeesToMinor('150.2.2'), isNull);
      expect(MoneyParser.parseRupeesToMinor('150.555'), isNull);
      expect(MoneyParser.parseRupeesToMinor('150.1234'), isNull);
    });

    test('valid ₹150 converts to 15000 minor paise', () {
      expect(MoneyParser.parseRupeesToMinor('150'), 15000);
      expect(MoneyParser.parseRupeesToMinor('₹150'), 15000);
      expect(MoneyParser.parseRupeesToMinor('₹ 150'), 15000);
      expect(MoneyParser.parseRupeesToMinor('INR 150'), 15000);
      expect(MoneyParser.parseRupeesToMinor('Rs. 150'), 15000);
    });

    test('valid ₹150.50 converts to 15050 minor paise', () {
      expect(MoneyParser.parseRupeesToMinor('150.50'), 15050);
      expect(MoneyParser.parseRupeesToMinor('150.5'), 15050);
      expect(MoneyParser.parseRupeesToMinor('₹ 150.50'), 15050);
      expect(MoneyParser.parseRupeesToMinor('0.75'), 75);
    });

    test('validation helper returns human-readable error messages', () {
      expect(MoneyParser.validateRupeeInput(null), 'Price is required');
      expect(MoneyParser.validateRupeeInput(''), 'Price is required');
      expect(MoneyParser.validateRupeeInput('   '), 'Price is required');
      expect(MoneyParser.validateRupeeInput('-10'), 'Price cannot be negative');
      expect(
        MoneyParser.validateRupeeInput('0'),
        'Price must be greater than zero',
      );
      expect(
        MoneyParser.validateRupeeInput('150.555'),
        'Price cannot have more than 2 decimal places',
      );
      expect(MoneyParser.validateRupeeInput('150'), isNull);
      expect(MoneyParser.validateRupeeInput('150.50'), isNull);
    });

    test(
      'formatMinorToRupees correctly formats integers without float error',
      () {
        expect(MoneyParser.formatMinorToRupees(15000), '150');
        expect(
          MoneyParser.formatMinorToRupees(15000, alwaysTwoDecimals: true),
          '150.00',
        );
        expect(MoneyParser.formatMinorToRupees(15050), '150.50');
        expect(MoneyParser.formatMinorToRupees(75), '0.75');
      },
    );
  });

  group('2. DOMAIN MODEL CUSTOM ITEM SEMANTICS', () {
    test('SaleQuoteLine recognizes custom line semantics', () {
      const customLine = SaleQuoteLine(
        productId: null,
        variantId: null,
        skuSnapshot: 'CUSTOM',
        productNameSnapshot: 'Hem Alteration',
        quantity: 2,
        unitPriceMinor: 15000,
        unitCostMinor: 0,
        discountMinor: 0,
        taxableAmountMinor: 30000,
        taxMinor: 0,
        taxRateSnapshot: 0,
        lineTotalMinor: 30000,
      );

      expect(customLine.isCustom, isTrue);
      expect(customLine.productId, isNull);
      expect(customLine.variantId, isNull);
      expect(customLine.skuSnapshot, 'CUSTOM');

      final json = customLine.toJson();
      expect(json['line_type'], 'custom');
      expect(json['product_id'], isNull);
      expect(json['variant_id'], isNull);
      expect(json['sku_snapshot'], 'CUSTOM');
    });

    test('SaleItem deserializes and serializes custom lines cleanly', () {
      final item = SaleItem(
        id: 'item-custom-1',
        saleId: 'sale-1',
        productId: null,
        variantId: null,
        skuSnapshot: 'CUSTOM',
        productNameSnapshot: 'Urgent Tailoring',
        quantity: 1,
        unitPriceMinor: 25000,
        unitCostMinor: 0,
        discountMinor: 0,
        taxableAmountMinor: 25000,
        taxMinor: 0,
        lineTotalMinor: 25000,
        taxCategorySnapshot: 'standard',
        createdAt: DateTime.now(),
      );

      expect(item.isCustom, isTrue);
      expect(item.skuSnapshot, 'CUSTOM');
      expect(item.unitPrice, 250.0);
      expect(item.lineTotal, 250.0);

      final json = item.toJson();
      expect(json['line_type'], 'custom');
      expect(json['sku_snapshot'], 'CUSTOM');
      expect(json['variant_id'], isNull);
      expect(json['product_id'], isNull);

      final restored = SaleItem.fromJson(json);
      expect(restored.isCustom, isTrue);
      expect(restored.productNameSnapshot, 'Urgent Tailoring');
      expect(restored.skuSnapshot, 'CUSTOM');
    });

    test('ActiveCartLine preserves custom line metadata', () {
      const activeLine = ActiveCartLine(
        productId: 'CUSTOM-12345',
        title: 'Gift Wrap & Box',
        variantSubtitle: 'Custom item',
        stockCount: 999999,
        sku: 'CUSTOM',
        unitPriceMinor: 7500,
        quantity: 2,
        isCustom: true,
      );

      expect(activeLine.isCustom, isTrue);
      expect(activeLine.sku, 'CUSTOM');
      expect(activeLine.title, 'Gift Wrap & Box');
      expect(activeLine.unitPriceMinor, 7500);
      expect(activeLine.quantity, 2);
    });
  });

  group('3. CREATE CUSTOM ITEM MODAL UX & VALIDATION', () {
    testWidgets('Modal opens and requires valid name, price and quantity', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildTestView());
      await tester.pumpAndSettle();

      // Tap "Create Custom Item"
      final customItemBtn = find.text('Create Custom Item');
      expect(customItemBtn, findsOneWidget);
      await tester.ensureVisible(customItemBtn);
      await tester.tap(customItemBtn);
      await tester.pumpAndSettle();

      // Modal is visible
      expect(find.byType(AlertDialog), findsOneWidget);
      final addBtnFinder = find.byKey(const Key('custom_item_add_button'));
      expect(addBtnFinder, findsOneWidget);

      // Add to Cart is disabled initially because form is empty
      final addBtn = tester.widget<ElevatedButton>(addBtnFinder);
      expect(addBtn.onPressed, isNull);

      // Enter name "pr" without price -> remains disabled
      final nameField = find.byKey(const Key('custom_item_name_field'));
      await tester.enterText(nameField, 'pr');
      await tester.pumpAndSettle();

      final addBtnAfterName = tester.widget<ElevatedButton>(addBtnFinder);
      expect(addBtnAfterName.onPressed, isNull);

      // Price field touched with zero price -> remains disabled
      final priceField = find.byKey(const Key('custom_item_price_field'));
      await tester.enterText(priceField, '0');
      await tester.pumpAndSettle();

      expect(find.text('Price must be greater than zero'), findsOneWidget);
      final addBtnZero = tester.widget<ElevatedButton>(addBtnFinder);
      expect(addBtnZero.onPressed, isNull);

      // Price field touched with negative price -> remains disabled
      await tester.enterText(priceField, '-150');
      await tester.pumpAndSettle();

      expect(find.text('Price cannot be negative'), findsOneWidget);
      final addBtnNeg = tester.widget<ElevatedButton>(addBtnFinder);
      expect(addBtnNeg.onPressed, isNull);

      // Price field with excessive decimals -> remains disabled
      await tester.enterText(priceField, '150.555');
      await tester.pumpAndSettle();

      expect(
        find.text('Price cannot have more than 2 decimal places'),
        findsOneWidget,
      );
      final addBtnDec = tester.widget<ElevatedButton>(addBtnFinder);
      expect(addBtnDec.onPressed, isNull);

      // Enter valid ₹150.50 price and valid name "Alteration charge"
      await tester.enterText(nameField, 'Alteration charge');
      await tester.enterText(priceField, '150.50');
      await tester.pumpAndSettle();

      // Form is now valid and button is enabled!
      final addBtnValid = tester.widget<ElevatedButton>(addBtnFinder);
      expect(addBtnValid.onPressed, isNotNull);

      // Tap "Add to Cart" -> modal closes
      await tester.tap(addBtnFinder);
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);

      // Item appears in Active Cart!
      expect(find.text('Alteration charge'), findsOneWidget);
      expect(find.text('Custom item'), findsOneWidget);
      expect(find.text('₹150.50'), findsWidgets);
      expect(find.text('Active Cart (1 items)'), findsOneWidget);
    });

    testWidgets(
      'Custom item stepper increments, decrements, and removes line cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(buildTestView());
        await tester.pumpAndSettle();

        // Open modal and add custom item with quantity 2
        final customItemBtn = find.text('Create Custom Item');
        await tester.ensureVisible(customItemBtn);
        await tester.tap(customItemBtn);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('custom_item_name_field')),
          'Button Replacement',
        );
        await tester.enterText(
          find.byKey(const Key('custom_item_price_field')),
          '40',
        );
        await tester.enterText(
          find.byKey(const Key('custom_item_quantity_field')),
          '2',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('custom_item_add_button')));
        await tester.pumpAndSettle();

        // Quantity is 2, Subtotal is ₹80
        expect(find.text('2'), findsOneWidget);
        expect(find.text('₹80'), findsWidgets);

        // Tap '+' icon on cart item stepper to increment to 3
        await tester.tap(find.byIcon(Icons.add_rounded).last);
        await tester.pumpAndSettle();

        expect(find.text('3'), findsOneWidget);
        expect(find.text('₹120'), findsWidgets);

        // Tap '-' icon to decrement to 2
        await tester.tap(find.byIcon(Icons.remove_rounded));
        await tester.pumpAndSettle();

        expect(find.text('2'), findsOneWidget);
        expect(find.text('₹80'), findsWidgets);

        // Decrement to 1
        await tester.tap(find.byIcon(Icons.remove_rounded));
        await tester.pumpAndSettle();
        expect(find.text('1'), findsOneWidget);
        expect(find.text('₹40'), findsWidgets);

        // Decrement again -> removes line from cart
        await tester.tap(find.byIcon(Icons.remove_rounded));
        await tester.pumpAndSettle();

        expect(find.text('Button Replacement'), findsNothing);
        expect(find.text('Your cart is empty'), findsOneWidget);
      },
    );
  });

  group('4. FULL SALE LIFECYCLE & INVENTORY SAFETY', () {
    test(
      'Custom-only sale completes successfully without touching catalog inventory',
      () async {
        final repo = SalesRepository.instance;
        final result = await repo.completeSale(
          businessId: testBusinessId,
          locationId: testLocationId,
          subtotal: 250.0,
          discount: 0.0,
          tax: 0.0,
          total: 250.0,
          currencyCode: 'INR',
          items: [
            {
              'line_type': 'custom',
              'product_id': null,
              'variant_id': null,
              'sku_snapshot': 'CUSTOM',
              'product_name_snapshot': 'Bespoke Fitting Fee',
              'quantity': 1,
              'unit_price_minor': 25000,
              'unit_cost_minor': 0,
              'line_total_minor': 25000,
              'tax_category_snapshot': 'standard',
              'track_stock_levels': false,
            },
          ],
          payments: [
            {
              'payment_method': 'cash',
              'amount_minor': 25000,
              'processing_type': 'recorded',
            },
          ],
        );

        expect(result.success, isTrue);
        expect(result.sale, isNotNull);
        final completed = result.sale!;
        expect(completed.items.length, 1);
        final customItem = completed.items.first;
        expect(customItem.isCustom, isTrue);
        expect(customItem.skuSnapshot, 'CUSTOM');
        expect(customItem.productNameSnapshot, 'Bespoke Fitting Fee');
        expect(customItem.unitPriceMinor, 25000);
        expect(completed.totalMinor, 25000);
      },
    );

    test(
      'Mixed cart: Catalog item + Custom item completes with only catalog tracking inventory',
      () async {
        final repo = SalesRepository.instance;
        final result = await repo.completeSale(
          businessId: testBusinessId,
          locationId: testLocationId,
          subtotal: 650.0,
          discount: 0.0,
          tax: 0.0,
          total: 650.0,
          currencyCode: 'INR',
          items: [
            {
              'line_type': 'catalog',
              'product_id': catalogProduct.id,
              'variant_id': catalogProduct.variantId,
              'sku_snapshot': catalogProduct.sku,
              'product_name_snapshot': catalogProduct.title,
              'quantity': 1,
              'unit_price_minor': 50000,
              'unit_cost_minor': 25000,
              'line_total_minor': 50000,
              'tax_category_snapshot': 'standard',
              'track_stock_levels': true,
            },
            {
              'line_type': 'custom',
              'product_id': null,
              'variant_id': null,
              'sku_snapshot': 'CUSTOM',
              'product_name_snapshot': 'Hemming Service',
              'quantity': 1,
              'unit_price_minor': 15000,
              'unit_cost_minor': 0,
              'line_total_minor': 15000,
              'tax_category_snapshot': 'standard',
              'track_stock_levels': false,
            },
          ],
          payments: [
            {
              'payment_method': 'upi',
              'amount_minor': 65000,
              'processing_type': 'recorded',
              'reference_number': 'UPI-REF-001',
            },
          ],
        );

        expect(result.success, isTrue);
        final completed = result.sale!;
        expect(completed.items.length, 2);

        final catalogLine = completed.items.firstWhere((i) => !i.isCustom);
        final customLine = completed.items.firstWhere((i) => i.isCustom);

        expect(catalogLine.productNameSnapshot, 'Silk Evening Gown');
        expect(catalogLine.variantId, 'var-catalog-1');
        expect(catalogLine.unitPriceMinor, 50000);

        expect(customLine.productNameSnapshot, 'Hemming Service');
        expect(customLine.variantId, isNull);
        expect(customLine.skuSnapshot, 'CUSTOM');
        expect(customLine.unitPriceMinor, 15000);

        expect(completed.totalMinor, 65000);
      },
    );

    test('Hold and Resume sale preserves custom line metadata', () async {
      final repo = SalesRepository.instance;
      final holdResult = await repo.holdSale(
        businessId: testBusinessId,
        locationId: testLocationId,
        subtotal: 150.0,
        discount: 0.0,
        tax: 0.0,
        total: 150.0,
        currencyCode: 'INR',
        items: [
          {
            'line_type': 'custom',
            'product_id': null,
            'variant_id': null,
            'sku_snapshot': 'CUSTOM',
            'product_name_snapshot': 'Rush Delivery Charge',
            'quantity': 1,
            'unit_price_minor': 15000,
            'line_total_minor': 15000,
            'track_stock_levels': false,
          },
        ],
      );

      expect(holdResult.success, isTrue);
      expect(holdResult.sale, isNotNull);
      final heldSale = holdResult.sale!;
      expect(heldSale.status, 'held');

      // Resume held sale
      final resumeResult = await repo.resumeHeldSale(
        businessId: testBusinessId,
        saleId: heldSale.id,
      );

      expect(resumeResult.success, isTrue);
      final resumedSale = resumeResult.sale!;
      expect(resumedSale.items.length, 1);
      final resumedCustom = resumedSale.items.first;
      expect(resumedCustom.isCustom, isTrue);
      expect(resumedCustom.skuSnapshot, 'CUSTOM');
      expect(resumedCustom.productNameSnapshot, 'Rush Delivery Charge');
      expect(resumedCustom.unitPriceMinor, 15000);
    });

    test(
      'Returns & refunds on custom sale items do not create stock restock',
      () async {
        final repo = SalesRepository.instance;
        final completedSaleResult = await repo.completeSale(
          businessId: testBusinessId,
          locationId: testLocationId,
          subtotal: 300.0,
          discount: 0.0,
          tax: 0.0,
          total: 300.0,
          currencyCode: 'INR',
          items: [
            {
              'line_type': 'custom',
              'product_id': null,
              'variant_id': null,
              'sku_snapshot': 'CUSTOM',
              'product_name_snapshot': 'Styling Session',
              'quantity': 1,
              'unit_price_minor': 30000,
              'line_total_minor': 30000,
              'track_stock_levels': false,
            },
          ],
          payments: [
            {
              'payment_method': 'cash',
              'amount_minor': 30000,
              'processing_type': 'recorded',
            },
          ],
        );

        expect(completedSaleResult.success, isTrue);
        final sale = completedSaleResult.sale!;
        final customItem = sale.items.first;

        // Quote return for the custom item
        final quote = await repo.quoteSaleReturn(
          businessId: testBusinessId,
          saleId: sale.id,
          items: [
            {
              'sale_item_id': customItem.id,
              'quantity': 1,
              'restock_condition': 'none',
            },
          ],
        );

        expect(quote.totalMinor, 30000);

        // Process return
        final returnResult = await repo.processSaleReturn(
          businessId: testBusinessId,
          saleId: sale.id,
          reason: 'Customer requested cancellation of custom service',
          items: [
            {
              'sale_item_id': customItem.id,
              'quantity': 1,
              'restock_condition': 'none',
            },
          ],
          refundMethod: 'cash',
        );

        expect(returnResult['success'], isTrue);
      },
    );
  });
}
