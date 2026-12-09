import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/business/current_business_service.dart';
import '../../insights/data/insights_snapshot_store.dart';
import '../../insights/data/insights_snapshot_access.dart';
import '../../insights/presentation/widgets/insights_state_widgets.dart';
import '../presentation/widgets/demand_forecast_view.dart';
import 'package:threadstock/core/logging/app_logger.dart';

enum ForecastUiState {
  loading,
  insufficientData,
  ready,
  generating,
  loaded,
  error,
}

class ForecastReadinessCondition {
  final String title;
  final bool isMet;
  final String details;

  const ForecastReadinessCondition({
    required this.title,
    required this.isMet,
    required this.details,
  });
}

class DemandForecastSummary {
  final ForecastUiState state;
  final String? businessId;
  final String? locationId;
  final int productsCount;
  final int variantsCount;
  final int locationsCount;
  final int inventoryBalancesCount;
  final int ledgerRowsCount;
  final int demandObservationsCount;
  final int distinctDaysCount;
  final List<ForecastReadinessCondition> readinessConditions;
  final bool isReady;
  final String? forecastedSales;
  final String? recommendedOrders;
  final String? highRiskSkus;
  final List<DemandForecastProductRow> productsRequiringAttention;
  final DemandForecastProductRow? selectedProduct;
  final String? aiInsight;
  final String? errorMessage;
  final DateTime? cachedAt;
  final String? cacheScope;
  final bool isCoverageQualified;

  const DemandForecastSummary({
    required this.state,
    this.businessId,
    this.locationId,
    this.productsCount = 0,
    this.variantsCount = 0,
    this.locationsCount = 0,
    this.inventoryBalancesCount = 0,
    this.ledgerRowsCount = 0,
    this.demandObservationsCount = 0,
    this.distinctDaysCount = 0,
    this.readinessConditions = const [],
    this.isReady = false,
    this.forecastedSales,
    this.recommendedOrders,
    this.highRiskSkus,
    this.productsRequiringAttention = const [],
    this.selectedProduct,
    this.aiInsight,
    this.errorMessage,
    this.cachedAt,
    this.cacheScope,
    this.isCoverageQualified = true,
  });
}

class DemandForecastRepository {
  final SupabaseClient? client;

  DemandForecastRepository({this.client});

  static SupabaseClient? _testClient;
  static void setClientForTesting(SupabaseClient? testClient) {
    _testClient = testClient;
  }

