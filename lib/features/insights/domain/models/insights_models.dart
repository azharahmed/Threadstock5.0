import '../../../../core/money/money_minor.dart';
import 'insights_snapshot_validation.dart';

/// Single day bar point for Weekly Sales Summary.
class WeeklyDailyBar {
  final String day;
  final String dateIso;
  final int netSalesMinor;
  final int ordersCount;
  final double fraction; // Relative to peak in the week
  final bool isPeak;

  const WeeklyDailyBar({
    required this.day,
    required this.dateIso,
    required this.netSalesMinor,
    required this.ordersCount,
    required this.fraction,
    required this.isPeak,
  });

  Map<String, dynamic> toJson() => {
    'day': day,
    'dateIso': dateIso,
    'netSalesMinor': netSalesMinor,
    'ordersCount': ordersCount,
    'fraction': fraction,
    'isPeak': isPeak,
  };

  factory WeeklyDailyBar.fromJson(Map<String, dynamic> json) => WeeklyDailyBar(
    day: json['day'] as String? ?? '',
    dateIso: json['dateIso'] as String? ?? '',
    netSalesMinor: json['netSalesMinor'] as int? ?? 0,
    ordersCount: json['ordersCount'] as int? ?? 0,
    fraction: (json['fraction'] as num?)?.toDouble() ?? 0.0,
    isPeak: json['isPeak'] as bool? ?? false,
  );
}

/// Performance trend relative to an immediately preceding comparable period.
enum StyleTrend {
  /// Sales velocity increased compared to the previous period.
  up,

  /// Sales velocity decreased compared to the previous period.
  down,

  /// Sales velocity remained exactly identical between both periods (unchanged demand).
  unchanged,

  /// No prior comparison baseline exists for this style (e.g. brand new style or no prior period sales).
  unavailable,
}

/// Top performing style/product in a weekly cycle.
class WeeklyTopStyle {
  final int rank;
  final String name;
  final String sku;

  /// Gross units sold within the reporting window.
  final int unitsSold;

  /// Net revenue generated in minor currency units (e.g. paise).
  final int revenueMinor;

  /// Authoritative demand trend relative to the prior period.
  final StyleTrend trend;

  const WeeklyTopStyle({
    required this.rank,
    required this.name,
    required this.sku,
    required this.unitsSold,
    required this.revenueMinor,
    this.trend = StyleTrend.unavailable,
    bool? isTrendUp,
  }) : _isTrendUpOverride = isTrendUp;

  final bool? _isTrendUpOverride;

  /// Backward-compatible boolean getter:
  /// true if up, false if down, null if unchanged or unavailable.
  bool? get isTrendUp {
    if (_isTrendUpOverride != null) return _isTrendUpOverride;
    switch (trend) {
      case StyleTrend.up:
        return true;
      case StyleTrend.down:
        return false;
      case StyleTrend.unchanged:
      case StyleTrend.unavailable:
        return null;
    }
  }

  Map<String, dynamic> toJson() => {
    'rank': rank,
    'name': name,
    'sku': sku,
    'unitsSold': unitsSold,
    'revenueMinor': revenueMinor,
    'trend': trend.name,
  };

  factory WeeklyTopStyle.fromJson(Map<String, dynamic> json) {
    StyleTrend t = StyleTrend.unavailable;
    final tName = json['trend'] as String?;
    if (tName != null) {
      for (final val in StyleTrend.values) {
        if (val.name == tName) {
          t = val;
          break;
        }
      }
    }
    return WeeklyTopStyle(
      rank: json['rank'] as int? ?? 0,
      name: json['name'] as String? ?? '',
      sku: json['sku'] as String? ?? '',
      unitsSold: json['unitsSold'] as int? ?? 0,
      revenueMinor: json['revenueMinor'] as int? ?? 0,
      trend: t,
    );
  }
}

/// Complete aggregated weekly sales report model.
class WeeklySalesSummaryModel {
  final DateTime startDate;
  final DateTime endDate;
  final String locationId;
  final String locationName;
  final int netRevenueMinor;

