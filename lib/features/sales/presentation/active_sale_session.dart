import 'package:flutter/foundation.dart';

import '../../../core/money/money_minor.dart';
import '../data/sales_repository.dart';
import '../domain/models/cart_payment_state.dart';
import '../domain/models/sale.dart';

export '../domain/models/cart_payment_state.dart';

class ActiveCartLine {
  const ActiveCartLine({
    required this.productId,
    required this.title,
    required this.sku,
    required this.variantSubtitle,
    required this.unitPriceMinor,
    required this.quantity,
    required this.stockCount,
    this.variantId,
    this.availableQty,
    this.costPriceMinor = 0,
    this.taxCategory,
    this.imageAsset = '',
    this.isCustom = false,
  });

  final String productId;
  final String? variantId;
  final String title;
  final String sku;
  final String variantSubtitle;
  final int unitPriceMinor;
  final int quantity;
  final int stockCount;
  final int? availableQty;
  final int costPriceMinor;
  final String? taxCategory;
  final String imageAsset;
  final bool isCustom;
}

/// In-memory cashier cart. Survives leaving New Sale so Resume can detect a conflict.
class ActiveSaleSession extends ChangeNotifier {
  ActiveSaleSession._();

  static final ActiveSaleSession instance = ActiveSaleSession._();

  List<ActiveCartLine> lines = const [];
  String discountType = 'percentage';
  double discountInput = 0;
  String? businessId;
  String? operationId;
  String? note;
  String? customerId;
  String? customerName;
  String? customerPhone;
  String? heldSaleId;
  String? locationId;
  String? locationName;
  List<HeldStockWarning> stockWarnings = const [];
  CartPaymentState paymentState = const CartPaymentState();

  bool get hasItems => lines.isNotEmpty;

  /// Canonical exact subtotal in minor currency units (paise/cents).
  int get subtotalMinor => MoneyMinor.sum(
    lines.map((line) => MoneyMinor.multiply(line.unitPriceMinor, line.quantity)),
  );

  /// Canonical exact discount in minor currency units (paise/cents).
  int get discountAmountMinor {
    final subMinor = subtotalMinor;
    if (discountInput <= 0 || subMinor <= 0) return 0;
    if (discountType == 'flat') {
      final inputPaise = MoneyMinor.fromMajor(discountInput);
      return inputPaise > subMinor ? subMinor : inputPaise;
    }
    final paise = ((subMinor * discountInput) / 100).round();
    return paise > subMinor ? subMinor : paise;
  }

  /// Canonical exact total in minor currency units (paise/cents).
  int get totalMinor {
    final net = subtotalMinor - discountAmountMinor;
    return net > 0 ? net : 0;
  }

  double get subtotal => MoneyMinor.toMajorDouble(subtotalMinor);

  double get discountAmount => MoneyMinor.toMajorDouble(discountAmountMinor);

  double get total => MoneyMinor.toMajorDouble(totalMinor);

  List<Map<String, dynamic>> itemPayload() {
    final totalSubMinor = subtotalMinor;
    final totalDiscMinor = discountAmountMinor;
    return lines.map((line) {
      final lineSubtotalMinor = MoneyMinor.multiply(
        line.unitPriceMinor,
        line.quantity,
      );
      final lineDiscountMinor = totalSubMinor > 0
          ? ((lineSubtotalMinor * totalDiscMinor) / totalSubMinor).round()
          : 0;
      final taxableMinor = lineSubtotalMinor - lineDiscountMinor;
      if (line.isCustom) {
        return {
          'line_type': 'custom',
          'product_id': null,
          'variant_id': null,
          'sku_snapshot': 'CUSTOM',
          'product_name_snapshot': line.title,
          'name': line.title,
          'variant_title_snapshot': null,
          'quantity': line.quantity,
          'unit_price_minor': line.unitPriceMinor,
          'unit_cost_minor': 0,
          'discount_minor': lineDiscountMinor,
          'taxable_amount_minor': taxableMinor,
          'tax_minor': 0,
          'line_total_minor': taxableMinor,
          'tax_category_snapshot': line.taxCategory ?? 'standard',
        };
      }
      return {
        'line_type': 'catalog',
        'product_id': line.productId,
        'variant_id': line.variantId,
        'sku_snapshot': line.sku,
        'product_name_snapshot': line.title,
        'name': line.title,
        'variant_title_snapshot': line.variantSubtitle,
        'quantity': line.quantity,
        'unit_price_minor': line.unitPriceMinor,
        'unit_cost_minor': line.costPriceMinor,
        'discount_minor': lineDiscountMinor,
        'taxable_amount_minor': taxableMinor,
        'tax_minor': 0,
        'line_total_minor': taxableMinor,
        'tax_category_snapshot': line.taxCategory ?? 'standard',
      };
    }).toList();
  }

