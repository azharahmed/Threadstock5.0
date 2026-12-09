import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/auth_service.dart';
import '../../../core/services/reporting_date_helper.dart';
import '../../inventory/data/location_repository.dart';
import '../../inventory/data/stock_ageing_repository.dart';
import '../../inventory/domain/models/stock_location.dart';
import '../../sales/data/sales_repository.dart';
import '../../sales/domain/models/sale.dart';
import '../../sales/domain/models/sale_return.dart';
import '../domain/models/insights_models.dart';
import '../presentation/widgets/insights_state_widgets.dart';
import 'insights_snapshot_store.dart';
import 'insights_snapshot_access.dart';
import '../domain/models/insights_snapshot_validation.dart';
import 'package:threadstock/core/logging/app_logger.dart';
import 'package:threadstock/core/network/supabase_pagination.dart';

/// Authoritative reporting period defining a half-open time interval:
/// [startInclusive, endExclusive) where startInclusive <= timestamp < endExclusive.
class InsightsReportingPeriod {
  final DateTime startInclusive;
  final DateTime endExclusive;
  final Duration tzOffset;

  const InsightsReportingPeriod({
    required this.startInclusive,
    required this.endExclusive,
    this.tzOffset = Duration.zero,
  });

  /// Evaluates whether [timestamp] falls within [startInclusive, endExclusive).
  bool contains(DateTime timestamp) {
    final t = timestamp.toUtc();
    return !t.isBefore(startInclusive.toUtc()) &&
        t.isBefore(endExclusive.toUtc());
  }

  /// Exact duration of this reporting period.
  Duration get duration => endExclusive.difference(startInclusive);

  /// Preceding non-overlapping period of identical duration:
  /// [startInclusive - duration, startInclusive).
  InsightsReportingPeriod get previousPeriod => InsightsReportingPeriod(
    startInclusive: startInclusive.subtract(duration),
    endExclusive: startInclusive,
    tzOffset: tzOffset,
  );

  /// Constructs a normalized half-open interval for [days] ending at [referenceDate],
  /// strictly anchored to local business day boundaries via [ReportingDateHelper].
  factory InsightsReportingPeriod.forDays(
    int days, [
    DateTime? referenceDate,
    Duration? tzOffset,
  ]) {
    final effectiveTz =
        tzOffset ??
        (referenceDate?.isUtc == true
            ? Duration.zero
            : ReportingDateHelper.resolveTimezoneOffset());
    final boundary = ReportingDateHelper.todayBoundary(
      tzOffset: effectiveTz,
      nowOverride: referenceDate,
    );
    final endExclusive = boundary.endUtc;
    final startInclusive = endExclusive.subtract(Duration(days: days));
    return InsightsReportingPeriod(
      startInclusive: startInclusive,
      endExclusive: endExclusive,
      tzOffset: effectiveTz,
    );
  }
}

/// Repository providing authoritative, tenant-scoped retail insights analytics.
class InsightsRepository {
  InsightsRepository({this.client});

  final SupabaseClient? client;

  static final InsightsRepository instance = InsightsRepository();

  SupabaseClient? _testClient;
  bool _testClientSet = false;

  /// Returns true if [status] is an eligible transaction status:
  /// 'completed', 'partially_refunded', or 'refunded'.
  /// Voided, cancelled, and draft/held sales are strictly excluded.
  static bool isEligibleSaleStatus(String? status) {
    if (status == null) return false;
    final normalized = status.trim().toLowerCase();
    return normalized == 'completed' ||
        normalized == 'partially_refunded' ||
        normalized == 'refunded';
  }

  /// Returns true if [status] is an eligible processed return status:
  /// 'completed'.
  /// Draft, pending, and cancelled returns are strictly excluded.
  static bool isEligibleReturnStatus(String? status) {
    if (status == null) return false;
    final normalized = status.trim().toLowerCase();
    return normalized == 'completed';
  }

  @visibleForTesting
  void setClientForTesting(SupabaseClient? client) {
    _testClient = client;
    _testClientSet = true;
  }

