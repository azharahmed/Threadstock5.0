import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import '../../../../core/config/app_runtime_storage.dart';
import '../../../../core/services/json_response_helper.dart';
import 'package:threadstock/core/logging/app_logger.dart';

/// Represents a persistent checkout operation in POS.
/// Protects against duplicate sales, duplicate card/cash charges, double stock deductions,
/// lost network responses, and uncertain state across user navigation and application restarts.
class PendingSaleOperation {
  final String operationId; // RFC 4122 v4 UUID or stable idempotency key
  final String businessId;
  final String? userId;
  final String? locationId;
  final String? saleId; // Set if resuming a held sale
  final String? customerId;
  final String? customerName;
  final int subtotalMinor;
  final int discountMinor;
  final int taxMinor;
  final int totalMinor;
  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> payments;
  final DateTime dispatchedAt;
  final String
  status; // 'in_flight', 'outcome_uncertain', 'confirmed_posted', 'definitely_rejected'
  final DateTime? resolvedAt;
  final String? errorDetails;
  final String? serverSaleId;
  final String? serverSaleNumber;

  const PendingSaleOperation({
    required this.operationId,
    required this.businessId,
    this.userId,
    this.locationId,
    this.saleId,
    this.customerId,
    this.customerName,
    required this.subtotalMinor,
    required this.discountMinor,
    required this.taxMinor,
    required this.totalMinor,
    required this.items,
    required this.payments,
    required this.dispatchedAt,
    required this.status,
    this.resolvedAt,
    this.errorDetails,
    this.serverSaleId,
    this.serverSaleNumber,
  });

  bool get isUnresolved =>
      status == 'in_flight' || status == 'outcome_uncertain';

  bool get isConfirmed => status == 'confirmed_posted';

  bool get isDefinitelyRejected => status == 'definitely_rejected';

  int get totalQuantity => items.fold<int>(
    0,
    (sum, item) => sum + ((item['quantity'] as num?)?.toInt() ?? 0),
  );

  bool matchesExactIntent({
    required String businessId,
    String? locationId,
    required int candidateTotalMinor,
    required int candidateItemsCount,
  }) {
    if (this.businessId != businessId) return false;
    if (locationId != null &&
        locationId.isNotEmpty &&
        this.locationId != null &&
        this.locationId!.isNotEmpty &&
        this.locationId != locationId) {
      return false;
    }
    if (totalMinor != candidateTotalMinor) return false;
    if (items.length != candidateItemsCount) return false;
    return true;
  }

  PendingSaleOperation copyWith({
    String? status,
    DateTime? resolvedAt,
    String? errorDetails,
    String? serverSaleId,
    String? serverSaleNumber,
  }) {
    return PendingSaleOperation(
      operationId: operationId,
      businessId: businessId,
      userId: userId,
      locationId: locationId,
      saleId: saleId,
      customerId: customerId,
      customerName: customerName,
      subtotalMinor: subtotalMinor,
      discountMinor: discountMinor,
      taxMinor: taxMinor,
      totalMinor: totalMinor,
      items: items,
      payments: payments,
      dispatchedAt: dispatchedAt,
      status: status ?? this.status,
      resolvedAt: resolvedAt ?? this.resolvedAt,
      errorDetails: errorDetails ?? this.errorDetails,
      serverSaleId: serverSaleId ?? this.serverSaleId,
      serverSaleNumber: serverSaleNumber ?? this.serverSaleNumber,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'operationId': operationId,
      'businessId': businessId,
      'userId': userId,
      'locationId': locationId,
      'saleId': saleId,
      'customerId': customerId,
      'customerName': customerName,
      'subtotalMinor': subtotalMinor,
      'discountMinor': discountMinor,
      'taxMinor': taxMinor,
      'totalMinor': totalMinor,
      'items': items,
      'payments': payments,
      'dispatchedAt': dispatchedAt.toIso8601String(),
      'status': status,
      'resolvedAt': resolvedAt?.toIso8601String(),
      'errorDetails': errorDetails,
      'serverSaleId': serverSaleId,
      'serverSaleNumber': serverSaleNumber,
    };
  }

