import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/business/current_business_service.dart';
import '../../../core/money/money_minor.dart';
import '../../insights/data/insights_snapshot_store.dart';
import '../../insights/data/insights_snapshot_access.dart';
import '../../insights/presentation/widgets/insights_state_widgets.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class StockAgeingItem {
  final String productId;
  final String variantId;
  final String name;
  final String sku;
  final String category;
  final int ageDays;
  final int? receiptAgeDays;
  final int? inactivityDays;
  final bool hasKnownInactivity;
  final int qty;
  final int? valueMinor;
  final double numericValue;
  final String valueFormatted;
  final String location;
  final String riskLevel;
  final Color riskBg;
  final Color riskColor;
  final String monthlyCarryingCost;
  final String aiSuggestion;
  final DateTime? stockInDate;
  final DateTime? lastMovementDate;
  final bool hasKnownAge;
  final String? color;
  final String? size;
  final String? material;
  final String? imagePath;
  final String? damageStatus;
  final int? costPriceCents;
  final int? retailPriceCents;
  final bool isRetailPriceFallback;
  final bool hasCostPrice;
  final bool isAgeEstimated;

  const StockAgeingItem({
    required this.productId,
    required this.variantId,
    required this.name,
    required this.sku,
    required this.category,
    required this.ageDays,
    this.receiptAgeDays,
    this.inactivityDays,
    this.hasKnownInactivity = true,
    required this.qty,
    this.valueMinor,
    required this.numericValue,
    required this.valueFormatted,
    required this.location,
    required this.riskLevel,
    required this.riskBg,
    required this.riskColor,
    required this.monthlyCarryingCost,
    required this.aiSuggestion,
    this.stockInDate,
    this.lastMovementDate,
    this.hasKnownAge = true,
    this.color,
    this.size,
    this.material,
    this.imagePath,
    this.damageStatus,
    this.costPriceCents,
    this.retailPriceCents,
    this.isRetailPriceFallback = false,
    this.hasCostPrice = false,
    this.isAgeEstimated = false,
  });

  String get variantDisplayTitle {
    final parts = [
      if (color != null && color!.trim().isNotEmpty) color!.trim(),
      if (size != null && size!.trim().isNotEmpty) size!.trim(),
    ];
    if (parts.isNotEmpty) {
      if (material != null && material!.trim().isNotEmpty) {
        return '${parts.join(' / ')} • ${material!.trim()}';
      }
      return parts.join(' / ');
    }
    if (material != null && material!.trim().isNotEmpty) {
      return material!.trim();
    }
    return 'Default Variant';
  }

  int get costValueMinor =>
      (costPriceCents != null && costPriceCents! > 0) ? qty * costPriceCents! : 0;

  int get retailValueMinor => (retailPriceCents != null && retailPriceCents! > 0)
      ? qty * retailPriceCents!
      : 0;

  int get effectiveValueMinor {
    if (valueMinor != null) return valueMinor!;
    if (hasCostPrice && costPriceCents != null && costPriceCents! > 0) {
      return qty * costPriceCents!;
    }
    if (isRetailPriceFallback &&
        retailPriceCents != null &&
        retailPriceCents! > 0) {
      return qty * retailPriceCents!;
    }
    return MoneyMinor.fromMajor(numericValue);
  }

  /// Monthly carrying cost estimated at 1.8% (180 bps) in exact minor units.
  int get monthlyCarryingCostMinor =>
      MoneyMinor.applyBasisPoints(effectiveValueMinor, 180);

  double get costValue => MoneyMinor.toMajorDouble(costValueMinor);

  double get retailValue => MoneyMinor.toMajorDouble(retailValueMinor);

  int getValueMinorForBasis(String basis) {
    if (basis == 'Selling Price Basis') {
      return retailValueMinor;
    }
    if (hasCostPrice) {
      return costValueMinor;
    }
    if (isRetailPriceFallback) {
      return retailValueMinor;
    }
    return effectiveValueMinor;
  }

  double getValueForBasis(String basis) =>
      MoneyMinor.toMajorDouble(getValueMinorForBasis(basis));

  String getFormattedValueForBasis(String basis) {
    if (basis == 'Selling Price Basis') {
      return StockAgeingRepository.formatCurrencyMinor(retailValueMinor);
    }
    if (hasCostPrice) {
      return StockAgeingRepository.formatCurrencyMinor(costValueMinor);
    }
    if (isRetailPriceFallback) {
      return '${StockAgeingRepository.formatCurrencyMinor(retailValueMinor)} (Retail Est.)';
    }
    if (effectiveValueMinor > 0) {
      return valueFormatted;
    }
    return '₹0 (Unrecorded)';
  }

  Map<String, dynamic> toJson() {
    return {
      'productId': productId,
      'variantId': variantId,
      'name': name,
      'sku': sku,
      'category': category,
      'ageDays': ageDays,
      if (receiptAgeDays != null) 'receiptAgeDays': receiptAgeDays,
      if (inactivityDays != null) 'inactivityDays': inactivityDays,
      'hasKnownInactivity': hasKnownInactivity,
      'qty': qty,
      'valueMinor': effectiveValueMinor,
      'numericValue': numericValue,
      'valueFormatted': valueFormatted,
      'location': location,
      'riskLevel': riskLevel,
      'monthlyCarryingCost': monthlyCarryingCost,
      'aiSuggestion': aiSuggestion,
      if (stockInDate != null) 'stockInDate': stockInDate!.toIso8601String(),
      if (lastMovementDate != null)
        'lastMovementDate': lastMovementDate!.toIso8601String(),
      'hasKnownAge': hasKnownAge,
      if (color != null) 'color': color,
      if (size != null) 'size': size,
      if (material != null) 'material': material,
      if (imagePath != null) 'imagePath': imagePath,
      if (damageStatus != null) 'damageStatus': damageStatus,
      if (costPriceCents != null) 'costPriceCents': costPriceCents,
      if (retailPriceCents != null) 'retailPriceCents': retailPriceCents,
      'isRetailPriceFallback': isRetailPriceFallback,
      'hasCostPrice': hasCostPrice,
      'isAgeEstimated': isAgeEstimated,
    };
  }

  factory StockAgeingItem.fromJson(Map<String, dynamic> json) {
    final riskLvl = json['riskLevel'] as String? ?? 'low';
    Color bg;
    Color fg;
    final lowerRisk = riskLvl.toLowerCase();
    if (lowerRisk.contains('high') || lowerRisk.contains('critical')) {
      bg = const Color(0xFFFDE8E8);
      fg = const Color(0xFFE02424);
    } else if (lowerRisk.contains('med') || lowerRisk.contains('moderate')) {
      bg = const Color(0xFFFEF08A);
      fg = const Color(0xFF854D0E);
    } else {
      bg = const Color(0xFFDEF7EC);
      fg = const Color(0xFF03543F);
    }

    return StockAgeingItem(
      productId: json['productId'] as String? ?? '',
      variantId: json['variantId'] as String? ?? '',
      name: json['name'] as String? ?? '',
      sku: json['sku'] as String? ?? '',
      category: json['category'] as String? ?? '',
      ageDays: json['ageDays'] as int? ?? 0,
      receiptAgeDays: json['receiptAgeDays'] as int?,
      inactivityDays: json['inactivityDays'] as int?,
      hasKnownInactivity: json['hasKnownInactivity'] as bool? ?? true,
      qty: json['qty'] as int? ?? 0,
      valueMinor: json['valueMinor'] as int?,
      numericValue: (json['numericValue'] as num?)?.toDouble() ?? 0.0,
      valueFormatted: json['valueFormatted'] as String? ?? '',
      location: json['location'] as String? ?? '',
      riskLevel: riskLvl,
      riskBg: bg,
      riskColor: fg,
      monthlyCarryingCost: json['monthlyCarryingCost'] as String? ?? '',
      aiSuggestion: json['aiSuggestion'] as String? ?? '',
      stockInDate: json['stockInDate'] != null
          ? DateTime.tryParse(json['stockInDate'].toString())
          : null,
      lastMovementDate: json['lastMovementDate'] != null
          ? DateTime.tryParse(json['lastMovementDate'].toString())
          : null,
      hasKnownAge: json['hasKnownAge'] as bool? ?? true,
      color: json['color'] as String?,
      size: json['size'] as String?,
      material: json['material'] as String?,
      imagePath: json['imagePath'] as String?,
      damageStatus: json['damageStatus'] as String?,
      costPriceCents: json['costPriceCents'] as int?,
      retailPriceCents: json['retailPriceCents'] as int?,
      isRetailPriceFallback: json['isRetailPriceFallback'] as bool? ?? false,
      hasCostPrice: json['hasCostPrice'] as bool? ?? false,
      isAgeEstimated: json['isAgeEstimated'] as bool? ?? false,
    );
  }
}