  SupabaseClient? get _resolvedClient {
    if (_testClient != null) return _testClient;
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
        'Incomplete demand forecast data cannot be returned as complete.',
      );
    }
    return results;
  }

  Future<DemandForecastSummary> loadDemandForecast({
    String? locationId,
    String? businessId,
    DateTime? referenceDate,
  }) async {
    bindInsightsSnapshotAccess();
    final sb = _resolvedClient;
    final effectiveBusinessId =
        businessId ?? CurrentBusinessService.instance.currentBusinessId;
    if (sb == null ||
        effectiveBusinessId == null ||
        effectiveBusinessId.isEmpty) {
      return _buildInsufficientState(
        businessId: effectiveBusinessId,
        locationId: locationId,
        productsCount: 0,
        variantsCount: 0,
        locationsCount: 0,
        balancesCount: 0,
        ledgerCount: 0,
        demandObservationsCount: 0,
        distinctDaysCount: 0,
      );
    }

    final refDate = referenceDate ?? DateTime.now();
    final periodEnd = DateTime.utc(
      refDate.year,
      refDate.month,
      refDate.day,
      23,
      59,
      59,
      999,
    );
    final periodStart = periodEnd.subtract(const Duration(days: 30));

    try {
      // 1. Fetch real products with pagination & completeness check
      final productsList = await _fetchAllPages(
        (from, to) => sb
            .from('products')
            .select('id, name, status')
            .eq('business_id', effectiveBusinessId)
            .order('id')
            .range(from, to),
        entityName: 'products',
      );

      // Active products strictly required for forecast readiness & attention
      final activeProducts = productsList
          .where((p) => p['status'] == 'active')
          .toList();
      final activeProductIds = activeProducts
          .map((p) => p['id'] as String)
          .toSet();
      final activeProductsCount = activeProducts.length;

      // 2. Fetch variants for active products with pagination
      final List<Map<String, dynamic>> variantsList = [];
      if (activeProductIds.isNotEmpty) {
        final activeList = activeProductIds.toList();
        const chunkSize = 50;
        for (var i = 0; i < activeList.length; i += chunkSize) {
          final chunk = activeList.sublist(
            i,
            i + chunkSize > activeList.length
                ? activeList.length
                : i + chunkSize,
          );
          final rows = await _fetchAllPages(
            (from, to) => sb
                .from('product_variants')
                .select('id, product_id, sku, retail_price_cents, status')
                .inFilter('product_id', chunk)
                .order('id')
                .range(from, to),
            entityName: 'product_variants',
          );
          variantsList.addAll(rows);
        }
      }

      // Filter strictly to eligible active variants
      final eligibleVariants = variantsList.where((v) {
        final pId = v['product_id'] as String?;
        if (pId == null || !activeProductIds.contains(pId)) return false;
        final status = v['status'] as String?;
        if (status != null && status.toLowerCase() != 'active') return false;
        return true;
      }).toList();
      final eligibleVariantIds = eligibleVariants
          .map((v) => v['id'] as String)
          .toSet();
      final variantsCount = eligibleVariants.length;

      // 3. Fetch locations with pagination
      final locationsList = await _fetchAllPages(
        (from, to) => sb
            .from('locations')
            .select('id, name')
            .eq('business_id', effectiveBusinessId)
            .order('id')
            .range(from, to),
        entityName: 'locations',
      );
      final locationsCount = locationsList.length;

      // 4. Fetch inventory balances with pagination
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
      }, entityName: 'inventory_balances');
      final balancesCount = balancesList.length;

      // 5. Fetch inventory ledger transactions with pagination
      final ledgerList = await _fetchAllPages((from, to) {
        var q = sb
            .from('inventory_ledger')
            .select(
              'id, variant_id, location_id, event_type, quantity_delta, occurred_at',
            )
            .eq('business_id', effectiveBusinessId);
        if (locationId != null &&
            locationId != 'none' &&
            locationId.isNotEmpty &&
            locationId != 'all') {
          q = q.eq('location_id', locationId);
        }
        return q
            .order('occurred_at', ascending: true)
            .order('id')
            .range(from, to);
      }, entityName: 'inventory_ledger');
      final ledgerCount = ledgerList.length;

      final endOfRefDay = DateTime.utc(
        refDate.year,
        refDate.month,
        refDate.day,
        23,
        59,
        59,
        999,
      );

      // Exclude future events AND filter strictly to eligible active variants:
      final validLedger = ledgerList.where((row) {
        final vId = row['variant_id'] as String?;
        if (vId == null || !eligibleVariantIds.contains(vId)) return false;
        final dateStr = row['occurred_at'] as String?;
        if (dateStr == null) return false;
        final d = DateTime.tryParse(dateStr);
        if (d == null) return false;
        return !d.toUtc().isAfter(endOfRefDay);
      }).toList();

      // Identify real demand observations (sales or stock-outs)
      final demandTx = validLedger.where((row) {
        final event = row['event_type'] as String?;
        return event == 'sale' || event == 'stock_out';
      }).toList();
      final demandObservationsCount = demandTx.length;

      // Calculate distinct calendar dates of sales/demand activity
      final distinctDays = <String>{};
      for (final tx in demandTx) {
        final occurredAt = tx['occurred_at'] as String?;
        if (occurredAt != null && occurredAt.length >= 10) {
          distinctDays.add(occurredAt.substring(0, 10));
        }
      }
      final distinctDaysCount = distinctDays.length;

      // Deterministic readiness rules:
      final catalogReady = activeProductsCount >= 3;
      final inventoryReady = locationsCount >= 1 && balancesCount >= 1;
      final salesHistoryReady = demandObservationsCount >= 14;
      final timelineReady = distinctDaysCount >= 7;

      final isReady =
          catalogReady && inventoryReady && salesHistoryReady && timelineReady;

      if (!isReady) {
        return _buildInsufficientState(
          businessId: effectiveBusinessId,
          locationId: locationId,
          productsCount: activeProductsCount,
          variantsCount: variantsCount,
          locationsCount: locationsCount,
          balancesCount: balancesCount,
          ledgerCount: ledgerCount,
          demandObservationsCount: demandObservationsCount,
          distinctDaysCount: distinctDaysCount,
        );
      }

      // Filter balances strictly to eligible variants
      final eligibleBalances = balancesList.where((b) {
        final vId = b['variant_id'] as String?;
        return vId != null && eligibleVariantIds.contains(vId);
      }).toList();

      // Compute deterministic runout estimation strictly for active products and eligible variants
      final summary = buildDeterministicForecast(
        businessId: effectiveBusinessId,
        locationId: locationId,
        productsList: activeProducts,
        variantsList: eligibleVariants,
        balancesList: eligibleBalances,
        ledgerList: validLedger,
        demandObservationsCount: demandObservationsCount,
        distinctDaysCount: distinctDaysCount,
        referenceNow: refDate,
      );

      if (effectiveBusinessId.isNotEmpty && summary.isReady) {
        final now = DateTime.now();
        final callerPrincipal = InsightsSnapshotStore.resolveCurrentPrincipalId(
          _resolvedClient?.auth.currentUser?.id,
        );
        if (callerPrincipal != null && callerPrincipal.isNotEmpty) {
          final snap = InsightsSnapshotRecord.create(
            userId: callerPrincipal,
            businessId: effectiveBusinessId,
            locationId: locationId,
            reportType: 'demand_forecast',
            filterCriteria: '30_days',
            periodStart: periodStart,
            periodEnd: periodEnd,
            timezone: 'UTC',
            calculationVersion: InsightsSnapshotStore.currentCalculationVersion,
            sourceObservedAt: now,
            createdAt: now,
            isCoverageQualified: true,
            payload: {
              'productsCount': summary.productsCount,
              'variantsCount': summary.variantsCount,
              'locationsCount': summary.locationsCount,
              'inventoryBalancesCount': summary.inventoryBalancesCount,
              'ledgerRowsCount': summary.ledgerRowsCount,
              'demandObservationsCount': summary.demandObservationsCount,
              'distinctDaysCount': summary.distinctDaysCount,
              'forecastedSales': summary.forecastedSales,
              'recommendedOrders': summary.recommendedOrders,
              'highRiskSkus': summary.highRiskSkus,
              'aiInsight': summary.aiInsight,
              'productsRequiringAttention': summary.productsRequiringAttention
                  .map((r) => r.toJson())
                  .toList(),
            },
          );
          try {
            InsightsSnapshotStore.instance.saveSnapshot(snap);
          } catch (error, stackTrace) {
            AppLogger.swallowed('DemandForecastRepository', 'Handled exception in operation', error, stackTrace);
          }
        }
      }

      return summary;
    } catch (e, st) {
      debugPrint(
        '[DemandForecastRepository] Error loading real forecast data: $e\n$st',
      );
      final errKind = classifyInsightsError(e);
      if (errKind == InsightsErrorKind.transientError &&
          effectiveBusinessId.isNotEmpty) {
        final callerPrincipal = InsightsSnapshotStore.resolveCurrentPrincipalId(
          _resolvedClient?.auth.currentUser?.id,
        );
        final snap = InsightsSnapshotStore.instance.getSnapshot(
          businessId: effectiveBusinessId,
          locationId: locationId,
          reportType: 'demand_forecast',
          filterCriteria: '30_days',
          periodStart: periodStart,
          periodEnd: periodEnd,
          timezone: 'UTC',
          calculationVersion: InsightsSnapshotStore.currentCalculationVersion,
          userId: callerPrincipal,
        );
        if (snap != null && snap.isCoverageQualified && !snap.isExpired) {
          final pay = snap.payload;
          final restoredRows =
              (pay['productsRequiringAttention'] as List?)
                  ?.whereType<Map<String, dynamic>>()
                  .map((r) => DemandForecastProductRow.fromJson(r))
                  .toList() ??
              [];
          return DemandForecastSummary(
            state: ForecastUiState.loaded,
            businessId: effectiveBusinessId,
            locationId: locationId,
            productsCount: pay['productsCount'] as int? ?? 0,
            variantsCount: pay['variantsCount'] as int? ?? 0,
            locationsCount: pay['locationsCount'] as int? ?? 0,
            inventoryBalancesCount: pay['inventoryBalancesCount'] as int? ?? 0,
            ledgerRowsCount: pay['ledgerRowsCount'] as int? ?? 0,
            demandObservationsCount:
                pay['demandObservationsCount'] as int? ?? 0,
            distinctDaysCount: pay['distinctDaysCount'] as int? ?? 0,
            isReady: true,
            forecastedSales: pay['forecastedSales'] as String?,
            recommendedOrders: pay['recommendedOrders'] as String?,
            highRiskSkus: pay['highRiskSkus'] as String?,
            productsRequiringAttention: restoredRows,
            selectedProduct: restoredRows.isNotEmpty
                ? restoredRows.first
                : null,
            aiInsight: pay['aiInsight'] as String?,
            cachedAt: snap.sourceObservedAt,
            cacheScope: snap.normalizedLocationId == null
                ? 'All Locations'
                : 'Location: ${snap.normalizedLocationId}',
            isCoverageQualified: snap.isCoverageQualified,
          );
        }
      }
      return DemandForecastSummary(
        state: ForecastUiState.error,
        businessId: effectiveBusinessId,
        locationId: locationId,
        errorMessage: 'Unable to query forecast parameters: $e',
      );
    }
  }

  /// Calculates deterministic runout days and run-rate demand forecast.
  ///
  /// Formula & Scope:
  /// - Observation window W = max(7, elapsed calendar days from earliest demand event to referenceDate).
  ///   Observation window ends strictly at referenceDate, including trailing zero-sale days.
  ///   Earliest date is derived ONLY from demand events (sale, stock_out, return) to prevent unrelated movements
  ///   (e.g. purchases, write-offs, transfers) from altering the denominator. Future events are excluded.
  /// - Returns: Gross sold units minus returned units: D_v = max(0, sold - returned).
  /// - Daily run-rate: R_v = D_v / W.
  /// - Stock on hand: S_v = available_qty.
  /// - Runout days T_v:
  ///   - If S_v <= 0: T_v = 0 (Critical stockout).
  ///   - If R_v > 0: T_v = floor(S_v / R_v).
  ///   - If R_v == 0: T_v = null ("No active demand" / "Low Velocity").
  /// - Honest labeling: Clearly documented as a deterministic run-rate estimate;
  ///   does not claim statistical forecast accuracy or predictive AI capabilities.
  DemandForecastSummary buildDeterministicForecast({
    required String? businessId,
    required String? locationId,
    required List<dynamic> productsList,
    required List<dynamic> variantsList,
    required List<dynamic> balancesList,
    required List<dynamic> ledgerList,
    required int demandObservationsCount,
    required int distinctDaysCount,
    DateTime? referenceNow,
  }) {
    final now = referenceNow ?? DateTime.now();
    final refUtc = DateTime.utc(now.year, now.month, now.day);
    final endOfRefDay = DateTime.utc(
      now.year,
      now.month,
      now.day,
      23,
      59,
      59,
      999,
    );

    // Product name lookup strictly for provided (active) products
    final Map<String, String> productNameMap = {
      for (final p in productsList)
        (p['id'] as String): (p['name'] as String? ?? 'Product'),
    };

    // Filter variants to only those active and belonging to active products
    final activeVariants = variantsList.where((v) {
      final pId = v['product_id'] as String?;
      if (pId == null || !productNameMap.containsKey(pId)) return false;
      final status = v['status'] as String?;
      if (status != null && status.toLowerCase() != 'active') return false;
      return true;
    }).toList();
    final eligibleVariantIds = activeVariants
        .map((v) => v['id'] as String)
        .toSet();

    // 1. Determine observation window W in elapsed calendar days
    // strictly ending at the reference date, including trailing zero-sale days!
    // Earliest date is derived ONLY from demand events for eligible variants.
    DateTime? earliestDemandDate;
    for (final tx in ledgerList) {
      final vId = tx['variant_id'] as String?;
      if (vId == null || !eligibleVariantIds.contains(vId)) continue;
      final event = tx['event_type'] as String?;
      if (event == 'sale' || event == 'stock_out' || event == 'return') {
        final dateStr = tx['occurred_at'] as String?;
        if (dateStr != null) {
          final d = DateTime.tryParse(dateStr);
          if (d != null && !d.toUtc().isAfter(endOfRefDay)) {
            if (earliestDemandDate == null ||
                d.toUtc().isBefore(earliestDemandDate)) {
              earliestDemandDate = d.toUtc();
            }
          }
        }
      }
    }

    int windowDays = 7;
    if (earliestDemandDate != null) {
      final earliestUtc = DateTime.utc(
        earliestDemandDate.year,
        earliestDemandDate.month,
        earliestDemandDate.day,
      );
      final diff = refUtc.difference(earliestUtc).inDays + 1;
      windowDays = diff > 7 ? diff : 7;
    }

    // 2. Aggregate demand & return units strictly per eligible variant
    final Map<String, int> soldUnitsPerVariant = {};
    final Map<String, int> returnedUnitsPerVariant = {};

    for (final tx in ledgerList) {
      final dateStr = tx['occurred_at'] as String?;
      if (dateStr != null) {
        final d = DateTime.tryParse(dateStr);
        if (d != null && d.toUtc().isAfter(endOfRefDay)) {
          // Exclude future events
          continue;
        }
      }

      final vId = tx['variant_id'] as String?;
      if (vId == null || !eligibleVariantIds.contains(vId)) continue;
      final event = tx['event_type'] as String?;
      final rawDelta = (tx['quantity_delta'] as num?)?.toInt() ?? 0;
      final qty = rawDelta.abs();

      if (event == 'sale' || event == 'stock_out') {
        soldUnitsPerVariant[vId] = (soldUnitsPerVariant[vId] ?? 0) + qty;
      } else if (event == 'return') {
        returnedUnitsPerVariant[vId] =
            (returnedUnitsPerVariant[vId] ?? 0) + qty;
      }
    }

    // 3. Stock on hand strictly per eligible variant
    final Map<String, int> stockOnHandPerVariant = {};
    for (final b in balancesList) {
      final vId = b['variant_id'] as String?;
      if (vId == null || !eligibleVariantIds.contains(vId)) continue;
      final available = (b['available_qty'] as num?)?.toInt() ?? 0;
      stockOnHandPerVariant[vId] =
          (stockOnHandPerVariant[vId] ?? 0) + available;
    }

    // 5. Construct product rows
    final List<DemandForecastProductRow> rows = [];
    int criticalCount = 0;
    int reorderCount = 0;
    double total30dForecastUnits = 0.0;

    for (final v in activeVariants) {
      final vId = v['id'] as String;
      final pId = v['product_id'] as String?;
      final pName = productNameMap[pId] ?? 'Product';
      final sku = v['sku'] as String? ?? '—';

      // A catalog variant with no inventory record or demand in this scope is unobserved.
      if (!stockOnHandPerVariant.containsKey(vId) &&
          !soldUnitsPerVariant.containsKey(vId) &&
          !returnedUnitsPerVariant.containsKey(vId)) continue;

      final sold = soldUnitsPerVariant[vId] ?? 0;
      final returned = returnedUnitsPerVariant[vId] ?? 0;
      final netDemand = (sold - returned) > 0 ? (sold - returned) : 0;
      final currentStock = stockOnHandPerVariant[vId] ?? 0;

      final double dailyRunRate = netDemand / windowDays;
      final int forecastDemand30d = (dailyRunRate * 30).round();
      total30dForecastUnits += forecastDemand30d;

      String coverage;
      String riskLevel;
      Color riskBg;
      Color riskColor;
      String suggestedAction;

      if (currentStock <= 0) {
        coverage = '0 days (Stockout)';
        riskLevel = 'Critical';
        riskBg = const Color(0xFFFEE2E2);
        riskColor = const Color(0xFFDC2626);
        suggestedAction = 'Reorder immediately';
        criticalCount++;
        reorderCount++;
      } else if (dailyRunRate > 0) {
        final int runoutDays = (currentStock / dailyRunRate).floor();
        coverage = '$runoutDays days';

        if (runoutDays <= 7) {
          riskLevel = 'Critical';
          riskBg = const Color(0xFFFEE2E2);
          riskColor = const Color(0xFFDC2626);
          suggestedAction = 'Reorder immediately';
          criticalCount++;
          reorderCount++;
        } else if (runoutDays <= 21) {
          riskLevel = 'Moderate';
          riskBg = const Color(0xFFFEF3C7);
          riskColor = const Color(0xFFD97706);
          suggestedAction = 'Review replenishment reorder';
          reorderCount++;
        } else {
          riskLevel = 'Adequate';
          riskBg = const Color(0xFFECFDF5);
          riskColor = const Color(0xFF059669);
          suggestedAction = 'Optimal balance';
        }
      } else {
        coverage = 'No active demand';
        riskLevel = 'Low Velocity';
        riskBg = const Color(0xFFF1F5F9);
        riskColor = const Color(0xFF64748B);
        suggestedAction = 'Monitor movement';
      }

      rows.add(
        DemandForecastProductRow(
          name: pName,
          sku: sku,
          currentStock: '$currentStock units',
          forecastDemand: '$forecastDemand30d units / 30d',
          incoming: '—',
          coverage: coverage,
          riskLevel: riskLevel,
          riskBg: riskBg,
          riskColor: riskColor,
          suggestedAction: suggestedAction,
        ),
      );
    }

    int riskWeight(String level) {
      switch (level) {
        case 'Critical':
          return 0;
        case 'Moderate':
          return 1;
        case 'Adequate':
          return 2;
        default:
          return 3;
      }
    }

    rows.sort(
      (a, b) => riskWeight(a.riskLevel).compareTo(riskWeight(b.riskLevel)),
    );

    final eligibleBalancesCount = balancesList.where((b) {
      final vId = b['variant_id'] as String?;
      return vId != null && eligibleVariantIds.contains(vId);
    }).length;
    final eligibleLedgerCount = ledgerList.where((tx) {
      final vId = tx['variant_id'] as String?;
      return vId != null && eligibleVariantIds.contains(vId);
    }).length;

    final conditions = [
      ForecastReadinessCondition(
        title: 'Product catalog created',
        isMet: true,
        details: '${productsList.length} active products tracked',
      ),
      ForecastReadinessCondition(
        title: 'Inventory tracking started',
        isMet: true,
        details: '$eligibleBalancesCount stock records across locations',
      ),
      ForecastReadinessCondition(
        title: 'More sales history needed',
        isMet: true,
        details: '$demandObservationsCount demand events recorded',
      ),
      ForecastReadinessCondition(
        title: 'More demand observations needed',
        isMet: true,
        details: '$distinctDaysCount active demand days observed',
      ),
    ];

    final summary = DemandForecastSummary(
      state: ForecastUiState.loaded,
      businessId: businessId,
      locationId: locationId,
      productsCount: productsList.length,
      variantsCount: activeVariants.length,
      locationsCount: eligibleBalancesCount > 0 ? 1 : 0,
      inventoryBalancesCount: eligibleBalancesCount,
      ledgerRowsCount: eligibleLedgerCount,
      demandObservationsCount: demandObservationsCount,
      distinctDaysCount: distinctDaysCount,
      readinessConditions: conditions,
      isReady: true,
      forecastedSales: '${total30dForecastUnits.round()} units / 30d',
      recommendedOrders: '$reorderCount styles',
      highRiskSkus: '$criticalCount styles',
      productsRequiringAttention: rows,
      selectedProduct: rows.isNotEmpty ? rows.first : null,
      aiInsight:
          'Deterministic run-rate calculation based on $windowDays elapsed calendar days of historical movement. Not a statistical, machine-learning, or predictive AI model.',
    );
    return summary;
  }

  DemandForecastSummary _buildInsufficientState({
    required String? businessId,
    required String? locationId,
    required int productsCount,
    required int variantsCount,
    required int locationsCount,
    required int balancesCount,
    required int ledgerCount,
    required int demandObservationsCount,
    required int distinctDaysCount,
  }) {
    // Deterministic readiness rules:
    // 1. Catalog created with at least 3 distinct active products
    final catalogReady = productsCount >= 3;
    // 2. Inventory tracking active across at least 1 real location and 1 balance
    final inventoryReady = locationsCount >= 1 && balancesCount >= 1;
    // 3. At least 14 historical sales / demand observations
    final salesHistoryReady = demandObservationsCount >= 14;
    // 4. Demand timeline spanning at least 7 distinct days
    final timelineReady = distinctDaysCount >= 7;

    final isReady =
        catalogReady && inventoryReady && salesHistoryReady && timelineReady;

    final conditions = [
      ForecastReadinessCondition(
        title: 'Product catalog created',
        isMet: catalogReady,
        details: productsCount > 0
            ? '$productsCount active product${productsCount == 1 ? '' : 's'} tracked'
            : 'Add products to begin tracking demand',
      ),
      ForecastReadinessCondition(
        title: 'Inventory tracking started',
        isMet: inventoryReady,
        details: inventoryReady
            ? '$balancesCount stock record${balancesCount == 1 ? '' : 's'} across $locationsCount location${locationsCount == 1 ? '' : 's'}'
            : 'Stock balance records needed',
      ),
      ForecastReadinessCondition(
        title: 'More sales history needed',
        isMet: salesHistoryReady,
        details: salesHistoryReady
            ? '$demandObservationsCount demand events recorded'
            : 'More sales history needed ($demandObservationsCount/14 records)',
      ),
      ForecastReadinessCondition(
        title: 'More demand observations needed',
        isMet: timelineReady,
        details: timelineReady
            ? '$distinctDaysCount active demand days observed'
            : 'More demand observations needed ($distinctDaysCount/7 days observed)',
      ),
    ];

    return DemandForecastSummary(
      state: isReady ? ForecastUiState.ready : ForecastUiState.insufficientData,
      businessId: businessId,
      locationId: locationId,
      productsCount: productsCount,
      variantsCount: variantsCount,
      locationsCount: locationsCount,
      inventoryBalancesCount: balancesCount,
      ledgerRowsCount: ledgerCount,
      demandObservationsCount: demandObservationsCount,
      distinctDaysCount: distinctDaysCount,
      readinessConditions: conditions,
      isReady: isReady,
      forecastedSales: null,
      recommendedOrders: null,
      highRiskSkus: null,
      productsRequiringAttention: const [],
      selectedProduct: null,
      aiInsight: null,
    );
  }
}
