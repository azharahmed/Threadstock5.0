import '../services/sku_generator_service.dart';

class VariantOptionValue {
  final String id;
  final String businessId;
  final String optionType; // 'color' or 'size'
  final String value; // Display string, e.g. "Off White"
  final String normalizedValue; // Normalized string, e.g. "off white"
  final String? skuCode; // Canonical SKU attribute code, e.g. "OFF"
  final bool isSystem;
  final bool isActive;
  final int sortOrder;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const VariantOptionValue({
    required this.id,
    required this.businessId,
    required this.optionType,
    required this.value,
    required this.normalizedValue,
    this.skuCode,
    this.isSystem = false,
    this.isActive = true,
    this.sortOrder = 0,
    this.createdAt,
    this.updatedAt,
  });

  factory VariantOptionValue.fromJson(Map<String, dynamic> json) {
    final rawVal = json['value'] as String? ?? '';
    final optType = json['option_type'] as String? ?? 'color';
    final normVal = json['normalized_value'] as String? ?? normalize(rawVal);
    final code =
        json['sku_code'] as String? ??
        SkuGeneratorService.formatOptionCode(rawVal, optType);
    return VariantOptionValue(
      id: json['id'] as String? ?? '',
      businessId: json['business_id'] as String? ?? '',
      optionType: optType,
      value: rawVal,
      normalizedValue: normVal,
      skuCode: code,
      isSystem: json['is_system'] as bool? ?? false,
      isActive: json['is_active'] as bool? ?? true,
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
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
      'business_id': businessId,
      'option_type': optionType,
      'value': value,
      'normalized_value': normalizedValue,
      if (skuCode != null) 'sku_code': skuCode,
      'is_system': isSystem,
      'is_active': isActive,
      'sort_order': sortOrder,
      if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
      if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
    };
  }

  VariantOptionValue copyWith({
    String? id,
    String? businessId,
    String? optionType,
    String? value,
    String? normalizedValue,
    String? skuCode,
    bool? isSystem,
    bool? isActive,
    int? sortOrder,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return VariantOptionValue(
      id: id ?? this.id,
      businessId: businessId ?? this.businessId,
      optionType: optionType ?? this.optionType,
      value: value ?? this.value,
      normalizedValue: normalizedValue ?? this.normalizedValue,
      skuCode: skuCode ?? this.skuCode,
      isSystem: isSystem ?? this.isSystem,
      isActive: isActive ?? this.isActive,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Trims, collapses repeated whitespace, and lowercases for uniform deduplication.
  static String normalize(String raw) {
    return raw.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  }

  /// Formats raw input cleanly for display.
  static String formatDisplay(String raw) {
    final collapsed = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (collapsed.isEmpty) return '';
    return collapsed;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VariantOptionValue &&
          runtimeType == other.runtimeType &&
          businessId == other.businessId &&
          optionType == other.optionType &&
          normalizedValue == other.normalizedValue;

  @override
  int get hashCode =>
      businessId.hashCode ^ optionType.hashCode ^ normalizedValue.hashCode;
}
