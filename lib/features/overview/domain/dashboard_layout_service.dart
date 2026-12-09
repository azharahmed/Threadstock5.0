import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/config/app_preferences_service.dart';
import '../data/dashboard_repository.dart';
import 'dashboard_widget_config.dart';
import 'package:threadstock/core/logging/app_logger.dart';

/// Service responsible for managing dashboard widget arrangement, draft editing,
/// persistence, permission gating, and customization mode state.
class DashboardLayoutService extends ChangeNotifier {
  DashboardLayoutService._();

  static final DashboardLayoutService instance = DashboardLayoutService._();

  /// Current layout schema version for migration and corrupted layout detection.
  static const int currentLayoutVersion = 2;

  List<DashboardWidgetConfig> _currentLayout = [];
  List<DashboardWidgetConfig> _draftLayout = [];
  bool _isCustomizing = false;
  bool _isLoaded = false;
  bool _isDirty = false;
  bool _isSaving = false;
  bool _hasUserSavedLayout = false;

  int _layoutGeneration = 0;
  List<DashboardWidgetConfig>? _cachedAuthorizedWidgets;
  String? _lastAuthCacheKey;
  List<DashboardWidgetConfig>? _cachedDisplayWidgets;
  String? _lastDisplayCacheKey;
  String? _lastLoggedAuthorizedSignature;
  String? _lastLoadedBusinessId;
  String? _lastLoadedUserId;

  /// Invalidates the memoized dashboard widget visibility and layout calculations.
  void invalidateCache() {
    _cachedAuthorizedWidgets = null;
    _lastAuthCacheKey = null;
    _cachedDisplayWidgets = null;
    _lastDisplayCacheKey = null;
  }

  bool get isCustomizing => _isCustomizing;
  bool get isLoaded => _isLoaded;
  bool get isDirty => _isDirty;
  bool get isSaving => _isSaving;
  bool get hasUserSavedLayout => _hasUserSavedLayout;

  List<DashboardWidgetConfig> get currentLayout =>
      List.unmodifiable(_isCustomizing ? _draftLayout : _currentLayout);

  String _resolveBusinessId(String? businessId) {
    return businessId ??
        CurrentBusinessService.instance.currentBusinessId ??
        AppPreferencesService.instance.currentBusinessId ??
        'default';
  }

  String? _resolveUserId(String? userId) {
    if (userId != null) return userId;
    return AuthService.instance.currentUser?.id ??
        AuthorizationService.instance.teamMemberId ??
        AuthorizationService.instance.roleId ??
        'owner';
  }

  /// Validates a candidate layout against corruption or schema incompatibility.
  static bool isLayoutValid(List<DashboardWidgetConfig> layout) {
    if (layout.length < 5) return false;
    final seen = <DashboardWidgetType>{};
    for (final config in layout) {
      if (seen.contains(config.type)) return false;
      seen.add(config.type);
      if (!DashboardWidgetRegistry.registry.containsKey(config.type))
        return false;
      if (config.columns < 1 || config.columns > 12) return false;
    }
    return true;
  }

