// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/auth/auth_service.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/widgets/threadstock_page_header.dart';
import '../../../../core/responsive/responsive_values.dart';

import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/events/reporting_refresh_coordinator.dart';
import '../../../../core/storage/signed_media_url_service.dart';
import '../../../../core/responsive/desktop_layout.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../widgets/customers_view.dart';
import '../widgets/held_sales_view.dart';
import '../widgets/new_sale_view.dart';
import '../widgets/return_exchange_view.dart';
import '../widgets/sale_detail_view.dart';
import '../widgets/sale_invoice_view.dart';
import '../widgets/sales_analytics_view.dart';
import '../widgets/sale_complete_modal.dart';
import '../../data/sales_repository.dart';
import '../../domain/models/sale_return.dart';
import '../../domain/models/sales_overview_metrics.dart';
import '../../domain/models/sales_transaction_row.dart';
import '../widgets/return_items_dialog.dart';
import '../../domain/services/return_authorization_policy.dart';
import '../widgets/sale_returns_table.dart';
import '../widgets/sales_ui_components.dart';

import '../../../inventory/data/location_repository.dart';
import '../../../inventory/data/product_media_repository.dart';
import 'package:threadstock/core/logging/app_logger.dart';

enum SalesPageMode {
  analytics,
  overview,
  newSale,
  saleDetail,
  heldSales,
  invoice,
  customers,
  returnExchange,
}

class SalesPage extends StatefulWidget {
  const SalesPage({
    super.key,
    this.initialMode = SalesPageMode.analytics,
    this.initialSaleId = '',
    this.onTitleChanged,
    this.onModeRequested,
    this.onConfigureGst,
  });

  final SalesPageMode initialMode;
  final String initialSaleId;
  final ValueChanged<String>? onTitleChanged;
  final ValueChanged<SalesPageMode>? onModeRequested;
  final VoidCallback? onConfigureGst;

  @override
  State<SalesPage> createState() => _SalesPageState();
}

class _SaleItem {
  const _SaleItem({
    required this.title,
    required this.variantInfo,
    required this.price,
    this.imageUrl,
    this.quantity = 1,
    this.productId,
    this.variantId,
    this.sku,
    this.saleItemId = '',
  });

  final String title;
  final String variantInfo;
  final String price;
  final String? imageUrl;
  final int quantity;
  final String? productId;
  final String? variantId;
  final String? sku;
  final String saleItemId;
}

class _SalesTransaction {
  const _SalesTransaction({
    required this.id,
    required this.rawSaleId,
    required this.customerName,
    required this.itemsSummary,
    required this.location,
    required this.paymentMethod,
    required this.totalAmount,
    required this.status,
    required this.time,
    required this.cashier,
    required this.paymentDetails,
    required this.dateTime,
    required this.subtotal,
    required this.tax,
    required this.totalWithTax,
    required this.items,
    this.rawTotal = 0.0,
    this.primaryProductName = '',
    this.primaryVariantInfo = '',
    this.primaryImageUrl,
    this.itemCount = 0,
    this.locationId = '',
    this.createdAt,
    this.derivedStatus = 'Completed',
    this.returnedAmountMinor = 0,
    this.transactionType = SalesTransactionType.sale,
    this.returnId,
    this.returnNumber,
    this.transactionAmountMinor = 0,
  });

  final String id;
  final String rawSaleId;
  final String customerName;
  final String itemsSummary;
  final String location;
  final String paymentMethod;
  final String totalAmount;
  final String status;
  final String time;
  final String cashier;
  final String paymentDetails;
  final String dateTime;
  final String subtotal;
  final String? tax;
  final String totalWithTax;
  final List<_SaleItem> items;
  final double rawTotal;
  final String primaryProductName;
  final String primaryVariantInfo;
  final String? primaryImageUrl;
  final int itemCount;
  final String locationId;
  final DateTime? createdAt;
  final String derivedStatus;
  final int returnedAmountMinor;
  final SalesTransactionType transactionType;
  final String? returnId;
  final String? returnNumber;
  final int transactionAmountMinor;

  bool get isReturn =>
      transactionType == SalesTransactionType.returnTransaction;
  bool get isSale => transactionType == SalesTransactionType.sale;
}

class _SalesPageState extends State<SalesPage> {
  late SalesPageMode _mode;
  int _selectedTab = 0;
  late String _selectedSaleId;
  bool _isLoadingTransactions = true;
  String? _transactionsError;
  final Set<String> _selectedRowIds = {};
  final _searchController = TextEditingController();

  int _currentPage = 1;
  int _pageSize = 10;

  List<_SalesTransaction> _transactions = [];
  List<SaleReturn> _saleReturns = [];
  SalesOverviewMetrics _salesMetrics = SalesOverviewMetrics.empty;
  String? _metricsError;
  bool _isLoadingSaleReturns = false;
  String? _saleReturnsError;
  Map<String, String> _productImagesCache = {};

  int? _serverTotal;
  int _historyScopeGeneration = 0;
  Timer? _searchDebounce;
  void _onSalesChanged() {
    _loadTransactions();
  }

  void _resetHistoryScope() {
    _historyScopeGeneration++;
    if (_mode == SalesPageMode.saleDetail) {
      _mode = SalesPageMode.overview;
      widget.onTitleChanged?.call('Sales');
    }
    if (_selectedTab == 2 &&
        !AuthorizationService.instance.can('sales.refund')) {
      _selectedTab = 0;
    }
    _currentPage = 1;
    _selectedSaleId = '';
    _selectedRowIds.clear();
    _transactions = [];
    _saleReturns = [];
    _productImagesCache = {};
    _salesMetrics = SalesOverviewMetrics.empty;
    _serverTotal = null;
    _loadTransactions();
  }

  void _showPage(int page) {
    setState(() => _currentPage = page);
    _loadTransactions();
  }