  SupabaseClient? get _resolvedClient {
    if (_testClientSet) return _testClient;
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  String? get _resolveCallerPrincipal {
    try {
      final uid = _resolvedClient?.auth.currentUser?.id;
      if (uid != null && uid.trim().isNotEmpty) return uid.trim();
    } catch (error, stackTrace) {
      AppLogger.swallowed('InsightsRepository', 'Handled exception in setClientForTesting', error, stackTrace);
    }
    try {
      final uid = AuthService.instance.currentUser?.id;
      if (uid != null && uid.trim().isNotEmpty) return uid.trim();
    } catch (error, stackTrace) {
      AppLogger.swallowed('InsightsRepository', 'Handled exception in setClientForTesting', error, stackTrace);
    }
    return null;
  }

  // Local deterministic test cache for testing & offline mode
  static final Map<String, List<Sale>> _localSalesCache = {};
  static final Map<String, List<SaleReturn>> _localReturnsCache = {};
  static final Map<String, List<StockAgeingItem>> _localStockCache = {};

  @visibleForTesting
  static void setLocalSalesForTesting(String businessId, List<Sale> sales) {
    _localSalesCache[businessId] = sales;
  }

  @visibleForTesting
  static void setLocalReturnsForTesting(
    String businessId,
    List<SaleReturn> returns,
  ) {
    _localReturnsCache[businessId] = returns;
  }

  @visibleForTesting
  static void setLocalStockForTesting(
    String locationId,
    List<StockAgeingItem> items,
  ) {
    _localStockCache[locationId] = items;
    StockAgeingRepository.setLocalStockForTesting(locationId, items);
  }

  void _ensureAuthBridge() {
    bindInsightsSnapshotAccess();
  }

  /// Evaluates whether weekly sales report input is complete and authoritative.
  /// Qualification is derived directly from the completeness of the exact report inputs:
  /// 1. Business ID is non-empty.
  /// 2. Report period spans exactly 7 calendar days inclusive (Day 1..Day 7).
  /// 3. Daily trend bars cover all 7 continuous days without gaps or truncation.
  /// 4. Every daily trend bar has a valid parsable ISO date string.
  static bool isCompleteWeeklyReportInput({
    required String businessId,
    required DateTime startDate,
    required DateTime endDate,
    required List<WeeklyDailyBar> dailyBars,
  }) {
    return businessId.trim().isNotEmpty &&
        hasCompleteWeeklyDays(
          startDate,
          endDate,
          dailyBars.map((b) => b.toJson()).toList(),
        );
  }

  static final Set<String> _verifiedOfflineCoverageBusinesses = {};

  /// Production API to record that offline sales coverage has been verified
  /// (e.g. after successful synchronization or complete cache verification).
  /// Kept for backwards compatibility; production report qualification is derived directly from input completeness.
  static void recordOfflineCoverage(
    String businessId, {
    bool isVerified = true,
  }) {
    if (isVerified) {
      _verifiedOfflineCoverageBusinesses.add(businessId);
    } else {
      _verifiedOfflineCoverageBusinesses.remove(businessId);
    }
  }

  /// Evaluates whether offline coverage has been verified for [businessId].
  /// Kept for backwards compatibility; production report qualification is derived directly from input completeness.
  static bool isOfflineCoverageVerified(String businessId) {
    return _verifiedOfflineCoverageBusinesses.contains(businessId);
  }

  @visibleForTesting
  static void setOfflineCacheCompleteForTesting(
    String businessId,
    bool isComplete,
  ) {
    recordOfflineCoverage(businessId, isVerified: isComplete);
  }

  @visibleForTesting
  static void clearOfflineCacheCompletenessForTesting() {
    _verifiedOfflineCoverageBusinesses.clear();
  }

  @visibleForTesting
  static void clearMemoryCacheOnlyForTesting() {
    _localSalesCache.clear();
    _localReturnsCache.clear();
    _localStockCache.clear();
    instance._testClient = null;
    instance._testClientSet = false;
  }

  @visibleForTesting
  static void clearForTesting() {
    _localSalesCache.clear();
    _localReturnsCache.clear();
    _localStockCache.clear();
    _verifiedOfflineCoverageBusinesses.clear();
    InsightsSnapshotStore.clearForTesting();
    instance._testClient = null;
    instance._testClientSet = false;
  }

  Future<Duration> _resolveReportingTimezone({
    required String businessId,
    String? locationId,
    Duration? explicitOffset,
    DateTime? referenceDate,
  }) async {
    if (explicitOffset != null) return explicitOffset;

    String? locTz;
    final sb = _resolvedClient;
    if (sb != null) {
      try {
        if (locationId != null &&
            locationId.isNotEmpty &&
            locationId != 'all') {
          final locRow = await sb
              .from('locations')
              .select('timezone')
              .eq('id', locationId)
              .maybeSingle();
          locTz = locRow?['timezone'] as String?;
        }
      } catch (_) {
        try {
          final cachedLocs = LocationRepository(
            client: sb,
          ).getCachedLocations(businessId: businessId);
          final m = cachedLocs.where((l) => l.id == locationId).firstOrNull;
          if (m != null &&
              m.timezone != null &&
              m.timezone!.trim().isNotEmpty) {
            locTz = m.timezone;
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('InsightsRepository', 'Handled exception in _resolveReportingTimezone', error, stackTrace);
        }
      }
    }

    String? btz;
    if (sb != null && (locTz == null || locTz.trim().isEmpty)) {
      try {
        final profileRow = await sb
            .from('business_profile_settings')
            .select('timezone')
            .eq('business_id', businessId)
            .maybeSingle();
        btz = profileRow?['timezone'] as String?;
      } catch (error, stackTrace) {
        AppLogger.swallowed('InsightsRepository', 'Handled exception in _resolveReportingTimezone', error, stackTrace);
      }
    }

    if ((locTz != null && locTz.trim().isNotEmpty) ||
        (btz != null && btz.trim().isNotEmpty)) {
      return ReportingDateHelper.resolveTimezoneOffset(
        locationTimezone: locTz,
        businessTimezone: btz,
      );
    }

    if (referenceDate != null && referenceDate.isUtc) {
      return Duration.zero;
    }

    return ReportingDateHelper.resolveTimezoneOffset();
  }

  /// 1. Authoritative Weekly Sales Summary
  Future<WeeklySalesSummaryModel> getWeeklySalesSummary({
    required String businessId,
    String? locationId,
    DateTime? referenceDate,
    Duration? timezoneOffset,
  }) async {
    _ensureAuthBridge();
    final now = DateTime.now();
    final tzOffset = await _resolveReportingTimezone(
      businessId: businessId,
      locationId: locationId,
      explicitOffset: timezoneOffset,
      referenceDate: referenceDate,
    );
    final period = InsightsReportingPeriod.forDays(7, referenceDate, tzOffset);
    // Resolve report calendar dates in the resolved reporting timezone
    final localStart = period.startInclusive.toUtc().add(tzOffset);
    final localEndInclusive = period.endExclusive
        .toUtc()
        .add(tzOffset)
        .subtract(const Duration(days: 1));
    final startDate = DateTime.utc(
      localStart.year,
      localStart.month,
      localStart.day,
    );
    final endDate = DateTime.utc(
      localEndInclusive.year,
      localEndInclusive.month,
      localEndInclusive.day,
    );

    // Resolve Location Name
    String locationName = 'All Active Locations';
    if (locationId != null && locationId.isNotEmpty && locationId != 'all') {
      try {
        final locations = await LocationRepository(
          client: _resolvedClient,
        ).getLocations(businessId: businessId);
        final matched = locations.firstWhere(
          (l) => l.id == locationId,
          orElse: () => StockLocation(
            id: locationId,
            businessId: businessId,
            name: 'Active Store',
          ),
        );
        locationName = matched.name;
      } catch (error, stackTrace) {
        AppLogger.swallowed('InsightsRepository', 'Handled exception in StockLocation', error, stackTrace);
      }
    }

    try {
      // 1. Fetch 7-day Sales Overview Metrics from canonical SalesRepository
      final metrics = await SalesRepository.instance.getSalesOverviewMetrics(
        businessId: businessId,
        locationId: locationId,
        chartDays: 7,
        nowOverride: referenceDate,
        timezoneOffset: tzOffset,
      );

      // 2. Build Daily Trend Bars (7 continuous days Mon..Sun)
      final trendPoints = metrics.dailyTrend;
      int peakMinor = 0;
      String peakDayName = 'None';

      for (final point in trendPoints) {
        if (point.netSalesMinor > peakMinor) {
          peakMinor = point.netSalesMinor;
          try {
            final dt = DateTime.parse(point.fullDate);
            peakDayName = DateFormat('EEEE').format(dt);
          } catch (_) {
            peakDayName = point.date;
          }
        }
      }

      final dailyBars = <WeeklyDailyBar>[];
      int totalNetRevenueMinor = 0;
      int totalOrdersCount = 0;
      int totalUnitsSold = 0;

      for (final p in trendPoints) {
        totalNetRevenueMinor += p.netSalesMinor;
        totalOrdersCount += p.ordersCount;
        final fraction = peakMinor > 0
            ? (p.netSalesMinor / peakMinor).clamp(0.05, 1.0)
            : 0.05;
        final isPeak = p.netSalesMinor == peakMinor && peakMinor > 0;

        String dayLabel = p.date;
        try {
          final dt = DateTime.parse(p.fullDate);
          dayLabel = DateFormat('E').format(dt);
        } catch (error, stackTrace) {
          AppLogger.swallowed('InsightsRepository', 'Handled exception in Bars', error, stackTrace);
        }

        dailyBars.add(
          WeeklyDailyBar(
            day: dayLabel,
            dateIso: p.fullDate,
            netSalesMinor: p.netSalesMinor,
            ordersCount: p.ordersCount,
            fraction: fraction,
            isPeak: isPeak,
          ),
        );
      }

      // Fetch all sales spanning the full current and previous periods for this weekly report
      final sales = await _getSalesForBusiness(
        businessId: businessId,
        locationId: locationId,
        fromInclusive: period.previousPeriod.startInclusive,
        toExclusive: period.endExclusive,
      );

      // 3. Extract Top Styles from Real Sales
      final topStyles = await _getTopStylesForPeriod(
        businessId: businessId,
        locationId: locationId,
        currentPeriod: period,
        preloadedSales: sales,
      );

      // Calculate actual total gross units sold from all eligible sales completed in the 7-day period
      int periodUnitsSold = 0;
      for (final sale in sales) {
        if (!isEligibleSaleStatus(sale.status)) {
          continue;
        }
        final saleDate = sale.completedAt ?? sale.createdAt;
        if (saleDate == null) {
          // Undated sales must not be silently counted in dated reports
          continue;
        }
        if (!period.contains(saleDate)) {
          continue;
        }
        for (final item in sale.items) {
          periodUnitsSold += item.quantity;
        }
      }
      totalUnitsSold = periodUnitsSold;

      // 4. Stock Health / On-Hand Units
      int onHandUnits = 0;
      bool stockInputComplete = false;
      try {
        final stockSummary = await StockAgeingRepository(
          client: _resolvedClient,
          businessId: businessId,
        ).loadStockAgeing(locationId: locationId, businessId: businessId);
        onHandUnits = stockSummary.totalUnits;
        stockInputComplete =
            !stockSummary.isUnavailable &&
            stockSummary.cachedAt == null &&
            stockSummary.isCoverageQualified;
      } catch (error, stackTrace) {
        AppLogger.swallowed('InsightsRepository', 'Handled exception in StockAgeingRepository', error, stackTrace);
      }

      final aovMinor = totalOrdersCount > 0
          ? (totalNetRevenueMinor ~/ totalOrdersCount)
          : 0;
      final peakPercentage = totalNetRevenueMinor > 0
          ? ((peakMinor / totalNetRevenueMinor) * 100).round()
          : 0;

      final dateRefStr = DateFormat('yyyyMMdd').format(endDate);
      final refCode = 'TS-REP-$dateRefStr-${locationId ?? "ALL"}';

      final hasRefundActivity =
          metrics.refundTotalMinor > 0 ||
          metrics.returnsSubtotalMinor > 0 ||
          dailyBars.any((b) => b.netSalesMinor < 0);
      final hasData =
          totalOrdersCount > 0 ||
          totalNetRevenueMinor != 0 ||
          topStyles.isNotEmpty ||
          hasRefundActivity;

      final summary = WeeklySalesSummaryModel(
        startDate: startDate,
        endDate: endDate,
        locationId: locationId ?? 'all',
        locationName: locationName,
        netRevenueMinor: totalNetRevenueMinor,
        unitsSold: totalUnitsSold,
        ordersCount: totalOrdersCount,
        averageOrderValueMinor: aovMinor,
        onHandUnits: onHandUnits,
        dailyBars: dailyBars,
        topStyles: topStyles,
        hasData: hasData,
        reportReference: refCode,
        generatedAt: now,
        peakDayName: peakDayName,
        peakDayPercentage: peakPercentage,
        timezoneOffset: tzOffset,
        refundTotalMinor: metrics.refundTotalMinor > 0
            ? metrics.refundTotalMinor
            : metrics.returnsSubtotalMinor,
      );

      _ensureAuthBridge();
      var isCov = isCompleteWeeklyReportInput(
        businessId: businessId,
        startDate: startDate,
        endDate: endDate,
        dailyBars: dailyBars,
      );
      final callerPrincipal = InsightsSnapshotStore.resolveCurrentPrincipalId(
        _resolveCallerPrincipal,
      );
      // Seven visible bars are insufficient proof: qualify only complete,
      // scoped source inputs whose canonical aggregation matches this payload.
      isCov =
          isCov &&
          stockInputComplete &&
          _resolvedClient != null &&
          !_localSalesCache.containsKey(businessId) &&
          !_localReturnsCache.containsKey(businessId) &&
          SalesRepository.getLocalSalesForBusiness(businessId).isEmpty;
      if (isCov) {
        try {
          final returns = await _getReturnsForBusiness(
            businessId: businessId,
            locationId: locationId,
            fromInclusive: period.startInclusive,
            toExclusive: period.endExclusive,
          );
          final recomputed =
              SalesRepository.computeSalesOverviewMetricsFromInputs(
                salesRows: sales
                    .map(
                      (s) => {
                        'id': s.id,
                        'status': s.status,
                        'subtotal_minor': s.subtotalMinor,
                        'tax_minor': s.taxMinor,
                        'total_minor': s.totalMinor,
                        'completed_at': s.completedAt?.toIso8601String(),
                        'created_at': s.createdAt?.toIso8601String(),
                      },
                    )
                    .toList(),
                returnRows: returns.map((r) {
                  final subtotal = r.tryResolveMerchandiseRefundMinor();
                  if (subtotal == null || r.hasAccountingAnomaly)
                    throw StateError('Incomplete return accounting');
                  return {
                    'id': r.id,
                    'status': r.status,
                    'refund_subtotal_minor': subtotal,
                    'refund_tax_minor': r.resolveRefundedTaxMinor(),
                    'refund_total_minor': r.totalMinor,
                    'created_at': r.createdAt.toIso8601String(),
                  };
                }).toList(),
                nowOverride: endDate,
                tzOffset: tzOffset,
              );
          isCov =
              !metrics.hasAccountingAnomaly &&
              recomputed.dailyTrend.length == dailyBars.length &&
              List.generate(dailyBars.length, (i) => i).every(
                (i) =>
                    recomputed.dailyTrend[i].fullDate == dailyBars[i].dateIso &&
                    recomputed.dailyTrend[i].netSalesMinor ==
                        dailyBars[i].netSalesMinor &&
                    recomputed.dailyTrend[i].ordersCount ==
                        dailyBars[i].ordersCount,
              );
        } catch (_) {
          isCov = false;
        }
      }
      final qualifiedSummary = summary.copyWith(isCoverageQualified: isCov);
      if (callerPrincipal != null && callerPrincipal.isNotEmpty) {
        final snap = InsightsSnapshotRecord.create(
          userId: callerPrincipal,
          businessId: businessId,
          locationId: locationId,
          reportType: 'weekly_sales',
          filterCriteria: 'all',
          sourceObservedAt: now,
          createdAt: now,
          periodStart: startDate,
          periodEnd: endDate,
          timezone: tzOffset.inMinutes.toString(),
          calculationVersion: InsightsSnapshotStore.currentCalculationVersion,
          isCoverageQualified: isCov,
          payload: qualifiedSummary.toJson(),
        );
        try {
          InsightsSnapshotStore.instance.saveSnapshot(snap);
        } catch (error, stackTrace) {
          AppLogger.swallowed('InsightsRepository', 'Handled exception in StateError', error, stackTrace);
        }
      }

      return qualifiedSummary;
    } catch (e) {
      final errKind = classifyInsightsError(e);
      if (errKind == InsightsErrorKind.transientError) {
        _ensureAuthBridge();
        final callerPrincipal = InsightsSnapshotStore.resolveCurrentPrincipalId(
          _resolveCallerPrincipal,
        );
        final snap = InsightsSnapshotStore.instance.getSnapshot(
          businessId: businessId,
          locationId: locationId,
          reportType: 'weekly_sales',
          filterCriteria: 'all',
          periodStart: startDate,
          periodEnd: endDate,
          timezone: tzOffset.inMinutes.toString(),
          calculationVersion: InsightsSnapshotStore.currentCalculationVersion,
          userId: callerPrincipal,
        );
        if (snap != null && snap.isCoverageQualified && !snap.isExpired) {
          return WeeklySalesSummaryModel.fromJson(snap.payload).copyWith(
            cachedAt: snap.sourceObservedAt,
            cacheScope: snap.normalizedLocationId == null
                ? 'All Locations'
                : 'Location: ${snap.normalizedLocationId}',
            isCoverageQualified: snap.isCoverageQualified,
          );
        }
      }
      rethrow;
    }
  }

  /// 2. Authoritative Multi-Location Comparison
  Future<LocationComparisonModel> getLocationComparison({
    required String businessId,
    String period = 'Past 30 Days: Oct 1 - Oct 31',
    DateTime? referenceDate,
    Duration? timezoneOffset,
  }) async {
    _ensureAuthBridge();
    final int days = period.contains('7 Days')
        ? 7
        : (period.contains('Quarter') ? 90 : 30);
    final tzOffset = await _resolveReportingTimezone(
      businessId: businessId,
      explicitOffset: timezoneOffset,
      referenceDate: referenceDate,
    );
    final reportingPeriod = InsightsReportingPeriod.forDays(
      days,
      referenceDate,
      tzOffset,
    );

    try {
      final locations = await LocationRepository(client: _resolvedClient)
          .getLocations(
            businessId: businessId,
            requireFresh: _resolvedClient != null,
          );
      if (locations.isEmpty) {
        return LocationComparisonModel.empty;
      }

      final comparisonItems = <LocationComparisonItem>[];
      bool anySalesData = false;
      bool allStockComplete = true;
      DateTime? oldestConstituentObservation;

      for (int i = 0; i < locations.length; i++) {
        final loc = locations[i];
        final metrics = await SalesRepository.instance.getSalesOverviewMetrics(
          businessId: businessId,
          locationId: loc.id,
          chartDays: days,
          nowOverride: referenceDate,
          timezoneOffset: tzOffset,
        );

        final revMinor = metrics.dailyTrend.fold<int>(
          0,
          (sum, p) => sum + p.netSalesMinor,
        );
        final orders = metrics.dailyTrend.fold<int>(
          0,
          (sum, p) => sum + p.ordersCount,
        );

        if (orders > 0 || revMinor > 0) {
          anySalesData = true;
        }

        // Calculate actual gross units sold from eligible sales items for this location in the period
        final locSales = await _getSalesForBusiness(
          businessId: businessId,
          locationId: loc.id,
          fromInclusive: reportingPeriod.startInclusive,
          toExclusive: reportingPeriod.endExclusive,
        );
        int locUnitsSold = 0;
        for (final sale in locSales) {
          if (!isEligibleSaleStatus(sale.status)) {
            continue;
          }
          final saleDate = sale.completedAt ?? sale.createdAt;
          if (saleDate == null) {
            // Undated sales must not be silently counted in dated reports
            continue;
          }
          if (!reportingPeriod.contains(saleDate)) {
            continue;
          }
          for (final item in sale.items) {
            locUnitsSold += item.quantity;
          }
        }

        int stockValMinor = 0;
        int stockUnits = 0;
        bool isStockAvailable = true;
        try {
          final ageing = await StockAgeingRepository(
            client: _resolvedClient,
            businessId: businessId,
          ).loadStockAgeing(locationId: loc.id, businessId: businessId);
          if (ageing.isUnavailable || !ageing.isCoverageQualified) {
            allStockComplete = false;
            isStockAvailable = false;
          } else {
            stockValMinor = (ageing.totalValue * 100).toInt();
            stockUnits = ageing.totalUnits;
            if (ageing.cachedAt != null) {
              if (oldestConstituentObservation == null ||
                  ageing.cachedAt!.isBefore(oldestConstituentObservation)) {
                oldestConstituentObservation = ageing.cachedAt;
              }
            }
          }
        } catch (e) {
          final errKind = classifyInsightsError(e);
          if (errKind == InsightsErrorKind.authRequired ||
              errKind == InsightsErrorKind.permissionDenied) {
            rethrow;
          }
          allStockComplete = false;
          isStockAvailable = false;
        }

        comparisonItems.add(
          LocationComparisonItem(
            id: loc.id,
            name: loc.name,
            isPrimary: i == 0,
            revenueMinor: revMinor,
            unitsSold: locUnitsSold,
            ordersCount: orders,
            stockValueMinor: stockValMinor,
            stockUnits: stockUnits,
            isStockAvailable: isStockAvailable,
          ),
        );
      }

      final now = DateTime.now();
      final effectiveObservedAt = oldestConstituentObservation ?? now;
      final summary = LocationComparisonModel(
        period: period,
        locations: comparisonItems,
        isSingleLocation: locations.length <= 1,
        hasData: anySalesData || comparisonItems.any((c) => c.stockUnits > 0),
        cachedAt: oldestConstituentObservation,
        cacheScope: 'All Locations',
        isCoverageQualified: allStockComplete,
      );

      final callerPrincipal = InsightsSnapshotStore.resolveCurrentPrincipalId(
        _resolveCallerPrincipal,
      );
      if (allStockComplete &&
          callerPrincipal != null &&
          callerPrincipal.isNotEmpty) {
        final snap = InsightsSnapshotRecord.create(
          userId: callerPrincipal,
          businessId: businessId,
          locationId: 'all',
          reportType: 'location_comparison',
          filterCriteria: period,
          sourceObservedAt: effectiveObservedAt,
          createdAt: now,
          periodStart: reportingPeriod.startInclusive,
          periodEnd: reportingPeriod.endExclusive,
          timezone: tzOffset.inMinutes.toString(),
          calculationVersion: InsightsSnapshotStore.currentCalculationVersion,
          isCoverageQualified: true,
          payload: summary.toJson(),
        );
        try {
          InsightsSnapshotStore.instance.saveSnapshot(snap);
        } catch (error, stackTrace) {
          AppLogger.swallowed('InsightsRepository', 'Handled exception in operation', error, stackTrace);
        }
      }

      return summary;
    } catch (e) {
      final errKind = classifyInsightsError(e);
      if (errKind == InsightsErrorKind.transientError) {
        final callerPrincipal = InsightsSnapshotStore.resolveCurrentPrincipalId(
          _resolveCallerPrincipal,
        );
        final snap = InsightsSnapshotStore.instance.getSnapshot(
          businessId: businessId,
          locationId: 'all',
          reportType: 'location_comparison',
          filterCriteria: period,
          periodStart: reportingPeriod.startInclusive,
          periodEnd: reportingPeriod.endExclusive,
          timezone: tzOffset.inMinutes.toString(),
          calculationVersion: InsightsSnapshotStore.currentCalculationVersion,
          userId: callerPrincipal,
        );
        if (snap != null && snap.isCoverageQualified && !snap.isExpired) {
          return LocationComparisonModel.fromJson(snap.payload).copyWith(
            cachedAt: snap.sourceObservedAt,
            cacheScope: 'All Locations',
            isCoverageQualified: snap.isCoverageQualified,
          );
        }
      }
      rethrow;
    }
  }

  /// 3. Authoritative Profitability Analysis
  Future<ProfitabilityAnalysisModel> getProfitabilityAnalysis({
    required String businessId,
    String? locationId,
    String period = 'Past 30 Days: Oct 1 - Oct 31',
    DateTime? referenceDate,
    Duration? timezoneOffset,
  }) async {
    _ensureAuthBridge();
    final days = period.contains('7 Days')
        ? 7
        : (period.contains('Quarter') ? 90 : 30);
    final tzOffset = await _resolveReportingTimezone(
      businessId: businessId,
      locationId: locationId,
      explicitOffset: timezoneOffset,
      referenceDate: referenceDate,
    );
    final reportingPeriod = InsightsReportingPeriod.forDays(
      days,
      referenceDate,
      tzOffset,
    );

    try {
      // Retrieve categories from database if available
      final sb = _resolvedClient;
      final Map<String, String> productCategoryMap = {};
      if (sb != null) {
        try {
          final variants = await SupabasePagination.fetchAllPaged(
            (from, to) => sb
                .from('product_variants')
                .select(
                  'id, products!inner(business_id, category_id, categories(name))',
                )
                .eq('products.business_id', businessId)
                .order('id')
                .range(from, to),
            tag: 'InsightsRepository',
            entity: 'product_variants',
          );
          for (final v in (variants as List)) {
            final id = v['id'] as String;
            final prod = v['products'] as Map?;
            final cat = prod?['categories'] as Map?;
            if (cat != null && cat['name'] != null) {
              productCategoryMap[id] = cat['name'] as String;
            }
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('InsightsRepository', 'Handled exception in in', error, stackTrace);
        }
      }

      // Inspect items sold in local/remote sales strictly filtered by date range and location
      final sales = await _getSalesForBusiness(
        businessId: businessId,
        locationId: locationId,
        fromInclusive: reportingPeriod.startInclusive,
        toExclusive: reportingPeriod.endExclusive,
      );
      final Map<String, _ProductAcc> accMap = {};
      int totalCogsMinor = 0;
      int unrecordedCostItemsCount = 0;
      bool hasAnyRecordedCost = false;
      bool hasAnySoldItems = false;
      int totalTaxableSalesMinor = 0;

      for (final sale in sales) {
        if (!isEligibleSaleStatus(sale.status)) {
          continue;
        }
        final saleDate = sale.completedAt ?? sale.createdAt;
        if (saleDate == null) {
          // Undated sales must not be silently counted in dated reports
          continue;
        }
        if (!reportingPeriod.contains(saleDate)) {
          continue;
        }

        for (final item in sale.items) {
          hasAnySoldItems = true;
          final key = item.productId ?? item.productNameSnapshot;
          final acc = accMap.putIfAbsent(
            key,
            () => _ProductAcc(
              id: key,
              name: item.productNameSnapshot,
              sku: item.skuSnapshot,
              category:
                  productCategoryMap[item.variantId ?? ''] ??
                  (item.isCustom ? 'Custom Service' : 'Apparel'),
            ),
          );

          // Revenue is tax-exclusive taxable amount (unitPrice * qty - discount)
          final lineRevenue = item.taxableAmountMinor;
          acc.unitsSold += item.quantity;
          acc.revenueMinor += lineRevenue;
          totalTaxableSalesMinor += lineRevenue;

          // Custom non-inventory items have 0 inventory cost (non-inventory service)
          if (item.isCustom) {
            acc.costMinor = (acc.costMinor ?? 0);
            hasAnyRecordedCost = true;
            continue;
          }

          // Authoritative historical cost-at-sale from immutable sale_items.unit_cost_minor
          if (item.unitCostMinor > 0) {
            final lineCost = item.quantity * item.unitCostMinor;
            acc.costMinor = (acc.costMinor ?? 0) + lineCost;
            totalCogsMinor += lineCost;
            hasAnyRecordedCost = true;
          } else {
            // Unit cost was not recorded or is missing at time of sale
            unrecordedCostItemsCount += item.quantity;
            acc.hasMissingCost = true;
          }
        }
      }

      // Deduct returns and reverse inventory cost for returned items in the reporting window
      final returns = await _getReturnsForBusiness(
        businessId: businessId,
        locationId: locationId,
        fromInclusive: reportingPeriod.startInclusive,
        toExclusive: reportingPeriod.endExclusive,
      );
      int totalRefundedTaxableMinor = 0;
      bool hasAnyReturnedItems = false;
      bool hasUnresolvedCostReversal = false;

      for (final ret in returns) {
        if (!isEligibleReturnStatus(ret.status)) {
          continue;
        }
        if (!reportingPeriod.contains(ret.createdAt)) {
          continue;
        }

        if (ret.lines.isEmpty) {
          // Use canonical refund resolver:
          // ret.resolveMerchandiseRefundMinor() resolves from lines, subtotalMinor, or totalMinor - taxMinor.
          // If neither subtotal nor tax is available, it throws StateError rather than assuming zero tax.
          final refundTaxable = ret.resolveMerchandiseRefundMinor();
          totalRefundedTaxableMinor += refundTaxable;
          hasAnyReturnedItems = true;
          // For returns without item lines, cost reversal cannot be determined from items.
          // Therefore, do not present authoritative COGS or profit unless cost reversal is independently supported.
          hasUnresolvedCostReversal = true;

          // Mark affected product breakdown unavailable:
          // When refund allocation cannot be established, product margins must not look complete.
          bool allocatedToSale = false;
          if (ret.saleId.isNotEmpty) {
            for (final s in sales) {
              if (s.id == ret.saleId && s.items.isNotEmpty) {
                allocatedToSale = true;
                for (final item in s.items) {
                  final key = item.productId ?? item.productNameSnapshot;
                  final acc = accMap[key];
                  if (acc != null) {
                    acc.isUnavailable = true;
                  }
                }
              }
            }
          }
          if (!allocatedToSale) {
            for (final acc in accMap.values) {
              acc.isUnavailable = true;
            }
          }
          continue;
        }

        for (final line in ret.lines) {
          hasAnyReturnedItems = true;
          final refundTaxable = line.totalMinor - line.taxMinor;
          totalRefundedTaxableMinor += refundTaxable;

          final key =
              line.originalItem.productId ??
              line.originalItem.productNameSnapshot;
          final acc = accMap.putIfAbsent(
            key,
            () => _ProductAcc(
              id: key,
              name: line.originalItem.productNameSnapshot,
              sku: line.originalItem.skuSnapshot,
              category:
                  productCategoryMap[line.originalItem.variantId ?? ''] ??
                  'Apparel',
            ),
          );

          // Deduct returned units and revenue (signed, no clamping to zero)
          acc.unitsSold -= line.quantity;
          acc.revenueMinor -= refundTaxable;

          // Authoritative cost reversal
          if (line.originalItem.unitCostMinor > 0) {
            final costReversal =
                line.quantity * line.originalItem.unitCostMinor;
            acc.costMinor = (acc.costMinor ?? 0) - costReversal;
            totalCogsMinor -= costReversal;
            hasAnyRecordedCost = true;
          } else if (!line.originalItem.isCustom) {
            unrecordedCostItemsCount += line.quantity;
            acc.hasMissingCost = true;
          }
        }
      }

      // Signed net revenue following canonical Sales reporting contract:
      // taxable gross sales minus taxable refunds. Can legitimately be zero or negative.
      final netRevenueMinor =
          totalTaxableSalesMinor - totalRefundedTaxableMinor;

      final productBreakdown = accMap.values.map((a) {
        final isItemAvailable = !a.isUnavailable;
        final int? finalCostMinor = (a.hasMissingCost || !isItemAvailable)
            ? null
            : a.costMinor;
        double? margin;
        if (isItemAvailable &&
            !a.hasMissingCost &&
            finalCostMinor != null &&
            a.revenueMinor > 0) {
          margin = ((a.revenueMinor - finalCostMinor) / a.revenueMinor) * 100;
        }
        return ProductProfitabilityItem(
          id: a.id,
          name: a.name,
          sku: a.sku,
          category: a.category,
          unitsSold: a.unitsSold,
          revenueMinor: a.revenueMinor,
          costMinor: finalCostMinor,
          marginPercentage: margin,
          isAvailable: isItemAvailable,
        );
      }).toList();

      int? cogsMinor;
      int? grossProfitMinor;
      double? marginPercentage;

      final hasMissingCostData = (hasAnySoldItems || hasAnyReturnedItems)
          ? (unrecordedCostItemsCount > 0 || hasUnresolvedCostReversal)
          : true;

      // Do not fabricate margins: if ANY items have unrecorded cost or unresolved cost reversals, flag missing data
      if ((hasAnySoldItems || hasAnyReturnedItems) &&
          !hasMissingCostData &&
          hasAnyRecordedCost) {
        cogsMinor = totalCogsMinor;
        grossProfitMinor = netRevenueMinor - totalCogsMinor;
        if (netRevenueMinor > 0) {
          marginPercentage = (grossProfitMinor / netRevenueMinor) * 100;
        }
      } else if (hasAnyRecordedCost && hasMissingCostData) {
        // Partial costs available: display partial COGS but do not claim authoritative whole-tenant margin or profit
        cogsMinor = totalCogsMinor;
        grossProfitMinor = null;
        marginPercentage = null;
      }

      final isProductBreakdownAvailable =
          !hasUnresolvedCostReversal &&
          !productBreakdown.any((p) => !p.isAvailable);

      final summary = ProfitabilityAnalysisModel(
        period: period,
        netRevenueMinor: netRevenueMinor,
        cogsMinor: cogsMinor,
        grossProfitMinor: grossProfitMinor,
        marginPercentage: marginPercentage,
        hasMissingCostData: hasMissingCostData,
        unrecordedCostItemsCount: unrecordedCostItemsCount,
        productBreakdown: productBreakdown,
        categoryMargins: {},
        hasData:
            netRevenueMinor != 0 ||
            productBreakdown.isNotEmpty ||
            totalCogsMinor != 0,
        isProductBreakdownAvailable: isProductBreakdownAvailable,
      );

      final now = DateTime.now();
      final callerPrincipal = InsightsSnapshotStore.resolveCurrentPrincipalId(
        _resolveCallerPrincipal,
      );
      if (callerPrincipal != null && callerPrincipal.isNotEmpty) {
        final snap = InsightsSnapshotRecord.create(
          userId: callerPrincipal,
          businessId: businessId,
          locationId: locationId,
          reportType: 'profitability',
          filterCriteria: period,
          sourceObservedAt: now,
          createdAt: now,
          periodStart: reportingPeriod.startInclusive,
          periodEnd: reportingPeriod.endExclusive,
          timezone: tzOffset.inMinutes.toString(),
          calculationVersion: InsightsSnapshotStore.currentCalculationVersion,
          isCoverageQualified: true,
          payload: summary.toJson(),
        );
        try {
          InsightsSnapshotStore.instance.saveSnapshot(snap);
        } catch (error, stackTrace) {
          AppLogger.swallowed('InsightsRepository', 'Handled exception in operation', error, stackTrace);
        }
      }

      return summary;
    } catch (e) {
      final errKind = classifyInsightsError(e);
      if (errKind == InsightsErrorKind.transientError) {
        final callerPrincipal = InsightsSnapshotStore.resolveCurrentPrincipalId(
          _resolveCallerPrincipal,
        );
        final snap = InsightsSnapshotStore.instance.getSnapshot(
          businessId: businessId,
          locationId: locationId,
          reportType: 'profitability',
          filterCriteria: period,
          periodStart: reportingPeriod.startInclusive,
          periodEnd: reportingPeriod.endExclusive,
          timezone: tzOffset.inMinutes.toString(),
          calculationVersion: InsightsSnapshotStore.currentCalculationVersion,
          userId: callerPrincipal,
        );
        if (snap != null && snap.isCoverageQualified && !snap.isExpired) {
          return ProfitabilityAnalysisModel.fromJson(snap.payload).copyWith(
            cachedAt: snap.sourceObservedAt,
            cacheScope: snap.normalizedLocationId == null
                ? 'All Locations'
                : 'Location: ${snap.normalizedLocationId}',
            isCoverageQualified: snap.isCoverageQualified,
          );
        }
      }
      rethrow;
    }
  }

  /// 4. Authoritative Dead Stock Analysis
  Future<DeadStockAnalysisModel> getDeadStockAnalysis({
    required String businessId,
    String? locationId,
    int thresholdDays = 90,
    String categoryFilter = 'All Categories',
    StockAgeingSummary? preloadedSummary,
  }) async {
    final summary =
        preloadedSummary ??
        await StockAgeingRepository(
          client: _resolvedClient,
          businessId: businessId,
        ).loadStockAgeing(locationId: locationId, businessId: businessId);

    if (summary.isUnavailable) {
      return DeadStockAnalysisModel(
        period: 'Past $thresholdDays Days (Stagnant)',
        thresholdDays: thresholdDays,
        totalStagnantUnits: 0,
        totalStagnantValue: 0.0,
        totalKnownValuationMinor: 0,
        itemsMissingCostCount: 0,
        hasUnrecordedCosts: false,
        categoryStagnantUnits: const {},
        stagnantItems: const [],
        hasDeadStock: false,
        isUnavailable: true,
        cachedAt: summary.cachedAt,
        cacheScope: summary.cacheScope,
        isCoverageQualified: summary.isCoverageQualified,
      );
    }

    // Filter items exceeding inactivity threshold
    final qualifying = summary.items.where((item) {
      final inactivity = item.inactivityDays ?? item.ageDays;
      final matchesAge = inactivity >= thresholdDays;
      final matchesStock = item.qty > 0;
      final matchesCat =
          categoryFilter == 'All Categories' || item.category == categoryFilter;
      // Base confirmed inactivity on genuine movement evidence independently of receipt-age estimation.
      // An item has confirmed inactivity if it has genuine movement or receipt evidence (hasKnownInactivity).
      // Catalogue-created age without genuine movement or receipt history (hasKnownInactivity == false)
      // must NOT establish confirmed dead-stock classification.
      final hasConfirmedInactivity = item.hasKnownInactivity;
      return matchesAge && matchesStock && matchesCat && hasConfirmedInactivity;
    }).toList();

    int totalStagnantUnits = 0;
    int totalKnownValuationMinor = 0;
    int itemsMissingCostCount = 0;
    final Map<String, int> categoryStagnantUnits = {};

    final stagnantItems = qualifying.map((item) {
      totalStagnantUnits += item.qty;
      categoryStagnantUnits[item.category] =
          (categoryStagnantUnits[item.category] ?? 0) + item.qty;

      // Authoritative cost verification:
      // Must be positive integer cost_price_cents; retail fallback must NOT be used as cost.
      final bool hasKnownCost =
          item.costPriceCents != null &&
          item.costPriceCents! > 0 &&
          !item.isRetailPriceFallback;

      final int? unitCostMinor = hasKnownCost ? item.costPriceCents : null;
      final int? valuationMinor = hasKnownCost
          ? (item.qty * item.costPriceCents!)
          : null;

      if (hasKnownCost) {
        totalKnownValuationMinor += valuationMinor!;
      } else {
        itemsMissingCostCount++;
      }

      final inactivity = item.inactivityDays ?? item.ageDays;

      return DeadStockProductItem(
        productId: item.productId,
        variantId: item.variantId,
        name: item.name,
        sku: item.sku,
        category: item.category,
        ageDays: inactivity,
        onHandQty: item.qty,
        numericValue: hasKnownCost ? (valuationMinor! / 100.0) : 0.0,
        locationName: item.location,
        unitCostMinor: unitCostMinor,
        valuationMinor: valuationMinor,
        hasKnownCost: hasKnownCost,
        hasKnownAge: item.hasKnownAge,
        isAgeEstimated: item.isAgeEstimated,
        hasKnownInactivity: item.hasKnownInactivity,
        receiptAgeDays: item.receiptAgeDays,
        inactivityDays: item.inactivityDays,
      );
    }).toList();

    String periodTitle = 'Past $thresholdDays Days (Stagnant)';
    if (thresholdDays >= 180) {
      periodTitle = 'Past 180+ Days (Severe)';
    } else if (thresholdDays >= 120) {
      periodTitle = 'Past 120 Days (Critical)';
    } else if (thresholdDays <= 60) {
      periodTitle = 'Past 60 Days (Aging)';
    }

    final hasUnrecordedCosts = itemsMissingCostCount > 0;

    return DeadStockAnalysisModel(
      period: periodTitle,
      thresholdDays: thresholdDays,
      totalStagnantUnits: totalStagnantUnits,
      totalStagnantValue: totalKnownValuationMinor / 100.0,
      totalKnownValuationMinor: totalKnownValuationMinor,
      itemsMissingCostCount: itemsMissingCostCount,
      hasUnrecordedCosts: hasUnrecordedCosts,
      categoryStagnantUnits: categoryStagnantUnits,
      stagnantItems: stagnantItems,
      hasDeadStock: stagnantItems.isNotEmpty,
      cachedAt: summary.cachedAt,
      cacheScope: summary.cacheScope,
      isCoverageQualified: summary.isCoverageQualified,
    );
  }

  // --- Internal Query Helpers ---

  Future<List<WeeklyTopStyle>> _getTopStylesForPeriod({
    required String businessId,
    String? locationId,
    required InsightsReportingPeriod currentPeriod,
    List<Sale>? preloadedSales,
  }) async {
    final sales =
        preloadedSales ??
        await _getSalesForBusiness(
          businessId: businessId,
          locationId: locationId,
          fromInclusive: currentPeriod.previousPeriod.startInclusive,
          toExclusive: currentPeriod.endExclusive,
        );
    final Map<String, _StyleAcc> productAcc = {};

    // 1. Accumulate sales for current reporting window [startInclusive, endExclusive)
    for (final sale in sales) {
      if (!isEligibleSaleStatus(sale.status)) {
        continue;
      }
      final saleDate = sale.completedAt ?? sale.createdAt;
      if (saleDate == null) {
        // Undated sales must not be silently counted in dated reports
        continue;
      }
      if (!currentPeriod.contains(saleDate)) {
        continue;
      }

      for (final item in sale.items) {
        final key = item.productId ?? item.productNameSnapshot;
        final acc = productAcc.putIfAbsent(
          key,
          () => _StyleAcc(
            key: key,
            name: item.productNameSnapshot,
            sku: item.skuSnapshot,
          ),
        );
        acc.units += item.quantity;
        acc.revenueMinor += item.lineTotalMinor;
      }
    }

    // 2. Accumulate sales for prior comparable period of equal duration:
    // [prevStartInclusive, prevEndExclusive) where prevEndExclusive == currentPeriod.startInclusive
    final priorPeriod = currentPeriod.previousPeriod;
    final Map<String, int> priorProductUnits = {};
    bool hasPriorPeriodSales = false;

    for (final sale in sales) {
      if (!isEligibleSaleStatus(sale.status)) {
        continue;
      }
      final saleDate = sale.completedAt ?? sale.createdAt;
      if (saleDate == null) {
        // Undated sales must not be silently counted in dated reports
        continue;
      }
      if (!priorPeriod.contains(saleDate)) {
        continue;
      }

      hasPriorPeriodSales = true;
      for (final item in sale.items) {
        final key = item.productId ?? item.productNameSnapshot;
        priorProductUnits[key] = (priorProductUnits[key] ?? 0) + item.quantity;
      }
    }

    final sorted = productAcc.values.toList()
      ..sort((a, b) => b.revenueMinor.compareTo(a.revenueMinor));

    final result = <WeeklyTopStyle>[];
    for (int i = 0; i < sorted.length && i < 5; i++) {
      final s = sorted[i];

      StyleTrend trend;
      if (!hasPriorPeriodSales || !priorProductUnits.containsKey(s.key)) {
        trend = StyleTrend.unavailable;
      } else {
        final priorUnits = priorProductUnits[s.key]!;
        if (s.units > priorUnits) {
          trend = StyleTrend.up;
        } else if (s.units < priorUnits) {
          trend = StyleTrend.down;
        } else {
          trend = StyleTrend.unchanged;
        }
      }

      result.add(
        WeeklyTopStyle(
          rank: i + 1,
          name: s.name,
          sku: s.sku,
          unitsSold: s.units,
          revenueMinor: s.revenueMinor,
          trend: trend,
        ),
      );
    }
    return result;
  }

  Future<List<Sale>> _getSalesForBusiness({
    required String businessId,
    String? locationId,
    DateTime? fromInclusive,
    DateTime? toExclusive,
  }) async {
    // Check local testing cache first
    if (_localSalesCache.containsKey(businessId)) {
      var list = _localSalesCache[businessId]!;
      if (locationId != null && locationId.isNotEmpty && locationId != 'all') {
        list = list.where((s) => s.locationId == locationId).toList();
      }
      if (fromInclusive != null) {
        list = list.where((s) {
          final d = s.completedAt ?? s.createdAt;
          return d != null && !d.isBefore(fromInclusive);
        }).toList();
      }
      if (toExclusive != null) {
        list = list.where((s) {
          final d = s.completedAt ?? s.createdAt;
          return d != null && d.isBefore(toExclusive);
        }).toList();
      }
      return list;
    }

    final localRepoSales = SalesRepository.getLocalSalesForBusiness(businessId);
    final sb = _resolvedClient;

    // 2. Query remote Supabase
    if (sb != null) {
      const pageSize = 200;
      const maxPages = 50;
      int offset = 0;
      int pageCount = 0;
      final allSales = <Sale>[];
      bool hasMore = true;
      final requireCount =
          InsightsSnapshotStore.resolveCurrentPrincipalId(
            _resolveCallerPrincipal,
          ) !=
          null;
      int? expectedCount;

      while (hasMore && pageCount < maxPages) {
        pageCount++;
        var query = sb
            .from('sales')
            .select('*, sale_items(*)')
            .eq('business_id', businessId)
            .inFilter('status', [
              'completed',
              'partially_refunded',
              'refunded',
            ]);

        if (locationId != null &&
            locationId.isNotEmpty &&
            locationId != 'all') {
          query = query.eq('location_id', locationId);
        }

        if (fromInclusive != null && toExclusive != null) {
          final fromIso = fromInclusive.toUtc().toIso8601String();
          final toIso = toExclusive.toUtc().toIso8601String();
          query = query.or(
            'and(completed_at.gte.$fromIso,completed_at.lt.$toIso),and(completed_at.is.null,created_at.gte.$fromIso,created_at.lt.$toIso)',
          );
        } else if (fromInclusive != null) {
          final fromIso = fromInclusive.toUtc().toIso8601String();
          query = query.or(
            'completed_at.gte.$fromIso,and(completed_at.is.null,created_at.gte.$fromIso)',
          );
        } else if (toExclusive != null) {
          final toIso = toExclusive.toUtc().toIso8601String();
          query = query.or(
            'completed_at.lt.$toIso,and(completed_at.is.null,created_at.lt.$toIso)',
          );
        }

        final request = query
            .order('completed_at', ascending: false)
            .order('id', ascending: false)
            .range(offset, offset + pageSize - 1);

        final dynamic response = requireCount
            ? await request.count(CountOption.exact)
            : await request;
        final rows = requireCount ? response.data : response;
        if (requireCount) {
          final int count = response.count;
          if (expectedCount != null && expectedCount != count)
            throw StateError('Sales coverage changed during pagination');
          expectedCount = count;
          if (rows is! List ||
              rows.any(
                (row) =>
                    row is! Map ||
                    row['subtotal_minor'] is! int ||
                    row['tax_minor'] is! int ||
                    row['total_minor'] is! int ||
                    parseSnapshotDate(
                          row['completed_at'] ?? row['created_at'],
                        ) ==
                        null ||
                    row['sale_items'] is! List ||
                    (row['sale_items'] as List).any(
                      (line) => line is! Map || line['quantity'] is! int,
                    ),
              )) {
            throw StateError(
              'Incomplete sales input cannot qualify a report snapshot',
            );
          }
        }
        final list = (rows as List)
            .map((r) => Sale.fromJson(Map<String, dynamic>.from(r as Map)))
            .toList();

        allSales.addAll(list);
        if (requireCount) {
          if (allSales.length > expectedCount! ||
              (list.isEmpty && allSales.length < expectedCount)) {
            throw StateError('Incomplete sales coverage for reporting period');
          }
          hasMore = allSales.length < expectedCount;
          offset += list.length;
        } else if (list.length < pageSize) {
          hasMore = false;
        } else {
          offset += pageSize;
        }
      }

      if (hasMore) {
        throw StateError(
          'Pagination safety cap reached ($maxPages pages / ${maxPages * pageSize} records) while querying sales for business $businessId. '
          'Incomplete reporting data cannot be returned as complete.',
        );
      }

      // Merge and deduplicate remote sales with localRepoSales
      if (localRepoSales.isEmpty) {
        return allSales;
      }

      final Map<String, Sale> merged = {for (final s in allSales) s.id: s};

      for (final s in localRepoSales) {
        if (locationId != null &&
            locationId.isNotEmpty &&
            locationId != 'all') {
          if (s.locationId != locationId) continue;
        }
        final d = s.completedAt ?? s.createdAt;
        if (fromInclusive != null && (d == null || d.isBefore(fromInclusive)))
          continue;
        if (toExclusive != null && (d == null || !d.isBefore(toExclusive)))
          continue;

        merged.putIfAbsent(s.id, () => s);
      }

      return merged.values.toList();
    }

    // 3. Offline without Supabase client:
    // Non-empty local sales must not imply complete coverage.
    // Incomplete or unverified offline cache cannot be presented as an authoritative complete report.
    if (!isOfflineCoverageVerified(businessId)) {
      throw StateError(
        'Offline sales cache coverage is unknown or unverified for business $businessId. '
        'Incomplete or unverified offline cache cannot be presented as an authoritative complete report.',
      );
    }

    if (localRepoSales.isEmpty) {
      return const []; // Verified empty reporting period
    }

    var list = localRepoSales;
    if (locationId != null && locationId.isNotEmpty && locationId != 'all') {
      list = list.where((s) => s.locationId == locationId).toList();
    }
    if (fromInclusive != null) {
      list = list.where((s) {
        final d = s.completedAt ?? s.createdAt;
        return d != null && !d.isBefore(fromInclusive);
      }).toList();
    }
    if (toExclusive != null) {
      list = list.where((s) {
        final d = s.completedAt ?? s.createdAt;
        return d != null && d.isBefore(toExclusive);
      }).toList();
    }
    return list;
  }

  Future<List<SaleReturn>> _getReturnsForBusiness({
    required String businessId,
    String? locationId,
    DateTime? fromInclusive,
    DateTime? toExclusive,
  }) async {
    if (_localReturnsCache.containsKey(businessId)) {
      var list = _localReturnsCache[businessId]!;
      if (locationId != null && locationId.isNotEmpty && locationId != 'all') {
        for (final r in list) {
          final relId = r.reliableLocationId;
          if (relId == null) {
            throw StateError(
              'Cached return ${r.id} (${r.number}) lacks reliable location identity for requested location scope "$locationId". '
              'Refusing to include unverified return.',
            );
          }
        }
        list = list.where((r) => r.reliableLocationId == locationId).toList();
      }
      if (fromInclusive != null) {
        list = list.where((r) => !r.createdAt.isBefore(fromInclusive)).toList();
      }
      if (toExclusive != null) {
        list = list.where((r) => r.createdAt.isBefore(toExclusive)).toList();
      }
      return list;
    }

    final sb = _resolvedClient;
    if (sb != null) {
      const pageSize = 100;
      const maxPages = 50;
      int offset = 0;
      int pageCount = 0;
      final allReturns = <SaleReturn>[];
      bool hasMore = true;
      final requireCount =
          InsightsSnapshotStore.resolveCurrentPrincipalId(
            _resolveCallerPrincipal,
          ) !=
          null;
      int? expectedCount;

      while (hasMore && pageCount < maxPages) {
        pageCount++;
        var query = sb
            .from('sale_returns')
            .select(
              'id, sale_id, return_number, location_id, reason, '
              'refund_subtotal_minor, refund_tax_minor, refund_total_minor, '
              'refund_method, status, created_at, '
              'sales(sale_number, customers(name)), locations(name), '
              'sale_return_items(*, sale_items(*))',
            )
            .eq('business_id', businessId)
            .eq('status', 'completed');

        if (locationId != null &&
            locationId.isNotEmpty &&
            locationId != 'all') {
          query = query.eq('location_id', locationId);
        }

        if (fromInclusive != null) {
          query = query.gte(
            'created_at',
            fromInclusive.toUtc().toIso8601String(),
          );
        }
        if (toExclusive != null) {
          query = query.lt('created_at', toExclusive.toUtc().toIso8601String());
        }

        final request = query
            .order('created_at', ascending: false)
            .order('id', ascending: false)
            .range(offset, offset + pageSize - 1);

        final dynamic response = requireCount
            ? await request.count(CountOption.exact)
            : await request;
        final rows = requireCount ? response.data : response;
        if (requireCount) {
          final int count = response.count;
          if (expectedCount != null && expectedCount != count)
            throw StateError('Return coverage changed during pagination');
          expectedCount = count;
          if (rows is! List ||
              rows.any(
                (row) =>
                    row is! Map ||
                    row['refund_total_minor'] is! int ||
                    parseSnapshotDate(row['created_at']) == null ||
                    row['sale_return_items'] is! List,
              )) {
            throw StateError(
              'Incomplete return input cannot qualify a report snapshot',
            );
          }
        }
        final list = (rows as List).map((row) {
          final m = Map<String, dynamic>.from(row as Map);
          final saleMap = m['sales'] is Map ? m['sales'] as Map : null;
          final custMap = saleMap != null && saleMap['customers'] is Map
              ? saleMap['customers'] as Map
              : null;
          final locMap = m['locations'] is Map ? m['locations'] as Map : null;
          final refundTotal = (m['refund_total_minor'] as num?)?.toInt() ?? 0;
          final refundSubtotal = (m['refund_subtotal_minor'] as num?)?.toInt();
          final refundTax = (m['refund_tax_minor'] as num?)?.toInt();

          final linesRaw = m['sale_return_items'] as List? ?? [];
          final lines = linesRaw.map((lineJson) {
            return SaleReturnLine.fromJson(
              Map<String, dynamic>.from(lineJson as Map),
            );
          }).toList();

          return SaleReturn(
            id: m['id'] as String,
            saleId: (m['sale_id'] as String?) ?? '',
            number: (m['return_number'] as String?) ?? '',
            saleNumber: (saleMap?['sale_number'] as String?) ?? '',
            customer: (custMap?['name'] as String?) ?? 'Walk-in',
            location: (locMap?['name'] as String?) ?? 'Store',
            locationId: m['location_id'] as String?,
            createdAt:
                DateTime.tryParse(m['created_at'].toString())?.toLocal() ??
                DateTime.now(),
            status: (m['status'] as String?) ?? 'completed',
            reason: (m['reason'] as String?) ?? 'Customer Return',
            currencyCode: 'INR',
            totalMinor: refundTotal,
            subtotalMinor: refundSubtotal,
            taxMinor: refundTax,
            lines: lines,
          );
        }).toList();

        allReturns.addAll(list);
        if (requireCount) {
          if (allReturns.length > expectedCount! ||
              (list.isEmpty && allReturns.length < expectedCount)) {
            throw StateError('Incomplete return coverage for reporting period');
          }
          hasMore = allReturns.length < expectedCount;
          offset += list.length;
        } else if (list.length < pageSize) {
          hasMore = false;
        } else {
          offset += pageSize;
        }
      }

      if (hasMore) {
        throw StateError(
          'Pagination safety cap reached ($maxPages pages / ${maxPages * pageSize} records) while querying returns for business $businessId. '
          'Incomplete reporting data cannot be returned as complete.',
        );
      }
      return allReturns;
    }

    return await SalesRepository.instance.getSaleReturns(
      businessId: businessId,
      locationId: locationId,
    );
  }
}

class _StyleAcc {
  final String key;
  final String name;
  final String sku;
  int units = 0;
  int revenueMinor = 0;

  _StyleAcc({required this.key, required this.name, required this.sku});
}

class _ProductAcc {
  final String id;
  final String name;
  final String sku;
  final String category;
  int unitsSold = 0;
  int revenueMinor = 0;
  int? costMinor;
  bool hasMissingCost = false;
  bool isUnavailable = false;

  _ProductAcc({
    required this.id,
    required this.name,
    required this.sku,
    required this.category,
  });
}
