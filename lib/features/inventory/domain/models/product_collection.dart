class ProductCollection {
  final String id;
  final String businessId;
  final String name;
  final String? season;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const ProductCollection({
    required this.id,
    required this.businessId,
    required this.name,
    this.season,
    this.createdAt,
    this.updatedAt,
  });

  factory ProductCollection.fromJson(Map<String, dynamic> json) {
    return ProductCollection(
      id: json['id'] as String,
      businessId: json['business_id'] as String,
      name: json['name'] as String,
      season: json['season'] as String?,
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
      if (season != null) 'season': season,
      if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
      if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
    };
  }

  ProductCollection copyWith({
    String? id,
    String? businessId,
    String? name,
    String? season,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ProductCollection(
      id: id ?? this.id,
      businessId: businessId ?? this.businessId,
      name: name ?? this.name,
      season: season ?? this.season,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
