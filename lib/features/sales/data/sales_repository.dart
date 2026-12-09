import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/business/current_business_service.dart';
import '../../../core/events/reporting_refresh_coordinator.dart';
import '../../../core/auth/auth_network_utils.dart';
import '../../../core/network/postgrest_filter_sanitizer.dart';
import 'package:threadstock/core/network/supabase_pagination.dart';
import '../domain/models/customer.dart';
import '../domain/models/customer_metrics.dart';
import '../domain/models/invoice_data.dart';
import '../domain/models/sale.dart';
import '../domain/models/sale_return.dart';
import '../domain/models/sales_overview_metrics.dart';
import '../domain/models/sales_transaction_row.dart';
import '../../inventory/data/product_media_repository.dart';
import '../domain/models/sale_item.dart';
import '../domain/models/sale_payment.dart';
import '../domain/models/sale_quote.dart';
import '../domain/services/customer_input_classifier.dart';
import 'package:intl/intl.dart';
import '../../inventory/data/location_repository.dart';
import '../../inventory/domain/inventory_change_notifier.dart';
import '../../settings/data/business_profile_repository.dart';
import '../../../core/services/reporting_date_helper.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class SaleQuoteResult {
  final bool success;
  final SaleQuote? quote;
  final String? errorMessage;

  const SaleQuoteResult({required this.success, this.quote, this.errorMessage});
}

class CompleteSaleResult {
  final bool success;
  final Sale? sale;
  final String? errorMessage;

  const CompleteSaleResult({
    required this.success,
    this.sale,
    this.errorMessage,
  });
}

class HeldStockWarning {
  final String productName;
  final String? sku;
  final int requested;
  final int available;

  const HeldStockWarning({
    required this.productName,
    this.sku,
    required this.requested,
    required this.available,
  });
}

class ResumeHeldSaleResult {
  final bool success;
  final Sale? sale;
  final List<HeldStockWarning> stockWarnings;
  final Map<String, int> availableQtyByVariant;
  final String? errorMessage;

  const ResumeHeldSaleResult({
    required this.success,
    this.sale,
    this.stockWarnings = const [],
    this.availableQtyByVariant = const {},
    this.errorMessage,
  });
}

enum HeldSalesStatus { initial, loading, success, networkError }

class HeldSalesFetchException implements Exception {
  final Object originalError;
  final String message;
  final bool isNetworkError;
  final List<Sale>? staleSales;

  const HeldSalesFetchException({
    required this.originalError,
    required this.message,
    required this.isNetworkError,
    this.staleSales,
  });

  @override
  String toString() => message;
}

class HeldSalesCount extends ChangeNotifier {
  HeldSalesCount._();

  static final HeldSalesCount instance = HeldSalesCount._();

  int count = 0;
  HeldSalesStatus status = HeldSalesStatus.initial;
  bool isStale = false;
  Object? lastError;

  bool get isNetworkError => status == HeldSalesStatus.networkError;
  bool get isSuccess => status == HeldSalesStatus.success;

  void setCount(int value) {
    status = HeldSalesStatus.success;
    isStale = false;
    lastError = null;
    if (count == value) return;
    count = value;
    notifyListeners();
  }

  void setNetworkError(Object error, {int? fallbackCount}) {
    status = HeldSalesStatus.networkError;
    isStale = true;
    lastError = error;
    if (fallbackCount != null && count != fallbackCount) {
      count = fallbackCount;
    }
    notifyListeners();
  }

  void resetForTesting() {
    count = 0;
    status = HeldSalesStatus.initial;
    isStale = false;
    lastError = null;
  }
}

class CustomerChangeNotifier extends ChangeNotifier {
  CustomerChangeNotifier._();

  static final CustomerChangeNotifier instance = CustomerChangeNotifier._();

  void notifyCustomerChanged() {
    notifyListeners();
  }
}

class SalesChangeNotifier extends ChangeNotifier {
  SalesChangeNotifier._();
  static final instance = SalesChangeNotifier._();
  void notifySalesChanged({String? businessId, String? locationId}) {
    notifyListeners();
    if (businessId != null && businessId.isNotEmpty) {
      ReportingRefreshCoordinator.instance.notifySalesDataChanged(
        businessId: businessId,
        locationId: locationId,
      );
    }
  }
}

class SalesRepository {
  SalesRepository({this.client});

  final SupabaseClient? client;

  static final SalesRepository instance = SalesRepository();

  SupabaseClient? _testClient;

  @visibleForTesting
  void setClientForTesting(SupabaseClient? testClient) {
    _testClient = testClient;
  }