class StockAgeingSummary {
  final List<StockAgeingItem> items;
  final int totalValueMinor;
  final double totalValue;
  final int totalUnits;
  final int trackedSkus;
  final int bucket0to30Minor;
  final int bucket31to90Minor;
  final int bucket91to180Minor;
  final int bucket180PlusMinor;
  final double bucket0to30Value;
  final double bucket31to90Value;
  final double bucket91to180Value;
  final double bucket180PlusValue;
  final Map<String, double> categoryDistribution;
  final List<String> categories;
  final int totalCostBasisMinor;
  final int totalRetailBasisMinor;
  final double totalCostBasisValue;
  final double totalRetailBasisValue;
  final int itemsUsingRetailFallback;
  final int itemsMissingCost;
  final bool isEstimateBasedOnEarliestReceipt;
  final bool hasInactivityTracking;
  final bool isUnavailable;
  final bool isVerifiedEmpty;
  final String? cacheScope;
  final bool isCoverageQualified;
  final DateTime? cachedAt;

  const StockAgeingSummary({
    required this.items,
    required this.totalValue,
    required this.totalUnits,
    required this.trackedSkus,
    required this.bucket0to30Value,
    required this.bucket31to90Value,
    required this.bucket91to180Value,
    required this.bucket180PlusValue,
    required this.categoryDistribution,
    required this.categories,
    this.totalValueMinor = 0,
    this.bucket0to30Minor = 0,
    this.bucket31to90Minor = 0,
    this.bucket91to180Minor = 0,
    this.bucket180PlusMinor = 0,
    this.totalCostBasisMinor = 0,
    this.totalRetailBasisMinor = 0,
    this.totalCostBasisValue = 0,
    this.totalRetailBasisValue = 0,
    this.itemsUsingRetailFallback = 0,
    this.itemsMissingCost = 0,
    this.isEstimateBasedOnEarliestReceipt = true,
    this.hasInactivityTracking = true,
    this.isUnavailable = false,
    this.isVerifiedEmpty = false,
    this.cacheScope,
    this.isCoverageQualified = true,
    this.cachedAt,
  });

