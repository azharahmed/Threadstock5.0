import 'dart:math';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/postgrest_filter_sanitizer.dart';
import '../../inventory/domain/models/product_variant.dart';
import '../domain/models/catalog_search_query.dart';
import '../domain/models/catalog_search_result.dart';
import 'package:threadstock/core/logging/app_logger.dart';

/// Adapter interface representing a searchable catalog product in memory.
abstract class CatalogSearchableItem {
  String get id;
  String get title;
  String? get sku;
  List<String> get tags;
  String? get brandName;
  String? get categoryName;
  String? get collectionName;
  List<ProductVariant> get variants;
  int get stockCount;
  int get price;
  bool get isActive;
}

class CatalogSearchRepository {
  final SupabaseClient? client;

  CatalogSearchRepository({this.client});

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// Filters, scores, and ranks an in-memory list of searchable catalog items.
  /// Provides 0-latency instant search from the very first character.
  CatalogSearchResult<T> searchInMemory<T extends CatalogSearchableItem>({
    required List<T> catalog,
    required CatalogSearchQuery query,
  }) {
    final rawQuery = query.query.trim();
    final q = rawQuery.toLowerCase();
    final isShortQuery = q.length <= 2;

    // 1. Apply category, collection, color, and size filters
    Iterable<T> filtered = catalog.where((item) {
      if (query.onlyActive && !item.isActive) {
        return false;
      }

      // Category filter
      if (query.category != null &&
          query.category != 'All' &&
          query.category!.isNotEmpty) {
        final cat = (item.categoryName ?? '').toLowerCase();
        if (cat != query.category!.toLowerCase()) {
          return false;
        }
      }

      // Collection filter
      if (query.collection != null &&
          query.collection != 'All' &&
          query.collection!.isNotEmpty) {
        final coll = (item.collectionName ?? '').toLowerCase();
        if (coll != query.collection!.toLowerCase()) {
          return false;
        }
      }

      // Color filter
      if (query.color != null &&
          query.color != 'All' &&
          query.color!.isNotEmpty) {
        final targetColor = query.color!.toLowerCase();
        final hasColor = item.variants.any(
          (v) => (v.color ?? '').toLowerCase() == targetColor,
        );
        if (!hasColor) return false;
      }

      // Size filter
      if (query.size != null && query.size != 'All' && query.size!.isNotEmpty) {
        final targetSize = query.size!.toLowerCase();
        final hasSize = item.variants.any(
          (v) => (v.size ?? '').toLowerCase() == targetSize,
        );
        if (!hasSize) return false;
      }

      return true;
    });

    // 2. If query is empty, return filtered catalog sorted by selected sort order
    if (q.isEmpty) {
      final sortedList = filtered.toList();
      _applySortOrder(sortedList, query.sortBy);

      final page = sortedList.skip(query.offset).take(query.limit).map((item) {
        ProductVariant? selectedVariant;
        if (query.color != null &&
            query.color!.isNotEmpty &&
            query.color != 'All') {
          selectedVariant = item.variants
              .where(
                (v) =>
                    (v.color ?? '').toLowerCase() == query.color!.toLowerCase(),
              )
              .firstOrNull;
        }
        if (selectedVariant == null &&
            query.size != null &&
            query.size!.isNotEmpty &&
            query.size != 'All') {
          selectedVariant = item.variants
              .where(
                (v) =>
                    (v.size ?? '').toLowerCase() == query.size!.toLowerCase(),
              )
              .firstOrNull;
        }
        return CatalogSearchMatchItem<T>(
          item: item,
          matchedVariant: selectedVariant,
          matchReason: CatalogMatchReason.none,
          matchScore: 0,
          matchingVariants: item.variants,
        );
      }).toList();

      return CatalogSearchResult<T>(
        query: rawQuery,
        items: page,
        totalCount: sortedList.length,
        isFromMemory: true,
      );
    }

    // 3. Search and score each item against the query
    final matchedList = <CatalogSearchMatchItem<T>>[];

    for (final item in filtered) {
      final match = _scoreItem(item, q, isShortQuery);
      if (match != null) {
        matchedList.add(match);
      }
    }

    // 4. Rank results by match score (descending), stock level boost, then title
    matchedList.sort((a, b) {
      if (b.matchScore != a.matchScore) {
        return b.matchScore.compareTo(a.matchScore);
      }
      // Boost in-stock over out-of-stock when text scores are equal
      final aStock = a.item.stockCount > 0 ? 1 : 0;
      final bStock = b.item.stockCount > 0 ? 1 : 0;
      if (bStock != aStock) {
        return bStock.compareTo(aStock);
      }
      return a.item.title.toLowerCase().compareTo(b.item.title.toLowerCase());
    });

    final pagedItems = matchedList
        .skip(query.offset)
        .take(query.limit)
        .toList();

    return CatalogSearchResult<T>(
      query: rawQuery,
      items: pagedItems,
      totalCount: matchedList.length,
      isFromMemory: true,
    );
  }

