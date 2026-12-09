// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../inventory_products_view.dart';

class InventoryProductRow {
  InventoryProductRow({
    required this.id,
    required this.name,
    required this.sku,
    this.categoryName,
    this.categoryId,
    this.season,
    this.createdAt,
    this.updatedAt,
    this.supplierName,
    this.supplierId,
    required this.imagePath,
    required this.variantsCount,
    required this.available,
    required this.committed,
    required this.incoming,
    required this.sales30d,
    required this.sellThroughPct,
    required this.status,
    required this.statusType,
    this.productStatus = 'active',
    this.variants = const [],
    this.lowStockThreshold,
    this.trackStockLevels = true,
    this.isSelected = false,
  });

  final String id;
  final String name;
  final String sku;
  final String? categoryName;
  final String? categoryId;
  final String? season;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? supplierName;
  final String? supplierId;
  final String imagePath;
  final int variantsCount;
  final int available;
  final int committed;
  final int incoming;
  final int sales30d;
  final int sellThroughPct;
  final String status;
  final InventoryProductStatusType statusType;
  final String productStatus;
  final List<ProductVariant> variants;
  final int? lowStockThreshold;
  final bool trackStockLevels;
  bool isSelected;

  bool get isDraft =>
      productStatus.toLowerCase() == 'draft' ||
      statusType == InventoryProductStatusType.draft ||
      status.toLowerCase() == 'draft';

  bool get isArchived =>
      productStatus.toLowerCase() == 'archived' ||
      status.toLowerCase() == 'archived';
}

enum InventoryProductStatusType {
  healthy,
  lowStock,
  outOfStock,
  trackingDisabled,
  draft,
}

enum InventorySortColumn {
  dateAdded,
  product,
  variants,
  available,
  incoming,
  sales30d,
  sellThrough,
  status,
  lastUpdated,
}
