// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../create_purchase_order_view.dart';

class _POLineItem {
  _POLineItem({
    required this.name,
    required this.sku,
    required this.variant,
    required this.available,
    required this.incoming,
    required this.aiRec,
    required this.qtyOrder,
    required this.unitCost,
    required this.imageAsset,
    this.productId,
    this.variantId,
  });

  final String name;
  final String sku;
  final String variant;
  final int available;
  final int incoming;
  final int aiRec;
  int qtyOrder;
  int unitCost;
  final String imageAsset;
  final String? productId;
  final String? variantId;
  bool isSelected = false;

  int get totalCost => qtyOrder * unitCost;
}
