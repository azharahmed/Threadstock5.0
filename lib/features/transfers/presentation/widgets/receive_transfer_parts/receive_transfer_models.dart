// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../receive_transfer_view.dart';

class ReceiveItemData {
  ReceiveItemData({
    this.lineId,
    required this.name,
    required this.sku,
    required this.category,
    required this.unit,
    required this.expectedQty,
    required this.receivedQty,
    int? baselineReceivedQty,
    this.recoveredQty = 0,
    required this.conditionStatus,
    required this.imageAsset,
    this.isSelected = false,
  }) : baselineReceivedQty = baselineReceivedQty ?? receivedQty;

  final String? lineId;
  final String name;
  final String sku;
  final String category;
  final String unit;
  final int expectedQty;
  final int baselineReceivedQty;
  int receivedQty;
  int recoveredQty;
  String conditionStatus;
  final String imageAsset;
  bool isSelected;

  int get additionalCredit =>
      (receivedQty > baselineReceivedQty) ? (receivedQty - baselineReceivedQty) : 0;

  int get accountedQty =>
      (receivedQty >= 0 ? receivedQty : baselineReceivedQty) + recoveredQty;

  int get outstandingQty =>
      (expectedQty - accountedQty) > 0 ? (expectedQty - accountedQty) : 0;

  int get variance => accountedQty - expectedQty;

  double get variancePercent =>
      expectedQty > 0 ? ((accountedQty - expectedQty) / expectedQty) * 100 : 0.0;
}
