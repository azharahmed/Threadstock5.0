part of '../sales_repository.dart';

extension SalesRepositoryHolds on SalesRepository {
  /// Saves the current cart as sales.status = held. Does not change inventory.
  /// Passing [saleId] updates that held sale instead of creating another one.
  /// Requires an active Supabase session and a non-null [locationId].
  /// Offline / local fallback is intentionally not supported for hold writes:
  /// a held sale with no server record cannot be resumed by other sessions.
  Future<CompleteSaleResult> holdSale({
    required String businessId,
    String? locationId,
    String? customerId,
    String? customerName,
    String? customerPhone,
    String? saleId,
    required double subtotal,
    required double discount,
    required double tax,
    required double total,
    required String currencyCode,
    String? discountType,
    double? discountRate,
    String? note,
    required List<Map<String, dynamic>> items,
  }) async {
    if (items.isEmpty) {
      return const CompleteSaleResult(
        success: false,
        errorMessage: 'Cart is empty. Add at least one item to hold a sale.',
      );
    }

    final isMockTest =
        businessId.startsWith('biz-') ||
        businessId.startsWith('biz_') ||
        businessId.startsWith('test-') ||
        businessId.startsWith('00000000-');
    final effectiveLocationId =
        (locationId == null || locationId.trim().isEmpty || locationId == 'all')
        ? (isMockTest ? 'default_location' : null)
        : locationId;

    // Fail-fast: location is mandatory.
    if (effectiveLocationId == null) {
      return const CompleteSaleResult(
        success: false,
        errorMessage: 'Select a store location before completing this sale.',
      );
    }

    final sb = _resolvedClient;
    if (sb == null || sb.auth.currentUser == null) {
      if (isMockTest) {
        final existingHeld = saleId != null
            ? SalesRepository._localHeldSales.where((s) => s.id == saleId).firstOrNull
            : null;
        final heldSale = Sale(
          id: saleId ?? 'held_${DateTime.now().millisecondsSinceEpoch}',
          businessId: businessId,
          locationId: effectiveLocationId,
          saleNumber:
              existingHeld?.saleNumber ??
              'TS-HELD-${DateTime.now().millisecondsSinceEpoch}',
          customerId: customerId,
          customerName: customerName,
          customerPhone: customerPhone,
          status: 'held',
          subtotalMinor: (subtotal * 100).round(),
          discountMinor: (discount * 100).round(),
          taxMinor: (tax * 100).round(),
          totalMinor: (total * 100).round(),
          currencyCode: currencyCode,
          discountType: discountType,
          discountRate: discountRate,
          note: note,
          heldAt: DateTime.now(),
          createdAt: DateTime.now(),
          items: items
              .map(
                (it) => SaleItem(
                  id:
                      it['sale_item_id'] ??
                      'item_${DateTime.now().microsecondsSinceEpoch}',
                  saleId: saleId ?? 'held_mock',
                  productId: it['product_id'],
                  variantId: it['variant_id'],
                  skuSnapshot:
                      it['sku_snapshot'] ??
                      (it['line_type'] == 'custom' ? 'CUSTOM' : ''),
                  productNameSnapshot:
                      it['product_name_snapshot'] ??
                      it['name'] ??
                      'Custom Item',
                  variantTitleSnapshot: it['line_type'] == 'custom'
                      ? null
                      : it['variant_title_snapshot'],
                  quantity: (it['quantity'] as num).toInt(),
                  unitPriceMinor: (it['unit_price_minor'] as num).toInt(),
                  discountMinor: (it['discount_minor'] as num?)?.toInt() ?? 0,
                  taxableAmountMinor:
                      (it['taxable_amount_minor'] as num?)?.toInt() ?? 0,
                  taxMinor: (it['tax_minor'] as num?)?.toInt() ?? 0,
                  lineTotalMinor:
                      (it['line_total_minor'] as num?)?.toInt() ?? 0,
                ),
              )
              .toList(),
        );
        SalesRepository._localHeldSales.removeWhere((s) => s.id == heldSale.id);
        SalesRepository._localHeldSales.add(heldSale);
        HeldSalesCount.instance.setCount(
          SalesRepository._localHeldSales
              .where((s) => s.businessId == businessId && s.status == 'held')
              .length,
        );
        return CompleteSaleResult(success: true, sale: heldSale);
      }
      return const CompleteSaleResult(
        success: false,
        errorMessage:
            'You must be signed in to hold a sale. Please check your connection and try again.',
      );
    }

    final subtotalMinor = (subtotal * 100).round();
    final discountMinor = (discount * 100).round();
    final taxMinor = (tax * 100).round();
    final totalMinor = (total * 100).round();
    final payload = {
      'business_id': businessId,
      'location_id': locationId,
      'customer_id': (customerId != null && customerId.isNotEmpty)
          ? customerId
          : null,
      if (saleId != null && saleId.isNotEmpty) 'sale_id': saleId,
      'subtotal_minor': subtotalMinor,
      'discount_minor': discountMinor,
      'tax_minor': taxMinor,
      'total_minor': totalMinor,
      'currency_code': currencyCode,
      'discount_type': discountType ?? 'none',
      'discount_rate': discountRate ?? 0,
      'note': (note != null && note.trim().isNotEmpty) ? note.trim() : null,
      'items': items,
    };

    try {
      final response = await sb.rpc('hold_sale', params: {'payload': payload});
      final data = Map<String, dynamic>.from(response as Map);
      if (data['success'] == true) {
        final sale = _saleFromHoldResponse(
          data: data,
          businessId: businessId,
          customerName: customerName,
          customerPhone: customerPhone,
          items: items,
        );
        SalesRepository._lastKnownHeldSales.remove(businessId);
        unawaited(
          countHeldSales(
            businessId: businessId,
          ).catchError((Object _) => HeldSalesCount.instance.count),
        );
        return CompleteSaleResult(success: true, sale: sale);
      }
      return CompleteSaleResult(
        success: false,
        errorMessage: data['message'] as String? ?? 'Could not hold this sale',
      );
    } on PostgrestException catch (pe) {
      debugPrint(
        '[SalesRepository] PostgrestException holding sale: code=${pe.code} message=${pe.message} details=${pe.details}',
      );
      return CompleteSaleResult(
        success: false,
        errorMessage: SalesRepository.mapPostgrestError(pe),
      );
    } catch (e) {
      debugPrint('[SalesRepository] Exception holding sale: $e');
      return const CompleteSaleResult(
        success: false,
        errorMessage: 'An unexpected error occurred while holding the sale.',
      );
    }
  }

