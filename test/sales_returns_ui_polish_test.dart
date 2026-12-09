import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';
import 'package:threadstock/features/sales/domain/models/sale_return.dart';
import 'package:threadstock/features/sales/presentation/widgets/customer_purchase_history_dialog.dart';
import 'package:threadstock/features/sales/presentation/widgets/sale_returns_table.dart';
import 'package:threadstock/features/sales/presentation/widgets/sales_ui_components.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const testBizId = 'biz-ui-polish-test';

  group('THREADSTOCK SALES / RETURNS UI POLISH TESTS', () {
    testWidgets(
      '1. Selected Transaction Panel Header: Responsive title & badge without RenderFlex overflow',
      (tester) async {
        tester.view.physicalSize = const Size(1366, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // Simulate the Selected Transaction panel header inside narrow constraints
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 320, // narrow desktop panel width
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: const [
                      Expanded(
                        child: Text(
                          'Sale TS-2026-000006',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      SizedBox(width: 12),
                      TransactionStatusBadge(status: 'Returned'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Sale TS-2026-000006'), findsOneWidget);
        expect(find.text('Returned'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. Reusable TransactionStatusBadge & MoneyAmount consistency',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: const [
                  TransactionStatusBadge(status: 'Completed'),
                  TransactionStatusBadge(status: 'Partially Returned'),
                  TransactionStatusBadge(status: 'Returned'),
                  MoneyAmount(amount: 336.0, isReturn: false),
                  MoneyAmount(amount: 336.0, isReturn: true),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Completed'), findsOneWidget);
        expect(find.text('Partially Returned'), findsOneWidget);
        expect(find.text('Returned'), findsOneWidget);
        expect(find.text('₹336'), findsOneWidget);
        expect(find.text('-₹336'), findsOneWidget);
      },
    );

    testWidgets(
      '3. ProductVariantPreview: Renders real product, variant, quantity without generic Item',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: ProductVariantPreview(
                productName: 'Product3',
                variantTitle: 'Black / XS',
                sku: 'TS-PRO3-BLK-XS',
                quantity: 1,
                isReturn: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Product3'), findsOneWidget);
        expect(find.textContaining('Black / XS'), findsOneWidget);
        expect(find.textContaining('Returned ×1'), findsOneWidget);
        expect(find.text('Item'), findsNothing);
      },
    );

    testWidgets(
      '4. SaleReturnsTable: Polished ThreadStock table with real product thumbnail, status badge & action column',
      (tester) async {
        tester.view.physicalSize = const Size(1366, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final testReturn = SaleReturn(
          id: 'ret-001',
          saleId: 'sale-001',
          number: 'RET-20261008-0003',
          saleNumber: 'TS-2026-000005',
          customer: 'Rehnaz',
          location: 'Winst sai kalyan',
          createdAt: DateTime(2026, 10, 8, 21, 55),
          status: 'Returned',
          reason: 'Wrong item',
          currencyCode: 'INR',
          totalMinor: 33600,
          lines: const [
            SaleReturnLine(
              saleItemId: 'item-001',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 33600,
              taxMinor: 3600,
              originalItem: SaleItem(
                id: 'item-001',
                saleId: 'sale-001',
                productId: 'prod-001',
                productNameSnapshot: 'product1',
                variantTitleSnapshot: 'Black / XS',
                skuSnapshot: 'TS-PRO-BLK-XS',
                quantity: 1,
                unitPriceMinor: 30000,
                taxMinor: 3600,
                lineTotalMinor: 33600,
                taxableAmountMinor: 30000,
              ),
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 1200,
                child: SaleReturnsTable(
                  returns: [testReturn],
                  loading: false,
                  onRetry: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Verify table column headers
        expect(find.text('Return'), findsOneWidget);
        expect(find.text('Original Sale'), findsOneWidget);
        expect(find.text('Customer'), findsOneWidget);
        expect(find.text('Returned Items'), findsOneWidget);
        expect(find.text('Location'), findsOneWidget);
        expect(find.text('Refund'), findsOneWidget);
        expect(find.text('Status'), findsOneWidget);
        expect(find.text('Time'), findsOneWidget);
        expect(find.text('Action'), findsOneWidget);

        // Verify row contents
        expect(find.text('RET-20261008-0003'), findsOneWidget);
        expect(find.text('TS-2026-000005'), findsOneWidget);
        expect(find.text('Rehnaz'), findsOneWidget);
        expect(find.text('product1'), findsOneWidget);
        expect(find.textContaining('Black / XS'), findsOneWidget);
        expect(find.text('-₹336'), findsOneWidget);
        expect(find.text('Returned'), findsOneWidget);
      },
    );

    testWidgets(
      '5. ReturnDetailsDialog: Full canonical redesign with tax breakdown and original sale navigation',
      (tester) async {
        final testReturn = SaleReturn(
          id: 'ret-002',
          saleId: 'sale-002',
          number: 'RET-20261008-0003',
          saleNumber: 'TS-2026-000005',
          customer: 'Rehnaz',
          location: 'Winst sai kalyan',
          createdAt: DateTime(2026, 10, 8, 21, 55),
          status: 'Completed',
          reason: 'Wrong item',
          currencyCode: 'INR',
          totalMinor: 33600,
          lines: const [
            SaleReturnLine(
              saleItemId: 'item-002',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 33600,
              taxMinor: 3600,
              originalItem: SaleItem(
                id: 'item-002',
                saleId: 'sale-002',
                productId: 'prod-002',
                productNameSnapshot: 'product1',
                variantTitleSnapshot: 'Black / XS',
                skuSnapshot: 'TS-PRO-BLK-XS',
                quantity: 1,
                unitPriceMinor: 30000,
                taxMinor: 3600,
                lineTotalMinor: 33600,
                taxableAmountMinor: 30000,
              ),
            ),
          ],
        );

        bool viewedOriginalSale = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  return ElevatedButton(
                    onPressed: () {
                      ReturnDetailsDialog.show(
                        context,
                        saleReturn: testReturn,
                        onViewOriginalSale: () {
                          viewedOriginalSale = true;
                        },
                      );
                    },
                    child: const Text('Open Modal'),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open Modal'));
        await tester.pumpAndSettle();

        // Verify Modal content
        expect(find.text('Return RET-20261008-0003'), findsOneWidget);
        expect(find.text('TS-2026-000005'), findsOneWidget);
        expect(find.text('Rehnaz'), findsOneWidget);
        expect(find.text('Winst sai kalyan'), findsOneWidget);
        expect(find.text('Wrong item'), findsOneWidget);

        // Product data
        expect(find.text('product1'), findsOneWidget);
        expect(find.text('Black / XS'), findsOneWidget);
        expect(find.text('SKU TS-PRO-BLK-XS'), findsOneWidget);
        expect(find.text('Qty returned 1'), findsOneWidget);
        expect(find.text('Return to Stock'), findsOneWidget);

        // Financial summary
        expect(find.text('Refund subtotal'), findsOneWidget);
        expect(find.text('Refunded CGST'), findsOneWidget);
        expect(find.text('Refunded SGST'), findsOneWidget);
        expect(find.text('Refund total'), findsOneWidget);
        expect(find.text('₹336'), findsWidgets);

        // Actions
        expect(find.text('View Original Sale'), findsOneWidget);
        expect(find.text('Close'), findsOneWidget);

        // Click View Original Sale
        await tester.tap(find.text('View Original Sale'));
        await tester.pumpAndSettle();

        expect(viewedOriginalSale, isTrue);
      },
    );

    testWidgets(
      '6. CustomerPurchaseHistoryDialog: Filter [All, Sales, Returns] with explicit SALE and RETURN events',
      (tester) async {
        final cust = await SalesRepository.instance.createCustomer(
          businessId: testBizId,
          name: 'Priya Sharma',
          phone: '+91 98765 43210',
        );

        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale-priya-1',
            businessId: testBizId,
            locationId: 'loc-main',
            locationName: 'Winst sai kalyan',
            saleNumber: 'TS-2026-000006',
            customerId: cust!.id,
            status: 'completed',
            subtotalMinor: 16800,
            totalMinor: 16800,
            items: const [
              SaleItem(
                id: 'item-p1',
                saleId: 'sale-priya-1',
                skuSnapshot: 'TS-PRO3-BLK-XS',
                productNameSnapshot: 'Product3',
                variantTitleSnapshot: 'Black / XS',
                quantity: 1,
                unitPriceMinor: 16800,
                lineTotalMinor: 16800,
                taxableAmountMinor: 15000,
                taxMinor: 1800,
              ),
            ],
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  return ElevatedButton(
                    onPressed: () {
                      CustomerPurchaseHistoryDialog.show(
                        context,
                        businessId: testBizId,
                        customer: cust,
                      );
                    },
                    child: const Text('View History'),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('View History'));
        await tester.pumpAndSettle();

        // Check filter tabs
        expect(find.text('All'), findsOneWidget);
        expect(find.text('Sales'), findsOneWidget);
        expect(find.text('Returns'), findsOneWidget);

        // Check SALE card
        expect(find.text('SALE'), findsOneWidget);
        expect(find.text('TS-2026-000006'), findsOneWidget);
        expect(find.text('Product3 — Black / XS ×1'), findsOneWidget);
        expect(find.text('Total ₹168'), findsOneWidget);
        expect(find.text('Completed'), findsOneWidget);

        // Switch filter to Returns (currently 0 returns)
        await tester.tap(find.text('Returns'));
        await tester.pumpAndSettle();

        expect(find.text('No returns found'), findsOneWidget);

        // Switch filter back to Sales
        await tester.tap(find.text('Sales'));
        await tester.pumpAndSettle();

        expect(find.text('SALE'), findsOneWidget);
        expect(find.text('TS-2026-000006'), findsOneWidget);
      },
    );
  });
}
