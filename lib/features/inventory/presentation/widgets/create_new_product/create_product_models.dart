// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../create_new_product_view.dart';

class FormValidationError {
  final String fieldKey;
  final String sectionId;
  final String summaryMessage;
  final GlobalKey key;
  final VoidCallback? onFocus;

  const FormValidationError({
    required this.fieldKey,
    required this.sectionId,
    required this.summaryMessage,
    required this.key,
    this.onFocus,
  });
}

class StagedVariantItem {
  String id;
  String sku;
  String? color;
  String? size;
  String? material;
  int costPriceCents;
  int retailPriceCents;
  int openingStock;
  String status;
  bool isEnabled;
  bool isCostOverridden;
  bool isRetailOverridden;
  bool isSkuManuallyOverridden;

  final GlobalKey rowKey = GlobalKey();
  String? skuError;
  String? retailError;
  String? costError;

  String get displayLabel {
    final c = color?.trim();
    final s = size?.trim();
    if (c != null && c.isNotEmpty && s != null && s.isNotEmpty) {
      return '$c / $s';
    }
    if (c != null && c.isNotEmpty) return c;
    if (s != null && s.isNotEmpty) return s;
    return 'Variant';
  }

  late final TextEditingController skuController;
  late final TextEditingController costController;
  late final TextEditingController retailController;
  late final TextEditingController stockController;

  StagedVariantItem({
    required this.id,
    required this.sku,
    this.color,
    this.size,
    this.material,
    required this.costPriceCents,
    required this.retailPriceCents,
    this.openingStock = 0,
    this.status = 'active',
    this.isEnabled = true,
    this.isCostOverridden = false,
    this.isRetailOverridden = false,
    this.isSkuManuallyOverridden = false,
    this.skuError,
    this.retailError,
    this.costError,
  }) {
    skuController = TextEditingController(text: sku);
    costController = TextEditingController(
      text: (costPriceCents / 100).toStringAsFixed(2),
    );
    retailController = TextEditingController(
      text: (retailPriceCents / 100).toStringAsFixed(2),
    );
    stockController = TextEditingController(text: '$openingStock');
  }

  void syncControllers() {
    if (skuController.text != sku) skuController.text = sku;
    final costStr = (costPriceCents / 100).toStringAsFixed(2);
    if (costController.text != costStr) costController.text = costStr;
    final retailStr = (retailPriceCents / 100).toStringAsFixed(2);
    if (retailController.text != retailStr) retailController.text = retailStr;
    final stockStr = '$openingStock';
    if (stockController.text != stockStr) stockController.text = stockStr;
  }

  void dispose() {
    skuController.dispose();
    costController.dispose();
    retailController.dispose();
    stockController.dispose();
  }

  double get marginPercentage {
    if (retailPriceCents <= 0) return 0.0;
    return ((retailPriceCents - costPriceCents) / retailPriceCents) * 100.0;
  }
}