  void save({
    required List<ActiveCartLine> lines,
    String discountType = 'percentage',
    double discountInput = 0.0,
    String? note,
    String? customerId,
    String? customerName,
    String? customerPhone,
    String? heldSaleId,
    String? locationId,
    String? locationName,
    String? businessId,
    String? operationId,
    List<HeldStockWarning> stockWarnings = const [],
    CartPaymentState? paymentState,
  }) {
    this.lines = List<ActiveCartLine>.from(lines);
    this.discountType = discountType;
    this.discountInput = discountInput;
    this.note = note;
    this.customerId = customerId;
    this.customerName = customerName;
    this.customerPhone = customerPhone;
    this.heldSaleId = heldSaleId;
    this.locationId = locationId;
    this.locationName = locationName;
    if (businessId != null) this.businessId = businessId;
    if (operationId != null) this.operationId = operationId;
    this.stockWarnings = List<HeldStockWarning>.from(stockWarnings);
    if (paymentState != null) {
      this.paymentState = paymentState;
    }
    notifyListeners();
  }

  void loadHeldSale(
    Sale sale, {
    List<HeldStockWarning> stockWarnings = const [],
    Map<String, int> availableQtyByVariant = const {},
  }) {
    lines = sale.items.map((item) {
      final isItemCustom = item.isCustom;
      final available = isItemCustom
          ? null
          : (item.variantId == null
              ? null
              : availableQtyByVariant[item.variantId!]);
      return ActiveCartLine(
        productId: item.productId ?? item.skuSnapshot,
        variantId: item.variantId,
        title: item.productNameSnapshot,
        sku: item.skuSnapshot,
        variantSubtitle: isItemCustom
            ? 'Custom item'
            : (item.variantTitleSnapshot ?? item.skuSnapshot),
        unitPriceMinor: item.unitPriceMinor,
        quantity: item.quantity,
        stockCount: isItemCustom ? 999999 : (available ?? item.quantity),
        availableQty: isItemCustom ? null : available,
        costPriceMinor: item.unitCostMinor,
        taxCategory: item.taxCategorySnapshot,
        isCustom: isItemCustom,
      );
    }).toList();
    discountType = (sale.discountType == null || sale.discountType == 'none')
        ? 'percentage'
        : sale.discountType!;
    discountInput = sale.discountRate ?? 0;
    note = sale.note;
    customerId = sale.customerId;
    customerName = sale.customerName;
    customerPhone = sale.customerPhone;
    heldSaleId = sale.id;
    locationId = sale.locationId;
    locationName = sale.locationName;
    this.stockWarnings = List<HeldStockWarning>.from(stockWarnings);
    paymentState = const CartPaymentState();
    notifyListeners();
  }

  void clear({bool preserveLocation = true}) {
    lines = const [];
    discountType = 'percentage';
    discountInput = 0;
    note = null;
    customerId = null;
    customerName = null;
    customerPhone = null;
    heldSaleId = null;
    operationId = null;
    if (!preserveLocation) {
      locationId = null;
      locationName = null;
      businessId = null;
    }
    stockWarnings = const [];
    paymentState = const CartPaymentState();
    notifyListeners();
  }
}