  /// Gross units sold across all eligible sales (completed, partially_refunded, refunded) in the window.
  final int unitsSold;
  final int ordersCount;
  final int averageOrderValueMinor;
  final int onHandUnits;
  final List<WeeklyDailyBar> dailyBars;
  final List<WeeklyTopStyle> topStyles;
  final bool hasData;
  final String reportReference;
  final DateTime generatedAt;
  final String peakDayName;
  final int peakDayPercentage;
  final Duration timezoneOffset;
  final int refundTotalMinor;
  final DateTime? cachedAt;
  final String? cacheScope;
  final bool isCoverageQualified;

  const WeeklySalesSummaryModel({
    required this.startDate,
    required this.endDate,
    required this.locationId,
    required this.locationName,
    required this.netRevenueMinor,
    required this.unitsSold,
    required this.ordersCount,
    required this.averageOrderValueMinor,
    required this.onHandUnits,
    required this.dailyBars,
    required this.topStyles,
    required this.hasData,
    required this.reportReference,
    required this.generatedAt,
    this.peakDayName = 'None',
    this.peakDayPercentage = 0,
    this.timezoneOffset = Duration.zero,
    this.refundTotalMinor = 0,
    this.cachedAt,
    this.cacheScope,
    this.isCoverageQualified = true,
  });

  static WeeklySalesSummaryModel empty({
    required String locationName,
    String locationId = 'all',
    Duration timezoneOffset = Duration.zero,
  }) {
    final now = DateTime.now();
    return WeeklySalesSummaryModel(
      startDate: now.subtract(const Duration(days: 6)),
      endDate: now,
      locationId: locationId,
      locationName: locationName,
      netRevenueMinor: 0,
      unitsSold: 0,
      ordersCount: 0,
      averageOrderValueMinor: 0,
      onHandUnits: 0,
      dailyBars: const [],
      topStyles: const [],
      hasData: false,
      reportReference:
          'TS-REP-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}',
      generatedAt: now,
      timezoneOffset: timezoneOffset,
      refundTotalMinor: 0,
      cachedAt: null,
      cacheScope: null,
      isCoverageQualified: true,
    );
  }

  WeeklySalesSummaryModel copyWith({
    DateTime? startDate,
    DateTime? endDate,
    String? locationId,
    String? locationName,
    int? netRevenueMinor,
    int? unitsSold,
    int? ordersCount,
    int? averageOrderValueMinor,
    int? onHandUnits,
    List<WeeklyDailyBar>? dailyBars,
    List<WeeklyTopStyle>? topStyles,
    bool? hasData,
    String? reportReference,
    DateTime? generatedAt,
    String? peakDayName,
    int? peakDayPercentage,
    Duration? timezoneOffset,
    int? refundTotalMinor,
    DateTime? cachedAt,
    String? cacheScope,
    bool? isCoverageQualified,
  }) => WeeklySalesSummaryModel(
    startDate: startDate ?? this.startDate,
    endDate: endDate ?? this.endDate,
    locationId: locationId ?? this.locationId,
    locationName: locationName ?? this.locationName,
    netRevenueMinor: netRevenueMinor ?? this.netRevenueMinor,
    unitsSold: unitsSold ?? this.unitsSold,
    ordersCount: ordersCount ?? this.ordersCount,
    averageOrderValueMinor:
        averageOrderValueMinor ?? this.averageOrderValueMinor,
    onHandUnits: onHandUnits ?? this.onHandUnits,
    dailyBars: dailyBars ?? this.dailyBars,
    topStyles: topStyles ?? this.topStyles,
    hasData: hasData ?? this.hasData,
    reportReference: reportReference ?? this.reportReference,
    generatedAt: generatedAt ?? this.generatedAt,
    peakDayName: peakDayName ?? this.peakDayName,
    peakDayPercentage: peakDayPercentage ?? this.peakDayPercentage,
    timezoneOffset: timezoneOffset ?? this.timezoneOffset,
    refundTotalMinor: refundTotalMinor ?? this.refundTotalMinor,
    cachedAt: cachedAt ?? this.cachedAt,
    cacheScope: cacheScope ?? this.cacheScope,
    isCoverageQualified: isCoverageQualified ?? this.isCoverageQualified,
  );

