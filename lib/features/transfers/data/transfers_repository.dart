import '../../../core/auth/auth_service.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/business/current_business_service.dart';
import '../../../core/config/app_environment.dart';
import '../../inventory/domain/models/product_image_item.dart';
import '../../inventory/domain/services/product_image_resolver.dart';
import 'pending_transfer_operation_store.dart';
import 'package:threadstock/core/network/supabase_pagination.dart';
import 'package:threadstock/core/storage/signed_media_url_service.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class TransfersRepository {
  TransfersRepository({this.client});

  final SupabaseClient? client;

  static TransfersRepository get instance => _testInstance ?? _defaultInstance;
  static final TransfersRepository _defaultInstance = TransfersRepository();
  static TransfersRepository? _testInstance;

  @visibleForTesting
  static void setInstanceForTesting(TransfersRepository? repo) {
    _testInstance = repo;
  }

  static final RegExp canonicalUuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static bool isValidWholeUnitQuantity(dynamic value, {bool required = false}) {
    if (value == null) {
      return !required;
    }
    if (value is int) {
      return value >= 0;
    }
    if (value is num) {
      if (!value.isFinite) return false;
      if (value < 0) return false;
      return (value % 1) == 0;
    }
    return false;
  }

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  static final Map<String, List<Map<String, dynamic>>> _localFallbackTransfers =
      {};

  String? get currentUserId {
    return _resolvedClient?.auth.currentUser?.id ?? AuthService.instance.currentUser?.id;
  }

  Future<String?> resolveCurrentUserId() async {
    return currentUserId;
  }

  Future<String?> resolveCurrentBusinessId() async {
    final centralId = CurrentBusinessService.instance.currentBusinessId;
    if (centralId != null &&
        centralId.isNotEmpty &&
        !centralId.startsWith('biz_')) {
      return centralId;
    }
    return null;
  }

  static bool _verificationModeLocked = false;
  static bool _verificationModeForTesting = false;

  /// Enables immutable verification mode for the lifetime of this process.
  static void enableVerificationMode() {
    _verificationModeLocked = true;
  }

  /// Whether verification mode is currently active (via AppEnvironment, immutable lock, or testing).
  static bool get isVerificationModeActive =>
      _verificationModeLocked ||
      _verificationModeForTesting ||
      AppEnvironment.isVerificationMode;

  @visibleForTesting
  static void setVerificationModeForTesting(bool value) {
    if (_verificationModeLocked && !value) {
      throw StateError(
        'Cannot disable verification mode: process lock is active and irreversible.',
      );
    }
    _verificationModeForTesting = value;
  }

  @visibleForTesting
  static void resetVerificationModeForTesting() {
    _verificationModeLocked = false;
    _verificationModeForTesting = false;
  }

  static const Set<String> mutatingTransferRpcs = {
    'create_stock_transfer',
    'ship_stock_transfer',
    'receive_stock_transfer',
    'cancel_stock_transfer',
    'resolve_transfer_discrepancy',
    'recover_resolved_transfer_stock',
  };

  @visibleForTesting
  Future<dynamic> invokeRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    if (isVerificationModeActive && mutatingTransferRpcs.contains(functionName)) {
      throw StateError(
        'READ-ONLY VERIFICATION GUARD: Mutating transfer RPC "$functionName" is strictly prohibited during read-only verification.',
      );
    }
    final sb = _resolvedClient;
    if (sb == null) return null;
    return await sb.rpc(functionName, params: params);
  }

  @visibleForTesting
  Future<dynamic> fetchDirectTransfers(
    String businessId, {
    String? destinationLocationId,
  }) async {
    final sb = _resolvedClient;
    if (sb == null) return null;
    var query = sb
        .from('stock_transfers')
        .select(
          'id, transfer_number, status, notes, created_at, updated_at, '
          'source_location_id, destination_location_id, '
          'source:source_location_id(id, name), dest:destination_location_id(id, name), '
          'lines:stock_transfer_lines(id, product_name, sku, quantity, received_quantity)',
        )
        .eq('business_id', businessId);

    if (destinationLocationId != null &&
        destinationLocationId.isNotEmpty &&
        destinationLocationId != 'all') {
      query = query.eq('destination_location_id', destinationLocationId);
    }

    return await query.order('created_at', ascending: false).limit(500);
  }

  Future<List<Map<String, dynamic>>> getReceivingQueueTransfers({
    String? businessId,
    required String? destinationLocationId,
  }) async {
    return getTransfers(
      businessId: businessId,
      destinationLocationId: destinationLocationId,
    );
  }

  Future<List<Map<String, dynamic>>> getTransfers({
    String? businessId,
    String? destinationLocationId,
  }) async {
    // Capture business/location scope before asynchronous work
    final explicitBizId = businessId;
    final explicitDestId = destinationLocationId;
    final resolvedBizId = explicitBizId ?? await resolveCurrentBusinessId();
    if (resolvedBizId == null || resolvedBizId.isEmpty) {
      return [];
    }

    final sb = _resolvedClient;
    if (sb == null || sb.auth.currentUser == null) {
      // Never serve cached tenant data when authentication is absent.
      // Surface explicit authentication state.
      throw StateError('Authentication required: user is not authenticated');
    }

    final bool applyDestScope = explicitDestId != null &&
        explicitDestId.isNotEmpty &&
        explicitDestId != 'all';

    try {
      final response = await invokeRpc(
        'list_stock_transfers',
        {'p_business_id': resolvedBizId},
      );
      if (response is List) {
        var list = response
            .map((r) => Map<String, dynamic>.from(r as Map))
            .toList();
        _localFallbackTransfers[resolvedBizId] = list;
        if (applyDestScope) {
          list = list
              .where((r) =>
                  r['destination_location_id']?.toString() == explicitDestId)
              .toList();
        }
        return list;
      }
    } catch (e) {
      if (e is PostgrestException) {
        // Critical: A permissions or RLS rejection must not be silently worked around by switching to fallback.
        if (e.code == '42501' ||
            e.message.toLowerCase().contains('permission denied') ||
            e.message.toLowerCase().contains('not authorized')) {
          AppLogger.warn('TransfersRepository', 'list_stock_transfers RPC permission denied (${e.code}): ${e.message}');
          rethrow;
        }
        if (e.code == '42703') {
          AppLogger.debug('TransfersRepository', 'list_stock_transfers RPC 42703 undefined_column: ${e.message}');
        } else {
          AppLogger.warn('TransfersRepository', 'list_stock_transfers RPC error: $e');
        }
      } else {
        AppLogger.warn('TransfersRepository', 'list_stock_transfers RPC error: $e');
      }
    }

    // Fallback: direct table select if RPC failed or not deployed
    try {
      final response = await fetchDirectTransfers(
        resolvedBizId,
        destinationLocationId: applyDestScope ? explicitDestId : null,
      );

      final list = (response as List).map((row) {
        final map = Map<String, dynamic>.from(row as Map);
        final lines = (map['lines'] as List?) ?? [];
        final totalUnits = lines.fold<int>(
          0,
          (sum, l) => sum + ((l['quantity'] as num?)?.toInt() ?? 0),
        );
        return {
          'id': map['id'],
          'transfer_number': map['transfer_number'],
          'source_location_id': map['source_location_id'],
          'source_location_name':
              (map['source'] as Map?)?['name'] ?? 'Unknown Location',
          'destination_location_id': map['destination_location_id'],
          'destination_location_name':
              (map['dest'] as Map?)?['name'] ?? 'Unknown Location',
          'status': map['status'],
          'notes': map['notes'],
          'total_items': lines.length,
          'total_units': totalUnits,
          'created_at': map['created_at'],
          'updated_at': map['updated_at'],
        };
      }).toList();

      _localFallbackTransfers[resolvedBizId] = list;
      return list;
    } catch (e, st) {
      if (e is PostgrestException && e.code == '42703') {
        AppLogger.warn('TransfersRepository', 'direct table query 42703 undefined_column error: ${e.message}');
        rethrow;
      }
      AppLogger.warn('TransfersRepository', 'direct table query error: $e\n$st');
      rethrow;
    }
  }

  Future<Map<String, dynamic>> createTransfer({
    required String businessId,
    required String sourceLocationId,
    required String destinationLocationId,
    String status = 'draft',
    String? notes,
    List<Map<String, dynamic>> lines = const [],
  }) async {
    final sb = _resolvedClient;
    if (sb == null) {
      throw Exception('Supabase client not available');
    }

    try {
      final res = await invokeRpc(
        'create_stock_transfer',
        {
          'p_business_id': businessId,
          'p_source_location_id': sourceLocationId,
          'p_destination_location_id': destinationLocationId,
          'p_status': status,
          'p_notes': notes,
          'p_lines': lines,
        },
      );
      if (res != null) {
        final map = Map<String, dynamic>.from(res as Map);
        final rawId = map['id'];
        final rId = rawId is String ? rawId.trim() : null;
        final rawNum = map['transfer_number'];
        final rNum = rawNum is String ? rawNum.trim() : null;
        final rawStatus = map['status'];
        final rStatus = rawStatus is String ? rawStatus.trim().toLowerCase() : null;

        final isValidId = rawId is String &&
            rId != null &&
            canonicalUuidRegex.hasMatch(rId);
        final isValidNumber =
            rNum != null && rNum.isNotEmpty && rNum.startsWith('TRF-');
        final expectedStatus = status.trim().toLowerCase();
        final isValidStatus = rStatus != null &&
            (rStatus == expectedStatus ||
                (expectedStatus == 'in_transit' && rStatus == 'in_transit') ||
                (expectedStatus == 'draft' && rStatus == 'draft'));

        if (!isValidId || !isValidNumber || !isValidStatus) {
          throw Exception(
            'Authoritative confirmation failed: create_stock_transfer returned invalid, mismatched, or contradictory response (id: $rawId, transfer_number: $rNum, status: $rStatus, expected_status: $expectedStatus)',
          );
        }
        return map;
      }
    } catch (e) {
      if (e is PostgrestException && e.code == '42703') {
        AppLogger.debug('TransfersRepository', 'create_stock_transfer 42703 undefined_column: ${e.message}');
        rethrow;
      }
      AppLogger.warn('TransfersRepository', 'create_stock_transfer error: $e');
      rethrow;
    }

    throw Exception('Failed to create stock transfer: Empty response from server');
  }

  static Map<String, dynamic>? _testingTransferDetails;

  @visibleForTesting
  static void setTestingTransferDetails(Map<String, dynamic>? details) {
    _testingTransferDetails = details;
  }

  /// Authoritative read for transfer header and manifest lines scoped to tenant.
  Future<Map<String, dynamic>?> getTransferDetails({
    required String transferId,
    String? businessId,
  }) async {
    final trimmedId = transferId.trim();
    if (trimmedId.isEmpty || !RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(trimmedId)) {
      throw ArgumentError.value(
        transferId,
        'transferId',
        'A valid 36-character transfer UUID is required.',
      );
    }

    if (client == null && _testingTransferDetails != null) {
      return Map<String, dynamic>.from(_testingTransferDetails!);
    }

    final resolvedBizId = businessId ?? await resolveCurrentBusinessId();
    if (resolvedBizId == null || resolvedBizId.isEmpty) {
      return null;
    }

    final sb = _resolvedClient;
    if (sb == null || sb.auth.currentUser == null) {
      throw StateError('Authentication required: user is not authenticated');
    }

    try {
      final res = await sb
          .from('stock_transfers')
          .select('''
            id,
            transfer_number,
            business_id,
            status,
            source_location_id,
            destination_location_id,
            notes,
            has_discrepancy,
            discrepancy_resolved,
            discrepancy_resolved_at,
            discrepancy_resolved_by,
            discrepancy_resolution_notes,
            created_at,
            updated_at,
            source:source_location_id(id, name),
            dest:destination_location_id(id, name),
            lines:stock_transfer_lines(
              id,
              transfer_id,
              variant_id,
              product_name,
              sku,
              quantity,
              received_quantity,
              recovered_quantity
            )
          ''')
          .eq('business_id', resolvedBizId)
          .eq('id', trimmedId)
          .maybeSingle();

      if (res == null) return null;
      return Map<String, dynamic>.from(res as Map);
    } catch (e) {
      if (e is PostgrestException) {
        if (e.code == '42501' ||
            e.message.toLowerCase().contains('permission denied') ||
            e.message.toLowerCase().contains('not authorized')) {
          AppLogger.warn('TransfersRepository', 'getTransferDetails permission denied (${e.code}): ${e.message}');
          rethrow;
        }
      }
      AppLogger.warn('TransfersRepository', 'getTransferDetails error: $e');
      rethrow;
    }
  }

  Future<Map<String, dynamic>> shipTransfer(String transferId) async {
    final sb = _resolvedClient;
    if (sb == null) {
      throw Exception('Supabase client not available');
    }

    final trimmedId = transferId.trim();
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(trimmedId)) {
      throw ArgumentError.value(
        transferId,
        'transferId',
        'A valid 36-character transfer UUID is required for RPC operations.',
      );
    }

    try {
      final res = await invokeRpc(
        'ship_stock_transfer',
        {'p_transfer_id': trimmedId},
      );
      if (res != null) {
        final map = Map<String, dynamic>.from(res as Map);
        final rawId = map['id'];
        final rId = rawId is String ? rawId.trim() : null;
        final rawStatus = map['status'];
        final rStatus = rawStatus is String ? rawStatus.trim().toLowerCase() : null;

        final isIdMatch = rawId is String &&
            rId != null &&
            canonicalUuidRegex.hasMatch(rId) &&
            rId.toLowerCase() == trimmedId.toLowerCase();
        final isStatusValid = rStatus == 'in_transit';

        if (!isIdMatch || !isStatusValid) {
          throw Exception(
            'Authoritative confirmation failed: ship_stock_transfer returned invalid, mismatched, or contradictory response (id: $rawId, expected_id: $trimmedId, status: $rStatus, expected_status: in_transit)',
          );
        }
        return map;
      }
      throw Exception('Unexpected empty or null response from ship_stock_transfer');
    } catch (e) {
      AppLogger.warn('TransfersRepository', 'ship_stock_transfer error: $e');
      rethrow;
    }
  }

  /// Receives a stock transfer at destination.
  /// If [lineReceipts] is null, explicitly triggers "Receive all remaining" operator intent.
  /// If [lineReceipts] is provided, must be a list of maps keyed by exact line UUID:
  /// `{'line_id': String, 'received_quantity': int}` where `received_quantity` is the cumulative count.
  Future<Map<String, dynamic>> receiveTransfer(
    String transferId, {
    List<Map<String, dynamic>>? lineReceipts,
  }) async {
    final sb = _resolvedClient;
    if (sb == null) {
      throw Exception('Supabase client not available');
    }

    final trimmedId = transferId.trim();
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(trimmedId)) {
      throw ArgumentError.value(
        transferId,
        'transferId',
        'A valid 36-character transfer UUID is required for RPC operations.',
      );
    }

    try {
      final params = <String, dynamic>{'p_transfer_id': trimmedId};
      if (lineReceipts != null) {
        params['p_lines'] = lineReceipts;
      }
      final res = await invokeRpc(
        'receive_stock_transfer',
        params,
      );
      if (res != null) {
        final map = Map<String, dynamic>.from(res as Map);
        final rawId = map['id'];
        final rId = rawId is String ? rawId.trim() : null;
        final rawStatus = map['status'];
        final rStatus = rawStatus is String ? rawStatus.trim().toLowerCase() : null;

        final isIdMatch = rawId is String &&
            rId != null &&
            canonicalUuidRegex.hasMatch(rId) &&
            rId.toLowerCase() == trimmedId.toLowerCase();
        final isStatusValid = rStatus == 'received' || rStatus == 'in_transit';

        // Established contract from 070_stock_transfers_stage2_helper_dependency_repair.sql:
        // When v_total_delta > 0: returns units_credited, total_shipped, total_received, has_discrepancy
        // When v_total_delta = 0 (idempotent replay): returns idempotent_replay: true, received_lines: 0,
        //   (units_credited/total_shipped/total_received omitted)
        final isIdempotentReplay = map['idempotent_replay'] == true;

        bool isValidWholeUnitQuantity(dynamic value, {bool required = false}) {
          if (value == null) {
            return !required;
          }
          if (value is int) {
            return value >= 0;
          }
          if (value is num) {
            if (!value.isFinite) return false;
            if (value < 0) return false;
            return (value % 1) == 0;
          }
          return false;
        }

        final rawUnits = map['units_credited'];
        final rawShipped = map['total_shipped'];
        final rawReceived = map['total_received'];

        final areQuantityTypesValid =
            isValidWholeUnitQuantity(rawUnits, required: !isIdempotentReplay) &&
            isValidWholeUnitQuantity(rawShipped, required: !isIdempotentReplay) &&
            isValidWholeUnitQuantity(rawReceived, required: !isIdempotentReplay);

        int? unitsCredited;
        if (rawUnits is num && rawUnits.isFinite && (rawUnits % 1) == 0 && rawUnits >= 0) {
          unitsCredited = rawUnits.toInt();
        }
        int? totalShipped;
        if (rawShipped is num && rawShipped.isFinite && (rawShipped % 1) == 0 && rawShipped >= 0) {
          totalShipped = rawShipped.toInt();
        }
        int? totalReceived;
        if (rawReceived is num && rawReceived.isFinite && (rawReceived % 1) == 0 && rawReceived >= 0) {
          totalReceived = rawReceived.toInt();
        }

        bool areQuantityInvariantsValid = true;
        if (totalReceived != null && totalShipped != null) {
          if (totalReceived > totalShipped) {
            areQuantityInvariantsValid = false;
          }
        }
        if (unitsCredited != null && totalReceived != null) {
          if (unitsCredited > totalReceived) {
            areQuantityInvariantsValid = false;
          }
        }
        if (!isIdempotentReplay && rStatus == 'received' && totalReceived != null && totalShipped != null) {
          if (totalReceived != totalShipped) {
            areQuantityInvariantsValid = false;
          }
        }

        if (!isIdMatch || !isStatusValid || !areQuantityTypesValid || !areQuantityInvariantsValid) {
          throw Exception(
            'Authoritative confirmation failed: receive_stock_transfer returned invalid, mismatched, or contradictory response (id: $rawId, expected_id: $trimmedId, status: $rStatus, units_credited: $rawUnits, total_received: $rawReceived, total_shipped: $rawShipped, idempotent_replay: $isIdempotentReplay)',
          );
        }
        return map;
      }
      throw Exception('Unexpected empty or null response from receive_stock_transfer');
    } catch (e) {
      AppLogger.warn('TransfersRepository', 'receive_stock_transfer error: $e');
      rethrow;
    }
  }

  /// Resolves an in-transit stock transfer discrepancy (e.g. carrier transit loss)
  /// without a secondary physical stock deduction, formalizing the audit trail.
  Future<Map<String, dynamic>> resolveTransferDiscrepancy({
    required String transferId,
    required String resolutionNotes,
    String? businessId,
    String? userId,
  }) async {
    final sb = _resolvedClient;
    if (sb == null) {
      throw Exception('Supabase client not available');
    }

    final trimmedId = transferId.trim();
    if (!canonicalUuidRegex.hasMatch(trimmedId)) {
      throw ArgumentError.value(
        transferId,
        'transferId',
        'A valid 36-character canonical transfer UUID is required for RPC operations.',
      );
    }

    // 1. Derive actor identity from the authenticated session; reject mismatched supplied identities
    final sessionUserId = currentUserId;
    if (sessionUserId == null || sessionUserId.isEmpty) {
      throw StateError('Active authenticated user session required to resolve discrepancy.');
    }
    if (userId != null && userId.isNotEmpty && userId != sessionUserId) {
      throw ArgumentError(
        'Mismatched actor identity: supplied actor $userId does not match authenticated session $sessionUserId.',
      );
    }
    final resolvedUserId = sessionUserId;

    final activeBiz = await resolveCurrentBusinessId();
    if (activeBiz == null || activeBiz.isEmpty) {
      throw StateError('Active business tenant required to resolve discrepancy.');
    }
    if (businessId != null && businessId.isNotEmpty && businessId != activeBiz) {
      throw ArgumentError(
        'Mismatched business tenant identity: supplied business $businessId does not match active $activeBiz.',
      );
    }
    final resolvedBizId = activeBiz;

    // 2. Journal the in-flight intent before any RPC
    final opId = PendingTransferOperationStore.generateOperationId();
    await PendingTransferOperationStore.instance.recordInFlight(
      operationId: opId,
      businessId: resolvedBizId,
      userId: resolvedUserId,
      transferId: trimmedId,
      operationType: 'resolve_discrepancy',
      payload: {
        'resolutionNotes': resolutionNotes.trim(),
      },
    );

    // 3. After journal persistence, require exact non-null actor/business/context equality. Signout must prevent dispatch.
    final postBiz = await resolveCurrentBusinessId();
    final postUserId = currentUserId;
    if (postBiz == null ||
        postBiz.isEmpty ||
        postBiz != resolvedBizId ||
        postUserId == null ||
        postUserId.isEmpty ||
        postUserId != resolvedUserId) {
      throw StateError(
        'Active actor or business context changed or revoked during discrepancy journal persistence; dispatch cancelled.',
      );
    }

    try {
      final res = await invokeRpc(
        'resolve_transfer_discrepancy',
        {
          'p_transfer_id': trimmedId,
          'p_resolution_notes': resolutionNotes.trim(),
        },
      );
      if (res != null) {
        final map = Map<String, dynamic>.from(res as Map);
        final rawId = map['id'];
        final rId = rawId is String ? rawId.trim() : null;
        final rawStatus = map['status'];
        final rStatus = rawStatus is String ? rawStatus.trim().toLowerCase() : null;
        final isResolved = map['discrepancy_resolved'] == true;

        final isIdMatch = rawId is String &&
            rId != null &&
            canonicalUuidRegex.hasMatch(rId) &&
            rId.toLowerCase() == trimmedId.toLowerCase();
        final isStatusValid = rStatus == 'received';

        if (!isIdMatch || !isStatusValid || !isResolved) {
          throw Exception(
            'Authoritative confirmation failed: resolve_transfer_discrepancy returned invalid, mismatched, or contradictory response (id: $rawId, expected_id: $trimmedId, status: $rStatus, expected_status: received, discrepancy_resolved: $isResolved)',
          );
        }
        await PendingTransferOperationStore.instance.markConfirmed(opId);
        return map;
      }
      throw Exception('Unexpected empty or null response from resolve_transfer_discrepancy');
    } catch (e) {
      if (PendingTransferOperationStore.isRecognizedDatabaseRejection(e)) {
        await PendingTransferOperationStore.instance.markDefinitelyRejected(
          opId,
          errorDetails: e.toString(),
        );
      } else {
        await PendingTransferOperationStore.instance.markOutcomeUncertain(
          opId,
          errorDetails: e.toString(),
        );
      }
      AppLogger.warn('TransfersRepository', 'resolve_transfer_discrepancy error: $e');
      rethrow;
    }
  }

  Future<Map<String, dynamic>> cancelTransfer(
    String transferId, {
    String? reason,
  }) async {
    final sb = _resolvedClient;
    if (sb == null) {
      throw Exception('Supabase client not available');
    }

    final trimmedId = transferId.trim();
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(trimmedId)) {
      throw ArgumentError.value(
        transferId,
        'transferId',
        'A valid 36-character transfer UUID is required for RPC operations.',
      );
    }

    try {
      final params = <String, dynamic>{'p_transfer_id': trimmedId};
      if (reason != null && reason.trim().isNotEmpty) {
        params['p_reason'] = reason.trim();
      }
      final res = await invokeRpc(
        'cancel_stock_transfer',
        params,
      );
      if (res != null) {
        final map = Map<String, dynamic>.from(res as Map);
        final rawId = map['id'];
        final rId = rawId is String ? rawId.trim() : null;
        final rawStatus = map['status'];
        final rStatus = rawStatus is String ? rawStatus.trim().toLowerCase() : null;

        final isIdMatch = rawId is String &&
            rId != null &&
            canonicalUuidRegex.hasMatch(rId) &&
            rId.toLowerCase() == trimmedId.toLowerCase();
        final isStatusValid = rStatus == 'cancelled';

        if (!isIdMatch || !isStatusValid) {
          throw Exception(
            'Authoritative confirmation failed: cancel_stock_transfer returned invalid, mismatched, or contradictory response (id: $rawId, expected_id: $trimmedId, status: $rStatus, expected_status: cancelled)',
          );
        }
        return map;
      }
      throw Exception('Unexpected empty or null response from cancel_stock_transfer');
    } catch (e) {
      AppLogger.warn('TransfersRepository', 'cancel_stock_transfer error: $e');
      rethrow;
    }
  }

  /// Recovers physical stock previously marked as transit loss after audited inspection.
  /// Uses a mandatory persisted request UUID for idempotent retries.
  Future<Map<String, dynamic>> recoverResolvedTransferStock({
    required String transferId,
    required String lineId,
    required int quantity,
    required String recoveryNotes,
    required String requestId,
    String? businessId,
    String? userId,
  }) async {
    final sb = _resolvedClient;
    if (sb == null) {
      throw Exception('Supabase client not available');
    }

    final trimmedReqId = requestId.trim();
    if (trimmedReqId.isEmpty ||
        !canonicalUuidRegex.hasMatch(trimmedReqId)) {
      throw ArgumentError.value(
        requestId,
        'requestId',
        'A valid 36-character canonical request UUID is mandatory for audited recovery.',
      );
    }

    final trimmedId = transferId.trim();
    if (!canonicalUuidRegex.hasMatch(trimmedId)) {
      throw ArgumentError.value(
        transferId,
        'transferId',
        'A valid 36-character canonical transfer UUID is required for RPC operations.',
      );
    }

    final trimmedLineId = lineId.trim();
    if (!canonicalUuidRegex.hasMatch(trimmedLineId)) {
      throw ArgumentError.value(
        lineId,
        'lineId',
        'A valid 36-character canonical line UUID is required for RPC operations.',
      );
    }

    // 1. Derive actor identity from the authenticated session; reject mismatched supplied identities
    final sessionUserId = currentUserId;
    if (sessionUserId == null || sessionUserId.isEmpty) {
      throw StateError('Authenticated actor required for stock recovery.');
    }
    if (userId != null && userId.isNotEmpty && userId != sessionUserId) {
      throw ArgumentError(
        'Mismatched actor identity: supplied actor $userId does not match authenticated session $sessionUserId.',
      );
    }
    final resolvedUserId = sessionUserId;

    final activeBiz = await resolveCurrentBusinessId();
    if (activeBiz == null || activeBiz.isEmpty) {
      throw StateError('Active business tenant required for stock recovery.');
    }
    if (businessId != null && businessId.isNotEmpty && businessId != activeBiz) {
      throw ArgumentError(
        'Mismatched business tenant identity: supplied business $businessId does not match active $activeBiz.',
      );
    }
    final resolvedBizId = activeBiz;

    // Check existing unresolved recovery intent across any actor to protect physical stock identity
    final existing =
        PendingTransferOperationStore.instance.getAnyUnresolvedForRecovery(
      transferId: trimmedId,
      lineId: trimmedLineId,
      businessId: resolvedBizId,
    );
    if (existing != null) {
      // Replay contract forbids new replacement UUIDs for an unresolved physical recovery intent
      if (existing.recoveryRequestId != trimmedReqId) {
        throw StateError(
          'Replacement recovery UUID rejected: line $trimmedLineId already has unresolved recovery intent with request UUID ${existing.recoveryRequestId}. Replay contract forbids new UUIDs.',
        );
      }
      // Payload conflict check
      final oldQty = existing.payload['quantity'] as int?;
      if (oldQty != null && oldQty != quantity) {
        throw StateError(
          'Payload conflict: Pending recovery $trimmedReqId already recorded with quantity $oldQty. Refusing new quantity $quantity with same or new request identity without reconciliation.',
        );
      }
    }

    // Record in-flight before dispatch. Fails closed if store write fails.
    await PendingTransferOperationStore.instance.recordInFlight(
      operationId: trimmedReqId,
      businessId: resolvedBizId,
      userId: resolvedUserId,
      transferId: trimmedId,
      operationType: 'recovery',
      lineId: trimmedLineId,
      recoveryRequestId: trimmedReqId,
      payload: {
        'quantity': quantity,
        'recoveryNotes': recoveryNotes.trim(),
      },
    );

    // Recheck context and actor after journal await before invoking RPC. Signout must prevent dispatch.
    final postBiz = await resolveCurrentBusinessId();
    final postUserId = currentUserId;
    if (postBiz == null ||
        postBiz.isEmpty ||
        postBiz != resolvedBizId ||
        postUserId == null ||
        postUserId.isEmpty ||
        postUserId != resolvedUserId) {
      throw StateError(
        'Active actor or business context changed or revoked during recovery journal persistence; dispatch cancelled.',
      );
    }

    try {
      final params = <String, dynamic>{
        'p_transfer_id': trimmedId,
        'p_line_id': trimmedLineId,
        'p_quantity': quantity,
        'p_recovery_notes': recoveryNotes.trim(),
        'p_request_id': trimmedReqId,
      };
      final res = await invokeRpc(
        'recover_resolved_transfer_stock',
        params,
      );
      if (res != null) {
        final map = Map<String, dynamic>.from(res as Map);
        final rawId = map['id'];
        final rId = rawId is String ? rawId.trim() : null;
        final rawLineId = map['line_id'];
        final rLineId = rawLineId is String ? rawLineId.trim() : null;
        final rawReqId = map['request_id'];
        final rReqId = rawReqId is String ? rawReqId.trim() : null;
        final rawRecoveredQty = map['recovered_quantity'];

        final isIdMatch = rawId is String &&
            rId != null &&
            canonicalUuidRegex.hasMatch(rId) &&
            rId.toLowerCase() == trimmedId.toLowerCase();
        final isLineIdMatch = rawLineId is String &&
            rLineId != null &&
            canonicalUuidRegex.hasMatch(rLineId) &&
            rLineId.toLowerCase() == trimmedLineId.toLowerCase();
        final isReqIdMatch = rawReqId is String &&
            rReqId != null &&
            canonicalUuidRegex.hasMatch(rReqId) &&
            rReqId.toLowerCase() == trimmedReqId.toLowerCase();
        final isRecoveredQtyValid =
            isValidWholeUnitQuantity(rawRecoveredQty, required: true);
        final isReplay = map['idempotent_replay'] == true;
        final recoveredInt =
            isRecoveredQtyValid ? (rawRecoveredQty as num).toInt() : null;

        // Authoritative RPC contract verification:
        // - On idempotent replay (lines 82-89 of Migration 070): recovered_quantity is 0 (zero additional credit).
        // - On new execution (lines 220-229 of Migration 070): recovered_quantity must equal submitted quantity (p_quantity).
        final isQuantityContractMet = isRecoveredQtyValid &&
            (isReplay ? recoveredInt == 0 : recoveredInt == quantity);

        if (!isIdMatch ||
            !isLineIdMatch ||
            !isReqIdMatch ||
            !isRecoveredQtyValid ||
            !isQuantityContractMet) {
          throw Exception(
            'Authoritative confirmation failed: recover_resolved_transfer_stock returned invalid, mismatched, or contradictory response (id: $rawId, line_id: $rawLineId, request_id: $rawReqId, recovered_quantity: $rawRecoveredQty, requested_quantity: $quantity, is_replay: $isReplay)',
          );
        }

        await PendingTransferOperationStore.instance.markConfirmed(
          trimmedReqId,
        );
        return map;
      }
      throw Exception(
        'Unexpected empty or null response from recover_resolved_transfer_stock',
      );
    } catch (e) {
      final wasAlreadyUncertain = existing != null && existing.status == 'outcome_uncertain';
      if (!wasAlreadyUncertain && PendingTransferOperationStore.isRecognizedDatabaseRejection(e)) {
        await PendingTransferOperationStore.instance.markDefinitelyRejected(
          trimmedReqId,
          errorDetails: e.toString(),
        );
      } else {
        await PendingTransferOperationStore.instance.markOutcomeUncertain(
          trimmedReqId,
          errorDetails: e.toString(),
        );
      }
      AppLogger.warn('TransfersRepository', 'recover_resolved_transfer_stock error: $e');
      rethrow;
    }
  }

  /// Authoritative read for recovery audit records matching a request UUID or transfer.
  Future<List<Map<String, dynamic>>> getTransferRecoveries({
    required String transferId,
    String? requestId,
    String? businessId,
  }) async {
    final trimmedId = transferId.trim();
    final resolvedBizId = businessId ?? await resolveCurrentBusinessId();
    if (resolvedBizId == null || resolvedBizId.isEmpty) return [];

    final sb = _resolvedClient;
    if (sb == null || sb.auth.currentUser == null) {
      throw StateError('Authentication required: user is not authenticated');
    }

    try {
      var query = sb
          .from('stock_transfer_recoveries')
          .select('id, request_id, business_id, transfer_id, line_id, quantity, recovery_notes, recovered_by, recovered_at')
          .eq('business_id', resolvedBizId)
          .eq('transfer_id', trimmedId);

      if (requestId != null && requestId.trim().isNotEmpty) {
        query = query.eq('request_id', requestId.trim());
      }

      final res = await query
          .order('recovered_at', ascending: false)
          .limit(200);
      return (res as List).map((r) => Map<String, dynamic>.from(r as Map)).toList();
    } catch (e) {
      if (e is PostgrestException) {
        if (e.code == '42501' ||
            e.message.toLowerCase().contains('permission denied') ||
            e.message.toLowerCase().contains('not authorized')) {
          rethrow;
        }
      }
      AppLogger.warn('TransfersRepository', 'getTransferRecoveries error: $e');
      rethrow;
    }
  }

  static List<TransferPickableVariant>? _testingTransferPickableVariants;
  static Map<String, List<TransferPickableVariant>>? _testingVariantsByLocation;
  static Object? _testingError;

  @visibleForTesting
  static void setTestingTransferPickableVariants(
    List<TransferPickableVariant> variants,
  ) {
    _testingError = null;
    _testingVariantsByLocation = null;
    _testingTransferPickableVariants = List.from(variants);
  }

  @visibleForTesting
  static void setTestingVariantsByLocation(
    Map<String, List<TransferPickableVariant>> locationMap,
  ) {
    _testingError = null;
    _testingTransferPickableVariants = null;
    _testingVariantsByLocation = Map.from(locationMap);
  }

  @visibleForTesting
  static void setTestingError(Object error) {
    _testingTransferPickableVariants = null;
    _testingVariantsByLocation = null;
    _testingError = error;
  }

  static Future<List<TransferPickableVariant>> Function(String businessId, String sourceLocationId)? _testingAsyncHandler;

  @visibleForTesting
  static void setTestingAsyncHandler(
    Future<List<TransferPickableVariant>> Function(String businessId, String sourceLocationId)? handler,
  ) {
    _testingTransferPickableVariants = null;
    _testingVariantsByLocation = null;
    _testingError = null;
    _testingAsyncHandler = handler;
  }

  @visibleForTesting
  static void clearTestingTransferPickableVariants() {
    _testingTransferPickableVariants = null;
    _testingVariantsByLocation = null;
    _testingError = null;
    _testingAsyncHandler = null;
  }

  /// Authoritative inventory query for stock transfer picker.
  /// Transfers move exact variants/SKUs.
  /// Stock availability is strictly scoped to sourceLocationId.
  Future<List<TransferPickableVariant>> getTransferPickableVariants({
    required String businessId,
    required String sourceLocationId,
  }) async {
    if (_testingError != null) {
      throw _testingError!;
    }

    final trimmedBizId = businessId.trim();
    if (trimmedBizId.isEmpty || !canonicalUuidRegex.hasMatch(trimmedBizId)) {
      throw ArgumentError.value(
        businessId,
        'businessId',
        'A valid canonical UUID (8-4-4-4-12 hex format) is required for business.',
      );
    }

    final trimmedLocId = sourceLocationId.trim();
    if (trimmedLocId.isEmpty || !canonicalUuidRegex.hasMatch(trimmedLocId)) {
      throw ArgumentError.value(
        sourceLocationId,
        'sourceLocationId',
        'A valid canonical UUID (8-4-4-4-12 hex format) is required for source location.',
      );
    }

    if (_testingAsyncHandler != null) {
      return await _testingAsyncHandler!(trimmedBizId, trimmedLocId);
    }

    if (_testingVariantsByLocation != null) {
      final locVariants = _testingVariantsByLocation![trimmedLocId] ?? [];
      return List<TransferPickableVariant>.from(locVariants);
    }
    if (_testingTransferPickableVariants != null) {
      return List<TransferPickableVariant>.from(
        _testingTransferPickableVariants!,
      );
    }

    final sb = _resolvedClient;
    if (sb == null || sb.auth.currentUser == null) {
      throw StateError('Authentication required: user is not authenticated');
    }

    try {
      final prodRows = await SupabasePagination.fetchAllPaged(
        (from, to) => sb
            .from('products')
            .select('''
              id,
              name,
              tags,
              status,
              low_stock_threshold,
              product_variants (
                id,
                product_id,
                sku,
                barcode,
                color,
                color_option_value_id,
                size,
                material,
                cost_price_cents,
                retail_price_cents,
                status,
                low_stock_threshold
              ),
              product_media (
                id,
                storage_path,
                is_primary,
                sort_order,
                color_option_value_id
              )
            ''')
            .eq('business_id', trimmedBizId)
            .neq('status', 'archived')
            .order('name')
            .order('id')
            .range(from, to),
        tag: 'TransfersRepository',
        entity: 'products',
      );

      // Balances at sourceLocationId
      final Map<String, int> balanceMap = {};
      if (trimmedLocId.isNotEmpty) {
        try {
          final bRows = await SupabasePagination.fetchAllPaged(
            (from, to) => sb
                .from('inventory_balances')
                .select('variant_id, available_qty')
                .eq('business_id', trimmedBizId)
                .eq('location_id', trimmedLocId)
                .order('variant_id')
                .range(from, to),
            tag: 'TransfersRepository',
            entity: 'inventory_balances',
          );
          for (final b in bRows) {
            final vid = b['variant_id'] as String?;
            final qty = (b['available_qty'] as num?)?.toInt() ?? 0;
            if (vid != null) balanceMap[vid] = qty;
          }
        } catch (bErr) {
          AppLogger.warn('TransfersRepository', 'inventory_balances query error: $bErr');
          rethrow;
        }
      }

      final transferMediaPaths = <String>[];
      for (final p in (prodRows as List)) {
        final pMap = p as Map<String, dynamic>;
        if ((pMap['status'] as String? ?? 'active') != 'active') continue;
        for (final m in (pMap['product_media'] as List? ?? [])) {
          final sp = (m as Map)['storage_path'] as String?;
          if (sp != null && sp.isNotEmpty) transferMediaPaths.add(sp);
        }
      }
      final signedTransferMedia = transferMediaPaths.isEmpty
          ? const <String, String>{}
          : await SignedMediaUrlService.instance.resolveUrls(
              client: sb,
              storagePaths: transferMediaPaths,
            );

      final List<TransferPickableVariant> result = [];
      for (final p in (prodRows as List)) {
        final pMap = p as Map<String, dynamic>;
        final prodId = pMap['id'] as String;
        final prodName = pMap['name'] as String? ?? 'Product';
        final prodSku = pMap['sku'] as String?;
        final prodStatus = pMap['status'] as String? ?? 'active';
        if (prodStatus != 'active') continue;

        List<String> tags = [];
        if (pMap['tags'] is List) {
          tags = (pMap['tags'] as List).map((t) => t.toString()).toList();
        }

        final mediaList = (pMap['product_media'] as List? ?? []).map((m) {
          final item = ProductImageItem.fromStorageJson(
            m as Map<String, dynamic>,
          );
          final sp = m['storage_path'] as String?;
          if (sp != null &&
              sp.isNotEmpty &&
              (item.remoteUrl == null || item.remoteUrl!.isEmpty)) {
            final resolvedUrl = signedTransferMedia[sp];
            if (resolvedUrl != null && resolvedUrl.isNotEmpty) {
              return item.copyWith(remoteUrl: resolvedUrl);
            }
          }
          return item;
        }).toList();

        final variants = (pMap['product_variants'] as List? ?? [])
            .map((v) => Map<String, dynamic>.from(v as Map))
            .toList();

        for (final v in variants) {
          final vStatus = v['status'] as String? ?? 'active';
          if (vStatus != 'active') continue;

          final colorOptionId = v['color_option_value_id'] as String?;
          final colorName = v['color'] as String?;

          String? imgUrl;
          if (mediaList.isNotEmpty) {
            imgUrl = ProductImageResolver.resolveVariantImageUrl(
              images: mediaList,
              colorOptionValueId: colorOptionId,
              colorName: colorName,
            );
          }

          final costCents = (v['cost_price_cents'] as num?)?.toInt() ?? 0;
          final unitCost = costCents > 0 ? (costCents / 100.0) : 0.0;
          final retailCents = (v['retail_price_cents'] as num?)?.toInt() ?? 0;
          final retailPrice = retailCents > 0 ? (retailCents / 100.0) : 0.0;

          final prodThreshold = (pMap['low_stock_threshold'] as num?)?.toInt();
          final variantThreshold = (v['low_stock_threshold'] as num?)?.toInt();
          final effectiveThreshold = variantThreshold ?? prodThreshold ?? 10;

          final variantId = v['id'] as String;
          result.add(
            TransferPickableVariant(
              variantId: variantId,
              productId: prodId,
              productName: prodName,
              productSku: prodSku,
              sku: v['sku'] as String? ?? '',
              barcode: v['barcode'] as String?,
              color: colorName,
              size: v['size'] as String?,
              material: v['material'] as String?,
              tags: tags,
              availableAtSource: balanceMap[variantId] ?? 0,
              imageUrl: imgUrl,
              unitCost: unitCost,
              retailPrice: retailPrice,
              productStatus: prodStatus,
              variantStatus: vStatus,
              lowStockThreshold: effectiveThreshold,
            ),
          );
        }
      }
      return result;
    } catch (e) {
      AppLogger.warn('TransfersRepository', 'getTransferPickableVariants error: $e');
      rethrow;
    }
  }
}

