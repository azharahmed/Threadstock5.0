import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/logging/app_logger.dart';
import 'package:threadstock/features/inventory/domain/inventory_change_notifier.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/transfers/domain/transfers_change_notifier.dart';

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

  /// Base backoff duration when reconnecting after channelError / timedOut / closed.
  Duration reconnectBaseDelay = const Duration(seconds: 2);

  /// Maximum exponential backoff cap for reconnect retries.
  Duration reconnectMaxDelay = const Duration(seconds: 30);

  final ValueNotifier<bool> _isConnected = ValueNotifier<bool>(false);

  /// Whether the active tenant's Realtime channel is currently subscribed.
  ValueListenable<bool> get isConnected => _isConnected;

  RealtimeChannel? _channel;
  String? _subscribedBusinessId;
  String? _lastAppliedAccessToken;
  bool _lifecycleBound = false;

  Timer? _debounceTimer;
  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;
  bool _pendingInventoryRefresh = false;
  bool _pendingSalesRefresh = false;
  bool _pendingTransfersRefresh = false;
  bool _hasPendingSalesLocation = false;
  String? _pendingSalesLocationId;
  bool _hasPendingTransfersLocation = false;
  String? _pendingTransfersLocationId;

  int _totalEventsReceived = 0;
  DateTime? _lastEventAt;

  /// Diagnostic counters for observability and QA checks.
  int get totalEventsReceived => _totalEventsReceived;
  DateTime? get lastEventAt => _lastEventAt;
  String? get subscribedBusinessId => _subscribedBusinessId;
  int get reconnectAttempts => _reconnectAttempts;
  String? get lastAppliedAccessToken => _lastAppliedAccessToken;

  @visibleForTesting
  bool allowInTestForTesting = false;

  @visibleForTesting
  SupabaseClient? testSupabaseClient;

  @visibleForTesting
  void Function(String token)? onSetAuthForTesting;

  @visibleForTesting
  void Function(String businessId)? onResubscribeForTesting;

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

    SupabaseClient? sb = testSupabaseClient;
    if (sb == null) {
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
    }

    final user = sb.auth.currentUser;
    if (user == null ||
        targetBizId == null ||
        !_uuidPattern.hasMatch(targetBizId.trim())) {
      _teardownChannel(sb);
      return;
    }

    final normalizedBizId = targetBizId.trim();
    final accessToken = sb.auth.currentSession?.accessToken;
    if (_subscribedBusinessId == normalizedBizId && _channel != null) {
      _syncRealtimeAuthToken(sb, accessToken);
      if (!_isConnected.value && _reconnectTimer == null) {
        _scheduleReconnect(normalizedBizId);
      }
      return;
    }

    _teardownChannel(sb);
    _subscribeBusinessChannel(sb, normalizedBizId);
  }

  /// Pushes a newly refreshed GoTrue JWT into Supabase Realtime so active
  /// tenant-scoped RLS subscriptions do not silently drop after 1 hour.
  void _syncRealtimeAuthToken(SupabaseClient sb, String? accessToken) {
    if (accessToken == null || accessToken.isEmpty) return;
    if (_lastAppliedAccessToken == accessToken) return;
    _lastAppliedAccessToken = accessToken;
    if (onSetAuthForTesting != null) {
      onSetAuthForTesting!(accessToken);
      return;
    }
    try {
      sb.realtime.setAuth(accessToken);
    } catch (error, stackTrace) {
      AppLogger.swallowed(
        'RealtimeSyncService',
        'Failed updating Realtime auth token',
        error,
        stackTrace,
      );
    }
  }

  /// Handles Realtime channel status transitions and triggers bounded
  /// exponential-backoff reconnection on disconnect.
  @visibleForTesting
  void handleChannelStatus({
    required RealtimeSubscribeStatus status,
    required String businessId,
    required String channelName,
    Object? error,
  }) {
    if (status == RealtimeSubscribeStatus.subscribed) {
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      _reconnectAttempts = 0;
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
        'Realtime channel disconnected ($status); fallback polling active and reconnect scheduled',
        error: error,
        context: {'business_id': businessId, 'channel': channelName},
      );
      _scheduleReconnect(businessId);
    }
  }

  void _scheduleReconnect(String businessId) {
    if (_subscribedBusinessId != businessId) return;
    if (_reconnectTimer != null) return;

    final shift = _reconnectAttempts.clamp(0, 5);
    final rawMs = reconnectBaseDelay.inMilliseconds * (1 << shift);
    final cappedMs = rawMs > reconnectMaxDelay.inMilliseconds
        ? reconnectMaxDelay.inMilliseconds
        : rawMs;
    _reconnectAttempts++;

    _reconnectTimer = Timer(Duration(milliseconds: cappedMs), () {
      _reconnectTimer = null;
      if (_subscribedBusinessId != businessId || _isConnected.value) return;

      if (onResubscribeForTesting != null) {
        onResubscribeForTesting!(businessId);
        return;
      }

      SupabaseClient? sb = testSupabaseClient;
      if (sb == null) {
        try {
          sb = Supabase.instance.client;
        } catch (error, stackTrace) {
          AppLogger.swallowed(
            'RealtimeSyncService',
            'Supabase unavailable during Realtime reconnect',
            error,
            stackTrace,
          );
          return;
        }
      }

      final activeBizId = CurrentBusinessService.instance.currentBusinessId?.trim();
      if (sb.auth.currentUser == null ||
          (activeBizId != null && activeBizId.isNotEmpty && activeBizId != businessId)) {
        _teardownChannel(sb);
        return;
      }

      _teardownChannel(sb, resetReconnectAttempts: false);
      _subscribeBusinessChannel(sb, businessId);
    });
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
    _syncRealtimeAuthToken(sb, sb.auth.currentSession?.accessToken);
    channel.subscribe((status, [error]) {
      if (_channel != channel) return;
      handleChannelStatus(
        status: status,
        businessId: businessId,
        channelName: channelName,
        error: error,
      );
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

    if (table == 'inventory_balances') {
      _pendingInventoryRefresh = true;
    } else if (table == 'stock_transfers') {
      _pendingInventoryRefresh = true;
      _pendingTransfersRefresh = true;
      if (!_hasPendingTransfersLocation) {
        _hasPendingTransfersLocation = true;
        _pendingTransfersLocationId = locationId;
      } else if (_pendingTransfersLocationId != locationId) {
        // Multiple locations mutated within one debounce window -> broaden to tenant scope.
        _pendingTransfersLocationId = null;
      }
    } else if (table == 'sales') {
      _pendingSalesRefresh = true;
      _pendingInventoryRefresh = true;
      if (!_hasPendingSalesLocation) {
        _hasPendingSalesLocation = true;
        _pendingSalesLocationId = locationId;
      } else if (_pendingSalesLocationId != locationId) {
        // Multiple locations sold within one debounce window -> broaden to tenant scope.
        _pendingSalesLocationId = null;
      }
    }

    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounceDuration, () {
      final notifyInventory = _pendingInventoryRefresh;
      final notifySales = _pendingSalesRefresh;
      final notifyTransfers = _pendingTransfersRefresh;
      final salesLoc = _pendingSalesLocationId;
      final transfersLoc = _pendingTransfersLocationId;
      _pendingInventoryRefresh = false;
      _pendingSalesRefresh = false;
      _pendingTransfersRefresh = false;
      _hasPendingSalesLocation = false;
      _pendingSalesLocationId = null;
      _hasPendingTransfersLocation = false;
      _pendingTransfersLocationId = null;

      if (notifyInventory) {
        InventoryChangeNotifier.instance.notifyInventoryChanged();
      }
      if (notifySales) {
        SalesChangeNotifier.instance.notifySalesChanged(
          businessId: businessId,
          locationId: salesLoc,
        );
      }
      if (notifyTransfers) {
        TransfersChangeNotifier.instance.notifyTransfersChanged(
          businessId: businessId,
          locationId: transfersLoc,
        );
      }
    });
  }

  void _teardownChannel(
    SupabaseClient? sb, {
    bool resetReconnectAttempts = true,
  }) {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    if (resetReconnectAttempts) {
      _reconnectAttempts = 0;
    }
    _pendingInventoryRefresh = false;
    _pendingSalesRefresh = false;
    _pendingTransfersRefresh = false;
    _hasPendingSalesLocation = false;
    _pendingSalesLocationId = null;
    _hasPendingTransfersLocation = false;
    _pendingTransfersLocationId = null;

    final existing = _channel;
    _channel = null;
    _subscribedBusinessId = null;
    _lastAppliedAccessToken = null;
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
    reconnectBaseDelay = const Duration(seconds: 2);
    reconnectMaxDelay = const Duration(seconds: 30);
    allowInTestForTesting = false;
    testSupabaseClient = null;
    onSetAuthForTesting = null;
    onResubscribeForTesting = null;
    _reconnectAttempts = 0;
    _lastAppliedAccessToken = null;
    _totalEventsReceived = 0;
    _lastEventAt = null;
    _isConnected.value = false;
  }
}