  Map<String, dynamic> toJson() => {
    'startDate': startDate.toIso8601String(),
    'endDate': endDate.toIso8601String(),
    'locationId': locationId,
    'locationName': locationName,
    'netRevenueMinor': netRevenueMinor,
    'unitsSold': unitsSold,
    'ordersCount': ordersCount,
    'averageOrderValueMinor': averageOrderValueMinor,
    'onHandUnits': onHandUnits,
    'dailyBars': dailyBars.map((b) => b.toJson()).toList(),
    'topStyles': topStyles.map((s) => s.toJson()).toList(),
    'hasData': hasData,
    'reportReference': reportReference,
    'generatedAt': generatedAt.toIso8601String(),
    'peakDayName': peakDayName,
    'peakDayPercentage': peakDayPercentage,
    'timezoneOffsetMinutes': timezoneOffset.inMinutes,
    'refundTotalMinor': refundTotalMinor,
    if (cachedAt != null) 'cachedAt': cachedAt!.toIso8601String(),
    if (cacheScope != null) 'cacheScope': cacheScope,
    'isCoverageQualified': isCoverageQualified,
  };

  factory WeeklySalesSummaryModel.fromJson(Map<String, dynamic> json) {
    if (!validateInsightsPayload('weekly_sales', json))
      throw const FormatException(
        'Invalid WeeklySalesSummaryModel snapshot payload',
      );
    final bars =
        (json['dailyBars'] as List?)
            ?.cast<Map<String, dynamic>>()
            .map((b) => WeeklyDailyBar.fromJson(b))
            .toList() ??
        [];
    final styles =
        (json['topStyles'] as List?)
            ?.cast<Map<String, dynamic>>()
            .map((s) => WeeklyTopStyle.fromJson(s))
            .toList() ??
        [];

    final rawStart = json['startDate']?.toString();
    final rawEnd = json['endDate']?.toString();
    final rawGen = json['generatedAt']?.toString();
    final parsedStart = rawStart != null ? DateTime.tryParse(rawStart) : null;
    final parsedEnd = rawEnd != null ? DateTime.tryParse(rawEnd) : null;
    final parsedGen = rawGen != null ? DateTime.tryParse(rawGen) : null;
    if (parsedStart == null || parsedEnd == null || parsedGen == null) {
      throw const FormatException(
        'Missing or malformed date fields in WeeklySalesSummaryModel JSON',
      );
    }

    return WeeklySalesSummaryModel(
      startDate: parsedStart,
      endDate: parsedEnd,
      locationId: json['locationId'] as String? ?? 'all',
      locationName: json['locationName'] as String? ?? '',
      netRevenueMinor: json['netRevenueMinor'] as int? ?? 0,
      unitsSold: json['unitsSold'] as int? ?? 0,
      ordersCount: json['ordersCount'] as int? ?? 0,
      averageOrderValueMinor: json['averageOrderValueMinor'] as int? ?? 0,
      onHandUnits: json['onHandUnits'] as int? ?? 0,
      dailyBars: bars,
      topStyles: styles,
      hasData: json['hasData'] as bool? ?? false,
      reportReference: json['reportReference'] as String? ?? '',
      generatedAt: parsedGen,
      peakDayName: json['peakDayName'] as String? ?? 'None',
      peakDayPercentage: json['peakDayPercentage'] as int? ?? 0,
      timezoneOffset: Duration(
        minutes: json['timezoneOffsetMinutes'] as int? ?? 0,
      ),
      refundTotalMinor: json['refundTotalMinor'] as int? ?? 0,
      cachedAt: json['cachedAt'] != null
          ? DateTime.tryParse(json['cachedAt'].toString())
          : null,
      cacheScope: json['cacheScope'] as String?,
      isCoverageQualified: json['isCoverageQualified'] as bool? ?? true,
    );
  }
}

/// Comparative metrics for a single authorized location.
class LocationComparisonItem {
  final String id;
  final String name;
  final bool isPrimary;
  final int revenueMinor;
  final int unitsSold;
  final int ordersCount;
  final int stockValueMinor;
  final int stockUnits;
  final bool isStockAvailable;
  final double? avgMarginPercentage;