class TransferPickableVariant {
  final String variantId;
  final String productId;
  final String productName;
  final String? productSku;
  final String sku;
  final String? barcode;
  final String? color;
  final String? size;
  final String? material;
  final List<String> tags;
  final int availableAtSource;
  final String? imageUrl;
  final double unitCost;
  final double retailPrice;
  final String productStatus;
  final String variantStatus;
  final int? lowStockThreshold;

  const TransferPickableVariant({
    required this.variantId,
    required this.productId,
    required this.productName,
    this.productSku,
    required this.sku,
    this.barcode,
    this.color,
    this.size,
    this.material,
    this.tags = const [],
    required this.availableAtSource,
    this.imageUrl,
    this.unitCost = 0.0,
    this.retailPrice = 0.0,
    this.productStatus = 'active',
    this.variantStatus = 'active',
    this.lowStockThreshold = 10,
  });

  String get variantDisplay {
    final parts = <String>[];
    if (color != null && color!.trim().isNotEmpty) parts.add(color!.trim());
    if (size != null && size!.trim().isNotEmpty) parts.add(size!.trim());
    if (parts.isEmpty) {
      if (material != null && material!.trim().isNotEmpty) {
        return material!.trim();
      }
      return sku.isNotEmpty ? sku : '';
    }
    return parts.join(' / ');
  }

  bool get isOutOfStock => availableAtSource <= 0;
}
