// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../sales_page.dart';

extension _SalesPageDataLoading on _SalesPageState {
  Future<Map<String, dynamic>> _fetchHistoryPage(
    SupabaseClient client,
    String businessId,
    String? locationId,
  ) async {
    final access = AuthorizationService.instance;
    final search = _searchController.text.trim();
    final offset = (_currentPage - 1) * _pageSize;
    if (_selectedTab == 1 &&
        access.can('sales.refund') &&
        !access.can('sales.view')) {
      final receipt = await client.rpc<Map<String, dynamic>>(
        'list_sale_returns',
        params: {
          'payload': {
            'business_id': businessId,
            'location_id': locationId,
            'search': search,
            'limit': _pageSize,
            'offset': offset,
          },
        },
      );
      final returns = receipt['returns'] as List;
      return {
        'total': receipt['total_count'],
        'returns': returns,
        'events': [
          for (final r in returns) {'id': r['id'], 'is_return': true},
        ],
      };
    }
    return client.rpc<Map<String, dynamic>>(
      'read_sales_history_page',
      params: {
        'p_business_id': businessId,
        'p_location_id': locationId,
        'p_search': search,
        'p_returns_only': _selectedTab == 1,
        'p_limit': _pageSize,
        'p_offset': offset,
      },
    );
  }