  const LocationComparisonItem({
    required this.id,
    required this.name,
    required this.isPrimary,
    required this.revenueMinor,
    required this.unitsSold,
    required this.ordersCount,
    required this.stockValueMinor,
    required this.stockUnits,
    this.isStockAvailable = true,
    this.avgMarginPercentage,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'isPrimary': isPrimary,
    'revenueMinor': revenueMinor,
    'unitsSold': unitsSold,
    'ordersCount': ordersCount,
    'stockValueMinor': stockValueMinor,
    'stockUnits': stockUnits,
    'isStockAvailable': isStockAvailable,
    if (avgMarginPercentage != null) 'avgMarginPercentage': avgMarginPercentage,
  };

  factory LocationComparisonItem.fromJson(Map<String, dynamic> json) =>
      LocationComparisonItem(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        isPrimary: json['isPrimary'] as bool? ?? false,
        revenueMinor: json['revenueMinor'] as int? ?? 0,
        unitsSold: json['unitsSold'] as int? ?? 0,
        ordersCount: json['ordersCount'] as int? ?? 0,
        stockValueMinor: json['stockValueMinor'] as int? ?? 0,
        stockUnits: json['stockUnits'] as int? ?? 0,
        isStockAvailable: json['isStockAvailable'] as bool? ?? true,
        avgMarginPercentage: (json['avgMarginPercentage'] as num?)?.toDouble(),
      );
}

/// Aggregated multi-location comparison model.
class LocationComparisonModel {
  final String period;
  final List<LocationComparisonItem> locations;
  final bool isSingleLocation;
  final bool hasData;
  final DateTime? cachedAt;
  final String? cacheScope;
  final bool isCoverageQualified;

  const LocationComparisonModel({
    required this.period,
    required this.locations,
    required this.isSingleLocation,
    required this.hasData,
    this.cachedAt,
    this.cacheScope,
    this.isCoverageQualified = true,
  });

  static const empty = LocationComparisonModel(
    period: 'Past 30 Days',
    locations: [],
    isSingleLocation: true,
    hasData: false,
    cachedAt: null,
    cacheScope: null,
    isCoverageQualified: true,
  );

  LocationComparisonModel copyWith({
    String? period,
    List<LocationComparisonItem>? locations,
    bool? isSingleLocation,
    bool? hasData,
    DateTime? cachedAt,
    String? cacheScope,
    bool? isCoverageQualified,
  }) => LocationComparisonModel(
    period: period ?? this.period,
    locations: locations ?? this.locations,
    isSingleLocation: isSingleLocation ?? this.isSingleLocation,
    hasData: hasData ?? this.hasData,
    cachedAt: cachedAt ?? this.cachedAt,
    cacheScope: cacheScope ?? this.cacheScope,
    isCoverageQualified: isCoverageQualified ?? this.isCoverageQualified,
  );

  Map<String, dynamic> toJson() => {
    'period': period,
    'locations': locations.map((l) => l.toJson()).toList(),
    'isSingleLocation': isSingleLocation,
    'hasData': hasData,
    if (cachedAt != null) 'cachedAt': cachedAt!.toIso8601String(),
    if (cacheScope != null) 'cacheScope': cacheScope,
    'isCoverageQualified': isCoverageQualified,
  };

  factory LocationComparisonModel.fromJson(Map<String, dynamic> json) {
    if (!validateInsightsPayload('location_comparison', json))
      throw const FormatException(
        'Invalid LocationComparisonModel snapshot payload',
      );
    final locs =
        (json['locations'] as List?)
            ?.cast<Map<String, dynamic>>()
            .map((l) => LocationComparisonItem.fromJson(l))
            .toList() ??
        [];

    return LocationComparisonModel(
      period: json['period'] as String? ?? 'Past 30 Days',
      locations: locs,
      isSingleLocation: json['isSingleLocation'] as bool? ?? true,
      hasData: json['hasData'] as bool? ?? false,
      cachedAt: json['cachedAt'] != null
          ? DateTime.tryParse(json['cachedAt'].toString())
          : null,
      cacheScope: json['cacheScope'] as String?,
      isCoverageQualified: json['isCoverageQualified'] as bool? ?? true,
    );
  }
}

/// Product-level profitability row.
class ProductProfitabilityItem {
  final String id;
  final String name;
  final String sku;
  final String category;
  final int unitsSold;
  final int revenueMinor;
  final int? costMinor;
  final double? marginPercentage;
  final bool isAvailable;

