import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/business/current_business_service.dart';
import '../../inventory/data/category_repository.dart';
import '../../inventory/data/location_repository.dart';
import '../../inventory/data/product_repository.dart';
import '../../inventory/data/supplier_repository.dart';
import '../../sales/data/sales_repository.dart';
import '../../sales/domain/models/sale_return.dart';
import '../../settings/data/business_profile_repository.dart';
import '../../inventory/domain/models/product_inventory_summary.dart';
import 'package:threadstock/core/logging/app_logger.dart';
import 'package:threadstock/core/network/postgrest_filter_sanitizer.dart';
import 'package:threadstock/core/network/supabase_pagination.dart';

class DashboardData {
  final String? userName;
  final String? locationName;
  final String currencySymbol;
  final int todaySalesCents;
  final int totalStockCount;
  final int lowStockCount;
  final int? pendingTransfersCount;
  final String pendingTransfersDisplay;
  final int? transfersAwaitingDispatchCount;
  final int? transfersInTransitCount;
  final List<Map<String, dynamic>> recentActivities;
  final List<Map<String, dynamic>> salesTrend;
  final List<Map<String, dynamic>> topCategories;
  final Map<String, int> stockHealth;
  final Map<String, double> stockHealthRatios;
  final Map<String, String> stockHealthPercentages;
  final String? aiInsight;
  final String? timezone;
  final Duration timezoneOffset;
  final int totalProductsCount;
  final int supplierCount;
  final int completedSalesCount;
  final String? firstProductId;
  final String? firstProductName;
  final bool hasBusinessCompletedSale;
  final int grossSalesCents;
  final int grossChargedCents;
  final int netCollectedCents;
  final int returnsTotalCents;
  final int returnsTodayCount;
  final int aovCents;
  final int totalCustomersCount;
  final int openPurchaseOrdersCount;
  final int totalLocationsCount;
  final ReturnAccountingStatus accountingStatus;
  final bool hasAccountingAnomaly;
  final List<String> diagnosticWarnings;
  final String? dataLoadError;
  final bool isDataStale;

  const DashboardData({
    this.userName,
    this.locationName,
    this.currencySymbol = '₹',
    this.todaySalesCents = 0,
    this.grossSalesCents = 0,
    this.grossChargedCents = 0,
    this.netCollectedCents = 0,
    this.returnsTotalCents = 0,
    this.returnsTodayCount = 0,
    this.aovCents = 0,
    this.totalStockCount = 0,
    this.lowStockCount = 0,
    this.pendingTransfersCount,
    this.pendingTransfersDisplay = '—',
    this.transfersAwaitingDispatchCount,
    this.transfersInTransitCount,
    this.recentActivities = const [],
    this.salesTrend = const [],
    this.topCategories = const [],
    this.stockHealth = const {},
    this.stockHealthRatios = const {},
    this.stockHealthPercentages = const {},
    this.aiInsight,
    this.timezone,
    this.timezoneOffset = const Duration(hours: 5, minutes: 30),
    this.totalProductsCount = 0,
    this.supplierCount = 0,
    this.completedSalesCount = 0,
    this.firstProductId,
    this.firstProductName,
    this.hasBusinessCompletedSale = false,
    this.totalCustomersCount = 0,
    this.openPurchaseOrdersCount = 0,
    this.totalLocationsCount = 1,
    this.accountingStatus = ReturnAccountingStatus.verified,
    this.hasAccountingAnomaly = false,
    this.diagnosticWarnings = const [],
    this.dataLoadError,
    this.isDataStale = false,
  });

  String get resolvedPendingTransfers => pendingTransfersCount != null
      ? '$pendingTransfersCount'
      : pendingTransfersDisplay;

  String get transfersStatusSummary {
    final dispatch = transfersAwaitingDispatchCount ?? 0;
    final transit = transfersInTransitCount ?? 0;
    if (dispatch == 0 && transit == 0) {
      return 'No active transfers pending';
    }
    if (dispatch > 0 && transit > 0) {
      return '$dispatch awaiting dispatch • $transit in transit';
    }
    if (dispatch > 0) {
      return '$dispatch awaiting dispatch';
    }
    return '$transit in transit';
  }

  bool get hasSalesData =>
      salesTrend.any((p) => (p['amountCents'] as num? ?? 0) > 0) ||
      todaySalesCents > 0 ||
      completedSalesCount > 0;

  bool get hasActivity => recentActivities.isNotEmpty;
  bool get hasCategories => topCategories.isNotEmpty;
  bool get hasInventory =>
      totalStockCount > 0 || stockHealth.values.any((v) => v > 0);

  bool get hasProducts => totalProductsCount > 0;
  bool get hasStock => totalStockCount > 0;
  bool get hasSuppliers => supplierCount > 0;
  bool get hasCompletedSale =>
      hasBusinessCompletedSale ||
      hasSalesData ||
      recentActivities.any((a) => a['type'] == 'sale');

  /// Derived fresh-workspace mode:
  /// True if and only if the business has never completed a sale in its lifetime.
  /// Established businesses with 0 sales in the selected period or location
  /// are NOT fresh workspaces; they show normal operational views with truthful zero metrics.
  bool get isFreshWorkspace => !hasCompletedSale;
}

class DashboardRepository {
  final SupabaseClient? client;
  final LocationRepository _locationRepository;
  String chartRange = '7D';
  String? locationId;
  DateTime? nowOverride;

