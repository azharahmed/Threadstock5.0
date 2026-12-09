class ProductVariant {
  final String id;
  final String productId;
  final String sku;
  final String? barcode;
  final int retailPriceCents;
  final int costPriceCents;
  final String status;
  final String? color;
  final String? colorOptionValueId;
  final String? size;
  final String? material;
  final int? lowStockThreshold;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const ProductVariant({
    required this.id,
    required this.productId,
    required this.sku,
    this.barcode,
    this.retailPriceCents = 0,
    this.costPriceCents = 0,
    this.status = 'active',
    this.color,
    this.colorOptionValueId,
    this.size,
    this.material,
    this.lowStockThreshold,
    this.createdAt,
    this.updatedAt,
  });

  factory ProductVariant.fromJson(Map<String, dynamic> json) {
    return ProductVariant(
      id: json['id'] as String,
      productId: json['product_id'] as String,
      sku: json['sku'] as String,
      barcode: json['barcode'] as String?,
      retailPriceCents: (json['retail_price_cents'] as num?)?.toInt() ?? 0,
      costPriceCents: (json['cost_price_cents'] as num?)?.toInt() ?? 0,
      status: json['status'] as String? ?? 'active',
      color: json['color'] as String?,
      colorOptionValueId: json['color_option_value_id'] as String?,
      size: json['size'] as String?,
      material: json['material'] as String?,
      lowStockThreshold: (json['low_stock_threshold'] as num?)?.toInt(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'] as String)
          : null,
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'product_id': productId,
      'sku': sku,
      if (barcode != null) 'barcode': barcode,
      'retail_price_cents': retailPriceCents,
      'cost_price_cents': costPriceCents,
      'status': status,
      if (color != null) 'color': color,
      'color_option_value_id': colorOptionValueId,
      if (size != null) 'size': size,
      if (material != null) 'material': material,
      if (lowStockThreshold != null) 'low_stock_threshold': lowStockThreshold,
      if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
      if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
    };
  }

  ProductVariant copyWith({
    String? id,
    String? productId,
    String? sku,
    String? barcode,
    int? retailPriceCents,
    int? costPriceCents,
    String? status,
    String? color,
    String? colorOptionValueId,
    String? size,
    String? material,
    int? lowStockThreshold,
    bool clearLowStockThreshold = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ProductVariant(
      id: id ?? this.id,
      productId: productId ?? this.productId,
      sku: sku ?? this.sku,
      barcode: barcode ?? this.barcode,
      retailPriceCents: retailPriceCents ?? this.retailPriceCents,
      costPriceCents: costPriceCents ?? this.costPriceCents,
      status: status ?? this.status,
      color: color ?? this.color,
      colorOptionValueId: colorOptionValueId ?? this.colorOptionValueId,
      size: size ?? this.size,
      material: material ?? this.material,
      lowStockThreshold: clearLowStockThreshold
          ? null
          : (lowStockThreshold ?? this.lowStockThreshold),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProductVariant &&
          runtimeType == other.runtimeType &&
          id == other.id;

  String get title {
    final parts = [
      if (color != null && color!.isNotEmpty) color!,
      if (size != null && size!.isNotEmpty) size!,
      if (material != null && material!.isNotEmpty) material!,
    ];
    return parts.isEmpty ? sku : parts.join(' / ');
  }

  @override
  int get hashCode => id.hashCode;
}
