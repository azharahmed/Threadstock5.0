import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/core/widgets/threadstock_tooltip.dart';
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/sale_quote.dart';
import 'package:threadstock/features/sales/presentation/active_sale_session.dart';
import 'package:threadstock/features/sales/presentation/widgets/new_sale_view.dart';

import 'helpers/pos_test_actor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  const testBusinessId = '863b4f7b-7a8e-4ffa-a4aa-e4cd453613af';
  const testLocationId = 'bf4f8239-a054-4248-bce0-506c686549dd';

  final testLocation = StockLocation(
    id: testLocationId,
    businessId: testBusinessId,
    name: 'Main Store',
    locationType: 'store',
    status: 'active',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final apparelProduct = PosProduct(
    id: 'prod-apparel-1',
    title: 'Classic Linen Shirt',
    variantSubtitle: 'Black • M • SKU: CLS-BLK-M',
    imageAsset: '',
    price: 300,
    stockCount: 50,
    normalTags: const ['apparel'],
    highlightTag: '',
    variantId: 'var-1',
    sku: 'CLS-BLK-M',
    taxCategory: 'Apparel Standard (12% GST)',
  );

  final exemptProduct = PosProduct(
    id: 'prod-exempt-1',
    title: 'Raw Khadi Fabric',
    variantSubtitle: 'White • Meter • SKU: RKF-WHT-1',
    imageAsset: '',
    price: 300,
    stockCount: 50,
    normalTags: const ['fabric'],
    highlightTag: '',
    variantId: 'var-2',
    sku: 'RKF-WHT-1',
    taxCategory: 'Export Zero-Rated (0% GST)',
  );

  setUp(() {
    LocationRepository.clearLocalState();
    SalesRepository.clearLocalSalesForTesting();
    SalesRepository.forceQuoteFailureForTesting = false;
    ActiveSaleSession.instance.clear();
    CurrentBusinessService.instance.clear();
    AppPreferencesService.resetForTesting();
    AuthorizationService.instance.clear();

    CurrentBusinessService.instance.setCurrentBusiness(
      Business(
        id: testBusinessId,
        ownerUserId: 'owner-test',
        legalName: 'Launch Grid Business',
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
    SalesRepository.forceQuoteFailureForTesting = false;
    ActiveSaleSession.instance.clear();
    CurrentBusinessService.instance.clear();
    resetPosTestActor();
  });

  Widget createTestWidget({VoidCallback? onConfigureGst}) {
    return MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 1400,
          height: 1000,
          child: NewSaleView(onConfigureGst: onConfigureGst),
        ),
      ),
    );
  }

  group('ThreadStock GST / Tax Quote Engine Matrix', () {
    testWidgets(
      'India + GST not registered: shows GST Not applicable, tooltip, Configure GST link for owner, and allows sale at ₹300',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        SalesRepository.setLocalCommerceProfileForTesting(
          testBusinessId,
          isGstRegistered: false,
        );

        bool configureGstCalled = false;
        await tester.pumpWidget(
          createTestWidget(onConfigureGst: () => configureGstCalled = true),
        );
        await tester.pumpAndSettle();

        final dynamic state = tester.state(find.byType(NewSaleView));
        state.setCartItemsForTesting([
          PosCartItem(product: apparelProduct, quantity: 1),
        ]);
        await tester.pump();
        await state.executeTaxQuoteForTesting();
        await tester.pumpAndSettle();

        // Label: GST
        expect(find.text('GST'), findsOneWidget);
        // Value: Not applicable
        expect(find.text('Not applicable'), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('tax_amount_value'))).data,
          equals('Not applicable'),
        );
        // Authoritative Total: ₹300
        expect(
          tester.widget<Text>(find.byKey(const Key('total_amount_value'))).data,
          equals('₹300'),
        );

        // Tooltip for unregistered GST compliance
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is ThreadStockTooltip &&
                w.description.contains(
                  'not currently marked as GST registered',
                ),
          ),
          findsOneWidget,
        );

        // Configure GST link visible for owner
        expect(find.text('Configure GST'), findsOneWidget);
        await tester.tap(find.text('Configure GST'));
        await tester.pumpAndSettle();
        expect(configureGstCalled, isTrue);

        // Authoritative quote state
        final quote = state.currentQuoteForTesting as SaleQuote?;
        expect(quote, isNotNull);
        expect(quote!.gstRegistered, isFalse);
        expect(quote.taxMinor, equals(0));
        expect(quote.totalMinor, equals(30000));
      },
    );

    testWidgets(
      'India + GST not registered: regular cashier cannot see Configure GST link',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        authenticatePosTestActor(
          userId: 'cashier-test',
          businessId: testBusinessId,
          isOwner: false,
          permissions: {'sales.create', 'sales.view'},
          assignedLocationIds: {testLocationId},
        );
        SalesRepository.setLocalCommerceProfileForTesting(
          testBusinessId,
          isGstRegistered: false,
        );

        await tester.pumpWidget(createTestWidget());
        await tester.pumpAndSettle();

        final dynamic state = tester.state(find.byType(NewSaleView));
        state.setCartItemsForTesting([
          PosCartItem(product: apparelProduct, quantity: 1),
        ]);
        await tester.pump();
        await state.executeTaxQuoteForTesting();
        await tester.pumpAndSettle();

        // Label: GST, Value: Not applicable
        expect(find.text('GST'), findsOneWidget);
        expect(find.text('Not applicable'), findsOneWidget);

        // Configure GST link should NOT be present for regular cashier
        expect(find.text('Configure GST'), findsNothing);
      },
    );

    testWidgets(
      'India + GST registered + taxable category: server returns 12% GST, displayed as GST (12%) ₹36, total ₹336',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        SalesRepository.setLocalCommerceProfileForTesting(
          testBusinessId,
          isGstRegistered: true,
          gstin: '29ABCDE1234F1Z5',
        );

        await tester.pumpWidget(createTestWidget());
        await tester.pumpAndSettle();

        final dynamic state = tester.state(find.byType(NewSaleView));
        state.setCartItemsForTesting([
          PosCartItem(product: apparelProduct, quantity: 1),
        ]);
        await tester.pump();
        await state.executeTaxQuoteForTesting();
        await tester.pumpAndSettle();

        // Authoritative label: GST (12%)
        expect(find.text('GST (12%)'), findsOneWidget);
        // Tax value: ₹36
        expect(
          tester.widget<Text>(find.byKey(const Key('tax_amount_value'))).data,
          equals('₹36'),
        );
        // Total amount: ₹336
        expect(
          tester.widget<Text>(find.byKey(const Key('total_amount_value'))).data,
          equals('₹336'),
        );

        // Tooltip and Configure GST should not be present
        expect(find.text('Configure GST'), findsNothing);
        expect(find.text('Not applicable'), findsNothing);

        final quote = state.currentQuoteForTesting as SaleQuote?;
        expect(quote, isNotNull);
        expect(quote!.gstRegistered, isTrue);
        expect(quote.taxMinor, equals(3600));
        expect(quote.totalMinor, equals(33600));
      },
    );

    testWidgets(
      'India + GST registered + zero-rated/exempt category: returns ₹0 tax, total ₹300',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        SalesRepository.setLocalCommerceProfileForTesting(
          testBusinessId,
          isGstRegistered: true,
          gstin: '29ABCDE1234F1Z5',
        );

        await tester.pumpWidget(createTestWidget());
        await tester.pumpAndSettle();

        final dynamic state = tester.state(find.byType(NewSaleView));
        state.setCartItemsForTesting([
          PosCartItem(product: exemptProduct, quantity: 1),
        ]);
        await tester.pump();
        await state.executeTaxQuoteForTesting();
        await tester.pumpAndSettle();

        // Label: Tax (GST)
        expect(find.text('Tax (GST)'), findsOneWidget);
        // Tax value: ₹0
        expect(
          tester.widget<Text>(find.byKey(const Key('tax_amount_value'))).data,
          equals('₹0'),
        );
        // Total amount: ₹300
        expect(
          tester.widget<Text>(find.byKey(const Key('total_amount_value'))).data,
          equals('₹300'),
        );

        final quote = state.currentQuoteForTesting as SaleQuote?;
        expect(quote, isNotNull);
        expect(quote!.gstRegistered, isTrue);
        expect(quote.taxMinor, equals(0));
        expect(quote.totalMinor, equals(30000));
      },
    );

    testWidgets(
      'Discount applied: triggers new server quote and updates tax and total authoritatively',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        SalesRepository.setLocalCommerceProfileForTesting(
          testBusinessId,
          isGstRegistered: true,
          gstin: '29ABCDE1234F1Z5',
        );

        await tester.pumpWidget(createTestWidget());
        await tester.pumpAndSettle();

        final dynamic state = tester.state(find.byType(NewSaleView));
        state.setCartItemsForTesting([
          PosCartItem(product: apparelProduct, quantity: 1),
        ]);
        await tester.pump();
        await state.executeTaxQuoteForTesting();
        await tester.pumpAndSettle();

        // Initial 1 item: subtotal ₹300, tax ₹36, total ₹336
        expect(
          tester.widget<Text>(find.byKey(const Key('total_amount_value'))).data,
          equals('₹336'),
        );

        // Apply 10% discount: discount = ₹30, taxable = ₹270, tax = ₹32.40 (3240 minor), total = ₹302.40 (30240 minor)
        state.applyDiscountForTesting(
          type: SalesDiscountType.percentage,
          inputValue: 10.0,
        );
        await tester.pump();
        await state.executeTaxQuoteForTesting();
        await tester.pumpAndSettle();

        final quote = state.currentQuoteForTesting as SaleQuote?;
        expect(quote, isNotNull);
        expect(quote!.subtotalMinor, equals(30000));
        expect(quote.discountMinor, equals(3000));
        expect(quote.taxableAmountMinor, equals(27000));
        expect(quote.taxMinor, equals(3240));
        expect(quote.totalMinor, equals(30240));

        // Formatted with decimals
        expect(
          tester.widget<Text>(find.byKey(const Key('total_amount_value'))).data,
          equals('₹302.40'),
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('tax_amount_value'))).data,
          equals('₹32.40'),
        );
      },
    );

    testWidgets(
      'Quantity changed: triggers new server quote and recalculates authoritative tax',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        SalesRepository.setLocalCommerceProfileForTesting(
          testBusinessId,
          isGstRegistered: true,
          gstin: '29ABCDE1234F1Z5',
        );

        await tester.pumpWidget(createTestWidget());
        await tester.pumpAndSettle();

        final dynamic state = tester.state(find.byType(NewSaleView));
        // Add 2 items: subtotal ₹600, 12% tax = ₹72, total = ₹672
        state.setCartItemsForTesting([
          PosCartItem(product: apparelProduct, quantity: 2),
        ]);
        await tester.pump();
        await state.executeTaxQuoteForTesting();
        await tester.pumpAndSettle();

        final quote = state.currentQuoteForTesting as SaleQuote?;
        expect(quote, isNotNull);
        expect(quote!.subtotalMinor, equals(60000));
        expect(quote.taxMinor, equals(7200));
        expect(quote.totalMinor, equals(67200));

        expect(
          tester.widget<Text>(find.byKey(const Key('tax_amount_value'))).data,
          equals('₹72'),
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('total_amount_value'))).data,
          equals('₹672'),
        );
      },
    );

    testWidgets(
      'Loading state: retains previous valid quote, shows Calculating…, does not flash ₹0',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        SalesRepository.setLocalCommerceProfileForTesting(
          testBusinessId,
          isGstRegistered: true,
          gstin: '29ABCDE1234F1Z5',
        );

        await tester.pumpWidget(createTestWidget());
        await tester.pumpAndSettle();

        final dynamic state = tester.state(find.byType(NewSaleView));
        state.setCartItemsForTesting([
          PosCartItem(product: apparelProduct, quantity: 1),
        ]);
        await tester.pump();
        await state.executeTaxQuoteForTesting();
        await tester.pumpAndSettle();

        // Valid quote: total ₹336, tax ₹36
        expect(
          tester.widget<Text>(find.byKey(const Key('total_amount_value'))).data,
          equals('₹336'),
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('tax_amount_value'))).data,
          equals('₹36'),
        );

        // Mutate cart: increments quantity -> marks stale/loading
        state.setCartItemsForTesting([
          PosCartItem(product: apparelProduct, quantity: 2),
        ]);
        await tester.pump(); // do not await timer or execution yet

        // Tax row displays Calculating…
        expect(
          tester.widget<Text>(find.byKey(const Key('tax_amount_value'))).data,
          equals('Calculating…'),
        );

        // Total amount retains the valid total until new quote resolves
        expect(
          tester.widget<Text>(find.byKey(const Key('total_amount_value'))).data,
          equals('₹336'),
        );

        // Now execute the quote
        await state.executeTaxQuoteForTesting();
        await tester.pumpAndSettle();

        // Updated total ₹672
        expect(
          tester.widget<Text>(find.byKey(const Key('total_amount_value'))).data,
          equals('₹672'),
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('tax_amount_value'))).data,
          equals('₹72'),
        );
      },
    );

    testWidgets(
      'Connectivity / quotation failure: shows error message, blocks sale completion',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        SalesRepository.forceQuoteFailureForTesting = true;

        await tester.pumpWidget(createTestWidget());
        await tester.pumpAndSettle();

        final dynamic state = tester.state(find.byType(NewSaleView));
        state.setCartItemsForTesting([
          PosCartItem(product: apparelProduct, quantity: 1),
        ]);
        await tester.pump();
        await state.executeTaxQuoteForTesting();
        await tester.pumpAndSettle();

        // Tax row value shows Unavailable
        expect(
          tester.widget<Text>(find.byKey(const Key('tax_amount_value'))).data,
          equals('Unavailable'),
        );
        // Explanatory error message visible
        expect(
          find.text(
            "We couldn't calculate the sale total. Please retry before completing the sale.",
          ),
          findsWidgets,
        );

        // Attempting to complete sale is blocked
        final result = await state.completeSaleForTesting();
        expect(result.success, isFalse);
        expect(result.errorMessage, contains('valid tax quote is required'));
      },
    );

    testWidgets(
      'Receipt / invoice: line items and header tax agree with server quote',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        SalesRepository.setLocalCommerceProfileForTesting(
          testBusinessId,
          isGstRegistered: true,
          gstin: '29ABCDE1234F1Z5',
        );

        await tester.pumpWidget(createTestWidget());
        await tester.pumpAndSettle();

        final dynamic state = tester.state(find.byType(NewSaleView));
        state.setCartItemsForTesting([
          PosCartItem(product: apparelProduct, quantity: 1),
        ]);
        await tester.pump();
        await state.executeTaxQuoteForTesting();
        await tester.pumpAndSettle();

        final compResult = await state.completeSaleForTesting();
        expect(compResult.success, isTrue);
        final sale = compResult.sale;
        expect(sale, isNotNull);

        // Header tax
        expect(sale!.taxMinor, equals(3600));
        expect(sale.totalMinor, equals(33600));

        // Line tax
        expect(sale.items.length, equals(1));
        final line = sale.items.first;
        expect(line.taxMinor, equals(3600));
        expect(line.lineTotalMinor, equals(33600));

        // Invoice data
        final invoice = await SalesRepository.instance.loadInvoiceData(
          businessId: testBusinessId,
          saleId: sale.id,
          preloadedSale: sale,
        );
        expect(invoice, isNotNull);
        expect(invoice!.sale.taxMinor, equals(3600));
        expect(invoice.items.first.taxMinor, equals(3600));
      },
    );

    testWidgets('Split payment: uses server quoted total instead of local sum', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SalesRepository.setLocalCommerceProfileForTesting(
        testBusinessId,
        isGstRegistered: true,
        gstin: '29ABCDE1234F1Z5',
      );

      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      final dynamic state = tester.state(find.byType(NewSaleView));
      state.setCartItemsForTesting([
        PosCartItem(product: apparelProduct, quantity: 1),
      ]);
      await tester.pump();
      await state.executeTaxQuoteForTesting();
      await tester.pumpAndSettle();

      final quote = state.currentQuoteForTesting as SaleQuote?;
      expect(quote, isNotNull);
      expect(quote!.totalMinor, equals(33600));

      // Ensure split payment button reflects or operates against the quoted total
      expect(find.text('Split Payment'), findsOneWidget);
      await tester.tap(find.text('Split Payment'));
      await tester.pumpAndSettle();

      // In split dialog, total payable should be ₹336, not ₹300
      expect(find.text('₹336'), findsWidgets);
    });
  });
}