  DashboardRepository({
    this.client,
    LocationRepository? locationRepository,
    ProductRepository? productRepository,
  }) : _locationRepository =
           locationRepository ?? LocationRepository(client: client);

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  Future<DashboardData> fetchDashboardData({String? businessId}) async {
    final effectiveNow = nowOverride;
    final resolvedBusinessId =
        businessId ??
        CurrentBusinessService.instance.currentBusinessId ??
        await CurrentBusinessService.instance.resolveCurrentBusinessId();

    final activeLocId =
        locationId ?? CurrentBusinessService.instance.currentLocationId;
    final isAllLocations =
        activeLocId == null ||
        activeLocId.isEmpty ||
        activeLocId == 'all' ||
        activeLocId == 'All Locations' ||
        activeLocId == 'none';
    final resolvedLocationId = isAllLocations ? null : activeLocId;

    final currencyCode =
        CurrentBusinessService.instance.currentBusiness?.currencyCode ?? 'INR';
    final currencySymbol = _resolveCurrencySymbol(currencyCode);

    // 1. User Name
    final userName = await _resolveUserName();

    // 2. Primary Location Name & Locations Map
    String? locationName;
    final Map<String, String> locationNameMap = {};
    int totalLocationsCount = 1;
    try {
      final locations = await _locationRepository.getLocations(
        businessId: resolvedBusinessId,
      );
      totalLocationsCount = locations.length;
      for (final loc in locations) {
        locationNameMap[loc.id] = loc.name;
      }
      if (isAllLocations) {
        locationName = 'All Locations';
      } else if (resolvedLocationId != null &&
          locationNameMap.containsKey(resolvedLocationId)) {
        locationName = locationNameMap[resolvedLocationId];
      } else if (locations.isNotEmpty) {
        locationName = locations.first.name;
      } else {
        locationName = 'All Locations';
      }
    } catch (_) {
      if (isAllLocations) {
        locationName = 'All Locations';
      }
    }

    // 3. Timezone Resolution
    final tzInfo = await _resolveBusinessTimezone(
      businessId: resolvedBusinessId ?? '',
      locationId: resolvedLocationId,
    );
    final businessOffset = tzInfo.offset;
    final nowUtc = (effectiveNow ?? DateTime.now()).toUtc();
    final nowBusiness = nowUtc.add(businessOffset);

    int totalStock = 0;
    int lowStock = 0;
    final Map<String, int> stockHealth = {
      'inStock': 0,
      'lowStock': 0,
      'outOfStock': 0,
    };
    final Map<String, double> stockHealthRatios = {};
    final Map<String, String> stockHealthPercentages = {};
    final List<Map<String, dynamic>> topCategories = [];

    int todaySalesCents = 0;
    int grossSalesCents = 0;
    int grossChargedCents = 0;
    int netCollectedCents = 0;
    int returnsTotalCents = 0;
    int returnsTodayCount = 0;
    int aovCents = 0;
    int totalCustomersCount = 0;
    int openPurchaseOrdersCount = 0;
    int? pendingTransfersCount;
    String pendingTransfersDisplay = '—';
    int? transfersAwaitingDispatchCount;
    int? transfersInTransitCount;
    int totalProductsCount = 0;
    int supplierCount = 0;
    int completedSalesCount = 0;
    bool hasBusinessCompletedSale = false;
    String? firstProductId;
    String? firstProductName;
    ReturnAccountingStatus accountingStatus = ReturnAccountingStatus.verified;
    bool hasAccountingAnomaly = false;
    final List<String> diagnosticWarnings = [];
    final List<Map<String, dynamic>> salesTrend = [];
    final List<Map<String, dynamic>> recentActivities = [];

    final sb = _resolvedClient;
    final isAuthenticated = sb != null && sb.auth.currentUser != null;

    if (isAuthenticated) {
      if (resolvedBusinessId == null ||
          resolvedBusinessId.isEmpty ||
          resolvedBusinessId == 'null') {
        throw StateError(
          'Business identity is missing or malformed in authenticated session',
        );
      }
    }

    final isOnline = isAuthenticated &&
        !resolvedBusinessId!.startsWith('biz_') &&
        !resolvedBusinessId.startsWith('biz-');

    if (isOnline) {
      // -----------------------------------------------------------------------
      // A. INVENTORY / TOTAL STOCK / LOW STOCK
      // -----------------------------------------------------------------------
      final Map<String, String> variantProductNameMap = {};
      List<dynamic> activeProductRows = const [];
      try {
        // Query active products for this business (paged to avoid PostgREST max-rows cap)
        final productRows = await SupabasePagination.fetchAllPaged(
          (from, to) => sb
              .from('products')
              .select(
                'id, name, category_id, status, track_stock_levels, low_stock_threshold',
              )
              .eq('business_id', resolvedBusinessId)
              .eq('status', 'active')
              .order('id')
              .range(from, to),
          tag: 'DashboardRepository',
          entity: 'products',
        );
        activeProductRows = productRows;

        totalProductsCount = activeProductRows.length;
        if (totalProductsCount > 0) {
          final first = productRows.first;
          firstProductId = first['id'] as String?;
          firstProductName = first['name'] as String?;
        }

        final Map<
          String,
          ({bool trackStockLevels, int? lowStockThreshold, String name})
        >
        productMetaMap = {};
        final List<String> trackedProductIds = [];

        for (final pMap in productRows) {
          final pId = pMap['id'] as String;
          final pName = pMap['name'] as String? ?? 'Product';
          final track = pMap['track_stock_levels'] == true;
          final threshold = (pMap['low_stock_threshold'] as num?)?.toInt();
          productMetaMap[pId] = (
            trackStockLevels: track,
            lowStockThreshold: threshold,
            name: pName,
          );
          if (track) {
            trackedProductIds.add(pId);
          }
        }

        // Query active variants for tracked active products (chunked + paged to avoid URI/max-rows limits)
        final List<Map<String, dynamic>> activeTrackedVariants = [];
        if (trackedProductIds.isNotEmpty) {
          const chunkSize = 50;
          for (var i = 0; i < trackedProductIds.length; i += chunkSize) {
            final chunk = trackedProductIds.sublist(
              i,
              i + chunkSize > trackedProductIds.length
                  ? trackedProductIds.length
                  : i + chunkSize,
            );
            final variantRows = await SupabasePagination.fetchAllPaged(
              (from, to) => sb
                  .from('product_variants')
                  .select('id, product_id, sku, status, low_stock_threshold')
                  .inFilter('product_id', chunk)
                  .eq('status', 'active')
                  .order('id')
                  .range(from, to),
              tag: 'DashboardRepository',
              entity: 'product_variants',
            );

            for (final vMap in variantRows) {
              activeTrackedVariants.add(vMap);
              final vId = vMap['id'] as String;
              final pId = vMap['product_id'] as String;
              final pMeta = productMetaMap[pId];
              if (pMeta != null) {
                variantProductNameMap[vId] = pMeta.name;
              }
            }
          }
        }

        // Query inventory balances for this business with deterministic range pagination
        final balanceRows = await SupabasePagination.fetchAllPaged(
          (from, to) {
            var balanceQuery = sb
                .from('inventory_balances')
                .select('id, variant_id, location_id, available_qty')
                .eq('business_id', resolvedBusinessId);

            if (resolvedLocationId != null) {
              balanceQuery = balanceQuery.eq('location_id', resolvedLocationId);
            }

            return balanceQuery.order('id').range(from, to);
          },
          tag: 'DashboardRepository',
          entity: 'inventory_balances',
        );

        // Group balances by variant_id
        final Map<String, int> availableByVariant = {};
        for (final bMap in balanceRows) {
          final vId = bMap['variant_id'] as String?;
          final qty = (bMap['available_qty'] as num?)?.toInt() ?? 0;
          if (vId != null) {
            availableByVariant[vId] = (availableByVariant[vId] ?? 0) + qty;
          }
        }

        int inStockCount = 0;
        int lowStockCount = 0;
        int outOfStockCount = 0;

        // Total Stock must use SUM(inventory_balances.available_qty)
        totalStock = balanceRows.fold<int>(
          0,
          (sum, b) => sum + ((b['available_qty'] as num?)?.toInt() ?? 0),
        );

        for (final variant in activeTrackedVariants) {
          final vId = variant['id'] as String;
          final pId = variant['product_id'] as String;
          final pMeta = productMetaMap[pId];
          final availableQty = availableByVariant[vId] ?? 0;
          final vThreshold =
              (variant['low_stock_threshold'] as num?)?.toInt();
          final pThreshold = pMeta?.lowStockThreshold;

          final status = ProductInventorySummary.resolveStockStatus(
            availableQty: availableQty,
            variantThreshold: vThreshold,
            productThreshold: pThreshold,
            trackStockLevels: pMeta?.trackStockLevels ?? true,
          );

          switch (status) {
            case StockStatus.inStock:
              inStockCount++;
              break;
            case StockStatus.lowStock:
              lowStockCount++;
              break;
            case StockStatus.outOfStock:
              outOfStockCount++;
              break;
            case StockStatus.trackingDisabled:
              break;
          }
        }

        lowStock = lowStockCount;
        stockHealth['inStock'] = inStockCount;
        stockHealth['lowStock'] = lowStockCount;
        stockHealth['outOfStock'] = outOfStockCount;

        final totalVariants = inStockCount + lowStockCount + outOfStockCount;
        if (totalVariants > 0) {
          final inRatio = inStockCount / totalVariants;
          final lowRatio = lowStockCount / totalVariants;
          final outRatio = outOfStockCount / totalVariants;
          stockHealthRatios['inStock'] = inRatio;
          stockHealthRatios['lowStock'] = lowRatio;
          stockHealthRatios['outOfStock'] = outRatio;
          stockHealthPercentages['inStock'] = '${(inRatio * 100).round()}%';
          stockHealthPercentages['lowStock'] = '${(lowRatio * 100).round()}%';
          stockHealthPercentages['outOfStock'] = '${(outRatio * 100).round()}%';
        }
      } catch (e) {
        AppLogger.warn('DashboardRepository', 'Error fetching inventory: $e');
      }

      // -----------------------------------------------------------------------
      // B. CATEGORIES — SALES PERFORMANCE (LAST 30 DAYS)
      // -----------------------------------------------------------------------
      try {
        final categories = await sb
            .from('categories')
            .select('id, name')
            .eq('business_id', resolvedBusinessId)
            .order('name')
            .limit(500);

        if (categories.isNotEmpty) {
          final thirtyDaysAgo = nowBusiness.subtract(const Duration(days: 30));
          final thirtyDaysAgoIso = thirtyDaysAgo.toUtc().toIso8601String();

          final catNetSalesMinor = <String, int>{};
          for (final cat in categories) {
            catNetSalesMinor[cat['id'] as String] = 0;
          }

          final productCategoryMap = <String, String>{};
          for (final p in activeProductRows) {
            final pMap = p as Map<String, dynamic>;
            final pId = pMap['id'] as String?;
            final cId = pMap['category_id'] as String?;
            if (pId != null && cId != null) {
              productCategoryMap[pId] = cId;
            }
          }

          final catSalesRows = await SupabasePagination.fetchAllPaged(
            (from, to) {
              var catSalesQuery = sb
                  .from('sales')
                  .select(
                    'id, status, created_at, location_id, '
                    'sale_items(id, product_id, quantity, unit_price_minor, line_total_minor, tax_minor)',
                  )
                  .eq('business_id', resolvedBusinessId)
                  .gte('created_at', thirtyDaysAgoIso)
                  .inFilter('status', [
                    'completed',
                    'partially_refunded',
                    'refunded',
                  ]);

              if (resolvedLocationId != null &&
                  resolvedLocationId.isNotEmpty &&
                  resolvedLocationId != 'all') {
                catSalesQuery = catSalesQuery.eq('location_id', resolvedLocationId);
              }

              return catSalesQuery.order('id').range(from, to);
            },
            tag: 'DashboardRepository',
            entity: 'sales_30d_categories',
          );

          List<dynamic> returnsList30d = const [];
          try {
            final ret = await SalesRepository.instance.getSaleReturns(
              businessId: resolvedBusinessId,
              locationId: resolvedLocationId,
            );
            returnsList30d = ret
                .where((r) => r.createdAt.isAfter(thirtyDaysAgo.toUtc()))
                .toList();
          } catch (e) {
            AppLogger.warn('DashboardRepository', 'Error fetching returns for categories: $e');
          }

          topCategories.addAll(
            calculateCategorySalesShares(
              categories: (categories as List).cast<Map<String, dynamic>>(),
              productCategoryMap: productCategoryMap,
              sales: catSalesRows,
              returns: returnsList30d,
            ),
          );
        }
      } catch (e) {
        AppLogger.warn('DashboardRepository', 'Error calculating categories: $e');
      }

      // Query suppliers for this business (paged to avoid PostgREST max-rows truncation)
      try {
        final supplierRows = await SupabasePagination.fetchAllPaged(
          (from, to) => sb
              .from('suppliers')
              .select('id')
              .eq('business_id', resolvedBusinessId)
              .order('id')
              .range(from, to),
          tag: 'DashboardRepository',
          entity: 'suppliers',
        );
        supplierCount = supplierRows.length;
      } catch (e) {
        AppLogger.warn('DashboardRepository', 'Error fetching suppliers: $e');
      }

      // -----------------------------------------------------------------------
      // C. SALES / TODAY'S SALES / SALES TREND (CANONICAL REPORTING)
      // -----------------------------------------------------------------------
      final int dayCount = chartRange == '90D'
          ? 90
          : (chartRange == '30D' ? 30 : 7);

      final salesOverview = await SalesRepository.instance
          .getSalesOverviewMetrics(
            businessId: resolvedBusinessId,
            locationId: resolvedLocationId,
            chartDays: dayCount,
            nowOverride: effectiveNow,
          );

      todaySalesCents = salesOverview.netSalesMinor;
      grossSalesCents = salesOverview.grossSalesMinor;
      grossChargedCents = salesOverview.grossChargedMinor;
      netCollectedCents = salesOverview.netCollectedMinor;
      returnsTotalCents = salesOverview.refundTotalMinor > 0
          ? salesOverview.refundTotalMinor
          : salesOverview.returnsSubtotalMinor;
      returnsTodayCount = salesOverview.returnsTodayCount;
      aovCents = salesOverview.aovMinor;
      completedSalesCount = salesOverview.ordersCount;
      salesTrend.addAll(salesOverview.dailyTrend.map((p) => p.toMap()));
      hasBusinessCompletedSale = completedSalesCount > 0;
      accountingStatus = salesOverview.accountingStatus;
      hasAccountingAnomaly = salesOverview.hasAccountingAnomaly;
      diagnosticWarnings.addAll(salesOverview.diagnosticWarnings);
      // Authoritative lifetime business completed sale check across all locations
      try {
        final anySale = await sb
            .from('sales')
            .select('id')
            .eq('business_id', resolvedBusinessId)
            .eq('status', 'completed')
            .limit(1);
        hasBusinessCompletedSale = (anySale as List).isNotEmpty;
      } catch (e) {
        AppLogger.warn('DashboardRepository', 'Error checking lifetime completed sale: $e');
      }

      // Fetch last 10 completed sales & returns for chronological Recent Activity
      final List<Map<String, dynamic>> completedSales = [];
      final List<Map<String, dynamic>> completedReturns = [];
      try {
        var salesQuery = sb
            .from('sales')
            .select(
              'id, sale_number, total_minor, currency_code, status, completed_at, created_at, created_by, location_id',
            )
            .eq('business_id', resolvedBusinessId)
            .eq('status', 'completed');

        if (resolvedLocationId != null) {
          salesQuery = salesQuery.eq('location_id', resolvedLocationId);
        }

        final salesRows = await salesQuery
            .order('created_at', ascending: false)
            .limit(10);
        completedSales.addAll(
          (salesRows as List).map((r) => Map<String, dynamic>.from(r as Map)),
        );
      } catch (e) {
        AppLogger.warn('DashboardRepository', 'Error fetching sales for activity: $e');
      }

      try {
        final returnsList = await SalesRepository.instance.getSaleReturns(
          businessId: resolvedBusinessId,
          locationId: resolvedLocationId,
          limit: 10,
        );
        for (final r in returnsList) {
          completedReturns.add({
            'id': r.id,
            'sale_id': r.saleId,
            'return_number': r.number,
            'refund_total_minor': r.totalMinor,
            'status': r.status,
            'created_at': r.createdAt.toIso8601String(),
            'location_id': resolvedLocationId,
            'sales': {'sale_number': r.saleNumber},
          });
        }
      } catch (e) {
        AppLogger.warn('DashboardRepository', 'Error fetching returns for activity: $e');
      }

      // -----------------------------------------------------------------------
      // D. RECENT ACTIVITY
      // -----------------------------------------------------------------------
      final List<Map<String, dynamic>> rawActivities = [];

      // 1. Completed sales activity
      for (final sale in completedSales.take(10)) {
        final rawTime = sale['completed_at'] ?? sale['created_at'];
        if (rawTime != null) {
          final saleUtc = DateTime.tryParse(rawTime.toString())?.toUtc();
          if (saleUtc != null) {
            final saleNumber = sale['sale_number'] as String? ?? 'Sale';
            final totalMinor = (sale['total_minor'] as num?)?.toInt() ?? 0;
            final curr = _resolveCurrencySymbol(
              sale['currency_code'] as String? ?? 'INR',
            );
            final formattedTotal =
                '$curr${(totalMinor / 100).toStringAsFixed(0)}';
            final locId = sale['location_id'] as String?;
            final locName =
                (locId != null ? locationNameMap[locId] : null) ??
                locationName ??
                'Stock location';
            final actor = userName ?? 'Owner';

            rawActivities.add({
              'id': 'sale_${sale['id']}',
              'type': 'sale',
              'title': 'Sale completed',
              'subtitle': '$saleNumber • $formattedTotal',
              'detail': '$actor • $locName',
              'time': _formatRelativeTime(
                saleUtc.add(businessOffset),
                nowBusiness,
              ),
              'timestamp': saleUtc,
              'icon': Icons.verified_outlined,
              'iconColor': const Color(0xFF059669),
              'iconBg': const Color(0xFFD1FAE5),
            });
          }
        }
      }

      // 1b. Completed returns activity
      for (final ret in completedReturns) {
        final rawTime = ret['created_at'];
        if (rawTime != null) {
          final retUtc = DateTime.tryParse(rawTime.toString())?.toUtc();
          if (retUtc != null) {
            final retNumber = ret['return_number'] as String? ?? 'Return';
            final refundMinor =
                (ret['refund_total_minor'] as num?)?.toInt() ?? 0;
            final formattedRefund =
                '-₹${(refundMinor / 100).toStringAsFixed(0)}';
            final parentSale = ret['sales'] is Map ? ret['sales'] as Map : null;
            final parentSaleNumber =
                parentSale?['sale_number']?.toString() ?? 'Sale';
            final locId = ret['location_id'] as String?;
            final locName =
                (locId != null ? locationNameMap[locId] : null) ??
                locationName ??
                'Stock location';

            rawActivities.add({
              'id': 'return_${ret['id']}',
              'type': 'return',
              'title': 'Return completed',
              'subtitle': '$retNumber • -$formattedRefund',
              'detail': 'Original sale $parentSaleNumber • $locName',
              'time': _formatRelativeTime(
                retUtc.add(businessOffset),
                nowBusiness,
              ),
              'timestamp': retUtc,
              'icon': Icons.replay_rounded,
              'iconColor': const Color(0xFFDC2626),
              'iconBg': const Color(0xFFFEE2E2),
            });
          }
        }
      }

      // 2. Inventory ledger operational activity (excluding sales)
      try {
        var ledgerQuery = sb
            .from('inventory_ledger')
            .select(
              'id, event_type, available_delta, committed_delta, damaged_delta, occurred_at, created_at, variant_id, location_id, actor_id',
            )
            .eq('business_id', resolvedBusinessId)
            .neq('event_type', 'sale');

        if (resolvedLocationId != null) {
          ledgerQuery = ledgerQuery.eq('location_id', resolvedLocationId);
        }

        final ledgerRows = await ledgerQuery
            .order('occurred_at', ascending: false)
            .limit(15);

        for (final row in (ledgerRows as List)) {
          final lMap = row as Map<String, dynamic>;
          final eventType = lMap['event_type'] as String? ?? '';
          final rawTime = lMap['occurred_at'] ?? lMap['created_at'];
          final lUtc = rawTime != null
              ? DateTime.tryParse(rawTime.toString())?.toUtc()
              : null;
          if (lUtc == null) continue;

          final vId = lMap['variant_id'] as String?;
          final prodName =
              (vId != null ? variantProductNameMap[vId] : null) ?? 'Product';
          final locId = lMap['location_id'] as String?;
          final locName =
              (locId != null ? locationNameMap[locId] : null) ??
              locationName ??
              'Stock location';
          final availDelta = (lMap['available_delta'] as num?)?.toInt() ?? 0;
          final damagedDelta = (lMap['damaged_delta'] as num?)?.toInt() ?? 0;
          final actor = userName ?? 'Staff';

          String title;
          String subtitle;
          IconData icon;
          Color iconColor;
          Color iconBg;

          switch (eventType) {
            case 'adjustment':
              title = 'Stock adjusted';
              subtitle =
                  '$prodName (${availDelta >= 0 ? '+$availDelta' : '$availDelta'} units)';
              icon = Icons.tune_rounded;
              iconColor = const Color(0xFF2563EB);
              iconBg = const Color(0xFFDBEAFE);
              break;
            case 'damage':
              title = 'Damaged stock recorded';
              subtitle = '$prodName (-${damagedDelta.abs()} units)';
              icon = Icons.warning_amber_rounded;
              iconColor = const Color(0xFFDC2626);
              iconBg = const Color(0xFFFEE2E2);
              break;
            case 'count_reconciliation':
            case 'reconciliation':
              title = 'Stock count reconciled';
              subtitle = prodName;
              icon = Icons.fact_check_outlined;
              iconColor = const Color(0xFF059669);
              iconBg = const Color(0xFFD1FAE5);
              break;
            case 'receiving':
            case 'restock':
              title = 'Stock received';
              subtitle = '$prodName (+$availDelta units)';
              icon = Icons.inventory_2_outlined;
              iconColor = const Color(0xFFD97706);
              iconBg = const Color(0xFFFEF3C7);
              break;
            default:
              title = 'Inventory updated';
              subtitle = prodName;
              icon = Icons.history_rounded;
              iconColor = const Color(0xFF64748B);
              iconBg = const Color(0xFFF1F5F9);
          }

          rawActivities.add({
            'id': 'ledger_${lMap['id']}',
            'type': eventType,
            'title': title,
            'subtitle': subtitle,
            'detail': '$actor • $locName',
            'time': _formatRelativeTime(lUtc.add(businessOffset), nowBusiness),
            'timestamp': lUtc,
            'icon': icon,
            'iconColor': iconColor,
            'iconBg': iconBg,
          });
        }
      } catch (e) {
        AppLogger.warn('DashboardRepository', 'Error fetching ledger activity: $e');
      }

      // 3. Customer created activity & total count (paged to avoid PostgREST truncation)
      try {
        final custRows = await SupabasePagination.fetchAllPaged(
          (from, to) => sb
              .from('customers')
              .select('id, name, created_at')
              .eq('business_id', resolvedBusinessId)
              .order('created_at', ascending: false)
              .order('id')
              .range(from, to),
          tag: 'DashboardRepository',
          entity: 'customers',
        );
        totalCustomersCount = custRows.length;

        for (final cMap in custRows.take(5)) {
          final cName = cMap['name'] as String? ?? 'Customer';
          final rawTime = cMap['created_at'];
          final cUtc = rawTime != null
              ? DateTime.tryParse(rawTime.toString())?.toUtc()
              : null;
          if (cUtc == null) continue;

          rawActivities.add({
            'id': 'cust_${cMap['id']}',
            'type': 'customer',
            'title': 'Customer added',
            'subtitle': cName,
            'detail': userName ?? 'Staff',
            'time': _formatRelativeTime(cUtc.add(businessOffset), nowBusiness),
            'timestamp': cUtc,
            'icon': Icons.person_add_outlined,
            'iconColor': const Color(0xFF6366F1),
            'iconBg': const Color(0xFFEEF2FF),
          });
        }
      } catch (error, stackTrace) {
        AppLogger.swallowed('DashboardRepository', 'Handled exception in Color', error, stackTrace);
      }

      // 4. Product created / published activity
      try {
        final prodRows = await sb
            .from('products')
            .select('id, name, created_at, published_at, status')
            .eq('business_id', resolvedBusinessId)
            .eq('status', 'active')
            .order('created_at', ascending: false)
            .limit(5);

        for (final p in (prodRows as List)) {
          final pMap = p as Map<String, dynamic>;
          final pName = pMap['name'] as String? ?? 'Product';
          final rawTime = pMap['published_at'] ?? pMap['created_at'];
          final pUtc = rawTime != null
              ? DateTime.tryParse(rawTime.toString())?.toUtc()
              : null;
          if (pUtc == null) continue;

          rawActivities.add({
            'id': 'prod_${pMap['id']}',
            'type': 'product',
            'title': 'Product published',
            'subtitle': pName,
            'detail': userName ?? 'Owner',
            'time': _formatRelativeTime(pUtc.add(businessOffset), nowBusiness),
            'timestamp': pUtc,
            'icon': Icons.sell_outlined,
            'iconColor': const Color(0xFF0284C7),
            'iconBg': const Color(0xFFE0F2FE),
          });
        }
      } catch (error, stackTrace) {
        AppLogger.swallowed('DashboardRepository', 'Handled exception in Color', error, stackTrace);
      }

      // 5. Open purchase orders count (paged)
      try {
        final poRows = await SupabasePagination.fetchAllPaged(
          (from, to) {
            var poQuery = sb
                .from('purchase_orders')
                .select('id, destination_location_id, status')
                .eq('business_id', resolvedBusinessId)
                .inFilter('status', ['ordered', 'partially_received']);
            if (resolvedLocationId != null) {
              poQuery = poQuery.eq(
                'destination_location_id',
                resolvedLocationId,
              );
            }
            return poQuery.order('id').range(from, to);
          },
          tag: 'DashboardRepository',
          entity: 'purchase_orders',
        );
        openPurchaseOrdersCount = poRows.length;
      } catch (e) {
        AppLogger.warn('DashboardRepository', 'Error fetching open purchase orders: $e');
      }

      // 6. Pending stock transfers (canonical statuses: draft/pending = awaiting dispatch, in_transit = awaiting receipt)
      int awaitingDispatch = 0;
      int inTransit = 0;
      try {
        final transferRows = await SupabasePagination.fetchAllPaged(
          (from, to) {
            var transferQuery = sb
                .from('stock_transfers')
                .select('id, source_location_id, destination_location_id, status')
                .eq('business_id', resolvedBusinessId)
                .inFilter('status', ['draft', 'pending', 'in_transit']);

            if (resolvedLocationId != null) {
              final quotedLocationId = PostgrestFilterSanitizer.quoteValue(
                resolvedLocationId,
              );
              transferQuery = transferQuery.or(
                'source_location_id.eq.$quotedLocationId,destination_location_id.eq.$quotedLocationId',
              );
            }
            return transferQuery.order('id').range(from, to);
          },
          tag: 'DashboardRepository',
          entity: 'stock_transfers',
        );

        for (final tMap in transferRows) {
          final status = (tMap['status'] as String? ?? '').toLowerCase();
          final srcId = tMap['source_location_id'] as String?;
          final destId = tMap['destination_location_id'] as String?;

          final isDispatchStatus = status == 'draft' || status == 'pending';
          final isInTransitStatus = status == 'in_transit';

          if (resolvedLocationId != null) {
            if (srcId == resolvedLocationId && isDispatchStatus) {
              awaitingDispatch++;
            }
            if (destId == resolvedLocationId && isInTransitStatus) {
              inTransit++;
            }
          } else {
            if (isDispatchStatus) awaitingDispatch++;
            if (isInTransitStatus) inTransit++;
          }
        }

        final totalPending = awaitingDispatch + inTransit;
        pendingTransfersCount = totalPending;
        pendingTransfersDisplay = '$totalPending';
        transfersAwaitingDispatchCount = awaitingDispatch;
        transfersInTransitCount = inTransit;
      } catch (e) {
        AppLogger.warn('DashboardRepository', 'Error fetching pending transfers: $e');
      }

      // Sort all combined activities newest first
      rawActivities.sort((a, b) {
        final dtA =
            a['timestamp'] as DateTime? ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final dtB =
            b['timestamp'] as DateTime? ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return dtB.compareTo(dtA);
      });

      recentActivities.addAll(rawActivities.take(8));
    } else {
      // -----------------------------------------------------------------------
      // IN-MEMORY / TEST FALLBACK
      // -----------------------------------------------------------------------
      // Fallback inventory calculation
      final fallbackProds = ProductRepository.localFallbackProducts.values
          .where((p) => p.businessId == resolvedBusinessId)
          .toList();

      int inStock = 0;
      int outOfStock = 0;

      for (final p in fallbackProds) {
        if (!p.trackStockLevels) continue;

        final variants = ProductRepository.localFallbackVariants[p.id] ?? [];

        if (variants.isNotEmpty) {
          for (final v in variants) {
            int vQty = 0;
            if (ProductRepository.localFallbackInventory.containsKey(v.id)) {
              vQty += ProductRepository.localFallbackInventory[v.id] ?? 0;
            }
            for (final entry
                in ProductRepository.localFallbackInventory.entries) {
              if (resolvedLocationId != null && resolvedLocationId != 'all') {
                if (entry.key == '${v.id}_$resolvedLocationId') {
                  vQty += entry.value;
                }
              } else {
                if (entry.key.startsWith('${v.id}_')) {
                  vQty += entry.value;
                }
              }
            }

            totalStock += vQty;

            final status = ProductInventorySummary.resolveStockStatus(
              availableQty: vQty,
              variantThreshold: v.lowStockThreshold,
              productThreshold: p.lowStockThreshold,
              trackStockLevels: p.trackStockLevels,
            );

            switch (status) {
              case StockStatus.inStock:
                inStock++;
                break;
              case StockStatus.lowStock:
                lowStock++;
                break;
              case StockStatus.outOfStock:
                outOfStock++;
                break;
              case StockStatus.trackingDisabled:
                break;
            }
          }
        } else {
          int pQty = 0;
          if (ProductRepository.localFallbackInventory.containsKey(p.id)) {
            pQty += ProductRepository.localFallbackInventory[p.id] ?? 0;
          }
          for (final entry
              in ProductRepository.localFallbackInventory.entries) {
            if (resolvedLocationId != null && resolvedLocationId != 'all') {
              if (entry.key == '${p.id}_$resolvedLocationId') {
                pQty += entry.value;
              }
            } else {
              if (entry.key.startsWith('${p.id}_')) {
                pQty += entry.value;
              }
            }
          }

          totalStock += pQty;

          final status = ProductInventorySummary.resolveStockStatus(
            availableQty: pQty,
            productThreshold: p.lowStockThreshold,
            trackStockLevels: p.trackStockLevels,
          );

          switch (status) {
            case StockStatus.inStock:
              inStock++;
              break;
            case StockStatus.lowStock:
              lowStock++;
              break;
            case StockStatus.outOfStock:
              outOfStock++;
              break;
            case StockStatus.trackingDisabled:
              break;
          }
        }
      }

      stockHealth['inStock'] = inStock;
      stockHealth['lowStock'] = lowStock;
      stockHealth['outOfStock'] = outOfStock;

      final totalTracked = inStock + lowStock + outOfStock;
      if (totalTracked > 0) {
        final inRatio = inStock / totalTracked;
        final lowRatio = lowStock / totalTracked;
        final outRatio = outOfStock / totalTracked;
        stockHealthRatios['inStock'] = inRatio;
        stockHealthRatios['lowStock'] = lowRatio;
        stockHealthRatios['outOfStock'] = outRatio;
        stockHealthPercentages['inStock'] = '${(inRatio * 100).round()}%';
        stockHealthPercentages['lowStock'] = '${(lowRatio * 100).round()}%';
        stockHealthPercentages['outOfStock'] = '${(outRatio * 100).round()}%';
      }

      final int dayCount = chartRange == '90D'
          ? 90
          : (chartRange == '30D' ? 30 : 7);

      final salesOverview = await SalesRepository.instance
          .getSalesOverviewMetrics(
            businessId: resolvedBusinessId ?? '',
            locationId: resolvedLocationId,
            chartDays: dayCount,
            nowOverride: effectiveNow,
          );

      todaySalesCents = salesOverview.netSalesMinor;
      grossSalesCents = salesOverview.grossSalesMinor;
      grossChargedCents = salesOverview.grossChargedMinor;
      netCollectedCents = salesOverview.netCollectedMinor;
      returnsTotalCents = salesOverview.refundTotalMinor > 0
          ? salesOverview.refundTotalMinor
          : salesOverview.returnsSubtotalMinor;
      returnsTodayCount = salesOverview.returnsTodayCount;
      aovCents = salesOverview.aovMinor;
      completedSalesCount = salesOverview.ordersCount;
      salesTrend.addAll(salesOverview.dailyTrend.map((p) => p.toMap()));

      final localSales = SalesRepository.getLocalSalesForBusiness(
        resolvedBusinessId,
      ).where((s) => s.status == 'completed').toList();
      hasBusinessCompletedSale = localSales.isNotEmpty;

      final localReturns = await SalesRepository.instance.getSaleReturns(
        businessId: resolvedBusinessId ?? '',
      );

      // Recent activities from local sales
      for (final sale in localSales.take(5)) {
        final curr = _resolveCurrencySymbol(sale.currencyCode);
        final saleTime = (sale.completedAt ?? sale.createdAt ?? DateTime.now())
            .toUtc();
        recentActivities.add({
          'id': 'sale_${sale.id}',
          'type': 'sale',
          'title': 'Sale completed',
          'subtitle':
              '${sale.saleNumber} • $curr${(sale.totalMinor / 100).toStringAsFixed(0)}',
          'detail':
              '${userName ?? 'Azhar'} • ${locationName ?? 'Stock location'}',
          'time': _formatRelativeTime(
            saleTime.add(businessOffset),
            nowBusiness,
          ),
          'timestamp': saleTime,
          'icon': Icons.verified_outlined,
          'iconColor': const Color(0xFF059669),
          'iconBg': const Color(0xFFD1FAE5),
        });
      }

      // Recent activities from local returns
      for (final ret in localReturns.take(5)) {
        final retTime = ret.createdAt.toUtc();
        recentActivities.add({
          'id': 'return_${ret.id}',
          'type': 'return',
          'title': 'Return completed',
          'subtitle':
              '${ret.number} • -₹${(ret.totalMinor / 100).toStringAsFixed(0)}',
          'detail':
              'Original sale ${ret.saleNumber} • ${locationName ?? 'Stock location'}',
          'time': _formatRelativeTime(retTime.add(businessOffset), nowBusiness),
          'timestamp': retTime,
          'icon': Icons.replay_rounded,
          'iconColor': const Color(0xFFDC2626),
          'iconBg': const Color(0xFFFEE2E2),
        });
      }

      final fallbackCats = await CategoryRepository().getCategories(
        businessId: resolvedBusinessId,
      );

      totalProductsCount = fallbackProds.length;
      if (totalProductsCount > 0) {
        firstProductId = fallbackProds.first.id;
        firstProductName = fallbackProds.first.name;
      }
      try {
        final fallbackSuppliers = await SupplierRepository().getSuppliers(
          businessId: resolvedBusinessId,
        );
        supplierCount = fallbackSuppliers.length;
      } catch (error, stackTrace) {
        AppLogger.swallowed('DashboardRepository', 'Handled exception in SupplierRepository', error, stackTrace);
      }

      if (fallbackCats.isNotEmpty) {
        final catNetSalesMinor = <String, int>{};
        for (final cat in fallbackCats) {
          catNetSalesMinor[cat.id] = 0;
        }

        final productCatMap = <String, String>{};
        for (final p in fallbackProds) {
          if (p.categoryId != null) {
            productCatMap[p.id] = p.categoryId!;
          }
        }

        final thirtyDaysAgo = nowBusiness.subtract(const Duration(days: 30));

        for (final sale in localSales) {
          final sTime =
              (sale.completedAt ?? sale.createdAt ?? DateTime.now()).toUtc();
          if (sTime.isAfter(thirtyDaysAgo.toUtc())) {
            for (final it in sale.items) {
              final catId =
                  it.productId != null ? productCatMap[it.productId] : null;
              if (catId != null && catNetSalesMinor.containsKey(catId)) {
                final lineMerch = it.taxableAmountMinor > 0
                    ? it.taxableAmountMinor
                    : (it.lineTotalMinor - it.taxMinor);
                catNetSalesMinor[catId] =
                    (catNetSalesMinor[catId] ?? 0) + lineMerch;
              }
            }
          }
        }

        for (final ret in localReturns) {
          if (ret.createdAt.isAfter(thirtyDaysAgo.toUtc())) {
            for (final line in ret.lines) {
              final catId = line.originalItem.productId != null
                  ? productCatMap[line.originalItem.productId]
                  : null;
              if (catId != null && catNetSalesMinor.containsKey(catId)) {
                final retMerch = line.totalMinor >= line.taxMinor
                    ? (line.totalMinor - line.taxMinor)
                    : line.totalMinor;
                catNetSalesMinor[catId] =
                    (catNetSalesMinor[catId] ?? 0) - retMerch;
              }
            }
          }
        }

        for (final catId in catNetSalesMinor.keys.toList()) {
          if ((catNetSalesMinor[catId] ?? 0) < 0) {
            catNetSalesMinor[catId] = 0;
          }
        }

        final totalNetSales = catNetSalesMinor.values.fold<int>(
          0,
          (sum, val) => sum + val,
        );

        for (final cat in fallbackCats) {
          final netSales = catNetSalesMinor[cat.id] ?? 0;
          final percent = totalNetSales > 0
              ? '${((netSales / totalNetSales) * 100).round()}%'
              : '0%';
          topCategories.add({
            'id': cat.id,
            'name': cat.name,
            'count': netSales,
            'net_sales_minor': netSales,
            'percent': percent,
          });
        }
        topCategories.sort(
          (a, b) => (b['count'] as int).compareTo(a['count'] as int),
        );
      }
    }

    return DashboardData(
      userName: userName,
      locationName: locationName,
      currencySymbol: currencySymbol,
      todaySalesCents: todaySalesCents,
      grossSalesCents: grossSalesCents,
      grossChargedCents: grossChargedCents,
      netCollectedCents: netCollectedCents,
      returnsTotalCents: returnsTotalCents,
      returnsTodayCount: returnsTodayCount,
      aovCents: aovCents,
      totalStockCount: totalStock,
      lowStockCount: lowStock,
      pendingTransfersCount: pendingTransfersCount,
      pendingTransfersDisplay: pendingTransfersDisplay,
      transfersAwaitingDispatchCount: transfersAwaitingDispatchCount,
      transfersInTransitCount: transfersInTransitCount,
      recentActivities: recentActivities,
      salesTrend: salesTrend,
      topCategories: topCategories,
      stockHealth: stockHealth,
      stockHealthRatios: stockHealthRatios,
      stockHealthPercentages: stockHealthPercentages,
      aiInsight: null,
      timezone: tzInfo.timezoneName,
      timezoneOffset: businessOffset,
      totalProductsCount: totalProductsCount,
      supplierCount: supplierCount,
      completedSalesCount: completedSalesCount,
      firstProductId: firstProductId,
      firstProductName: firstProductName,
      hasBusinessCompletedSale: hasBusinessCompletedSale,
      totalCustomersCount: totalCustomersCount,
      openPurchaseOrdersCount: openPurchaseOrdersCount,
      totalLocationsCount: totalLocationsCount,
      accountingStatus: accountingStatus,
      hasAccountingAnomaly: hasAccountingAnomaly,
      diagnosticWarnings: diagnosticWarnings,
    );
  }