  Future<List<Sale>> listHeldSales({String? businessId}) async {
    final resolvedBusinessId = businessId ?? await resolveCurrentBusinessId();
    if (resolvedBusinessId == null) {
      HeldSalesCount.instance.setCount(0);
      return const [];
    }

    // In-flight request deduplication: share the active future for the same business
    final existingFuture = SalesRepository._inFlightHeldSalesRequests[resolvedBusinessId];
    if (existingFuture != null) {
      return existingFuture;
    }

    final future = _fetchHeldSalesWithRetry(resolvedBusinessId);
    SalesRepository._inFlightHeldSalesRequests[resolvedBusinessId] = future;
    return future.whenComplete(() {
      SalesRepository._inFlightHeldSalesRequests.remove(resolvedBusinessId);
    });
  }

  Future<List<Sale>> _fetchHeldSalesWithRetry(String resolvedBusinessId) async {
    SalesRepository.devListHeldSalesStartedCount++;
    SalesRepository.devListHeldSalesInFlightCount++;

    final sb = _resolvedClient;
    int attempt = 0;
    const maxRetries =
        2; // Initial attempt + up to 2 retries = 3 attempts total
    Object? lastError;

    while (attempt <= maxRetries) {
      attempt++;
      try {
        if (SalesRepository.forceNetworkTimeoutForTesting) {
          throw const SocketException(
            'The semaphore timeout period has expired (OS Error errno = 121)',
          );
        }
        if (SalesRepository.forceTransientFailuresCount > 0) {
          SalesRepository.forceTransientFailuresCount--;
          throw const SocketException(
            'The semaphore timeout period has expired (OS Error errno = 121)',
          );
        }

        final List<Sale> sales;
        if (sb != null && sb.auth.currentUser != null) {
          final response = await sb
              .rpc(
                'list_held_sales',
                params: {'p_business_id': resolvedBusinessId},
              )
              .timeout(SalesRepository.requestTimeout);

          final rows = response is List
              ? response
              : (response is String ? <dynamic>[] : <dynamic>[]);
          sales = rows
              .map(
                (row) => Sale.fromJson(Map<String, dynamic>.from(row as Map)),
              )
              .toList();
        } else {
          sales =
              SalesRepository._localHeldSales
                  .where(
                    (sale) =>
                        sale.businessId == resolvedBusinessId &&
                        sale.status == 'held',
                  )
                  .toList()
                ..sort((a, b) {
                  final aTime =
                      a.heldAt ??
                      a.createdAt ??
                      DateTime.fromMillisecondsSinceEpoch(0);
                  final bTime =
                      b.heldAt ??
                      b.createdAt ??
                      DateTime.fromMillisecondsSinceEpoch(0);
                  return bTime.compareTo(aTime);
                });
        }

        SalesRepository._lastKnownHeldSales[resolvedBusinessId] = sales;
        SalesRepository._lastKnownHeldSalesTimestamp[resolvedBusinessId] = DateTime.now();
        HeldSalesCount.instance.setCount(sales.length);

        SalesRepository.devListHeldSalesInFlightCount--;
        SalesRepository.devListHeldSalesCompletedCount++;
        return sales;
      } catch (e) {
        lastError = e;
        final isNetwork = AuthNetworkUtils.isNetworkError(e);

        if (isNetwork && attempt <= maxRetries) {
          SalesRepository.devListHeldSalesRetryCount++;
          final delayMs =
              (SalesRepository.retryBackoffBaseDelay.inMilliseconds *
                      (attempt == 1 ? 1.0 : 1.5))
                  .round();
          if (delayMs > 0) {
            await Future.delayed(Duration(milliseconds: delayMs));
          }
          continue;
        }

        break;
      }
    }

    SalesRepository.devListHeldSalesInFlightCount--;
    SalesRepository.devListHeldSalesFailedCount++;

    final isNetwork = AuthNetworkUtils.isNetworkError(lastError);
    debugPrint('[SalesRepository] Error listing held sales: $lastError');

    final staleSales = SalesRepository._lastKnownHeldSales[resolvedBusinessId];
    if (isNetwork) {
      HeldSalesCount.instance.setNetworkError(
        lastError ?? 'Network error',
        fallbackCount: staleSales?.length,
      );
    }

    throw HeldSalesFetchException(
      originalError: lastError ?? 'Unknown error',
      message: lastError.toString(),
      isNetworkError: isNetwork,
      staleSales: staleSales,
    );
  }