  /// Initializes and loads the dashboard layout for the current user and business.
  Future<void> loadLayout({String? businessId, String? userId}) async {
    final bId = _resolveBusinessId(businessId);
    final uId = _resolveUserId(userId);

    if (_isLoaded &&
        !_isDirty &&
        !_isCustomizing &&
        bId == _lastLoadedBusinessId &&
        uId == _lastLoadedUserId) {
      return;
    }
    if (bId != _lastLoadedBusinessId || uId != _lastLoadedUserId) {
      if (_isCustomizing) {
        cancelCustomizing();
      }
    }
    _lastLoadedBusinessId = bId;
    _lastLoadedUserId = uId;

    final previousLayout = List<DashboardWidgetConfig>.from(_currentLayout);

    final savedRaw = AppPreferencesService.instance.getDashboardLayout(
      bId,
      userId: uId,
    );

    if (savedRaw != null && savedRaw.isNotEmpty) {
      try {
        final parsed = savedRaw
            .map((item) => DashboardWidgetConfig.fromJson(item))
            .toList();

        final hasValidVersion = savedRaw.any(
          (item) => item['version'] == currentLayoutVersion,
        );

        if (hasValidVersion && isLayoutValid(parsed)) {
          _currentLayout = parsed;
          _hasUserSavedLayout = true;
          if (kDebugMode) {
            AppLogger.debug('DashboardLayout', 'loaded valid stored layout: count=${_currentLayout.length}');
          }
        } else {
          if (kDebugMode) {
            AppLogger.warn('DashboardLayout', 'invalid stored layout: hasValidVersion=$hasValidVersion count=${parsed.length}');
            AppLogger.debug('DashboardLayout', 'recovery=default');
          }
          _currentLayout = List.from(DashboardWidgetRegistry.defaultLayout);
          _hasUserSavedLayout = false;
        }
      } catch (e) {
        if (kDebugMode) {
          AppLogger.warn('DashboardLayout', 'invalid stored layout: error=$e');
          AppLogger.debug('DashboardLayout', 'recovery=default');
        }
        _currentLayout = List.from(DashboardWidgetRegistry.defaultLayout);
        _hasUserSavedLayout = false;
      }
    } else {
      _currentLayout = List.from(DashboardWidgetRegistry.defaultLayout);
      _hasUserSavedLayout = false;
    }

    _draftLayout = List.from(_currentLayout);
    _isDirty = false;
    _isLoaded = true;
    _layoutGeneration++;
    invalidateCache();
    if (!listEquals(previousLayout, _currentLayout)) {
      notifyListeners();
    }
  }

  String _buildAuthCacheKey({
    required String businessId,
    required String userId,
  }) {
    final auth = AuthorizationService.instance;
    final role = auth.roleName ?? '';
    final isOwner = auth.isOwner || (role.toLowerCase() == 'owner');
    final permsSignature = isOwner ? 'owner' : auth.permissions.join(',');
    return '$businessId|$userId|$role|$isOwner|$permsSignature|$_layoutGeneration|$_isCustomizing|$_hasUserSavedLayout';
  }

  /// Authoritatively computes or returns cached authorized widgets for the user.
  List<DashboardWidgetConfig> getAuthorizedWidgets({
    String? businessId,
    String? userId,
  }) {
    if (_currentLayout.isEmpty) {
      _currentLayout = List.from(DashboardWidgetRegistry.defaultLayout);
      _draftLayout = List.from(_currentLayout);
      _isLoaded = true;
    }

    final bId = _resolveBusinessId(businessId);
    final uId = _resolveUserId(userId) ?? 'owner';
    final cacheKey = _buildAuthCacheKey(businessId: bId, userId: uId);

    if (_lastAuthCacheKey == cacheKey && _cachedAuthorizedWidgets != null) {
      return _cachedAuthorizedWidgets!;
    }

    final activeList = _isCustomizing ? _draftLayout : _currentLayout;
    final auth = AuthorizationService.instance;
    final isOwner = auth.isOwner || (auth.roleName?.toLowerCase() == 'owner');

    final authorized = activeList.where((config) {
      // Hide widgets that have been removed/hidden
      if (!config.visible) {
        return false;
      }

      // Check if widget exists in registry
      if (!DashboardWidgetRegistry.registry.containsKey(config.type)) {
        return false;
      }

      final meta = DashboardWidgetRegistry.getMeta(config.type);

      // Check permissions: Owner account has full access
      if (!isOwner && meta.requiredPermission != null) {
        if (!auth.can(meta.requiredPermission!)) {
          return false;
        }
      }

      return true;
    }).toList();

    // Summarized diagnostic log in debug mode only when authorized set actually changes
    final authSignature =
        '${authorized.length}/${activeList.length}:${authorized.map((w) => w.type.name).join(',')}';
    if (kDebugMode && authSignature != _lastLoggedAuthorizedSignature) {
      _lastLoggedAuthorizedSignature = authSignature;
      AppLogger.debug('DashboardLayoutService', 'DashboardLayout: ${authorized.length}/${activeList.length} widgets authorized');
    }

    _lastAuthCacheKey = cacheKey;
    _cachedAuthorizedWidgets = List.unmodifiable(authorized);
    return _cachedAuthorizedWidgets!;
  }

