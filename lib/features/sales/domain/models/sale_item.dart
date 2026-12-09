class SaleItem {
  final String id;
  final String saleId;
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
  final int lineTotalMinor;
  final String? taxCategorySnapshot;
  final DateTime? createdAt;

  const SaleItem({
    required this.id,
    required this.saleId,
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
    required this.lineTotalMinor,
    this.taxCategorySnapshot,
    this.createdAt,
  });

  bool get isCustom =>
      ((productId == null ||
                  productId!.isEmpty ||
                  productId!.startsWith('CUSTOM-')) &&
              variantId == null) ||
      skuSnapshot == 'CUSTOM';

  double get unitPrice => unitPriceMinor / 100.0;
  double get lineTotal => lineTotalMinor / 100.0;
  double get discount => discountMinor / 100.0;
  double get tax => taxMinor / 100.0;
  factory SaleItem.fromJson(Map<String, dynamic> json) {
    final qty = (json['quantity'] as num?)?.toInt() ?? 1;
      final unitPrice = (json['unit_price_minor'] as num?)?.toInt() ?? 0;
      final discount = (json['discount_minor'] as num?)?.toInt() ?? 0;
      final rawTaxable = (json['taxable_amount_minor'] as num?)?.toInt();
      final taxable = (rawTaxable != null && rawTaxable > 0)
          ? rawTaxable
          : (unitPrice * qty - discount).clamp(0, 999999999999);
      final tax = (json['tax_minor'] as num?)?.toInt() ?? 0;
      final rawTotal = (json['line_total_minor'] as num?)?.toInt();
      final lineTotal = (rawTotal != null && rawTotal > 0)
          ? rawTotal
          : taxable + tax;

      return SaleItem(
        id: json['id'] as String? ?? json['sale_item_id'] as String? ?? '',
        saleId: json['sale_id'] as String? ?? '',
        productId: json['product_id'] as String? ?? json['productId'] as String?,
        variantId: json['variant_id'] as String? ?? json['variantId'] as String?,
        skuSnapshot:
            json['sku_snapshot'] as String? ?? json['sku'] as String? ?? '',
        productNameSnapshot:
            json['product_name_snapshot'] as String? ??
            json['name'] as String? ??
            json['product_name'] as String? ??
            '',
        variantTitleSnapshot:
            json['variant_title_snapshot'] as String? ??
            json['variant_title'] as String?,
        quantity: qty,
        unitPriceMinor: unitPrice,
        unitCostMinor: (json['unit_cost_minor'] as num?)?.toInt() ?? 0,
        discountMinor: discount,
        taxableAmountMinor: taxable,
        taxMinor: tax,
        lineTotalMinor: lineTotal,
        taxCategorySnapshot: json['tax_category_snapshot'] as String?,
        createdAt: json['created_at'] != null
            ? DateTime.tryParse(json['created_at'].toString())
            : null,
      );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'sale_id': saleId,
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
      'line_total_minor': lineTotalMinor,
      'tax_category_snapshot': taxCategorySnapshot,
      if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
    };
  }
}