  static const empty = StockAgeingSummary(
    items: [],
    totalValue: 0,
    totalUnits: 0,
    trackedSkus: 0,
    bucket0to30Value: 0,
    bucket31to90Value: 0,
    bucket91to180Value: 0,
    bucket180PlusValue: 0,
    categoryDistribution: {},
    categories: ['All Categories'],
    totalCostBasisValue: 0,
    totalRetailBasisValue: 0,
    itemsUsingRetailFallback: 0,
    itemsMissingCost: 0,
    isEstimateBasedOnEarliestReceipt: true,
    hasInactivityTracking: true,
    isUnavailable: false,
    isVerifiedEmpty: true,
    cacheScope: null,
    isCoverageQualified: true,
  );

  static StockAgeingSummary unavailable({String? scope}) => StockAgeingSummary(
    items: const [],
    totalValue: 0,
    totalUnits: 0,
    trackedSkus: 0,
    bucket0to30Value: 0,
    bucket31to90Value: 0,
    bucket91to180Value: 0,
    bucket180PlusValue: 0,
    categoryDistribution: const {},
    categories: const ['All Categories'],
    totalCostBasisValue: 0,
    totalRetailBasisValue: 0,
    itemsUsingRetailFallback: 0,
    itemsMissingCost: 0,
    isEstimateBasedOnEarliestReceipt: true,
    hasInactivityTracking: true,
    isUnavailable: true,
    isVerifiedEmpty: false,
    cacheScope: scope,
    isCoverageQualified: false,
  );

  bool get isEmpty => items.isEmpty;
}

class CachedStockScope {
  final String businessId;
  final String? locationId;
  final List<StockAgeingItem> items;
  final DateTime cachedAt;
  final bool isCoverageQualified;

  const CachedStockScope({
    required this.businessId,
    this.locationId,
    required this.items,
    required this.cachedAt,
    this.isCoverageQualified = true,
  });
}

class StockAgeingRepository {
  final SupabaseClient? client;
  final String? businessId;

  StockAgeingRepository({this.client, this.businessId});

  /// Documented cache freshness policy for offline stock ageing snapshots.
  /// Cached entries older than [defaultCacheTtl] (24 hours) are considered expired and rejected as unavailable.
  static const Duration defaultCacheTtl = Duration(hours: 24);

  static final Map<String, List<StockAgeingItem>> _localStockCache = {};
  static final Map<String, CachedStockScope> _scopedStockCache = {};

  static void setLocalStockForTesting(
    String key,
    List<StockAgeingItem> items, {
    String? businessId,
    String? locationId,
    DateTime? cachedAt,
    bool isCoverageQualified = true,
  }) {
    _localStockCache[key] = items;
    _scopedStockCache[key] = CachedStockScope(
      businessId: businessId ?? key,
      locationId: locationId,
      items: items,
      cachedAt: cachedAt ?? DateTime.now(),
      isCoverageQualified: isCoverageQualified,
    );

    final effectiveBiz = businessId ?? key;
    if (isCoverageQualified && effectiveBiz.trim().isNotEmpty) {
      try {
        final callerPrincipal =
            InsightsSnapshotStore.resolveCurrentPrincipalId();
        final snap = InsightsSnapshotRecord.create(
          userId: callerPrincipal ?? 'test_principal',
          businessId: effectiveBiz,
          locationId: locationId,
          reportType: 'dead_stock',
          filterCriteria: 'all',
          sourceObservedAt: cachedAt ?? DateTime.now(),
          createdAt: cachedAt ?? DateTime.now(),
          ttl: defaultCacheTtl,
          isCoverageQualified: isCoverageQualified,
          payload: {
            'totalUnits': items.fold<int>(0, (sum, i) => sum + i.qty),
            'items': items.map((i) => i.toJson()).toList(),
          },
        );
        InsightsSnapshotStore.instance.saveSnapshot(snap);
      } catch (error, stackTrace) {
        AppLogger.swallowed('StockAgeingRepository', 'Handled exception in setLocalStockForTesting', error, stackTrace);
      }
    }
  }

  /// Sets legacy unscoped stock in raw cache without scoped metadata for negative testing.
  static void setLegacyUnscopedStockForTesting(
    String key,
    List<StockAgeingItem> items,
  ) {
    _localStockCache[key] = items;
    _scopedStockCache.remove(key);
  }

  /// Clears in-memory test caches and durable snapshot store.
  static void clearCacheForTesting() {
    _localStockCache.clear();
    _scopedStockCache.clear();
    InsightsSnapshotStore.clearForTesting();
  }

  /// Clears only in-memory repository caches while preserving durable disk snapshots.
  static void clearMemoryCacheOnlyForTesting() {
    _localStockCache.clear();
    _scopedStockCache.clear();
  }

