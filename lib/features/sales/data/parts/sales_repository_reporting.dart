part of '../sales_repository.dart';

extension SalesRepositoryReporting on SalesRepository {
  /// Canonical unified stream of completed sales and returns transactions.
  /// Combines sale events (positive amount, quantity-derived lifecycle status)
  /// and return events (negative refund total, item resolved via sale_item_id)
  /// in a single chronological timeline ordered by event_at DESC.
  Future<List<SalesTransactionRow>> getSalesTransactions({
    required String businessId,
    String? locationId,
    String transactionType = 'all', // 'all', 'sale', 'return'
    String search = '',
    int limit = 50,
    int offset = 0,
  }) async {
    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      if (businessId.isEmpty || businessId == 'null') {
        throw ArgumentError('business_id is required in authenticated session');
      }
    }
    if (sb != null &&
        sb.auth.currentUser != null &&
        !businessId.startsWith('biz_') &&
        !businessId.startsWith('biz-')) {
      try {
        final response = await sb.rpc(
          'get_sales_transactions',
          params: {
            'payload': {
              'business_id': businessId,
              if (locationId != null &&
                  locationId.isNotEmpty &&
                  locationId != 'all')
                'location_id': locationId,
              'transaction_type': transactionType,
              'search': search,
              'limit': limit,
              'offset': offset,
            },
          },
        );
        if (response is Map && response['transactions'] is List) {
          final list = (response['transactions'] as List)
              .map(
                (row) => SalesTransactionRow.fromJson(
                  Map<String, dynamic>.from(row as Map),
                ),
              )
              .toList();
          return list;
        }
      } catch (e) {
        if (SalesRepository._isAuthorizationError(e)) {
          debugPrint(
            '[SalesRepository] Remote get_sales_transactions authorization rejected: $e',
          );
          rethrow;
        }
        debugPrint(
          '[SalesRepository] Remote get_sales_transactions RPC fallback: $e',
        );
        rethrow;
      }
    }