  _SalesTransaction? get _selectedTransaction {
    try {
      return _transactions.firstWhere(
        (t) => t.id == _selectedSaleId || t.rawSaleId == _selectedSaleId,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    if (_mode == SalesPageMode.returnExchange &&
        !AuthorizationService.instance.can('sales.refund')) {
      _mode = SalesPageMode.overview;
    }
    if (_mode == SalesPageMode.newSale &&
        !AuthorizationService.instance.can('sales.create')) {
      _mode = SalesPageMode.overview;
    }
    if (_mode == SalesPageMode.customers &&
        !AuthorizationService.instance.can('customers.view')) {
      _mode = SalesPageMode.overview;
    }
    _selectedSaleId = widget.initialSaleId;
    _searchController.addListener(() {
      _searchDebounce?.cancel();
      _salesLoadToken++;
      setState(() => _currentPage = 1);
      _searchDebounce = Timer(
        const Duration(milliseconds: 200),
        _loadTransactions,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_mode == SalesPageMode.analytics) {
        widget.onTitleChanged?.call('Sales Analytics');
      } else if (_mode == SalesPageMode.saleDetail) {
        widget.onTitleChanged?.call('Sale $_selectedSaleId');
      } else if (_mode == SalesPageMode.newSale) {
        widget.onTitleChanged?.call('New Sale');
      } else if (_mode == SalesPageMode.heldSales) {
        widget.onTitleChanged?.call('Held Sales');
      } else if (_mode == SalesPageMode.invoice) {
        widget.onTitleChanged?.call('Invoice');
      } else if (_mode == SalesPageMode.customers) {
        widget.onTitleChanged?.call('Customers');
      } else if (_mode == SalesPageMode.returnExchange) {
        widget.onTitleChanged?.call('Return / Exchange');
      } else {
        widget.onTitleChanged?.call('Sales');
      }
    });
    _loadTransactions();
    SalesChangeNotifier.instance.addListener(_onSalesChanged);
    CurrentBusinessService.instance.addListener(_resetHistoryScope);
    AuthService.instance.addListener(_resetHistoryScope);
    AuthorizationService.instance.addListener(_resetHistoryScope);
    ReportingRefreshCoordinator.instance.addListener(_onSalesChanged);
  }

  @override
  void didUpdateWidget(covariant SalesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialMode != widget.initialMode) {
      setState(() {
        _mode = widget.initialMode;
        if (_mode == SalesPageMode.returnExchange &&
            !AuthorizationService.instance.can('sales.refund')) {
          _mode = SalesPageMode.overview;
        }
        if (_mode == SalesPageMode.newSale &&
            !AuthorizationService.instance.can('sales.create')) {
          _mode = SalesPageMode.overview;
        }
        if (_mode == SalesPageMode.customers &&
            !AuthorizationService.instance.can('customers.view')) {
          _mode = SalesPageMode.overview;
        }
      });
      if (_mode == SalesPageMode.analytics) {
        widget.onTitleChanged?.call('Sales Analytics');
      } else if (_mode == SalesPageMode.saleDetail) {
        widget.onTitleChanged?.call('Sale $_selectedSaleId');
      } else if (_mode == SalesPageMode.newSale) {
        widget.onTitleChanged?.call('New Sale');
      } else if (_mode == SalesPageMode.heldSales) {
        widget.onTitleChanged?.call('Held Sales');
      } else if (_mode == SalesPageMode.invoice) {
        widget.onTitleChanged?.call('Invoice');
      } else if (_mode == SalesPageMode.customers) {
        widget.onTitleChanged?.call('Customers');
      } else if (_mode == SalesPageMode.returnExchange) {
        widget.onTitleChanged?.call('Return / Exchange');
      } else {
        widget.onTitleChanged?.call('Sales');
      }
    }
    if (oldWidget.initialSaleId != widget.initialSaleId) {
      setState(() {
        _selectedSaleId = widget.initialSaleId;
      });
    }
  }

  @override
  void dispose() {
    SalesChangeNotifier.instance.removeListener(_onSalesChanged);
    CurrentBusinessService.instance.removeListener(_resetHistoryScope);
    AuthService.instance.removeListener(_resetHistoryScope);
    AuthorizationService.instance.removeListener(_resetHistoryScope);
    _searchDebounce?.cancel();
    ReportingRefreshCoordinator.instance.removeListener(_onSalesChanged);
    _searchController.dispose();
    super.dispose();
  }

  int _salesLoadToken = 0;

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
      setState(() {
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
          setState(() {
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
        debugPrint(
          '[SalesPage] _loadTransactions getSalesOverviewMetrics error: $e',
        );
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
                price: _salFormatCurrency(lineTotalMinor / 100.0),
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
              time: _salFormatTime(u.eventAt.toIso8601String()),
              cashier: 'Cashier',
              paymentDetails: u.paymentMethod,
              dateTime: _salFormatDateTime(u.eventAt.toIso8601String()),
              subtotal: _salFormatCurrency(u.originalTotalMinor / 100.0),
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
            setState(() {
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
          setState(() {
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
        debugPrint('[SalesPage] Location map lookup fallback: $e');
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
          final mediaRows = await sb
              .from('product_media')
              .select('product_id, storage_path, is_primary')
              .inFilter('product_id', productIds.toList())
              .order('is_primary', ascending: false);
          final pendingPaths = <String, String>{};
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
          debugPrint('[SalesPage] Media query fallback: $e');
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
              price: _salFormatCurrency(lineTotal),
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
        final totalFormatted = _formatRecordedAmount(totalMinor, currency);
        final subtotalFormatted = _formatRecordedAmount(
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
          time: _salFormatTime(createdAt),
          cashier: 'Cashier',
          paymentDetails: paymentMethod,
          dateTime: _salFormatDateTime(createdAt),
          subtotal: subtotalFormatted,
          tax: taxMinor == null
              ? null
              : _formatRecordedAmount(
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
                price: _salFormatCurrency(l.totalMinor / 100.0),
                imageUrl: img,
                quantity: l.quantity,
                productId: pid,
                variantId: l.variantId,
                sku: orig.skuSnapshot,
                saleItemId: l.saleItemId,
              );
            }).toList();

            final formattedRefund =
                '-${_salFormatCurrency(r.totalMinor / 100.0)}';

            return _SalesTransaction(
              id: r.number,
              rawSaleId: r.saleId,
              customerName: r.customer,
              itemsSummary: '${r.quantity} item${r.quantity == 1 ? '' : 's'}',
              location: r.location,
              paymentMethod: 'Refund',
              totalAmount: formattedRefund,
              status: 'Returned',
              time: _salFormatTime(r.createdAt.toIso8601String()),
              cashier: 'Cashier',
              paymentDetails: 'Refund',
              dateTime: _salFormatDateTime(r.createdAt.toIso8601String()),
              subtotal: r.subtotalMinor == null
                  ? 'Unavailable'
                  : _formatRecordedAmount(-r.subtotalMinor!, r.currencyCode),
              tax: r.taxMinor == null
                  ? null
                  : _formatRecordedAmount(-r.taxMinor!, r.currencyCode),
              totalWithTax: _formatRecordedAmount(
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
        setState(() {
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
      debugPrint('[SalesPage] _loadTransactions error: $e');
      if (mounted && loadToken == _salesLoadToken) {
        setState(() {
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

  static String _formatRecordedAmount(int minor, String code) {
    final sign = minor < 0 ? '-' : '';
    final value = minor.abs();
    final whole = NumberFormat.decimalPattern('en_IN').format(value ~/ 100);
    return '$sign$code $whole.${(value % 100).toString().padLeft(2, '0')}';
  }

  static String _salFormatCurrency(double amount) {
    if (amount >= 10000000) {
      return '₹${(amount / 10000000).toStringAsFixed(1)}Cr';
    }
    if (amount >= 100000) return '₹${(amount / 100000).toStringAsFixed(1)}L';
    if (amount >= 1000) {
      return '₹${amount.toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d+?)(?=(\d\d)+(\d)(?!\d))'), (m) => '${m[1]},')}';
    }
    return '₹${amount.toStringAsFixed(0)}';
  }

  static String _salFormatTime(String iso) {
    if (iso.isEmpty) return '—';
    try {
      final dt = DateTime.parse(iso).toLocal();
      final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final m = dt.minute.toString().padLeft(2, '0');
      final amPm = dt.hour < 12 ? 'AM' : 'PM';
      return '$h:$m $amPm';
    } catch (_) {
      return iso;
    }
  }

  static String _salFormatDateTime(String iso) {
    if (iso.isEmpty) return '—';
    try {
      final dt = DateTime.parse(iso).toLocal();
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
      final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final m = dt.minute.toString().padLeft(2, '0');
      final amPm = dt.hour < 12 ? 'AM' : 'PM';
      return '${months[dt.month - 1]} ${dt.day}, ${dt.year}, $h:$m $amPm';
    } catch (_) {
      return iso;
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

  void _showFeedback(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: Color(0xFFBA8A55),
              size: 18,
            ),
            const SizedBox(width: 10),
            Text(
              message,
              style: GoogleFonts.inter(fontSize: 13, color: Colors.white),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF1E1C1A),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showReturnDetailsDialog(_SalesTransaction tx) {
    final record = _saleReturns.where((r) {
      if (tx.returnId?.isNotEmpty == true) return r.id == tx.returnId;
      return r.number.isNotEmpty && r.number == (tx.returnNumber ?? tx.id);
    }).firstOrNull;
    if (record == null) {
      _showFeedback('Return details are unavailable. Refresh and try again.');
      return;
    }
    final scope = _historyScopeGeneration;
    ReturnDetailsDialog.show(
      context,
      saleReturn: record,
      imagesMap: _productImagesCache,
      onViewOriginalSale: () {
        if (mounted && scope == _historyScopeGeneration) {
          _openOriginalSale(record.saleId);
        }
      },
    );
  }

  void _openOriginalSale(String saleId) {
    if (saleId.isEmpty) return;
    setState(() {
      _selectedSaleId = saleId;
      _mode = SalesPageMode.saleDetail;
    });
    widget.onTitleChanged?.call('Sale $saleId');
  }

  Future<void> _openInvoiceForSale(String saleId) async {
    final businessId = CurrentBusinessService.instance.currentBusinessId ?? '';
    if (businessId.isEmpty) {
      _showFeedback('Please select a business first');
      return;
    }

    final tx = _transactions
        .where((t) => t.id == saleId || t.rawSaleId == saleId)
        .firstOrNull;
    final lookupId = (tx != null && tx.rawSaleId.isNotEmpty)
        ? tx.rawSaleId
        : saleId;

    final scope = _historyScopeGeneration;
    final invoice = await SalesRepository.instance.loadInvoiceData(
      businessId: businessId,
      saleId: lookupId,
    );

    if (!mounted || scope != _historyScopeGeneration) return;
    if (invoice != null) {
      FullInvoicePreviewDialog.show(context: context, invoice: invoice);
    } else {
      _showFeedback('Invoice record not found for $saleId');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_mode == SalesPageMode.analytics) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 24,
          child: SingleChildScrollView(
            child: SalesAnalyticsView(
              onNavigateToOverview: () {
                setState(() {
                  _mode = SalesPageMode.overview;
                  widget.onTitleChanged?.call('Sales');
                });
              },
              onNavigateToNewSale: () {
                setState(() {
                  _mode = SalesPageMode.newSale;
                  widget.onTitleChanged?.call('New Sale');
                });
              },
              onNavigateToSaleDetail: (saleId) {
                setState(() {
                  _selectedSaleId = saleId;
                  _mode = SalesPageMode.saleDetail;
                  widget.onTitleChanged?.call('Sale $saleId');
                });
              },
            ),
          ),
        ),
      );
    }

    if (_mode == SalesPageMode.saleDetail) {
      return SaleDetailView(
        key: ValueKey((_historyScopeGeneration, _selectedSaleId)),
        saleId: _selectedSaleId,
        onBackToOverview: () {
          setState(() {
            _mode = SalesPageMode.overview;
          });
          widget.onTitleChanged?.call('Sales');
        },
      );
    }

    if (_mode == SalesPageMode.newSale) {
      return NewSaleView(
        initialLocationId: CurrentBusinessService.instance.currentLocationId,
        initialBusinessId: CurrentBusinessService.instance.currentBusinessId,
        onBackToOverview: () {
          setState(() {
            _mode = SalesPageMode.overview;
          });
          widget.onTitleChanged?.call('Sales');
        },
        onConfigureGst: widget.onConfigureGst,
      );
    }

    if (_mode == SalesPageMode.heldSales) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          maxWidth: 1320,
          child: HeldSalesView(
            onResumeOpened: () {
              widget.onModeRequested?.call(SalesPageMode.newSale);
              setState(() => _mode = SalesPageMode.newSale);
              widget.onTitleChanged?.call('New Sale');
            },
          ),
        ),
      );
    }

    if (_mode == SalesPageMode.invoice) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          maxWidth: 1200,
          child: const SaleInvoiceView(),
        ),
      );
    }

    if (_mode == SalesPageMode.customers) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          maxWidth: 1400,
          child: const CustomersView(),
        ),
      );
    }

    if (_mode == SalesPageMode.returnExchange) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          maxWidth: 1400,
          child: ReturnExchangeView(
            onBackToSales: () {
              setState(() {
                _mode = SalesPageMode.overview;
              });
              widget.onTitleChanged?.call('Sales');
            },
          ),
        ),
      );
    }