  /// Returns the active list of widgets to display on the dashboard grid.
  ///
  /// Always filters out widgets requiring permissions the user lacks,
  /// and filters out hidden widgets (`visible == false`).
  ///
  /// In adaptive default mode (user has not saved a customized layout),
  /// operational zero-state widgets (Low Stock = 0, Pending Transfers = 0/none)
  /// are omitted, while user-saved layouts remain authoritative.
  List<DashboardWidgetConfig> getDisplayWidgets({
    String? businessId,
    String? userId,
    DashboardData? data,
  }) {
    final authorized = getAuthorizedWidgets(
      businessId: businessId,
      userId: userId,
    );

    // If user has saved a layout OR is customizing, do not adaptively filter zero states
    if (_hasUserSavedLayout || _isCustomizing || data == null) {
      return authorized;
    }

    final dataKey =
        '${data.lowStockCount}:${data.pendingTransfersCount}:${data.resolvedPendingTransfers}';
    final displayCacheKey = '$_lastAuthCacheKey|$dataKey';

    if (_lastDisplayCacheKey == displayCacheKey &&
        _cachedDisplayWidgets != null) {
      return _cachedDisplayWidgets!;
    }

    // Adaptive default layout: omit useless zero-state operational widgets
    final omitLowStock = data.lowStockCount <= 0;
    final pendingCount =
        data.pendingTransfersCount ??
        (int.tryParse(data.resolvedPendingTransfers) ?? 0);
    final omitPendingTransfers =
        pendingCount <= 0 ||
        data.resolvedPendingTransfers == '—' ||
        data.resolvedPendingTransfers.toLowerCase() == 'none';

    final result = <DashboardWidgetConfig>[];
    for (final config in authorized) {
      if (config.type == DashboardWidgetType.lowStock && omitLowStock) {
        continue;
      }
      if (config.type == DashboardWidgetType.pendingTransfers &&
          omitPendingTransfers) {
        continue;
      }

      // Responsive column expansion for Row 2 cards if low stock / pending transfers omitted
      if (config.type == DashboardWidgetType.netSales ||
          config.type == DashboardWidgetType.totalStock) {
        if (omitLowStock && omitPendingTransfers) {
          result.add(config.copyWith(columns: 6));
          continue;
        } else if (omitLowStock || omitPendingTransfers) {
          result.add(config.copyWith(columns: 4));
          continue;
        }
      } else if (config.type == DashboardWidgetType.lowStock &&
          omitPendingTransfers) {
        result.add(config.copyWith(columns: 4));
        continue;
      } else if (config.type == DashboardWidgetType.pendingTransfers &&
          omitLowStock) {
        result.add(config.copyWith(columns: 4));
        continue;
      }

      result.add(config);
    }

    _lastDisplayCacheKey = displayCacheKey;
    _cachedDisplayWidgets = List.unmodifiable(result);
    return _cachedDisplayWidgets!;
  }

  /// Toggles dashboard customization mode.
  ///
  /// Enters draft editing mode on true, or cancels draft on false unless explicitly saved.
  void setCustomizing(bool customizing) {
    if (_isCustomizing != customizing) {
      _isCustomizing = customizing;
      if (customizing) {
        _draftLayout = List.from(_currentLayout);
        _isDirty = false;
      } else {
        _draftLayout = List.from(_currentLayout);
        _isDirty = false;
      }
      _layoutGeneration++;
      invalidateCache();
      notifyListeners();
    }
  }

  /// Cancels customize mode without saving draft modifications.
  void cancelCustomizing() {
    _draftLayout = List.from(_currentLayout);
    _isDirty = false;
    _isCustomizing = false;
    _layoutGeneration++;
    invalidateCache();
    notifyListeners();
  }

