part of '../sales_repository.dart';

extension SalesRepositoryReturns on SalesRepository {
  /// Processes a sale return / refund, restocking items and creating ledger entries.
  Future<Map<String, dynamic>> processSaleReturn({
    required String businessId,
    required String saleId,
    required String reason,
    String refundMethod = 'original_payment',
    required List<Map<String, dynamic>> items,
    String quoteToken = '',
    String? idempotencyKey,
  }) async {
    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final effectiveIdempotencyKey =
            idempotencyKey ?? 'ret_${DateTime.now().microsecondsSinceEpoch}';
        final response = await sb.rpc(
          'process_sale_return',
          params: {
            'payload': {
              'business_id': businessId,
              'sale_id': saleId,
              'reason': reason,
              'refund_method': refundMethod,
              'items': items.map((it) {
                final m = Map<String, dynamic>.from(it);
                m['restock_condition'] ??=
                    m['restock_disposition'] ?? 'available';
                return m;
              }).toList(),
              'quote_token': quoteToken,
              'idempotency_key': effectiveIdempotencyKey,
            },
          },
        );
        if (response is Map &&
            response['success'] == true &&
            response['return_id'] != null) {
          SalesChangeNotifier.instance.notifySalesChanged();
          InventoryChangeNotifier.instance.notifyInventoryChanged();
          CustomerChangeNotifier.instance.notifyCustomerChanged();
          ReportingRefreshCoordinator.instance.notifySalesDataChanged(
            businessId: businessId,
          );
          return Map<String, dynamic>.from(response);
        }
      } catch (e) {
        AppLogger.warn('SalesRepository', 'Remote process_sale_return failed: $e');
        rethrow;
      }
    }

    // In-memory fallback
    final quote = await quoteSaleReturn(
      businessId: businessId,
      saleId: saleId,
      items: items,
    );
    final sale = SalesRepository._localSales.firstWhere(
      (s) => s.id == saleId || s.saleNumber == saleId,
      orElse: () => throw StateError('Sale $saleId not found in local records'),
    );
    final now = DateTime.now();
    final dayStr = DateFormat('yyyyMMdd').format(now);
    final returnNumber =
        'RET-$dayStr-${(SalesRepository._localSaleReturns.length + 1).toString().padLeft(4, '0')}';
    final returnId = 'ret_${now.microsecondsSinceEpoch}';

    final lines = <SaleReturnLine>[];
    for (final requested in items) {
      final saleItemId = requested['sale_item_id'] as String?;
      final variantId = requested['variant_id'] as String?;
      final qty = (requested['quantity'] as num).toInt();
      final restockCondition =
          (requested['restock_condition'] as String?) ?? 'available';

      final originalItem = sale.items.firstWhere(
        (it) =>
            it.id == saleItemId ||
            (variantId != null && it.variantId == variantId),
      );

      final returned = SalesRepository._localSaleReturns
          .where((r) => r.saleId == sale.id && r.status == 'completed')
          .expand((r) => r.lines)
          .where((l) => l.saleItemId == originalItem.id)
          .fold<int>(0, (sum, l) => sum + l.quantity);

      if (qty <= 0) {
        throw StateError('Return quantity must be greater than zero');
      }
      if (returned + qty > originalItem.quantity) {
        throw StateError(
          'Cannot return more than returnable quantity for item ${originalItem.id}',
        );
      }
      final prevTotal = SalesRepository._localSaleReturns
          .where((r) => r.saleId == sale.id && r.status == 'completed')
          .expand((r) => r.lines)
          .where((l) => l.saleItemId == originalItem.id)
          .fold<int>(0, (sum, l) => sum + l.totalMinor);
      final prevTax = SalesRepository._localSaleReturns
          .where((r) => r.saleId == sale.id && r.status == 'completed')
          .expand((r) => r.lines)
          .where((l) => l.saleItemId == originalItem.id)
          .fold<int>(0, (sum, l) => sum + l.taxMinor);
      final prevSubtotal = prevTotal - prevTax;

      int subtotal = 0;
      int tax = 0;
      if (returned + qty == originalItem.quantity) {
        subtotal = originalItem.taxableAmountMinor - prevSubtotal;
        tax = originalItem.taxMinor - prevTax;
      } else {
        subtotal =
            (originalItem.taxableAmountMinor *
                    (returned + qty) /
                    originalItem.quantity)
                .round() -
            prevSubtotal;
        tax =
            (originalItem.taxMinor * (returned + qty) / originalItem.quantity)
                .round() -
            prevTax;
      }
      final total = subtotal + tax;

      lines.add(
        SaleReturnLine(
          saleItemId: originalItem.id,
          quantity: qty,
          restockCondition: restockCondition,
          totalMinor: total,
          taxMinor: tax,
          originalItem: originalItem,
        ),
      );

      if (restockCondition == 'available' && originalItem.variantId != null) {
        InventoryChangeNotifier.instance.notifyInventoryChanged();
      }
    }

    final createdReturn = SaleReturn(
      id: returnId,
      saleId: sale.id,
      number: returnNumber,
      saleNumber: sale.saleNumber,
      customer: sale.customerName ?? 'Walk-in',
      location: 'Original Location',
      createdAt: now,
      status: 'completed',
      reason: reason,
      currencyCode: sale.currencyCode,
      totalMinor: quote.totalMinor,
      lines: lines,
    );

    SalesRepository._localSaleReturns.insert(0, createdReturn);
    SalesChangeNotifier.instance.notifySalesChanged();
    InventoryChangeNotifier.instance.notifyInventoryChanged();
    CustomerChangeNotifier.instance.notifyCustomerChanged();
    ReportingRefreshCoordinator.instance.notifySalesDataChanged(
      businessId: businessId,
    );

    return {
      'success': true,
      'return_id': returnId,
      'return_number': returnNumber,
      'items_count': lines.length,
      'refund_subtotal_minor': quote.subtotalMinor,
      'refund_tax_minor': quote.taxMinor,
      'refund_total_minor': quote.totalMinor,
      'currency_code': sale.currencyCode,
      'status': 'completed',
    };
  }

  Future<SaleReturnQuote> quoteSaleReturn({
    required String businessId,
    required String saleId,
    List<Map<String, dynamic>> items = const [],
  }) async {
    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final response = await sb.rpc(
          'quote_sale_return',
          params: {
            'payload': {
              'business_id': businessId,
              'sale_id': saleId,
              'items': items,
            },
          },
        );
        return SaleReturnQuote.fromJson(
          Map<String, dynamic>.from(response as Map),
        );
      } catch (e) {
        AppLogger.warn('SalesRepository', 'Remote quote_sale_return failed: $e');
        rethrow;
      }
    }

    // In-memory fallback
    final sale = SalesRepository._localSales.firstWhere(
      (s) => s.id == saleId || s.saleNumber == saleId,
      orElse: () => throw StateError('Sale $saleId not found in local state'),
    );

    final returnables = <ReturnableSaleItem>[];
    for (final item in sale.items) {
      final returnedQty = SalesRepository._localSaleReturns
          .where((r) => r.saleId == sale.id && r.status == 'completed')
          .expand((r) => r.lines)
          .where((l) => l.saleItemId == item.id)
          .fold<int>(0, (sum, l) => sum + l.quantity);
      returnables.add(
        ReturnableSaleItem(
          item: item,
          returnedQuantity: returnedQty,
          returnableQuantity: item.quantity - returnedQty,
        ),
      );
    }

    int refundSubtotal = 0;
    int refundTax = 0;
    int refundTotal = 0;

    for (final requested in items) {
      final saleItemId = requested['sale_item_id'] as String?;
      final variantId = requested['variant_id'] as String?;
      final qty = (requested['quantity'] as num).toInt();

      final line = returnables.firstWhere(
        (r) =>
            r.item.id == saleItemId ||
            (variantId != null && r.item.variantId == variantId),
      );

      final returned = line.returnedQuantity;
      final prevTotal = SalesRepository._localSaleReturns
          .where((r) => r.saleId == sale.id && r.status == 'completed')
          .expand((r) => r.lines)
          .where((l) => l.saleItemId == line.item.id)
          .fold<int>(0, (sum, l) => sum + l.totalMinor);
      final prevTax = SalesRepository._localSaleReturns
          .where((r) => r.saleId == sale.id && r.status == 'completed')
          .expand((r) => r.lines)
          .where((l) => l.saleItemId == line.item.id)
          .fold<int>(0, (sum, l) => sum + l.taxMinor);
      final prevSubtotal = prevTotal - prevTax;

      int subtotal = 0;
      int tax = 0;
      if (returned + qty == line.item.quantity) {
        subtotal = line.item.taxableAmountMinor - prevSubtotal;
        tax = line.item.taxMinor - prevTax;
      } else {
        subtotal =
            (line.item.taxableAmountMinor *
                    (returned + qty) /
                    line.item.quantity)
                .round() -
            prevSubtotal;
        tax =
            (line.item.taxMinor * (returned + qty) / line.item.quantity)
                .round() -
            prevTax;
      }
      final total = subtotal + tax;
      refundSubtotal += subtotal;
      refundTax += tax;
      refundTotal += total;
    }

    return SaleReturnQuote(
      saleId: sale.id,
      saleNumber: sale.saleNumber,
      currencyCode: sale.currencyCode,
      token: 'quote_${DateTime.now().microsecondsSinceEpoch}',
      items: returnables,
      subtotalMinor: refundSubtotal,
      taxMinor: refundTax,
      totalMinor: refundTotal,
      paymentMethods: const ['Cash'],
    );
  }

  Future<List<SaleReturn>> getSaleReturns({
    required String businessId,
    String? saleId,
    String? locationId,
    String search = '',
    int limit = 100,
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
      // 1. Try authorized RPC list_sale_returns (prepared in migration 048)
      try {
        final res = await sb.rpc(
          'list_sale_returns',
          params: {
            'payload': {
              'business_id': businessId,
              if (locationId != null &&
                  locationId.isNotEmpty &&
                  locationId != 'all')
                'location_id': locationId,
              if (saleId != null && saleId.isNotEmpty) 'sale_id': saleId,
              'search': search,
              'limit': limit,
              'offset': offset,
            },
          },
        );
        if (res is Map && res['returns'] is List) {
          final list = (res['returns'] as List)
              .map(
                (row) =>
                    SaleReturn.fromJson(Map<String, dynamic>.from(row as Map)),
              )
              .toList();
          return list;
        }
      } catch (e) {
        if (SalesRepository._isAuthorizationError(e)) {
          AppLogger.warn('SalesRepository', 'list_sale_returns authorization rejected: $e');
          rethrow;
        }
        AppLogger.warn('SalesRepository', 'list_sale_returns RPC fallback: $e');
      }

      // 2. Try authorized canonical reporting RPC get_sales_transactions (transaction_type='return')
      try {
        final transactions = await getSalesTransactions(
          businessId: businessId,
          locationId: locationId,
          transactionType: 'return',
          search: search,
          limit: limit,
          offset: offset,
        );
        final list = transactions
            .where((t) => t.isReturn && (saleId == null || t.saleId == saleId))
            .map((t) {
              final lines = t.items.map((it) {
                final map = it is Map
                    ? Map<String, dynamic>.from(it)
                    : <String, dynamic>{};
                return SaleReturnLine.fromJson(map);
              }).toList();

              return SaleReturn(
                id: t.returnId ?? t.transactionId,
                saleId: t.saleId,
                number: t.returnNumber ?? '',
                saleNumber: t.saleNumber,
                customer: t.customerName,
                location: t.locationName,
                locationId: t.locationId,
                createdAt: t.eventAt,
                status: t.displayStatus,
                reason: 'Customer Return',
                currencyCode: 'INR',
                totalMinor: t.returnedTotalMinor > 0
                    ? t.returnedTotalMinor
                    : t.transactionAmountMinor.abs(),
                lines: lines,
              );
            })
            .toList();
        return list;
      } catch (e) {
        if (SalesRepository._isAuthorizationError(e)) {
          AppLogger.warn('SalesRepository', 'get_sales_transactions return authorization rejected: $e');
          rethrow;
        }
        AppLogger.warn('SalesRepository', 'get_sales_transactions return fallback: $e');
      }

      // 3. Direct table query fallback for sale_returns (when RPCs have schema drift / missing columns)
      try {
        var query = sb
            .from('sale_returns')
            .select(
              'id, sale_id, return_number, location_id, reason, refund_subtotal_minor, refund_tax_minor, refund_total_minor, refund_method, status, created_at, sales(sale_number, customers(name)), locations(name)',
            )
            .eq('business_id', businessId)
            .eq('status', 'completed');
        if (locationId != null &&
            locationId.isNotEmpty &&
            locationId != 'all') {
          query = query.eq('location_id', locationId);
        }
        if (saleId != null && saleId.isNotEmpty) {
          query = query.eq('sale_id', saleId);
        }
        final rows = await query
            .order('created_at', ascending: false)
            .limit(limit);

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
            lines: const [],
          );
        }).toList();
        return list;
      } catch (e) {
        if (SalesRepository._isAuthorizationError(e)) {
          rethrow;
        }
        AppLogger.warn('SalesRepository', 'direct sale_returns table fallback error: $e');
        if (SalesRepository._localSaleReturns.isEmpty) rethrow;
      }
    }

    return SalesRepository._localSaleReturns
        .where((r) => saleId == null || r.saleId == saleId)
        .toList();
  }

  Future<Map<String, String>> getReturnProductImages({
    required String businessId,
    required List<String> productIds,
  }) async {
    if (productIds.isEmpty) return {};
    final images = <String, String>{};
    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final pendingPaths = <String, String>{};
        const chunkSize = 50;
        for (var i = 0; i < productIds.length; i += chunkSize) {
          final chunk = productIds.sublist(
            i,
            i + chunkSize > productIds.length
                ? productIds.length
                : i + chunkSize,
          );
          final rows = await sb
              .from('product_media')
              .select('product_id, storage_path, is_primary')
              .eq('business_id', businessId)
              .inFilter('product_id', chunk)
              .order('is_primary', ascending: false)
              .limit(500);
          for (final row in rows as List) {
            final productId = row['product_id'] as String;
            final path = row['storage_path'] as String?;
            if (path != null && path.isNotEmpty) {
              pendingPaths.putIfAbsent(productId, () => path);
            }
          }
        }
        if (pendingPaths.isNotEmpty) {
          final signedUrls = await SignedMediaUrlService.instance.resolveUrls(
            client: sb,
            storagePaths: pendingPaths.values,
          );
          for (final entry in pendingPaths.entries) {
            final url = signedUrls[entry.value];
            if (url != null && url.isNotEmpty) {
              images.putIfAbsent(entry.key, () => url);
            }
          }
        }
      } catch (error, stackTrace) {
        AppLogger.swallowed('SalesRepository', 'Handled exception in getReturnProductImages', error, stackTrace);
      }
    }
    for (final id in productIds) {
      final media = ProductMediaRepository.instance.getMediaForProduct(id);
      if (media.isNotEmpty) {
        final primary =
            media.where((item) => item.isPrimary).firstOrNull ?? media.first;
        final url = primary.remoteUrl ?? primary.storagePath;
        if (url != null) images.putIfAbsent(id, () => url);
      }
    }
    return images;
  }
}
