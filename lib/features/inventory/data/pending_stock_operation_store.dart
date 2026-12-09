import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import '../../../../core/services/json_response_helper.dart';
import 'package:threadstock/core/logging/app_logger.dart';

/// Represents a persistent stock adjustment operation record.
/// Survives process termination, network drops, and application restarts.
class PendingStockOperation {
  final String operationId;
  final String businessId;
  final String userId;
  final String locationId;
  final String variantId;
  final String? sku;
  final String? productName;
  final String? variantTitle;
  final int quantityDelta;
  final int expectedCurrentQty;
  final String reason;
  final String? adjustmentType;
  final String? referenceType;
  final String? referenceId;
  final String? notes;
  final DateTime dispatchedAt;
  final String status; // 'in_flight', 'outcome_uncertain', 'confirmed_posted', 'confirmed_previously_posted', 'definitely_rejected'
  final DateTime? resolvedAt;
  final String? errorDetails;
  final String operationCategory; // 'adjustment' | 'damaged_stock'

  const PendingStockOperation({
    required this.operationId,
    required this.businessId,
    required this.userId,
    required this.locationId,
    required this.variantId,
    this.sku,
    this.productName,
    this.variantTitle,
    required this.quantityDelta,
    required this.expectedCurrentQty,
    required this.reason,
    this.adjustmentType,
    this.referenceType,
    this.referenceId,
    this.notes,
    required this.dispatchedAt,
    required this.status,
    this.resolvedAt,
    this.errorDetails,
    this.operationCategory = 'adjustment',
  });

  bool get isUnresolved =>
      status == 'in_flight' || status == 'outcome_uncertain';

  bool matchesExactIntent({
    required String locationId,
    required String variantId,
    required int delta,
    required String reason,
    String? referenceType,
    String? referenceId,
    String? notes,
    String? adjustmentType,
    String operationCategory = 'adjustment',
  }) {
    if (this.operationCategory != operationCategory) {
      return false;
    }

    if (this.locationId != locationId ||
        this.variantId != variantId ||
        quantityDelta != delta ||
        this.reason.trim().toLowerCase() != reason.trim().toLowerCase()) {
      return false;
    }

    if (referenceType != null) {
      final normRefType1 = (this.referenceType ?? 'damaged_stock').trim().toLowerCase();
      final normRefType2 = referenceType.trim().toLowerCase();
      if (normRefType1 != normRefType2) {
        return false;
      }
    }

    final normRef1 = (this.referenceId ?? '').trim().toLowerCase();
    final normRef2 = (referenceId ?? '').trim().toLowerCase();
    if (normRef1 != normRef2) {
      return false;
    }

    final normNotes1 = (this.notes ?? '').trim().toLowerCase();
    final normNotes2 = (notes ?? '').trim().toLowerCase();
    if (normNotes1 != normNotes2) {
      return false;
    }

    if (adjustmentType != null && this.adjustmentType != null) {
      if (this.adjustmentType!.trim().toLowerCase() !=
          adjustmentType.trim().toLowerCase()) {
        return false;
      }
    }

    return true;
  }

  PendingStockOperation copyWith({
    String? status,
    DateTime? resolvedAt,
    String? errorDetails,
    String? operationCategory,
    String? referenceType,
  }) {
    return PendingStockOperation(
      operationId: operationId,
      businessId: businessId,
      userId: userId,
      locationId: locationId,
      variantId: variantId,
      sku: sku,
      productName: productName,
      variantTitle: variantTitle,
      quantityDelta: quantityDelta,
      expectedCurrentQty: expectedCurrentQty,
      reason: reason,
      adjustmentType: adjustmentType,
      referenceType: referenceType ?? this.referenceType,
      referenceId: referenceId,
      notes: notes,
      dispatchedAt: dispatchedAt,
      status: status ?? this.status,
      resolvedAt: resolvedAt ?? this.resolvedAt,
      errorDetails: errorDetails ?? this.errorDetails,
      operationCategory: operationCategory ?? this.operationCategory,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'operationId': operationId,
      'businessId': businessId,
      'userId': userId,
      'locationId': locationId,
      'variantId': variantId,
      'sku': sku,
      'productName': productName,
      'variantTitle': variantTitle,
      'quantityDelta': quantityDelta,
      'expectedCurrentQty': expectedCurrentQty,
      'reason': reason,
      'adjustmentType': adjustmentType,
      if (referenceType != null) 'referenceType': referenceType,
      'referenceId': referenceId,
      'notes': notes,
      'dispatchedAt': dispatchedAt.toIso8601String(),
      'status': status,
      if (resolvedAt != null) 'resolvedAt': resolvedAt!.toIso8601String(),
      if (errorDetails != null) 'errorDetails': errorDetails,
      'operationCategory': operationCategory,
    };
  }