  const ProductProfitabilityItem({
    required this.id,
    required this.name,
    required this.sku,
    required this.category,
    required this.unitsSold,
    required this.revenueMinor,
    this.costMinor,
    this.marginPercentage,
    this.isAvailable = true,
  });

  /// Alias for product ID compatibility.
  String get productId => id;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'sku': sku,
    'category': category,
    'unitsSold': unitsSold,
    'revenueMinor': revenueMinor,
    if (costMinor != null) 'costMinor': costMinor,
    if (marginPercentage != null) 'marginPercentage': marginPercentage,
    'isAvailable': isAvailable,
  };

  factory ProductProfitabilityItem.fromJson(Map<String, dynamic> json) =>
      ProductProfitabilityItem(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        sku: json['sku'] as String? ?? '',
        category: json['category'] as String? ?? '',
        unitsSold: json['unitsSold'] as int? ?? 0,
        revenueMinor: json['revenueMinor'] as int? ?? 0,
        costMinor: json['costMinor'] as int?,
        marginPercentage: (json['marginPercentage'] as num?)?.toDouble(),
        isAvailable: json['isAvailable'] as bool? ?? true,
      );
}

/// Aggregated profitability analysis model.
class ProfitabilityAnalysisModel {
  final String period;
  final int netRevenueMinor;
  final int? cogsMinor; // null if cost unrecorded
  final int? grossProfitMinor; // null if cost unrecorded
  final double? marginPercentage; // null if cost unrecorded
  final bool hasMissingCostData;
  final int unrecordedCostItemsCount;
  final List<ProductProfitabilityItem> productBreakdown;
  final Map<String, double> categoryMargins;
  final bool hasData;
  final bool isProductBreakdownAvailable;
  final DateTime? cachedAt;
  final String? cacheScope;
  final bool isCoverageQualified;

  const ProfitabilityAnalysisModel({
    required this.period,
    required this.netRevenueMinor,
    this.cogsMinor,
    this.grossProfitMinor,
    this.marginPercentage,
    required this.hasMissingCostData,
    required this.unrecordedCostItemsCount,
    required this.productBreakdown,
    required this.categoryMargins,
    required this.hasData,
    this.isProductBreakdownAvailable = true,
    this.cachedAt,
    this.cacheScope,
    this.isCoverageQualified = true,
  });

  static const empty = ProfitabilityAnalysisModel(
    period: 'Past 30 Days',
    netRevenueMinor: 0,
    cogsMinor: null,
    grossProfitMinor: null,
    marginPercentage: null,
    hasMissingCostData: false,
    unrecordedCostItemsCount: 0,
    productBreakdown: [],
    categoryMargins: {},
    hasData: false,
    isProductBreakdownAvailable: true,
    cachedAt: null,
    cacheScope: null,
    isCoverageQualified: true,
  );

  ProfitabilityAnalysisModel copyWith({
    String? period,
    int? netRevenueMinor,
    int? cogsMinor,
    int? grossProfitMinor,
    double? marginPercentage,
    bool? hasMissingCostData,
    int? unrecordedCostItemsCount,
    List<ProductProfitabilityItem>? productBreakdown,
    Map<String, double>? categoryMargins,
    bool? hasData,
    bool? isProductBreakdownAvailable,
    DateTime? cachedAt,
    String? cacheScope,
    bool? isCoverageQualified,
  }) => ProfitabilityAnalysisModel(
    period: period ?? this.period,
    netRevenueMinor: netRevenueMinor ?? this.netRevenueMinor,
    cogsMinor: cogsMinor ?? this.cogsMinor,
    grossProfitMinor: grossProfitMinor ?? this.grossProfitMinor,
    marginPercentage: marginPercentage ?? this.marginPercentage,
    hasMissingCostData: hasMissingCostData ?? this.hasMissingCostData,
    unrecordedCostItemsCount:
        unrecordedCostItemsCount ?? this.unrecordedCostItemsCount,
    productBreakdown: productBreakdown ?? this.productBreakdown,
    categoryMargins: categoryMargins ?? this.categoryMargins,
    hasData: hasData ?? this.hasData,
    isProductBreakdownAvailable:
        isProductBreakdownAvailable ?? this.isProductBreakdownAvailable,
    cachedAt: cachedAt ?? this.cachedAt,
    cacheScope: cacheScope ?? this.cacheScope,
    isCoverageQualified: isCoverageQualified ?? this.isCoverageQualified,
  );

