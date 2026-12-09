import '../../../inventory/domain/models/product_variant.dart';

enum CatalogMatchReason {
  exactBarcode,
  exactSku,
  skuPrefix,
  exactName,
  namePrefix,
  tagExact,
  tagPrefix,
  tagContains,
  skuContains,
  nameContains,
  barcodeContains,
  variantAttribute,
  brandCategoryCollection,
  generalPartial,
  none,
}

class CatalogSearchMatchItem<T> {
  final T item;
  final ProductVariant? matchedVariant;
  final String? matchedTag;
  final CatalogMatchReason matchReason;
  final int matchScore;
  final List<ProductVariant> matchingVariants;

  const CatalogSearchMatchItem({
    required this.item,
    this.matchedVariant,
    this.matchedTag,
    this.matchReason = CatalogMatchReason.none,
    this.matchScore = 0,
    this.matchingVariants = const [],
  });
}

class CatalogSearchResult<T> {
  final String query;
  final List<CatalogSearchMatchItem<T>> items;
  final int totalCount;
  final bool isFromMemory;

  const CatalogSearchResult({
    required this.query,
    required this.items,
    this.totalCount = 0,
    this.isFromMemory = true,
  });

  bool get isEmpty => items.isEmpty;
  bool get isNotEmpty => items.isNotEmpty;
}
