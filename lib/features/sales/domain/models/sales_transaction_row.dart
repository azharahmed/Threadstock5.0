import 'package:intl/intl.dart';

enum SalesTransactionType {
  sale,
  returnTransaction;

  static SalesTransactionType fromString(String value) {
    if (value.toLowerCase() == 'return' ||
        value.toLowerCase() == 'returntransaction') {
      return SalesTransactionType.returnTransaction;
    }
    return SalesTransactionType.sale;
  }
}

class SalesTransactionRow {
  final String transactionId;
  final SalesTransactionType type;

  final String saleId;
  final String saleNumber;

  final String? returnId;
  final String? returnNumber;

  final String businessId;
  final String? locationId;
  final String locationName;

  final String? customerId;
  final String customerName;
  final String? customerPhone;

  final String paymentMethod;
  final DateTime eventAt;

  final int originalTotalMinor;
  final int transactionAmountMinor;
  final int returnedTotalMinor;

  final int purchasedQuantity;
  final int returnedQuantity;

  final String displayStatus;

  final String? productPreview;
  final String? variantPreview;
  final String? skuPreview;
  final String? imageUrl;
  final int additionalItemCount;

  final List<dynamic> items;
  final List<dynamic> payments;

  const SalesTransactionRow({
    required this.transactionId,
    required this.type,
    required this.saleId,
    required this.saleNumber,
    this.returnId,
    this.returnNumber,
    required this.businessId,
    this.locationId,
    this.locationName = 'Main Store',
    this.customerId,
    this.customerName = 'Walk-in',
    this.customerPhone,
    this.paymentMethod = 'Cash',
    required this.eventAt,
    this.originalTotalMinor = 0,
    required this.transactionAmountMinor,
    this.returnedTotalMinor = 0,
    this.purchasedQuantity = 1,
    this.returnedQuantity = 0,
    this.displayStatus = 'Completed',
    this.productPreview,
    this.variantPreview,
    this.skuPreview,
    this.imageUrl,
    this.additionalItemCount = 0,
    this.items = const [],
    this.payments = const [],
  });

  bool get isSale => type == SalesTransactionType.sale;
  bool get isReturn => type == SalesTransactionType.returnTransaction;

  double get rawTotal => transactionAmountMinor.abs() / 100.0;

  String get formattedAmount {
    final currencyFormat = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    );
    final formatted = currencyFormat.format(
      transactionAmountMinor.abs() / 100.0,
    );
    if (transactionAmountMinor < 0) {
      return '-$formatted';
    }
    return formatted;
  }

  factory SalesTransactionRow.fromJson(Map<String, dynamic> json) {
    final rawType = json['transaction_type']?.toString() ?? 'sale';
    final parsedType = SalesTransactionType.fromString(rawType);

    DateTime parsedDate;
    final rawEventAt = json['event_at'];
    if (rawEventAt is DateTime) {
      parsedDate = rawEventAt;
    } else if (rawEventAt is String && rawEventAt.isNotEmpty) {
      parsedDate = DateTime.tryParse(rawEventAt) ?? DateTime.now();
    } else {
      parsedDate = DateTime.now();
    }

    return SalesTransactionRow(
      transactionId:
          json['transaction_id']?.toString() ??
          (parsedType == SalesTransactionType.sale
              ? 'sale_${json['sale_id']}'
              : 'return_${json['return_id']}'),
      type: parsedType,
      saleId: json['sale_id']?.toString() ?? '',
      saleNumber: json['sale_number']?.toString() ?? 'TS-UNKNOWN',
      returnId: json['return_id']?.toString(),
      returnNumber: json['return_number']?.toString(),
      businessId: json['business_id']?.toString() ?? '',
      locationId: json['location_id']?.toString(),
      locationName: json['location_name']?.toString() ?? '—',
      customerId: json['customer_id']?.toString(),
      customerName: json['customer_name']?.toString() ?? 'Walk-in',
      customerPhone: json['customer_phone']?.toString(),
      paymentMethod:
          json['payment_method']?.toString() ??
          (parsedType == SalesTransactionType.returnTransaction
              ? 'Refund'
              : 'Cash'),
      eventAt: parsedDate,
      originalTotalMinor: (json['original_total_minor'] as num?)?.toInt() ?? 0,
      transactionAmountMinor:
          (json['transaction_amount_minor'] as num?)?.toInt() ?? 0,
      returnedTotalMinor: (json['returned_total_minor'] as num?)?.toInt() ?? 0,
      purchasedQuantity: (json['purchased_quantity'] as num?)?.toInt() ?? 0,
      returnedQuantity: (json['returned_quantity'] as num?)?.toInt() ?? 0,
      displayStatus: json['display_status']?.toString() ?? 'Completed',
      productPreview: json['product_preview']?.toString(),
      variantPreview: json['variant_preview']?.toString(),
      skuPreview: json['sku_preview']?.toString(),
      imageUrl: json['image_url']?.toString(),
      additionalItemCount:
          (json['additional_item_count'] as num?)?.toInt() ?? 0,
      items: json['items'] is List ? json['items'] as List : const [],
      payments: json['payments'] is List ? json['payments'] as List : const [],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'transaction_id': transactionId,
      'transaction_type': type == SalesTransactionType.sale ? 'sale' : 'return',
      'sale_id': saleId,
      'sale_number': saleNumber,
      'return_id': returnId,
      'return_number': returnNumber,
      'business_id': businessId,
      'location_id': locationId,
      'location_name': locationName,
      'customer_id': customerId,
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'payment_method': paymentMethod,
      'event_at': eventAt.toIso8601String(),
      'original_total_minor': originalTotalMinor,
      'transaction_amount_minor': transactionAmountMinor,
      'returned_total_minor': returnedTotalMinor,
      'purchased_quantity': purchasedQuantity,
      'returned_quantity': returnedQuantity,
      'display_status': displayStatus,
      'product_preview': productPreview,
      'variant_preview': variantPreview,
      'sku_preview': skuPreview,
      'image_url': imageUrl,
      'additional_item_count': additionalItemCount,
      'items': items,
      'payments': payments,
    };
  }
}