  factory PendingSaleOperation.fromJson(Map<String, dynamic> json) {
    return PendingSaleOperation(
      operationId: json['operationId'] as String,
      businessId: json['businessId'] as String,
      userId: json['userId'] as String?,
      locationId: json['locationId'] as String?,
      saleId: json['saleId'] as String?,
      customerId: json['customerId'] as String?,
      customerName: json['customerName'] as String?,
      subtotalMinor: (json['subtotalMinor'] as num?)?.toInt() ?? 0,
      discountMinor: (json['discountMinor'] as num?)?.toInt() ?? 0,
      taxMinor: (json['taxMinor'] as num?)?.toInt() ?? 0,
      totalMinor: (json['totalMinor'] as num?)?.toInt() ?? 0,
      items: (json['items'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      payments: (json['payments'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      dispatchedAt: DateTime.parse(json['dispatchedAt'] as String),
      status: json['status'] as String,
      resolvedAt: json['resolvedAt'] != null
          ? DateTime.parse(json['resolvedAt'] as String)
          : null,
      errorDetails: json['errorDetails'] as String?,
      serverSaleId: json['serverSaleId'] as String?,
      serverSaleNumber: json['serverSaleNumber'] as String?,
    );
  }
}

/// Represents a persistent customer return operation.
/// Protects against duplicate refunds, double restocks, and lost responses.
class PendingReturnOperation {
  final String operationId;
  final String businessId;
  final String? userId;
  final String saleId;
  final List<Map<String, dynamic>> items;
  final String reason;
  final DateTime dispatchedAt;
  final String
  status; // 'in_flight', 'outcome_uncertain', 'confirmed_posted', 'definitely_rejected'
  final DateTime? resolvedAt;
  final String? errorDetails;
  final String? serverReturnId;
  final String? serverReturnNumber;

  const PendingReturnOperation({
    required this.operationId,
    required this.businessId,
    this.userId,
    required this.saleId,
    required this.items,
    required this.reason,
    required this.dispatchedAt,
    required this.status,
    this.resolvedAt,
    this.errorDetails,
    this.serverReturnId,
    this.serverReturnNumber,
  });

  bool get isUnresolved =>
      status == 'in_flight' || status == 'outcome_uncertain';

  bool get isConfirmed => status == 'confirmed_posted';

  bool get isDefinitelyRejected => status == 'definitely_rejected';

  PendingReturnOperation copyWith({
    String? status,
    DateTime? resolvedAt,
    String? errorDetails,
    String? serverReturnId,
    String? serverReturnNumber,
  }) {
    return PendingReturnOperation(
      operationId: operationId,
      businessId: businessId,
      userId: userId,
      saleId: saleId,
      items: items,
      reason: reason,
      dispatchedAt: dispatchedAt,
      status: status ?? this.status,
      resolvedAt: resolvedAt ?? this.resolvedAt,
      errorDetails: errorDetails ?? this.errorDetails,
      serverReturnId: serverReturnId ?? this.serverReturnId,
      serverReturnNumber: serverReturnNumber ?? this.serverReturnNumber,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'operationId': operationId,
      'businessId': businessId,
      'userId': userId,
      'saleId': saleId,
      'items': items,
      'reason': reason,
      'dispatchedAt': dispatchedAt.toIso8601String(),
      'status': status,
      'resolvedAt': resolvedAt?.toIso8601String(),
      'errorDetails': errorDetails,
      'serverReturnId': serverReturnId,
      'serverReturnNumber': serverReturnNumber,
    };
  }

  factory PendingReturnOperation.fromJson(Map<String, dynamic> json) {
    return PendingReturnOperation(
      operationId: json['operationId'] as String,
      businessId: json['businessId'] as String,
      userId: json['userId'] as String?,
      saleId: json['saleId'] as String,
      items: (json['items'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      reason: json['reason'] as String? ?? '',
      dispatchedAt: DateTime.parse(json['dispatchedAt'] as String),
      status: json['status'] as String,
      resolvedAt: json['resolvedAt'] != null
          ? DateTime.parse(json['resolvedAt'] as String)
          : null,
      errorDetails: json['errorDetails'] as String?,
      serverReturnId: json['serverReturnId'] as String?,
      serverReturnNumber: json['serverReturnNumber'] as String?,
    );
  }
}

/// Durable, session-resilient store for POS checkout and customer returns.
/// Follows ThreadStock local storage architecture with atomic temporary file writes,
/// backup recovery, corruption guards, and tenant isolation.
class PendingSaleOperationStore {
  PendingSaleOperationStore._();
  static final PendingSaleOperationStore instance =
      PendingSaleOperationStore._();

  static String generateOperationId() {
    final random = Random();
    String hex(int len) =>
        List.generate(len, (_) => random.nextInt(16).toRadixString(16)).join();
    return 'pos_op_${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
  }

  @visibleForTesting
  static String? customStorageFilePathForTesting;

  @visibleForTesting
  static bool simulateSaveFailureForTesting = false;

  static final Map<String, PendingSaleOperation> _salesCache = {};
  static final Map<String, PendingReturnOperation> _returnsCache = {};
  static bool _loaded = false;
  static bool _hasCorruption = false;
  static bool _hasFatalStorageCorruption = false;
  static bool _recoveredFromBackup = false;
  static String? _recoveryNotice;

  bool get hasCorruption => _hasCorruption;
  bool get hasFatalStorageCorruption => _hasFatalStorageCorruption;
  bool get recoveredFromBackup => _recoveredFromBackup;
  String? get recoveryNotice => _recoveryNotice;

  @visibleForTesting
  static void clearForTesting() {
    _saveLock = null;
    _salesCache.clear();
    _returnsCache.clear();
    _loaded = false;
    _hasCorruption = false;
    _hasFatalStorageCorruption = false;
    _recoveredFromBackup = false;
    _recoveryNotice = null;
    simulateSaveFailureForTesting = false;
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
      AppLogger.swallowed(
        'PendingSaleOperationStore',
        'Handled exception in clearForTesting',
        error,
        stackTrace,
      );
    }
    _loaded = false;
    _saveLock = null;
  }

  @visibleForTesting
  static void resetInMemoryCacheForTesting() {
    _salesCache.clear();
    _returnsCache.clear();
    _loaded = false;
    _hasCorruption = false;
    _hasFatalStorageCorruption = false;
    _recoveredFromBackup = false;
    _recoveryNotice = null;
    _saveLock = null;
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
          return File('$appData\\ThreadStock\\pending_sale_operations.json');
        }
      }
      return AppRuntimeStorage.resolveFile('pending_sale_operations.json');
    } catch (_) {
      return null;
    }
  }

  void _ensureLoaded() {
    if (_loaded) return;
    _loadFromDisk();
    _loaded = true;
  }

  void _loadFromDisk() {
    _salesCache.clear();
    _returnsCache.clear();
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
              source: 'PendingSaleOperationStore.loadTmpPreflight',
            );
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed(
            'PendingSaleOperationStore',
            'Handled exception in loadTmpPreflight',
            error,
            stackTrace,
          );
        }
      }

