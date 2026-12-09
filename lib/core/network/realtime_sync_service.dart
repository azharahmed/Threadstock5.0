import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/logging/app_logger.dart';
import 'package:threadstock/features/inventory/domain/inventory_change_notifier.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';

/// Tenant-scoped Supabase Realtime synchronization service.
///
/// Subscribes to `public.inventory_balances`, `public.sales`, and
/// `public.stock_transfers` filtered by `business_id=eq.<activeBusinessId>`,
/// coalescing burst mutations (e.g., multi-line POS checkout) with a short
/// debounce window before notifying [InventoryChangeNotifier],
/// [SalesChangeNotifier], and [ReportingRefreshCoordinator].
///
/// Views such as `InventoryProductsView` observe [isConnected] so blind
/// 30-second polling is suppressed whenever Realtime is live and only
/// activates as a degraded-network safety fallback.
class RealtimeSyncService {
  RealtimeSyncService._();
  static final RealtimeSyncService instance = RealtimeSyncService._();

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// Coalescing debounce interval for burst database change events.
  Duration debounceDuration = const Duration(milliseconds: 350);

  final ValueNotifier<bool> _isConnected = ValueNotifier<bool>(false);

  /// Whether the active tenant's Realtime channel is currently subscribed.
  ValueListenable<bool> get isConnected => _isConnected;

  RealtimeChannel? _channel;
  String? _subscribedBusinessId;
  bool _lifecycleBound = false;

  Timer? _debounceTimer;
  bool _pendingInventoryRefresh = false;
  bool _pendingSalesRefresh = false;
  String? _pendingSalesLocationId;

  int _totalEventsReceived = 0;
  DateTime? _lastEventAt;

  /// Diagnostic counters for observability and QA checks.
  int get totalEventsReceived => _totalEventsReceived;
  DateTime? get lastEventAt => _lastEventAt;
  String? get subscribedBusinessId => _subscribedBusinessId;

  @visibleForTesting
  bool allowInTestForTesting = false;

  /// Binds Realtime channel lifecycle to [CurrentBusinessService] and [AuthService].
  void bindToAppLifecycle() {
    if (_lifecycleBound) {
      syncToActiveBusiness();
      return;
    }
    _lifecycleBound = true;
    CurrentBusinessService.instance.addListener(_onScopeOrAuthChanged);
    AuthService.instance.addListener(_onScopeOrAuthChanged);
    syncToActiveBusiness();
  }

  void _onScopeOrAuthChanged() {
    syncToActiveBusiness();
  }

  /// Ensures the active Realtime channel matches [businessId] (or the current
  /// business from [CurrentBusinessService]). Tears down stale channels on
  /// business switch or sign-out.
  void syncToActiveBusiness({String? businessId}) {
    final targetBizId =
        businessId ?? CurrentBusinessService.instance.currentBusinessId;

    if (!allowInTestForTesting &&
        Platform.environment['FLUTTER_TEST'] == 'true') {
      return;
    }

    SupabaseClient? sb;
    try {
      sb = Supabase.instance.client;
    } catch (error, stackTrace) {
      AppLogger.swallowed(
        'RealtimeSyncService',
        'Supabase client not initialized during syncToActiveBusiness',
        error,
        stackTrace,
      );
      return;
    }

    final user = sb.auth.currentUser;
    if (user == null ||
        targetBizId == null ||
        !_uuidPattern.hasMatch(targetBizId.trim())) {
      _teardownChannel(sb);
      return;
    }

    final normalizedBizId = targetBizId.trim();
    if (_subscribedBusinessId == normalizedBizId && _channel != null) {
      return;
    }

    _teardownChannel(sb);
    _subscribeBusinessChannel(sb, normalizedBizId);
  }

  void _subscribeBusinessChannel(SupabaseClient sb, String businessId) {
    _subscribedBusinessId = businessId;
    final channelName = 'threadstock_sync_$businessId';
    final filter = PostgresChangeFilter(
      type: PostgresChangeFilterType.eq,
      column: 'business_id',
      value: businessId,
    );

    final channel = sb
        .channel(channelName)
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'inventory_balances',
          filter: filter,
          callback: (payload) => handleRealtimeEvent(
            table: 'inventory_balances',
            businessId: businessId,
            locationId: _extractLocationId(payload.newRecord, payload.oldRecord),
          ),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'sales',
          filter: filter,
          callback: (payload) => handleRealtimeEvent(
            table: 'sales',
            businessId: businessId,
            locationId: _extractLocationId(payload.newRecord, payload.oldRecord),
          ),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'stock_transfers',
          filter: filter,
          callback: (payload) => handleRealtimeEvent(
            table: 'stock_transfers',
            businessId: businessId,
            locationId: _extractLocationId(payload.newRecord, payload.oldRecord),
          ),
        );