  /// Evaluates an individual catalog item against a normalized query string.
  /// Returns a [CatalogSearchMatchItem] if matched, or null if no match.
  CatalogSearchMatchItem<T>? _scoreItem<T extends CatalogSearchableItem>(
    T item,
    String q,
    bool isShortQuery,
  ) {
    int bestScore = 0;
    CatalogMatchReason bestReason = CatalogMatchReason.none;
    ProductVariant? matchedVariant;
    String? matchedTag;
    final matchingVariants = <ProductVariant>[];

    final titleLower = item.title.toLowerCase();
    final baseSkuLower = (item.sku ?? '').toLowerCase();
    final brandLower = (item.brandName ?? '').toLowerCase();
    final categoryLower = (item.categoryName ?? '').toLowerCase();
    final collectionLower = (item.collectionName ?? '').toLowerCase();

    // A. Check Product Barcode and Variants (Barcode & SKU are highest rank)
    for (final v in item.variants) {
      final vSkuLower = v.sku.toLowerCase();
      final vBarcodeLower = (v.barcode ?? '').toLowerCase();
      bool variantMatched = false;

      // 1. Exact Barcode
      if (vBarcodeLower.isNotEmpty && vBarcodeLower == q) {
        bestScore = max(bestScore, 1000);
        bestReason = CatalogMatchReason.exactBarcode;
        matchedVariant ??= v;
        variantMatched = true;
      }
      // 2. Exact SKU
      else if (vSkuLower == q) {
        bestScore = max(bestScore, 900);
        bestReason = CatalogMatchReason.exactSku;
        matchedVariant ??= v;
        variantMatched = true;
      }
      // 3. SKU prefix
      else if (vSkuLower.startsWith(q)) {
        bestScore = max(bestScore, 800);
        bestReason = CatalogMatchReason.skuPrefix;
        matchedVariant ??= v;
        variantMatched = true;
      }
      // SKU contains
      else if (vSkuLower.contains(q)) {
        bestScore = max(bestScore, 400);
        bestReason = CatalogMatchReason.skuContains;
        matchedVariant ??= v;
        variantMatched = true;
      }
      // Barcode prefix or contains
      else if (vBarcodeLower.isNotEmpty && vBarcodeLower.startsWith(q)) {
        bestScore = max(bestScore, 650);
        bestReason = CatalogMatchReason.barcodeContains;
        matchedVariant ??= v;
        variantMatched = true;
      } else if (!isShortQuery &&
          vBarcodeLower.isNotEmpty &&
          vBarcodeLower.contains(q)) {
        bestScore = max(bestScore, 380);
        bestReason = CatalogMatchReason.barcodeContains;
        matchedVariant ??= v;
        variantMatched = true;
      }

      // Variant attributes (color, size, material)
      final colorLower = (v.color ?? '').toLowerCase();
      final sizeLower = (v.size ?? '').toLowerCase();
      final materialLower = (v.material ?? '').toLowerCase();

      if (colorLower == q || sizeLower == q || materialLower == q) {
        bestScore = max(bestScore, 280);
        bestReason = CatalogMatchReason.variantAttribute;
        matchedVariant ??= v;
        variantMatched = true;
      } else if (colorLower.startsWith(q) ||
          sizeLower.startsWith(q) ||
          materialLower.startsWith(q)) {
        bestScore = max(bestScore, 250);
        bestReason = CatalogMatchReason.variantAttribute;
        matchedVariant ??= v;
        variantMatched = true;
      } else if (!isShortQuery &&
          (colorLower.contains(q) ||
              sizeLower.contains(q) ||
              materialLower.contains(q))) {
        bestScore = max(bestScore, 200);
        bestReason = CatalogMatchReason.variantAttribute;
        matchedVariant ??= v;
        variantMatched = true;
      }

      if (variantMatched && !matchingVariants.contains(v)) {
        matchingVariants.add(v);
      }
    }

    // B. Base Product SKU
    if (baseSkuLower.isNotEmpty) {
      if (baseSkuLower == q) {
        bestScore = max(bestScore, 900);
        bestReason = CatalogMatchReason.exactSku;
      } else if (baseSkuLower.startsWith(q)) {
        bestScore = max(bestScore, 800);
        bestReason = CatalogMatchReason.skuPrefix;
      } else if (baseSkuLower.contains(q)) {
        bestScore = max(bestScore, 400);
        bestReason = CatalogMatchReason.skuContains;
      }
    }

    // C. Product Name
    if (titleLower == q) {
      bestScore = max(bestScore, 700);
      bestReason = CatalogMatchReason.exactName;
    } else if (titleLower.startsWith(q)) {
      bestScore = max(bestScore, 600);
      bestReason = CatalogMatchReason.namePrefix;
    } else if (titleLower.split(RegExp(r'\s+')).any((w) => w.startsWith(q))) {
      // Word within name starts with query (e.g. "Oxford" in "Classic Oxford Shirt")
      bestScore = max(bestScore, 550);
      bestReason = CatalogMatchReason.namePrefix;
    } else if (!isShortQuery && titleLower.contains(q)) {
      bestScore = max(bestScore, 350);
      bestReason = CatalogMatchReason.nameContains;
    } else if (isShortQuery && titleLower.contains(q)) {
      // Substring match for short queries (like numbers "1" in "Product1")
      bestScore = max(bestScore, 320);
      bestReason = CatalogMatchReason.nameContains;
    }

    // D. Workspace Tags (Requirement 7 & 8)
    for (final tag in item.tags) {
      final t = tag.trim().toLowerCase();
      if (t.isEmpty) continue;

      if (t == q) {
        bestScore = max(bestScore, 500);
        bestReason = CatalogMatchReason.tagExact;
        matchedTag = tag.trim();
        break;
      } else if (t.startsWith(q)) {
        bestScore = max(bestScore, 450);
        bestReason = CatalogMatchReason.tagPrefix;
        matchedTag = tag.trim();
        break;
      } else if (t.contains(q)) {
        bestScore = max(bestScore, 300);
        bestReason = CatalogMatchReason.tagContains;
        matchedTag = tag.trim();
        break;
      }
    }

    // E. Brand, Category, Collection
    if (brandLower == q || categoryLower == q || collectionLower == q) {
      bestScore = max(bestScore, 220);
      bestReason = CatalogMatchReason.brandCategoryCollection;
    } else if (brandLower.startsWith(q) ||
        categoryLower.startsWith(q) ||
        collectionLower.startsWith(q)) {
      bestScore = max(bestScore, 180);
      bestReason = CatalogMatchReason.brandCategoryCollection;
    } else if (!isShortQuery &&
        (brandLower.contains(q) ||
            categoryLower.contains(q) ||
            collectionLower.contains(q))) {
      bestScore = max(bestScore, 140);
      bestReason = CatalogMatchReason.brandCategoryCollection;
    }

    // Multi-token evaluation (e.g. "shirt white", "linen black m")
    final tokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    if (tokens.length > 1) {
      bool allTokensMatched = true;
      ProductVariant? tokenVariant;

      for (final token in tokens) {
        bool tokenFound = false;

        if (titleLower.contains(token) ||
            baseSkuLower.contains(token) ||
            brandLower.contains(token) ||
            categoryLower.contains(token) ||
            collectionLower.contains(token) ||
            item.tags.any((t) => t.toLowerCase().contains(token))) {
          tokenFound = true;
        }

        ProductVariant? attributeVariant;
        ProductVariant? skuVariant;

        for (final v in item.variants) {
          final vSku = v.sku.toLowerCase();
          final vBarcode = (v.barcode ?? '').toLowerCase();
          final vColor = (v.color ?? '').toLowerCase();
          final vSize = (v.size ?? '').toLowerCase();
          final vMaterial = (v.material ?? '').toLowerCase();

          if (vColor.contains(token) ||
              vSize.contains(token) ||
              vMaterial.contains(token)) {
            tokenFound = true;
            attributeVariant = v;
            if (!matchingVariants.contains(v)) {
              matchingVariants.add(v);
            }
          } else if (vSku.contains(token) || vBarcode.contains(token)) {
            tokenFound = true;
            skuVariant ??= v;
            if (!matchingVariants.contains(v)) {
              matchingVariants.add(v);
            }
          }
        }

        if (attributeVariant != null) {
          tokenVariant = attributeVariant;
        } else if (skuVariant != null && tokenVariant == null) {
          tokenVariant = skuVariant;
        }

        if (!tokenFound) {
          allTokensMatched = false;
          break;
        }
      }

      if (allTokensMatched) {
        final multiScore = 400 + (tokens.length * 30);
        if (multiScore > bestScore) {
          bestScore = multiScore;
          if (tokenVariant != null) {
            matchedVariant = tokenVariant;
          }
          bestReason = tokenVariant != null
              ? CatalogMatchReason.variantAttribute
              : CatalogMatchReason.generalPartial;
        } else if (matchedVariant == null && tokenVariant != null) {
          matchedVariant = tokenVariant;
        }
      }
    }

    if (bestScore <= 0) {
      return null;
    }

    return CatalogSearchMatchItem<T>(
      item: item,
      matchedVariant: matchedVariant,
      matchedTag: matchedTag,
      matchReason: bestReason,
      matchScore: bestScore,
      matchingVariants: matchingVariants,
    );
  }

