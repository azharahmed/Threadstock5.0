import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';
import 'package:threadstock/features/sales/domain/models/sale_payment.dart';
import 'package:threadstock/features/sales/domain/models/sale_return.dart';
import 'package:threadstock/features/sales/presentation/widgets/sale_detail_view.dart';

void main() {
  const testBusinessId = '863b4f7b-7a8e-4ffa-a4aa-e4cd453613af';
  const exactSaleId = '38bb56fd-d639-462d-9e52-023cd9a42c30';

  final exactSale = Sale(
    id: exactSaleId,
    businessId: testBusinessId,
    locationId: 'loc-winst-sai-kalyan',
    locationName: 'Winst sai kalyan',
    saleNumber: 'TS-2026-000001',
    customerId: 'cust-azhar-001',
    customerName: 'Azhar',
    customerPhone: '+91 98765 43210',
    status: 'completed',
    subtotalMinor: 60000,
    discountMinor: 0,
    taxMinor: 0,
    totalMinor: 60000,
    currencyCode: 'INR',
    completedAt: DateTime.parse('2026-10-07T15:40:01.000Z'),
    createdAt: DateTime.parse('2026-10-07T15:38:00.000Z'),
    cashierName: 'Azhar Admin',
    items: const [
      SaleItem(
        id: 'item-1',
        saleId: exactSaleId,
        productId: 'prod-1',
        productNameSnapshot: 'product1',
        variantTitleSnapshot: 'White / S',
        skuSnapshot: 'TS-PRO-WHT-S',
        unitPriceMinor: 30000,
        quantity: 1,
        taxableAmountMinor: 30000,
        lineTotalMinor: 30000,
      ),
      SaleItem(
        id: 'item-2',
        saleId: exactSaleId,
        productId: 'prod-1',
        productNameSnapshot: 'product1',
        variantTitleSnapshot: 'White / XS',
        skuSnapshot: 'TS-PRO-WHT-XS',
        unitPriceMinor: 30000,
        quantity: 1,
        taxableAmountMinor: 30000,
        lineTotalMinor: 30000,
      ),
    ],
    payments: const [
      SalePayment(
        id: 'pay-1',
        saleId: exactSaleId,
        businessId: testBusinessId,
        paymentMethod: 'upi',
        amountMinor: 60000,
        currencyCode: 'INR',
        status: 'completed',
      ),
    ],
  );

  setUp(() {
    SalesRepository.clearLocalSalesForTesting();
    CurrentBusinessService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      roleName: 'Owner',
    );

    CurrentBusinessService.instance.setCurrentBusiness(
      Business(
        id: testBusinessId,
        ownerUserId: 'owner-test',
        legalName: 'ThreadStock Store',
        businessType: 'retail',
        countryCode: 'IN',
        currencyCode: 'INR',
        locationRange: '1',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
  });

  Widget createWidgetUnderTest(String saleId) {
    return MaterialApp(
      home: Scaffold(body: SaleDetailView(saleId: saleId)),
    );
  }

  testWidgets(
    'SaleDetailView renders real database records for exact sale ID 38bb56fd-d639-462d-9e52-023cd9a42c30',
    (tester) async {
      SalesRepository.seedLocalSaleForTesting(exactSale);

      await tester.pumpWidget(createWidgetUnderTest(exactSaleId));
      await tester.pumpAndSettle();

      // 1. Header displays sale_number and status, NOT raw UUID as title
      expect(find.text('Sale TS-2026-000001'), findsWidgets);
      expect(find.text('Completed'), findsWidgets);
      expect(
        find.text('Sale 38bb56fd-d639-462d-9e52-023cd9a42c30'),
        findsNothing,
      );

      // 2. Customer name resolved from joined entity
      expect(find.text('Azhar'), findsOneWidget);
      expect(find.text('Walk-in Customer'), findsNothing);

      // 3. Location resolved from joined entity
      expect(find.text('Winst sai kalyan'), findsOneWidget);
      expect(find.text('Primary Store'), findsNothing);

      // 4. Cashier resolved from profile
      expect(find.text('Cashier: Azhar Admin'), findsOneWidget);
      expect(find.text('Cashier: Staff'), findsNothing);
      expect(find.text('Staff Member'), findsNothing);

      // 5. Items card displays 2 real items with snapshots
      expect(find.text('Items (2)'), findsOneWidget);
      expect(find.text('product1'), findsNWidgets(2));
      expect(find.text('White / S'), findsOneWidget);
      expect(find.text('TS-PRO-WHT-S'), findsOneWidget);
      expect(find.text('White / XS'), findsOneWidget);
      expect(find.text('TS-PRO-WHT-XS'), findsOneWidget);

      // 6. Totals reflect ₹600 subtotal, ₹0 discount, GST ₹0, ₹600 total charged
      expect(find.text('₹600'), findsWidgets);
      expect(find.text('Total Charged'), findsOneWidget);
      expect(find.text('GST'), findsOneWidget);
      expect(find.text('₹0'), findsWidgets);

      // 7. Payment method shows UPI Paid, NOT generic Payment Card / Digital
      expect(find.text('UPI ₹600'), findsOneWidget);
      expect(find.text('Paid'), findsNWidgets(2));
      expect(find.text('Payment Card / Digital'), findsNothing);

      // 8. Fabricated activity timeline items are removed
      expect(find.text('Invoice Printed & Finalized'), findsNothing);
      expect(find.text('Payment authorized successfully'), findsNothing);
      expect(find.text('Transaction Initiated'), findsNothing);

      // Factual milestones exist
      expect(find.text('Sale created'), findsOneWidget);
      expect(find.text('Sale completed'), findsOneWidget);
      expect(
        find.textContaining('Payment recorded (UPI ₹600)'),
        findsOneWidget,
      );

      // 9. Dead/duplicate actions removed: no Apply Discount, no duplicate Create Return, no Edit customer
      expect(find.text('Apply Discount'), findsNothing);
      expect(find.text('Create Return'), findsNothing);
      expect(find.text('Edit'), findsNothing);

      // Single return action exists
      expect(find.text('Return Items'), findsOneWidget);
    },
  );

  testWidgets(
    'SaleDetailView shows Walk-in Customer only when customerId is null',
    (tester) async {
      final walkInSale = Sale(
        id: 'walkin-sale-uuid',
        businessId: testBusinessId,
        locationId: 'loc-winst-sai-kalyan',
        locationName: 'Winst sai kalyan',
        saleNumber: 'TS-2026-000002',
        customerId: null,
        customerName: null,
        status: 'completed',
        subtotalMinor: 30000,
        totalMinor: 30000,
        currencyCode: 'INR',
        items: const [
          SaleItem(
            id: 'item-walkin-1',
            saleId: 'walkin-sale-uuid',
            skuSnapshot: 'TS-WALKIN-1',
            productNameSnapshot: 'Scarf',
            unitPriceMinor: 30000,
            quantity: 1,
            taxableAmountMinor: 30000,
            lineTotalMinor: 30000,
          ),
        ],
        payments: const [
          SalePayment(
            id: 'pay-walkin-1',
            saleId: 'walkin-sale-uuid',
            businessId: testBusinessId,
            paymentMethod: 'cash',
            amountMinor: 30000,
            status: 'completed',
          ),
        ],
      );
      SalesRepository.seedLocalSaleForTesting(walkInSale);

      await tester.pumpWidget(createWidgetUnderTest('walkin-sale-uuid'));
      await tester.pumpAndSettle();

      expect(find.text('Walk-in Customer'), findsOneWidget);
      expect(find.text('CASH ₹300'), findsOneWidget);
    },
  );

  testWidgets(
    'SaleDetailView shows explicit error state and Retry button when sale is not found',
    (tester) async {
      await tester.pumpWidget(createWidgetUnderTest('non-existent-uuid-999'));
      await tester.pumpAndSettle();

      // Must show explicit error state
      expect(find.text("We couldn't load this sale."), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // Must NOT show fake fallback transaction data
      expect(find.text('Primary Store'), findsNothing);
      expect(find.text('Items (0)'), findsNothing);
      expect(find.text('Walk-in Customer'), findsNothing);

      // Now seed the sale with that ID and press Retry
      final retrySale = Sale(
        id: 'non-existent-uuid-999',
        businessId: testBusinessId,
        locationId: 'loc-winst-sai-kalyan',
        locationName: 'Winst sai kalyan',
        saleNumber: 'TS-2026-000009',
        status: 'completed',
        subtotalMinor: 50000,
        totalMinor: 50000,
        items: const [],
      );
      SalesRepository.seedLocalSaleForTesting(retrySale);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      // Now renders the sale!
      expect(find.text('Sale TS-2026-000009'), findsWidgets);
      expect(find.text("We couldn't load this sale."), findsNothing);
    },
  );

  testWidgets('SaleDetailView properly handles split payment breakdown', (
    tester,
  ) async {
    final splitSale = Sale(
      id: 'split-sale-uuid',
      businessId: testBusinessId,
      locationId: 'loc-winst-sai-kalyan',
      locationName: 'Winst sai kalyan',
      saleNumber: 'TS-2026-000003',
      customerId: 'cust-split',
      customerName: 'Rohit',
      status: 'completed',
      subtotalMinor: 60000,
      totalMinor: 60000,
      currencyCode: 'INR',
      items: const [
        SaleItem(
          id: 'item-split-1',
          saleId: 'split-sale-uuid',
          skuSnapshot: 'TS-SPLIT-1',
          productNameSnapshot: 'Shirt',
          unitPriceMinor: 60000,
          quantity: 1,
          taxableAmountMinor: 60000,
          lineTotalMinor: 60000,
        ),
      ],
      payments: const [
        SalePayment(
          id: 'pay-split-1',
          saleId: 'split-sale-uuid',
          businessId: testBusinessId,
          paymentMethod: 'cash',
          amountMinor: 40000,
          status: 'completed',
        ),
        SalePayment(
          id: 'pay-split-2',
          saleId: 'split-sale-uuid',
          businessId: testBusinessId,
          paymentMethod: 'upi',
          amountMinor: 20000,
          status: 'completed',
        ),
      ],
    );
    SalesRepository.seedLocalSaleForTesting(splitSale);

    await tester.pumpWidget(createWidgetUnderTest('split-sale-uuid'));
    await tester.pumpAndSettle();

    expect(find.text('CASH ₹400'), findsOneWidget);
    expect(find.text('UPI ₹200'), findsOneWidget);
    expect(
      find.text('Paid'),
      findsNWidgets(4),
    ); // 2 in right card, 2 in timeline
  });

  testWidgets(
    'SaleDetailView displays factual return milestone when return exists',
    (tester) async {
      SalesRepository.seedLocalSaleForTesting(exactSale);

      final testReturn = SaleReturn(
        id: 'ret-uuid-001',
        saleId: exactSaleId,
        number: 'RET-0001',
        saleNumber: 'TS-2026-000001',
        customer: 'Azhar',
        location: 'Winst sai kalyan',
        createdAt: DateTime.parse('2026-10-07T16:00:00.000Z'),
        status: 'completed',
        reason: 'Wrong size',
        currencyCode: 'INR',
        totalMinor: 30000,
        lines: const [],
      );
      SalesRepository.addLocalSaleReturnForTesting(testReturn);

      await tester.pumpWidget(createWidgetUnderTest(exactSaleId));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Return #RET-0001 created (₹300)'),
        findsOneWidget,
      );
    },
  );
}
