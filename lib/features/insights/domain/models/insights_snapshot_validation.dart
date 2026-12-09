/// Strict snapshot parsing shared by the disk store and report restoration.
/// Dates are checked before DateTime.parse because it normalizes invalid days.
DateTime? parseSnapshotDate(Object? value) {
  if (value is! String) return null;
  final m = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})(?:T(\d{2}):(\d{2}):(\d{2})(?:\.\d{1,6})?(?:Z|([+-])(\d{2}):(\d{2}))?)?$',
  ).firstMatch(value);
  if (m == null) return null;
  final y = int.parse(m[1]!);
  final month = int.parse(m[2]!);
  final day = int.parse(m[3]!);
  final date = DateTime.utc(y, month, day);
  if (date.year != y || date.month != month || date.day != day) return null;
  if (m[4] != null &&
      (int.parse(m[4]!) > 23 ||
          int.parse(m[5]!) > 59 ||
          int.parse(m[6]!) > 59)) {
    return null;
  }
  if (m[7] != null) {
    final hours = int.parse(m[8]!);
    final minutes = int.parse(m[9]!);
    if (hours > 14 || minutes > 59 || (hours == 14 && minutes != 0))
      return null;
  }
  // A report day is a calendar label, not midnight in the device timezone.
  return value.length == 10 ? date : DateTime.tryParse(value);
}

String? normalizeSnapshotLocation(String? value) {
  final normalized = value?.trim();
  return normalized == null ||
          normalized.isEmpty ||
          normalized.toLowerCase() == 'all'
      ? null
      : normalized;
}

bool _strings(Map p, List<String> fields, {bool nonEmpty = false}) =>
    fields.every(
      (k) =>
          p[k] is String && (!nonEmpty || (p[k] as String).trim().isNotEmpty),
    );
bool _ints(Map p, List<String> fields, {bool nonNegative = false}) =>
    fields.every((k) => p[k] is int && (!nonNegative || (p[k] as int) >= 0));
bool _bools(Map p, List<String> fields) => fields.every((k) => p[k] is bool);
bool _number(Object? n) => n is num && n.isFinite;
bool _optionalNumber(Map p, String field, {bool integer = false}) =>
    p[field] == null || (integer ? p[field] is int : _number(p[field]));
bool _rows(Object? rows, bool Function(Map) validate) =>
    rows is List && rows.every((row) => row is Map && validate(row));
bool _numericMap(Object? map, {bool integer = false}) =>
    map is Map &&
    map.entries.every(
      (e) => e.key is String && (integer ? e.value is int : _number(e.value)),
    );
bool _optionalStrings(Map p, List<String> fields) =>
    fields.every((k) => p[k] == null || p[k] is String);
bool _optionalDates(Map p, List<String> fields) =>
    fields.every((k) => p[k] == null || parseSnapshotDate(p[k]) != null);

bool hasCompleteWeeklyDays(DateTime start, DateTime end, List<dynamic> bars) {
  if (end.difference(start) != const Duration(days: 6) || bars.length != 7)
    return false;
  final dates = <DateTime>{};
  for (final bar in bars) {
    if (bar is! Map) return false;
    final date = parseSnapshotDate(bar['dateIso']);
    if (date == null ||
        date.isBefore(start) ||
        date.isAfter(end) ||
        !dates.add(date.toUtc()))
      return false;
  }
  return List.generate(
    7,
    (i) => start.toUtc().add(Duration(days: i)),
  ).every(dates.contains);
}

