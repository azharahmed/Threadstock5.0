import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import 'app_runtime_storage.dart';
import '../services/json_response_helper.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class AppPreferencesService {
  AppPreferencesService._();
  static final AppPreferencesService instance = AppPreferencesService._();

  static bool _dashboardSearchShortcutHintSeen = false;
  static String? _currentBusinessId;
  static int _terminalIdleTimeoutMinutes = 15;
  static bool _terminalAutoSignOutOnIdle = false;
  static bool _loaded = false;

  @visibleForTesting
  static String? customPrefsFilePathForTesting;

  static File? _flutterTestIsolatedPrefsFile;

  static File? _resolvePrefsFile() {
    try {
      if (customPrefsFilePathForTesting != null) {
        final customFile = File(customPrefsFilePathForTesting!);
        if (!customFile.parent.existsSync()) {
          customFile.parent.createSync(recursive: true);
        }
        return customFile;
      }

      if (Platform.environment['FLUTTER_TEST'] == 'true') {
        _flutterTestIsolatedPrefsFile ??= File(
          '${Directory.systemTemp.path}${Platform.pathSeparator}'
          'ts_flutter_test_prefs_${pid}_${Isolate.current.hashCode}.json',
        );
        return _flutterTestIsolatedPrefsFile;
      }

      if (Platform.isWindows) {
        final appData = Platform.environment['APPDATA'];
        if (appData != null && appData.trim().isNotEmpty) {
          final threadStockDir = Directory('$appData\\ThreadStock');
          if (!threadStockDir.existsSync()) {
            threadStockDir.createSync(recursive: true);
          }
          final appDataFile = File('$appData\\ThreadStock\\user_preferences.json');
          final legacyFile = File('config/user_preferences.json');
          if (!appDataFile.existsSync() && legacyFile.existsSync()) {
            try {
              appDataFile.writeAsStringSync(legacyFile.readAsStringSync(), flush: true);
            } catch (error, stackTrace) {
              AppLogger.swallowed('AppPreferencesService', 'Handled exception in _resolvePrefsFile', error, stackTrace);
            }
          }
          return appDataFile;
        }
      }

      return AppRuntimeStorage.resolveFile('user_preferences.json');
    } catch (error, stackTrace) {
      AppLogger.swallowed(
        'AppPreferencesService',
        'Fallback to AppRuntimeStorage in _resolvePrefsFile',
        error,
        stackTrace,
      );
      return AppRuntimeStorage.resolveFile('user_preferences.json');
    }
  }

  /// Whether the user has already seen the Dashboard search shortcut coachmark hint.
  Future<bool> hasSeenDashboardSearchShortcutHint() async {
    if (!_loaded) {
      _loadFromDisk();
    }
    return _dashboardSearchShortcutHintSeen;
  }

  bool get isDashboardSearchShortcutHintSeenSync {
    if (!_loaded) {
      _loadFromDisk();
    }
    return _dashboardSearchShortcutHintSeen;
  }

  /// Marks the Dashboard search shortcut hint as seen.
  Future<void> markDashboardSearchShortcutHintSeen() async {
    _dashboardSearchShortcutHintSeen = true;
    _saveToDisk();
  }

  /// The active business ID saved from user preference or previous session.
  String? get currentBusinessId {
    if (!_loaded) {
      _loadFromDisk();
    }
    return _currentBusinessId;
  }

  static bool _isValidUuid(String? value) {
    if (value == null) return false;
    final trimmed = value.trim();
    if (trimmed.length != 36) return false;
    return RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(trimmed);
  }

  /// Saves the active business ID to preferences.
  Future<void> setCurrentBusinessId(String? businessId) async {
    if (!_loaded) {
      _loadFromDisk();
    }
    if (businessId != null && businessId.isNotEmpty) {
      final trimmed = businessId.trim();
      if (!_isValidUuid(trimmed)) {
        AppLogger.debug('AppPreferencesService', 'Refusing to persist non-UUID business ID: "$trimmed". Purging.');
        _currentBusinessId = null;
      } else {
        _currentBusinessId = trimmed;
      }
    } else {
      _currentBusinessId = null;
    }
    _saveToDisk();
  }

  static final Map<String, String> _companyLogoUrls = {};
  static final _companyLogoChanges = ValueNotifier<int>(0);

  Listenable get companyLogoChanges => _companyLogoChanges;

  /// Gets the persisted company logo URL for the given business.
  String? getCompanyLogoUrl(String businessId) {
    if (!_loaded) {
      _loadFromDisk();
    }
    return _companyLogoUrls[businessId];
  }

  /// Sets the company logo URL for the given business.
  Future<void> setCompanyLogoUrl(String businessId, String? url) async {
    if (!_loaded) {
      _loadFromDisk();
    }
    final previousUrl = _companyLogoUrls[businessId];
    if (url == null || url.isEmpty) {
      _companyLogoUrls.remove(businessId);
    } else {
      _companyLogoUrls[businessId] = url;
    }
    if (_companyLogoUrls[businessId] != previousUrl) {
      _companyLogoChanges.value++;
    }
    _saveToDisk();
  }

  static final Map<String, String> _currentLocationByBusiness = {};

  /// Gets the persisted active POS/Sales location ID for the given business.
  String? getCurrentLocationId(String businessId) {
    if (!_loaded) {
      _loadFromDisk();
    }
    return _currentLocationByBusiness[businessId];
  }

  /// Sets the active POS/Sales location ID for the given business.
  Future<void> setCurrentLocationId(
    String businessId,
    String? locationId,
  ) async {
    if (!_loaded) {
      _loadFromDisk();
    }
    final trimmedBizId = businessId.trim();
    if (!_isValidUuid(trimmedBizId)) {
      AppLogger.debug('AppPreferencesService', 'Ignoring location preference for non-UUID business: "$trimmedBizId"');
      return;
    }
    if (locationId == null || locationId.isEmpty) {
      _currentLocationByBusiness.remove(trimmedBizId);
    } else {
      _currentLocationByBusiness[trimmedBizId] = locationId;
    }
    _saveToDisk();
  }

  // ---------------------------------------------------------------------------
  // Inventory-specific location scope (independent of POS/Sales location)
  // Default is 'all' — Inventory always shows all locations until the user
  // explicitly narrows the scope.
  // ---------------------------------------------------------------------------

  static final Map<String, String> _billingEmails = {};
  static final Map<String, Map<String, dynamic>> _workspacePreferences = {};

  static const String defaultDateFormat = 'DD/MM/YYYY';
  static const String defaultFirstDayOfWeek = 'Monday';
  static const String defaultTableDensity = 'Compact Density';
  static const String defaultRowsPerPage = '50 Items';
  static const bool defaultEnableQuickKeyboardShortcuts = true;

  /// Gets the locally stored billing contact email for the business, or empty
  /// string when none has been configured on this device.
  String getBillingContactEmail(String businessId) {
    if (!_loaded) {
      _loadFromDisk();
    }
    return _billingEmails[businessId] ?? '';
  }

  /// Sets the locally stored billing contact email for the business.
  Future<void> setBillingContactEmail(String businessId, String email) async {
    if (!_loaded) {
      _loadFromDisk();
    }
    final normalized = email.trim();
    if (normalized.isEmpty) {
      _billingEmails.remove(businessId);
    } else {
      _billingEmails[businessId] = normalized;
    }
    _saveToDisk();
  }

  Map<String, dynamic> _prefsForBusiness(String businessId) {
    if (!_loaded) {
      _loadFromDisk();
    }
    return _workspacePreferences[businessId] ?? const <String, dynamic>{};
  }

  Future<void> _setWorkspacePref(
    String businessId,
    String key,
    Object value,
  ) async {
    if (!_loaded) {
      _loadFromDisk();
    }
    final existing = Map<String, dynamic>.from(
      _workspacePreferences[businessId] ?? const <String, dynamic>{},
    );
    existing[key] = value;
    _workspacePreferences[businessId] = existing;
    _saveToDisk();
  }

  String getDateFormat(String businessId) =>
      (_prefsForBusiness(businessId)['dateFormat'] as String?) ??
      defaultDateFormat;

  Future<void> setDateFormat(String businessId, String value) =>
      _setWorkspacePref(businessId, 'dateFormat', value);

  String getFirstDayOfWeek(String businessId) =>
      (_prefsForBusiness(businessId)['firstDayOfWeek'] as String?) ??
      defaultFirstDayOfWeek;

  Future<void> setFirstDayOfWeek(String businessId, String value) =>
      _setWorkspacePref(businessId, 'firstDayOfWeek', value);

  String getTableDensity(String businessId) =>
      (_prefsForBusiness(businessId)['tableDensity'] as String?) ??
      defaultTableDensity;

  Future<void> setTableDensity(String businessId, String value) =>
      _setWorkspacePref(businessId, 'tableDensity', value);

  String getDefaultRowsPerPage(String businessId) =>
      (_prefsForBusiness(businessId)['defaultRowsPerPage'] as String?) ??
      defaultRowsPerPage;

  Future<void> setDefaultRowsPerPage(String businessId, String value) =>
      _setWorkspacePref(businessId, 'defaultRowsPerPage', value);

  bool getEnableQuickKeyboardShortcuts(String businessId) =>
      (_prefsForBusiness(businessId)['enableQuickKeyboardShortcuts'] as bool?) ??
      defaultEnableQuickKeyboardShortcuts;

  Future<void> setEnableQuickKeyboardShortcuts(String businessId, bool value) =>
      _setWorkspacePref(businessId, 'enableQuickKeyboardShortcuts', value);

  static final Map<String, String> _inventoryLocationByBusiness = {};

  /// Gets the persisted Inventory location scope for the given business.
  /// Returns 'all' when no explicit preference is stored.
  String getInventoryLocationId(String businessId) {
    if (!_loaded) {
      _loadFromDisk();
    }
    return _inventoryLocationByBusiness[businessId] ?? 'all';
  }

  static final Map<String, List<Map<String, dynamic>>> _dashboardLayouts = {};

  /// Gets persisted dashboard layout scoped to business and user.
  List<Map<String, dynamic>>? getDashboardLayout(
    String businessId, {
    String? userId,
  }) {
    if (!_loaded) {
      _loadFromDisk();
    }
    final key = '${businessId}_${userId ?? 'default'}';
    return _dashboardLayouts[key];
  }

  /// Sets persisted dashboard layout scoped to business and user.
  Future<void> setDashboardLayout(
    String businessId,
    List<Map<String, dynamic>> layout, {
    String? userId,
  }) async {
    if (!_loaded) {
      _loadFromDisk();
    }
    final key = '${businessId}_${userId ?? 'default'}';
    final previous = _dashboardLayouts[key];
    _dashboardLayouts[key] = layout;
    try {
      _saveToDisk();
    } catch (e) {
      if (previous != null) {
        _dashboardLayouts[key] = previous;
      } else {
        _dashboardLayouts.remove(key);
      }
      rethrow;
    }
  }

  /// Clears persisted dashboard layout scoped to business and user.
  Future<void> clearDashboardLayout(String businessId, {String? userId}) async {
    if (!_loaded) {
      _loadFromDisk();
    }
    final key = '${businessId}_${userId ?? 'default'}';
    final previous = _dashboardLayouts[key];
    _dashboardLayouts.remove(key);
    try {
      _saveToDisk();
    } catch (e) {
      if (previous != null) {
        _dashboardLayouts[key] = previous;
      }
      rethrow;
    }
  }

  /// Sets the Inventory location scope for the given business.
  /// Pass 'all' or null to reset to all-locations view.
  Future<void> setInventoryLocationId(
    String businessId,
    String? locationId,
  ) async {
    if (!_loaded) {
      _loadFromDisk();
    }
    final trimmedBizId = businessId.trim();
    if (!_isValidUuid(trimmedBizId)) {
      AppLogger.debug('AppPreferencesService', 'Ignoring inventory location preference for non-UUID business: "$trimmedBizId"');
      return;
    }
    if (locationId == null || locationId.isEmpty || locationId == 'all') {
      _inventoryLocationByBusiness.remove(trimmedBizId);
    } else {
      _inventoryLocationByBusiness[trimmedBizId] = locationId;
    }
    _saveToDisk();
  }

  void _loadFromDisk() {
    _loaded = true;
    try {
      final file = _resolvePrefsFile();
      if (file == null || !file.existsSync()) return;
      final content = file.readAsStringSync();
      final data =
          JsonResponseHelper.decodeOptionalJsonResponse<Map<String, dynamic>>(
            content,
            source: 'AppPreferencesService.loadFromDisk (${file.path})',
          );
      if (data == null) return;
      _dashboardSearchShortcutHintSeen =
          data['dashboardSearchShortcutHintSeen'] == true;
      final rawBizId = data['currentBusinessId'];
      if (rawBizId is String && rawBizId.trim().isNotEmpty) {
        final trimmed = rawBizId.trim();
        if (_isValidUuid(trimmed)) {
          _currentBusinessId = trimmed;
        } else {
          AppLogger.debug('AppPreferencesService', 'Discarding non-UUID currentBusinessId from disk: "$trimmed"');
          _currentBusinessId = null;
        }
      }
      final rawLogos = data['companyLogoUrls'];
      if (rawLogos is Map) {
        _companyLogoUrls.clear();
        for (final entry in rawLogos.entries) {
          if (entry.key is String && entry.value is String) {
            _companyLogoUrls[entry.key as String] = entry.value as String;
          }
        }
      }
      final rawLocs = data['currentLocationByBusiness'];
      if (rawLocs is Map) {
        _currentLocationByBusiness.clear();
        for (final entry in rawLocs.entries) {
          if (entry.key is String && entry.value is String) {
            final k = (entry.key as String).trim();
            if (_isValidUuid(k)) {
              _currentLocationByBusiness[k] = entry.value as String;
            }
          }
        }
      }
      final rawInvLocs = data['inventoryLocationByBusiness'];
      if (rawInvLocs is Map) {
        _inventoryLocationByBusiness.clear();
        for (final entry in rawInvLocs.entries) {
          if (entry.key is String && entry.value is String) {
            final k = (entry.key as String).trim();
            if (_isValidUuid(k)) {
              _inventoryLocationByBusiness[k] = entry.value as String;
            }
          }
        }
      }
      final rawBillingEmails = data['billingEmails'];
      if (rawBillingEmails is Map) {
        _billingEmails.clear();
        for (final entry in rawBillingEmails.entries) {
          if (entry.key is String && entry.value is String) {
            _billingEmails[entry.key as String] = entry.value as String;
          }
        }
      }
      final rawWorkspacePrefs = data['workspacePreferences'];
      if (rawWorkspacePrefs is Map) {
        _workspacePreferences.clear();
        for (final entry in rawWorkspacePrefs.entries) {
          if (entry.key is String && entry.value is Map) {
            _workspacePreferences[entry.key as String] =
                Map<String, dynamic>.from(entry.value as Map);
          }
        }
      }
      final rawIdleMinutes = data['terminalIdleTimeoutMinutes'];
      if (rawIdleMinutes is int && rawIdleMinutes >= 0 && rawIdleMinutes <= 240) {
        _terminalIdleTimeoutMinutes = rawIdleMinutes;
      }
      final rawAutoSignOut = data['terminalAutoSignOutOnIdle'];
      if (rawAutoSignOut is bool) {
        _terminalAutoSignOutOnIdle = rawAutoSignOut;
      }
      final rawDashboardLayouts = data['dashboardLayouts'];
      if (rawDashboardLayouts is Map) {
        _dashboardLayouts.clear();
        for (final entry in rawDashboardLayouts.entries) {
          if (entry.key is String && entry.value is List) {
            _dashboardLayouts[entry.key as String] = (entry.value as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList();
          }
        }
      }
    } catch (e) {
      AppLogger.warn('AppPreferencesService', 'Error loading preferences: $e');
    }
  }

  static bool saveFailureSimulatedForTesting = false;

  void _saveToDisk() {
    if (!kReleaseMode && saveFailureSimulatedForTesting) {
      throw const FileSystemException(
        'Simulated disk write failure / permission denied',
      );
    }
    try {
      final file = _resolvePrefsFile();
      if (file == null) {
        throw const FileSystemException('Could not resolve preferences file');
      }
      final data = {
        'dashboardSearchShortcutHintSeen': _dashboardSearchShortcutHintSeen,
        'currentBusinessId': _currentBusinessId,
        'companyLogoUrls': _companyLogoUrls,
        'currentLocationByBusiness': _currentLocationByBusiness,
        'inventoryLocationByBusiness': _inventoryLocationByBusiness,
        'billingEmails': _billingEmails,
        'workspacePreferences': _workspacePreferences,
        'dashboardLayouts': _dashboardLayouts,
        'terminalIdleTimeoutMinutes': _terminalIdleTimeoutMinutes,
        'terminalAutoSignOutOnIdle': _terminalAutoSignOutOnIdle,
        'updatedAt': DateTime.now().toIso8601String(),
      };
      file.writeAsStringSync(jsonEncode(data), flush: true);
    } catch (e) {
      AppLogger.warn('AppPreferencesService', 'Error saving preferences: $e');
      rethrow;
    }
  }

  bool get dashboardSearchShortcutHintSeen =>
      isDashboardSearchShortcutHintSeenSync;

  int get terminalIdleTimeoutMinutes {
    if (!_loaded) {
      _loadFromDisk();
    }
    return _terminalIdleTimeoutMinutes;
  }

  Future<void> setTerminalIdleTimeoutMinutes(int minutes) async {
    if (!_loaded) {
      _loadFromDisk();
    }
    _terminalIdleTimeoutMinutes = minutes.clamp(0, 240);
    _saveToDisk();
  }

  bool get terminalAutoSignOutOnIdle {
    if (!_loaded) {
      _loadFromDisk();
    }
    return _terminalAutoSignOutOnIdle;
  }

  Future<void> setTerminalAutoSignOutOnIdle(bool enabled) async {
    if (!_loaded) {
      _loadFromDisk();
    }
    _terminalAutoSignOutOnIdle = enabled;
    _saveToDisk();
  }

  Future<void> setDashboardSearchShortcutHintSeen(bool seen) async {
    _dashboardSearchShortcutHintSeen = seen;
    _loaded = true;
    _saveToDisk();
  }

  /// Clears only auth-dependent cached preferences (business selection, locations, logos, billing emails).
  /// Preserves non-auth preferences like dashboardSearchShortcutHintSeen.
  Future<void> clearAuthDependentCache() async {
    if (!_loaded) {
      _loadFromDisk();
    }
    _currentBusinessId = null;
    _currentLocationByBusiness.clear();
    _inventoryLocationByBusiness.clear();
    final hadCompanyLogos = _companyLogoUrls.isNotEmpty;
    _companyLogoUrls.clear();
    _billingEmails.clear();
    if (hadCompanyLogos) {
      _companyLogoChanges.value++;
    }
    _saveToDisk();
  }

  @visibleForTesting
  static void reloadForTesting() {
    _loaded = false;
    _currentBusinessId = null;
    _currentLocationByBusiness.clear();
    _inventoryLocationByBusiness.clear();
    _billingEmails.clear();
    _workspacePreferences.clear();
    saveFailureSimulatedForTesting = false;
  }

  @visibleForTesting
  static void resetForTesting({bool seen = false, String? businessId}) {
    _dashboardSearchShortcutHintSeen = seen;
    _currentBusinessId = businessId;
    _terminalIdleTimeoutMinutes = 15;
    _terminalAutoSignOutOnIdle = false;
    _currentLocationByBusiness.clear();
    _inventoryLocationByBusiness.clear();
    _billingEmails.clear();
    _workspacePreferences.clear();
    saveFailureSimulatedForTesting = false;
    customPrefsFilePathForTesting = null;
    _loaded = true;
  }

  @visibleForTesting
  void reset({bool seen = false, String? businessId}) {
    resetForTesting(seen: seen, businessId: businessId);
  }
}
