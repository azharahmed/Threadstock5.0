class CatalogSearchQuery {
  final String query;
  final String? businessId;
  final String? locationId;
  final String? category;
  final String? collection;
  final String? color;
  final String? size;
  final String? sortBy;
  final bool onlyActive;
  final int limit;
  final int offset;

  const CatalogSearchQuery({
    this.query = '',
    this.businessId,
    this.locationId,
    this.category,
    this.collection,
    this.color,
    this.size,
    this.sortBy = 'Popular',
    this.onlyActive = true,
    this.limit = 50,
    this.offset = 0,
  });

  bool get isEmpty => query.trim().isEmpty;
  String get normalizedQuery => query.trim().toLowerCase();

  CatalogSearchQuery copyWith({
    String? query,
    String? businessId,
    String? locationId,
    String? category,
    String? collection,
    String? color,
    String? size,
    String? sortBy,
    bool? onlyActive,
    int? limit,
    int? offset,
  }) {
    return CatalogSearchQuery(
      query: query ?? this.query,
      businessId: businessId ?? this.businessId,
      locationId: locationId ?? this.locationId,
      category: category ?? this.category,
      collection: collection ?? this.collection,
      color: color ?? this.color,
      size: size ?? this.size,
      sortBy: sortBy ?? this.sortBy,
      onlyActive: onlyActive ?? this.onlyActive,
      limit: limit ?? this.limit,
      offset: offset ?? this.offset,
    );
  }
}
