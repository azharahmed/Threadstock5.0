import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/business/current_business_service.dart';
import '../../../core/config/app_environment.dart';
import '../domain/models/stock_count.dart';
import '../domain/models/stock_count_line.dart';
import '../domain/inventory_change_notifier.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class StockCountRepository {
  final SupabaseClient? client;

  StockCountRepository({this.client});

  /// Whether verification mode is currently active via AppEnvironment.
  static bool get isVerificationModeActive => AppEnvironment.isVerificationMode;

  static void _assertMutationAllowed(String rpcName) {
    if (isVerificationModeActive) {
      throw StateError(
        'READ-ONLY VERIFICATION GUARD: Stock count mutation "$rpcName" '
        'is strictly prohibited during read-only verification.',
      );
    }
  }

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _resolveBusinessId({String? overrideBusinessId}) async {
    if (overrideBusinessId != null && overrideBusinessId.isNotEmpty) {
      return overrideBusinessId;
    }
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

      if (membership != null && membership['business_id'] != null) {
        return membership['business_id'] as String;
      }

      final business = await sb
          .from('businesses')
          .select('id')
          .eq('owner_user_id', user.id)
          .limit(1)
          .maybeSingle();

      return business?['id'] as String?;
    } catch (e) {
      AppLogger.warn('StockCountRepository', 'Error resolving business ID: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>> startStockCount({
    String? businessId,
    required String locationId,
    String countType = 'full',
    String? notes,
  }) async {
    _assertMutationAllowed('start_stock_count');

    final sb = _resolvedClient;
    if (sb == null) throw Exception('Database connection not available');

    final effectiveBusinessId = await _resolveBusinessId(overrideBusinessId: businessId);
    if (effectiveBusinessId == null || effectiveBusinessId.isEmpty) {
      throw Exception(
        'Cannot start stock count: business context is not available.',
      );
    }

    final payload = <String, dynamic>{
      'business_id': effectiveBusinessId,
      'location_id': locationId,
      'count_type': countType,
      if (notes != null && notes.isNotEmpty) 'notes': notes,
    };

    AppLogger.debug('StockCountStart', 'payload → $payload');

    final res = await sb.rpc('start_stock_count', params: {'payload': payload});
    return Map<String, dynamic>.from(res as Map);
  }

  Future<Map<String, dynamic>> submitStockCount({
    required String countId,
    required List<Map<String, dynamic>> lines,
  }) async {
    _assertMutationAllowed('submit_stock_count');

    final sb = _resolvedClient;
    if (sb == null) throw Exception('Database connection not available');

    final payload = {'count_id': countId, 'lines': lines};

    final res = await sb.rpc(
      'submit_stock_count',
      params: {'payload': payload},
    );
    return Map<String, dynamic>.from(res as Map);
  }

  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  @visibleForTesting
  Map<String, dynamic> buildCompletePayload({
    required String countId,
    List<Map<String, dynamic>>? reconciledLines,
    List<Map<String, dynamic>>? lines,
  }) {
    if (!_uuidRegex.hasMatch(countId.trim())) {
      throw ArgumentError('countId must be a valid UUID string');
    }

    final effectiveOverrides = reconciledLines ?? lines;
    if (effectiveOverrides != null) {
      for (final entry in effectiveOverrides) {
        final variantId = entry['variant_id'];
        if (variantId is! String || !_uuidRegex.hasMatch(variantId.trim())) {
          throw ArgumentError('Each override must include a valid UUID variant_id');
        }
        final qty = entry['reconciled_qty'];
        if (qty is! int || qty < 0) {
          throw ArgumentError('reconciled_qty must be a non-negative integer');
        }
      }
    }

    return <String, dynamic>{
      'count_id': countId.trim(),
      'reconciled_lines': ?effectiveOverrides,
    };
  }

  Future<Map<String, dynamic>> completeStockCount({
    required String countId,
    List<Map<String, dynamic>>? reconciledLines,
    @Deprecated('Use reconciledLines instead to match the server RPC contract')
    List<Map<String, dynamic>>? lines,
  }) async {
    _assertMutationAllowed('complete_stock_count');

    final sb = _resolvedClient;
    if (sb == null) throw Exception('Database connection not available');

    final payload = buildCompletePayload(
      countId: countId,
      reconciledLines: reconciledLines,
      lines: lines,
    );

    final res = await sb.rpc(
      'complete_stock_count',
      params: {'payload': payload},
    );
    final resultMap = res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
    if (resultMap['success'] == true &&
        resultMap['status'] == 'completed' &&
        resultMap['count_id'] == countId) {
      InventoryChangeNotifier.instance.notifyInventoryChanged();
    }
    return resultMap;
  }

  Future<Map<String, dynamic>> cancelStockCount({
    required String countId,
    String? reason,
  }) async {
    _assertMutationAllowed('cancel_stock_count');

    final sb = _resolvedClient;
    if (sb == null) throw Exception('Database connection not available');

    final payload = <String, dynamic>{
      'count_id': countId,
      if (reason != null && reason.isNotEmpty) 'reason': reason,
    };

    final res = await sb.rpc(
      'cancel_stock_count',
      params: {'payload': payload},
    );
    return Map<String, dynamic>.from(res as Map);
  }

  Future<List<StockCount>> getStockCounts({
    String? businessId,
    String? status,
    String? locationId,
    int limit = 50,
  }) async {
    final sb = _resolvedClient;
    if (sb == null) return [];

    final effectiveBusinessId = await _resolveBusinessId(overrideBusinessId: businessId);
    if (effectiveBusinessId == null) return [];

    try {
      var query = sb
          .from('stock_counts')
          .select('''
        id,
        business_id,
        location_id,
        count_number,
        count_type,
        status,
        notes,
        started_by,
        started_at,
        submitted_by,
        submitted_at,
        completed_by,
        completed_at,
        cancelled_by,
        cancelled_at,
        created_at,
        updated_at,
        stock_locations:location_id (
          name
        )
      ''')
          .eq('business_id', effectiveBusinessId);

      if (status != null && status.isNotEmpty && status != 'all') {
        query = query.eq('status', status);
      }

      if (locationId != null &&
          locationId.isNotEmpty &&
          locationId != 'all' &&
          locationId != 'All Locations' &&
          locationId != 'none') {
        query = query.eq('location_id', locationId);
      }

      final response = await query
          .order('created_at', ascending: false)
          .limit(limit);

      return (response as List<dynamic>)
          .map((row) => StockCount.fromJson(row as Map<String, dynamic>))
          .toList();
    } catch (e) {
      AppLogger.warn('StockCountRepository', 'Error fetching stock counts: $e');
      rethrow;
    }
  }

  Future<StockCount?> getStockCountById({
    required String countId,
    String? businessId,
  }) async {
    final sb = _resolvedClient;
    if (sb == null) return null;

    final effectiveBusinessId = await _resolveBusinessId(overrideBusinessId: businessId);
    if (effectiveBusinessId == null) return null;

    try {
      final response = await sb
          .from('stock_counts')
          .select('''
        id,
        business_id,
        location_id,
        count_number,
        count_type,
        status,
        notes,
        started_by,
        started_at,
        submitted_by,
        submitted_at,
        completed_by,
        completed_at,
        cancelled_by,
        cancelled_at,
        created_at,
        updated_at,
        stock_locations:location_id (
          name
        )
      ''')
          .eq('business_id', effectiveBusinessId)
          .eq('id', countId)
          .maybeSingle();

      if (response == null || response.isEmpty) return null;
      return StockCount.fromJson(response);
    } catch (e) {
      AppLogger.warn('StockCountRepository', 'Error fetching stock count by ID: $e');
      rethrow;
    }
  }

  Future<List<StockCountLine>> getStockCountLines({
    required String countId,
  }) async {
    final sb = _resolvedClient;
    if (sb == null) return [];

    try {
      final response = await sb
          .from('stock_count_lines')
          .select('''
        id,
        business_id,
        count_id,
        variant_id,
        expected_qty,
        counted_qty,
        reconciled_qty,
        discrepancy,
        reason,
        status,
        counted_by,
        counted_at,
        created_at,
        updated_at,
        product_variants:variant_id (
          sku,
          barcode,
          products:product_id (
            name
          )
        )
      ''')
          .eq('count_id', countId)
          .order('created_at', ascending: true)
          .limit(2000);

      return (response as List<dynamic>)
          .map((row) => StockCountLine.fromJson(row as Map<String, dynamic>))
          .toList();
    } catch (e) {
      AppLogger.warn('StockCountRepository', 'Error fetching count lines: $e');
      rethrow;
    }
  }
}