  /// Moves a widget from source position directly to target widget's position.
  Future<void> moveWidget(
    DashboardWidgetType source,
    DashboardWidgetType target, {
    String? businessId,
    String? userId,
  }) async {
    final list = _isCustomizing ? _draftLayout : _currentLayout;
    final sourceIdx = list.indexWhere((c) => c.type == source);
    final targetIdx = list.indexWhere((c) => c.type == target);
    if (sourceIdx == -1 || targetIdx == -1 || sourceIdx == targetIdx) return;

    final item = list.removeAt(sourceIdx);
    list.insert(targetIdx, item);

    // Recompute orders
    for (int i = 0; i < list.length; i++) {
      list[i] = list[i].copyWith(order: i);
    }

    if (_isCustomizing) {
      _isDirty = true;
    }
    _layoutGeneration++;
    invalidateCache();
    notifyListeners();
    if (!_isCustomizing) {
      await _persistCurrentLayout(businessId: businessId, userId: userId);
    }
  }

  /// Reorders widgets in the layout by raw index (kept for unit test compatibility).
  Future<void> reorder(
    int oldIndex,
    int newIndex, {
    String? businessId,
    String? userId,
  }) async {
    final list = _isCustomizing ? _draftLayout : _currentLayout;
    if (oldIndex < 0 || oldIndex >= list.length) return;
    if (newIndex < 0 || newIndex > list.length) return;

    if (oldIndex < newIndex) {
      newIndex -= 1;
    }

    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);

    for (int i = 0; i < list.length; i++) {
      list[i] = list[i].copyWith(order: i);
    }