  Future<({String timezoneName, Duration offset})> _resolveBusinessTimezone({
    required String businessId,
    String? locationId,
  }) async {
    String? tzString;
    final sb = _resolvedClient;

    if (sb != null &&
        sb.auth.currentUser != null &&
        businessId.isNotEmpty &&
        !businessId.startsWith('biz_')) {
      if (locationId != null && locationId.isNotEmpty) {
        try {
          final locRow = await sb
              .from('locations')
              .select('timezone')
              .eq('id', locationId)
              .maybeSingle();
          final ltz = locRow?['timezone'] as String?;
          if (ltz != null && ltz.trim().isNotEmpty) {
            tzString = ltz.trim();
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('DashboardRepository', 'Handled exception in _resolveBusinessTimezone', error, stackTrace);
        }
      }

      if (tzString == null) {
        try {
          final profileRow = await sb
              .from('business_profile_settings')
              .select('timezone')
              .eq('business_id', businessId)
              .maybeSingle();
          final btz = profileRow?['timezone'] as String?;
          if (btz != null && btz.trim().isNotEmpty) {
            tzString = btz.trim();
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('DashboardRepository', 'Handled exception in _resolveBusinessTimezone', error, stackTrace);
        }
      }
    }

    if (tzString == null && businessId.isNotEmpty) {
      final cached = await BusinessProfileRepository(
        client: sb,
      ).loadProfile(businessId: businessId);
      tzString = cached['timezone'] as String?;
    }

    final offset = _parseTimezoneOffset(tzString);
    return (
      timezoneName: tzString ?? 'India Standard Time (GMT+5:30)',
      offset: offset,
    );
  }

  static Duration _parseTimezoneOffset(String? tzString) {
    if (tzString == null || tzString.trim().isEmpty) {
      return const Duration(
        hours: 5,
        minutes: 30,
      ); // Default to IST for India-based Threadstock
    }

    final trimmed = tzString.trim();

    // Match GMT/UTC offset pattern: e.g. "GMT+5:30", "UTC+05:30", "GMT-5", "+05:30"
    final regex = RegExp(
      r'(?:GMT|UTC)?\s*([+-])(\d{1,2})(?::(\d{2}))?',
      caseSensitive: false,
    );
    final match = regex.firstMatch(trimmed);
    if (match != null) {
      final sign = match.group(1) == '-' ? -1 : 1;
      final hours = int.parse(match.group(2)!);
      final minutes = match.group(3) != null ? int.parse(match.group(3)!) : 0;
      return Duration(minutes: sign * (hours * 60 + minutes));
    }

    final lower = trimmed.toLowerCase();
    if (lower.contains('kolkata') ||
        lower.contains('calcutta') ||
        lower.contains('ist') ||
        lower.contains('india')) {
      return const Duration(hours: 5, minutes: 30);
    }
    if (lower.contains('dubai') ||
        lower.contains('uae') ||
        lower.contains('gst')) {
      return const Duration(hours: 4);
    }
    if (lower.contains('singapore') || lower.contains('sgt')) {
      return const Duration(hours: 8);
    }
    if (lower.contains('london') ||
        lower.contains('gmt') ||
        lower.contains('bst') ||
        lower.contains('utc')) {
      return Duration.zero;
    }
    if (lower.contains('new_york') ||
        lower.contains('eastern') ||
        lower.contains('est') ||
        lower.contains('edt')) {
      return const Duration(hours: -5);
    }
    if (lower.contains('chicago') ||
        lower.contains('central') ||
        lower.contains('cst') ||
        lower.contains('cdt')) {
      return const Duration(hours: -6);
    }
    if (lower.contains('denver') ||
        lower.contains('mountain') ||
        lower.contains('mst') ||
        lower.contains('mdt')) {
      return const Duration(hours: -7);
    }
    if (lower.contains('los_angeles') ||
        lower.contains('pacific') ||
        lower.contains('pst') ||
        lower.contains('pdt')) {
      return const Duration(hours: -8);
    }

    try {
      return DateTime.now().timeZoneOffset;
    } catch (_) {
      return const Duration(hours: 5, minutes: 30);
    }
  }

  static String _formatRelativeTime(
    DateTime businessTime,
    DateTime nowBusiness,
  ) {
    final diff = nowBusiness.difference(businessTime);
    if (diff.inSeconds < 60 && diff.inSeconds >= -5) {
      return 'Just now';
    }
    if (diff.inMinutes < 60 && diff.inMinutes > 0) {
      return '${diff.inMinutes}m ago';
    }
    if (diff.inHours < 24 && diff.inHours > 0) {
      return '${diff.inHours}h ago';
    }

    final hour = businessTime.hour;
    final minute = businessTime.minute.toString().padLeft(2, '0');
    final ampm = hour >= 12 ? 'PM' : 'AM';
    final h12 = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour);
    final timeStr = '$h12:$minute $ampm';

    final isToday =
        businessTime.year == nowBusiness.year &&
        businessTime.month == nowBusiness.month &&
        businessTime.day == nowBusiness.day;
    if (isToday) {
      return 'Today, $timeStr';
    }

    final yesterday = nowBusiness.subtract(const Duration(days: 1));
    final isYesterday =
        businessTime.year == yesterday.year &&
        businessTime.month == yesterday.month &&
        businessTime.day == yesterday.day;
    if (isYesterday) {
      return 'Yesterday, $timeStr';
    }

    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[businessTime.month - 1]} ${businessTime.day}, $timeStr';
  }