  Map<String, dynamic> toJson() => {
    'period': period,
    'netRevenueMinor': netRevenueMinor,
    if (cogsMinor != null) 'cogsMinor': cogsMinor,
    if (grossProfitMinor != null) 'grossProfitMinor': grossProfitMinor,
    if (marginPercentage != null) 'marginPercentage': marginPercentage,
    'hasMissingCostData': hasMissingCostData,
    'unrecordedCostItemsCount': unrecordedCostItemsCount,
    'productBreakdown': productBreakdown.map((p) => p.toJson()).toList(),
    'categoryMargins': categoryMargins,
    'hasData': hasData,
    'isProductBreakdownAvailable': isProductBreakdownAvailable,
    if (cachedAt != null) 'cachedAt': cachedAt!.toIso8601String(),
    if (cacheScope != null) 'cacheScope': cacheScope,
    'isCoverageQualified': isCoverageQualified,
  };

  factory ProfitabilityAnalysisModel.fromJson(Map<String, dynamic> json) {
    if (!validateInsightsPayload('profitability', json))
      throw const FormatException(
        'Invalid ProfitabilityAnalysisModel snapshot payload',
      );
    final products =
        (json['productBreakdown'] as List?)
            ?.cast<Map<String, dynamic>>()
            .map((p) => ProductProfitabilityItem.fromJson(p))
            .toList() ??
        [];
    final catMargins = <String, double>{};
    if (json['categoryMargins'] is Map) {
      (json['categoryMargins'] as Map).forEach((k, v) {
        if (v is num) catMargins[k.toString()] = v.toDouble();
      });
    }

    return ProfitabilityAnalysisModel(
      period: json['period'] as String? ?? 'Past 30 Days',
      netRevenueMinor: json['netRevenueMinor'] as int? ?? 0,
      cogsMinor: json['cogsMinor'] as int?,
      grossProfitMinor: json['grossProfitMinor'] as int?,
      marginPercentage: (json['marginPercentage'] as num?)?.toDouble(),
      hasMissingCostData: json['hasMissingCostData'] as bool? ?? false,
      unrecordedCostItemsCount: json['unrecordedCostItemsCount'] as int? ?? 0,
      productBreakdown: products,
      categoryMargins: catMargins,
      hasData: json['hasData'] as bool? ?? false,
      isProductBreakdownAvailable:
          json['isProductBreakdownAvailable'] as bool? ?? true,
      cachedAt: json['cachedAt'] != null
          ? DateTime.tryParse(json['cachedAt'].toString())
          : null,
      cacheScope: json['cacheScope'] as String?,
      isCoverageQualified: json['isCoverageQualified'] as bool? ?? true,
    );
  }
}

/// Individual item detected as stagnant dead stock.
class DeadStockProductItem {
  final String productId;
  final String variantId;
  final String name;
  final String sku;
  final String category;
  final int ageDays;
  final int onHandQty;
  final double numericValue;
  final String locationName;
  final int? unitCostMinor;
  final int? valuationMinor;
  final bool hasKnownCost;
  final bool hasKnownAge;
  final bool isAgeEstimated;
  final bool hasKnownInactivity;
  final int? receiptAgeDays;
  final int? inactivityDays;

  const DeadStockProductItem({
    required this.productId,
    required this.variantId,
    required this.name,
    required this.sku,
    required this.category,
    required this.ageDays,
    required this.onHandQty,
    required this.numericValue,
    required this.locationName,
    this.unitCostMinor,
    this.valuationMinor,
    this.hasKnownCost = true,
    this.hasKnownAge = true,
    this.isAgeEstimated = false,
    this.hasKnownInactivity = true,
    this.receiptAgeDays,
    this.inactivityDays,
  });

  /// Canonical exact integer valuation in minor currency units (paise/cents).
  int get effectiveValueMinor =>
      valuationMinor ?? MoneyMinor.fromMajor(numericValue);

