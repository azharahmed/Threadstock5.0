import 'product_variant.dart';

enum StockStatus {
  inStock,
  lowStock,
  outOfStock,
  trackingDisabled;

  // Backward compatibility alias for earlier code
  static const StockStatus healthy = StockStatus.inStock;
}

class ProductInventorySummary {
  final String productId;
  final int variantCount;
  final int availableQty;
  final int committedQty;
  final int damagedQty;
  final int? lowStockThreshold;
  final bool trackStockLevels;
  final StockStatus stockStatus;
  final List<ProductVariant> variants;
  final int sales30d;

  const ProductInventorySummary({
    required this.productId,
    required this.variantCount,
    required this.availableQty,
    required this.committedQty,
    this.damagedQty = 0,
    this.lowStockThreshold,
    this.trackStockLevels = true,
    required this.stockStatus,
    this.variants = const [],
    this.sales30d = 0,
  });

  int get sellThroughPct {
    final total = sales30d + availableQty;
    if (total <= 0) return 0;
    return ((sales30d / total) * 100).round();
  }

  String get stockStatusLabel {
    switch (stockStatus) {
      case StockStatus.inStock:
        return 'In Stock';
      case StockStatus.lowStock:
        return 'Low Stock';
      case StockStatus.outOfStock:
        return 'Out of Stock';
      case StockStatus.trackingDisabled:
        return 'Tracking Disabled';
    }
  }

  /// Canonical resolver for effective low-stock threshold.
  /// Precedence:
  /// 1. variant.low_stock_threshold (if not null)
  /// 2. otherwise: product.low_stock_threshold
  /// 3. if both are null: approved default threshold policy (if provided)
  static int? resolveEffectiveThreshold({
    int? variantThreshold,
    int? productThreshold,
    int? defaultPolicy,
  }) {
    if (variantThreshold != null) return variantThreshold;
    if (productThreshold != null) return productThreshold;
    return defaultPolicy;
  }

  /// Canonical stock status resolver.
  /// Hard precedence rules:
  /// - !trackStockLevels -> trackingDisabled
  /// - available_qty <= 0 -> outOfStock (Zero is NEVER Low Stock!)
  /// - available_qty > 0 AND available_qty <= effective_threshold -> lowStock
  /// - available_qty > effective_threshold -> inStock
  static StockStatus resolveStockStatus({
    required int availableQty,
    int? effectiveThreshold,
    int? variantThreshold,
    int? productThreshold,
    int? defaultPolicy,
    bool trackStockLevels = true,
  }) {
    if (!trackStockLevels) {
      return StockStatus.trackingDisabled;
    }
    // Hard precedence: 0 or negative is OUT OF STOCK. Never classify 0 as Low Stock!
    if (availableQty <= 0) {
      return StockStatus.outOfStock;
    }
    final threshold = effectiveThreshold ??
        resolveEffectiveThreshold(
          variantThreshold: variantThreshold,
          productThreshold: productThreshold,
          defaultPolicy: defaultPolicy,
        );
    if (threshold != null && availableQty <= threshold) {
      return StockStatus.lowStock;
    }
    return StockStatus.inStock;
  }

  /// Backwards-compatible forwarder to [resolveStockStatus].
  static StockStatus calculateStockStatus({
    required int availableQty,
    int? lowStockThreshold,
    int? variantThreshold,
    int? productThreshold,
    int? defaultPolicy,
    bool trackStockLevels = true,
  }) {
    return resolveStockStatus(
      availableQty: availableQty,
      effectiveThreshold: lowStockThreshold,
      variantThreshold: variantThreshold,
      productThreshold: productThreshold,
      defaultPolicy: defaultPolicy,
      trackStockLevels: trackStockLevels,
    );
  }

  /// Canonical helper returning whether an item is currently in Low Stock status.
  /// Guarantees that availableQty <= 0 returns false (it is Out of Stock).
  static bool isLowStock({
    required int availableQty,
    int? effectiveThreshold,
    int? variantThreshold,
    int? productThreshold,
    int? defaultPolicy,
    bool trackStockLevels = true,
  }) {
    return resolveStockStatus(
      availableQty: availableQty,
      effectiveThreshold: effectiveThreshold,
      variantThreshold: variantThreshold,
      productThreshold: productThreshold,
      defaultPolicy: defaultPolicy,
      trackStockLevels: trackStockLevels,
    ) == StockStatus.lowStock;
  }
}
