// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../transfer_order_detail_view.dart';

class TransferOrderItemData {
  TransferOrderItemData({
    this.lineId = '',
    required this.name,
    required this.sku,
    required this.variant,
    required this.requestedQty,
    required this.sentQty,
    this.receivedQty,
    this.recoveredQty = 0,
    required this.status,
    required this.imageAsset,
    this.isSelected = false,
  });

  final String lineId;
  final String name;
  final String sku;
  final String variant;
  final int requestedQty;
  final int sentQty;
  final int? receivedQty;
  final int recoveredQty;
  final String status;
  final String imageAsset;
  bool isSelected;

  int get shortage => sentQty - (receivedQty ?? 0) - recoveredQty;
}