    // In-memory / Fallback synthesis:
    // Builds canonical unified stream of sales and returns using the exact same server rules.
    return _buildLocalSalesTransactions(
      businessId: businessId,
      locationId: locationId,
      transactionType: transactionType,
      search: search,
      limit: limit,
      offset: offset,
    );
  }

  List<SalesTransactionRow> _buildLocalSalesTransactions({
    required String businessId,
    String? locationId,
    String transactionType = 'all',
    String search = '',
    int limit = 50,
    int offset = 0,
  }) {
    final allRows = <SalesTransactionRow>[];
    final localSales = SalesRepository._localSales
        .where((s) => s.businessId == businessId || businessId.isEmpty)
        .where(
          (s) =>
              locationId == null ||
              locationId == 'all' ||
              s.locationId == locationId,
        )
        .where(
          (s) => [
            'completed',
            'partially_refunded',
            'refunded',
          ].contains(s.status),
        )
        .toList();

    final localReturns = SalesRepository._localSaleReturns
        .where((r) => r.status == 'completed')
        .toList();

    // 1. Sale rows (if transactionType is 'all' or 'sale')
    if (transactionType == 'all' || transactionType == 'sale') {
      for (final s in localSales) {
        final matchedReturns = localReturns
            .where(
              (r) =>
                  (r.saleId == s.id || r.saleNumber == s.saleNumber) &&
                  r.status == 'completed',
            )
            .toList();
        final returnedTotalMinor = matchedReturns.fold<int>(
          0,
          (sum, r) => sum + r.totalMinor,
        );
        final returnedQty = matchedReturns.fold<int>(
          0,
          (sum, r) => sum + r.quantity,
        );
        final purchasedQty = s.items.fold<int>(
          0,
          (sum, it) => sum + it.quantity,
        );

        final derivedStatus = deriveSaleLifecycleStatus(
          rawSaleStatus: s.status,
          totalPurchasedQty: purchasedQty,
          totalReturnedQty: returnedQty,
          returnedAmountMinor: returnedTotalMinor,
        );

        final firstItem = s.items.isNotEmpty ? s.items.first : null;
        final payments = s.payments.map((p) => p.toJson()).toList();
        final items = s.items.map((i) => i.toJson()).toList();

        allRows.add(
          SalesTransactionRow(
            transactionId: 'sale_${s.id}',
            type: SalesTransactionType.sale,
            saleId: s.id,
            saleNumber: s.saleNumber,
            businessId: s.businessId,
            locationId: s.locationId,
            locationName: s.locationName ?? 'Main Store',
            customerId: s.customerId,
            customerName: s.customerName ?? 'Walk-in',
            customerPhone: s.customerPhone,
            paymentMethod: s.payments.isNotEmpty
                ? s.payments.first.paymentMethod
                : 'Cash',
            eventAt: s.completedAt ?? s.createdAt ?? DateTime.now(),
            originalTotalMinor: s.totalMinor,
            transactionAmountMinor: s.totalMinor, // Positive
            returnedTotalMinor: returnedTotalMinor,
            purchasedQuantity: purchasedQty,
            returnedQuantity: returnedQty,
            displayStatus: derivedStatus,
            productPreview: firstItem?.productNameSnapshot,
            variantPreview:
                firstItem?.variantTitleSnapshot ?? firstItem?.skuSnapshot,
            skuPreview: firstItem?.skuSnapshot,
            imageUrl: null,
            additionalItemCount: s.items.length > 1 ? s.items.length - 1 : 0,
            items: items,
            payments: payments,
          ),
        );
      }
    }

    // 2. Return rows (if transactionType is 'all' or 'return')
    if (transactionType == 'all' || transactionType == 'return') {
      for (final r in localReturns) {
        Sale? origSale;
        try {
          origSale = localSales.firstWhere(
            (s) => s.id == r.saleId || s.saleNumber == r.saleNumber,
          );
        } catch (_) {
          try {
            origSale = SalesRepository._localSales.firstWhere(
              (s) => s.id == r.saleId || s.saleNumber == r.saleNumber,
            );
          } catch (error, stackTrace) {
            AppLogger.swallowed('SalesRepository', 'Handled exception in rows', error, stackTrace);
          }
        }

        if (locationId != null &&
            locationId != 'all' &&
            origSale != null &&
            origSale.locationId != locationId) {
          continue;
        }

        String? productPreview;
        String? variantPreview;
        String? skuPreview;
        int returnedQty = r.quantity;

        if (r.lines.isNotEmpty) {
          final firstLine = r.lines.first;
          final origItem =
              origSale?.items
                  .where((it) => it.id == firstLine.saleItemId)
                  .firstOrNull ??
              firstLine.originalItem;
          productPreview = origItem.productNameSnapshot;
          skuPreview = origItem.skuSnapshot;
          final variantTitle =
              origItem.variantTitleSnapshot ?? origItem.skuSnapshot;
          variantPreview = '$variantTitle • Returned ×${firstLine.quantity}';
        }

        allRows.add(
          SalesTransactionRow(
            transactionId: 'return_${r.id}',
            type: SalesTransactionType.returnTransaction,
            saleId: r.saleId,
            saleNumber: r.saleNumber,
            returnId: r.id,
            returnNumber: r.number,
            businessId: origSale?.businessId ?? businessId,
            locationId: origSale?.locationId,
            locationName: r.location,
            customerId: origSale?.customerId,
            customerName: r.customer,
            customerPhone: origSale?.customerPhone,
            paymentMethod: 'Refund',
            eventAt: r.createdAt,
            originalTotalMinor: origSale?.totalMinor ?? r.totalMinor,
            transactionAmountMinor: -r.totalMinor, // Negative: -₹300
            returnedTotalMinor: r.totalMinor,
            purchasedQuantity:
                origSale?.items.fold<int>(0, (sum, it) => sum + it.quantity) ??
                0,
            returnedQuantity: returnedQty,
            displayStatus: 'Returned',
            productPreview: productPreview,
            variantPreview: variantPreview,
            skuPreview: skuPreview,
            imageUrl: null,
            additionalItemCount: r.lines.length > 1 ? r.lines.length - 1 : 0,
            items: r.lines.map((l) => l.toJson()).toList(),
            payments: [
              {'payment_method': 'Refund', 'amount_minor': r.totalMinor},
            ],
          ),
        );
      }
    }

    // Sort chronologically: eventAt DESC, transactionId DESC
    allRows.sort((a, b) {
      final cmp = b.eventAt.compareTo(a.eventAt);
      if (cmp != 0) return cmp;
      return b.transactionId.compareTo(a.transactionId);
    });

    final query = search.trim().toLowerCase();
    final filtered = query.isEmpty
        ? allRows
        : allRows.where((row) {
            return row.saleNumber.toLowerCase().contains(query) ||
                (row.returnNumber?.toLowerCase().contains(query) ?? false) ||
                row.customerName.toLowerCase().contains(query) ||
                (row.customerPhone?.toLowerCase().contains(query) ?? false) ||
                (row.productPreview?.toLowerCase().contains(query) ?? false) ||
                (row.skuPreview?.toLowerCase().contains(query) ?? false);
          }).toList();

    return filtered.skip(offset).take(limit).toList();
  }

  /// Authoritative sales overview metrics calculation for today and continuous daily trend.
  /// Strictly respects business/location timezone offset and handles returns separation.
  Future<SalesOverviewMetrics> getSalesOverviewMetrics({
    required String businessId,
    String? locationId,
    Duration? timezoneOffset,
    int chartDays = 7,
    DateTime? nowOverride,
  }) async {
    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      if (businessId.isEmpty || businessId == 'null') {
        throw ArgumentError('business_id is required in authenticated session');
      }
    }
    if (businessId.isEmpty) return SalesOverviewMetrics.empty;

    String? locTz;

    if (timezoneOffset == null && sb != null && sb.auth.currentUser != null) {
      try {
        if (locationId != null && locationId.isNotEmpty) {
          final locRow = await sb
              .from('locations')
              .select('timezone')
              .eq('id', locationId)
              .maybeSingle();
          locTz = locRow?['timezone'] as String?;
        }
      } catch (error, stackTrace) {
        AppLogger.swallowed('SalesRepository', 'Handled exception in ArgumentError', error, stackTrace);
      }
    }

    String? btz;
    if (timezoneOffset == null &&
        sb != null &&
        sb.auth.currentUser != null &&
        (locTz == null || locTz.trim().isEmpty)) {
      try {
        final profileRow = await sb
            .from('business_profile_settings')
            .select('timezone')
            .eq('business_id', businessId)
            .maybeSingle();
        btz = profileRow?['timezone'] as String?;
      } catch (error, stackTrace) {
        AppLogger.swallowed('SalesRepository', 'Handled exception in ArgumentError', error, stackTrace);
      }
    }

    final Duration tzOffset = ReportingDateHelper.resolveTimezoneOffset(
      locationTimezone: locTz,
      businessTimezone: btz,
      explicitOffset: timezoneOffset,
    );

    final boundary = ReportingDateHelper.todayBoundary(
      tzOffset: tzOffset,
      nowOverride: nowOverride,
    );
    final todayBusinessDate = boundary.localDate;

    // Try RPC first if remote database
    if (sb != null &&
        sb.auth.currentUser != null &&
        !businessId.startsWith('biz_') &&
        !businessId.startsWith('biz-')) {
      try {
        if (nowOverride == null) {
          final response = await sb.rpc(
            'get_sales_overview_metrics',
            params: {
              'payload': {
                'business_id': businessId,
                if (locationId != null && locationId.isNotEmpty)
                  'location_id': locationId,
                'timezone_offset_minutes': tzOffset.inMinutes,
                'chart_days': chartDays,
                'days': chartDays,
              },
            },
          );
          if (response is Map && response['success'] == true) {
            return SalesOverviewMetrics.fromJson(
              Map<String, dynamic>.from(response),
            );
          }
        }
      } catch (e) {
        if (SalesRepository._isAuthorizationError(e)) {
          debugPrint(
            '[SalesRepository] get_sales_overview_metrics authorization rejected: $e',
          );
          rethrow;
        }
        debugPrint(
          '[SalesRepository] get_sales_overview_metrics RPC fallback: $e',
        );
      }

      // If RPC is not available yet, run bounded paginated Supabase aggregation with authorized returns
      try {
        final salesRows = await SupabasePagination.fetchAllPaged(
          (from, to) {
            var salesQuery = sb
                .from('sales')
                .select(
                  'id, subtotal_minor, tax_minor, total_minor, status, completed_at, created_at, location_id',
                )
                .eq('business_id', businessId)
                .inFilter('status', [
                  'completed',
                  'partially_refunded',
                  'refunded',
                ]);
            if (locationId != null && locationId.isNotEmpty) {
              salesQuery = salesQuery.eq('location_id', locationId);
            }
            return salesQuery.order('id').range(from, to);
          },
          tag: 'SalesRepository',
          entity: 'sales_overview_fallback',
        );

        final returnsList = await getSaleReturns(
          businessId: businessId,
          locationId: locationId,
        );
        final returnRows = <Map<String, dynamic>>[];
        bool detectedAnomaly = false;
        ReturnAccountingStatus detectedStatus = ReturnAccountingStatus.verified;
        final warnings = <String>[];

        for (final r in returnsList) {
          if (r.status != 'completed') continue;
          if (r.hasAccountingAnomaly) {
            detectedAnomaly = true;
            detectedStatus = ReturnAccountingStatus.discrepancy;
            warnings.add(r.accountingWarningDescription);
          }
          final subtotal = r.tryResolveMerchandiseRefundMinor();
          if (subtotal == null) {
            throw StateError(
              'Cannot determine merchandise refund for return ${r.id} (${r.number}): '
              'Both refund_subtotal_minor and refund_tax_minor are missing. '
              'Refusing to substitute tax-inclusive totalMinor or invent zero.',
            );
          }
          final tax = r.resolveRefundedTaxMinor();
          returnRows.add({
            'id': r.id,
            'sale_id': r.saleId,
            'refund_subtotal_minor': subtotal,
            'refund_tax_minor': tax,
            'refund_total_minor': r.totalMinor,
            'status': r.status,
            'created_at': r.createdAt.toIso8601String(),
            'location_id': locationId,
          });
        }

        return SalesRepository._computeSalesOverviewMetrics(
          todayBusinessDate: todayBusinessDate,
          tzOffset: tzOffset,
          chartDays: chartDays,
          salesRows: salesRows
              .map((r) => Map<String, dynamic>.from(r as Map))
              .toList(),
          returnRows: returnRows,
          accountingStatus: detectedStatus,
          hasAccountingAnomaly: detectedAnomaly,
          diagnosticWarnings: warnings,
        );
      } catch (e) {
        debugPrint(
          '[SalesRepository] Direct Supabase sales overview error: $e',
        );
        rethrow;
      }
    }

    // In-memory fallback
    final localMatchingSales = SalesRepository._localSales
        .where(
          (s) =>
              s.businessId == businessId &&
              (locationId == null || s.locationId == locationId) &&
              (s.status == 'completed' ||
                  s.status == 'partially_refunded' ||
                  s.status == 'refunded'),
        )
        .map(
          (s) => {
            'id': s.id,
            'subtotal_minor': s.subtotalMinor,
            'tax_minor': s.taxMinor,
            'total_minor': s.totalMinor,
            'status': s.status,
            'completed_at': s.completedAt?.toIso8601String(),
            'created_at': s.createdAt?.toIso8601String(),
            'location_id': s.locationId,
          },
        )
        .toList();

    final localMatchingReturns = <Map<String, dynamic>>[];
    for (final r in SalesRepository._localSaleReturns) {
      if (r.status != 'completed') continue;
      final matchesSale = SalesRepository._localSales.any(
        (s) =>
            s.id == r.saleId &&
            s.businessId == businessId &&
            (locationId == null || s.locationId == locationId),
      );
      if (!matchesSale) continue;
      final subtotal = r.tryResolveMerchandiseRefundMinor();
      if (subtotal == null) {
        throw StateError(
          'Cannot determine merchandise refund for local return ${r.id}: '
          'Both refund_subtotal_minor and refund_tax_minor are missing.',
        );
      }
      final tax = r.resolveRefundedTaxMinor();
      localMatchingReturns.add({
        'id': r.id,
        'sale_id': r.saleId,
        'refund_subtotal_minor': subtotal,
        'refund_tax_minor': tax,
        'refund_total_minor': r.totalMinor,
        'status': r.status,
        'created_at': r.createdAt.toIso8601String(),
      });
    }

    return SalesRepository._computeSalesOverviewMetrics(
      todayBusinessDate: todayBusinessDate,
      tzOffset: tzOffset,
      chartDays: chartDays,
      salesRows: localMatchingSales,
      returnRows: localMatchingReturns,
    );
  }
}