  Future<void> _loadTransactions() async {
    final loadToken = ++_salesLoadToken;
    final loadGeneration = CurrentBusinessService.instance.locationGeneration;
    if (mounted) {
      _updateState(() {
        _isLoadingTransactions = true;
        _transactionsError = null;
        _saleReturnsError = null;
        _isLoadingSaleReturns = true;
      });
    }
    try {
      SupabaseClient? sb;
      try {
        sb = Supabase.instance.client;
      } catch (error, stackTrace) {
        AppLogger.swallowed('SalesPage', 'Handled exception in _loadTransactions', error, stackTrace);
      }
      final businessId = CurrentBusinessService.instance.currentBusinessId;
      if (businessId == null || businessId.isEmpty) {
        if (mounted)
          _updateState(() {
            _isLoadingTransactions = false;
            _isLoadingSaleReturns = false;
          });
        return;
      }

      final requested = CurrentBusinessService.instance.currentLocationId;
      final locationId = requested == 'all' ? null : requested;
      if (requested == 'none' ||
          CurrentBusinessService.instance.currentInventoryLocationId ==
              'none') {
        throw StateError('Select an authorized store');
      }
      List<SaleReturn> returnsList = [];
      SalesOverviewMetrics metrics = SalesOverviewMetrics.empty;
      String? metricsErr;
      try {
        metrics = await SalesRepository.instance.getSalesOverviewMetrics(
          businessId: businessId,
          locationId: locationId,
        );
      } catch (e) {
        metricsErr = e.toString();
        AppLogger.warn('SalesPage', '_loadTransactions getSalesOverviewMetrics error: $e');
      }

      if (businessId.startsWith('biz_') || sb == null) {
        returnsList = await SalesRepository.instance.getSaleReturns(
          businessId: businessId,
          locationId: locationId,
        );
        final unifiedRows = await SalesRepository.instance.getSalesTransactions(
          businessId: businessId,
          locationId: locationId,
        );
        if (unifiedRows.isNotEmpty) {
          final list = unifiedRows.map((u) {
            final pItems = u.items.map((it) {
              final map = it is Map ? it : {};
              final lineTotalMinor =
                  ((map['line_total_minor'] ?? map['total_amount_minor'] ?? 0)
                          as num)
                      .toDouble();
              return _SaleItem(
                title:
                    map['product_name']?.toString() ??
                    u.productPreview ??
                    'Item',
                variantInfo:
                    map['variant_title']?.toString() ?? u.variantPreview ?? '—',
                price: _SalesPageState._salFormatCurrency(lineTotalMinor / 100.0),
                quantity: ((map['quantity'] ?? 1) as num).toInt(),
                sku: map['sku']?.toString() ?? u.skuPreview,
                saleItemId:
                    map['id']?.toString() ??
                    map['sale_item_id']?.toString() ??
                    '',
              );
            }).toList();

            return _SalesTransaction(
              id: u.type == SalesTransactionType.returnTransaction
                  ? (u.returnNumber ?? u.transactionId)
                  : u.saleNumber,
              rawSaleId: u.saleId,
              customerName: u.customerName,
              itemsSummary:
                  '${u.purchasedQuantity > 0 ? u.purchasedQuantity : (u.items.isNotEmpty ? u.items.length : 1)} item${(u.purchasedQuantity > 0 ? u.purchasedQuantity : (u.items.isNotEmpty ? u.items.length : 1)) == 1 ? '' : 's'}',
              location: u.locationName,
              paymentMethod: u.paymentMethod,
              totalAmount: u.formattedAmount,
              status: u.displayStatus,
              time: _SalesPageState._salFormatTime(u.eventAt.toIso8601String()),
              cashier: 'Cashier',
              paymentDetails: u.paymentMethod,
              dateTime: _SalesPageState._salFormatDateTime(u.eventAt.toIso8601String()),
              subtotal: _SalesPageState._salFormatCurrency(u.originalTotalMinor / 100.0),
              tax: null,
              totalWithTax: u.formattedAmount,
              items: pItems,
              rawTotal: u.rawTotal,
              primaryProductName: u.productPreview ?? 'Product Item',
              primaryVariantInfo: u.variantPreview ?? '—',
              primaryImageUrl: u.imageUrl,
              itemCount: u.purchasedQuantity > 0
                  ? u.purchasedQuantity
                  : u.returnedQuantity,
              locationId: u.locationId ?? '',
              createdAt: u.eventAt,
              derivedStatus: u.displayStatus,
              returnedAmountMinor: u.returnedTotalMinor,
              transactionType: u.type,
              returnId: u.returnId,
              returnNumber: u.returnNumber,
              transactionAmountMinor: u.transactionAmountMinor,
            );
          }).toList();

          if (mounted &&
              loadToken == _salesLoadToken &&
              loadGeneration ==
                  CurrentBusinessService.instance.locationGeneration) {
            _updateState(() {
              _transactions = list;
              _saleReturns = returnsList;
              _salesMetrics = metrics;
              _metricsError = metricsErr;
              _isLoadingTransactions = false;
              _isLoadingSaleReturns = false;
              _transactionsError = null;
            });
          }
          return;
        }
        if (mounted &&
            loadToken == _salesLoadToken &&
            loadGeneration ==
                CurrentBusinessService.instance.locationGeneration) {
          _updateState(() {
            _transactions = [];
            _saleReturns = returnsList;
            _salesMetrics = metrics;
            _metricsError = metricsErr;
            _isLoadingTransactions = false;
            _isLoadingSaleReturns = false;
            _transactionsError = null;
          });
        }
        return;
      }

      // Preload location mapping so locations never display "—"
      final locationNameMap = <String, String>{};
      try {
        final locs = await LocationRepository().getLocations(
          businessId: businessId,
        );
        for (final l in locs) {
          locationNameMap[l.id] = l.name;
        }
      } catch (e) {
        AppLogger.warn('SalesPage', 'Location map lookup fallback: $e');
      }

      final page = await _fetchHistoryPage(sb, businessId, locationId);
      if (!mounted || loadToken != _salesLoadToken) return;
      final total = page['total'] as int;
      final lastPage = total == 0 ? 1 : (total + _pageSize - 1) ~/ _pageSize;
      if (_currentPage > lastPage) {
        _currentPage = lastPage;
        await _loadTransactions();
        return;
      }
      final events = (page['events'] as List).cast<Map>();
      final saleIds = [
        for (final event in events)
          if (event['is_return'] == false) event['id'] as String,
      ];
      final eventReturns = {
        for (final event in events)
          if (event['is_return'] == true) event['id'] as String,
      };
      final names = {
        for (final event in events)
          event['id'] as String: event['customer'] as String?,
      };
      returnsList = (page['returns'] as List)
          .map((r) => SaleReturn.fromJson(Map<String, dynamic>.from(r as Map)))
          .toList();
      List<dynamic> rows = [];
      if (saleIds.isNotEmpty) {
        var query = sb
            .from('sales')
            .select(
              'id,sale_number,status,subtotal_minor,discount_minor,tax_minor,total_minor,currency_code,created_at,location_id,'
              'locations(id,name),sale_items(id,product_id,variant_id,sku_snapshot,product_name_snapshot,'
              'variant_title_snapshot,quantity,unit_price_minor,line_total_minor,tax_minor),sale_payments(payment_method,amount_minor)',
            )
            .eq('business_id', businessId)
            .inFilter('id', saleIds);
        if (locationId != null) query = query.eq('location_id', locationId);
        rows = await query.limit(saleIds.length);
      }
      // Extract unique product IDs to batch-fetch media images (from sales & returns)
      final productIds = <String>{};
      for (final row in rows) {
        final items = row['sale_items'] as List<dynamic>? ?? [];
        for (final it in items) {
          if (it is Map && it['product_id'] != null) {
            final pid = it['product_id'].toString();
            if (pid.isNotEmpty) productIds.add(pid);
          }
        }
      }
      for (final r in returnsList) {
        for (final line in r.lines) {
          final pid = line.originalItem.productId;
          if (pid != null && pid.isNotEmpty) {
            productIds.add(pid);
          }
        }
      }

      final productImageMap = <String, String>{};
      if (productIds.isNotEmpty) {
        try {
          final idList = productIds.toList();
          final pendingPaths = <String, String>{};
          const chunkSize = 50;
          for (var i = 0; i < idList.length; i += chunkSize) {
            final chunk = idList.sublist(
              i,
              i + chunkSize > idList.length ? idList.length : i + chunkSize,
            );
            final mediaRows = await sb
                .from('product_media')
                .select('product_id, storage_path, is_primary')
                .inFilter('product_id', chunk)
                .order('is_primary', ascending: false)
                .limit(500);
            for (final mRow in mediaRows as List) {
              final pid = mRow['product_id'] as String?;
              final sp = mRow['storage_path'] as String?;
              if (pid != null &&
                  sp != null &&
                  sp.isNotEmpty &&
                  !productImageMap.containsKey(pid) &&
                  !pendingPaths.containsKey(pid)) {
                pendingPaths[pid] = sp;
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
                productImageMap[entry.key] = url;
              }
            }
          }
        } catch (e) {
          AppLogger.warn('SalesPage', 'Media query fallback: $e');
        }

        // Local fallback check if any image still missing
        for (final pid in productIds) {
          if (!productImageMap.containsKey(pid)) {
            final local = ProductMediaRepository.instance.getMediaForProduct(
              pid,
            );
            if (local.isNotEmpty) {
              final prim = local.firstWhere(
                (m) => m.isPrimary,
                orElse: () => local.first,
              );
              final url = prim.remoteUrl ?? prim.storagePath;
              if (url != null && url.isNotEmpty) {
                productImageMap[pid] = url;
              }
            }
          }
        }
      }

      final list = rows.map((row) {
        final totalMinor = (row['total_minor'] as num?)?.toInt() ?? 0;
        final subtotalMinor =
            (row['subtotal_minor'] as num?)?.toInt() ?? totalMinor;
        final taxMinor = (row['tax_minor'] as num?)?.toInt();
        final createdAt = row['created_at'] as String? ?? '';
        final status = row['status'] as String? ?? 'completed';

        final locId = row['location_id'] as String? ?? '';
        final locEmbed = row['locations'];
        String locationName = '—';
        if (locEmbed is Map &&
            locEmbed['name'] != null &&
            (locEmbed['name'] as String).isNotEmpty) {
          locationName = locEmbed['name'] as String;
        } else if (locId.isNotEmpty && locationNameMap.containsKey(locId)) {
          locationName = locationNameMap[locId]!;
        }

        final customerName = names[row['id']] ?? '—';
        final payments = row['sale_payments'];
        final paymentMethod = payments is List && payments.isNotEmpty
            ? (payments.first as Map)['payment_method'] as String? ?? 'Cash'
            : 'Cash';

        final itemsList = row['sale_items'] as List<dynamic>? ?? [];
        final parsedItems = <_SaleItem>[];
        String primaryProdName = '';
        String primaryVariant = '';
        String? primaryImg;

        for (final it in itemsList) {
          if (it is! Map) continue;
          final pId = it['product_id'] as String?;
          final vId = it['variant_id'] as String?;
          final pName = (it['product_name_snapshot'] as String? ?? '').trim();
          final vTitle = (it['variant_title_snapshot'] as String? ?? '').trim();
          final sku = (it['sku_snapshot'] as String? ?? '').trim();
          final qty = (it['quantity'] as num?)?.toInt() ?? 1;
          final lineTotal =
              ((it['line_total_minor'] as num?)?.toDouble() ?? 0) / 100.0;
          final imgUrl = pId != null ? productImageMap[pId] : null;

          if (primaryProdName.isEmpty && pName.isNotEmpty) {
            primaryProdName = pName;
            primaryVariant = vTitle.isNotEmpty
                ? vTitle
                : (sku.isNotEmpty ? sku : 'Qty: $qty');
            primaryImg = imgUrl;
          }

          parsedItems.add(
            _SaleItem(
              title: pName.isNotEmpty ? pName : 'Product Item',
              variantInfo: vTitle.isNotEmpty
                  ? vTitle
                  : (sku.isNotEmpty ? 'SKU: $sku' : 'Qty: $qty'),
              price: _SalesPageState._salFormatCurrency(lineTotal),
              imageUrl: imgUrl,
              quantity: qty,
              productId: pId,
              variantId: vId,
              sku: sku,
              saleItemId: it['id']?.toString() ?? '',
            ),
          );
        }

        if (primaryProdName.isEmpty) {
          if (parsedItems.isNotEmpty) {
            primaryProdName = parsedItems.first.title;
            primaryVariant = parsedItems.first.variantInfo;
          } else {
            primaryProdName = 'No products recorded';
            primaryVariant = '—';
          }
        }

        final totalItemCount = parsedItems.fold<int>(
          0,
          (sum, i) => sum + i.quantity,
        );
        final itemsSummary = totalItemCount > 0
            ? '$totalItemCount item${totalItemCount == 1 ? '' : 's'}'
            : '—';

        final currency = row['currency_code'] as String? ?? 'INR';
        final totalFormatted = _SalesPageState._formatRecordedAmount(totalMinor, currency);
        final subtotalFormatted = _SalesPageState._formatRecordedAmount(
          subtotalMinor,
          currency,
        );
        final saleNumber = row['sale_number'] as String?;
        final rawId = row['id'] as String? ?? '';
        final displayId = (saleNumber != null && saleNumber.isNotEmpty)
            ? saleNumber
            : (rawId.isNotEmpty
                  ? '#${rawId.substring(0, rawId.length >= 8 ? 8 : rawId.length).toUpperCase()}'
                  : '#—');

        // Match returns to derive lifecycle status and returned amount
        final matchedReturns = returnsList
            .where(
              (r) =>
                  (rawId.isNotEmpty && r.saleId == rawId) ||
                  (r.saleId.isEmpty &&
                      saleNumber != null &&
                      saleNumber.isNotEmpty &&
                      r.saleNumber == saleNumber),
            )
            .where((r) => r.status == 'completed')
            .toList();

        final returnedAmountMinor = matchedReturns.fold<int>(
          0,
          (sum, r) => sum + r.totalMinor,
        );
        final totalReturnedQty = matchedReturns.fold<int>(
          0,
          (sum, r) => sum + r.quantity,
        );

        final derivedStatus = deriveSaleLifecycleStatus(
          rawSaleStatus: status,
          totalPurchasedQty: totalItemCount > 0
              ? totalItemCount
              : parsedItems.length,
          totalReturnedQty: totalReturnedQty,
          returnedAmountMinor: returnedAmountMinor,
        );

        return _SalesTransaction(
          id: displayId,
          rawSaleId: rawId,
          customerName: customerName,
          itemsSummary: itemsSummary,
          location: locationName,
          paymentMethod: paymentMethod,
          totalAmount: totalFormatted,
          status: derivedStatus,
          time: _SalesPageState._salFormatTime(createdAt),
          cashier: 'Cashier',
          paymentDetails: paymentMethod,
          dateTime: _SalesPageState._salFormatDateTime(createdAt),
          subtotal: subtotalFormatted,
          tax: taxMinor == null
              ? null
              : _SalesPageState._formatRecordedAmount(
                  taxMinor,
                  row['currency_code'] as String? ?? 'INR',
                ),
          totalWithTax: totalFormatted,
          items: parsedItems,
          rawTotal: totalMinor / 100.0,
          primaryProductName: primaryProdName,
          primaryVariantInfo: primaryVariant,
          primaryImageUrl: primaryImg,
          itemCount: totalItemCount > 0 ? totalItemCount : parsedItems.length,
          locationId: locId,
          createdAt: DateTime.tryParse(createdAt),
          derivedStatus: derivedStatus,
          returnedAmountMinor: returnedAmountMinor,
        );
      }).toList();

      final returnRows = returnsList
          .where((r) => eventReturns.contains(r.id))
          .map((r) {
            String? prodName;
            String? variantInfo;
            String? returnImg;
            if (r.lines.isNotEmpty) {
              final firstLine = r.lines.first;
              final orig = firstLine.originalItem;
              prodName = orig.productNameSnapshot.isNotEmpty
                  ? orig.productNameSnapshot
                  : 'Returned Item';
              final vTitle = orig.variantTitleSnapshot ?? orig.skuSnapshot;
              variantInfo = vTitle.isNotEmpty
                  ? '$vTitle • Returned ×${firstLine.quantity}'
                  : 'Returned ×${firstLine.quantity}';

              final pid = orig.productId;
              if (pid != null && pid.isNotEmpty) {
                returnImg = productImageMap[pid];
                if (returnImg == null || returnImg.isEmpty) {
                  final local = ProductMediaRepository.instance
                      .getMediaForProduct(pid);
                  if (local.isNotEmpty) {
                    returnImg =
                        local.first.remoteUrl ?? local.first.storagePath;
                  }
                }
              }
            }

            final pItems = r.lines.map((l) {
              final orig = l.originalItem;
              final pid = orig.productId;
              final img = pid != null ? productImageMap[pid] : null;
              return _SaleItem(
                title: orig.productNameSnapshot.isNotEmpty
                    ? orig.productNameSnapshot
                    : 'Returned Item',
                variantInfo: orig.variantTitleSnapshot ?? orig.skuSnapshot,
                price: _SalesPageState._salFormatCurrency(l.totalMinor / 100.0),
                imageUrl: img,
                quantity: l.quantity,
                productId: pid,
                variantId: l.variantId,
                sku: orig.skuSnapshot,
                saleItemId: l.saleItemId,
              );
            }).toList();

            final formattedRefund =
                '-${_SalesPageState._salFormatCurrency(r.totalMinor / 100.0)}';

            return _SalesTransaction(
              id: r.number,
              rawSaleId: r.saleId,
              customerName: r.customer,
              itemsSummary: '${r.quantity} item${r.quantity == 1 ? '' : 's'}',
              location: r.location,
              paymentMethod: 'Refund',
              totalAmount: formattedRefund,
              status: 'Returned',
              time: _SalesPageState._salFormatTime(r.createdAt.toIso8601String()),
              cashier: 'Cashier',
              paymentDetails: 'Refund',
              dateTime: _SalesPageState._salFormatDateTime(r.createdAt.toIso8601String()),
              subtotal: r.subtotalMinor == null
                  ? 'Unavailable'
                  : _SalesPageState._formatRecordedAmount(-r.subtotalMinor!, r.currencyCode),
              tax: r.taxMinor == null
                  ? null
                  : _SalesPageState._formatRecordedAmount(-r.taxMinor!, r.currencyCode),
              totalWithTax: _SalesPageState._formatRecordedAmount(
                -r.totalMinor,
                r.currencyCode,
              ),
              items: pItems,
              rawTotal: r.totalMinor / 100.0,
              primaryProductName: prodName ?? 'Returned Item',
              primaryVariantInfo: variantInfo ?? '—',
              primaryImageUrl: returnImg,
              itemCount: r.quantity,
              locationId: r.locationId ?? '',
              createdAt: r.createdAt,
              derivedStatus: 'Returned',
              returnedAmountMinor: r.totalMinor,
              transactionType: SalesTransactionType.returnTransaction,
              returnId: r.id,
              returnNumber: r.number,
              transactionAmountMinor: -r.totalMinor,
            );
          })
          .toList();

      final allCombined = [...list, ...returnRows];
      final eventOrder = {
        for (var i = 0; i < events.length; i++) events[i]['id']: i,
      };
      allCombined.sort(
        (a, b) => eventOrder[a.returnId ?? a.rawSaleId]!.compareTo(
          eventOrder[b.returnId ?? b.rawSaleId]!,
        ),
      );
      if (mounted &&
          loadToken == _salesLoadToken &&
          loadGeneration ==
              CurrentBusinessService.instance.locationGeneration) {
        _updateState(() {
          _serverTotal = total;
          _transactions = allCombined;
          _saleReturns = returnsList;
          _salesMetrics = metrics;
          _metricsError = metricsErr;
          _productImagesCache = productImageMap;
          _isLoadingTransactions = false;
          _isLoadingSaleReturns = false;
          _transactionsError = null;
        });
      }
    } catch (e) {
      AppLogger.warn('SalesPage', '_loadTransactions error: $e');
      if (mounted && loadToken == _salesLoadToken) {
        _updateState(() {
          _isLoadingTransactions = false;
          _saleReturns = [];
          _transactions = [];
          _serverTotal = null;
          _isLoadingSaleReturns = false;
          _saleReturnsError = 'Failed to load returns';
          _transactionsError =
              'Failed to load sales transactions. Please check your connection and retry.';
        });
      }
    }
  }

  List<_SalesTransaction> get _filteredTransactions {
    final query = _searchController.text.trim().toLowerCase();

    return _transactions.where((t) {
      if (_selectedTab == 1 && !t.isReturn) {
        return false;
      }
      if (_selectedTab == 2) {
        return false;
      }
      if (query.isNotEmpty) {
        final matches =
            t.id.toLowerCase().contains(query) ||
            (t.returnNumber?.toLowerCase().contains(query) ?? false) ||
            t.rawSaleId.toLowerCase().contains(query) ||
            t.customerName.toLowerCase().contains(query) ||
            t.location.toLowerCase().contains(query) ||
            t.paymentMethod.toLowerCase().contains(query) ||
            t.primaryProductName.toLowerCase().contains(query) ||
            t.primaryVariantInfo.toLowerCase().contains(query) ||
            t.items.any((it) => it.sku?.toLowerCase().contains(query) ?? false);
        if (!matches) return false;
      }
      return true;
    }).toList();
  }
}