    if (_isCustomizing) {
      _isDirty = true;
    }
    _layoutGeneration++;
    invalidateCache();
    notifyListeners();
    if (!_isCustomizing) {
      await _persistCurrentLayout(businessId: businessId, userId: userId);
    }
  }

  /// Adds or unhides a widget in the active dashboard layout.
  Future<void> addWidget(
    DashboardWidgetType type, {
    String? businessId,
    String? userId,
  }) async {
    final list = _isCustomizing ? _draftLayout : _currentLayout;
    final idx = list.indexWhere((c) => c.type == type);
    if (idx != -1) {
      list[idx] = list[idx].copyWith(visible: true);
    } else {
      final meta = DashboardWidgetRegistry.getMeta(type);
      list.add(
        DashboardWidgetConfig(
          type: type,
          visible: true,
          order: list.length,
          columns: meta.defaultColumns,
        ),
      );
    }

    if (_isCustomizing) {
      _isDirty = true;
    }
    _layoutGeneration++;
    invalidateCache();
    notifyListeners();
    if (!_isCustomizing) {
      await _persistCurrentLayout(businessId: businessId, userId: userId);
    }
  }

  /// Removes a widget completely from the active dashboard layout state.
  Future<void> removeWidget(
    DashboardWidgetType type, {
    String? businessId,
    String? userId,
  }) async {
    final meta = DashboardWidgetRegistry.getMeta(type);
    if (!meta.removable) return;

    final list = _isCustomizing ? _draftLayout : _currentLayout;
    final idx = list.indexWhere((c) => c.type == type);
    if (idx != -1) {
      list.removeAt(idx);
      for (int i = 0; i < list.length; i++) {
        list[i] = list[i].copyWith(order: i);
      }
      if (_isCustomizing) {
        _isDirty = true;
      }
      _layoutGeneration++;
      invalidateCache();
      notifyListeners();
      if (!_isCustomizing) {
        await _persistCurrentLayout(businessId: businessId, userId: userId);
      }
    }
  }

  /// Inserts a widget at a specific index or appends it (e.g. for Undo).
  Future<void> insertWidget(
    DashboardWidgetConfig config, {
    int? atIndex,
    String? businessId,
    String? userId,
  }) async {
    final list = _isCustomizing ? _draftLayout : _currentLayout;
    if (list.any((c) => c.type == config.type)) return;

    if (atIndex != null && atIndex >= 0 && atIndex <= list.length) {
      list.insert(atIndex, config);
    } else {
      list.add(config);
    }

    for (int i = 0; i < list.length; i++) {
      list[i] = list[i].copyWith(order: i);
    }

    if (_isCustomizing) {
      _isDirty = true;
    }
    _layoutGeneration++;
    invalidateCache();
    notifyListeners();
    if (!_isCustomizing) {
      await _persistCurrentLayout(businessId: businessId, userId: userId);
    }
  }

  /// Toggles visibility for a specific widget type.
  Future<void> setWidgetVisibility(
    DashboardWidgetType type,
    bool visible, {
    String? businessId,
    String? userId,
  }) async {
    if (visible) {
      await addWidget(type, businessId: businessId, userId: userId);
    } else {
      await removeWidget(type, businessId: businessId, userId: userId);
    }
  }

  /// Saves the active draft layout to disk and exits customization mode.
  Future<bool> saveCurrentLayout({String? businessId, String? userId}) async {
    _isSaving = true;
    notifyListeners();
    final previousSavedLayout = List<DashboardWidgetConfig>.from(_currentLayout);
    final wasUserSaved = _hasUserSavedLayout;
    try {
      if (_isCustomizing) {
        _currentLayout = List.from(_draftLayout);
      }
      _hasUserSavedLayout = true;
      await _persistCurrentLayout(businessId: businessId, userId: userId);
      _isDirty = false;
      _isCustomizing = false;
      _isSaving = false;
      _layoutGeneration++;
      invalidateCache();
      notifyListeners();
      if (kDebugMode) {
        AppLogger.debug('DashboardLayout', 'save layout complete');
      }
      return true;
    } catch (e) {
      // Rollback to prevent showing unsaved layout as saved!
      _currentLayout = previousSavedLayout;
      _hasUserSavedLayout = wasUserSaved;
      _isSaving = false;
      _isDirty = true;
      invalidateCache();
      notifyListeners();
      if (kDebugMode) {
        AppLogger.warn('DashboardLayout', 'save layout failed: $e');
      }
      return false;
    }
  }

  /// Saves an explicit list of widget configs.
  Future<void> saveLayout(
    List<DashboardWidgetConfig> configs, {
    String? businessId,
    String? userId,
  }) async {
    _currentLayout = List.from(configs);
    _draftLayout = List.from(configs);
    _hasUserSavedLayout = true;
    _isDirty = false;
    _layoutGeneration++;
    invalidateCache();
    notifyListeners();
    await _persistCurrentLayout(businessId: businessId, userId: userId);
  }

  /// Resets the dashboard back to the official default ThreadStock arrangement.
  Future<bool> resetToDefault({String? businessId, String? userId}) async {
    if (_isCustomizing) {
      _draftLayout = List.from(DashboardWidgetRegistry.defaultLayout);
      _isDirty = true;
      _layoutGeneration++;
      invalidateCache();
      notifyListeners();
      if (kDebugMode) {
        AppLogger.debug('DashboardLayout', 'draft reset to default complete (unsaved)');
      }
      return true;
    }

    final previousLayout = List<DashboardWidgetConfig>.from(_currentLayout);
    final previousUserSaved = _hasUserSavedLayout;

    _currentLayout = List.from(DashboardWidgetRegistry.defaultLayout);
    _draftLayout = List.from(_currentLayout);
    _hasUserSavedLayout = false;
    _isDirty = false;
    _isLoaded = true;
    _layoutGeneration++;
    _lastLoggedAuthorizedSignature = null;
    _lastLoadedBusinessId = null;
    _lastLoadedUserId = null;
    invalidateCache();
    notifyListeners();
    final bId = _resolveBusinessId(businessId);
    final uId = _resolveUserId(userId);
    try {
      await AppPreferencesService.instance.clearDashboardLayout(bId, userId: uId);
      if (kDebugMode) {
        AppLogger.debug('DashboardLayout', 'reset to default layout complete');
      }
      return true;
    } catch (e) {
      _currentLayout = previousLayout;
      _draftLayout = List.from(previousLayout);
      _hasUserSavedLayout = previousUserSaved;
      invalidateCache();
      notifyListeners();
      if (kDebugMode) {
        AppLogger.warn('DashboardLayout', 'reset to default layout failed: $e');
      }
      return false;
    }
  }

  Future<void> _persistCurrentLayout({
    String? businessId,
    String? userId,
  }) async {
    final bId = _resolveBusinessId(businessId);
    final uId = _resolveUserId(userId);
    final raw = _currentLayout.map((c) {
      final json = c.toJson();
      json['version'] = currentLayoutVersion;
      return json;
    }).toList();
    await AppPreferencesService.instance.setDashboardLayout(
      bId,
      raw,
      userId: uId,
    );
  }
}