  factory PendingStockOperation.fromJson(Map<String, dynamic> json) {
    return PendingStockOperation(
      operationId: json['operationId'] as String,
      businessId: json['businessId'] as String,
      userId: json['userId'] as String? ?? 'unknown',
      locationId: json['locationId'] as String,
      variantId: json['variantId'] as String,
      sku: json['sku'] as String?,
      productName: json['productName'] as String?,
      variantTitle: json['variantTitle'] as String?,
      quantityDelta: json['quantityDelta'] as int,
      expectedCurrentQty: json['expectedCurrentQty'] as int? ?? 0,
      reason: json['reason'] as String,
      adjustmentType: json['adjustmentType'] as String?,
      referenceType: json['referenceType'] as String?,
      referenceId: json['referenceId'] as String?,
      notes: json['notes'] as String?,
      dispatchedAt: DateTime.tryParse(json['dispatchedAt'] as String? ?? '') ??
          DateTime.now(),
      status: json['status'] as String? ?? 'outcome_uncertain',
      resolvedAt: json['resolvedAt'] != null
          ? DateTime.tryParse(json['resolvedAt'] as String)
          : null,
      errorDetails: json['errorDetails'] as String?,
      operationCategory:
          json['operationCategory'] as String? ?? 'adjustment',
    );
  }
}

/// Durable, restart-resilient store for stock adjustment operations.
/// Follows ThreadStock local storage architecture (%APPDATA%\ThreadStock on Windows,
/// config/ fallback, and custom testing paths).
class PendingStockOperationStore {
  PendingStockOperationStore._();
  static final PendingStockOperationStore instance =
      PendingStockOperationStore._();

  static String generateOperationId() {
    final random = Random();
    String hex(int len) =>
        List.generate(len, (_) => random.nextInt(16).toRadixString(16)).join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
  }

  @visibleForTesting
  static String? customStorageFilePathForTesting;

  static final Map<String, PendingStockOperation> _cache = {};
  static bool _loaded = false;
  static bool _hasCorruption = false;
  static bool _hasFatalStorageCorruption = false;
  static bool _recoveredFromBackup = false;
  static String? _recoveryNotice;

  bool get hasStorageCorruption => _hasCorruption;
  bool get hasFatalStorageCorruption => _hasFatalStorageCorruption;
  bool get wasRecoveredFromBackup => _recoveredFromBackup;
  String? get storageRecoveryNotice => _recoveryNotice;

  static File? _resolveStorageFile() {
    try {
      if (customStorageFilePathForTesting != null) {
        final customFile = File(customStorageFilePathForTesting!);
        if (!customFile.parent.existsSync()) {
          customFile.parent.createSync(recursive: true);
        }
        return customFile;
      }

      if (Platform.isWindows) {
        final appData = Platform.environment['APPDATA'];
        if (appData != null && appData.trim().isNotEmpty) {
          final threadStockDir = Directory('$appData\\ThreadStock');
          if (!threadStockDir.existsSync()) {
            threadStockDir.createSync(recursive: true);
          }
          return File('$appData\\ThreadStock\\pending_stock_operations.json');
        }
      }

      final configDir = Directory('config');
      if (!configDir.existsSync()) {
        configDir.createSync(recursive: true);
      }
      return File('config/pending_stock_operations.json');
    } catch (_) {
      return null;
    }
  }

