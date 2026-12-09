// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../new_stock_transfer_view.dart';

class TransferManifestItem {
  TransferManifestItem({
    required this.name,
    required this.categoryVariant,
    required this.sku,
    required this.imagePath,
    required this.srcAvailable,
    required this.transferQty,
    this.unit = 'units',
    this.isSelected = false,
    this.variantId,
    this.productId,
    this.unitCost = 0.0,
  });

  final String name;
  final String categoryVariant;
  final String sku;
  final String imagePath;
  int srcAvailable;
  int transferQty;
  final String unit;
  bool isSelected;
  final String? variantId;
  final String? productId;
  double unitCost;

  bool get needsAttention => transferQty > srcAvailable || srcAvailable <= 0;
}