    _channel = channel;
    final accessToken = sb.auth.currentSession?.accessToken;
    if (accessToken != null && accessToken.isNotEmpty) {
      sb.realtime.setAuth(accessToken);
    }
    channel.subscribe((status, [error]) {
      if (_channel != channel) return;
      if (status == RealtimeSubscribeStatus.subscribed) {
        _isConnected.value = true;
        AppLogger.info(
          'RealtimeSyncService',
          'Subscribed to tenant Realtime sync channel',
          context: {'business_id': businessId, 'channel': channelName},
        );
      } else if (status == RealtimeSubscribeStatus.channelError ||
          status == RealtimeSubscribeStatus.timedOut ||
          status == RealtimeSubscribeStatus.closed) {
        _isConnected.value = false;
        AppLogger.warn(
          'RealtimeSyncService',
          'Realtime channel disconnected ($status); fallback polling active',
          error: error,
          context: {'business_id': businessId, 'channel': channelName},
        );
      }
    });
  }

  String? _extractLocationId(
    Map<String, dynamic> newRecord,
    Map<String, dynamic> oldRecord,
  ) {
    final loc = newRecord['location_id'] ?? oldRecord['location_id'];
    if (loc == null) return null;
    final str = loc.toString().trim();
    return str.isEmpty ? null : str;
  }

  /// Processes a single incoming Realtime table change and schedules a
  /// debounced notification to app-wide change notifiers.
  @visibleForTesting
  void handleRealtimeEvent({
    required String table,
    required String businessId,
    String? locationId,
  }) {
    if (_subscribedBusinessId != null && _subscribedBusinessId != businessId) {
      return;
    }

    _totalEventsReceived++;
    _lastEventAt = DateTime.now().toUtc();

    if (table == 'inventory_balances' || table == 'stock_transfers') {
      _pendingInventoryRefresh = true;
    } else if (table == 'sales') {
      _pendingSalesRefresh = true;
      _pendingInventoryRefresh = true;
      _pendingSalesLocationId = locationId;
    }

    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounceDuration, () {
      final notifyInventory = _pendingInventoryRefresh;
      final notifySales = _pendingSalesRefresh;
      final salesLoc = _pendingSalesLocationId;
      _pendingInventoryRefresh = false;
      _pendingSalesRefresh = false;
      _pendingSalesLocationId = null;

      if (notifyInventory) {
        InventoryChangeNotifier.instance.notifyInventoryChanged();
      }
      if (notifySales) {
        SalesChangeNotifier.instance.notifySalesChanged(
          businessId: businessId,
          locationId: salesLoc,
        );
      }
    });
  }

  void _teardownChannel(SupabaseClient? sb) {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _pendingInventoryRefresh = false;
    _pendingSalesRefresh = false;
    _pendingSalesLocationId = null;

    final existing = _channel;
    _channel = null;
    _subscribedBusinessId = null;
    _isConnected.value = false;

    if (existing != null && sb != null) {
      try {
        sb.removeChannel(existing);
      } catch (error, stackTrace) {
        AppLogger.swallowed(
          'RealtimeSyncService',
          'Failed removing previous Realtime channel cleanly',
          error,
          stackTrace,
        );
      }
    }
  }

  /// Stops listening to app lifecycle and tears down any open channel.
  void dispose() {
    if (_lifecycleBound) {
      CurrentBusinessService.instance.removeListener(_onScopeOrAuthChanged);
      AuthService.instance.removeListener(_onScopeOrAuthChanged);
      _lifecycleBound = false;
    }
    SupabaseClient? sb;
    try {
      sb = Supabase.instance.client;
    } catch (error, stackTrace) {
      AppLogger.swallowed(
        'RealtimeSyncService',
        'Supabase unavailable during RealtimeSyncService.dispose',
        error,
        stackTrace,
      );
    }
    _teardownChannel(sb);
  }

  @visibleForTesting
  void setConnectedForTesting({
    required bool connected,
    String? businessId,
  }) {
    _subscribedBusinessId = businessId;
    _isConnected.value = connected;
  }

  @visibleForTesting
  void resetForTesting() {
    dispose();
    debounceDuration = const Duration(milliseconds: 350);
    allowInTestForTesting = false;
    _totalEventsReceived = 0;
    _lastEventAt = null;
    _isConnected.value = false;
  }
}