  static bool hasLocalStockForTesting(String key) =>
      _scopedStockCache.containsKey(key) || _localStockCache.containsKey(key);

  static List<StockAgeingItem> getLocalStockForTesting(String key) =>
      _scopedStockCache[key]?.items ?? _localStockCache[key] ?? const [];

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> _fetchAllPages(
    Future<dynamic> Function(int from, int to) queryBuilder, {
    int pageSize = 1000,
    int maxPages = 50,
    String entityName = 'records',
  }) async {
    final List<Map<String, dynamic>> results = [];
    int offset = 0;
    bool hasMore = true;
    int pages = 0;
    int? detectedServerCap;

    while (hasMore && pages < maxPages) {
      pages++;
      final dynamic res;
      try {
        res = await queryBuilder(offset, offset + pageSize - 1);
      } catch (e) {
        debugPrint(
          '[Pagination] Fetch failed on page $pages for $entityName: $e',
        );
        rethrow;
      }

      if (res is! List) {
        throw StateError(
          'Failed to establish pagination completeness for $entityName on page $pages: expected List but received ${res.runtimeType}.',
        );
      }

      final list = res.map((r) => Map<String, dynamic>.from(r as Map)).toList();
      results.addAll(list);

      if (list.isEmpty) {
        hasMore = false;
      } else {
        if (list.length < pageSize) {
          if (detectedServerCap == null) {
            detectedServerCap = list.length;
          } else if (list.length < detectedServerCap) {
            hasMore = false;
          }
        }
        offset += list.length;
      }
    }

    if (hasMore) {
      throw StateError(
        'Pagination safety cap reached ($maxPages pages / ${results.length} records) for $entityName. '
        'Incomplete data cannot be returned as complete.',
      );
    }
    return results;
  }

