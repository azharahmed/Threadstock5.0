part of '../sales_repository.dart';

extension SalesRepositoryCustomers on SalesRepository {
  /// Fetches customers for the specified business
  Future<List<Customer>> getCustomers({String? businessId}) async {
    final resolvedBusinessId = businessId ?? await resolveCurrentBusinessId();
    if (resolvedBusinessId == null) return const [];

    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final rows = await SupabasePagination.fetchAllPaged(
          (from, to) => sb
              .from('customers')
              .select()
              .eq('business_id', resolvedBusinessId)
              .order('updated_at', ascending: false)
              .order('id')
              .range(from, to),
          tag: 'SalesRepository',
          entity: 'customers',
        );

        return rows.map(Customer.fromJson).toList();
      } catch (e) {
        AppLogger.warn('SalesRepository', 'Error fetching customers: $e');
      }
    }
    final list =
        SalesRepository._localCustomers
            .where((c) => c.businessId == resolvedBusinessId)
            .toList()
          ..sort((a, b) {
            final aTime =
                a.updatedAt ??
                a.createdAt ??
                DateTime.fromMillisecondsSinceEpoch(0);
            final bTime =
                b.updatedAt ??
                b.createdAt ??
                DateTime.fromMillisecondsSinceEpoch(0);
            return bTime.compareTo(aTime);
          });
    return list;
  }

  /// Fetches recent customers for the specified business, ordered by updated_at descending.
  /// Scoped strictly to currentBusiness.id.
  Future<List<Customer>> getRecentCustomers({
    required String businessId,
    int limit = 10,
  }) async {
    if (businessId.isEmpty) return const [];

    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final rows = await sb
            .from('customers')
            .select()
            .eq('business_id', businessId)
            .order('updated_at', ascending: false)
            .limit(limit);

        return (rows as List)
            .map((r) => Customer.fromJson(r as Map<String, dynamic>))
            .toList();
      } catch (e) {
        AppLogger.warn('SalesRepository', 'Error fetching recent customers: $e');
      }
    }

    final list =
        SalesRepository._localCustomers.where((c) => c.businessId == businessId).toList()
          ..sort((a, b) {
            final aTime =
                a.updatedAt ??
                a.createdAt ??
                DateTime.fromMillisecondsSinceEpoch(0);
            final bTime =
                b.updatedAt ??
                b.createdAt ??
                DateTime.fromMillisecondsSinceEpoch(0);
            return bTime.compareTo(aTime);
          });
    return list.take(limit).toList();
  }

  /// Searches customers for a business across name, email, and phone (real-time, from 1st char/digit).
  /// Strictly business-scoped: never exposes customers from another business.
  /// Normalizes phone queries and stored values for robust matching.
  Future<List<Customer>> searchCustomers({
    required String businessId,
    required String query,
    String defaultIsd = '+91',
  }) async {
    final trimmed = PostgrestFilterSanitizer.normalizeInput(query);
    if (trimmed.isEmpty || businessId.isEmpty) return const [];

    final queryPattern = PostgrestFilterSanitizer.buildContainsRegexPattern(
      trimmed,
    );
    if (queryPattern == null) return const [];

    final cleanDigits = CustomerInputClassifier.cleanDigits(trimmed);
    final normalizedE164 = CustomerInputClassifier.normalizeToE164(
      trimmed,
      defaultIsd: defaultIsd,
    );

    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final byName = await sb
            .from('customers')
            .select()
            .eq('business_id', businessId)
            .imatchRegex('name', queryPattern)
            .order('updated_at', ascending: false)
            .limit(20);

        final byEmail = await sb
            .from('customers')
            .select()
            .eq('business_id', businessId)
            .imatchRegex('email', queryPattern)
            .order('updated_at', ascending: false)
            .limit(20);

        final phoneQueries = <String>{trimmed};
        if (cleanDigits.isNotEmpty) phoneQueries.add(cleanDigits);
        if (normalizedE164.isNotEmpty) phoneQueries.add(normalizedE164);

        final byPhoneRows = <dynamic>[];
        for (final pQuery in phoneQueries) {
          final phonePattern =
              PostgrestFilterSanitizer.buildContainsRegexPattern(pQuery);
          if (phonePattern == null) continue;
          final res = await sb
              .from('customers')
              .select()
              .eq('business_id', businessId)
              .imatchRegex('phone', phonePattern)
              .order('updated_at', ascending: false)
              .limit(20);
          byPhoneRows.addAll(res as List);
        }

        final seen = <String>{};
        final results = <Customer>[];
        for (final row in [
          ...(byName as List),
          ...(byEmail as List),
          ...byPhoneRows,
        ]) {
          final c = Customer.fromJson(row as Map<String, dynamic>);
          if (c.businessId == businessId && seen.add(c.id)) {
            results.add(c);
          }
        }
        return results;
      } catch (e) {
        AppLogger.warn('SalesRepository', 'Error searching customers: $e');
      }
    }

    // Local / fallback store (for offline or widget tests)
    final qLower = trimmed.toLowerCase();
    final results = <Customer>[];
    for (final c in SalesRepository._localCustomers) {
      if (c.businessId != businessId) continue; // Cross-business isolation

      final nameMatch = c.name.toLowerCase().contains(qLower);
      final emailMatch =
          c.email != null && c.email!.toLowerCase().contains(qLower);

      bool phoneMatch = false;
      if (c.phone != null && c.phone!.isNotEmpty) {
        final cDigits = CustomerInputClassifier.cleanDigits(c.phone!);
        final cE164 = CustomerInputClassifier.normalizeToE164(
          c.phone!,
          defaultIsd: defaultIsd,
        );

        phoneMatch =
            c.phone!.contains(trimmed) ||
            (cleanDigits.isNotEmpty && cDigits.contains(cleanDigits)) ||
            (normalizedE164.isNotEmpty && cE164 == normalizedE164) ||
            (normalizedE164.isNotEmpty && c.phone!.contains(normalizedE164));
      }

      if (nameMatch || emailMatch || phoneMatch) {
        results.add(c);
      }
    }

    results.sort((a, b) {
      final aTime =
          a.updatedAt ?? a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bTime =
          b.updatedAt ?? b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bTime.compareTo(aTime);
    });

    return results;
  }

  /// Checks whether an existing customer in this business matches the given normalized phone or email.
  /// Strictly business-scoped. Returns the existing Customer if duplicate found, or null.
  Future<Customer?> findDuplicateCustomer({
    required String businessId,
    String? phoneE164,
    String? email,
  }) async {
    if (businessId.isEmpty) return null;
    final cleanPhone = phoneE164?.trim();
    final cleanEmail = email?.trim().toLowerCase();

    if ((cleanPhone == null || cleanPhone.isEmpty) &&
        (cleanEmail == null || cleanEmail.isEmpty)) {
      return null;
    }

    final cleanDigits = cleanPhone != null
        ? CustomerInputClassifier.cleanDigits(cleanPhone)
        : '';

    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        if (cleanPhone != null && cleanPhone.isNotEmpty) {
          final phoneFilter = PostgrestFilterSanitizer.buildCustomerPhoneFilter(
            cleanPhone: cleanPhone,
            cleanDigits: cleanDigits,
          );
          if (phoneFilter != null) {
            final rows = await sb
                .from('customers')
                .select()
                .eq('business_id', businessId)
                .or(phoneFilter)
                .limit(1);
            if (rows.isNotEmpty) {
              return Customer.fromJson(rows.first);
            }
          }
        }

        if (cleanEmail != null && cleanEmail.isNotEmpty) {
          final emailPattern = PostgrestFilterSanitizer.buildExactRegexPattern(
            cleanEmail,
          );
          if (emailPattern != null) {
            final rows = await sb
                .from('customers')
                .select()
                .eq('business_id', businessId)
                .imatchRegex('email', emailPattern)
                .limit(1);
            if (rows.isNotEmpty) {
              return Customer.fromJson(rows.first);
            }
          }
        }
      } catch (e) {
        AppLogger.warn('SalesRepository', 'Error checking duplicate customer: $e');
      }
    }

    // Local / fallback store check (with strict cross-business isolation)
    for (final c in SalesRepository._localCustomers) {
      if (c.businessId != businessId) continue; // Cross-business isolation

      if (cleanPhone != null && cleanPhone.isNotEmpty && c.phone != null) {
        final cDigits = CustomerInputClassifier.cleanDigits(c.phone!);
        if (c.phone == cleanPhone ||
            (cleanDigits.isNotEmpty &&
                cDigits.isNotEmpty &&
                (cDigits == cleanDigits ||
                    cDigits.endsWith(cleanDigits) ||
                    cleanDigits.endsWith(cDigits)))) {
          return c;
        }
      }

      if (cleanEmail != null && cleanEmail.isNotEmpty && c.email != null) {
        if (c.email!.trim().toLowerCase() == cleanEmail) {
          return c;
        }
      }
    }

    return null;
  }

  /// Checks whether a phone number (E.164) already exists for this business.
  Future<bool> phoneExistsForBusiness({
    required String businessId,
    required String phoneE164,
  }) async {
    final dup = await findDuplicateCustomer(
      businessId: businessId,
      phoneE164: phoneE164,
    );
    return dup != null;
  }

  /// Checks whether an email already exists for this business.
  Future<bool> emailExistsForBusiness({
    required String businessId,
    required String email,
  }) async {
    final dup = await findDuplicateCustomer(
      businessId: businessId,
      email: email,
    );
    return dup != null;
  }

  /// Creates a new customer for the business. Returns the created Customer or null on failure.
  /// Scoped to public.customers in Supabase with local fallback.
  Future<Customer?> createCustomer({
    required String businessId,
    required String name,
    String? phone,
    String? email,
  }) async {
    if (businessId.isEmpty || name.trim().isEmpty) return null;

    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final payload = <String, dynamic>{
          'business_id': businessId,
          'name': name.trim(),
          if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
          if (email != null && email.trim().isNotEmpty)
            'email': email.trim().toLowerCase(),
        };
        final rows =
            await sb.from('customers').insert(payload).select()
                as List<dynamic>;
        if (rows.isNotEmpty) {
          final created = Customer.fromJson(rows.first as Map<String, dynamic>);
          SalesRepository._localCustomers.removeWhere((c) => c.id == created.id);
          SalesRepository._localCustomers.insert(0, created);
          CustomerChangeNotifier.instance.notifyCustomerChanged();
          return created;
        }
      } catch (e) {
        AppLogger.warn('SalesRepository', 'Error creating customer: $e');
        return null;
      }
    }

    // In-memory customer creation for offline or testing
    final created = Customer(
      id: 'cust-local-${DateTime.now().millisecondsSinceEpoch}-${SalesRepository._localCustomers.length + 1}',
      businessId: businessId,
      name: name.trim(),
      phone: phone?.trim(),
      email: email?.trim().toLowerCase(),
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    SalesRepository._localCustomers.removeWhere((c) => c.id == created.id);
    SalesRepository._localCustomers.insert(0, created);
    CustomerChangeNotifier.instance.notifyCustomerChanged();
    return created;
  }

  /// Updates an existing customer for the business. Returns updated Customer or null.
  Future<Customer?> updateCustomer({
    required String businessId,
    required String customerId,
    String? name,
    String? phone,
    String? email,
  }) async {
    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final payload = <String, dynamic>{
          if (name != null) 'name': name.trim(),
          if (phone != null) 'phone': phone.trim(),
          if (email != null) 'email': email.trim().toLowerCase(),
          'updated_at': DateTime.now().toIso8601String(),
        };
        final rows = await sb
            .from('customers')
            .update(payload)
            .eq('id', customerId)
            .eq('business_id', businessId)
            .select();
        if (rows.isNotEmpty) {
          final updated = Customer.fromJson(rows.first);
          SalesRepository._localCustomers.removeWhere((c) => c.id == updated.id);
          SalesRepository._localCustomers.insert(0, updated);
          CustomerChangeNotifier.instance.notifyCustomerChanged();
          return updated;
        }
      } catch (e) {
        AppLogger.warn('SalesRepository', 'Error updating customer: $e');
        return null;
      }
    }

    final idx = SalesRepository._localCustomers.indexWhere((c) => c.id == customerId);
    if (idx != -1) {
      final existing = SalesRepository._localCustomers[idx];
      final updated = Customer(
        id: existing.id,
        businessId: existing.businessId,
        name: name?.trim() ?? existing.name,
        phone: phone?.trim() ?? existing.phone,
        email: email?.trim().toLowerCase() ?? existing.email,
        createdAt: existing.createdAt,
        updatedAt: DateTime.now(),
      );
      SalesRepository._localCustomers[idx] = updated;
      CustomerChangeNotifier.instance.notifyCustomerChanged();
      return updated;
    }
    return null;
  }

  /// Computes customer metrics and summaries in a single aggregate query (no N+1).
  Future<CustomerMetrics> getCustomerMetrics({
    required String businessId,
  }) async {
    if (businessId.isEmpty) return CustomerMetrics.empty;

    final customers = await getCustomers(businessId: businessId);
    final totalCustomers = customers.length;

    final sb = _resolvedClient;
    if (sb != null &&
        sb.auth.currentUser != null &&
        !businessId.startsWith('biz_') &&
        !businessId.startsWith('biz-')) {
      try {
        final response = await sb.rpc(
          'get_customer_reporting_metrics',
          params: {
            'payload': {'business_id': businessId},
          },
        );
        if (response is List) {
          final rows = response
              .map((r) => Map<String, dynamic>.from(r as Map))
              .toList();
          return _computeCustomerMetricsFromRpcRows(
            totalCustomers: totalCustomers,
            rows: rows,
          );
        }
      } catch (e) {
        AppLogger.warn('SalesRepository', 'get_customer_reporting_metrics RPC fallback: $e');
      }

      try {
        final salesRows = await SupabasePagination.fetchAllPaged(
          (from, to) => sb
              .from('sales')
              .select(
                'id, customer_id, subtotal_minor, discount_minor, tax_minor, total_minor, completed_at, created_at, status',
              )
              .eq('business_id', businessId)
              .inFilter('status', ['completed', 'partially_refunded', 'refunded'])
              .not('customer_id', 'is', null)
              .order('id')
              .range(from, to),
          tag: 'SalesRepository',
          entity: 'sales_customer_metrics_fallback',
        );

        final returnRows = <Map<String, dynamic>>[];
        final saleIds = salesRows.map((r) => r['id'].toString()).toSet();
        if (saleIds.isNotEmpty) {
          try {
            final retList = await getSaleReturns(businessId: businessId);
            for (final r in retList) {
              if (saleIds.contains(r.saleId) && r.status == 'completed') {
                final subtotal = r.tryResolveMerchandiseRefundMinor();
                if (subtotal == null) {
                  throw StateError(
                    'Cannot determine merchandise refund for return ${r.id}: '
                    'subtotal and tax missing.',
                  );
                }
                returnRows.add({
                  'id': r.id,
                  'sale_id': r.saleId,
                  'refund_subtotal_minor': subtotal,
                  'refund_tax_minor': r.resolveRefundedTaxMinor(),
                  'refund_total_minor': r.totalMinor,
                  'status': r.status,
                });
              }
            }
          } catch (e) {
            AppLogger.warn('SalesRepository', 'Error fetching return rows for metrics: $e');
          }
        }

        return _computeCustomerMetricsFromRows(
          totalCustomers: totalCustomers,
          salesRows: salesRows,
          returnRows: returnRows,
        );
      } catch (e) {
        AppLogger.warn('SalesRepository', 'Error fetching customer metrics from Supabase: $e');
      }
    }

    final localRows = SalesRepository._localSales
        .where(
          (s) =>
              s.businessId == businessId &&
              s.customerId != null &&
              s.customerId!.isNotEmpty &&
              (s.status == 'completed' ||
                  s.status == 'partially_refunded' ||
                  s.status == 'refunded'),
        )
        .map(
          (s) => <String, dynamic>{
            'id': s.id,
            'customer_id': s.customerId,
            'subtotal_minor': s.subtotalMinor,
            'discount_minor': s.discountMinor,
            'total_minor': s.totalMinor,
            'completed_at': (s.completedAt ?? s.createdAt)?.toIso8601String(),
            'created_at': s.createdAt?.toIso8601String(),
            'status': s.status,
          },
        )
        .toList();

    final localReturnRows = <Map<String, dynamic>>[];
    for (final r in SalesRepository._localSaleReturns) {
      if (r.status != 'completed') continue;
      final subtotal = r.tryResolveMerchandiseRefundMinor();
      if (subtotal == null) {
        throw StateError(
          'Cannot determine merchandise refund for local return ${r.id}: '
          'subtotal and tax missing.',
        );
      }
      localReturnRows.add({
        'id': r.id,
        'sale_id': r.saleId,
        'refund_subtotal_minor': subtotal,
        'refund_tax_minor': r.resolveRefundedTaxMinor(),
        'refund_total_minor': r.totalMinor,
        'status': r.status,
      });
    }

    return _computeCustomerMetricsFromRows(
      totalCustomers: totalCustomers,
      salesRows: localRows,
      returnRows: localReturnRows,
    );
  }

  CustomerMetrics _computeCustomerMetricsFromRpcRows({
    required int totalCustomers,
    required List<Map<String, dynamic>> rows,
  }) {
    final summaries = <String, CustomerCommerceSummary>{};
    int totalOrders = 0;
    int totalNetSalesValueMinor = 0;
    int repeatCustomers = 0;
    int purchasingCustomers = 0;
    int totalReturns = 0;
    int totalRefundsMinor = 0;

    for (final r in rows) {
      final cId = r['customer_id']?.toString();
      if (cId == null || cId.isEmpty) continue;
      final orderCount = (r['order_count'] as num?)?.toInt() ?? 0;
      final grossPurchasesMinor =
          (r['gross_purchases_minor'] as num?)?.toInt() ?? 0;
      final returnedSubtotalMinor =
          (r['returned_subtotal_minor'] as num?)?.toInt() ?? 0;
      final ordersWithReturns =
          (r['orders_with_returns'] as num?)?.toInt() ?? 0;
      final lastOrderAtStr = r['last_order_at']?.toString();
      final lastOrderAt = lastOrderAtStr != null
          ? DateTime.tryParse(lastOrderAtStr)
          : null;

      final summary = CustomerCommerceSummary(
        customerId: cId,
        orders: orderCount,
        grossSpendMinor: grossPurchasesMinor,
        totalRefundsMinor: returnedSubtotalMinor,
        returnCount: ordersWithReturns,
        lastPurchaseDate: lastOrderAt,
      );
      summaries[cId] = summary;

      totalOrders += orderCount;
      totalNetSalesValueMinor += summary.lifetimeSpendMinor;
      if (orderCount >= 1) purchasingCustomers++;
      if (orderCount >= 2) repeatCustomers++;
      totalReturns += ordersWithReturns;
      totalRefundsMinor += returnedSubtotalMinor;
    }

    final double? repeatPurchaseRate = purchasingCustomers > 0
        ? (repeatCustomers / purchasingCustomers) * 100.0
        : null;

    final avgLifetimeSpendMinor = purchasingCustomers > 0
        ? (totalNetSalesValueMinor / purchasingCustomers).round()
        : 0;

    return CustomerMetrics(
      totalCustomers: totalCustomers,
      totalOrders: totalOrders,
      avgLifetimeSpendMinor: avgLifetimeSpendMinor,
      repeatPurchaseRate: repeatPurchaseRate,
      customerSummaries: summaries,
      totalReturns: totalReturns,
      totalRefundsMinor: totalRefundsMinor,
    );
  }

  CustomerMetrics _computeCustomerMetricsFromRows({
    required int totalCustomers,
    required List<Map<String, dynamic>> salesRows,
    List<Map<String, dynamic>> returnRows = const [],
  }) {
    final totalOrders = salesRows.length;
    final spendByCustomer = <String, int>{};
    final ordersByCustomer = <String, int>{};
    final lastPurchaseByCustomer = <String, DateTime>{};

    final saleToCustomer = <String, String>{};
    for (final row in salesRows) {
      final sId = row['id']?.toString();
      final cId = row['customer_id'] as String?;
      if (sId != null && cId != null && cId.isNotEmpty) {
        saleToCustomer[sId] = cId;
      }
      if (cId == null || cId.isEmpty) continue;

      final subtotalMinor = (row['subtotal_minor'] as num?)?.toInt() ?? 0;
      final discountMinor = (row['discount_minor'] as num?)?.toInt() ?? 0;
      final totalMinor = (row['total_minor'] as num?)?.toInt() ?? 0;
      final merchandiseSales = (subtotalMinor - discountMinor).clamp(
        0,
        1 << 62,
      );
      final merchandiseSpend =
          (row['merchandise_spend_minor'] as num?)?.toInt() ??
          (merchandiseSales > 0 ? merchandiseSales : totalMinor);

      final dtStr =
          row['completed_at'] as String? ?? row['created_at'] as String?;
      final dt = dtStr != null ? DateTime.tryParse(dtStr) : null;

      spendByCustomer[cId] = (spendByCustomer[cId] ?? 0) + merchandiseSpend;
      ordersByCustomer[cId] = (ordersByCustomer[cId] ?? 0) + 1;
      if (dt != null) {
        final current = lastPurchaseByCustomer[cId];
        if (current == null || dt.isAfter(current)) {
          lastPurchaseByCustomer[cId] = dt;
        }
      }
    }

    final refundsByCustomer = <String, int>{};
    final returnsCountByCustomer = <String, int>{};
    for (final ret in returnRows) {
      final sId = ret['sale_id']?.toString();
      if (sId == null) continue;
      final cId = saleToCustomer[sId];
      if (cId == null) continue;

      final status = ret['status']?.toString();
      if (status != 'completed') continue;

      final refundSubtotal = (ret['refund_subtotal_minor'] as num?)?.toInt();
      final refundTax = (ret['refund_tax_minor'] as num?)?.toInt();
      final refundTotal = (ret['refund_total_minor'] as num?)?.toInt() ?? 0;
      final refundMinor =
          refundSubtotal ??
          (refundTax != null ? (refundTotal - refundTax) : null);
      if (refundMinor == null) {
        throw StateError(
          'Cannot determine merchandise refund for return ${ret['id']}: '
          'Both subtotal and tax are missing.',
        );
      }

      refundsByCustomer[cId] = (refundsByCustomer[cId] ?? 0) + refundMinor;
      returnsCountByCustomer[cId] = (returnsCountByCustomer[cId] ?? 0) + 1;
    }

    final summaries = <String, CustomerCommerceSummary>{};
    for (final cId in spendByCustomer.keys) {
      final gross = spendByCustomer[cId] ?? 0;
      final refunds = refundsByCustomer[cId] ?? 0;
      final retCount = returnsCountByCustomer[cId] ?? 0;

      summaries[cId] = CustomerCommerceSummary(
        customerId: cId,
        orders: ordersByCustomer[cId] ?? 0,
        grossSpendMinor: gross,
        totalRefundsMinor: refunds,
        returnCount: retCount,
        lastPurchaseDate: lastPurchaseByCustomer[cId],
      );
    }

    final customersWithPurchases = spendByCustomer.length;
    final totalNetSalesValueMinor = summaries.values.fold<int>(
      0,
      (sum, s) => sum + s.lifetimeSpendMinor,
    );

    final avgLifetimeSpendMinor = customersWithPurchases > 0
        ? (totalNetSalesValueMinor / customersWithPurchases).round()
        : 0;

    // ThreadStock Canonical KPI Dictionary:
    // Repeat Purchase Rate = repeat purchasing customers / purchasing customers.
    // Numerator: Customers with >= 2 completed sales.
    // Denominator: Total purchasing customers (>= 1 completed sale).
    // Held, cancelled, and guest sales are excluded.
    // Returns do not erase that a customer placed an order.
    final repeatCustomers = ordersByCustomer.values
        .where((count) => count >= 2)
        .length;
    final double? repeatPurchaseRate = customersWithPurchases > 0
        ? (repeatCustomers / customersWithPurchases) * 100.0
        : null;

    final totalReturns = returnsCountByCustomer.values.fold<int>(
      0,
      (sum, val) => sum + val,
    );
    final totalRefundsMinor = refundsByCustomer.values.fold<int>(
      0,
      (sum, val) => sum + val,
    );

    return CustomerMetrics(
      totalCustomers: totalCustomers,
      totalOrders: totalOrders,
      avgLifetimeSpendMinor: avgLifetimeSpendMinor,
      repeatPurchaseRate: repeatPurchaseRate,
      customerSummaries: summaries,
      totalReturns: totalReturns,
      totalRefundsMinor: totalRefundsMinor,
    );
  }

  /// Fetches complete purchase history for a specific customer, ordered newest first.
  /// Derives return status ('Completed', 'Partially Returned', 'Returned') from completed sale_returns.
  Future<List<CustomerPurchaseRecord>> getCustomerPurchaseHistory({
    required String businessId,
    required String customerId,
    int limit = 200,
    int offset = 0,
  }) async {
    if (businessId.isEmpty || customerId.isEmpty) return const [];

    final sb = _resolvedClient;
    if (sb != null &&
        sb.auth.currentUser != null &&
        !businessId.startsWith('biz_') &&
        !businessId.startsWith('biz-')) {
      try {
        final safeLimit = limit.clamp(1, 500);
        final safeOffset = offset < 0 ? 0 : offset;
        final rows = await sb
            .from('sales')
            .select(
              'id, sale_number, location_id, total_minor, currency_code, status, completed_at, created_at, '
              'locations(name), '
              'sale_items(*), '
              'sale_payments(*)',
            )
            .eq('business_id', businessId)
            .eq('customer_id', customerId)
            .inFilter('status', ['completed', 'partially_refunded', 'refunded'])
            .order('created_at', ascending: false)
            .range(safeOffset, safeOffset + safeLimit - 1);

        final salesRows = (rows as List)
            .map((r) => Map<String, dynamic>.from(r as Map))
            .toList();

        final saleIds = salesRows.map((r) => r['id'].toString()).toList();
        final returnRows = <Map<String, dynamic>>[];
        if (saleIds.isNotEmpty) {
          try {
            final res = await getSaleReturns(businessId: businessId);
            for (final ret in res) {
              if (saleIds.contains(ret.saleId)) {
                returnRows.add({
                  'id': ret.id,
                  'sale_id': ret.saleId,
                  'return_number': ret.number,
                  'refund_total_minor': ret.totalMinor,
                  'status': ret.status,
                  'reason': ret.reason,
                  'created_at': ret.createdAt.toIso8601String(),
                  'sale_return_items': ret.lines
                      .map(
                        (l) => {
                          'id': l.saleItemId,
                          'return_id': ret.id,
                          'sale_item_id': l.saleItemId,
                          'variant_id': l.variantId,
                          'quantity': l.quantity,
                          'total_amount_minor': l.totalMinor,
                          'tax_amount_minor': l.taxMinor,
                          'restock_condition': l.restockCondition,
                          'created_at': ret.createdAt.toIso8601String(),
                        },
                      )
                      .toList(),
                });
              }
            }
          } catch (e) {
            AppLogger.warn('SalesRepository', 'Error fetching return rows: $e');
          }
        }

        final productIds = <String>{};
        for (final s in salesRows) {
          final items = s['sale_items'] as List<dynamic>? ?? const [];
          for (final it in items) {
            if (it is Map && it['product_id'] != null) {
              final pid = it['product_id'].toString();
              if (pid.isNotEmpty) productIds.add(pid);
            }
          }
        }
        final imagesMap = await getReturnProductImages(
          businessId: businessId,
          productIds: productIds.toList(),
        );

        return _buildPurchaseRecordsFromRows(
          salesRows: salesRows,
          returnRows: returnRows,
          imagesMap: imagesMap,
        );
      } catch (e) {
        AppLogger.warn('SalesRepository', 'Error fetching customer purchase history: $e');
      }
    }

    // Local / fallback
    final localMatchingSales =
        SalesRepository._localSales
            .where(
              (s) =>
                  s.businessId == businessId &&
                  s.customerId == customerId &&
                  (s.status == 'completed' ||
                      s.status == 'partially_refunded' ||
                      s.status == 'refunded'),
            )
            .toList()
          ..sort((a, b) {
            final aDt =
                a.completedAt ??
                a.createdAt ??
                DateTime.fromMillisecondsSinceEpoch(0);
            final bDt =
                b.completedAt ??
                b.createdAt ??
                DateTime.fromMillisecondsSinceEpoch(0);
            return bDt.compareTo(aDt);
          });

    final records = <CustomerPurchaseRecord>[];
    for (final sale in localMatchingSales) {
      final matchingReturns = SalesRepository._localSaleReturns
          .where((r) => r.saleId == sale.id && r.status == 'completed')
          .toList();

      final returnedTotalMinor = matchingReturns.fold<int>(
        0,
        (sum, r) => sum + r.totalMinor,
      );

      final itemReturnsMap = <String, List<CustomerItemReturnDetail>>{};
      final saleReturnsSummaries = <CustomerSaleReturnSummary>[];

      for (final ret in matchingReturns) {
        saleReturnsSummaries.add(
          CustomerSaleReturnSummary(
            id: ret.id,
            returnNumber: ret.number,
            refundTotalMinor: ret.totalMinor,
            reason: ret.reason.isNotEmpty ? ret.reason : null,
            createdAt: ret.createdAt,
          ),
        );

        for (final line in ret.lines) {
          final restockAction = switch (line.restockCondition) {
            'available' => 'Return to Stock',
            'damaged' => 'Damaged',
            'none' => 'Not Restocked',
            _ =>
              line.restockCondition.isNotEmpty ? line.restockCondition : null,
          };
          final detail = CustomerItemReturnDetail(
            returnId: ret.id,
            returnNumber: ret.number,
            quantity: line.quantity,
            refundMinor: line.totalMinor,
            restockAction: restockAction,
            reason: ret.reason.isNotEmpty ? ret.reason : null,
            returnedAt: ret.createdAt,
          );
          itemReturnsMap.putIfAbsent(line.saleItemId, () => []).add(detail);
        }
      }

      var totalSaleQty = 0;
      var totalReturnedQty = 0;
      final items = sale.items.map((it) {
        final imageUrl = it.productId != null
            ? ProductMediaRepository.instance
                  .getMediaForProduct(it.productId!)
                  .firstOrNull
                  ?.storagePath
            : null;

        totalSaleQty += it.quantity;
        final itemReturns =
            itemReturnsMap[it.id] ?? const <CustomerItemReturnDetail>[];
        final retQty = itemReturns.fold<int>(0, (sum, r) => sum + r.quantity);
        final refMinor = itemReturns.fold<int>(
          0,
          (sum, r) => sum + r.refundMinor,
        );
        totalReturnedQty += retQty;

        return CustomerPurchaseItem(
          id: it.id,
          productName: it.productNameSnapshot,
          variantTitle: it.variantTitleSnapshot,
          sku: it.skuSnapshot,
          quantity: it.quantity,
          lineTotalMinor: it.lineTotalMinor,
          unitPriceMinor: it.unitPriceMinor,
          imageUrl: imageUrl,
          returns: itemReturns,
          returnedQuantity: retQty,
          refundMinor: refMinor,
        );
      }).toList();

      final returnStatus = deriveSaleLifecycleStatus(
        rawSaleStatus: sale.status,
        totalPurchasedQty: totalSaleQty,
        totalReturnedQty: totalReturnedQty,
        returnedAmountMinor: returnedTotalMinor,
      );

      String paymentMethod = 'Cash';
      if (sale.payments.isNotEmpty) {
        paymentMethod = sale.payments
            .map((p) => p.paymentMethod)
            .toSet()
            .join(', ');
      }

      String locationName = sale.locationName ?? '';
      if (locationName.isEmpty || locationName == '—') {
        try {
          final locs = await LocationRepository(
            client: _resolvedClient,
          ).getLocations(businessId: businessId, onlyActive: false);
          final loc = locs.where((l) => l.id == sale.locationId).firstOrNull;
          if (loc != null) locationName = loc.name;
        } catch (error, stackTrace) {
          AppLogger.swallowed('SalesRepository', 'Handled exception in LocationRepository', error, stackTrace);
        }
      }
      if (locationName.isEmpty || locationName == '—') {
        locationName = 'Main Store';
      }

      records.add(
        CustomerPurchaseRecord(
          saleId: sale.id,
          saleNumber: sale.saleNumber,
          date: sale.completedAt ?? sale.createdAt ?? DateTime.now(),
          locationName: locationName,
          totalMinor: sale.totalMinor,
          returnedTotalMinor: returnedTotalMinor,
          currencyCode: sale.currencyCode,
          paymentMethod: paymentMethod,
          returnStatus: returnStatus,
          items: items,
          returns: saleReturnsSummaries,
        ),
      );
    }

    return records;
  }

  List<CustomerPurchaseRecord> _buildPurchaseRecordsFromRows({
    required List<Map<String, dynamic>> salesRows,
    required List<Map<String, dynamic>> returnRows,
    required Map<String, String> imagesMap,
  }) {
    final returnsBySale = <String, List<Map<String, dynamic>>>{};
    for (final ret in returnRows) {
      final sId = ret['sale_id'] as String?;
      if (sId == null) continue;
      final status = ret['status'] as String? ?? 'completed';
      if (status != 'completed') continue;
      returnsBySale.putIfAbsent(sId, () => []).add(ret);
    }

    final records = <CustomerPurchaseRecord>[];
    for (final row in salesRows) {
      final saleId = row['id'] as String;
      final saleNumber = row['sale_number'] as String? ?? '—';
      final totalMinor = (row['total_minor'] as num?)?.toInt() ?? 0;
      final currencyCode = row['currency_code'] as String? ?? 'INR';
      final status = row['status'] as String? ?? 'completed';
      final dtStr =
          row['completed_at'] as String? ?? row['created_at'] as String?;
      final date = dtStr != null
          ? DateTime.tryParse(dtStr)?.toLocal() ?? DateTime.now()
          : DateTime.now();

      final locEmbed = row['locations'];
      final locationName = locEmbed is Map && locEmbed['name'] != null
          ? locEmbed['name'] as String
          : 'Main Store';

      final paymentsList = row['sale_payments'] as List<dynamic>? ?? const [];
      final paymentMethods = <String>{};
      for (final p in paymentsList) {
        if (p is Map && p['payment_method'] != null) {
          paymentMethods.add(p['payment_method'].toString());
        }
      }
      final paymentMethod = paymentMethods.isNotEmpty
          ? paymentMethods.join(', ')
          : 'Cash';

      final saleReturns = returnsBySale[saleId] ?? const [];
      final returnedTotalMinor = saleReturns.fold<int>(
        0,
        (sum, r) => sum + ((r['refund_total_minor'] as num?)?.toInt() ?? 0),
      );

      final itemReturnsMap = <String, List<CustomerItemReturnDetail>>{};
      final saleReturnsSummaries = <CustomerSaleReturnSummary>[];

      for (final ret in saleReturns) {
        final retId = ret['id']?.toString() ?? '';
        final retNum = ret['return_number']?.toString() ?? '';
        final retReason = ret['reason']?.toString();
        final retDtStr = ret['created_at']?.toString();
        final retDt = retDtStr != null
            ? DateTime.tryParse(retDtStr)?.toLocal() ?? DateTime.now()
            : DateTime.now();

        saleReturnsSummaries.add(
          CustomerSaleReturnSummary(
            id: retId,
            returnNumber: retNum,
            refundTotalMinor: (ret['refund_total_minor'] as num?)?.toInt() ?? 0,
            reason: retReason != null && retReason.isNotEmpty
                ? retReason
                : null,
            createdAt: retDt,
          ),
        );

        final returnItems =
            ret['sale_return_items'] as List<dynamic>? ?? const [];
        for (final ri in returnItems) {
          if (ri is! Map) continue;
          final saleItemId = ri['sale_item_id']?.toString();
          if (saleItemId == null || saleItemId.isEmpty) continue;

          final qty = (ri['quantity'] as num?)?.toInt() ?? 0;
          final refundAmt = (ri['total_amount_minor'] as num?)?.toInt() ?? 0;
          final condition = ri['restock_condition']?.toString();
          final restockAction = switch (condition) {
            'available' => 'Return to Stock',
            'damaged' => 'Damaged',
            'none' => 'Not Restocked',
            _ => condition != null && condition.isNotEmpty ? condition : null,
          };

          final detail = CustomerItemReturnDetail(
            returnId: retId,
            returnNumber: retNum,
            quantity: qty,
            refundMinor: refundAmt,
            restockAction: restockAction,
            reason: retReason != null && retReason.isNotEmpty
                ? retReason
                : null,
            returnedAt: retDt,
          );

          itemReturnsMap.putIfAbsent(saleItemId, () => []).add(detail);
        }
      }

      final rawItems = row['sale_items'] as List<dynamic>? ?? const [];
      var totalSaleQty = 0;
      var totalReturnedQty = 0;
      final items = <CustomerPurchaseItem>[];

      for (final it in rawItems) {
        if (it is! Map) continue;
        final itemId = it['id']?.toString();
        final pId = it['product_id'] as String?;
        final qty = (it['quantity'] as num?)?.toInt() ?? 1;
        totalSaleQty += qty;
        final pName = (it['product_name_snapshot'] as String? ?? '').trim();
        final vTitle = it['variant_title_snapshot'] as String?;
        final sku = (it['sku_snapshot'] as String? ?? '').trim();
        final lineTotal = (it['line_total_minor'] as num?)?.toInt() ?? 0;
        final unitPrice = (it['unit_price_minor'] as num?)?.toInt() ?? 0;
        final imageUrl = pId != null ? imagesMap[pId] : null;

        final itemReturns = itemId != null
            ? (itemReturnsMap[itemId] ?? const <CustomerItemReturnDetail>[])
            : const <CustomerItemReturnDetail>[];
        final retQty = itemReturns.fold<int>(0, (sum, r) => sum + r.quantity);
        final refMinor = itemReturns.fold<int>(
          0,
          (sum, r) => sum + r.refundMinor,
        );
        totalReturnedQty += retQty;

        items.add(
          CustomerPurchaseItem(
            id: itemId,
            productName: pName.isNotEmpty ? pName : 'Product',
            variantTitle: vTitle,
            sku: sku,
            quantity: qty,
            lineTotalMinor: lineTotal,
            unitPriceMinor: unitPrice,
            imageUrl: imageUrl,
            returns: itemReturns,
            returnedQuantity: retQty,
            refundMinor: refMinor,
          ),
        );
      }

      final returnStatus = deriveSaleLifecycleStatus(
        rawSaleStatus: status,
        totalPurchasedQty: totalSaleQty,
        totalReturnedQty: totalReturnedQty,
        returnedAmountMinor: returnedTotalMinor,
      );

      records.add(
        CustomerPurchaseRecord(
          saleId: saleId,
          saleNumber: saleNumber,
          date: date,
          locationName: locationName,
          totalMinor: totalMinor,
          returnedTotalMinor: returnedTotalMinor,
          currencyCode: currencyCode,
          paymentMethod: paymentMethod,
          returnStatus: returnStatus,
          items: items,
          returns: saleReturnsSummaries,
        ),
      );
    }

    return records;
  }
}
