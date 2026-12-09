part of '../sales_repository.dart';

class SaleQuoteResult {
  final bool success;
  final SaleQuote? quote;
  final String? errorMessage;

  const SaleQuoteResult({required this.success, this.quote, this.errorMessage});
}

class CompleteSaleResult {
  final bool success;
  final Sale? sale;
  final String? errorMessage;

  const CompleteSaleResult({
    required this.success,
    this.sale,
    this.errorMessage,
  });
}

class HeldStockWarning {
  final String productName;
  final String? sku;
  final int requested;
  final int available;

  const HeldStockWarning({
    required this.productName,
    this.sku,
    required this.requested,
    required this.available,
  });
}

class ResumeHeldSaleResult {
  final bool success;
  final Sale? sale;
  final List<HeldStockWarning> stockWarnings;
  final Map<String, int> availableQtyByVariant;
  final String? errorMessage;

  const ResumeHeldSaleResult({
    required this.success,
    this.sale,
    this.stockWarnings = const [],
    this.availableQtyByVariant = const {},
    this.errorMessage,
  });
}

enum HeldSalesStatus { initial, loading, success, networkError }

class HeldSalesFetchException implements Exception {
  final Object originalError;
  final String message;
  final bool isNetworkError;
  final List<Sale>? staleSales;

  const HeldSalesFetchException({
    required this.originalError,
    required this.message,
    required this.isNetworkError,
    this.staleSales,
  });

  @override
  String toString() => message;
}

class HeldSalesCount extends ChangeNotifier {
  HeldSalesCount._();

  static final HeldSalesCount instance = HeldSalesCount._();

  int count = 0;
  HeldSalesStatus status = HeldSalesStatus.initial;
  bool isStale = false;
  Object? lastError;

  bool get isNetworkError => status == HeldSalesStatus.networkError;
  bool get isSuccess => status == HeldSalesStatus.success;

  void setCount(int value) {
    status = HeldSalesStatus.success;
    isStale = false;
    lastError = null;
    if (count == value) return;
    count = value;
    notifyListeners();
  }

  void setNetworkError(Object error, {int? fallbackCount}) {
    status = HeldSalesStatus.networkError;
    isStale = true;
    lastError = error;
    if (fallbackCount != null && count != fallbackCount) {
      count = fallbackCount;
    }
    notifyListeners();
  }

  void resetForTesting() {
    count = 0;
    status = HeldSalesStatus.initial;
    isStale = false;
    lastError = null;
  }
}

class CustomerChangeNotifier extends ChangeNotifier {
  CustomerChangeNotifier._();

  static final CustomerChangeNotifier instance = CustomerChangeNotifier._();

  void notifyCustomerChanged() {
    notifyListeners();
  }
}

class SalesChangeNotifier extends ChangeNotifier {
  SalesChangeNotifier._();
  static final instance = SalesChangeNotifier._();
  void notifySalesChanged({String? businessId, String? locationId}) {
    notifyListeners();
    if (businessId != null && businessId.isNotEmpty) {
      ReportingRefreshCoordinator.instance.notifySalesDataChanged(
        businessId: businessId,
        locationId: locationId,
      );
    }
  }
}
