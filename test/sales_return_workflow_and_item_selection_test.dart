import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';
import 'package:threadstock/features/sales/domain/models/sale_payment.dart';
import 'package:threadstock/features/sales/domain/models/sale_return.dart';
import 'package:threadstock/features/sales/presentation/widgets/return_items_dialog.dart';
import 'package:threadstock/features/sales/presentation/widgets/sale_returns_table.dart';

void main() {
  const businessId = 'biz_test_returns';
  const saleId = 'sale_ts_2026_000001';
  late Directory preferencesDir;

  setUp(() {
    preferencesDir = Directory.systemTemp.createTempSync(
      'threadstock_refund_prefs_',
    );
    AppPreferencesService.resetForTesting();
    AppPreferencesService.customPrefsFilePathForTesting =
        preferencesDir.uri.resolve('preferences.json').toFilePath();
    SalesRepository.clearLocalSalesForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(businessId);
  });

  tearDown(() {
    SalesRepository.clearLocalSalesForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(null);
    AppPreferencesService.resetForTesting();
    preferencesDir.deleteSync(recursive: true);
  });

  group('23. EXACT TEST — CURRENT SALE (White / S ×1, White / XS ×1)', () {
    test(
      'Partial return White / S only, then return remaining White / XS',
      () async {
        final repository = SalesRepository.instance;

        // Seed current sale TS-2026-000001 with two distinct variant lines
        final saleItemWhiteS = SaleItem(
          id: 'item_white_s_01',
          saleId: saleId,
          productId: 'prod_1',
          variantId: 'var_white_s',
          skuSnapshot: 'TS-PRO-WHT-S',
          productNameSnapshot: 'product1',
          variantTitleSnapshot: 'White / S',
          quantity: 1,
          unitPriceMinor: 30000,
          discountMinor: 0,
          taxableAmountMinor: 30000,
          taxMinor: 0,
          lineTotalMinor: 30000,
          taxCategorySnapshot: 'standard',
        );

        final saleItemWhiteXS = SaleItem(
          id: 'item_white_xs_02',
          saleId: saleId,
          productId: 'prod_1',
          variantId: 'var_white_xs',
          skuSnapshot: 'TS-PRO-WHT-XS',
          productNameSnapshot: 'product1',
          variantTitleSnapshot: 'White / XS',
          quantity: 1,
          unitPriceMinor: 30000,
          discountMinor: 0,
          taxableAmountMinor: 30000,
          taxMinor: 0,
          lineTotalMinor: 30000,
          taxCategorySnapshot: 'standard',
        );

        final initialSale = Sale(
          id: saleId,
          businessId: businessId,
          locationId: 'loc_winst',
          saleNumber: 'TS-2026-000001',
          customerName: 'Walk-in Customer',
          locationName: 'Winst sai kalyan',
          subtotalMinor: 60000,
          discountMinor: 0,
          taxMinor: 0,
          totalMinor: 60000,
          status: 'completed',
          createdAt: DateTime.now().subtract(const Duration(hours: 1)),
          items: [saleItemWhiteS, saleItemWhiteXS],
          payments: const [
            SalePayment(
              id: 'pay_1',
              saleId: saleId,
              businessId: businessId,
              paymentMethod: 'UPI',
              amountMinor: 60000,
            ),
          ],
        );

        SalesRepository.seedLocalSaleForTesting(initialSale);

        // 1. Initial quote: both items returnable
        final quote1 = await repository.quoteSaleReturn(
          businessId: businessId,
          saleId: saleId,
        );

        expect(quote1.items.length, 2);
        expect(quote1.items[0].returnableQuantity, 1);
        expect(quote1.items[0].returnedQuantity, 0);
        expect(quote1.items[1].returnableQuantity, 1);
        expect(quote1.items[1].returnedQuantity, 0);

        // Check initial return status
        var allReturns = await repository.getSaleReturns(
          businessId: businessId,
        );
        final purchasedMap = {'item_white_s_01': 1, 'item_white_xs_02': 1};
        expect(
          saleReturnStatus(allReturns, saleId, purchasedMap),
          'No returns',
        );

        // 2. Return White / S only (quantity 1, available restock)
        final returnResult1 = await repository.processSaleReturn(
          businessId: businessId,
          saleId: saleId,
          reason: 'Wrong size',
          items: [
            {
              'sale_item_id': 'item_white_s_01',
              'variant_id': 'var_white_s',
              'quantity': 1,
              'restock_condition': 'available',
            },
          ],
          refundMethod: 'original_payment',
        );

        expect(returnResult1['return_number'], startsWith('RET-'));
        expect(returnResult1['refund_total_minor'], 30000); // ₹300.00
        expect(returnResult1['items_count'], 1);

        // 3. Inspect status after White / S return -> Partially returned
        allReturns = await repository.getSaleReturns(businessId: businessId);
        expect(allReturns.length, 1);
        expect(allReturns.first.lines.length, 1);
        expect(allReturns.first.lines.first.saleItemId, 'item_white_s_01');
        expect(allReturns.first.lines.first.quantity, 1);
        expect(allReturns.first.lines.first.restockCondition, 'available');
        expect(
          saleReturnStatus(allReturns, saleId, purchasedMap),
          'Partially returned',
        );

        // 4. Quote after first return -> White / S is 0 returnable, White / XS is 1 returnable
        final quote2 = await repository.quoteSaleReturn(
          businessId: businessId,
          saleId: saleId,
        );
        final itemSQuote = quote2.items.firstWhere(
          (it) => it.item.id == 'item_white_s_01',
        );
        final itemXSQuote = quote2.items.firstWhere(
          (it) => it.item.id == 'item_white_xs_02',
        );
        expect(itemSQuote.returnableQuantity, 0);
        expect(itemSQuote.returnedQuantity, 1);
        expect(itemXSQuote.returnableQuantity, 1);
        expect(itemXSQuote.returnedQuantity, 0);

        // 5. Attempting to return White / S again must fail
        expect(
          () => repository.processSaleReturn(
            businessId: businessId,
            saleId: saleId,
            reason: 'Wrong size',
            items: [
              {
                'sale_item_id': 'item_white_s_01',
                'variant_id': 'var_white_s',
                'quantity': 1,
                'restock_condition': 'available',
              },
            ],
          ),
          throwsA(isA<StateError>()),
        );

        // 6. Return White / XS -> fully returned
        final returnResult2 = await repository.processSaleReturn(
          businessId: businessId,
          saleId: saleId,
          reason: 'Customer changed mind',
          items: [
            {
              'sale_item_id': 'item_white_xs_02',
              'variant_id': 'var_white_xs',
              'quantity': 1,
              'restock_condition': 'available',
            },
          ],
          refundMethod: 'original_payment',
        );

        expect(returnResult2['return_number'], startsWith('RET-'));
        expect(returnResult2['refund_total_minor'], 30000);

        allReturns = await repository.getSaleReturns(businessId: businessId);
        expect(allReturns.length, 2);
        expect(
          saleReturnStatus(allReturns, saleId, purchasedMap),
          'Fully returned',
        );

        // 7. No over-return possible
        final quote3 = await repository.quoteSaleReturn(
          businessId: businessId,
          saleId: saleId,
        );
        expect(quote3.items.every((it) => it.returnableQuantity == 0), isTrue);
      },
    );
  });

  group('24. MULTI-QUANTITY TEST (Black / M ×3)', () {
    test(
      'Sequential partial returns preserve integer minor-unit arithmetic and enforce ceiling',
      () async {
        final repository = SalesRepository.instance;
        const multiSaleId = 'sale_black_m_3';

        final blackMItem = SaleItem(
          id: 'item_blk_m_01',
          saleId: multiSaleId,
          productId: 'prod_black',
          variantId: 'var_blk_m',
          skuSnapshot: 'TS-PRO-BLK-M',
          productNameSnapshot: 'product1',
          variantTitleSnapshot: 'Black / M',
          quantity: 3,
          unitPriceMinor: 33333,
          discountMinor: 0,
          taxableAmountMinor: 95238, // ₹952.38
          taxMinor: 4762, // ₹47.62
          lineTotalMinor: 100000, // ₹1000.00
          taxCategorySnapshot: 'gst_5',
        );

        final sale = Sale(
          id: multiSaleId,
          businessId: businessId,
          locationId: 'loc_winst',
          saleNumber: 'TS-2026-000002',
          customerName: 'Aarav Patel',
          locationName: 'Winst sai kalyan',
          subtotalMinor: 95238,
          discountMinor: 0,
          taxMinor: 4762,
          totalMinor: 100000,
          status: 'completed',
          createdAt: DateTime.now(),
          items: [blackMItem],
        );

        SalesRepository.seedLocalSaleForTesting(sale);

        // Return 1: qty = 1
        final res1 = await repository.processSaleReturn(
          businessId: businessId,
          saleId: multiSaleId,
          reason: 'Wrong size',
          items: [
            {
              'sale_item_id': 'item_blk_m_01',
              'variant_id': 'var_blk_m',
              'quantity': 1,
              'restock_condition': 'available',
            },
          ],
        );

        expect(res1['items_count'], 1);
        final quoteAfter1 = await repository.quoteSaleReturn(
          businessId: businessId,
          saleId: multiSaleId,
        );
        expect(quoteAfter1.items.first.returnableQuantity, 2);
        expect(quoteAfter1.items.first.returnedQuantity, 1);

        // Return 2: qty = 2 (remaining full line)
        final res2 = await repository.processSaleReturn(
          businessId: businessId,
          saleId: multiSaleId,
          reason: 'Defective / damaged',
          items: [
            {
              'sale_item_id': 'item_blk_m_01',
              'variant_id': 'var_blk_m',
              'quantity': 2,
              'restock_condition': 'damaged',
            },
          ],
        );

        expect(res2['items_count'], 1);

        // Verify cumulative sum equals original total exactly with 0 rounding drift
        final refund1 = res1['refund_total_minor'] as int;
        final refund2 = res2['refund_total_minor'] as int;
        expect(refund1 + refund2, 100000); // Exactly ₹1000.00 minor units

        // Return 3 attempt: returnable = 0, must throw error
        final quoteAfter2 = await repository.quoteSaleReturn(
          businessId: businessId,
          saleId: multiSaleId,
        );
        expect(quoteAfter2.items.first.returnableQuantity, 0);

        expect(
          () => repository.processSaleReturn(
            businessId: businessId,
            saleId: multiSaleId,
            reason: 'Other',
            items: [
              {
                'sale_item_id': 'item_blk_m_01',
                'variant_id': 'var_blk_m',
                'quantity': 1,
                'restock_condition': 'available',
              },
            ],
          ),
          throwsA(isA<StateError>()),
        );
      },
    );
  });

  group('Restock Conditions (available, damaged, none)', () {
    test(
      'Records restock conditions accurately without client alteration',
      () async {
        final repository = SalesRepository.instance;
        const testSaleId = 'sale_restock_conditions';

        final itemA = SaleItem(
          id: 'line_a',
          saleId: testSaleId,
          productId: 'prod_a',
          variantId: 'var_a',
          skuSnapshot: 'SKU-A',
          productNameSnapshot: 'Item A',
          variantTitleSnapshot: 'Red / S',
          quantity: 1,
          unitPriceMinor: 10000,
          discountMinor: 0,
          taxableAmountMinor: 10000,
          taxMinor: 0,
          lineTotalMinor: 10000,
        );

        final itemB = SaleItem(
          id: 'line_b',
          saleId: testSaleId,
          productId: 'prod_b',
          variantId: 'var_b',
          skuSnapshot: 'SKU-B',
          productNameSnapshot: 'Item B',
          variantTitleSnapshot: 'Blue / M',
          quantity: 1,
          unitPriceMinor: 20000,
          discountMinor: 0,
          taxableAmountMinor: 20000,
          taxMinor: 0,
          lineTotalMinor: 20000,
        );

        final sale = Sale(
          id: testSaleId,
          businessId: businessId,
          locationId: 'loc_winst',
          saleNumber: 'TS-2026-COND-1',
          subtotalMinor: 30000,
          discountMinor: 0,
          taxMinor: 0,
          totalMinor: 30000,
          status: 'completed',
          createdAt: DateTime.now(),
          items: [itemA, itemB],
        );

        SalesRepository.seedLocalSaleForTesting(sale);

        // Return item A as 'damaged', item B as 'none'
        final res = await repository.processSaleReturn(
          businessId: businessId,
          saleId: testSaleId,
          reason: 'Defective / damaged',
          items: [
            {
              'sale_item_id': 'line_a',
              'quantity': 1,
              'restock_condition': 'damaged',
            },
            {
              'sale_item_id': 'line_b',
              'quantity': 1,
              'restock_condition': 'none',
            },
          ],
        );

        expect(res['items_count'], 2);

        final allReturns = await repository.getSaleReturns(
          businessId: businessId,
        );
        final r = allReturns.firstWhere((x) => x.id == res['return_id']);
        final lineA = r.lines.firstWhere((l) => l.saleItemId == 'line_a');
        final lineB = r.lines.firstWhere((l) => l.saleItemId == 'line_b');

        expect(lineA.restockCondition, 'damaged');
        expect(lineB.restockCondition, 'none');
      },
    );
  });

  group('ReturnItemsDialog Widget Test', () {
    testWidgets(
      'Renders items with individual checkboxes, stepper quantity, and enforces selection',
      (tester) async {
        // Seed sale
        final saleItem1 = SaleItem(
          id: 's_item_1',
          saleId: 'sale_dialog_test',
          productId: 'prod_1',
          variantId: 'var_wht_s',
          skuSnapshot: 'TS-PRO-WHT-S',
          productNameSnapshot: 'product1',
          variantTitleSnapshot: 'White / S',
          quantity: 1,
          unitPriceMinor: 30000,
          discountMinor: 0,
          taxableAmountMinor: 30000,
          taxMinor: 0,
          lineTotalMinor: 30000,
        );

        final saleItem2 = SaleItem(
          id: 's_item_2',
          saleId: 'sale_dialog_test',
          productId: 'prod_1',
          variantId: 'var_wht_xs',
          skuSnapshot: 'TS-PRO-WHT-XS',
          productNameSnapshot: 'product1',
          variantTitleSnapshot: 'White / XS',
          quantity: 1,
          unitPriceMinor: 30000,
          discountMinor: 0,
          taxableAmountMinor: 30000,
          taxMinor: 0,
          lineTotalMinor: 30000,
        );

        final sale = Sale(
          id: 'sale_dialog_test',
          businessId: businessId,
          locationId: 'loc_winst',
          saleNumber: 'TS-2026-000001',
          subtotalMinor: 60000,
          discountMinor: 0,
          taxMinor: 0,
          totalMinor: 60000,
          status: 'completed',
          createdAt: DateTime.now(),
          items: [saleItem1, saleItem2],
        );

        SalesRepository.seedLocalSaleForTesting(sale);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReturnItemsDialog(
                businessId: businessId,
                saleId: 'sale_dialog_test',
                repository: SalesRepository.instance,
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();

        // Verify Title
        expect(find.text('Return Items'), findsOneWidget);
        expect(find.textContaining('TS-2026-000001'), findsOneWidget);

        // Verify line items rendered with variant titles
        expect(find.text('White / S'), findsOneWidget);
        expect(find.text('White / XS'), findsOneWidget);
        expect(find.text('SKU: TS-PRO-WHT-S'), findsOneWidget);
        expect(find.text('SKU: TS-PRO-WHT-XS'), findsOneWidget);

        // Verify Select All button exists
        expect(find.text('Select All'), findsOneWidget);

        // Initially no item selected, confirm button shows
        final confirmBtn = find.textContaining('Confirm Return');
        expect(confirmBtn, findsOneWidget);

        // Checkboxes: 1 Select All + 2 item checkboxes
        expect(
          find.widgetWithText(CheckboxListTile, 'Select All'),
          findsOneWidget,
        );

        final item1Checkbox = find.byKey(const Key('select-s_item_1'));
        final item2Checkbox = find.byKey(const Key('select-s_item_2'));
        expect(item1Checkbox, findsOneWidget);
        expect(item2Checkbox, findsOneWidget);

        // Tap White / S checkbox
        await tester.tap(item1Checkbox);
        await tester.pumpAndSettle();

        // Return Summary should show 1 line selected and ₹300
        expect(find.textContaining('1 line selected'), findsOneWidget);
        expect(find.text('Confirm Return — ₹300'), findsOneWidget);
      },
    );
  });

  group('SaleReturnsTable Widget Test', () {
    testWidgets(
      'Renders real returns with all columns and opens details dialog on tap',
      (tester) async {
        final now = DateTime.now();
        final saleReturns = [
          SaleReturn(
            id: 'ret_01',
            saleId: 'sale_01',
            number: 'RET-20261007-0001',
            saleNumber: 'TS-2026-000001',
            customer: 'Aarav Patel',
            location: 'Winst sai kalyan',
            createdAt: now,
            status: 'completed',
            reason: 'Wrong size',
            currencyCode: 'INR',
            totalMinor: 30000,
            lines: const [
              SaleReturnLine(
                saleItemId: 'item_1',
                quantity: 1,
                restockCondition: 'available',
                totalMinor: 30000,
                taxMinor: 0,
                originalItem: SaleItem(
                  id: 'item_1',
                  saleId: 'sale_01',
                  productId: 'p1',
                  variantId: 'v1',
                  skuSnapshot: 'TS-PRO-WHT-S',
                  productNameSnapshot: 'product1',
                  variantTitleSnapshot: 'White / S',
                  quantity: 1,
                  unitPriceMinor: 30000,
                  taxableAmountMinor: 30000,
                  lineTotalMinor: 30000,
                ),
              ),
            ],
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SaleReturnsTable(
                returns: saleReturns,
                loading: false,
                onRetry: () {},
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();

        // Check table column headers
        expect(find.text('Return'), findsWidgets);
        expect(find.text('Original Sale'), findsOneWidget);
        expect(find.text('Customer'), findsOneWidget);
        expect(find.text('Returned Items'), findsOneWidget);
        expect(find.text('Refund'), findsOneWidget);
        expect(find.text('Location'), findsOneWidget);
        expect(find.text('Status'), findsOneWidget);

        // Check row values
        expect(find.text('RET-20261007-0001'), findsOneWidget);
        expect(find.text('TS-2026-000001'), findsOneWidget);
        expect(find.text('Aarav Patel'), findsOneWidget);
        expect(find.text('-₹300'), findsOneWidget);
        expect(find.text('Winst sai kalyan'), findsOneWidget);

        // Tap on row to open details dialog
        await tester.tap(find.text('RET-20261007-0001'));
        await tester.pumpAndSettle();

        // Verify Details dialog opened
        expect(find.text('Return RET-20261007-0001'), findsOneWidget);
        expect(find.text('product1'), findsWidgets);
        expect(find.textContaining('White / S'), findsWidgets);
        expect(find.textContaining('TS-PRO-WHT-S'), findsWidgets);
      },
    );
  });
}