  void _loadFromDisk() {
    _cache.clear();
    _hasCorruption = false;
    _hasFatalStorageCorruption = false;
    _recoveredFromBackup = false;
    _recoveryNotice = null;

    try {
      final file = _resolveStorageFile();
      if (file == null) {
        _loaded = true;
        return;
      }

      final tmpFile = File('${file.path}.tmp');
      final bakFile = File('${file.path}.bak');

      // Case C check: If tmpFile exists from an interrupted atomic write, inspect it first
      Map<String, dynamic>? tmpJsonMap;
      if (tmpFile.existsSync()) {
        try {
          final tmpContent = tmpFile.readAsStringSync();
          if (tmpContent.trim().isNotEmpty) {
            tmpJsonMap =
                JsonResponseHelper.decodeOptionalJsonResponse<Map<String, dynamic>>(
              tmpContent,
              source: 'PendingStockOperationStore.loadTmpPreflight',
            );
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('PendingStockOperationStore', 'Handled exception in _loadFromDisk', error, stackTrace);
        }
      }

      String? content;
      bool primaryHadReadError = false;
      if (file.existsSync()) {
        try {
          content = file.readAsStringSync();
        } catch (e) {
          primaryHadReadError = true;
          AppLogger.warn('PendingStockOperationStore', 'Error reading primary file: $e');
        }
      }

      Map<String, dynamic>? jsonMap;
      if (content != null && content.trim().isNotEmpty) {
        try {
          jsonMap =
              JsonResponseHelper.decodeOptionalJsonResponse<Map<String, dynamic>>(
            content,
            source: 'PendingStockOperationStore.load',
          );
        } catch (e) {
          _hasCorruption = true;
          AppLogger.warn('PendingStockOperationStore', 'Primary file corrupted, attempting backup recovery: $e');
        }
      } else if (file.existsSync() && content != null && content.trim().isEmpty) {
        // File exists but is 0 bytes (interrupted write before data flush)
        _hasCorruption = true;
      }

      // If tmpFile had valid data and primary was missing, empty, or corrupted, promote tmpFile!
      if (tmpJsonMap != null && tmpJsonMap.isNotEmpty) {
        if (jsonMap == null) {
          jsonMap = tmpJsonMap;
          try {
            tmpFile.renameSync(file.path);
          } catch (error, stackTrace) {
            AppLogger.swallowed('PendingStockOperationStore', 'Handled exception in bytes', error, stackTrace);
          }
        } else {
          // Merge any operations present in tmpFile that were newer or missing in primary
          final map = jsonMap;
          tmpJsonMap.forEach((key, val) {
            if (!map.containsKey(key)) {
              map[key] = val;
            }
          });
        }
      }

      // If primary file was missing, unreadable, or corrupted, recover from .bak
      if (jsonMap == null) {
        if (bakFile.existsSync()) {
          try {
            final bakContent = bakFile.readAsStringSync();
            jsonMap =
                JsonResponseHelper.decodeOptionalJsonResponse<Map<String, dynamic>>(
              bakContent,
              source: 'PendingStockOperationStore.loadBak',
            );
            if (jsonMap != null) {
              _recoveredFromBackup = true;
              _recoveryNotice =
                  'Primary pending operations storage was corrupted. Recovered from local backup copy.';
            }
          } catch (error, stackTrace) {
            AppLogger.swallowed('PendingStockOperationStore', 'Handled exception in operation', error, stackTrace);
          }
        }
      }

      // Case F: Both primary, tmp, and backup failed
      if (jsonMap == null && (primaryHadReadError || _hasCorruption)) {
        _hasFatalStorageCorruption = true;
        _recoveryNotice =
            'CRITICAL: Durable pending operations storage and backup are corrupted or unreadable.';
        AppLogger.debug('PendingStockOperationStore', '$_recoveryNotice');
      }

      if (jsonMap != null) {
        jsonMap.forEach((key, value) {
          if (value is Map<String, dynamic>) {
            try {
              final op = PendingStockOperation.fromJson(value);
              // Any operation left in 'in_flight' on startup indicates the process
              // was terminated before completion; mark as 'outcome_uncertain'
              if (op.status == 'in_flight') {
                _cache[key] = op.copyWith(status: 'outcome_uncertain');
              } else {
                _cache[key] = op;
              }
            } catch (error, stackTrace) {
              AppLogger.swallowed('PendingStockOperationStore', 'Handled exception in operation', error, stackTrace);
            }
          }
        });
      }
    } catch (e) {
      AppLogger.warn('PendingStockOperationStore', 'Error loading from disk: $e');
    }
    _loaded = true;
  }

  void _saveToDisk() {
    final file = _resolveStorageFile();
    if (file == null) {
      throw const FileSystemException(
        'Could not resolve durable storage location for pending stock operations',
      );
    }

    final data = <String, dynamic>{};
    _cache.forEach((key, op) {
      data[key] = op.toJson();
    });
    final jsonStr = jsonEncode(data);

    // Atomic write pattern:
    // 1. Write completely to a temporary file (.tmp) and flush
    // 2. Make/preserve backup of current valid file (.bak) - NEVER overwrite .bak with corrupted file
    // 3. Atomically replace target file
    final tmpFile = File('${file.path}.tmp');
    final bakFile = File('${file.path}.bak');

    try {
      tmpFile.writeAsStringSync(jsonStr, flush: true);

      if (file.existsSync()) {
        try {
          final existingContent = file.readAsStringSync();
          // Only copy to .bak if existing file is valid JSON to prevent overwriting usable backup
          if (existingContent.trim().isNotEmpty) {
            final testDecode = jsonDecode(existingContent);
            if (testDecode is Map) {
              file.copySync(bakFile.path);
            }
          }
        } catch (_) {
          AppLogger.debug('PendingStockOperationStore', 'Preserving existing .bak; current file unparseable');
        }
        try {
          file.deleteSync();
        } catch (error, stackTrace) {
          AppLogger.swallowed('PendingStockOperationStore', 'Handled exception in operation', error, stackTrace);
        }
      }
      tmpFile.renameSync(file.path);
    } catch (e) {
      AppLogger.warn('PendingStockOperationStore', 'Critical error saving to disk: $e');
      rethrow;
    }
  }

  void _ensureLoaded() {
    if (!_loaded) {
      _loadFromDisk();
    }
  }

  /// Persists an operation BEFORE dispatch to the database.
  /// Throws if durable local disk persistence fails, ensuring fail-closed safety.
  Future<void> recordInFlight(PendingStockOperation op) async {
    _ensureLoaded();
    if (_hasFatalStorageCorruption) {
      throw const FileSystemException(
        'Durable pending operations storage is corrupted. Refusing submission to prevent untracked inventory modifications.',
      );
    }
    _cache[op.operationId] = op;
    _saveToDisk();
  }

  /// Marks an operation as uncertain after a socket drop, timeout, or lost response.
  Future<void> markUncertain(String operationId, {String? error}) async {
    _ensureLoaded();
    final existing = _cache[operationId];
    if (existing != null) {
      _cache[operationId] = existing.copyWith(
        status: 'outcome_uncertain',
        errorDetails: error,
      );
      _saveToDisk();
    }
  }

  /// Marks an operation as confirmed posted or confirmed previously posted.
  Future<void> markResolved(
    String operationId, {
    required bool isReplay,
    String? details,
  }) async {
    _ensureLoaded();
    final existing = _cache[operationId];
    if (existing != null) {
      _cache[operationId] = existing.copyWith(
        status: isReplay ? 'confirmed_previously_posted' : 'confirmed_posted',
        resolvedAt: DateTime.now(),
        errorDetails: details,
      );
      _saveToDisk();
    }
  }

  /// Marks an operation as definitely rejected (e.g. pre-commit constraint failure, PT409).
  Future<void> markRejected(String operationId, {required String error}) async {
    _ensureLoaded();
    final existing = _cache[operationId];
    if (existing != null) {
      _cache[operationId] = existing.copyWith(
        status: 'definitely_rejected',
        resolvedAt: DateTime.now(),
        errorDetails: error,
      );
      _saveToDisk();
    }
  }

  /// Retrieves an operation by its unique UUID.
  PendingStockOperation? getOperationById(String operationId) {
    _ensureLoaded();
    return _cache[operationId];
  }

  /// Retrieves all unresolved operations scoped strictly to the authenticated business and user.
  List<PendingStockOperation> getUnresolvedForVariant({
    required String businessId,
    required String userId,
    required String locationId,
    required String variantId,
  }) {
    _ensureLoaded();
    return _cache.values.where((op) {
      return op.businessId == businessId &&
          op.userId == userId &&
          op.locationId == locationId &&
          op.variantId == variantId &&
          op.isUnresolved;
    }).toList();
  }

  /// Retrieves all unresolved operations for the business and user.
  List<PendingStockOperation> getAllUnresolved({
    required String businessId,
    required String userId,
  }) {
    _ensureLoaded();
    return _cache.values.where((op) {
      return op.businessId == businessId &&
          op.userId == userId &&
          op.isUnresolved;
    }).toList();
  }

  /// Finds an existing pending operation matching the exact intended business parameters.
  PendingStockOperation? findMatchingExactIntent({
    required String businessId,
    required String userId,
    required String locationId,
    required String variantId,
    required int delta,
    required String reason,
    String? referenceId,
    String? notes,
    String? adjustmentType,
  }) {
    _ensureLoaded();
    for (final op in _cache.values) {
      if (op.businessId == businessId &&
          op.userId == userId &&
          op.isUnresolved &&
          op.matchesExactIntent(
            locationId: locationId,
            variantId: variantId,
            delta: delta,
            reason: reason,
            referenceId: referenceId,
            notes: notes,
            adjustmentType: adjustmentType,
          )) {
        return op;
      }
    }
    return null;
  }

  PendingStockOperation? findMatchingDamagedIntent({
    required String businessId,
    required String userId,
    required String locationId,
    required String variantId,
    required String action,
    required int quantity,
    required String reason,
    String? referenceType,
    String? referenceId,
    String? notes,
  }) {
    _ensureLoaded();
    for (final op in _cache.values) {
      if (op.businessId == businessId &&
          op.userId == userId &&
          op.isUnresolved &&
          op.operationCategory == 'damaged_stock' &&
          op.locationId == locationId &&
          op.variantId == variantId &&
          op.adjustmentType == action &&
          op.quantityDelta == quantity &&
          op.reason.trim().toLowerCase() == reason.trim().toLowerCase()) {
        final normRefType1 = (op.referenceType ?? 'damaged_stock').trim().toLowerCase();
        final normRefType2 = (referenceType ?? 'damaged_stock').trim().toLowerCase();
        if (normRefType1 != normRefType2) continue;

        final normRef1 = (op.referenceId ?? '').trim().toLowerCase();
        final normRef2 = (referenceId ?? '').trim().toLowerCase();
        if (normRef1 != normRef2) continue;

        final normNotes1 = (op.notes ?? '').trim().toLowerCase();
        final normNotes2 = (notes ?? '').trim().toLowerCase();
        if (normNotes1 != normNotes2) continue;

        return op;
      }
    }
    return null;
  }

  List<PendingStockOperation> getUnresolvedForDamagedStock(
    String businessId, {
    String? locationId,
    String? variantId,
  }) {
    _ensureLoaded();
    return _cache.values.where((op) {
      if (op.businessId != businessId || !op.isUnresolved) return false;
      if (op.operationCategory != 'damaged_stock') return false;
      if (locationId != null && op.locationId != locationId) return false;
      if (variantId != null && op.variantId != variantId) return false;
      return true;
    }).toList();
  }

  PendingStockOperation? getPendingOperation(String operationId) =>
      getOperationById(operationId);

  void clear() {
    clearForTesting();
  }

  /// Simulates a Windows process restart by re-reading the storage file from disk.
  @visibleForTesting
  void simulateProcessRestart() {
    _loaded = false;
    _cache.clear();
    _loadFromDisk();
  }

  static void clearForTesting() {
    _cache.clear();
    _loaded = false;
    try {
      final file = _resolveStorageFile();
      if (file != null) {
        if (file.existsSync()) {
          file.deleteSync();
        }
        final tmpFile = File('${file.path}.tmp');
        if (tmpFile.existsSync()) {
          tmpFile.deleteSync();
        }
        final bakFile = File('${file.path}.bak');
        if (bakFile.existsSync()) {
          bakFile.deleteSync();
        }
      }
    } catch (error, stackTrace) {
      AppLogger.swallowed('PendingStockOperationStore', 'Handled exception in clearForTesting', error, stackTrace);
    }
  }
}

class PendingOperationStatus {
  static const inFlight = 'in_flight';
  static const outcomeUncertain = 'outcome_uncertain';
  static const confirmedPosted = 'confirmed_posted';
  static const confirmedPreviouslyPosted = 'confirmed_previously_posted';
  static const definitelyRejected = 'definitely_rejected';
}