  Future<String?> _resolveUserName() async {
    final sb = _resolvedClient;
    if (sb == null) return null;
    final user = sb.auth.currentUser;
    if (user == null) return null;

    final metaName = user.userMetadata?['full_name'] as String?;
    if (metaName != null && metaName.trim().isNotEmpty) {
      return metaName.trim();
    }

    try {
      final profile = await sb
          .from('profiles')
          .select('full_name')
          .eq('id', user.id)
          .maybeSingle();
      final pName = profile?['full_name'] as String?;
      if (pName != null && pName.trim().isNotEmpty) {
        return pName.trim();
      }
    } catch (error, stackTrace) {
      AppLogger.swallowed('DashboardRepository', 'Handled exception in _resolveUserName', error, stackTrace);
    }

    return null;
  }

  static String _resolveCurrencySymbol(String code) {
    switch (code.toUpperCase()) {
      case 'USD':
        return '\$';
      case 'EUR':
        return '€';
      case 'GBP':
        return '£';
      case 'AED':
        return 'AED ';
      case 'INR':
      default:
        return '₹';
    }
  }

  static List<Map<String, dynamic>> calculateCategorySalesShares({
    required List<Map<String, dynamic>> categories,
    required Map<String, String> productCategoryMap,
    required List<dynamic> sales,
    List<dynamic> returns = const [],
  }) {
    final catNetSalesMinor = <String, int>{};
    for (final cat in categories) {
      catNetSalesMinor[cat['id'] as String] = 0;
    }

    for (final saleRow in sales) {
      final items = (saleRow['sale_items'] as List<dynamic>?) ??
          (saleRow['items'] as List<dynamic>?) ??
          [];
      for (final it in items) {
        final itMap = it as Map<String, dynamic>;
        final pId = itMap['product_id'] as String?;
        final catId = pId != null ? productCategoryMap[pId] : null;
        if (catId != null && catNetSalesMinor.containsKey(catId)) {
          final lineTotal = (itMap['line_total_minor'] as num?)?.toInt() ?? 0;
          final lineTax = (itMap['tax_minor'] as num?)?.toInt() ?? 0;
          final lineMerch =
              lineTotal >= lineTax ? (lineTotal - lineTax) : lineTotal;
          catNetSalesMinor[catId] = (catNetSalesMinor[catId] ?? 0) + lineMerch;
        }
      }
    }

    for (final r in returns) {
      if (r is SaleReturn) {
        for (final line in r.lines) {
          final pId = line.originalItem.productId;
          final catId = pId != null ? productCategoryMap[pId] : null;
          if (catId != null && catNetSalesMinor.containsKey(catId)) {
            final retMerch = line.totalMinor >= line.taxMinor
                ? (line.totalMinor - line.taxMinor)
                : line.totalMinor;
            catNetSalesMinor[catId] =
                (catNetSalesMinor[catId] ?? 0) - retMerch.toInt();
          }
        }
      } else if (r is Map<String, dynamic>) {
        final lines = (r['lines'] as List<dynamic>?) ??
            (r['items'] as List<dynamic>?) ??
            [];
        for (final l in lines) {
          final lMap = l as Map<String, dynamic>;
          final pId = (lMap['product_id'] as String?) ??
              ((lMap['original_item'] as Map<String, dynamic>?)?['product_id']
                  as String?);
          final catId = pId != null ? productCategoryMap[pId] : null;
          if (catId != null && catNetSalesMinor.containsKey(catId)) {
            final retAmount = (lMap['amount_minor'] as num?)?.toInt() ??
                (lMap['total_minor'] as num?)?.toInt() ??
                0;
            final retTax = (lMap['tax_minor'] as num?)?.toInt() ?? 0;
            final retMerch =
                retAmount >= retTax ? (retAmount - retTax) : retAmount;
            catNetSalesMinor[catId] =
                (catNetSalesMinor[catId] ?? 0) - retMerch.toInt();
          }
        }
      }
    }

    for (final catId in catNetSalesMinor.keys.toList()) {
      if ((catNetSalesMinor[catId] ?? 0) < 0) {
        catNetSalesMinor[catId] = 0;
      }
    }

    final totalNetSales = catNetSalesMinor.values.fold<int>(
      0,
      (sum, val) => sum + val,
    );

    final result = <Map<String, dynamic>>[];
    for (final cat in categories) {
      final catId = cat['id'] as String;
      final catName = cat['name'] as String;
      final netSales = catNetSalesMinor[catId] ?? 0;
      final percent = totalNetSales > 0
          ? '${((netSales / totalNetSales) * 100).round()}%'
          : '0%';
      result.add({
        'id': catId,
        'name': catName,
        'count': netSales,
        'net_sales_minor': netSales,
        'percent': percent,
      });
    }

    result.sort(
      (a, b) => (b['count'] as int).compareTo(a['count'] as int),
    );

    return result;
  }
}