  void _applySortOrder<T extends CatalogSearchableItem>(
    List<T> list,
    String? sortBy,
  ) {
    switch (sortBy) {
      case 'Price: Low to High':
        list.sort((a, b) => a.price.compareTo(b.price));
        break;
      case 'Price: High to Low':
        list.sort((a, b) => b.price.compareTo(a.price));
        break;
      case 'Stock Level':
        list.sort((a, b) => b.stockCount.compareTo(a.stockCount));
        break;
      case 'In Stock First':
        list.sort((a, b) {
          final aInStock = a.stockCount > 0 ? 1 : 0;
          final bInStock = b.stockCount > 0 ? 1 : 0;
          if (aInStock != bInStock) return bInStock.compareTo(aInStock);
          return b.stockCount.compareTo(a.stockCount);
        });
        break;
      case 'Name: A to Z':
        list.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
        break;
      case 'Name: Z to A':
        list.sort(
          (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()),
        );
        break;
      case 'Popular':
      default:
        // Keep natural / sales-based ordering
        break;
    }
  }

  /// Authoritative server-side search query against Supabase for large catalogs.
  /// Uses prefix search for 1-2 chars and text containment for >=3 chars.
  Future<List<Map<String, dynamic>>> searchRemoteProducts({
    required String businessId,
    required String query,
    int limit = 50,
  }) async {
    final sb = _resolvedClient;
    if (sb == null) return [];

    final q = PostgrestFilterSanitizer.normalizeInput(query);
    if (q.isEmpty) return [];

    try {
      // Products search: name, tags, business_id, status=active
      final builder = sb
          .from('products')
          .select(
            'id, name, tags, brand_id, category_id, collection_id, status',
          )
          .eq('business_id', businessId)
          .eq('status', 'active');

      if (q.length <= 2) {
        // Prefix-oriented search using literal case-insensitive regex (imatch)
        // so PostgREST's ilike `*` wildcard alias cannot match unrelated rows.
        final prefixPattern = PostgrestFilterSanitizer.buildPrefixRegexPattern(
          q,
        );
        if (prefixPattern == null) return [];
        final rows = await builder
            .imatchRegex('name', prefixPattern)
            .limit(limit);
        return List<Map<String, dynamic>>.from(rows as List);
      } else {
        // Broader search: literal name contains (imatch) OR tags contain
        final filter = PostgrestFilterSanitizer.buildCatalogNameOrTagFilter(q);
        final rows = await builder.or(filter).limit(limit);
        return List<Map<String, dynamic>>.from(rows as List);
      }
    } catch (e) {
      AppLogger.warn('CatalogSearchRepository', 'remote search error: $e');
      return [];
    }
  }
}