    final selectedTx = _selectedTransaction;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DesktopContentConstraint(
        verticalPadding: 24,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Responsive Split Layout: Left Table vs Right Selected Transaction
              LayoutBuilder(
                builder: (context, constraints) {
                  final isWide =
                      constraints.maxWidth >= 1050 && selectedTx != null;

                  if (isWide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Left: Sales Overview & Table
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildHeader(),
                              const SizedBox(height: 20),
                              _buildKpiMetricsRow(),
                              const SizedBox(height: 20),
                              _buildTableCard(),
                            ],
                          ),
                        ),
                        const SizedBox(width: 20),

                        // Right: Selected Transaction Panel (approx 360px width)
                        SizedBox(
                          width: 360,
                          child: _buildSelectedTransactionPanel(selectedTx),
                        ),
                      ],
                    );
                  }

                  // Compact / Stacked Layout
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildHeader(),
                      const SizedBox(height: 20),
                      _buildKpiMetricsRow(),
                      const SizedBox(height: 20),
                      _buildTableCard(),
                      if (selectedTx != null) ...[
                        const SizedBox(height: 24),
                        _buildSelectedTransactionPanel(selectedTx),
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  // ========================================================
  // 1. HEADER ROW: Sales Overview + Export & New Sale CTAs
  // ========================================================
  Widget _buildHeader() {
    return ThreadStockPageHeader(
      title: 'Sales Overview',
      subtitle: 'Track transactions, returns and customer activity',
      actions: [
        // Export
        if (AuthorizationService.instance.can('insights.export')) ...[
          Container(
            constraints: const BoxConstraints(
              minHeight: ThreadStockLayout.buttonHeight,
            ),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.92),
              borderRadius: BorderRadius.circular(
                ThreadStockLayout.controlRadius,
              ),
              border: Border.all(color: const Color(0xFFDFD4C5)),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(
                  ThreadStockLayout.controlRadius,
                ),
                onTap: () => _showFeedback('Exporting sales activity log...'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.file_upload_outlined,
                        size: 16,
                        color: Color(0xFF1E1C1A),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Export',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF1E1C1A),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],

        // New Sale
        if (AuthorizationService.instance.can('sales.create'))
          Container(
            constraints: const BoxConstraints(
              minHeight: ThreadStockLayout.buttonHeight,
            ),
            decoration: BoxDecoration(
              color: const Color(0xFF1E1C1A),
              borderRadius: BorderRadius.circular(
                ThreadStockLayout.controlRadius,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF1E1C1A).withOpacity(0.12),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(
                  ThreadStockLayout.controlRadius,
                ),
                onTap: () {
                  setState(() {
                    _mode = SalesPageMode.newSale;
                  });
                  widget.onTitleChanged?.call('New Sale');
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.add_rounded,
                        size: 17,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'New Sale',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ========================================================
  // 2. TOP 4 KPI CARDS
  // ========================================================
  Widget _buildKpiMetricsRow() {
    final netSales = _salesMetrics.netSalesMinor / 100.0;
    final grossSales = _salesMetrics.grossSalesMinor / 100.0;
    final merchandiseReturns = _salesMetrics.returnsSubtotalMinor / 100.0;
    final ordersCount = _salesMetrics.ordersCount;
    final aov = _salesMetrics.aovMinor / 100.0;
    final returnCount = _salesMetrics.returnsTodayCount;
    final refundTotalMinor = _salesMetrics.refundTotalMinor;

    final card1 = _buildTopKpiBox(
      icon: Icons.currency_rupee_rounded,
      iconBg: const Color(0xFFFAF4EA),
      iconColor: const Color(0xFF9E6516),
      label: 'NET SALES TODAY',
      value: _salFormatCurrency(netSales),
      trendText:
          'Gross ${_salFormatCurrency(grossSales)} • Returns ${_salFormatCurrency(merchandiseReturns)}',
      trendSubtext: 'merchandise',
      isPositive: true,
      trendTextColor: const Color(0xFF7E766B),
    );
    final card2 = _buildTopKpiBox(
      icon: Icons.shopping_cart_outlined,
      iconBg: const Color(0xFFFAF4EA),
      iconColor: const Color(0xFF9E6516),
      label: 'ORDERS',
      value: '$ordersCount',
      trendText: '$ordersCount today',
      trendSubtext: ordersCount > 0 ? 'completed' : 'no orders',
      isPositive: true,
      trendTextColor: const Color(0xFF7E766B),
    );
    final card3 = _buildAovKpiBox(aov, ordersCount);
    final card4 = _buildReturnsKpiBox(returnCount, refundTotalMinor);

    final kpiRow = LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 1050) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: card1),
                  const SizedBox(width: 14),
                  Expanded(child: card2),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(child: card3),
                  const SizedBox(width: 14),
                  Expanded(child: card4),
                ],
              ),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: card1),
            const SizedBox(width: 14),
            Expanded(child: card2),
            const SizedBox(width: 14),
            Expanded(child: card3),
            const SizedBox(width: 14),
            Expanded(child: card4),
          ],
        );
      },
    );

    if (_metricsError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFCA5A5)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 18,
                  color: Color(0xFFDC2626),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Failed to load live sales overview metrics from server. Showing last known or empty figures.',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF991B1B),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _loadTransactions,
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
          kpiRow,
        ],
      );
    }

    return kpiRow;
  }

  Widget _buildTopKpiBox({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String label,
    required String value,
    required String trendText,
    required String trendSubtext,
    required bool isPositive,
    Color? trendTextColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFEADBCA)),
                ),
                child: Icon(icon, size: 14, color: iconColor),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF6B6358),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    trendText,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color:
                          trendTextColor ??
                          (isPositive
                              ? const Color(0xFF1F7A46)
                              : const Color(0xFFB83A28)),
                    ),
                  ),
                  Text(
                    trendSubtext,
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF8A8275),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAovKpiBox(double aov, int ordersCount) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF4EA),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFEADBCA)),
                ),
                child: const Icon(
                  Icons.shopping_bag_outlined,
                  size: 14,
                  color: Color(0xFF9E6516),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'AVERAGE ORDER VALUE',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF6B6358),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                ordersCount > 0 ? _salFormatCurrency(aov) : '—',
                style: GoogleFonts.inter(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: ordersCount > 0
                      ? const Color(0xFFE9F6EE)
                      : const Color(0xFFF3EFEA),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  ordersCount > 0 ? 'Healthy' : 'No orders today',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: ordersCount > 0
                        ? const Color(0xFF1F7A46)
                        : const Color(0xFF7E766B),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildReturnsKpiBox(int returnCount, int refundTotalMinor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF4EA),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFEADBCA)),
                ),
                child: const Icon(
                  Icons.inventory_2_outlined,
                  size: 14,
                  color: Color(0xFF9E6516),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'RETURNS TODAY',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF6B6358),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                '$returnCount',
                style: GoogleFonts.inter(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF3E8),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  refundTotalMinor > 0
                      ? '${_salFormatCurrency(refundTotalMinor / 100.0)} refunded'
                      : (returnCount > 0 ? 'Attention' : '—'),
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF9E6516),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ========================================================
  // 3. MAIN SALES TRANSACTIONS TABLE CARD
  // ========================================================
  Widget _buildTableCard() {
    final allFiltered = _serverTotal == null
        ? _filteredTransactions
        : _transactions;
    final totalRecords = _serverTotal ?? allFiltered.length;
    final pageCount = totalRecords == 0 ? 0 : (totalRecords / _pageSize).ceil();

    if (_currentPage > pageCount && pageCount > 0) {
      _currentPage = pageCount;
    } else if (_currentPage < 1 && pageCount > 0) {
      _currentPage = 1;
    }

    final startIndex = totalRecords == 0 ? 0 : (_currentPage - 1) * _pageSize;
    final endIndex = (startIndex + _pageSize) > totalRecords
        ? totalRecords
        : (startIndex + _pageSize);
    final pagedTransactions = totalRecords == 0
        ? <_SalesTransaction>[]
        : _serverTotal == null
        ? allFiltered.sublist(startIndex, endIndex)
        : allFiltered;

    final visibleReturnIds = {
      for (final transaction in pagedTransactions)
        if (transaction.isReturn) transaction.returnId ?? transaction.id,
    };
    final scope = _historyScopeGeneration;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          // Filter Toolbar Row: Tabs + Search + Filter Button
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Row(
                  children: [
                    _buildTabButton('All Sales', 0),
                    if (AuthorizationService.instance.can('sales.refund')) ...[
                      const SizedBox(width: 8),
                      _buildTabButton('Returns', 1),
                      const SizedBox(width: 8),
                      _buildTabButton('Exchanges', 2),
                    ],
                  ],
                ),
                const Spacer(),
                // Search Input Field
                Container(
                  width: 250,
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF7F2),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFDFD4C5)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.search_rounded,
                        size: 15,
                        color: Color(0xFF8A8275),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Search by ID, customer, item...',
                            hintStyle: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: const Color(0xFF9E958A),
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                      if (_searchController.text.isNotEmpty)
                        GestureDetector(
                          onTap: () => _searchController.clear(),
                          child: const Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: Color(0xFF8A8275),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Color(0xFFEDE5DA), height: 1),

          if (_selectedTab == 1)
            SaleReturnsTable(
              returns: _saleReturns
                  .where(
                    (r) =>
                        visibleReturnIds.contains(r.id) ||
                        visibleReturnIds.contains(r.number),
                  )
                  .toList(),
              loading: _isLoadingSaleReturns,
              error: _saleReturnsError,
              search: _serverTotal == null ? _searchController.text : '',
              imagesMap: _productImagesCache,
              onRetry: _loadTransactions,
              onViewOriginalSale: (saleId) {
                if (mounted && scope == _historyScopeGeneration)
                  _openOriginalSale(saleId);
              },
            )
          else if (_selectedTab == 2)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.swap_horiz_rounded,
                      size: 40,
                      color: Color(0xFFC5B8A5),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No exchanges yet',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF1E1C1A),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Exchange transactions and item swaps will be recorded here.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF9E958A),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            // Enclose Table in responsive LayoutBuilder to stretch across card width
            LayoutBuilder(
              builder: (context, tableConstraints) {
                const minWidth = 980.0;
                final targetWidth = tableConstraints.maxWidth > minWidth
                    ? tableConstraints.maxWidth
                    : minWidth;

                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: targetWidth,
                    child: Column(
                      children: [
                        // Table Header Row
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                          decoration: const BoxDecoration(
                            color: Color(0xFFFCFAF7),
                            border: Border(
                              bottom: BorderSide(
                                color: Color(0xFFEDE5DA),
                                width: 1.0,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              _buildCheckbox(
                                value:
                                    _selectedRowIds.length ==
                                        pagedTransactions.length &&
                                    pagedTransactions.isNotEmpty,
                                onChanged: (val) {
                                  setState(() {
                                    if (val == true) {
                                      _selectedRowIds.addAll(
                                        pagedTransactions.map((t) => t.id),
                                      );
                                    } else {
                                      _selectedRowIds.clear();
                                    }
                                  });
                                },
                              ),
                              const SizedBox(width: 12),
                              _buildTh('Transaction', flex: 3),
                              _buildTh('Customer', flex: 2),
                              _buildTh('Product & Items', flex: 5),
                              _buildTh('Location', flex: 2),
                              _buildTh('Payment', flex: 2),
                              _buildTh('Total', flex: 2),
                              _buildTh('Status', flex: 2),
                              _buildTh('Time', flex: 2),
                              const SizedBox(
                                width: 44,
                                child: Center(
                                  child: Text(
                                    'Action',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF8A8275),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                            ],
                          ),
                        ),

                        // Table Rows
                        if (_isLoadingTransactions)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 40),
                            child: Center(
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFFBA8A55),
                              ),
                            ),
                          )
                        else if (_transactionsError != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 48,
                              horizontal: 24,
                            ),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.error_outline_rounded,
                                    size: 32,
                                    color: Color(0xFFEF4444),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _transactionsError!,
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.inter(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF1E1C1A),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextButton.icon(
                                    onPressed: () {
                                      _loadTransactions();
                                    },
                                    icon: const Icon(
                                      Icons.refresh_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('Retry'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else if (_searchController.text.trim().isNotEmpty &&
                            pagedTransactions.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 48),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 48,
                                    height: 48,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFFF5EDE1),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.search_off_rounded,
                                      size: 24,
                                      color: Color(0xFFBA8A55),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'No transactions matching "${_searchController.text.trim()}"',
                                    style: GoogleFonts.inter(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF1E1C1A),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Try adjusting your search terms or filters.',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      color: const Color(0xFF7E766B),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  OutlinedButton.icon(
                                    onPressed: () {
                                      _searchController.clear();
                                    },
                                    icon: const Icon(
                                      Icons.clear_rounded,
                                      size: 14,
                                    ),
                                    label: const Text('Clear search'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else if (pagedTransactions.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 48),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 48,
                                    height: 48,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFFF5EDE1),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.receipt_long_outlined,
                                      size: 24,
                                      color: Color(0xFFBA8A55),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'No sales transactions yet',
                                    style: GoogleFonts.inter(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF1E1C1A),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Completed sales will appear here.',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      color: const Color(0xFF7E766B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          ...pagedTransactions.map((tx) {
                            final isRowSelected =
                                _selectedSaleId == tx.id ||
                                _selectedSaleId == tx.rawSaleId;
                            final isChecked = _selectedRowIds.contains(tx.id);

                            return ThreadStockHoverRow(
                              isSelected: isRowSelected,
                              onTap: () {
                                if (tx.isReturn) {
                                  _showReturnDetailsDialog(tx);
                                } else {
                                  setState(() => _selectedSaleId = tx.id);
                                }
                              },
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              border: const Border(
                                bottom: BorderSide(
                                  color: Color(0xFFF1EAE0),
                                  width: 1.0,
                                ),
                              ),
                              child: Row(
                                children: [
                                  _buildCheckbox(
                                    value: isChecked,
                                    onChanged: (val) {
                                      setState(() {
                                        if (val == true) {
                                          _selectedRowIds.add(tx.id);
                                        } else {
                                          _selectedRowIds.remove(tx.id);
                                        }
                                      });
                                    },
                                  ),
                                  const SizedBox(width: 12),

                                  // Transaction (Sale ID or Return ID)
                                  Expanded(
                                    flex: 3,
                                    child: tx.isReturn
                                        ? Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Row(
                                                children: [
                                                  const Icon(
                                                    Icons
                                                        .keyboard_return_rounded,
                                                    size: 14,
                                                    color: Color(0xFFC2410C),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Flexible(
                                                    child: Text(
                                                      tx.returnNumber ?? tx.id,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: GoogleFonts.inter(
                                                        fontSize: 12.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: const Color(
                                                          0xFFC2410C,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                'Sale ${tx.rawSaleId.isNotEmpty ? tx.rawSaleId : '—'}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: GoogleFonts.inter(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w400,
                                                  color: const Color(
                                                    0xFF8A8275,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          )
                                        : Text(
                                            tx.id,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.inter(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: const Color(0xFF1E1C1A),
                                            ),
                                          ),
                                  ),

                                  // Customer Name
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      tx.customerName,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                        color: const Color(0xFF2A2520),
                                        height: 1.2,
                                      ),
                                    ),
                                  ),

                                  // Product & Items (Rich Display: Thumbnail + Name + Variant + More Badge)
                                  Expanded(
                                    flex: 5,
                                    child: ProductVariantPreview(
                                      imageUrl: tx.primaryImageUrl,
                                      productName: tx.primaryProductName,
                                      variantTitle: tx.primaryVariantInfo,
                                      moreCount: tx.itemCount > 1
                                          ? tx.itemCount - 1
                                          : 0,
                                      isReturn: tx.isReturn,
                                    ),
                                  ),

                                  // Location
                                  Expanded(
                                    flex: 2,
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            Icons.storefront_outlined,
                                            size: 13,
                                            color: Color(0xFFBA8A55),
                                          ),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Text(
                                              tx.location,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.inter(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w400,
                                                color: const Color(0xFF4A443C),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),

                                  // Payment Method
                                  Expanded(
                                    flex: 2,
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: Text(
                                        tx.paymentMethod,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.inter(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: const Color(0xFF5E574E),
                                        ),
                                      ),
                                    ),
                                  ),

                                  // Total Amount
                                  Expanded(
                                    flex: 2,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        MoneyAmount(
                                          amount: tx.rawTotal,
                                          isReturn: tx.isReturn,
                                        ),
                                        if (tx.isSale &&
                                            tx.returnedAmountMinor > 0) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            'Returned ${_salFormatCurrency(tx.returnedAmountMinor / 100.0)}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.inter(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w500,
                                              color: const Color(0xFFB45309),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),

                                  // Status Pill
                                  Expanded(
                                    flex: 2,
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: TransactionStatusBadge(
                                        status: tx.derivedStatus,
                                      ),
                                    ),
                                  ),

                                  // Time
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      tx.time,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w400,
                                        color: const Color(0xFF7E766B),
                                      ),
                                    ),
                                  ),

                                  // Dedicated Trailing Action
                                  const Padding(
                                    padding: EdgeInsets.only(right: 14),
                                    child: SizedBox(
                                      width: 44,
                                      child: Center(
                                        child: Icon(
                                          Icons.chevron_right_rounded,
                                          size: 18,
                                          color: Color(0xFF8A8275),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                      ],
                    ),
                  ),
                );
              },
            ),

          if (_selectedTab != 2)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _isLoadingTransactions
                        ? 'Loading transactions...'
                        : totalRecords == 0
                        ? 'Showing 0 of 0 transactions'
                        : 'Showing ${startIndex + 1}\u2013$endIndex of $totalRecords transactions',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF7E766B),
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Previous Page Button
                          _buildPageNavButton(
                            icon: Icons.chevron_left_rounded,
                            enabled: _currentPage > 1,
                            onTap: () {
                              if (_currentPage > 1) {
                                _showPage(_currentPage - 1);
                              }
                            },
                          ),
                          const SizedBox(width: 6),

                          // Numbered Page Buttons
                          if (pageCount > 0) ...[
                            for (final p in {
                              1,
                              if (_currentPage > 1) _currentPage - 1,
                              _currentPage,
                              if (_currentPage < pageCount) _currentPage + 1,
                              pageCount,
                            }) ...[
                              _buildPageNumberButton(
                                pageNumber: p,
                                isActive: p == _currentPage,
                                onTap: () {
                                  if (p != _currentPage) {
                                    _showPage(p);
                                  }
                                },
                              ),
                              if (p < pageCount) const SizedBox(width: 6),
                            ],
                          ],

                          const SizedBox(width: 6),
                          // Next Page Button
                          _buildPageNavButton(
                            icon: Icons.chevron_right_rounded,
                            enabled: _currentPage < pageCount,
                            onTap: () {
                              if (_currentPage < pageCount) {
                                _showPage(_currentPage + 1);
                              }
                            },
                          ),
                          const SizedBox(width: 12),

                          // Dropdown: page size selector
                          PopupMenuButton<int>(
                            initialValue: _pageSize,
                            onSelected: (val) {
                              setState(() {
                                _pageSize = val;
                                _currentPage = 1;
                              });
                              _loadTransactions();
                            },
                            tooltip: 'Records per page',
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFFDFD4C5),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '$_pageSize per page',
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: const Color(0xFF1E1C1A),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 14,
                                    color: Color(0xFF8A8275),
                                  ),
                                ],
                              ),
                            ),
                            itemBuilder: (context) => const [
                              PopupMenuItem(
                                value: 10,
                                child: Text('10 per page'),
                              ),
                              PopupMenuItem(
                                value: 25,
                                child: Text('25 per page'),
                              ),
                              PopupMenuItem(
                                value: 50,
                                child: Text('50 per page'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPageNavButton({
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(5),
        onTap: enabled ? onTap : null,
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: enabled ? Colors.white : const Color(0xFFF7F5F0),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: enabled
                  ? const Color(0xFFDFD4C5)
                  : const Color(0xFFEFE8DE),
            ),
          ),
          child: Icon(
            icon,
            size: 18,
            color: enabled ? const Color(0xFF1E1C1A) : const Color(0xFFB5ADA2),
          ),
        ),
      ),
    );
  }

  Widget _buildPageNumberButton({
    required int pageNumber,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(5),
        onTap: onTap,
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: isActive ? const Color(0xFF1E1C1A) : Colors.white,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: isActive
                  ? const Color(0xFF1E1C1A)
                  : const Color(0xFFDFD4C5),
            ),
          ),
          child: Center(
            child: Text(
              '$pageNumber',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                color: isActive ? Colors.white : const Color(0xFF5E574E),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTabButton(String label, int index) {
    final isSelected = _selectedTab == index;

    return InkWell(
      onTap: () {
        if (_selectedTab == index) return;
        _selectedTab = index;
        _currentPage = 1;
        _selectedSaleId = '';
        _loadTransactions();
      },
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF1E1C1A) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: isSelected ? Colors.white : const Color(0xFF6B6358),
          ),
        ),
      ),
    );
  }

  Widget _buildTh(String title, {required int flex}) {
    return Expanded(
      flex: flex,
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.inter(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF7E766B),
        ),
      ),
    );
  }

  Widget _buildCheckbox({
    required bool value,
    required ValueChanged<bool?> onChanged,
  }) {
    return SizedBox(
      width: 18,
      height: 18,
      child: Checkbox(
        value: value,
        onChanged: onChanged,
        activeColor: const Color(0xFF1E1C1A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        side: const BorderSide(color: Color(0xFFCDC2B4), width: 1.2),
      ),
    );
  }

  // ========================================================
  // 4. RIGHT PANEL: SELECTED TRANSACTION DETAILS
  // ========================================================
  Widget _buildSelectedTransactionPanel(_SalesTransaction tx) {
    final lookupId = tx.rawSaleId.isNotEmpty ? tx.rawSaleId : tx.id;
    final purchasedMap = <String, int>{
      for (final it in tx.items)
        (it.saleItemId.isNotEmpty ? it.saleItemId : (it.variantId ?? it.title)):
            it.quantity,
    };
    final retStatus = saleReturnStatus(_saleReturns, lookupId, purchasedMap);

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Selected Transaction + Close Button
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Selected Transaction',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                color: const Color(0xFF7E766B),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => setState(() => _selectedSaleId = ''),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Sale Title + Status Pill (Responsive structure)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  tx.isReturn ? 'Return ${tx.id}' : 'Sale ${tx.id}',
                  style: GoogleFonts.inter(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 12),
              TransactionStatusBadge(status: tx.derivedStatus),
            ],
          ),
          const SizedBox(height: 16),

          // Key-Values
          _buildTxDetailRow('Customer', tx.customerName.replaceAll('\n', ' ')),
          const SizedBox(height: 10),
          _buildTxDetailRow('Location', tx.location),
          const SizedBox(height: 10),
          _buildTxDetailRow('Cashier', tx.cashier),
          const SizedBox(height: 10),
          _buildTxDetailRow('Payment', tx.paymentDetails),
          const SizedBox(height: 10),
          _buildTxDetailRow('Date & Time', tx.dateTime),
          const SizedBox(height: 10),
          _buildTxDetailRow('Return Status', retStatus),
          const SizedBox(height: 20),

          // Products Purchased
          Text(
            'Products Purchased (${tx.items.length})',
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1E1C1A),
            ),
          ),
          const SizedBox(height: 12),

          // Product items list
          ...tx.items.map((item) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5EFE6),
                        border: Border.all(color: const Color(0xFFE8DFD3)),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child:
                          (item.imageUrl != null && item.imageUrl!.isNotEmpty)
                          ? Image.network(
                              item.imageUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const Icon(
                                Icons.inventory_2_outlined,
                                color: Color(0xFFBA8A55),
                                size: 20,
                              ),
                            )
                          : const Icon(
                              Icons.inventory_2_outlined,
                              color: Color(0xFFBA8A55),
                              size: 20,
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1E1C1A),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.variantInfo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w400,
                            color: const Color(0xFF7E766B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    item.price,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1E1C1A),
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 8),
          const Divider(color: Color(0xFFEDE5DA), height: 1),
          const SizedBox(height: 12),

          // Financial breakdown
          _buildBreakdownRow('Subtotal', tx.subtotal),
          const SizedBox(height: 6),
          _buildBreakdownRow('Recorded tax', tx.tax ?? 'Unavailable'),
          const SizedBox(height: 10),
          const Divider(color: Color(0xFFEDE5DA), height: 1),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              Text(
                tx.totalWithTax,
                style: GoogleFonts.inter(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Primary CTA: View Sale Details
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF322316), Color(0xFF1C1814)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF2E2014).withOpacity(0.18),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  final targetId = tx.rawSaleId.isNotEmpty
                      ? tx.rawSaleId
                      : tx.id;
                  setState(() {
                    _selectedSaleId = targetId;
                    _mode = SalesPageMode.saleDetail;
                  });
                  widget.onTitleChanged?.call('Sale ${tx.id}');
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.description_outlined,
                        size: 16,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'View Sale Details',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Secondary CTA: Print Receipt
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFEADBCA)),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _openInvoiceForSale(
                  tx.rawSaleId.isNotEmpty ? tx.rawSaleId : tx.id,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.print_outlined,
                        size: 16,
                        color: Color(0xFF1E1C1A),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Print Receipt',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF1E1C1A),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Tertiary CTA: Return / Exchange (governed by ReturnAuthorizationPolicy)
          if (tx.transactionType != SalesTransactionType.returnTransaction) ...[
            Builder(
              builder: (context) {
                final permStatus = ReturnAuthorizationPolicy.instance
                    .evaluatePermission();
                final isFullyReturned =
                    tx.derivedStatus == 'Refunded' ||
                    tx.derivedStatus == 'Fully Returned';
                final canReturn =
                    permStatus == ReturnPermissionStatus.authorized &&
                    !isFullyReturned;
                final tooltipMsg = isFullyReturned
                    ? 'All items in this sale have already been returned.'
                    : permStatus == ReturnPermissionStatus.unauthorized
                    ? "Your role doesn't have permission to process returns."
                    : permStatus == ReturnPermissionStatus.error
                    ? 'Unable to verify return permission. Retry.'
                    : permStatus == ReturnPermissionStatus.loading
                    ? 'Verifying return permissions...'
                    : null;

                final buttonContent = Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: canReturn ? Colors.white : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: canReturn
                          ? const Color(0xFFF3C8C2)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: canReturn
                          ? () async {
                              final bizId =
                                  CurrentBusinessService
                                      .instance
                                      .currentBusinessId ??
                                  '';
                              final saleLookupId = tx.rawSaleId.isNotEmpty
                                  ? tx.rawSaleId
                                  : tx.id;
                              final res = await ReturnItemsDialog.show(
                                context,
                                businessId: bizId,
                                saleId: saleLookupId,
                              );
                              if (res != null && mounted) {
                                await _loadTransactions();
                              }
                            }
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              canReturn
                                  ? Icons.sync_rounded
                                  : Icons.lock_outline_rounded,
                              size: 16,
                              color: canReturn
                                  ? const Color(0xFFC2410C)
                                  : const Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              permStatus == ReturnPermissionStatus.loading
                                  ? 'Verifying Permissions…'
                                  : 'Return / Exchange',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: canReturn
                                    ? const Color(0xFFC2410C)
                                    : const Color(0xFF94A3B8),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );

                return Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: tooltipMsg != null && !canReturn
                      ? Tooltip(
                          message: tooltipMsg,
                          waitDuration: const Duration(milliseconds: 300),
                          child: buttonContent,
                        )
                      : buttonContent,
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTxDetailRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w400,
            color: const Color(0xFF7E766B),
          ),
        ),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF1E1C1A),
          ),
        ),
      ],
    );
  }

  Widget _buildBreakdownRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w400,
            color: const Color(0xFF7E766B),
          ),
        ),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF1E1C1A),
          ),
        ),
      ],
    );
  }
}