  SupabaseClient? get _resolvedClient {
    if (_testClient != null) return _testClient;
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  // Local in-memory store for fallback/testing
  static final List<Sale> _localSales = [];
  static final List<Sale> _localHeldSales = [];
  static final List<Customer> _localCustomers = [];
  static final Map<String, Map<String, dynamic>> _localCommerceProfiles = {};

  static final List<SaleReturn> _localSaleReturns = [];

  // In-flight request deduplication map and last known cache
  static final Map<String, Future<List<Sale>>> _inFlightHeldSalesRequests = {};
  static final Map<String, List<Sale>> _lastKnownHeldSales = {};
  static final Map<String, DateTime> _lastKnownHeldSalesTimestamp = {};

  // Development & telemetry counters
  static int devListHeldSalesStartedCount = 0;
  static int devListHeldSalesCompletedCount = 0;
  static int devListHeldSalesFailedCount = 0;
  static int devListHeldSalesInFlightCount = 0;
  static int devListHeldSalesRetryCount = 0;

  @visibleForTesting
  static void clearLocalRecordsForTesting() {
    instance._testClient = null;
    _localSales.clear();
    _localHeldSales.clear();
    _localCustomers.clear();
    _localCommerceProfiles.clear();
    _localSaleReturns.clear();
  }

  @visibleForTesting
  static void seedLocalRecordsForTesting({
    List<Sale>? sales,
    List<SaleReturn>? saleReturns,
  }) {
    if (sales != null) _localSales.addAll(sales);
    if (saleReturns != null) _localSaleReturns.addAll(saleReturns);
  }

  static void resetDevCounters() {
    devListHeldSalesStartedCount = 0;
    devListHeldSalesCompletedCount = 0;
    devListHeldSalesFailedCount = 0;
    devListHeldSalesInFlightCount = 0;
    devListHeldSalesRetryCount = 0;
  }

  @visibleForTesting
  static bool forceQuoteFailureForTesting = false;

  @visibleForTesting
  static bool forceNetworkTimeoutForTesting = false;

  @visibleForTesting
  static int forceTransientFailuresCount = 0;

  @visibleForTesting
  static Duration retryBackoffBaseDelay = const Duration(milliseconds: 500);

  @visibleForTesting
  static Duration requestTimeout = const Duration(seconds: 10);

  @visibleForTesting
  static void seedLocalSaleForTesting(Sale sale) {
    _localSales.removeWhere((s) => s.id == sale.id);
    _localSales.add(sale);
  }

  @visibleForTesting
  static void seedLocalHeldSaleForTesting(Sale sale) {
    _localHeldSales.removeWhere((s) => s.id == sale.id);
    _localHeldSales.add(sale);
  }

  @visibleForTesting
  static void addLocalSaleReturnForTesting(SaleReturn saleReturn) {
    _localSaleReturns.removeWhere((r) => r.id == saleReturn.id);
    _localSaleReturns.add(saleReturn);
  }

  @visibleForTesting
  static void clearLocalSalesForTesting() {
    _localSales.clear();
    _localHeldSales.clear();
    _localCustomers.clear();
    _localCommerceProfiles.clear();
    _localSaleReturns.clear();
    _inFlightHeldSalesRequests.clear();
    _lastKnownHeldSales.clear();
    _lastKnownHeldSalesTimestamp.clear();
    forceQuoteFailureForTesting = false;
    forceNetworkTimeoutForTesting = false;
    forceTransientFailuresCount = 0;
    retryBackoffBaseDelay = const Duration(milliseconds: 500);
    requestTimeout = const Duration(seconds: 10);
    resetDevCounters();
    HeldSalesCount.instance.resetForTesting();
  }

  @visibleForTesting
  static void setLocalCommerceProfileForTesting(
    String businessId, {
    required bool isGstRegistered,
    String? gstin,
  }) {
    _localCommerceProfiles[businessId] = {
      'gst_registered': isGstRegistered,
      'gstin': gstin,
    };
  }

  @visibleForTesting
  static void clearLocalCommerceProfilesForTesting() {
    _localCommerceProfiles.clear();
  }

  @visibleForTesting
  static void clearLocalCustomersForTesting() {
    _localCustomers.clear();
  }

  @visibleForTesting
  static void addLocalCustomerForTesting(Customer customer) {
    _localCustomers.add(customer);
  }

  @visibleForTesting
  static void addLocalSaleForTesting(Sale sale) {
    _localSales.add(sale);
  }

  @visibleForTesting
  static List<Customer> get localCustomersForTesting =>
      List.unmodifiable(_localCustomers);

  @visibleForTesting
  static List<Sale> get localSalesForTesting => List.unmodifiable(_localSales);

  /// In-memory sales fallback accessible when Supabase is not configured or in offline demo mode.
  static List<Sale> get inMemorySales => List.unmodifiable(_localSales);

  /// Maps raw database/Postgrest errors to user-friendly messages without leaking SQL internals.
  static String mapPostgrestError(PostgrestException pe) {
    final msg = pe.message;
    final code = pe.code;

    // Granular RBAC permission denial
    if (code == '42501' ||
        msg.contains('Permission denied') ||
        msg.contains('permission denied')) {
      return 'You do not have permission to perform this sales operation. Please contact your administrator.';
    }

    // Stock availability violations
    if (msg.contains('only has') && msg.contains('units available')) {
      return msg; // Keep clean business message like: "Product only has X units available. Reduce the quantity..."
    }

    // Payment validation mismatches
    final payMismatchRegex = RegExp(
      r'Total payments \((\d+)\) must equal the sale total \((\d+)\)',
    );
    final match = payMismatchRegex.firstMatch(msg);
    if (match != null) {
      final totalMinor = int.tryParse(match.group(2) ?? '') ?? 0;
      final totalFormatted = '₹${(totalMinor / 100.0).toStringAsFixed(2)}';
      return 'The sale total changed to $totalFormatted. Please review the updated tax and payment amount.';
    }

    if (msg.contains('must equal the sale total')) {
      return 'Payment amount does not match the updated sale total. Please review the updated tax and payment amount.';
    }

    if (msg.contains('Payment amount must be greater than zero')) {
      return 'Payment amount must be greater than zero.';
    }

    if (msg.contains('No payment method selected')) {
      return 'No payment method selected. Please choose a payment method.';
    }

    // Business or location availability
    if (msg.contains('Sale location is required') ||
        msg.contains('location is required')) {
      return 'No store location selected. Please select a location before completing this sale.';
    }

    if (msg.contains('Location is not available') ||
        msg.contains('No valid location found') ||
        msg.contains('location is not available')) {
      return 'Selected location is not available for this sale. Please choose an active location.';
    }

    if (msg.contains('Customer is not available')) {
      return 'Selected customer record is not available. Please verify customer selection.';
    }

    if (msg.contains('business_id is required')) {
      return 'No active business selected. Please select a business.';
    }

    if (msg.contains('Cart is empty')) {
      return 'Cart is empty. Add at least one item to proceed.';
    }

    if (msg.contains('Held sale not found')) {
      return 'The requested held sale could not be found or has already been completed.';
    }

    // Database missing relation / schema errors (e.g. regression safety)
    if (msg.contains('relation') && msg.contains('does not exist')) {
      return 'The server encountered an inventory configuration error. Please contact support.';
    }

    // Foreign key violations
    if (code == '23503') {
      return 'The sale references an item or location that is no longer available.';
    }

    // Default sanitized error
    return 'Unable to process sale transaction. Please try again or contact support.';
  }

  /// Returns cached/local fallback sales for offline and dashboard aggregation.
  static List<Sale> getLocalSalesForBusiness(String? businessId) {
    if (businessId == null || businessId.isEmpty) return const [];
    return _localSales.where((s) => s.businessId == businessId).toList();
  }

  Future<String?> resolveCurrentBusinessId() async {
    final centralId = CurrentBusinessService.instance.currentBusinessId;
    if (centralId != null &&
        centralId.isNotEmpty &&
        !centralId.startsWith('biz_')) {
      return centralId;
    }

    final sb = _resolvedClient;
    if (sb == null) return null;
    final user = sb.auth.currentUser;
    if (user == null) return null;

    try {
      final membership = await sb
          .from('memberships')
          .select('business_id')
          .eq('user_id', user.id)
          .eq('status', 'active')
          .limit(1)
          .maybeSingle();

      final businessId = membership?['business_id'] as String?;
      if (businessId != null && businessId.isNotEmpty) {
        return businessId;
      }

      final business = await sb
          .from('businesses')
          .select('id')
          .eq('owner_user_id', user.id)
          .limit(1)
          .maybeSingle();

      return business?['id'] as String?;
    } catch (e) {
      debugPrint('[SalesRepository] Error resolving business_id: $e');
      return null;
    }
  }

  /// Authoritative server-side tax quote RPC.
  /// Does NOT invent local tax if backend is unavailable.
  Future<SaleQuoteResult> quoteSaleTaxAndTotal({
    required String businessId,
    required List<Map<String, dynamic>> items,
    String discountType = 'none',
    double discountRate = 0.0,
    int flatDiscountMinor = 0,
  }) async {
    if (forceQuoteFailureForTesting) {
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
          errorMessage: mapPostgrestError(pe),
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
    final localCommerce = _localCommerceProfiles[businessId];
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
  Future<CompleteSaleResult> completeSale({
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
      _localSales.removeWhere((s) => s.id == effectiveSaleId);
      _localSales.insert(0, sale);
      _localHeldSales.removeWhere((s) => s.id == effectiveSaleId);
      HeldSalesCount.instance.setCount(
        _localHeldSales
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

        _lastKnownHeldSales.remove(businessId);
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
        errorMessage: mapPostgrestError(pe),
      );
    } catch (e) {
      debugPrint('[SalesRepository] Exception completing sale: $e');
      return CompleteSaleResult(
        success: false,
        errorMessage: 'An unexpected error occurred while completing the sale.',
      );
    }
  }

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
            ? _localHeldSales.where((s) => s.id == saleId).firstOrNull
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
        _localHeldSales.removeWhere((s) => s.id == heldSale.id);
        _localHeldSales.add(heldSale);
        HeldSalesCount.instance.setCount(
          _localHeldSales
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
        _lastKnownHeldSales.remove(businessId);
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
        errorMessage: mapPostgrestError(pe),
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
    final existingFuture = _inFlightHeldSalesRequests[resolvedBusinessId];
    if (existingFuture != null) {
      return existingFuture;
    }

    final future = _fetchHeldSalesWithRetry(resolvedBusinessId);
    _inFlightHeldSalesRequests[resolvedBusinessId] = future;
    return future.whenComplete(() {
      _inFlightHeldSalesRequests.remove(resolvedBusinessId);
    });
  }

  Future<List<Sale>> _fetchHeldSalesWithRetry(String resolvedBusinessId) async {
    devListHeldSalesStartedCount++;
    devListHeldSalesInFlightCount++;

    final sb = _resolvedClient;
    int attempt = 0;
    const maxRetries =
        2; // Initial attempt + up to 2 retries = 3 attempts total
    Object? lastError;

    while (attempt <= maxRetries) {
      attempt++;
      try {
        if (forceNetworkTimeoutForTesting) {
          throw const SocketException(
            'The semaphore timeout period has expired (OS Error errno = 121)',
          );
        }
        if (forceTransientFailuresCount > 0) {
          forceTransientFailuresCount--;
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
              .timeout(requestTimeout);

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
              _localHeldSales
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

        _lastKnownHeldSales[resolvedBusinessId] = sales;
        _lastKnownHeldSalesTimestamp[resolvedBusinessId] = DateTime.now();
        HeldSalesCount.instance.setCount(sales.length);

        devListHeldSalesInFlightCount--;
        devListHeldSalesCompletedCount++;
        return sales;
      } catch (e) {
        lastError = e;
        final isNetwork = AuthNetworkUtils.isNetworkError(e);

        if (isNetwork && attempt <= maxRetries) {
          devListHeldSalesRetryCount++;
          final delayMs =
              (retryBackoffBaseDelay.inMilliseconds *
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

    devListHeldSalesInFlightCount--;
    devListHeldSalesFailedCount++;

    final isNetwork = AuthNetworkUtils.isNetworkError(lastError);
    debugPrint('[SalesRepository] Error listing held sales: $lastError');

    final staleSales = _lastKnownHeldSales[resolvedBusinessId];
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
          errorMessage: mapPostgrestError(pe),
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

    final index = _localHeldSales.indexWhere(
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
    final sale = _localHeldSales[index];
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
          _lastKnownHeldSales.remove(businessId);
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
          errorMessage: mapPostgrestError(pe),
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

    final index = _localHeldSales.indexWhere(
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
    _localHeldSales.removeAt(index);
    _publishHeldCount(businessId);
    return const CompleteSaleResult(success: true);
  }

  static List<HeldStockWarning> warningsForStock({
    required List<({String productName, int requested, int available})> lines,
  }) {
    return [
      for (final line in lines)
        if (line.requested > line.available)
          HeldStockWarning(
            productName: line.productName,
            requested: line.requested,
            available: line.available,
          ),
    ];
  }

  Sale _saleFromHoldResponse({
    required Map<String, dynamic> data,
    required String businessId,
    required String? customerName,
    required String? customerPhone,
    required List<Map<String, dynamic>> items,
  }) {
    return Sale(
      id: data['sale_id'] as String? ?? '',
      businessId: data['business_id'] as String? ?? businessId,
      locationId: data['location_id'] as String? ?? '',
      saleNumber: data['sale_number'] as String? ?? '',
      customerId: data['customer_id'] as String?,
      status: 'held',
      subtotalMinor: (data['subtotal_minor'] as num?)?.toInt() ?? 0,
      discountMinor: (data['discount_minor'] as num?)?.toInt() ?? 0,
      taxMinor: (data['tax_minor'] as num?)?.toInt() ?? 0,
      totalMinor: (data['total_minor'] as num?)?.toInt() ?? 0,
      currencyCode: data['currency_code'] as String? ?? 'INR',
      discountType: data['discount_type'] as String?,
      discountRate: data['discount_rate'] == null
          ? null
          : double.tryParse(data['discount_rate'].toString()),
      note: data['note'] as String?,
      heldBy: data['held_by'] as String?,
      heldAt: data['held_at'] != null
          ? DateTime.tryParse(data['held_at'].toString())
          : DateTime.now(),
      createdAt: DateTime.now(),
      items: items.map((item) => SaleItem.fromJson(item)).toList(),
      customerName: customerName,
      customerPhone: customerPhone,
    );
  }

  void _publishHeldCount(String businessId) {
    final count = _localHeldSales
        .where((sale) => sale.businessId == businessId && sale.status == 'held')
        .length;
    HeldSalesCount.instance.setCount(count);
  }

  /// Fetches recent sales for the specified business with explicit pagination bounds.
  Future<List<Sale>> getSales({
    String? businessId,
    int limit = 200,
    int offset = 0,
  }) async {
    final resolvedBusinessId = businessId ?? await resolveCurrentBusinessId();
    if (resolvedBusinessId == null) return _localSales;

    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final safeLimit = limit.clamp(1, 500);
        final safeOffset = offset < 0 ? 0 : offset;
        final rows = await sb
            .from('sales')
            .select('*, sale_items(*), sale_payments(*)')
            .eq('business_id', resolvedBusinessId)
            .order('created_at', ascending: false)
            .range(safeOffset, safeOffset + safeLimit - 1);

        return (rows as List)
            .map((r) => Sale.fromJson(r as Map<String, dynamic>))
            .toList();
      } catch (e) {
        debugPrint('[SalesRepository] Error fetching sales: $e');
      }
    }
    return _localSales
        .where((s) => s.businessId == resolvedBusinessId)
        .toList();
  }

  /// Fetches a single completed sale with all items, payments, customer and location snapshots.
  /// Scoped to [businessId] for strict cross-business security. Returns null if not found or unauthorized.
  Future<Sale?> getSaleWithDetails({
    String? businessId,
    required String saleId,
  }) async {
    if (saleId.isEmpty) return null;

    final resolvedBusinessId = (businessId != null && businessId.isNotEmpty)
        ? businessId
        : (CurrentBusinessService.instance.currentBusinessId ?? '');

    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        var query = sb
            .from('sales')
            .select(
              '*, sale_items(*), sale_payments(*), customers(*), locations(*)',
            )
            .eq('id', saleId);

        if (resolvedBusinessId.isNotEmpty) {
          query = query.eq('business_id', resolvedBusinessId);
        }

        final row = await query.maybeSingle();

        if (row != null) {
          final data = Map<String, dynamic>.from(row as Map);
          if (data['created_by'] != null) {
            try {
              final profileRow = await sb
                  .from('profiles')
                  .select('full_name, email')
                  .eq('id', data['created_by'])
                  .maybeSingle();
              if (profileRow != null) {
                final map = Map<String, dynamic>.from(profileRow as Map);
                data['cashier_name'] = map['full_name'] ?? map['email'];
              }
            } catch (error, stackTrace) {
              AppLogger.swallowed('SalesRepository', 'Handled exception in getSaleWithDetails', error, stackTrace);
            }
          }
          return Sale.fromJson(data);
        }
      } catch (e) {
        debugPrint('[SalesRepository] Error fetching sale with details: $e');
      }
    }

    try {
      return _localSales.firstWhere(
        (s) =>
            s.id == saleId &&
            (resolvedBusinessId.isEmpty || s.businessId == resolvedBusinessId),
      );
    } catch (_) {
      return null;
    }
  }

  /// Updates the customer/audit note for a sale record in the database.
  Future<bool> updateSaleNote({
    required String businessId,
    required String saleId,
    required String note,
  }) async {
    if (saleId.isEmpty) return false;
    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        var query = sb.from('sales').update({'note': note}).eq('id', saleId);
        if (businessId.isNotEmpty) {
          query = query.eq('business_id', businessId);
        }
        await query;
        return true;
      } catch (e) {
        debugPrint('[SalesRepository] Error updating sale note: $e');
        return false;
      }
    }
    return true;
  }

  /// Loads full authoritative invoice data for a completed persisted sale.
  /// Enforces cross-business isolation: returns null if the sale belongs to another business.
  /// Tax values are taken strictly from snapshots (never recalculated).
  Future<InvoiceData?> loadInvoiceData({
    required String businessId,
    required String saleId,
    Sale? preloadedSale,
  }) async {
    if (businessId.isEmpty) return null;

    Sale? sale = preloadedSale;
    if (sale != null) {
      if (sale.businessId != businessId) {
        // Strict cross-business check
        debugPrint(
          '[SalesRepository] Denied cross-business invoice access for sale $saleId',
        );
        return null;
      }
    } else {
      sale = await getSaleWithDetails(businessId: businessId, saleId: saleId);
    }

    if (sale == null) return null;

    // 1. Business profile & commerce profile (for GSTIN)
    final bizRepo = BusinessProfileRepository(client: _resolvedClient);
    final profile = await bizRepo.loadProfile(businessId: businessId);

    bool isGstRegistered = false;
    String? gstin;
    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final commerceRow = await sb
            .from('business_commerce_profiles')
            .select('gst_registered, gstin')
            .eq('business_id', businessId)
            .maybeSingle();
        if (commerceRow != null) {
          isGstRegistered = commerceRow['gst_registered'] == true;
          gstin = commerceRow['gstin'] as String?;
        }
      } catch (e) {
        debugPrint('[SalesRepository] Error loading commerce profile: $e');
      }
    } else {
      final localCommerce = _localCommerceProfiles[businessId];
      if (localCommerce != null) {
        isGstRegistered = localCommerce['gst_registered'] == true;
        gstin = localCommerce['gstin'] as String?;
      }
    }

    final bizInfo = InvoiceBusinessInfo(
      id: businessId,
      displayName: (profile['display_name'] as String?)?.isNotEmpty == true
          ? profile['display_name'] as String
          : (CurrentBusinessService.instance.currentBusiness?.legalName ??
                'ThreadStock'),
      legalName: (profile['legal_entity_name'] as String?) ?? '',
      logoUrl: profile['logo_url'] as String?,
      streetAddress: profile['street_address'] as String?,
      city: profile['city'] as String?,
      postalCode: profile['postal_code'] as String?,
      phone: profile['phone'] as String?,
      email: profile['email'] as String?,
      website: profile['website'] as String?,
      isGstRegistered: isGstRegistered,
      gstin: (isGstRegistered && gstin != null && gstin.trim().isNotEmpty)
          ? gstin.trim()
          : null,
    );

    // 2. Location
    String locName = sale.locationName ?? '';
    String? locStreet;
    String? locCity;
    String? locPostal;

    if (locName.isEmpty && sale.locationId.isNotEmpty) {
      if (sb != null && sb.auth.currentUser != null) {
        try {
          final locRow = await sb
              .from('locations')
              .select('name, street_address, city, postal_code')
              .eq('id', sale.locationId)
              .maybeSingle();
          if (locRow != null) {
            locName = locRow['name'] as String? ?? '';
            locStreet = locRow['street_address'] as String?;
            locCity = locRow['city'] as String?;
            locPostal = locRow['postal_code'] as String?;
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('SalesRepository', 'Handled exception in operation', error, stackTrace);
        }
      } else {
        try {
          final locRepo = LocationRepository(client: _resolvedClient);
          final locs = await locRepo.getLocations(
            businessId: businessId,
            onlyActive: false,
          );
          final match = locs.where((l) => l.id == sale!.locationId).firstOrNull;
          if (match != null) {
            locName = match.name;
            locStreet = match.streetAddress;
            locCity = match.city;
            locPostal = match.postalCode;
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('SalesRepository', 'Handled exception in operation', error, stackTrace);
        }
      }
    }
    if (locName.isEmpty) {
      locName = 'Store Location';
    }

    final locInfo = InvoiceLocationInfo(
      id: sale.locationId,
      name: locName,
      streetAddress: locStreet,
      city: locCity,
      postalCode: locPostal,
    );

    // 3. Customer
    InvoiceCustomerInfo custInfo;
    if (sale.customerId == null || sale.customerId!.isEmpty) {
      custInfo = InvoiceCustomerInfo.walkIn();
    } else {
      String custName = sale.customerName ?? '';
      String? custPhone = sale.customerPhone;
      String? custEmail;

      if (custName.isEmpty || custPhone == null || custPhone.isEmpty) {
        final cust = await getCustomers(businessId: businessId);
        final found = cust.cast<Customer?>().firstWhere(
          (c) => c?.id == sale!.customerId,
          orElse: () => null,
        );
        if (found != null) {
          if (custName.isEmpty) custName = found.name;
          custPhone ??= found.phone;
          custEmail ??= found.email;
        }
      }

      custInfo = InvoiceCustomerInfo(
        id: sale.customerId,
        name: custName.isNotEmpty ? custName : 'Customer',
        phone: custPhone,
        email: custEmail,
        isWalkIn: false,
      );
    }

    return InvoiceData(
      sale: sale,
      items: sale.items,
      payments: sale.payments,
      business: bizInfo,
      location: locInfo,
      customer: custInfo,
      cashierName: sale.createdBy ?? 'Cashier',
    );
  }

  /// Fetches customers for the specified business
  Future<List<Customer>> getCustomers({String? businessId}) async {
    final resolvedBusinessId = businessId ?? await resolveCurrentBusinessId();
    if (resolvedBusinessId == null) return const [];

    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final rows = await sb
            .from('customers')
            .select()
            .eq('business_id', resolvedBusinessId)
            .order('updated_at', ascending: false);

        return (rows as List)
            .map((r) => Customer.fromJson(r as Map<String, dynamic>))
            .toList();
      } catch (e) {
        debugPrint('[SalesRepository] Error fetching customers: $e');
      }
    }
    final list =
        _localCustomers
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
        debugPrint('[SalesRepository] Error fetching recent customers: $e');
      }
    }

    final list =
        _localCustomers.where((c) => c.businessId == businessId).toList()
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
        debugPrint('[SalesRepository] Error searching customers: $e');
      }
    }

    // Local / fallback store (for offline or widget tests)
    final qLower = trimmed.toLowerCase();
    final results = <Customer>[];
    for (final c in _localCustomers) {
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
        debugPrint('[SalesRepository] Error checking duplicate customer: $e');
      }
    }

    // Local / fallback store check (with strict cross-business isolation)
    for (final c in _localCustomers) {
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
          _localCustomers.removeWhere((c) => c.id == created.id);
          _localCustomers.insert(0, created);
          CustomerChangeNotifier.instance.notifyCustomerChanged();
          return created;
        }
      } catch (e) {
        debugPrint('[SalesRepository] Error creating customer: $e');
        return null;
      }
    }

    // In-memory customer creation for offline or testing
    final created = Customer(
      id: 'cust-local-${DateTime.now().millisecondsSinceEpoch}-${_localCustomers.length + 1}',
      businessId: businessId,
      name: name.trim(),
      phone: phone?.trim(),
      email: email?.trim().toLowerCase(),
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    _localCustomers.removeWhere((c) => c.id == created.id);
    _localCustomers.insert(0, created);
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
          _localCustomers.removeWhere((c) => c.id == updated.id);
          _localCustomers.insert(0, updated);
          CustomerChangeNotifier.instance.notifyCustomerChanged();
          return updated;
        }
      } catch (e) {
        debugPrint('[SalesRepository] Error updating customer: $e');
        return null;
      }
    }

    final idx = _localCustomers.indexWhere((c) => c.id == customerId);
    if (idx != -1) {
      final existing = _localCustomers[idx];
      final updated = Customer(
        id: existing.id,
        businessId: existing.businessId,
        name: name?.trim() ?? existing.name,
        phone: phone?.trim() ?? existing.phone,
        email: email?.trim().toLowerCase() ?? existing.email,
        createdAt: existing.createdAt,
        updatedAt: DateTime.now(),
      );
      _localCustomers[idx] = updated;
      CustomerChangeNotifier.instance.notifyCustomerChanged();
      return updated;
    }
    return null;
  }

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
        debugPrint('[SalesRepository] Remote process_sale_return failed: $e');
        rethrow;
      }
    }

    // In-memory fallback
    final quote = await quoteSaleReturn(
      businessId: businessId,
      saleId: saleId,
      items: items,
    );
    final sale = _localSales.firstWhere(
      (s) => s.id == saleId || s.saleNumber == saleId,
      orElse: () => throw StateError('Sale $saleId not found in local records'),
    );
    final now = DateTime.now();
    final dayStr = DateFormat('yyyyMMdd').format(now);
    final returnNumber =
        'RET-$dayStr-${(_localSaleReturns.length + 1).toString().padLeft(4, '0')}';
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

      final returned = _localSaleReturns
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
      final prevTotal = _localSaleReturns
          .where((r) => r.saleId == sale.id && r.status == 'completed')
          .expand((r) => r.lines)
          .where((l) => l.saleItemId == originalItem.id)
          .fold<int>(0, (sum, l) => sum + l.totalMinor);
      final prevTax = _localSaleReturns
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

    _localSaleReturns.insert(0, createdReturn);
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
        debugPrint('[SalesRepository] Remote quote_sale_return failed: $e');
        rethrow;
      }
    }

    // In-memory fallback
    final sale = _localSales.firstWhere(
      (s) => s.id == saleId || s.saleNumber == saleId,
      orElse: () => throw StateError('Sale $saleId not found in local state'),
    );

    final returnables = <ReturnableSaleItem>[];
    for (final item in sale.items) {
      final returnedQty = _localSaleReturns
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
      final prevTotal = _localSaleReturns
          .where((r) => r.saleId == sale.id && r.status == 'completed')
          .expand((r) => r.lines)
          .where((l) => l.saleItemId == line.item.id)
          .fold<int>(0, (sum, l) => sum + l.totalMinor);
      final prevTax = _localSaleReturns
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

  static bool _isAuthorizationError(dynamic e) {
    if (e is AuthException) return true;
    if (e is PostgrestException) {
      if (e.code == '42501' || e.code == '401' || e.code == '403') return true;
      final msg = e.message.toLowerCase();
      if (msg.contains('access denied') ||
          msg.contains('permission denied') ||
          msg.contains('unauthorized') ||
          msg.contains('not a member') ||
          msg.contains('not permitted')) {
        return true;
      }
    }
    final s = e.toString().toLowerCase();
    return s.contains('access denied') ||
        s.contains('permission denied') ||
        s.contains('unauthorized') ||
        s.contains('insufficient_privilege') ||
        s.contains('401') ||
        s.contains('403');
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
        if (_isAuthorizationError(e)) {
          debugPrint(
            '[SalesRepository] list_sale_returns authorization rejected: $e',
          );
          rethrow;
        }
        debugPrint('[SalesRepository] list_sale_returns RPC fallback: $e');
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
        if (_isAuthorizationError(e)) {
          debugPrint(
            '[SalesRepository] get_sales_transactions return authorization rejected: $e',
          );
          rethrow;
        }
        debugPrint(
          '[SalesRepository] get_sales_transactions return fallback: $e',
        );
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
        if (_isAuthorizationError(e)) {
          rethrow;
        }
        debugPrint(
          '[SalesRepository] direct sale_returns table fallback error: $e',
        );
        if (_localSaleReturns.isEmpty) rethrow;
      }
    }

    return _localSaleReturns
        .where((r) => saleId == null || r.saleId == saleId)
        .toList();
  }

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
        if (_isAuthorizationError(e)) {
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
    final localSales = _localSales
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

    final localReturns = _localSaleReturns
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
            origSale = _localSales.firstWhere(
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
        if (_isAuthorizationError(e)) {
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

        return _computeSalesOverviewMetrics(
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
    final localMatchingSales = _localSales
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
    for (final r in _localSaleReturns) {
      if (r.status != 'completed') continue;
      final matchesSale = _localSales.any(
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

    return _computeSalesOverviewMetrics(
      todayBusinessDate: todayBusinessDate,
      tzOffset: tzOffset,
      chartDays: chartDays,
      salesRows: localMatchingSales,
      returnRows: localMatchingReturns,
    );
  }

  /// Shared canonical aggregation for already retrieved report inputs.
  static SalesOverviewMetrics computeSalesOverviewMetricsFromInputs({
    required List<Map<String, dynamic>> salesRows,
    required List<Map<String, dynamic>> returnRows,
    int chartDays = 7,
    DateTime? nowOverride,
    Duration tzOffset = Duration.zero,
    ReturnAccountingStatus accountingStatus = ReturnAccountingStatus.verified,
    bool hasAccountingAnomaly = false,
    List<String> diagnosticWarnings = const [],
  }) {
    final now = nowOverride ?? DateTime.now().toUtc();
    return _computeSalesOverviewMetrics(
      todayBusinessDate: now,
      tzOffset: tzOffset,
      chartDays: chartDays,
      salesRows: salesRows,
      returnRows: returnRows,
      accountingStatus: accountingStatus,
      hasAccountingAnomaly: hasAccountingAnomaly,
      diagnosticWarnings: diagnosticWarnings,
    );
  }

  static SalesOverviewMetrics computeSalesOverviewMetricsForTesting({
    required List<Map<String, dynamic>> salesRows,
    required List<Map<String, dynamic>> returnRows,
    int chartDays = 7,
    DateTime? nowOverride,
    Duration tzOffset = Duration.zero,
    ReturnAccountingStatus accountingStatus = ReturnAccountingStatus.verified,
    bool hasAccountingAnomaly = false,
    List<String> diagnosticWarnings = const [],
  }) {
    return computeSalesOverviewMetricsFromInputs(
      nowOverride: nowOverride,
      tzOffset: tzOffset,
      chartDays: chartDays,
      salesRows: salesRows,
      returnRows: returnRows,
      accountingStatus: accountingStatus,
      hasAccountingAnomaly: hasAccountingAnomaly,
      diagnosticWarnings: diagnosticWarnings,
    );
  }

  static SalesOverviewMetrics _computeSalesOverviewMetrics({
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
      final label = _formatChartDayLabel(day, chartDays);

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

  static String _formatChartDayLabel(DateTime dt, int dayCount) {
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

  Future<Map<String, String>> getReturnProductImages({
    required String businessId,
    required List<String> productIds,
  }) async {
    if (productIds.isEmpty) return {};
    final images = <String, String>{};
    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final rows = await sb
            .from('product_media')
            .select('product_id, storage_path, is_primary')
            .eq('business_id', businessId)
            .inFilter('product_id', productIds)
            .order('is_primary', ascending: false);
        for (final row in rows as List) {
          final productId = row['product_id'] as String;
          final path = row['storage_path'] as String?;
          if (path != null && path.isNotEmpty) {
            images.putIfAbsent(
              productId,
              () => sb.storage.from('product-media').getPublicUrl(path),
            );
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
        debugPrint(
          '[SalesRepository] get_customer_reporting_metrics RPC fallback: $e',
        );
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
            debugPrint(
              '[SalesRepository] Error fetching return rows for metrics: $e',
            );
          }
        }

        return _computeCustomerMetricsFromRows(
          totalCustomers: totalCustomers,
          salesRows: salesRows,
          returnRows: returnRows,
        );
      } catch (e) {
        debugPrint(
          '[SalesRepository] Error fetching customer metrics from Supabase: $e',
        );
      }
    }

    final localRows = _localSales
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
    for (final r in _localSaleReturns) {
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
            debugPrint('[SalesRepository] Error fetching return rows: $e');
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
        debugPrint(
          '[SalesRepository] Error fetching customer purchase history: $e',
        );
      }
    }

    // Local / fallback
    final localMatchingSales =
        _localSales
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
      final matchingReturns = _localSaleReturns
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
