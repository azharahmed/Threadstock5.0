class CustomerCommerceSummary {
  final String customerId;
  final int orders;
  final int grossSpendMinor;
  final int totalRefundsMinor;
  final int returnCount;
  final DateTime? lastPurchaseDate;

  const CustomerCommerceSummary({
    required this.customerId,
    required this.orders,
    int? lifetimeSpendMinor,
    int? grossSpendMinor,
    this.totalRefundsMinor = 0,
    this.returnCount = 0,
    this.lastPurchaseDate,
  }) : grossSpendMinor = grossSpendMinor ?? lifetimeSpendMinor ?? 0;

  /// Net customer spend: Completed purchases minus completed returns.
  int get lifetimeSpendMinor => grossSpendMinor - totalRefundsMinor;
  int get aovMinor => orders > 0 ? (grossSpendMinor / orders).round() : 0;
  double get lifetimeSpend => lifetimeSpendMinor / 100.0;
  double get grossSpend => grossSpendMinor / 100.0;
  double get totalRefunds => totalRefundsMinor / 100.0;
  double get aov => aovMinor / 100.0;
}

class CustomerMetrics {
  final int totalCustomers;
  final int totalOrders;
  final int avgLifetimeSpendMinor;
  final double? repeatPurchaseRate;
  final Map<String, CustomerCommerceSummary> customerSummaries;
  final int totalReturns;
  final int totalRefundsMinor;

  const CustomerMetrics({
    required this.totalCustomers,
    required this.totalOrders,
    required this.avgLifetimeSpendMinor,
    this.repeatPurchaseRate,
    this.customerSummaries = const {},
    this.totalReturns = 0,
    this.totalRefundsMinor = 0,
  });

  double get avgLifetimeSpend => avgLifetimeSpendMinor / 100.0;
  double get totalRefunds => totalRefundsMinor / 100.0;

  static const CustomerMetrics empty = CustomerMetrics(
    totalCustomers: 0,
    totalOrders: 0,
    avgLifetimeSpendMinor: 0,
    repeatPurchaseRate: null,
    customerSummaries: {},
    totalReturns: 0,
    totalRefundsMinor: 0,
  );
}

class CustomerItemReturnDetail {
  final String returnId;
  final String returnNumber;
  final int quantity;
  final int refundMinor;
  final String? restockAction;
  final String? reason;
  final DateTime returnedAt;

  const CustomerItemReturnDetail({
    required this.returnId,
    required this.returnNumber,
    required this.quantity,
    required this.refundMinor,
    this.restockAction,
    this.reason,
    required this.returnedAt,
  });

  double get refund => refundMinor / 100.0;
}

class CustomerPurchaseItem {
  final String? id; // sale_item_id
  final String productName;
  final String? variantTitle;
  final String sku;
  final int quantity;
  final int lineTotalMinor;
  final int unitPriceMinor;
  final String? imageUrl;
  final int returnedQuantity;
  final int refundMinor;
  final List<CustomerItemReturnDetail> returns;

  const CustomerPurchaseItem({
    this.id,
    required this.productName,
    this.variantTitle,
    required this.sku,
    required this.quantity,
    required this.lineTotalMinor,
    required this.unitPriceMinor,
    this.imageUrl,
    this.returnedQuantity = 0,
    this.refundMinor = 0,
    this.returns = const [],
  });

  bool get isReturned => returnedQuantity > 0;
  bool get isFullyReturned => returnedQuantity >= quantity && quantity > 0;
  bool get isPartiallyReturned =>
      returnedQuantity > 0 && returnedQuantity < quantity;
  int get remainingQuantity => (quantity - returnedQuantity).clamp(0, quantity);

  double get lineTotal => lineTotalMinor / 100.0;
  double get unitPrice => unitPriceMinor / 100.0;
  double get refund => refundMinor / 100.0;
}

class CustomerSaleReturnSummary {
  final String id;
  final String returnNumber;
  final int refundTotalMinor;
  final String? reason;
  final String? restockAction;
  final DateTime createdAt;

  const CustomerSaleReturnSummary({
    required this.id,
    required this.returnNumber,
    required this.refundTotalMinor,
    this.reason,
    this.restockAction,
    required this.createdAt,
  });

  double get refundTotal => refundTotalMinor / 100.0;
}

class CustomerPurchaseRecord {
  final String saleId;
  final String saleNumber;
  final DateTime date;
  final String locationName;
  final int totalMinor;
  final int returnedTotalMinor;
  final String currencyCode;
  final String paymentMethod;
  final String returnStatus; // 'Completed', 'Partially Returned', 'Returned'
  final List<CustomerPurchaseItem> items;
  final List<CustomerSaleReturnSummary> returns;

  const CustomerPurchaseRecord({
    required this.saleId,
    required this.saleNumber,
    required this.date,
    required this.locationName,
    required this.totalMinor,
    this.returnedTotalMinor = 0,
    this.currencyCode = 'INR',
    required this.paymentMethod,
    required this.returnStatus,
    required this.items,
    this.returns = const [],
  });

  int get netTotalMinor => totalMinor - returnedTotalMinor;
  double get total => totalMinor / 100.0;
  double get returnedTotal => returnedTotalMinor / 100.0;
  double get netTotal => netTotalMinor / 100.0;
  bool get hasReturns =>
      returnedTotalMinor > 0 ||
      returnStatus == 'Partially Returned' ||
      returnStatus == 'Returned' ||
      returnStatus == 'Fully Returned';
}
