// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../sales_page.dart';

enum SalesPageMode {
  analytics,
  overview,
  newSale,
  saleDetail,
  heldSales,
  invoice,
  customers,
  returnExchange,
}

class _SaleItem {
  const _SaleItem({
    required this.title,
    required this.variantInfo,
    required this.price,
    this.imageUrl,
    this.quantity = 1,
    this.productId,
    this.variantId,
    this.sku,
    this.saleItemId = '',
  });

  final String title;
  final String variantInfo;
  final String price;
  final String? imageUrl;
  final int quantity;
  final String? productId;
  final String? variantId;
  final String? sku;
  final String saleItemId;
}

class _SalesTransaction {
  const _SalesTransaction({
    required this.id,
    required this.rawSaleId,
    required this.customerName,
    required this.itemsSummary,
    required this.location,
    required this.paymentMethod,
    required this.totalAmount,
    required this.status,
    required this.time,
    required this.cashier,
    required this.paymentDetails,
    required this.dateTime,
    required this.subtotal,
    required this.tax,
    required this.totalWithTax,
    required this.items,
    this.rawTotal = 0.0,
    this.primaryProductName = '',
    this.primaryVariantInfo = '',
    this.primaryImageUrl,
    this.itemCount = 0,
    this.locationId = '',
    this.createdAt,
    this.derivedStatus = 'Completed',
    this.returnedAmountMinor = 0,
    this.transactionType = SalesTransactionType.sale,
    this.returnId,
    this.returnNumber,
    this.transactionAmountMinor = 0,
  });

  final String id;
  final String rawSaleId;
  final String customerName;
  final String itemsSummary;
  final String location;
  final String paymentMethod;
  final String totalAmount;
  final String status;
  final String time;
  final String cashier;
  final String paymentDetails;
  final String dateTime;
  final String subtotal;
  final String? tax;
  final String totalWithTax;
  final List<_SaleItem> items;
  final double rawTotal;
  final String primaryProductName;
  final String primaryVariantInfo;
  final String? primaryImageUrl;
  final int itemCount;
  final String locationId;
  final DateTime? createdAt;
  final String derivedStatus;
  final int returnedAmountMinor;
  final SalesTransactionType transactionType;
  final String? returnId;
  final String? returnNumber;
  final int transactionAmountMinor;

  bool get isReturn =>
      transactionType == SalesTransactionType.returnTransaction;
  bool get isSale => transactionType == SalesTransactionType.sale;
}
