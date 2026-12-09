import 'package:flutter/foundation.dart';

@immutable
class SaleQuoteLine {
  final String? productId;
  final String? variantId;
  final String skuSnapshot;
  final String productNameSnapshot;
  final String? variantTitleSnapshot;
  final int quantity;
  final int unitPriceMinor;
  final int unitCostMinor;
  final int discountMinor;
  final int taxableAmountMinor;
  final int taxMinor;
  final double taxRateSnapshot;
  final String taxCategorySnapshot;
  final String taxNameSnapshot;
  final int lineTotalMinor;

  const SaleQuoteLine({
    this.productId,
    this.variantId,
    required this.skuSnapshot,
    required this.productNameSnapshot,
    this.variantTitleSnapshot,
    required this.quantity,
    required this.unitPriceMinor,
    this.unitCostMinor = 0,
    this.discountMinor = 0,
    required this.taxableAmountMinor,
    this.taxMinor = 0,
    this.taxRateSnapshot = 0.0,
    this.taxCategorySnapshot = 'standard',
    this.taxNameSnapshot = '',
    required this.lineTotalMinor,
  });

  bool get isCustom =>
      ((productId == null ||
                  productId!.isEmpty ||
                  productId!.startsWith('CUSTOM-')) &&
              variantId == null) ||
      skuSnapshot == 'CUSTOM';

  double get unitPrice => unitPriceMinor / 100.0;
  double get discount => discountMinor / 100.0;
  double get taxableAmount => taxableAmountMinor / 100.0;
  double get tax => taxMinor / 100.0;
  double get lineTotal => lineTotalMinor / 100.0;

  factory SaleQuoteLine.fromJson(Map<String, dynamic> json) {
    return SaleQuoteLine(
      productId: json['product_id'] as String?,
      variantId: json['variant_id'] as String?,
      skuSnapshot: json['sku_snapshot'] as String? ?? '',
      productNameSnapshot: json['product_name_snapshot'] as String? ??
          json['name'] as String? ??
          '',
      variantTitleSnapshot: json['variant_title_snapshot'] as String?,
      quantity: (json['quantity'] as num?)?.toInt() ?? 1,
      unitPriceMinor: (json['unit_price_minor'] as num?)?.toInt() ?? 0,
      unitCostMinor: (json['unit_cost_minor'] as num?)?.toInt() ?? 0,
      discountMinor: (json['discount_minor'] as num?)?.toInt() ?? 0,
      taxableAmountMinor: (json['taxable_amount_minor'] as num?)?.toInt() ?? 0,
      taxMinor: (json['tax_minor'] as num?)?.toInt() ?? 0,
      taxRateSnapshot: (json['tax_rate_snapshot'] as num?)?.toDouble() ?? 0.0,
      taxCategorySnapshot:
          json['tax_category_snapshot'] as String? ?? 'standard',
      taxNameSnapshot: json['tax_name_snapshot'] as String? ?? '',
      lineTotalMinor: (json['line_total_minor'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'line_type': isCustom ? 'custom' : 'catalog',
      'product_id': isCustom
          ? null
          : (productId != null && productId!.isNotEmpty ? productId : null),
      'variant_id': isCustom ? null : variantId,
      'sku_snapshot': isCustom ? 'CUSTOM' : skuSnapshot,
      'product_name_snapshot': productNameSnapshot,
      'name': productNameSnapshot,
      'variant_title_snapshot': isCustom ? null : variantTitleSnapshot,
      'quantity': quantity,
      'unit_price_minor': unitPriceMinor,
      'unit_cost_minor': unitCostMinor,
      'discount_minor': discountMinor,
      'taxable_amount_minor': taxableAmountMinor,
      'tax_minor': taxMinor,
      'tax_rate_snapshot': taxRateSnapshot,
      'tax_category_snapshot': taxCategorySnapshot,
      'tax_name_snapshot': taxNameSnapshot,
      'line_total_minor': lineTotalMinor,
    };
  }
}

@immutable
class SaleQuote {
  final String currencyCode;
  final int subtotalMinor;
  final int discountMinor;
  final int taxableAmountMinor;
  final int taxMinor;
  final int totalMinor;
  final bool gstRegistered;
  final List<SaleQuoteLine> lines;

  const SaleQuote({
    required this.currencyCode,
    required this.subtotalMinor,
    required this.discountMinor,
    required this.taxableAmountMinor,
    required this.taxMinor,
    required this.totalMinor,
    required this.gstRegistered,
    required this.lines,
  });

  double get subtotal => subtotalMinor / 100.0;
  double get discount => discountMinor / 100.0;
  double get taxableAmount => taxableAmountMinor / 100.0;
  double get tax => taxMinor / 100.0;
  double get total => totalMinor / 100.0;

  /// Returns distinct non-zero tax rates present across lines, e.g. [12.0, 18.0]
  List<double> get distinctNonZeroTaxRates {
    final rates = <double>{};
    for (final line in lines) {
      if (line.taxRateSnapshot > 0) {
        rates.add(line.taxRateSnapshot);
      }
    }
    return rates.toList()..sort();
  }

  factory SaleQuote.fromJson(Map<String, dynamic> json) {
    final rawLines = json['lines'] as List? ?? [];
    return SaleQuote(
      currencyCode: json['currency_code'] as String? ?? 'INR',
      subtotalMinor: (json['subtotal_minor'] as num?)?.toInt() ?? 0,
      discountMinor: (json['discount_minor'] as num?)?.toInt() ?? 0,
      taxableAmountMinor: (json['taxable_amount_minor'] as num?)?.toInt() ?? 0,
      taxMinor: (json['tax_minor'] as num?)?.toInt() ?? 0,
      totalMinor: (json['total_minor'] as num?)?.toInt() ?? 0,
      gstRegistered: json['gst_registered'] == true,
      lines: rawLines
          .map((line) => SaleQuoteLine.fromJson(line as Map<String, dynamic>))
          .toList(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'currency_code': currencyCode,
      'subtotal_minor': subtotalMinor,
      'discount_minor': discountMinor,
      'taxable_amount_minor': taxableAmountMinor,
      'tax_minor': taxMinor,
      'total_minor': totalMinor,
      'gst_registered': gstRegistered,
      'lines': lines.map((l) => l.toJson()).toList(),
    };
  }
}