      String? content;
      bool primaryHadReadError = false;
      if (file.existsSync()) {
        try {
          content = file.readAsStringSync();
        } catch (e) {
          primaryHadReadError = true;
          AppLogger.warn(
            'PendingSaleOperationStore',
            'Error reading primary file: $e',
          );
        }
      }

      dynamic decoded;
      if (content != null && content.trim().isNotEmpty) {
        try {
          decoded = JsonResponseHelper.decodeOptionalJsonResponse<dynamic>(
            content,
            source: 'PendingSaleOperationStore.load',
          );
        } catch (e) {
          _hasCorruption = true;
          AppLogger.warn(
            'PendingSaleOperationStore',
            'Primary file corrupted, attempting backup recovery: $e',
          );
        }
      } else if (file.existsSync() &&
          content != null &&
          content.trim().isEmpty) {
        _hasCorruption = true;
      }

      // If tmp had valid data and primary was missing or corrupt, promote tmp
      if (tmpDecoded != null) {
        if (decoded == null) {
          decoded = tmpDecoded;
          try {
            tmpFile.renameSync(file.path);
          } catch (error, stackTrace) {
            AppLogger.swallowed(
              'PendingSaleOperationStore',
              'Handled exception promoting tmp file',
              error,
              stackTrace,
            );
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
              source: 'PendingSaleOperationStore.loadBak',
            );
            if (decoded != null) {
              _recoveredFromBackup = true;
              _recoveryNotice =
                  'Primary pending sale operations storage was corrupted. Recovered from local backup copy.';
            }
          } catch (error, stackTrace) {
            AppLogger.swallowed(
              'PendingSaleOperationStore',
              'Handled exception loading backup file',
              error,
              stackTrace,
            );
          }
        }
      }

      // If all files failed
      if (decoded == null && (primaryHadReadError || _hasCorruption)) {
        _hasFatalStorageCorruption = true;
        _recoveryNotice =
            'CRITICAL: Durable pending sale operations storage and backup are corrupted or unreadable.';
        AppLogger.debug('PendingSaleOperationStore', '$_recoveryNotice');
      }

      if (decoded != null && decoded is Map) {
        final sales = decoded['sales'] as List? ?? [];
        for (final it in sales) {
          if (it is Map) {
            try {
              var op = PendingSaleOperation.fromJson(
                Map<String, dynamic>.from(it),
              );
              // In-flight transactions on startup indicate termination before completion
              if (op.status == 'in_flight') {
                op = op.copyWith(status: 'outcome_uncertain');
              }
              _salesCache[op.operationId] = op;
            } catch (error, stackTrace) {
              AppLogger.swallowed(
                'PendingSaleOperationStore',
                'Handled exception decoding sale operation',
                error,
                stackTrace,
              );
            }
          }
        }
        final returns = decoded['returns'] as List? ?? [];
        for (final it in returns) {
          if (it is Map) {
            try {
              var op = PendingReturnOperation.fromJson(
                Map<String, dynamic>.from(it),
              );
              if (op.status == 'in_flight') {
                op = op.copyWith(status: 'outcome_uncertain');
              }
              _returnsCache[op.operationId] = op;
            } catch (error, stackTrace) {
              AppLogger.swallowed(
                'PendingSaleOperationStore',
                'Handled exception decoding return operation',
                error,
                stackTrace,
              );
            }
          }
        }
      }
    } catch (e) {
      AppLogger.warn(
        'PendingSaleOperationStore',
        'Error loading from disk: $e',
      );
    }
    _loaded = true;
  }

  static Future<void>? _saveLock;

  Future<void> _saveToDisk() async {
    if (simulateSaveFailureForTesting) {
      throw const FileSystemException(
        'Simulated durable disk storage write failure for testing',
      );
    }

    if (_hasFatalStorageCorruption) {
      throw const FileSystemException(
        'Refusing to overwrite corrupted storage; durable recovery failed closed.',
      );
    }

    final prev = _saveLock;
    final completer = Completer<void>();
    _saveLock = completer.future;

    try {
      if (prev != null) {
        try {
          await prev;
        } catch (error, stackTrace) {
          AppLogger.swallowed(
            'PendingSaleOperationStore',
            'Handled exception waiting for prior save lock',
            error,
            stackTrace,
          );
        }
      }
      await _executeSaveToDisk();
      completer.complete();
    } catch (e, st) {
      completer.completeError(e, st);
      rethrow;
    } finally {
      if (identical(_saveLock, completer.future)) {
        _saveLock = null;
      }
    }
  }

  Future<void> _executeSaveToDisk() async {
    if (simulateSaveFailureForTesting) {
      throw const FileSystemException(
        'Simulated durable disk storage write failure for testing',
      );
    }

    if (_hasFatalStorageCorruption) {
      throw const FileSystemException(
        'Refusing to overwrite corrupted storage; durable recovery failed closed.',
      );
    }

    final file = _resolveStorageFile();
    if (file == null) {
      throw const FileSystemException(
        'Could not resolve durable storage location for pending sale operations',
      );
    }

    final data = {
      'sales': _salesCache.values.map((s) => s.toJson()).toList(),
      'returns': _returnsCache.values.map((r) => r.toJson()).toList(),
    };
    final jsonString = jsonEncode(data);

    final tmpFile = File('${file.path}.tmp');
    final bakFile = File('${file.path}.bak');

    try {
      tmpFile.writeAsStringSync(jsonString, flush: true);

      // Preserve existing valid file as .bak
      if (file.existsSync()) {
        try {
          final existingContent = file.readAsStringSync();
          if (existingContent.trim().isNotEmpty) {
            final testDecode = jsonDecode(existingContent);
            if (testDecode is Map) {
              file.copySync(bakFile.path);
            }
          }
        } catch (_) {
          AppLogger.debug(
            'PendingSaleOperationStore',
            'Preserving existing .bak; current file unparseable',
          );
        }
        try {
          file.deleteSync();
        } catch (error, stackTrace) {
          AppLogger.swallowed(
            'PendingSaleOperationStore',
            'Handled exception deleting superseded primary file',
            error,
            stackTrace,
          );
        }
      }

      tmpFile.renameSync(file.path);
    } catch (e) {
      AppLogger.warn(
        'PendingSaleOperationStore',
        'Critical error saving to disk: $e',
      );
      rethrow;
    }
  }

  // --- SALES MUTATIONS ---

  Future<void> recordSaleInFlight({
    required String operationId,
    required String businessId,
    String? userId,
    String? locationId,
    String? saleId,
    String? customerId,
    String? customerName,
    required int subtotalMinor,
    required int discountMinor,
    required int taxMinor,
    required int totalMinor,
    required List<Map<String, dynamic>> items,
    required List<Map<String, dynamic>> payments,
  }) async {
    _ensureLoaded();
    final op = PendingSaleOperation(
      operationId: operationId,
      businessId: businessId,
      userId: userId,
      locationId: locationId,
      saleId: saleId,
      customerId: customerId,
      customerName: customerName,
      subtotalMinor: subtotalMinor,
      discountMinor: discountMinor,
      taxMinor: taxMinor,
      totalMinor: totalMinor,
      items: items,
      payments: payments,
      dispatchedAt: DateTime.now(),
      status: 'in_flight',
    );
    _salesCache[operationId] = op;
    await _saveToDisk();
  }

  Future<void> markSaleResolved(
    String operationId, {
    String? serverSaleId,
    String? serverSaleNumber,
  }) async {
    _ensureLoaded();
    final existing = _salesCache[operationId];
    if (existing != null) {
      _salesCache[operationId] = existing.copyWith(
        status: 'confirmed_posted',
        resolvedAt: DateTime.now(),
        serverSaleId: serverSaleId,
        serverSaleNumber: serverSaleNumber,
      );
      await _saveToDisk();
    }
  }

  Future<void> markSaleUncertain(String operationId, String error) async {
    _ensureLoaded();
    final existing = _salesCache[operationId];
    if (existing != null) {
      _salesCache[operationId] = existing.copyWith(
        status: 'outcome_uncertain',
        errorDetails: error,
      );
      await _saveToDisk();
    }
  }

  Future<void> markSaleRejected(String operationId, String error) async {
    _ensureLoaded();
    final existing = _salesCache[operationId];
    if (existing != null) {
      _salesCache[operationId] = existing.copyWith(
        status: 'definitely_rejected',
        resolvedAt: DateTime.now(),
        errorDetails: error,
      );
      await _saveToDisk();
    }
  }

  PendingSaleOperation? getUnresolvedSale({
    required String businessId,
    String? locationId,
  }) {
    _ensureLoaded();
    for (final op in _salesCache.values) {
      if (op.businessId == businessId && op.isUnresolved) {
        if (locationId == null ||
            locationId.isEmpty ||
            op.locationId == null ||
            op.locationId == locationId) {
          return op;
        }
      }
    }
    return null;
  }

  PendingSaleOperation? getSaleOperation(String operationId) {
    _ensureLoaded();
    return _salesCache[operationId];
  }

  // --- RETURNS MUTATIONS ---

  Future<void> recordReturnInFlight({
    required String operationId,
    required String businessId,
    String? userId,
    required String saleId,
    required List<Map<String, dynamic>> items,
    required String reason,
  }) async {
    _ensureLoaded();
    final op = PendingReturnOperation(
      operationId: operationId,
      businessId: businessId,
      userId: userId,
      saleId: saleId,
      items: items,
      reason: reason,
      dispatchedAt: DateTime.now(),
      status: 'in_flight',
    );
    _returnsCache[operationId] = op;
    await _saveToDisk();
  }

  Future<void> markReturnResolved(
    String operationId, {
    String? serverReturnId,
    String? serverReturnNumber,
  }) async {
    _ensureLoaded();
    final existing = _returnsCache[operationId];
    if (existing != null) {
      _returnsCache[operationId] = existing.copyWith(
        status: 'confirmed_posted',
        resolvedAt: DateTime.now(),
        serverReturnId: serverReturnId,
        serverReturnNumber: serverReturnNumber,
      );
      await _saveToDisk();
    }
  }

  Future<void> markReturnUncertain(String operationId, String error) async {
    _ensureLoaded();
    final existing = _returnsCache[operationId];
    if (existing != null) {
      _returnsCache[operationId] = existing.copyWith(
        status: 'outcome_uncertain',
        errorDetails: error,
      );
      await _saveToDisk();
    }
  }

  Future<void> markReturnRejected(String operationId, String error) async {
    _ensureLoaded();
    final existing = _returnsCache[operationId];
    if (existing != null) {
      _returnsCache[operationId] = existing.copyWith(
        status: 'definitely_rejected',
        resolvedAt: DateTime.now(),
        errorDetails: error,
      );
      await _saveToDisk();
    }
  }

  List<PendingSaleOperation> getAllSaleOperations() {
    _ensureLoaded();
    return _salesCache.values.toList();
  }

  List<PendingReturnOperation> getAllReturnOperations() {
    _ensureLoaded();
    return _returnsCache.values.toList();
  }

  List<PendingSaleOperation> getUnresolvedSales({
    required String businessId,
    String? userId,
    String? locationId,
  }) {
    _ensureLoaded();
    return _salesCache.values.where((op) {
      if (op.businessId != businessId || !op.isUnresolved) return false;
      if (userId != null &&
          userId.isNotEmpty &&
          op.userId != null &&
          op.userId!.isNotEmpty &&
          op.userId != userId) {
        return false;
      }
      if (locationId != null &&
          locationId.isNotEmpty &&
          op.locationId != null &&
          op.locationId!.isNotEmpty &&
          op.locationId != locationId) {
        return false;
      }
      return true;
    }).toList();
  }

  List<PendingReturnOperation> getUnresolvedReturns({
    required String businessId,
    String? userId,
    String? saleId,
  }) {
    _ensureLoaded();
    return _returnsCache.values.where((op) {
      if (op.businessId != businessId || !op.isUnresolved) return false;
      if (userId != null &&
          userId.isNotEmpty &&
          op.userId != null &&
          op.userId!.isNotEmpty &&
          op.userId != userId) {
        return false;
      }
      if (saleId != null && saleId.isNotEmpty && op.saleId != saleId) {
        return false;
      }
      return true;
    }).toList();
  }

  PendingReturnOperation? getUnresolvedReturn({
    required String businessId,
    required String saleId,
  }) {
    _ensureLoaded();
    for (final op in _returnsCache.values) {
      if (op.businessId == businessId &&
          op.saleId == saleId &&
          op.isUnresolved) {
        return op;
      }
    }
    return null;
  }

  PendingReturnOperation? getReturnOperation(String operationId) {
    _ensureLoaded();
    return _returnsCache[operationId];
  }
}