  Map<String, dynamic> toJson() => {
    'productId': productId,
    'variantId': variantId,
    'name': name,
    'sku': sku,
    'category': category,
    'ageDays': ageDays,
    'onHandQty': onHandQty,
    'numericValue': numericValue,
    'locationName': locationName,
    if (unitCostMinor != null) 'unitCostMinor': unitCostMinor,
    if (valuationMinor != null) 'valuationMinor': valuationMinor,
    'hasKnownCost': hasKnownCost,
    'hasKnownAge': hasKnownAge,
    'isAgeEstimated': isAgeEstimated,
    'hasKnownInactivity': hasKnownInactivity,
    if (receiptAgeDays != null) 'receiptAgeDays': receiptAgeDays,
    if (inactivityDays != null) 'inactivityDays': inactivityDays,
  };

  factory DeadStockProductItem.fromJson(Map<String, dynamic> json) =>
      DeadStockProductItem(
        productId: json['productId'] as String? ?? '',
        variantId: json['variantId'] as String? ?? '',
        name: json['name'] as String? ?? '',
        sku: json['sku'] as String? ?? '',
        category: json['category'] as String? ?? '',
        ageDays: json['ageDays'] as int? ?? 0,
        onHandQty: json['onHandQty'] as int? ?? 0,
        numericValue: (json['numericValue'] as num?)?.toDouble() ?? 0.0,
        locationName: json['locationName'] as String? ?? '',
        unitCostMinor: json['unitCostMinor'] as int?,
        valuationMinor: json['valuationMinor'] as int?,
        hasKnownCost: json['hasKnownCost'] as bool? ?? true,
        hasKnownAge: json['hasKnownAge'] as bool? ?? true,
        isAgeEstimated: json['isAgeEstimated'] as bool? ?? false,
        hasKnownInactivity: json['hasKnownInactivity'] as bool? ?? true,
        receiptAgeDays: json['receiptAgeDays'] as int?,
        inactivityDays: json['inactivityDays'] as int?,
      );
}

/// Aggregated dead stock analysis model.
class DeadStockAnalysisModel {
  final String period;
  final int thresholdDays;
  final int totalStagnantUnits;
  final double totalStagnantValue;
  final int? totalKnownValuationMinor;
  final int itemsMissingCostCount;
  final bool hasUnrecordedCosts;
  final Map<String, int> categoryStagnantUnits;
  final List<DeadStockProductItem> stagnantItems;
  final bool hasDeadStock;
  final bool isUnavailable;
  final DateTime? cachedAt;
  final String? cacheScope;
  final bool isCoverageQualified;

  const DeadStockAnalysisModel({
    required this.period,
    required this.thresholdDays,
    required this.totalStagnantUnits,
    required this.totalStagnantValue,
    this.totalKnownValuationMinor,
    this.itemsMissingCostCount = 0,
    this.hasUnrecordedCosts = false,
    required this.categoryStagnantUnits,
    required this.stagnantItems,
    required this.hasDeadStock,
    this.isUnavailable = false,
    this.cachedAt,
    this.cacheScope,
    this.isCoverageQualified = true,
  });

  /// Canonical exact integer stagnant valuation in minor currency units (paise/cents).
  int get totalStagnantValueMinor =>
      totalKnownValuationMinor ?? MoneyMinor.fromMajor(totalStagnantValue);

  static const empty = DeadStockAnalysisModel(
    period: 'Past 90 Days (Stagnant)',
    thresholdDays: 90,
    totalStagnantUnits: 0,
    totalStagnantValue: 0.0,
    totalKnownValuationMinor: 0,
    itemsMissingCostCount: 0,
    hasUnrecordedCosts: false,
    categoryStagnantUnits: {},
    stagnantItems: [],
    hasDeadStock: false,
    isUnavailable: false,
    cachedAt: null,
    cacheScope: null,
    isCoverageQualified: true,
  );

