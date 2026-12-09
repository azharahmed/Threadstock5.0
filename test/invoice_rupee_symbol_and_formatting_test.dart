import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/sales/domain/models/invoice_data.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';
import 'package:threadstock/features/sales/domain/models/sale_payment.dart';
import 'package:threadstock/features/sales/domain/services/invoice_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  InvoiceData buildTestInvoice({
    String currencyCode = 'INR',
    int subtotalMinor = 12500000,
    int discountMinor = 14850,
    int taxMinor = 150,
    int totalMinor = 12485300,
    List<SaleItem>? customItems,
    List<SalePayment>? customPayments,
  }) {
    final sale = Sale(
      id: 'sale-test-001',
      businessId: 'biz-001',
      locationId: 'loc-001',
      saleNumber: 'INV-2026-0001',
      currencyCode: currencyCode,
      status: 'completed',
      subtotalMinor: subtotalMinor,
      discountMinor: discountMinor,
      taxMinor: taxMinor,
      totalMinor: totalMinor,
      createdAt: DateTime(2026, 9, 29, 10, 30),
      completedAt: DateTime(2026, 9, 29, 10, 32),
      note: 'Verified Rupee Symbol Test Invoice',
    );

    final items =
        customItems ??
        [
          const SaleItem(
            id: 'item-1',
            saleId: 'sale-test-001',
            productId: 'prod-1',
            quantity: 1,
            unitPriceMinor: 15000, // ₹150 or ₹150.00
            discountMinor: 150, // ₹1.50
            taxableAmountMinor: 14850,
            taxMinor: 150, // ₹1.50
            lineTotalMinor: 15000, // ₹150 or ₹150.00
            productNameSnapshot: 'Linen Shirt',
            skuSnapshot: 'SHIRT-LINEN-01',
            variantTitleSnapshot: 'Medium / Blue',
          ),
          const SaleItem(
            id: 'item-2',
            saleId: 'sale-test-001',
            productId: 'prod-2',
            quantity: 1,
            unitPriceMinor: 150000, // ₹1,500 or ₹1,500.00
            discountMinor: 14850, // ₹148.50
            taxableAmountMinor: 135150,
            taxMinor: 150, // ₹1.50
            lineTotalMinor: 135300, // ₹1,353.00
            productNameSnapshot: 'Merino Wool Blazer',
            skuSnapshot: 'BLZ-WOOL-02',
            variantTitleSnapshot: 'Large / Navy',
          ),
          const SaleItem(
            id: 'item-3',
            saleId: 'sale-test-001',
            productId: 'prod-3',
            quantity: 1,
            unitPriceMinor: 1234567, // ₹12,345.67
            discountMinor: 0,
            taxableAmountMinor: 1234567,
            taxMinor: 0,
            lineTotalMinor: 1234567,
            productNameSnapshot: 'Silk Evening Gown',
            skuSnapshot: 'DRS-SILK-03',
            variantTitleSnapshot: 'Small / Emerald',
          ),
          const SaleItem(
            id: 'item-4',
            saleId: 'sale-test-001',
            productId: 'prod-4',
            quantity: 1,
            unitPriceMinor: 12500000, // ₹1,25,000 or ₹1,25,000.00
            discountMinor: 0,
            taxableAmountMinor: 12500000,
            taxMinor: 0,
            lineTotalMinor: 12500000,
            productNameSnapshot: 'Bespoke Cashmere Overcoat',
            skuSnapshot: 'OVC-CSH-04',
            variantTitleSnapshot: 'Tailored',
          ),
        ];

    final payments =
        customPayments ??
        [
          SalePayment(
            id: 'pay-1',
            saleId: 'sale-test-001',
            businessId: 'biz-001',
            paymentMethod: 'UPI',
            amountMinor: 14850, // ₹148.50
            createdAt: DateTime(2026, 9, 29, 10, 31),
          ),
          SalePayment(
            id: 'pay-2',
            saleId: 'sale-test-001',
            businessId: 'biz-001',
            paymentMethod: 'Card',
            amountMinor: 12470450, // ₹1,24,704.50
            createdAt: DateTime(2026, 9, 29, 10, 32),
          ),
        ];

    const business = InvoiceBusinessInfo(
      id: 'biz-001',
      displayName: 'ThreadStock Atelier',
      legalName: 'ThreadStock Luxury Textiles Private Limited',
      streetAddress: '100 Feet Road, Indiranagar',
      city: 'Bengaluru',
      postalCode: '560038',
      phone: '+91 99866 45729',
      email: 'billing@threadstock.io',
      website: 'www.threadstock.io',
      isGstRegistered: true,
      gstin: '29AABCU9603R1Z7',
    );

    const location = InvoiceLocationInfo(
      id: 'loc-001',
      name: 'Flagship Store Bengaluru',
      streetAddress: 'Indiranagar 100ft Rd',
      city: 'Bengaluru',
      postalCode: '560038',
    );

    const customer = InvoiceCustomerInfo(
      id: 'cust-001',
      name: 'Azhar Ahmed',
      phone: '+91 99866 45729',
      email: 'azhar@example.com',
    );

    return InvoiceData(
      sale: sale,
      items: items,
      payments: payments,
      business: business,
      location: location,
      customer: customer,
      cashierName: 'Aarav Sharma',
    );
  }

  group('Invoice Currency Formatter & Rupee Symbol', () {
    test('Correctly maps currency codes without hardcoding', () {
      expect(InvoiceData.currencySymbolFor('INR'), equals('₹'));
      expect(InvoiceData.currencySymbolFor('USD'), equals('\$'));
      expect(InvoiceData.currencySymbolFor('AED'), equals('د.إ'));
      expect(InvoiceData.currencySymbolFor('EUR'), equals('€'));
      expect(InvoiceData.currencySymbolFor('GBP'), equals('£'));
      expect(InvoiceData.currencySymbolFor('JPY'), equals('¥'));
      expect(InvoiceData.currencySymbolFor('CAD'), equals('CA\$'));
      expect(InvoiceData.currencySymbolFor('AUD'), equals('A\$'));
      expect(InvoiceData.currencySymbolFor('SGD'), equals('S\$'));
      expect(InvoiceData.currencySymbolFor(null), equals('₹'));
    });

    test('Never replaces ₹ with Rs. or INR', () {
      final inv = buildTestInvoice(currencyCode: 'INR');
      final formatted = inv.formatCurrency(150);
      expect(formatted, contains('₹'));
      expect(formatted, isNot(contains('Rs.')));
      expect(formatted, isNot(contains('INR')));
    });

    test(
      'Formats exact expected currency values with Indian number grouping',
      () {
        final inv = buildTestInvoice(currencyCode: 'INR');

        // Test Section 5 exact values:
        // ₹0
        expect(inv.formatCurrency(0), equals('₹0'));
        // ₹1.50
        expect(inv.formatCurrency(1.50), equals('₹1.50'));
        // ₹150
        expect(inv.formatCurrency(150), equals('₹150'));
        // ₹148.50
        expect(inv.formatCurrency(148.50), equals('₹148.50'));
        // ₹1,500
        expect(inv.formatCurrency(1500), equals('₹1,500'));
        // ₹12,345.67
        expect(inv.formatCurrency(12345.67), equals('₹12,345.67'));
        // ₹1,25,000 (Indian grouping: lakhs)
        expect(inv.formatCurrency(125000), equals('₹1,25,000'));

        // Test Section 2 exact values (with 2 decimal places):
        // ₹150.00
        expect(inv.formatCurrency(150, showDecimals: true), equals('₹150.00'));
        // ₹1.50
        expect(inv.formatCurrency(1.50, showDecimals: true), equals('₹1.50'));
        // ₹148.50
        expect(
          inv.formatCurrency(148.50, showDecimals: true),
          equals('₹148.50'),
        );
        // ₹1,500.00
        expect(
          inv.formatCurrency(1500, showDecimals: true),
          equals('₹1,500.00'),
        );
        // ₹1,25,000.00
        expect(
          inv.formatCurrency(125000, showDecimals: true),
          equals('₹1,25,000.00'),
        );
      },
    );

    test(
      'formatCurrencyMinor operates accurately on integer cent/paise snapshots',
      () {
        final inv = buildTestInvoice(currencyCode: 'INR');

        expect(inv.formatCurrencyMinor(0), equals('₹0'));
        expect(inv.formatCurrencyMinor(150), equals('₹1.50'));
        expect(inv.formatCurrencyMinor(15000), equals('₹150'));
        expect(
          inv.formatCurrencyMinor(15000, showDecimals: true),
          equals('₹150.00'),
        );
        expect(inv.formatCurrencyMinor(14850), equals('₹148.50'));
        expect(inv.formatCurrencyMinor(150000), equals('₹1,500'));
        expect(
          inv.formatCurrencyMinor(150000, showDecimals: true),
          equals('₹1,500.00'),
        );
        expect(inv.formatCurrencyMinor(1234567), equals('₹12,345.67'));
        expect(inv.formatCurrencyMinor(12500000), equals('₹1,25,000'));
        expect(
          inv.formatCurrencyMinor(12500000, showDecimals: true),
          equals('₹1,25,000.00'),
        );
      },
    );

    test(
      'Preserves other currencies (USD, AED) with proper symbols and locale grouping',
      () {
        final usdInvoice = buildTestInvoice(currencyCode: 'USD');
        expect(usdInvoice.currencySymbol, equals('\$'));
        expect(usdInvoice.formatCurrency(150), equals('\$150'));
        expect(
          usdInvoice.formatCurrency(150, showDecimals: true),
          equals('\$150.00'),
        );
        expect(
          usdInvoice.formatCurrency(125000),
          equals('\$125,000'),
        ); // US grouping
        expect(
          usdInvoice.formatCurrency(125000, showDecimals: true),
          equals('\$125,000.00'),
        );

        final aedInvoice = buildTestInvoice(currencyCode: 'AED');
        expect(aedInvoice.currencySymbol, equals('د.إ'));
        expect(aedInvoice.formatCurrency(150), equals('د.إ 150'));
        expect(
          aedInvoice.formatCurrency(150, showDecimals: true),
          equals('د.إ 150.00'),
        );
        expect(aedInvoice.formatCurrency(125000), equals('د.إ 125,000'));
        expect(
          aedInvoice.formatCurrency(125000, showDecimals: true),
          equals('د.إ 125,000.00'),
        );
      },
    );

    test('Invoice sections display exact rupee amounts', () {
      final inv = buildTestInvoice(
        subtotalMinor: 15000, // ₹150
        discountMinor: 150, // ₹1.50
        taxMinor: 0,
        totalMinor: 14850, // ₹148.50
        customPayments: [
          SalePayment(
            id: 'pay-single',
            saleId: 'sale-test-001',
            businessId: 'biz-001',
            paymentMethod: 'UPI',
            amountMinor: 14850,
          ),
        ],
      );

      expect(inv.formatCurrencyMinor(inv.subtotalMinor), equals('₹150'));
      expect(inv.formatCurrencyMinor(inv.discountMinor), equals('₹1.50'));
      expect(inv.formatCurrencyMinor(inv.totalMinor), equals('₹148.50'));

      // Payments
      final pay1 = inv.payments.first;
      expect(inv.formatCurrencyMinor(pay1.amountMinor), equals('₹148.50'));
      expect(inv.formatCurrencyMinor(inv.totalPaidMinor), equals('₹148.50'));

      // Items
      final item = inv.items.first;
      expect(inv.formatCurrencyMinor(item.unitPriceMinor), equals('₹150'));
      expect(inv.formatCurrencyMinor(item.discountMinor), equals('₹1.50'));
      expect(inv.formatCurrencyMinor(item.lineTotalMinor), equals('₹150'));

      // WhatsApp message contains ₹
      final msg = inv.generateWhatsAppMessage();
      expect(msg, contains('₹148.50'));
    });
  });

  group('Invoice PDF Generation with Embedded Unicode Font', () {
    test(
      'Generates A4 invoice PDF with real ₹ glyphs without errors',
      () async {
        final inv = buildTestInvoice(currencyCode: 'INR');
        final pdfBytes = await InvoicePdfService.instance.generateInvoicePdf(
          inv,
          format: InvoiceFormat.a4,
        );

        expect(pdfBytes, isNotNull);
        expect(pdfBytes.length, greaterThan(1000));
        // Standard PDF magic header %PDF-
        expect(String.fromCharCodes(pdfBytes.take(5)), equals('%PDF-'));
      },
    );

    test(
      'Generates 80mm thermal receipt PDF with real ₹ glyphs without errors',
      () async {
        final inv = buildTestInvoice(currencyCode: 'INR');
        final pdfBytes = await InvoicePdfService.instance.generateInvoicePdf(
          inv,
          format: InvoiceFormat.thermal80mm,
        );

        expect(pdfBytes, isNotNull);
        expect(pdfBytes.length, greaterThan(1000));
        expect(String.fromCharCodes(pdfBytes.take(5)), equals('%PDF-'));
      },
    );

    test(
      'Generates international currency invoices (USD, AED) without errors',
      () async {
        final usdInvoice = buildTestInvoice(currencyCode: 'USD');
        final usdBytes = await InvoicePdfService.instance.generateInvoicePdf(
          usdInvoice,
        );
        expect(usdBytes.length, greaterThan(1000));

        final aedInvoice = buildTestInvoice(currencyCode: 'AED');
        final aedBytes = await InvoicePdfService.instance.generateInvoicePdf(
          aedInvoice,
        );
        expect(aedBytes.length, greaterThan(1000));
      },
    );

    test(
      'Preserves invoice data integrity: saleNumber, customer, items, location, cashier',
      () {
        final inv = buildTestInvoice();
        expect(inv.saleNumber, equals('INV-2026-0001'));
        expect(inv.customer.name, equals('Azhar Ahmed'));
        expect(inv.business.effectiveName, equals('ThreadStock Atelier'));
        expect(inv.location.name, equals('Flagship Store Bengaluru'));
        expect(inv.cashierName, equals('Aarav Sharma'));
        expect(inv.items.length, equals(4));
        expect(inv.payments.length, equals(2));
        expect(inv.hasDiscount, isTrue);
        expect(inv.hasTax, isTrue);
      },
    );
  });
}
