import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import '../../../../core/services/json_response_helper.dart';
import 'package:threadstock/core/logging/app_logger.dart';

/// Represents a persistent purchase order receipt operation.
/// Protects against duplicate goods receiving, lost network responses,
/// process termination, and uncertain state after application restart.
class PendingPurchaseOrderReceiptOperation {
  final String operationId; // RFC 4122 v4 UUID used as idempotency key
  final String businessId;
  final String? userId;
  final String purchaseOrderId;
  final String destinationLocationId;
  final List<Map<String, dynamic>> items; // [{lineId: uuid, quantity: int}]
  final DateTime dispatchedAt;
  final String status; // 'in_flight', 'outcome_uncertain', 'confirmed_posted', 'definitely_rejected'
  final DateTime? resolvedAt;
  final String? errorDetails;

  const PendingPurchaseOrderReceiptOperation({
    required this.operationId,
    required this.businessId,
    this.userId,
    required this.purchaseOrderId,
    required this.destinationLocationId,
    required this.items,
    required this.dispatchedAt,
    required this.status,
    this.resolvedAt,
    this.errorDetails,
  });

  bool get isUnresolved =>
      status == 'in_flight' || status == 'outcome_uncertain';

  bool get isConfirmed => status == 'confirmed_posted';

  bool get isDefinitelyRejected => status == 'definitely_rejected';

  int get totalUnits => items.fold<int>(
        0,
        (sum, item) => sum + ((item['quantity'] as num?)?.toInt() ?? 0),
      );

  bool matchesExactIntent({
    required String poId,
    required String businessId,
    required List<Map<String, dynamic>> candidateItems,
    String? userId,
  }) {
    if (purchaseOrderId != poId || this.businessId != businessId) {
      return false;
    }

    if (userId != null &&
        userId.isNotEmpty &&
        this.userId != null &&
        this.userId!.isNotEmpty &&
        this.userId != userId) {
      return false;
    }

    if (items.length != candidateItems.length) {
      return false;
    }

    for (final candidate in candidateItems) {
      final candLineId = candidate['lineId']?.toString();
      final candQty = (candidate['quantity'] as num?)?.toInt() ?? 0;

      final match = items.firstWhere(
        (it) => it['lineId']?.toString() == candLineId,
        orElse: () => const {},
      );

      if (match.isEmpty) return false;
      final matchQty = (match['quantity'] as num?)?.toInt() ?? 0;
      if (matchQty != candQty) return false;
    }

    return true;
  }

  PendingPurchaseOrderReceiptOperation copyWith({
    String? status,
    DateTime? resolvedAt,
    String? errorDetails,
    String? userId,
  }) {
    return PendingPurchaseOrderReceiptOperation(
      operationId: operationId,
      businessId: businessId,
      userId: userId ?? this.userId,
      purchaseOrderId: purchaseOrderId,
      destinationLocationId: destinationLocationId,
      items: items,
      dispatchedAt: dispatchedAt,
      status: status ?? this.status,
      resolvedAt: resolvedAt ?? this.resolvedAt,
      errorDetails: errorDetails ?? this.errorDetails,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'operationId': operationId,
      'businessId': businessId,
      'userId': userId,
      'purchaseOrderId': purchaseOrderId,
      'destinationLocationId': destinationLocationId,
      'items': items,
      'dispatchedAt': dispatchedAt.toIso8601String(),
      'status': status,
      'resolvedAt': resolvedAt?.toIso8601String(),
      'errorDetails': errorDetails,
    };
  }