  DeadStockAnalysisModel copyWith({
    String? period,
    int? thresholdDays,
    int? totalStagnantUnits,
    double? totalStagnantValue,
    int? totalKnownValuationMinor,
    int? itemsMissingCostCount,
    bool? hasUnrecordedCosts,
    Map<String, int>? categoryStagnantUnits,
    List<DeadStockProductItem>? stagnantItems,
    bool? hasDeadStock,
    bool? isUnavailable,
    DateTime? cachedAt,
    String? cacheScope,
    bool? isCoverageQualified,
  }) => DeadStockAnalysisModel(
    period: period ?? this.period,
    thresholdDays: thresholdDays ?? this.thresholdDays,
    totalStagnantUnits: totalStagnantUnits ?? this.totalStagnantUnits,
    totalStagnantValue: totalStagnantValue ?? this.totalStagnantValue,
    totalKnownValuationMinor:
        totalKnownValuationMinor ?? this.totalKnownValuationMinor,
    itemsMissingCostCount: itemsMissingCostCount ?? this.itemsMissingCostCount,
    hasUnrecordedCosts: hasUnrecordedCosts ?? this.hasUnrecordedCosts,
    categoryStagnantUnits: categoryStagnantUnits ?? this.categoryStagnantUnits,
    stagnantItems: stagnantItems ?? this.stagnantItems,
    hasDeadStock: hasDeadStock ?? this.hasDeadStock,
    isUnavailable: isUnavailable ?? this.isUnavailable,
    cachedAt: cachedAt ?? this.cachedAt,
    cacheScope: cacheScope ?? this.cacheScope,
    isCoverageQualified: isCoverageQualified ?? this.isCoverageQualified,
  );

  Map<String, dynamic> toJson() => {
    'period': period,
    'thresholdDays': thresholdDays,
    'totalStagnantUnits': totalStagnantUnits,
    'totalStagnantValue': totalStagnantValue,
    if (totalKnownValuationMinor != null)
      'totalKnownValuationMinor': totalKnownValuationMinor,
    'itemsMissingCostCount': itemsMissingCostCount,
    'hasUnrecordedCosts': hasUnrecordedCosts,
    'categoryStagnantUnits': categoryStagnantUnits,
    'stagnantItems': stagnantItems.map((i) => i.toJson()).toList(),
    'hasDeadStock': hasDeadStock,
    'isUnavailable': isUnavailable,
    if (cachedAt != null) 'cachedAt': cachedAt!.toIso8601String(),
    if (cacheScope != null) 'cacheScope': cacheScope,
    'isCoverageQualified': isCoverageQualified,
  };

  factory DeadStockAnalysisModel.fromJson(Map<String, dynamic> json) {
    if (!validateInsightsPayload('dead_stock', json))
      throw const FormatException(
        'Invalid DeadStockAnalysisModel snapshot payload',
      );
    final items =
        (json['stagnantItems'] as List?)
            ?.cast<Map<String, dynamic>>()
            .map((i) => DeadStockProductItem.fromJson(i))
            .toList() ??
        [];
    final catUnits = <String, int>{};
    if (json['categoryStagnantUnits'] is Map) {
      (json['categoryStagnantUnits'] as Map).forEach((k, v) {
        if (v is num) catUnits[k.toString()] = v.toInt();
      });
    }

    return DeadStockAnalysisModel(
      period: json['period'] as String? ?? 'Past 90 Days (Stagnant)',
      thresholdDays: json['thresholdDays'] as int? ?? 90,
      totalStagnantUnits: json['totalStagnantUnits'] as int? ?? 0,
      totalStagnantValue:
          (json['totalStagnantValue'] as num?)?.toDouble() ?? 0.0,
      totalKnownValuationMinor: json['totalKnownValuationMinor'] as int?,
      itemsMissingCostCount: json['itemsMissingCostCount'] as int? ?? 0,
      hasUnrecordedCosts: json['hasUnrecordedCosts'] as bool? ?? false,
      categoryStagnantUnits: catUnits,
      stagnantItems: items,
      hasDeadStock: json['hasDeadStock'] as bool? ?? false,
      isUnavailable: json['isUnavailable'] as bool? ?? false,
      cachedAt: json['cachedAt'] != null
          ? DateTime.tryParse(json['cachedAt'].toString())
          : null,
      cacheScope: json['cacheScope'] as String?,
      isCoverageQualified: json['isCoverageQualified'] as bool? ?? true,
    );
  }
}
