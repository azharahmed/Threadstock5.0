import 'sale_return.dart';

class SalesDailyTrendPoint {
  final String date;
  final String fullDate;
  final int grossSalesMinor;
  final int returnsSubtotalMinor;
  final int netSalesMinor;
  final int taxMinor;
  final int refundedTaxMinor;
  final int totalCollectedMinor;
  final int refundTotalMinor;
  final int netCollectedMinor;
  final int ordersCount;
  final int returnsCount;
  final int amountCents;
  final double amount;

  const SalesDailyTrendPoint({
    required this.date,
    required this.fullDate,
    required this.grossSalesMinor,
    required this.returnsSubtotalMinor,
    required this.netSalesMinor,
    required this.taxMinor,
    required this.refundedTaxMinor,
    required this.totalCollectedMinor,
    required this.refundTotalMinor,
    required this.netCollectedMinor,
    this.ordersCount = 0,
    this.returnsCount = 0,
    required this.amountCents,
    required this.amount,
  });

  factory SalesDailyTrendPoint.fromJson(Map<String, dynamic> json) {
    final netSales = (json['net_sales_minor'] as num?)?.toInt() ?? 0;
    final gross = (json['gross_sales_minor'] as num?)?.toInt() ?? 0;
    final retSubtotal = (json['returns_subtotal_minor'] as num?)?.toInt() ?? 0;
    final tax =
        (json['tax_minor'] as num?)?.toInt() ??
        (json['tax_collected_minor'] as num?)?.toInt() ??
        0;
    final refundedTax =
        (json['refunded_tax_minor'] as num?)?.toInt() ??
        (json['tax_refunded_minor'] as num?)?.toInt() ??
        0;
    final collected =
        (json['total_collected_minor'] as num?)?.toInt() ??
        (json['gross_collected_minor'] as num?)?.toInt() ??
        0;
    final refundTotal = (json['refund_total_minor'] as num?)?.toInt() ?? 0;
    final netCollected =
        (json['net_collected_minor'] as num?)?.toInt() ??
        (collected - refundTotal);
    final orders =
        (json['orders_count'] as num?)?.toInt() ??
        (json['orders'] as num?)?.toInt() ??
        (json['order_count'] as num?)?.toInt() ??
        0;
    final returns =
        (json['returns_count'] as num?)?.toInt() ??
        (json['returns'] as num?)?.toInt() ??
        (json['return_count'] as num?)?.toInt() ??
        0;

    return SalesDailyTrendPoint(
      date: json['date'] as String? ?? '',
      fullDate:
          json['fullDate'] as String? ??
          json['full_date'] as String? ??
          json['bucket_date'] as String? ??
          '',
      grossSalesMinor: gross,
      returnsSubtotalMinor: retSubtotal,
      netSalesMinor: netSales,
      taxMinor: tax,
      refundedTaxMinor: refundedTax,
      totalCollectedMinor: collected,
      refundTotalMinor: refundTotal,
      netCollectedMinor: netCollected,
      ordersCount: orders,
      returnsCount: returns,
      amountCents: (json['amountCents'] as num?)?.toInt() ?? netSales,
      amount: (json['amount'] as num?)?.toDouble() ?? (netSales / 100.0),
    );
  }

  Map<String, dynamic> toMap() => {
    'date': date,
    'fullDate': fullDate,
    'gross_sales_minor': grossSalesMinor,
    'returns_subtotal_minor': returnsSubtotalMinor,
    'net_sales_minor': netSalesMinor,
    'tax_minor': taxMinor,
    'refunded_tax_minor': refundedTaxMinor,
    'total_collected_minor': totalCollectedMinor,
    'refund_total_minor': refundTotalMinor,
    'net_collected_minor': netCollectedMinor,
    'orders_count': ordersCount,
    'returns_count': returnsCount,
    'orders': ordersCount,
    'returns': returnsCount,
    'amountCents': amountCents,
    'amount': amount,
  };
}

class SalesOverviewMetrics {
  final int grossSalesMinor; // Merchandise sales before returns, excluding tax
  final int returnsSubtotalMinor; // Refunded merchandise subtotal
  final int netSalesMinor; // Gross Sales - Returns
  final int taxMinor; // Tax collected
  final int refundedTaxMinor; // Tax refunded
  final int grossChargedMinor; // Sale total including tax
  final int refundTotalMinor; // Refund total including refunded tax
  final int netCollectedMinor; // Gross charged - Refund total
  final int ordersCount; // Count of completed orders today
  final int returnsTodayCount; // Count of completed returns today
  final int aovMinor; // Average Order Value (gross charged / ordersCount)
  final List<SalesDailyTrendPoint> dailyTrend;
  final ReturnAccountingStatus accountingStatus;
  final bool hasAccountingAnomaly;
  final List<String> diagnosticWarnings;