  factory PendingPurchaseOrderReceiptOperation.fromJson(
      Map<String, dynamic> json) {
    return PendingPurchaseOrderReceiptOperation(
      operationId: json['operationId'] as String,
      businessId: json['businessId'] as String,
      userId: json['userId'] as String?,
      purchaseOrderId: json['purchaseOrderId'] as String,
      destinationLocationId: json['destinationLocationId'] as String,
      items: (json['items'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      dispatchedAt: DateTime.parse(json['dispatchedAt'] as String),
      status: json['status'] as String,
      resolvedAt: json['resolvedAt'] != null
          ? DateTime.parse(json['resolvedAt'] as String)
          : null,
      errorDetails: json['errorDetails'] as String?,
    );
  }
}

/// Durable, restart-resilient store for purchase order receipts.
/// Follows ThreadStock local storage architecture (%APPDATA%\ThreadStock on Windows,
/// config/ fallback, and custom testing paths) with atomic temporary file writes,
/// backup recovery, corruption guards, and user/business isolation.
class PendingPurchaseOrderReceiptStore {
  PendingPurchaseOrderReceiptStore._();
  static final PendingPurchaseOrderReceiptStore instance =
      PendingPurchaseOrderReceiptStore._();

  static String generateOperationId() {
    final random = Random();
    String hex(int len) =>
        List.generate(len, (_) => random.nextInt(16).toRadixString(16)).join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
  }

  @visibleForTesting
  static String? customStorageFilePathForTesting;

  static final Map<String, PendingPurchaseOrderReceiptOperation> _cache = {};
  static bool _loaded = false;
  static bool _hasCorruption = false;
  static bool _hasFatalStorageCorruption = false;
  static bool _recoveredFromBackup = false;
  static String? _recoveryNotice;

  bool get hasStorageCorruption {
    _ensureLoaded();
    return _hasCorruption;
  }

  bool get hasFatalStorageCorruption {
    _ensureLoaded();
    return _hasFatalStorageCorruption;
  }

  bool get wasRecoveredFromBackup {
    _ensureLoaded();
    return _recoveredFromBackup;
  }

  String? get storageRecoveryNotice {
    _ensureLoaded();
    return _recoveryNotice;
  }

  @visibleForTesting
  static void clearForTesting() {
    _cache.clear();
    _loaded = false;
    _hasCorruption = false;
    _hasFatalStorageCorruption = false;
    _recoveredFromBackup = false;
    _recoveryNotice = null;
    try {
      final file = _resolveStorageFile();
      if (file != null) {
        if (file.existsSync()) file.deleteSync();
        final tmpFile = File('${file.path}.tmp');
        if (tmpFile.existsSync()) tmpFile.deleteSync();
        final bakFile = File('${file.path}.bak');
        if (bakFile.existsSync()) bakFile.deleteSync();
      }
    } catch (error, stackTrace) {
      AppLogger.swallowed('PendingPurchaseOrderReceiptStore', 'Handled exception in clearForTesting', error, stackTrace);
    }
    _loaded = false;
  }

  @visibleForTesting
  static void resetInMemoryCacheForTesting() {
    _cache.clear();
    _loaded = false;
    _hasCorruption = false;
    _hasFatalStorageCorruption = false;
    _recoveredFromBackup = false;
    _recoveryNotice = null;
  }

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
          final dir = Directory('$appData\\ThreadStock');
          if (!dir.existsSync()) {
            dir.createSync(recursive: true);
          }
          return File('$appData\\ThreadStock\\pending_po_receipts.json');
        }
      }
      final configDir = Directory('config');
      if (!configDir.existsSync()) {
        configDir.createSync(recursive: true);
      }
      return File('config/pending_po_receipts.json');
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