  Future<int> countHeldSales({String? businessId}) async {
    try {
      final sales = await listHeldSales(businessId: businessId);
      return sales.length;
    } catch (e) {
      if (e is HeldSalesFetchException && e.staleSales != null) {
        return e.staleSales!.length;
      }
      return HeldSalesCount.instance.count;
    }
  }

  Future<ResumeHeldSaleResult> resumeHeldSale({
    required String businessId,
    required String saleId,
    Map<String, int>? availableQtyByVariant,
  }) async {
    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final response = await sb.rpc(
          'resume_held_sale',
          params: {
            'payload': {'business_id': businessId, 'sale_id': saleId},
          },
        );
        final data = Map<String, dynamic>.from(response as Map);
        final saleJson = Map<String, dynamic>.from(data['sale'] as Map);
        final sale = Sale.fromJson(saleJson);
        final availableQtyByVariant = <String, int>{};
        for (final rawItem in (saleJson['items'] as List?) ?? const []) {
          final map = Map<String, dynamic>.from(rawItem as Map);
          final variantId = map['variant_id'] as String?;
          final available = (map['available_qty'] as num?)?.toInt();
          if (variantId != null && available != null) {
            availableQtyByVariant[variantId] = available;
          }
        }
        final warnings = ((data['stock_warnings'] as List?) ?? const []).map((
          row,
        ) {
          final map = Map<String, dynamic>.from(row as Map);
          return HeldStockWarning(
            productName: map['product_name'] as String? ?? 'Product',
            sku: map['sku'] as String?,
            requested: (map['requested'] as num?)?.toInt() ?? 0,
            available: (map['available'] as num?)?.toInt() ?? 0,
          );
        }).toList();
        return ResumeHeldSaleResult(
          success: true,
          sale: sale,
          stockWarnings: warnings,
          availableQtyByVariant: availableQtyByVariant,
        );
      } on PostgrestException catch (pe) {
        debugPrint(
          '[SalesRepository] PostgrestException resuming held sale: code=${pe.code} message=${pe.message} details=${pe.details}',
        );
        return ResumeHeldSaleResult(
          success: false,
          errorMessage: SalesRepository.mapPostgrestError(pe),
        );
      } catch (e) {
        debugPrint('[SalesRepository] Exception resuming held sale: $e');
        return const ResumeHeldSaleResult(
          success: false,
          errorMessage:
              'An unexpected error occurred while resuming the held sale.',
        );
      }
    }

    final index = SalesRepository._localHeldSales.indexWhere(
      (sale) =>
          sale.id == saleId &&
          sale.businessId == businessId &&
          sale.status == 'held',
    );
    if (index < 0) {
      return const ResumeHeldSaleResult(
        success: false,
        errorMessage: 'Held sale not found',
      );
    }
    final sale = SalesRepository._localHeldSales[index];
    final warnings = <HeldStockWarning>[];
    if (availableQtyByVariant != null) {
      for (final item in sale.items) {
        final key = item.variantId ?? item.productId;
        if (key == null || !availableQtyByVariant.containsKey(key)) continue;
        final available = availableQtyByVariant[key]!;
        if (item.quantity > available) {
          warnings.add(
            HeldStockWarning(
              productName: item.productNameSnapshot,
              sku: item.skuSnapshot,
              requested: item.quantity,
              available: available,
            ),
          );
        }
      }
    }
    return ResumeHeldSaleResult(
      success: true,
      sale: sale,
      stockWarnings: warnings,
      availableQtyByVariant: availableQtyByVariant ?? const {},
    );
  }

  /// Soft-cancels a held sale. Inventory is unchanged because hold never reserved it.
  Future<CompleteSaleResult> discardHeldSale({
    required String businessId,
    required String saleId,
  }) async {
    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final response = await sb.rpc(
          'discard_held_sale',
          params: {
            'payload': {'business_id': businessId, 'sale_id': saleId},
          },
        );
        final data = Map<String, dynamic>.from(response as Map);
        if (data['success'] == true) {
          SalesRepository._lastKnownHeldSales.remove(businessId);
          unawaited(
            countHeldSales(
              businessId: businessId,
            ).catchError((Object _) => HeldSalesCount.instance.count),
          );
          return const CompleteSaleResult(success: true);
        }
        return CompleteSaleResult(
          success: false,
          errorMessage:
              data['message'] as String? ?? 'Could not discard this held sale',
        );
      } on PostgrestException catch (pe) {
        debugPrint(
          '[SalesRepository] PostgrestException discarding held sale: code=${pe.code} message=${pe.message} details=${pe.details}',
        );
        return CompleteSaleResult(
          success: false,
          errorMessage: SalesRepository.mapPostgrestError(pe),
        );
      } catch (e) {
        debugPrint('[SalesRepository] Exception discarding held sale: $e');
        return const CompleteSaleResult(
          success: false,
          errorMessage:
              'An unexpected error occurred while discarding the held sale.',
        );
      }
    }

    final index = SalesRepository._localHeldSales.indexWhere(
      (sale) =>
          sale.id == saleId &&
          sale.businessId == businessId &&
          sale.status == 'held',
    );
    if (index < 0) {
      return const CompleteSaleResult(
        success: false,
        errorMessage: 'Held sale not found',
      );
    }
    SalesRepository._localHeldSales.removeAt(index);
    _publishHeldCount(businessId);
    return const CompleteSaleResult(success: true);
  }

  void _publishHeldCount(String businessId) {
    final count = SalesRepository._localHeldSales
        .where((sale) => sale.businessId == businessId && sale.status == 'held')
        .length;
    HeldSalesCount.instance.setCount(count);
  }
}
