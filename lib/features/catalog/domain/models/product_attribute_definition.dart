class ProductAttributeDefinition {
  final String id;
  final String businessId;
  final String name;
  final String code;
  final String
  dataType; // 'text', 'number', 'select', 'multi_select', 'boolean'
  final String appliesTo; // 'product', 'variant'
  final List<String> options;
  final bool required;
  final String status; // 'active', 'archived'
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const ProductAttributeDefinition({
    required this.id,
    required this.businessId,
    required this.name,
    required this.code,
    required this.dataType,
    required this.appliesTo,
    this.options = const [],
    this.required = false,
    this.status = 'active',
    this.createdAt,
    this.updatedAt,
  });

  factory ProductAttributeDefinition.fromJson(Map<String, dynamic> json) {
    List<String> parsedOptions = [];
    if (json['options'] is List) {
      parsedOptions = (json['options'] as List)
          .map((e) => e.toString())
          .toList();
    }

    return ProductAttributeDefinition(
      id: json['id'] as String,
      businessId: json['business_id'] as String,
      name: json['name'] as String,
      code:
          json['code'] as String? ??
          (json['name'] as String).toLowerCase().replaceAll(' ', '_'),
      dataType: json['data_type'] as String? ?? 'text',
      appliesTo: json['applies_to'] as String? ?? 'product',
      options: parsedOptions,
      required: json['required'] as bool? ?? false,
      status: json['status'] as String? ?? 'active',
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
      'name': name,
      'code': code,
      'data_type': dataType,
      'applies_to': appliesTo,
      'options': options,
      'required': required,
      'status': status,
      if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
      if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
    };
  }

  ProductAttributeDefinition copyWith({
    String? id,
    String? businessId,
    String? name,
    String? code,
    String? dataType,
    String? appliesTo,
    List<String>? options,
    bool? required,
    String? status,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ProductAttributeDefinition(
      id: id ?? this.id,
      businessId: businessId ?? this.businessId,
      name: name ?? this.name,
      code: code ?? this.code,
      dataType: dataType ?? this.dataType,
      appliesTo: appliesTo ?? this.appliesTo,
      options: options ?? this.options,
      required: required ?? this.required,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