      // Check temporary write file (.tmp)
      dynamic tmpDecoded;
      if (tmpFile.existsSync()) {
        try {
          final tmpContent = tmpFile.readAsStringSync();
          if (tmpContent.trim().isNotEmpty) {
            tmpDecoded = JsonResponseHelper.decodeOptionalJsonResponse<dynamic>(
              tmpContent,
              source: 'PendingPurchaseOrderReceiptStore.loadTmpPreflight',
            );
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('PendingPurchaseOrderReceiptStore', 'Handled exception in file', error, stackTrace);
        }
      }

      String? content;
      bool primaryHadReadError = false;
      if (file.existsSync()) {
        try {
          content = file.readAsStringSync();
        } catch (e) {
          primaryHadReadError = true;
          debugPrint(
              '[PendingPurchaseOrderReceiptStore] Error reading primary file: $e');
        }
      }

      dynamic decoded;
      if (content != null && content.trim().isNotEmpty) {
        try {
          decoded = JsonResponseHelper.decodeOptionalJsonResponse<dynamic>(
            content,
            source: 'PendingPurchaseOrderReceiptStore.load',
          );
        } catch (e) {
          _hasCorruption = true;
          debugPrint(
            '[PendingPurchaseOrderReceiptStore] Primary file corrupted, attempting backup recovery: $e',
          );
        }
      } else if (file.existsSync() && content != null && content.trim().isEmpty) {
        _hasCorruption = true;
      }

      // If tmp had valid data and primary was missing or corrupt, promote tmp
      if (tmpDecoded != null) {
        if (decoded == null) {
          decoded = tmpDecoded;
          try {
            tmpFile.renameSync(file.path);
          } catch (error, stackTrace) {
            AppLogger.swallowed('PendingPurchaseOrderReceiptStore', 'Handled exception in operation', error, stackTrace);
          }
        }
      }

      // If primary file was missing, unreadable, or corrupted, recover from .bak
      if (decoded == null) {
        if (bakFile.existsSync()) {
          try {
            final bakContent = bakFile.readAsStringSync();
            decoded = JsonResponseHelper.decodeOptionalJsonResponse<dynamic>(
              bakContent,
              source: 'PendingPurchaseOrderReceiptStore.loadBak',
            );
            if (decoded != null) {
              _recoveredFromBackup = true;
              _recoveryNotice =
                  'Primary pending PO receipts storage was corrupted. Recovered from local backup copy.';
            }
          } catch (error, stackTrace) {
            AppLogger.swallowed('PendingPurchaseOrderReceiptStore', 'Handled exception in operation', error, stackTrace);
          }
        }
      }

      // If all files failed
      if (decoded == null && (primaryHadReadError || _hasCorruption)) {
        _hasFatalStorageCorruption = true;
        _recoveryNotice =
            'CRITICAL: Durable pending PO receipts storage and backup are corrupted or unreadable.';
        debugPrint('[PendingPurchaseOrderReceiptStore] $_recoveryNotice');
      }

      if (decoded != null) {
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              try {
                final op = PendingPurchaseOrderReceiptOperation.fromJson(
                  Map<String, dynamic>.from(item),
                );
                // In-flight transactions on startup indicate termination before completion
                if (op.status == 'in_flight') {
                  _cache[op.operationId] =
                      op.copyWith(status: 'outcome_uncertain');
                } else {
                  _cache[op.operationId] = op;
                }
              } catch (error, stackTrace) {
                AppLogger.swallowed('PendingPurchaseOrderReceiptStore', 'Handled exception in operation', error, stackTrace);
              }
            }
          }
        } else if (decoded is Map) {
          decoded.forEach((key, val) {
            if (val is Map) {
              try {
                final op = PendingPurchaseOrderReceiptOperation.fromJson(
                  Map<String, dynamic>.from(val),
                );
                if (op.status == 'in_flight') {
                  _cache[op.operationId] =
                      op.copyWith(status: 'outcome_uncertain');
                } else {
                  _cache[op.operationId] = op;
                }
              } catch (error, stackTrace) {
                AppLogger.swallowed('PendingPurchaseOrderReceiptStore', 'Handled exception in operation', error, stackTrace);
              }
            }
          });
        }
      }
    } catch (e) {
      debugPrint('[PendingPurchaseOrderReceiptStore] Error loading from disk: $e');
    }
    _loaded = true;
  }

  void _saveToDisk() {
    final file = _resolveStorageFile();
    if (file == null) {
      throw const FileSystemException(
        'Could not resolve durable storage location for pending PO receipts',
      );
    }

    final data = <String, dynamic>{};
    _cache.forEach((key, op) {
      data[key] = op.toJson();
    });
    final jsonStr = jsonEncode(data);

    // Atomic write pattern:
    // 1. Write completely to a temporary file (.tmp) and flush
    // 2. Make/preserve backup of current valid file (.bak)
    // 3. Atomically replace target file
    final tmpFile = File('${file.path}.tmp');
    final bakFile = File('${file.path}.bak');

    try {
      tmpFile.writeAsStringSync(jsonStr, flush: true);

      if (file.existsSync()) {
        try {
          final existingContent = file.readAsStringSync();
          if (existingContent.trim().isNotEmpty) {
            final testDecode = jsonDecode(existingContent);
            if (testDecode is Map || testDecode is List) {
              file.copySync(bakFile.path);
            }
          }
        } catch (_) {
          debugPrint(
              '[PendingPurchaseOrderReceiptStore] Preserving existing .bak; current file unparseable');
        }
        try {
          file.deleteSync();
        } catch (error, stackTrace) {
          AppLogger.swallowed('PendingPurchaseOrderReceiptStore', 'Handled exception in file', error, stackTrace);
        }
      }
      tmpFile.renameSync(file.path);
    } catch (e) {
      debugPrint(
          '[PendingPurchaseOrderReceiptStore] Critical error saving to disk: $e');
      rethrow;
    }
  }

  void _ensureLoaded() {
    if (!_loaded) {
      _loadFromDisk();
    }
  }

  List<PendingPurchaseOrderReceiptOperation> getAllOperations() {
    _ensureLoaded();
    return _cache.values.toList();
  }

  List<PendingPurchaseOrderReceiptOperation> getUnresolvedOperations({
    required String businessId,
    String? userId,
  }) {
    _ensureLoaded();
    return _cache.values.where((op) {
      if (op.businessId != businessId || !op.isUnresolved) return false;
      if (userId != null &&
          userId.isNotEmpty &&
          op.userId != null &&
          op.userId!.isNotEmpty &&
          op.userId != userId) {
        return false;
      }
      return true;
    }).toList();
  }

  PendingPurchaseOrderReceiptOperation? getUnresolvedForPo({
    required String purchaseOrderId,
    required String businessId,
    String? userId,
  }) {
    _ensureLoaded();
    return _cache.values.where((op) {
      if (op.purchaseOrderId != purchaseOrderId ||
          op.businessId != businessId ||
          !op.isUnresolved) {
        return false;
      }
      if (userId != null &&
          userId.isNotEmpty &&
          op.userId != null &&
          op.userId!.isNotEmpty &&
          op.userId != userId) {
        return false;
      }
      return true;
    }).firstOrNull;
  }

  PendingPurchaseOrderReceiptOperation? findMatchingExactIntent({
    required String purchaseOrderId,
    required String businessId,
    required List<Map<String, dynamic>> items,
    String? userId,
  }) {
    _ensureLoaded();
    return _cache.values.where((op) {
      return op.isUnresolved &&
          op.matchesExactIntent(
            poId: purchaseOrderId,
            businessId: businessId,
            candidateItems: items,
            userId: userId,
          );
    }).firstOrNull;
  }

  /// Persists an operation BEFORE dispatch to PostgreSQL.
  /// Throws FileSystemException if disk write fails, ensuring fail-closed safety.
  Future<void> recordInFlight({
    required String operationId,
    required String businessId,
    String? userId,
    required String purchaseOrderId,
    required String destinationLocationId,
    required List<Map<String, dynamic>> items,
  }) async {
    _ensureLoaded();
    if (_hasFatalStorageCorruption) {
      throw const FileSystemException(
        'Durable pending PO receipt storage is corrupted. Refusing submission to prevent untracked inventory modifications.',
      );
    }
    final op = PendingPurchaseOrderReceiptOperation(
      operationId: operationId,
      businessId: businessId,
      userId: userId,
      purchaseOrderId: purchaseOrderId,
      destinationLocationId: destinationLocationId,
      items: items,
      dispatchedAt: DateTime.now().toUtc(),
      status: 'in_flight',
    );
    _cache[operationId] = op;
    _saveToDisk();
  }

  Future<void> markResolved(String operationId) async {
    _ensureLoaded();
    final existing = _cache[operationId];
    if (existing != null) {
      _cache[operationId] = existing.copyWith(
        status: 'confirmed_posted',
        resolvedAt: DateTime.now().toUtc(),
      );
      _saveToDisk();
    }
  }

  Future<void> markUncertain(String operationId, String? errorDetails) async {
    _ensureLoaded();
    final existing = _cache[operationId];
    if (existing != null) {
      _cache[operationId] = existing.copyWith(
        status: 'outcome_uncertain',
        errorDetails: errorDetails,
      );
      _saveToDisk();
    }
  }

  Future<void> markRejected(String operationId, String? errorDetails) async {
    _ensureLoaded();
    final existing = _cache[operationId];
    if (existing != null) {
      _cache[operationId] = existing.copyWith(
        status: 'definitely_rejected',
        resolvedAt: DateTime.now().toUtc(),
        errorDetails: errorDetails,
      );
      _saveToDisk();
    }
  }
}