  const SalesOverviewMetrics({
    this.grossSalesMinor = 0,
    this.returnsSubtotalMinor = 0,
    this.netSalesMinor = 0,
    this.taxMinor = 0,
    this.refundedTaxMinor = 0,
    this.grossChargedMinor = 0,
    this.refundTotalMinor = 0,
    this.netCollectedMinor = 0,
    this.ordersCount = 0,
    this.returnsTodayCount = 0,
    this.aovMinor = 0,
    this.dailyTrend = const [],
    this.accountingStatus = ReturnAccountingStatus.verified,
    this.hasAccountingAnomaly = false,
    this.diagnosticWarnings = const [],
  });

  static const empty = SalesOverviewMetrics();

  factory SalesOverviewMetrics.fromJson(Map<String, dynamic> json) {
    final today = json['today'] is Map
        ? Map<String, dynamic>.from(json['today'] as Map)
        : json;

    final trendList =
        (json['chart'] ?? json['daily_trend']) as List<dynamic>? ?? const [];

    final rawStatus = today['accounting_status'] ?? json['accounting_status'];
    final status = rawStatus != null
        ? ReturnAccountingStatus.values.firstWhere(
            (s) => s.name == rawStatus.toString(),
            orElse: () => ReturnAccountingStatus.verified,
          )
        : ((today['has_accounting_anomaly'] == true ||
                json['has_accounting_anomaly'] == true)
            ? ReturnAccountingStatus.discrepancy
            : ReturnAccountingStatus.verified);

    final rawWarnings =
        today['diagnostic_warnings'] ?? json['diagnostic_warnings'];
    final warnings = rawWarnings is List
        ? rawWarnings.map((e) => e.toString()).toList()
        : const <String>[];

    return SalesOverviewMetrics(
      grossSalesMinor: (today['gross_sales_minor'] as num?)?.toInt() ?? 0,
      returnsSubtotalMinor:
          (today['returns_subtotal_minor'] as num?)?.toInt() ?? 0,
      netSalesMinor: (today['net_sales_minor'] as num?)?.toInt() ?? 0,
      taxMinor: (today['tax_minor'] as num?)?.toInt() ?? 0,
      refundedTaxMinor: (today['refunded_tax_minor'] as num?)?.toInt() ?? 0,
      grossChargedMinor: (today['gross_charged_minor'] as num?)?.toInt() ??
          (today['total_collected_minor'] as num?)?.toInt() ??
          (today['gross_collected_minor'] as num?)?.toInt() ??
          0,
      refundTotalMinor: (today['refund_total_minor'] as num?)?.toInt() ?? 0,
      netCollectedMinor: (today['net_collected_minor'] as num?)?.toInt() ?? 0,
      ordersCount: (today['orders_count'] as num?)?.toInt() ??
          (today['order_count'] as num?)?.toInt() ??
          0,
      returnsTodayCount:
          (today['returns_count'] as num?)?.toInt() ??
          (today['returns_today_count'] as num?)?.toInt() ??
          (today['return_count'] as num?)?.toInt() ??
          0,
      aovMinor: (today['aov_minor'] as num?)?.toInt() ??
          (today['average_order_value_minor'] as num?)?.toInt() ??
          ((((today['orders_count'] as num?)?.toInt() ?? (today['order_count'] as num?)?.toInt() ?? 0) > 0)
              ? (((today['gross_charged_minor'] as num?)?.toInt() ??
                      (today['total_collected_minor'] as num?)?.toInt() ??
                      (today['gross_collected_minor'] as num?)?.toInt() ??
                      0) /
                  ((today['orders_count'] as num?)?.toInt() ?? (today['order_count'] as num?)?.toInt() ?? 1))
                  .round()
              : 0),
      dailyTrend: trendList
          .whereType<Map>()
          .map(
            (item) =>
                SalesDailyTrendPoint.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(),
      accountingStatus: status,
      hasAccountingAnomaly:
          today['has_accounting_anomaly'] == true ||
          json['has_accounting_anomaly'] == true ||
          status == ReturnAccountingStatus.discrepancy,
      diagnosticWarnings: warnings,
    );
  }
}