SalesOverviewMetrics _computeSalesOverviewMetricsHelper({
  required DateTime todayBusinessDate,
  required Duration tzOffset,
  required int chartDays,
  required List<Map<String, dynamic>> salesRows,
  required List<Map<String, dynamic>> returnRows,
  ReturnAccountingStatus accountingStatus = ReturnAccountingStatus.verified,
  bool hasAccountingAnomaly = false,
  List<String> diagnosticWarnings = const [],
}) {
  int todayGrossSales = 0;
  int todayTax = 0;
  int todayGrossCharged = 0;
  int todayOrdersCount = 0;

  int todayReturnsCount = 0;
  int todayReturnsSubtotal = 0;
  int todayRefundedTax = 0;
  int todayRefundTotal = 0;

  final Map<String, Map<String, int>> salesByDay = {};
  final Map<String, Map<String, int>> returnsByDay = {};

  for (final s in salesRows) {
    final rawTime = s['completed_at'] ?? s['created_at'];
    if (rawTime == null) continue;
    final saleUtc = DateTime.tryParse(rawTime.toString())?.toUtc();
    if (saleUtc == null) continue;
    final saleDate = ReportingDateHelper.eventBucketDate(
      saleUtc,
      tzOffset: tzOffset,
    );
    final key = ReportingDateHelper.formatIsoDate(saleDate);

    final subtotal = (s['subtotal_minor'] as num?)?.toInt() ?? 0;
    final tax = (s['tax_minor'] as num?)?.toInt() ?? 0;
    final total = (s['total_minor'] as num?)?.toInt() ?? (subtotal + tax);

    if (ReportingDateHelper.isEventToday(
      saleUtc,
      tzOffset: tzOffset,
      nowOverride: todayBusinessDate,
    )) {
      todayGrossSales += subtotal;
      todayTax += tax;
      todayGrossCharged += total;
      todayOrdersCount++;
    }

    salesByDay.putIfAbsent(
      key,
      () => {'subtotal': 0, 'tax': 0, 'total': 0, 'orders': 0},
    );
    salesByDay[key]!['subtotal'] = salesByDay[key]!['subtotal']! + subtotal;
    salesByDay[key]!['tax'] = salesByDay[key]!['tax']! + tax;
    salesByDay[key]!['total'] = salesByDay[key]!['total']! + total;
    salesByDay[key]!['orders'] = (salesByDay[key]!['orders'] ?? 0) + 1;
  }

  for (final r in returnRows) {
    final rawTime = r['created_at'];
    if (rawTime == null) continue;
    final returnUtc = DateTime.tryParse(rawTime.toString())?.toUtc();
    if (returnUtc == null) continue;
    final returnDate = ReportingDateHelper.eventBucketDate(
      returnUtc,
      tzOffset: tzOffset,
    );
    final key = ReportingDateHelper.formatIsoDate(returnDate);

    final total = (r['refund_total_minor'] as num?)?.toInt() ?? 0;
    final tax = (r['refund_tax_minor'] as num?)?.toInt() ?? 0;
    final subtotal =
        (r['refund_subtotal_minor'] as num?)?.toInt() ?? (total - tax);

    if (ReportingDateHelper.isEventToday(
      returnUtc,
      tzOffset: tzOffset,
      nowOverride: todayBusinessDate,
    )) {
      todayReturnsCount++;
      todayReturnsSubtotal += subtotal;
      todayRefundedTax += tax;
      todayRefundTotal += total;
    }

    returnsByDay.putIfAbsent(
      key,
      () => {'subtotal': 0, 'tax': 0, 'total': 0, 'returns': 0},
    );
    returnsByDay[key]!['subtotal'] =
        returnsByDay[key]!['subtotal']! + subtotal;
    returnsByDay[key]!['tax'] = returnsByDay[key]!['tax']! + tax;
    returnsByDay[key]!['total'] = returnsByDay[key]!['total']! + total;
    returnsByDay[key]!['returns'] = (returnsByDay[key]!['returns'] ?? 0) + 1;
  }

  final todayNetSales = todayGrossSales - todayReturnsSubtotal;
  final todayNetCollected = todayGrossCharged - todayRefundTotal;
  final todayAov = todayOrdersCount > 0
      ? (todayGrossCharged / todayOrdersCount).round()
      : 0;

  final dailyTrend = <SalesDailyTrendPoint>[];
  for (int i = chartDays - 1; i >= 0; i--) {
    final day = todayBusinessDate.subtract(Duration(days: i));
    final key = ReportingDateHelper.formatIsoDate(day);
    final label = _formatChartDayLabelHelper(day, chartDays);

    final gross = salesByDay[key]?['subtotal'] ?? 0;
    final retSubtotal = returnsByDay[key]?['subtotal'] ?? 0;
    final netSales = gross - retSubtotal;
    final tax = salesByDay[key]?['tax'] ?? 0;
    final refTax = returnsByDay[key]?['tax'] ?? 0;
    final charged = salesByDay[key]?['total'] ?? 0;
    final refTotal = returnsByDay[key]?['total'] ?? 0;
    final netCollected = charged - refTotal;
    final dayOrders = salesByDay[key]?['orders'] ?? 0;
    final dayReturns = returnsByDay[key]?['returns'] ?? 0;

    dailyTrend.add(
      SalesDailyTrendPoint(
        date: label,
        fullDate: key,
        grossSalesMinor: gross,
        returnsSubtotalMinor: retSubtotal,
        netSalesMinor: netSales,
        taxMinor: tax,
        refundedTaxMinor: refTax,
        totalCollectedMinor: charged,
        refundTotalMinor: refTotal,
        netCollectedMinor: netCollected,
        ordersCount: dayOrders,
        returnsCount: dayReturns,
        amountCents: netSales,
        amount: netSales / 100.0,
      ),
    );
  }

  return SalesOverviewMetrics(
    grossSalesMinor: todayGrossSales,
    returnsSubtotalMinor: todayReturnsSubtotal,
    netSalesMinor: todayNetSales,
    taxMinor: todayTax,
    refundedTaxMinor: todayRefundedTax,
    grossChargedMinor: todayGrossCharged,
    refundTotalMinor: todayRefundTotal,
    netCollectedMinor: todayNetCollected,
    ordersCount: todayOrdersCount,
    returnsTodayCount: todayReturnsCount,
    aovMinor: todayAov,
    dailyTrend: dailyTrend,
    accountingStatus: accountingStatus,
    hasAccountingAnomaly: hasAccountingAnomaly,
    diagnosticWarnings: diagnosticWarnings,
  );
}

String _formatChartDayLabelHelper(DateTime dt, int dayCount) {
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
  final m = months[dt.month - 1];
  return '$m ${dt.day}';
}
