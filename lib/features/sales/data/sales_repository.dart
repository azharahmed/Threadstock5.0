import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/business/current_business_service.dart';
import '../../../core/events/reporting_refresh_coordinator.dart';
import '../../../core/auth/auth_network_utils.dart';
import '../../../core/network/postgrest_filter_sanitizer.dart';
import 'package:threadstock/core/network/supabase_pagination.dart';
import 'package:threadstock/core/storage/signed_media_url_service.dart';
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


part 'parts/sales_repository_models.dart';
part 'parts/sales_repository_checkout.dart';
part 'parts/sales_repository_holds.dart';
part 'parts/sales_repository_sales.dart';
part 'parts/sales_repository_customers.dart';
part 'parts/sales_repository_returns.dart';
part 'parts/sales_repository_reporting.dart';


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
      AppLogger.warn('SalesRepository', 'Error resolving business_id: $e');
      return null;
    }
  }

  /// Authoritative server-side tax quote RPC (overridable in subclasses/tests).
  Future<SaleQuoteResult> quoteSaleTaxAndTotal({
    required String businessId,
    required List<Map<String, dynamic>> items,
    String discountType = 'none',
    double discountRate = 0.0,
    int flatDiscountMinor = 0,
  }) => _quoteSaleTaxAndTotalImpl(
    businessId: businessId,
    items: items,
    discountType: discountType,
    discountRate: discountRate,
    flatDiscountMinor: flatDiscountMinor,
  );

  /// Executes the atomic Complete Sale transaction via Supabase RPC (overridable in subclasses/tests).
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
  }) => _completeSaleImpl(
    businessId: businessId,
    locationId: locationId,
    customerId: customerId,
    customerName: customerName,
    saleId: saleId,
    subtotal: subtotal,
    discount: discount,
    tax: tax,
    total: total,
    currencyCode: currencyCode,
    discountType: discountType,
    discountRate: discountRate,
    note: note,
    idempotencyKey: idempotencyKey,
    items: items,
    payments: payments,
  );

  static SalesOverviewMetrics _computeSalesOverviewMetrics({
    required DateTime todayBusinessDate,
    required Duration tzOffset,
    required int chartDays,
    required List<Map<String, dynamic>> salesRows,
    required List<Map<String, dynamic>> returnRows,
    ReturnAccountingStatus accountingStatus = ReturnAccountingStatus.verified,
    bool hasAccountingAnomaly = false,
    List<String> diagnosticWarnings = const [],
  }) => _computeSalesOverviewMetricsHelper(
    todayBusinessDate: todayBusinessDate,
    tzOffset: tzOffset,
    chartDays: chartDays,
    salesRows: salesRows,
    returnRows: returnRows,
    accountingStatus: accountingStatus,
    hasAccountingAnomaly: hasAccountingAnomaly,
    diagnosticWarnings: diagnosticWarnings,
  );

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
    return _computeSalesOverviewMetricsHelper(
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
}
