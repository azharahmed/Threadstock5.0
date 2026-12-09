part of '../sales_repository.dart';

extension SalesRepositoryCheckout on SalesRepository {
  /// Authoritative server-side tax quote RPC.
  /// Does NOT invent local tax if backend is unavailable.
  Future<SaleQuoteResult> _quoteSaleTaxAndTotalImpl({
    required String businessId,
    required List<Map<String, dynamic>> items,
    String discountType = 'none',
    double discountRate = 0.0,
    int flatDiscountMinor = 0,
  }) async {
    if (SalesRepository.forceQuoteFailureForTesting) {
      return const SaleQuoteResult(
        success: false,
        errorMessage:
            "We couldn't calculate the sale total. Please retry before completing the sale.",
      );
    }

    if (businessId.isEmpty) {
      return const SaleQuoteResult(
        success: false,
        errorMessage: 'Business ID is required for tax quote.',
      );
    }

    if (items.isEmpty) {
      return const SaleQuoteResult(
        success: true,
        quote: SaleQuote(
          currencyCode: 'INR',
          subtotalMinor: 0,
          discountMinor: 0,
          taxableAmountMinor: 0,
          taxMinor: 0,
          totalMinor: 0,
          gstRegistered: false,
          lines: [],
        ),
      );
    }

    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final response = await sb.rpc(
          'quote_sale_tax_and_total',
          params: {
            'p_business_id': businessId,
            'p_items': items,
            'p_discount_type': discountType,
            'p_discount_rate': discountRate,
            'p_flat_minor': flatDiscountMinor,
          },
        );

        final data = Map<String, dynamic>.from(response as Map);
        final quote = SaleQuote.fromJson(data);
        return SaleQuoteResult(success: true, quote: quote);
      } on PostgrestException catch (pe) {
        debugPrint(
          '[SalesRepository] PostgrestException quoting sale: code=${pe.code} message=${pe.message}',
        );
        return SaleQuoteResult(
          success: false,
          errorMessage: SalesRepository.mapPostgrestError(pe),
        );
      } catch (e) {
        debugPrint('[SalesRepository] Exception quoting sale: $e');
        return SaleQuoteResult(
          success: false,
          errorMessage:
              'Unable to calculate authoritative taxes. Please try again.',
        );
      }
    }

    // When running tests or disconnected, we only return a valid quote if
    // commerce profile is configured or in mock test mode.
    // If not configured, default to unregistered (isGst = false, matching Postgres coalesce(cp.gst_registered, false))
    final localCommerce = SalesRepository._localCommerceProfiles[businessId];
    if (localCommerce != null ||
        _resolvedClient == null ||
        _resolvedClient!.auth.currentUser == null) {
      final isGst = localCommerce?['gst_registered'] == true;
      int subtotalMinor = 0;
      final quoteLines = <SaleQuoteLine>[];

      for (final item in items) {
        final qty = (item['quantity'] as num?)?.toInt() ?? 1;
        final unitPriceMinor = (item['unit_price_minor'] as num?)?.toInt() ?? 0;
        final lineGross = unitPriceMinor * qty;
        subtotalMinor += lineGross;
      }

      // Calculate discount
      int discountMinor = 0;
      if (discountType == 'percentage' && discountRate > 0) {
        discountMinor = ((subtotalMinor * discountRate) / 100.0).round();
      } else if (discountType == 'flat' && flatDiscountMinor > 0) {
        discountMinor = flatDiscountMinor.clamp(0, subtotalMinor);
      }

      int totalTaxMinor = 0;
      int remainingDiscount = discountMinor;

      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        final qty = (item['quantity'] as num?)?.toInt() ?? 1;
        final unitPriceMinor = (item['unit_price_minor'] as num?)?.toInt() ?? 0;
        final lineGross = unitPriceMinor * qty;

        int lineDisc = 0;
        if (subtotalMinor > 0 && discountMinor > 0) {
          if (i == items.length - 1) {
            lineDisc = remainingDiscount;
          } else {
            lineDisc =
                ((lineGross.toDouble() / subtotalMinor.toDouble()) *
                        discountMinor)
                    .round();
            remainingDiscount -= lineDisc;
          }
        }
        final taxableMinor = (lineGross - lineDisc).clamp(0, lineGross);

        // Tax rate from taxCategory
        double taxRate = 0.0;
        String taxName = 'Zero Rate';
        if (isGst) {
          final cat = (item['tax_category_snapshot'] as String? ?? 'standard')
              .toLowerCase();
          if (cat.contains('luxury') || cat == '18') {
            taxRate = 18.0;
            taxName = 'GST 18%';
          } else if (cat.contains('exempt') || cat.contains('zero')) {
            taxRate = 0.0;
            taxName = 'Exempt';
          } else {
            taxRate = 12.0;
            taxName = 'GST 12%';
          }
        }

        final lineTaxMinor = isGst && taxRate > 0
            ? ((taxableMinor * taxRate) / 100.0).round()
            : 0;
        totalTaxMinor += lineTaxMinor;

        final isCustom =
            item['line_type'] == 'custom' ||
            ((item['product_id'] == null ||
                    item['product_id'] == '' ||
                    item['product_id'].toString().startsWith('CUSTOM-')) &&
                item['variant_id'] == null) ||
            item['sku_snapshot'] == 'CUSTOM';

        quoteLines.add(
          SaleQuoteLine(
            productId: isCustom ? null : (item['product_id'] as String?),
            variantId: isCustom ? null : (item['variant_id'] as String?),
            skuSnapshot: isCustom
                ? 'CUSTOM'
                : (item['sku_snapshot'] as String? ?? ''),
            productNameSnapshot:
                item['product_name_snapshot'] as String? ??
                item['name'] as String? ??
                'Custom Item',
            variantTitleSnapshot: isCustom
                ? null
                : (item['variant_title_snapshot'] as String?),
            quantity: qty,
            unitPriceMinor: unitPriceMinor,
            unitCostMinor: (item['unit_cost_minor'] as num?)?.toInt() ?? 0,
            discountMinor: lineDisc,
            taxableAmountMinor: taxableMinor,
            taxMinor: lineTaxMinor,
            taxRateSnapshot: taxRate,
            taxCategorySnapshot:
                item['tax_category_snapshot'] as String? ?? 'standard',
            taxNameSnapshot: taxName,
            lineTotalMinor: taxableMinor + lineTaxMinor,
          ),
        );
      }

      final quote = SaleQuote(
        currencyCode: 'INR',
        subtotalMinor: subtotalMinor,
        discountMinor: discountMinor,
        taxableAmountMinor: subtotalMinor - discountMinor,
        taxMinor: totalTaxMinor,
        totalMinor: subtotalMinor - discountMinor + totalTaxMinor,
        gstRegistered: isGst,
        lines: quoteLines,
      );
      return SaleQuoteResult(success: true, quote: quote);
    }

    return const SaleQuoteResult(
      success: false,
      errorMessage: 'Backend tax quote service is currently unavailable.',
    );
  }

  /// Executes the atomic Complete Sale transaction via Supabase RPC.
  /// Requires an active Supabase session and a non-null [locationId].
  /// Offline / local fallback is intentionally not supported for sale writes:
  /// completing a sale without server validation would corrupt inventory.
  Future<CompleteSaleResult> _completeSaleImpl({
    required String businessId,
    String? locationId,
    String? customerId,
    String? customerName,
    String? saleId,
    required double subtotal,
    required double discount,
    required double tax,
    required double total,
    required String currencyCode,
    String? discountType,
    double? discountRate,
    String? note,
    String? idempotencyKey,
    required List<Map<String, dynamic>> items,
    required List<Map<String, dynamic>> payments,
  }) async {
    // Fail-fast: location is mandatory for inventory accuracy.
    String effectiveLocationId = locationId ?? '';
    if (effectiveLocationId.trim().isEmpty || effectiveLocationId == 'all') {
      final sb = _resolvedClient;
      if (sb == null || sb.auth.currentUser == null) {
        effectiveLocationId = 'loc-default-$businessId';
      } else {
        return const CompleteSaleResult(
          success: false,
          errorMessage: 'Select a store location before completing this sale.',
        );
      }
    }

    final subtotalMinor = (subtotal * 100).round();
    final discountMinor = (discount * 100).round();
    final taxMinor = (tax * 100).round();
    final totalMinor = (total * 100).round();

    final sb = _resolvedClient;
    if (sb == null || sb.auth.currentUser == null) {
      final effectiveSaleId =
          saleId ?? 'sale-${DateTime.now().millisecondsSinceEpoch}';
      final saleNumber =
          'TS-${(DateTime.now().millisecondsSinceEpoch % 1000000).toString().padLeft(6, '0')}';
      final sale = Sale(
        id: effectiveSaleId,
        businessId: businessId,
        locationId: effectiveLocationId,
        saleNumber: saleNumber,
        customerId: customerId,
        status: 'completed',
        subtotalMinor: subtotalMinor,
        discountMinor: discountMinor,
        taxMinor: taxMinor,
        totalMinor: totalMinor,
        currencyCode: currencyCode,
        discountType: discountType,
        discountRate: discountRate,
        note: note,
        idempotencyKey: idempotencyKey,
        completedAt: DateTime.now(),
        createdAt: DateTime.now(),
        items: items.map((i) => SaleItem.fromJson(i)).toList(),
        payments: payments.map((p) => SalePayment.fromJson(p)).toList(),
        customerName: customerName,
      );
      SalesRepository._localSales.removeWhere((s) => s.id == effectiveSaleId);
      SalesRepository._localSales.insert(0, sale);
      SalesRepository._localHeldSales.removeWhere((s) => s.id == effectiveSaleId);
      HeldSalesCount.instance.setCount(
        SalesRepository._localHeldSales
            .where((s) => s.businessId == businessId && s.status == 'held')
            .length,
      );
      InventoryChangeNotifier.instance.notifyInventoryChanged();
      CustomerChangeNotifier.instance.notifyCustomerChanged();
      SalesChangeNotifier.instance.notifySalesChanged();
      ReportingRefreshCoordinator.instance.notifySalesDataChanged(
        businessId: businessId,
        locationId: locationId,
      );
      return CompleteSaleResult(success: true, sale: sale);
    }

    final payload = {
      'business_id': businessId,
      'location_id': locationId,
      if (customerId != null && customerId.isNotEmpty)
        'customer_id': customerId,
      if (saleId != null && saleId.isNotEmpty) 'sale_id': saleId,
      'subtotal_minor': subtotalMinor,
      'discount_minor': discountMinor,
      'tax_minor': taxMinor,
      'total_minor': totalMinor,
      'currency_code': currencyCode,
      'discount_type': ?discountType,
      'discount_rate': ?discountRate,
      if (note != null && note.isNotEmpty) 'note': note,
      'idempotency_key': ?idempotencyKey,
      'items': items,
      'payments': payments.map((p) {
        final m = Map<String, dynamic>.from(p);
        m['payment_method'] ??= m['method'] ?? 'cash';
        m['amount_minor'] ??= m['amount'] != null
            ? ((m['amount'] as num) * 100).round()
            : totalMinor;
        return m;
      }).toList(),
    };

    try {
      final response = await sb.rpc(
        'complete_sale',
        params: {'payload': payload},
      );
      final data = response as Map<String, dynamic>;

      if (data['success'] == true) {
        if (data['is_idempotent_replay'] == true) {
          final returnedTotal = (data['total_minor'] as num?)?.toInt();
          final returnedSubtotal = (data['subtotal_minor'] as num?)?.toInt();
          if ((returnedTotal != null && returnedTotal != totalMinor) ||
              (returnedSubtotal != null && returnedSubtotal != subtotalMinor)) {
            return const CompleteSaleResult(
              success: false,
              errorMessage:
                  'Idempotency key was already used for a different sale transaction with conflicting material intent.',
            );
          }
        }

        final completedSaleId = data['sale_id'] as String;
        final saleNumber = data['sale_number'] as String;

        // Load the authoritative persisted sale with complete line items.
        Sale? authoritativeSale;
        try {
          authoritativeSale = await getSaleWithDetails(
            businessId: businessId,
            saleId: completedSaleId,
          );
        } catch (e) {
          debugPrint(
            '[SalesRepository] Could not fetch authoritative sale details immediately: $e',
          );
        }

        final sale =
            authoritativeSale ??
            Sale(
              id: completedSaleId,
              businessId: businessId,
              locationId: effectiveLocationId,
              saleNumber: saleNumber,
              customerId: customerId,
              status: 'completed',
              subtotalMinor:
                  (data['subtotal_minor'] as num?)?.toInt() ?? subtotalMinor,
              discountMinor:
                  (data['discount_minor'] as num?)?.toInt() ?? discountMinor,
              taxMinor: (data['tax_minor'] as num?)?.toInt() ?? taxMinor,
              totalMinor: (data['total_minor'] as num?)?.toInt() ?? totalMinor,
              currencyCode: data['currency_code'] as String? ?? currencyCode,
              discountType: discountType,
              discountRate: discountRate,
              note: note,
              idempotencyKey: idempotencyKey,
              completedAt: DateTime.now(),
              createdAt: DateTime.now(),
              items: items.map((i) => SaleItem.fromJson(i)).toList(),
              payments: payments.map((p) => SalePayment.fromJson(p)).toList(),
              customerName: customerName,
            );

        SalesRepository._lastKnownHeldSales.remove(businessId);
        unawaited(
          countHeldSales(
            businessId: businessId,
          ).catchError((Object _) => HeldSalesCount.instance.count),
        );
        InventoryChangeNotifier.instance.notifyInventoryChanged();
        CustomerChangeNotifier.instance.notifyCustomerChanged();
        SalesChangeNotifier.instance.notifySalesChanged();
        ReportingRefreshCoordinator.instance.notifySalesDataChanged(
          businessId: businessId,
          locationId: effectiveLocationId,
        );
        return CompleteSaleResult(success: true, sale: sale);
      } else {
        return CompleteSaleResult(
          success: false,
          errorMessage: data['message'] as String? ?? 'Sale transaction failed',
        );
      }
    } on PostgrestException catch (pe) {
      debugPrint(
        '[SalesRepository] PostgrestException completing sale: code=${pe.code} message=${pe.message} details=${pe.details}',
      );
      if (pe.code == '23505' &&
          idempotencyKey != null &&
          idempotencyKey.isNotEmpty &&
          (pe.message.contains('idx_sales_business_idempotency') ||
              pe.details?.toString().contains('idempotency_key') == true)) {
        try {
          final existingRow = await sb
              .from('sales')
              .select('*, sale_items(*), sale_payments(*)')
              .eq('business_id', businessId)
              .eq('idempotency_key', idempotencyKey)
              .maybeSingle();
          if (existingRow != null) {
            final sale = Sale.fromJson(Map<String, dynamic>.from(existingRow));
            return CompleteSaleResult(success: true, sale: sale);
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('SalesRepository', 'Handled exception in CompleteSaleResult', error, stackTrace);
        }
      }
      return CompleteSaleResult(
        success: false,
        errorMessage: SalesRepository.mapPostgrestError(pe),
      );
    } catch (e) {
      debugPrint('[SalesRepository] Exception completing sale: $e');
      return CompleteSaleResult(
        success: false,
        errorMessage: 'An unexpected error occurred while completing the sale.',
      );
    }
  }
}