/// This validates every field consumed by fromJson. Optional metrics retain
/// null/unknown values, and financial values may be negative where contracted.
bool validateInsightsPayload(String report, Map<String, dynamic> p) {
  if (!_optionalDates(p, ['cachedAt']) || !_optionalStrings(p, ['cacheScope']))
    return false;
  switch (report) {
    case 'weekly_sales':
      if (parseSnapshotDate(p['startDate']) == null ||
          parseSnapshotDate(p['endDate']) == null ||
          parseSnapshotDate(p['generatedAt']) == null ||
          !_strings(p, ['locationId', 'locationName', 'reportReference']) ||
          !_optionalStrings(p, ['peakDayName']) ||
          !_ints(p, [
            'netRevenueMinor',
            'averageOrderValueMinor',
            'timezoneOffsetMinutes',
          ]) ||
          !_ints(p, [
            'unitsSold',
            'ordersCount',
            'onHandUnits',
            'refundTotalMinor',
          ], nonNegative: true) ||
          !_optionalNumber(p, 'peakDayPercentage', integer: true) ||
          (p['peakDayPercentage'] != null &&
              (p['peakDayPercentage'] as int) < 0) ||
          !_bools(p, ['hasData', 'isCoverageQualified']))
        return false;
      if (!_rows(
        p['dailyBars'],
        (b) =>
            _strings(b, ['day'], nonEmpty: true) &&
            parseSnapshotDate(b['dateIso']) != null &&
            _ints(b, ['netSalesMinor']) &&
            _ints(b, ['ordersCount'], nonNegative: true) &&
            _number(b['fraction']) &&
            b['fraction'] >= 0 &&
            b['fraction'] <= 1 &&
            _bools(b, ['isPeak']),
      ))
        return false;
      return _rows(
        p['topStyles'],
        (s) =>
            _ints(s, ['rank'], nonNegative: true) &&
            s['rank'] > 0 &&
            _strings(s, ['name', 'trend'], nonEmpty: true) &&
            ['up', 'down', 'unchanged', 'unavailable'].contains(s['trend']) &&
            _ints(s, ['unitsSold'], nonNegative: true) &&
            _ints(s, ['revenueMinor']) &&
            _strings(s, ['sku']),
      );
    case 'location_comparison':
      return _strings(p, ['period'], nonEmpty: true) &&
          _bools(p, ['isSingleLocation', 'hasData', 'isCoverageQualified']) &&
          _rows(
            p['locations'],
            (l) =>
                _strings(l, ['id', 'name'], nonEmpty: true) &&
                _bools(l, ['isPrimary']) &&
                (l['isStockAvailable'] == null || l['isStockAvailable'] is bool) &&
                _ints(l, ['revenueMinor']) &&
                _ints(l, [
                  'unitsSold',
                  'ordersCount',
                  'stockValueMinor',
                  'stockUnits',
                ], nonNegative: true) &&
                _optionalNumber(l, 'avgMarginPercentage'),
          );
    case 'profitability':
      return _strings(p, ['period'], nonEmpty: true) &&
          _ints(p, ['netRevenueMinor']) &&
          _optionalNumber(p, 'cogsMinor', integer: true) &&
          _optionalNumber(p, 'grossProfitMinor', integer: true) &&
          _optionalNumber(p, 'marginPercentage') &&
          _bools(p, [
            'hasMissingCostData',
            'hasData',
            'isProductBreakdownAvailable',
            'isCoverageQualified',
          ]) &&
          _ints(p, ['unrecordedCostItemsCount'], nonNegative: true) &&
          _numericMap(p['categoryMargins']) &&
          _rows(
            p['productBreakdown'],
            (r) =>
                _strings(r, ['id', 'name', 'sku', 'category']) &&
                _ints(r, ['unitsSold', 'revenueMinor']) &&
                _optionalNumber(r, 'costMinor', integer: true) &&
                _optionalNumber(r, 'marginPercentage') &&
                _bools(r, ['isAvailable']),
          );
    case 'dead_stock':
      if (p.containsKey('items')) {
        return _ints(p, ['totalUnits'], nonNegative: true) &&
            _rows(
              p['items'],
              (r) =>
                  _strings(r, [
                    'productId',
                    'variantId',
                    'name',
                    'sku',
                    'category',
                    'valueFormatted',
                    'location',
                    'riskLevel',
                    'monthlyCarryingCost',
                    'aiSuggestion',
                  ]) &&
                  _ints(r, ['ageDays', 'qty'], nonNegative: true) &&
                  _number(r['numericValue']) &&
                  r['numericValue'] >= 0 &&
                  _bools(r, [
                    'hasKnownInactivity',
                    'hasKnownAge',
                    'isRetailPriceFallback',
                    'hasCostPrice',
                    'isAgeEstimated',
                  ]) &&
                  [
                    'receiptAgeDays',
                    'inactivityDays',
                    'costPriceCents',
                    'retailPriceCents',
                  ].every(
                    (k) =>
                        _optionalNumber(r, k, integer: true) &&
                        (r[k] == null || r[k] >= 0),
                  ) &&
                  _optionalDates(r, ['stockInDate', 'lastMovementDate']) &&
                  _optionalStrings(r, [
                    'color',
                    'size',
                    'material',
                    'imagePath',
                    'damageStatus',
                  ]),
            ) &&
            (p['items'] as List).fold<int>(
                  0,
                  (sum, r) => sum + (r['qty'] as int),
                ) ==
                p['totalUnits'];
      }
      return _strings(p, ['period'], nonEmpty: true) &&
          _ints(p, [
            'thresholdDays',
            'totalStagnantUnits',
            'itemsMissingCostCount',
          ], nonNegative: true) &&
          _number(p['totalStagnantValue']) &&
          p['totalStagnantValue'] >= 0 &&
          _optionalNumber(p, 'totalKnownValuationMinor', integer: true) &&
          _bools(p, [
            'hasUnrecordedCosts',
            'hasDeadStock',
            'isUnavailable',
            'isCoverageQualified',
          ]) &&
          p['isUnavailable'] == false &&
          _numericMap(p['categoryStagnantUnits'], integer: true) &&
          _rows(
            p['stagnantItems'],
            (r) =>
                _strings(r, [
                  'productId',
                  'variantId',
                  'name',
                  'sku',
                  'category',
                  'locationName',
                ]) &&
                _ints(r, ['ageDays', 'onHandQty'], nonNegative: true) &&
                _number(r['numericValue']) &&
                r['numericValue'] >= 0 &&
                [
                  'unitCostMinor',
                  'valuationMinor',
                  'receiptAgeDays',
                  'inactivityDays',
                ].every((k) => _optionalNumber(r, k, integer: true)) &&
                _bools(r, [
                  'hasKnownCost',
                  'hasKnownAge',
                  'isAgeEstimated',
                  'hasKnownInactivity',
                ]),
          );
    case 'demand_forecast':
      return _ints(p, [
            'productsCount',
            'variantsCount',
            'locationsCount',
            'inventoryBalancesCount',
            'ledgerRowsCount',
            'demandObservationsCount',
            'distinctDaysCount',
          ], nonNegative: true) &&
          p['productsCount'] >= 3 &&
          p['variantsCount'] > 0 &&
          p['locationsCount'] > 0 &&
          p['inventoryBalancesCount'] > 0 &&
          p['demandObservationsCount'] >= 14 &&
          p['distinctDaysCount'] >= 7 &&
          _strings(p, [
            'forecastedSales',
            'recommendedOrders',
            'highRiskSkus',
            'aiInsight',
          ]) &&
          _rows(
            p['productsRequiringAttention'],
            (r) =>
                _strings(r, [
                  'name',
                  'sku',
                  'currentStock',
                  'forecastDemand',
                  'incoming',
                  'coverage',
                  'riskLevel',
                  'suggestedAction',
                ]) &&
                _optionalStrings(r, ['imageAsset']),
          );
    default:
      return false;
  }
}