  static String normalizeLocationScope(String? loc) {
    if (loc == null) return 'all';
    final trimmed = loc.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'all') return 'all';
    return trimmed;
  }

  Future<StockAgeingSummary> loadStockAgeing({
    String? locationId,
    String? businessId,
  }) async {
    bindInsightsSnapshotAccess();
    final effectiveBusinessId =
        (businessId ??
                this.businessId ??
                CurrentBusinessService.instance.currentBusinessId)
            ?.trim();

    // Require a non-empty effective business ID before reading database or cached stock
    if (effectiveBusinessId == null || effectiveBusinessId.isEmpty) {
      return StockAgeingSummary.unavailable(scope: locationId);
    }

    final sb = _resolvedClient;
    if (sb == null) {
      return _buildLocalFallbackSummary(locationId, effectiveBusinessId);
    }

    try {
      // 1. Fetch real products with pagination and completeness check
      final productsList = await _fetchAllPages(
        (from, to) => sb
            .from('products')
            .select('id, name, category_id, created_at')
            .eq('business_id', effectiveBusinessId)
            .order('id')
            .range(from, to),
      );
      if (productsList.isEmpty) {
        return _buildEmptySummary();
      }

      final productIds = productsList.map((p) => p['id'] as String).toList();
      final productMap = {for (var p in productsList) p['id'] as String: p};

      // 2. Fetch real categories with pagination
      final categoriesList = await _fetchAllPages(
        (from, to) => sb
            .from('categories')
            .select('id, name')
            .eq('business_id', effectiveBusinessId)
            .order('id')
            .range(from, to),
      );
      final categoryMap = {
        for (var c in categoriesList) c['id'] as String: c['name'] as String,
      };

      // 3. Fetch real locations with pagination
      final locationsList = await _fetchAllPages(
        (from, to) => sb
            .from('locations')
            .select('id, name')
            .eq('business_id', effectiveBusinessId)
            .order('id')
            .range(from, to),
      );
      final locationMap = {
        for (var l in locationsList) l['id'] as String: l['name'] as String,
      };

      // 4. Fetch real product variants (chunked to prevent HTTP 414 URI Too Long)
      final List<Map<String, dynamic>> variantsList = [];
      const chunkSize = 50;
      for (var i = 0; i < productIds.length; i += chunkSize) {
        final chunk = productIds.sublist(
          i,
          i + chunkSize > productIds.length ? productIds.length : i + chunkSize,
        );
        final rows = await _fetchAllPages(
          (from, to) => sb
              .from('product_variants')
              .select(
                'id, product_id, sku, cost_price_cents, retail_price_cents, color, size, material, created_at',
              )
              .inFilter('product_id', chunk)
              .order('id')
              .range(from, to),
        );
        variantsList.addAll(rows);
      }
      if (variantsList.isEmpty) {
        return _buildEmptySummary();
      }

      final variantMap = {for (var v in variantsList) v['id'] as String: v};

      // 5. Fetch inventory balances with pagination
      final balancesList = await _fetchAllPages((from, to) {
        var q = sb
            .from('inventory_balances')
            .select('id, location_id, variant_id, available_qty')
            .eq('business_id', effectiveBusinessId);
        if (locationId != null &&
            locationId != 'none' &&
            locationId.isNotEmpty &&
            locationId != 'all') {
          q = q.eq('location_id', locationId);
        }
        return q.order('id').range(from, to);
      });

      // 6. Prefer server-side ledger anchor aggregation RPC (avoids downloading full inventory_ledger).
      //    Falls back to deterministic paged ledger fetch when RPC is unavailable (e.g., offline mocks).
      final Map<String, DateTime> locationVariantLastMovement = {};
      final Map<String, DateTime> locationVariantStockInDates = {};

      final isSpecificLoc =
          locationId != null &&
          locationId != 'none' &&
          locationId.isNotEmpty &&
          locationId != 'all';

      bool loadedAnchorsFromRpc = false;
      try {
        final anchorRows = await sb.rpc(
          'get_stock_ageing_ledger_anchors',
          params: {
            'p_business_id': effectiveBusinessId,
            'p_location_id': isSpecificLoc ? locationId : null,
          },
        );
        if (anchorRows is List && anchorRows.isNotEmpty) {
          for (final raw in anchorRows) {
            if (raw is! Map) continue;
            final vId = raw['variant_id'] as String?;
            final locId = raw['location_id'] as String?;
            if (vId == null || locId == null || locId.isEmpty) continue;
            final key = '$vId::$locId';
            final firstInStr = raw['first_stock_in_at'] as String?;
            if (firstInStr != null) {
              final firstIn = DateTime.tryParse(firstInStr);
              if (firstIn != null) {
                locationVariantStockInDates[key] = firstIn;
              }
            }
            final lastMoveStr = raw['last_movement_at'] as String?;
            if (lastMoveStr != null) {
              final lastMove = DateTime.tryParse(lastMoveStr);
              if (lastMove != null) {
                locationVariantLastMovement[key] = lastMove;
              }
            }
          }
          loadedAnchorsFromRpc = true;
        }
      } catch (rpcErr, rpcSt) {
        AppLogger.swallowed(
          'StockAgeingRepository',
          'get_stock_ageing_ledger_anchors RPC fallback to paged ledger scan',
          rpcErr,
          rpcSt,
        );
      }

      if (!loadedAnchorsFromRpc) {
        final ledgerList = await _fetchAllPages((from, to) {
          var q = sb
              .from('inventory_ledger')
              .select(
                'id, variant_id, location_id, event_type, quantity_delta, occurred_at, created_at',
              )
              .eq('business_id', effectiveBusinessId);
          if (isSpecificLoc) {
            q = q.eq('location_id', locationId);
          }
          return q
              .order('occurred_at', ascending: true)
              .order('id')
              .range(from, to);
        });

        for (final entry in ledgerList) {
          final vId = entry['variant_id'] as String?;
          if (vId == null) continue;
          final locId = entry['location_id'] as String?;
          final dateStr =
              entry['occurred_at'] as String? ?? entry['created_at'] as String?;
          if (dateStr != null) {
            final date = DateTime.tryParse(dateStr);
            if (date != null) {
              final qtyDelta = (entry['quantity_delta'] as num?)?.toInt() ?? 0;
              if (locId != null && locId.isNotEmpty) {
                final key = '$vId::$locId';
                if (qtyDelta > 0) {
                  locationVariantStockInDates.putIfAbsent(key, () => date);
                }
                final currentLatest = locationVariantLastMovement[key];
                if (currentLatest == null || date.isAfter(currentLatest)) {
                  locationVariantLastMovement[key] = date;
                }
              }
            }
          }
        }
      }

      // Build ageing items
      final List<StockAgeingItem> items = [];
      final now = DateTime.now();

      for (final b in balancesList) {
        final availableQty = (b['available_qty'] as num?)?.toInt() ?? 0;
        if (availableQty <= 0) continue;

        final vId = b['variant_id'] as String?;
        if (vId == null || !variantMap.containsKey(vId)) continue;
        final v = variantMap[vId]!;

        final pId = v['product_id'] as String?;
        if (pId == null || !productMap.containsKey(pId)) continue;
        final p = productMap[pId]!;

        final catId = p['category_id'] as String?;
        final categoryName = (catId != null && categoryMap.containsKey(catId))
            ? categoryMap[catId]!
            : 'Uncategorized';

        final locId = b['location_id'] as String?;
        final locationName = (locId != null && locationMap.containsKey(locId))
            ? locationMap[locId]!
            : (locId != null && locId.isNotEmpty
                  ? locId
                  : 'Unspecified Location');

        // Scoped to (variant_id, location_id)
        final locKey = locId != null ? '$vId::$locId' : null;
        final lastMovementDate = locKey != null
            ? locationVariantLastMovement[locKey]
            : null;
        final stockInDate = locKey != null
            ? locationVariantStockInDates[locKey]
            : null;

        final fallbackCreatedDate =
            DateTime.tryParse(v['created_at'] as String? ?? '') ??
            DateTime.tryParse(p['created_at'] as String? ?? '');

        final bool hasKnownMovement = lastMovementDate != null;
        final bool hasKnownReceipt = stockInDate != null;
        // Keep catalogue-created age explicitly estimated:
        final bool hasKnownAge = hasKnownReceipt;
        final bool isAgeEstimated =
            !hasKnownReceipt && fallbackCreatedDate != null;
        // Catalogue-created age must NOT establish known movement inactivity:
        final bool hasKnownInactivity = hasKnownMovement || hasKnownReceipt;

        // Receipt age (how long stock has been in inventory):
        final effectiveReceiptDate = stockInDate ?? fallbackCreatedDate ?? now;
        final receiptAgeDays = now
            .difference(effectiveReceiptDate)
            .inDays
            .clamp(0, 9999);

        // Inactivity (duration since last movement at this specific location):
        final effectiveActivityDate =
            lastMovementDate ?? stockInDate ?? fallbackCreatedDate ?? now;
        final inactivityDays = now
            .difference(effectiveActivityDate)
            .inDays
            .clamp(0, 9999);

        // Preserve ageDays as receipt-based stock age for existing ageing consumers
        final ageDays = receiptAgeDays;

        // Unit cost in exact integer minor units (paise/cents)
        final costPriceCents = (v['cost_price_cents'] as num?)?.toInt();
        final retailPriceCents = (v['retail_price_cents'] as num?)?.toInt();
        final hasCost = costPriceCents != null && costPriceCents > 0;
        final hasRetail = retailPriceCents != null && retailPriceCents > 0;
        final isRetailFallback = !hasCost && hasRetail;

        final unitCostMinor = hasCost
            ? costPriceCents
            : (hasRetail ? retailPriceCents : 0);

        final totalValueMinor = MoneyMinor.multiply(unitCostMinor, availableQty);
        final totalValue = MoneyMinor.toMajorDouble(totalValueMinor);

        // Risk buckets & colors based on stock age
        String riskLevel;
        Color riskBg;
        Color riskColor;
        if (ageDays <= 30) {
          riskLevel = 'Fresh';
          riskBg = const Color(0xFFE6F4EA);
          riskColor = const Color(0xFF137333);
        } else if (ageDays <= 90) {
          riskLevel = 'Active';
          riskBg = const Color(0xFFFEF3C7);
          riskColor = const Color(0xFFB45309);
        } else if (ageDays <= 180) {
          riskLevel = 'Aging';
          riskBg = const Color(0xFFFFEDD5);
          riskColor = const Color(0xFFC2410C);
        } else {
          riskLevel = 'Critical';
          riskBg = const Color(0xFFFEE2E2);
          riskColor = const Color(0xFFDC2626);
        }

        // Monthly carrying cost estimated at 1.8% (180 bps) in exact integer minor units
        final carryingCostMinor = MoneyMinor.applyBasisPoints(
          totalValueMinor,
          180,
        );
        final carryingCost = totalValueMinor > 0
            ? '₹${(carryingCostMinor + 50) ~/ MoneyMinor.scale} / mo'
            : '—';

        // Deterministic AI suggestion
        final String aiSuggestion;
        if (ageDays > 180) {
          aiSuggestion =
              'Static duration exceeds 180 days. Review promotional clearance markdown or location rebalance.';
        } else if (ageDays > 90) {
          aiSuggestion =
              'Inventory approaching aging threshold. Monitor weekly velocity.';
        } else {
          aiSuggestion = 'No AI recommendation available yet.';
        }

        items.add(
          StockAgeingItem(
            productId: p['id'] as String,
            variantId: vId,
            name: p['name'] as String? ?? 'Product',
            sku: v['sku'] as String? ?? '—',
            category: categoryName,
            ageDays: ageDays,
            receiptAgeDays: receiptAgeDays,
            inactivityDays: inactivityDays,
            hasKnownInactivity: hasKnownInactivity,
            qty: availableQty,
            valueMinor: totalValueMinor,
            numericValue: totalValue,
            valueFormatted: formatCurrencyMinor(totalValueMinor),
            location: locationName,
            riskLevel: riskLevel,
            riskBg: riskBg,
            riskColor: riskColor,
            monthlyCarryingCost: carryingCost,
            aiSuggestion: aiSuggestion,
            stockInDate: stockInDate,
            lastMovementDate: lastMovementDate,
            hasKnownAge: hasKnownAge,
            isAgeEstimated: isAgeEstimated,
            color: v['color'] as String?,
            size: v['size'] as String?,
            material: v['material'] as String?,
            imagePath: p['image_url'] as String?,
            damageStatus: ageDays > 180
                ? 'Quarantine Recommended'
                : 'Standard Stock',
            costPriceCents: costPriceCents,
            retailPriceCents: retailPriceCents,
            isRetailPriceFallback: isRetailFallback,
            hasCostPrice: hasCost,
          ),
        );
      }

      final summary = _compileSummary(items);
      final callerPrincipal = InsightsSnapshotStore.resolveCurrentPrincipalId(
        _resolvedClient?.auth.currentUser?.id,
      );
      if (callerPrincipal != null && callerPrincipal.isNotEmpty) {
        final now = DateTime.now();
        final normLoc = normalizeLocationScope(locationId);
        final snap = InsightsSnapshotRecord.create(
          userId: callerPrincipal,
          businessId: effectiveBusinessId,
          locationId: normLoc,
          reportType: 'dead_stock',
          filterCriteria: 'all',
          sourceObservedAt: now,
          createdAt: now,
          ttl: defaultCacheTtl,
          isCoverageQualified: true,
          payload: {
            'totalUnits': items.fold<int>(0, (sum, i) => sum + i.qty),
            'items': items.map((i) => i.toJson()).toList(),
          },
        );
        try {
          InsightsSnapshotStore.instance.saveSnapshot(snap);
        } catch (error, stackTrace) {
          AppLogger.swallowed('StockAgeingRepository', 'Handled exception in operation', error, stackTrace);
        }
      }

      return summary;
    } catch (e, st) {
      debugPrint('[StockAgeingRepository] Error loading stock ageing: $e\n$st');
      if (e is! StateError && e is! TypeError && e is! FormatException) {
        final errKind = classifyInsightsError(e);
        if (errKind == InsightsErrorKind.transientError) {
          final callerPrincipal =
              InsightsSnapshotStore.resolveCurrentPrincipalId(
                _resolvedClient?.auth.currentUser?.id,
              );
          final normLoc = normalizeLocationScope(locationId);
          final snap = InsightsSnapshotStore.instance.getSnapshot(
            businessId: effectiveBusinessId,
            locationId: normLoc,
            reportType: 'dead_stock',
            filterCriteria: 'all',
            userId: callerPrincipal,
          );
          if (snap != null && snap.isCoverageQualified && !snap.isExpired) {
            final rawItems = snap.payload['items'] as List?;
            if (rawItems != null) {
              final restored = rawItems
                  .map(
                    (m) => StockAgeingItem.fromJson(
                      Map<String, dynamic>.from(m as Map),
                    ),
                  )
                  .toList();
              return _compileSummary(
                restored,
                cacheScope: snap.locationId ?? normLoc,
                isCoverageQualified: snap.isCoverageQualified,
                cachedAt: snap.sourceObservedAt,
              );
            }
          }
        }
      }
      rethrow;
    }
  }

  StockAgeingSummary _compileSummary(
    List<StockAgeingItem> items, {
    String? cacheScope,
    bool isCoverageQualified = true,
    DateTime? cachedAt,
  }) {
    if (items.isEmpty) {
      return _buildEmptySummary(
        cacheScope: cacheScope,
        isCoverageQualified: isCoverageQualified,
        cachedAt: cachedAt,
      );
    }

    int totalValMinor = 0;
    int totalCostValMinor = 0;
    int totalRetailValMinor = 0;
    int itemsUsingFallback = 0;
    int itemsMissingCostCount = 0;
    int totalUnits = 0;
    int b0Minor = 0;
    int b31Minor = 0;
    int b91Minor = 0;
    int b180Minor = 0;

    final Map<String, int> catValuesMinor = {};

    for (final item in items) {
      final itemMinor = item.effectiveValueMinor;
      totalValMinor += itemMinor;
      totalCostValMinor += item.costValueMinor;
      totalRetailValMinor += item.retailValueMinor;
      if (item.isRetailPriceFallback) itemsUsingFallback++;
      if (!item.hasCostPrice) itemsMissingCostCount++;
      totalUnits += item.qty;

      if (item.ageDays <= 30) {
        b0Minor += itemMinor;
      } else if (item.ageDays <= 90) {
        b31Minor += itemMinor;
      } else if (item.ageDays <= 180) {
        b91Minor += itemMinor;
      } else {
        b180Minor += itemMinor;
      }

      catValuesMinor[item.category] =
          (catValuesMinor[item.category] ?? 0) + itemMinor;
    }

    final Map<String, double> catDist = {};
    if (totalValMinor > 0) {
      for (final entry in catValuesMinor.entries) {
        catDist[entry.key] = MoneyMinor.sharePercent(
          entry.value,
          totalValMinor,
        );
      }
    } else {
      for (final cat in catValuesMinor.keys) {
        catDist[cat] = 100.0 / catValuesMinor.length;
      }
    }

    final categories = ['All Categories', ...catValuesMinor.keys];

    return StockAgeingSummary(
      items: items,
      totalValueMinor: totalValMinor,
      totalValue: MoneyMinor.toMajorDouble(totalValMinor),
      totalUnits: totalUnits,
      trackedSkus: items.length,
      bucket0to30Minor: b0Minor,
      bucket31to90Minor: b31Minor,
      bucket91to180Minor: b91Minor,
      bucket180PlusMinor: b180Minor,
      bucket0to30Value: MoneyMinor.toMajorDouble(b0Minor),
      bucket31to90Value: MoneyMinor.toMajorDouble(b31Minor),
      bucket91to180Value: MoneyMinor.toMajorDouble(b91Minor),
      bucket180PlusValue: MoneyMinor.toMajorDouble(b180Minor),
      categoryDistribution: catDist,
      categories: categories,
      totalCostBasisMinor: totalCostValMinor,
      totalRetailBasisMinor: totalRetailValMinor,
      totalCostBasisValue: MoneyMinor.toMajorDouble(totalCostValMinor),
      totalRetailBasisValue: MoneyMinor.toMajorDouble(totalRetailValMinor),
      itemsUsingRetailFallback: itemsUsingFallback,
      itemsMissingCost: itemsMissingCostCount,
      isEstimateBasedOnEarliestReceipt: true,
      hasInactivityTracking: true,
      isUnavailable: false,
      isVerifiedEmpty: items.isEmpty,
      cacheScope: cacheScope,
      isCoverageQualified: isCoverageQualified,
      cachedAt: cachedAt,
    );
  }

  StockAgeingSummary _buildEmptySummary({
    String? cacheScope,
    bool isCoverageQualified = true,
    DateTime? cachedAt,
  }) {
    return StockAgeingSummary(
      items: const [],
      totalValue: 0,
      totalUnits: 0,
      trackedSkus: 0,
      bucket0to30Value: 0,
      bucket31to90Value: 0,
      bucket91to180Value: 0,
      bucket180PlusValue: 0,
      categoryDistribution: const {},
      categories: const ['All Categories'],
      totalCostBasisValue: 0,
      totalRetailBasisValue: 0,
      itemsUsingRetailFallback: 0,
      itemsMissingCost: 0,
      isEstimateBasedOnEarliestReceipt: true,
      hasInactivityTracking: true,
      isUnavailable: false,
      isVerifiedEmpty: true,
      cacheScope: cacheScope,
      isCoverageQualified: isCoverageQualified,
      cachedAt: cachedAt,
    );
  }

  Future<StockAgeingSummary> _buildLocalFallbackSummary(
    String? locationId,
    String? businessId,
  ) async {
    final effectiveBiz = businessId?.trim();
    // Require a non-empty effective business ID before reading cached stock
    if (effectiveBiz == null || effectiveBiz.isEmpty) {
      return StockAgeingSummary.unavailable(scope: locationId);
    }

    final normalizedReqLoc = normalizeLocationScope(locationId);
    final now = DateTime.now();

    // Look for candidate in _scopedStockCache
    CachedStockScope? candidate;
    String? matchedKey;

    final compoundKey = '$effectiveBiz::$normalizedReqLoc';
    if (_scopedStockCache.containsKey(compoundKey)) {
      candidate = _scopedStockCache[compoundKey];
      matchedKey = compoundKey;
    } else if (locationId != null &&
        locationId.trim().isNotEmpty &&
        _scopedStockCache.containsKey('$effectiveBiz::${locationId.trim()}')) {
      candidate = _scopedStockCache['$effectiveBiz::${locationId.trim()}'];
      matchedKey = '$effectiveBiz::${locationId.trim()}';
    } else if (locationId != null &&
        locationId.trim().isNotEmpty &&
        _scopedStockCache.containsKey(locationId.trim())) {
      candidate = _scopedStockCache[locationId.trim()];
      matchedKey = locationId.trim();
    } else if (_scopedStockCache.containsKey(effectiveBiz)) {
      candidate = _scopedStockCache[effectiveBiz];
      matchedKey = effectiveBiz;
    }

    if (candidate == null) {
      // Check durable store before returning unavailable
      final callerPrincipal = InsightsSnapshotStore.resolveCurrentPrincipalId(
        _resolvedClient?.auth.currentUser?.id,
      );
      final snap = InsightsSnapshotStore.instance.getSnapshot(
        businessId: effectiveBiz,
        locationId: normalizedReqLoc,
        reportType: 'dead_stock',
        filterCriteria: 'all',
        userId: callerPrincipal,
      );
      if (snap != null && snap.isCoverageQualified && !snap.isExpired) {
        final rawItems = snap.payload['items'] as List?;
        if (rawItems != null) {
          final restored = rawItems
              .map(
                (m) => StockAgeingItem.fromJson(
                  Map<String, dynamic>.from(m as Map),
                ),
              )
              .toList();
          return _compileSummary(
            restored,
            cacheScope: snap.locationId ?? normalizedReqLoc,
            isCoverageQualified: snap.isCoverageQualified,
            cachedAt: snap.sourceObservedAt,
          );
        }
      }
      return StockAgeingSummary.unavailable(scope: locationId ?? effectiveBiz);
    }

    // 1. Exact cached business match; missing scope metadata must return unavailable
    if (candidate.businessId.trim().isEmpty ||
        candidate.businessId.trim() != effectiveBiz) {
      return StockAgeingSummary.unavailable(scope: locationId ?? effectiveBiz);
    }

    // 2. Missing cached location metadata must return unavailable
    if (candidate.locationId == null || candidate.locationId!.trim().isEmpty) {
      return StockAgeingSummary.unavailable(scope: locationId ?? effectiveBiz);
    }

    // 3. Normalized location match
    final normalizedCachedLoc = normalizeLocationScope(candidate.locationId);
    if (normalizedCachedLoc != normalizedReqLoc) {
      return StockAgeingSummary.unavailable(scope: locationId ?? effectiveBiz);
    }

    // 4. Coverage completeness check
    if (!candidate.isCoverageQualified) {
      return StockAgeingSummary.unavailable(scope: locationId ?? effectiveBiz);
    }

    // 5. Freshness policy check (TTL 24 hours)
    if (now.difference(candidate.cachedAt) > defaultCacheTtl) {
      return StockAgeingSummary.unavailable(scope: locationId ?? effectiveBiz);
    }

    return _compileSummary(
      candidate.items,
      cacheScope: matchedKey,
      isCoverageQualified: true,
      cachedAt: candidate.cachedAt,
    );
  }

  static String formatCurrencyMinor(int minorUnits) =>
      MoneyMinor.formatIndianCompact(minorUnits);

  static String formatCurrency(double amount) =>
      MoneyMinor.formatIndianCompact(MoneyMinor.fromMajor(amount));
}
