import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/services/json_response_helper.dart';
import 'package:threadstock/core/logging/app_logger.dart';

/// Represents a durable pending stock transfer operation.
/// Protects against duplicate dispatches, double-crediting of receipts,
/// process termination, lost network responses, and uncertain state after application restart.
class PendingTransferOperation {
  final String operationId; // RFC 4122 v4 UUID used as local journal identity
  final String businessId;
  final String userId; // Authenticated actor identity is strictly required
  final String transferId;
  final String operationType; // 'create', 'create_and_ship', 'ship', 'receive', 'receive_all', 'cancel', 'resolve_discrepancy', 'recovery'
  final String? sourceLocationId;
  final String? destinationLocationId;
  final String? lineId;
  final String? recoveryRequestId; // Mandatory for audited recovery
  final Map<String, dynamic> payload; // Exact intended payload (lines, notes, etc.)
  final Map<String, dynamic>? baseline; // Authoritative baseline prior to dispatch
  final DateTime dispatchedAt;
  final String status; // 'in_flight', 'outcome_uncertain', 'confirmed_posted', 'definitely_rejected'
  final DateTime? resolvedAt;
  final String? errorDetails;
  final int attemptCount;
  final DateTime? lastAttemptAt;

  const PendingTransferOperation({
    required this.operationId,
    required this.businessId,
    required this.userId,
    required this.transferId,
    required this.operationType,
    this.sourceLocationId,
    this.destinationLocationId,
    this.lineId,
    this.recoveryRequestId,
    this.payload = const {},
    this.baseline,
    required this.dispatchedAt,
    required this.status,
    this.resolvedAt,
    this.errorDetails,
    this.attemptCount = 1,
    this.lastAttemptAt,
  });

  bool get isUnresolved =>
      status == 'in_flight' || status == 'outcome_uncertain';

  bool get isConfirmed => status == 'confirmed_posted';

  bool get isDefinitelyRejected => status == 'definitely_rejected';

  PendingTransferOperation copyWith({
    String? status,
    DateTime? resolvedAt,
    String? errorDetails,
    String? userId,
    int? attemptCount,
    DateTime? lastAttemptAt,
  }) {
    return PendingTransferOperation(
      operationId: operationId,
      businessId: businessId,
      userId: userId ?? this.userId,
      transferId: transferId,
      operationType: operationType,
      sourceLocationId: sourceLocationId,
      destinationLocationId: destinationLocationId,
      lineId: lineId,
      recoveryRequestId: recoveryRequestId,
      payload: payload,
      baseline: baseline,
      dispatchedAt: dispatchedAt,
      status: status ?? this.status,
      resolvedAt: resolvedAt ?? this.resolvedAt,
      errorDetails: errorDetails ?? this.errorDetails,
      attemptCount: attemptCount ?? this.attemptCount,
      lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'operationId': operationId,
      'businessId': businessId,
      'userId': userId,
      'transferId': transferId,
      'operationType': operationType,
      'sourceLocationId': sourceLocationId,
      'destinationLocationId': destinationLocationId,
      'lineId': lineId,
      'recoveryRequestId': recoveryRequestId,
      'payload': payload,
      'baseline': baseline,
      'dispatchedAt': dispatchedAt.toIso8601String(),
      'status': status,
      'resolvedAt': resolvedAt?.toIso8601String(),
      'errorDetails': errorDetails,
      'attemptCount': attemptCount,
      'lastAttemptAt': lastAttemptAt?.toIso8601String(),
    };
  }

  factory PendingTransferOperation.fromJson(Map<String, dynamic> json) {
    final uid = json['userId']?.toString();
    if (uid == null || uid.trim().isEmpty) {
      throw const FormatException('Missing or empty userId in PendingTransferOperation');
    }
    final opId = json['operationId']?.toString();
    if (opId == null || opId.trim().isEmpty) {
      throw const FormatException('Missing or empty operationId in PendingTransferOperation');
    }
    final bizId = json['businessId']?.toString();
    if (bizId == null || bizId.trim().isEmpty) {
      throw const FormatException('Missing or empty businessId in PendingTransferOperation');
    }
    final opType = json['operationType']?.toString();
    if (opType == null || opType.trim().isEmpty) {
      throw const FormatException('Missing or empty operationType in PendingTransferOperation');
    }
    final tId = json['transferId']?.toString() ?? '';
    if (opType != 'create' && tId.trim().isEmpty) {
      throw const FormatException('Missing or empty transferId in PendingTransferOperation');
    }
    final dispAtStr = json['dispatchedAt']?.toString();
    if (dispAtStr == null || dispAtStr.trim().isEmpty) {
      throw const FormatException('Missing or empty dispatchedAt in PendingTransferOperation');
    }
    final st = json['status']?.toString();
    if (st == null || st.trim().isEmpty) {
      throw const FormatException('Missing or empty status in PendingTransferOperation');
    }

    final parsedAttemptCount = json['attemptCount'] is int
        ? json['attemptCount'] as int
        : int.tryParse(json['attemptCount']?.toString() ?? '') ?? 1;

    final parsedLastAttemptAt = json['lastAttemptAt'] != null
        ? DateTime.tryParse(json['lastAttemptAt'].toString())
        : null;

    return PendingTransferOperation(
      operationId: opId,
      businessId: bizId,
      userId: uid,
      transferId: tId,
      operationType: opType,
      sourceLocationId: json['sourceLocationId'] as String?,
      destinationLocationId: json['destinationLocationId'] as String?,
      lineId: json['lineId'] as String?,
      recoveryRequestId: json['recoveryRequestId'] as String?,
      payload: (json['payload'] as Map? ?? {}).map(
        (k, v) => MapEntry(k.toString(), v),
      ),
      baseline: json['baseline'] != null
          ? (json['baseline'] as Map).map(
              (k, v) => MapEntry(k.toString(), v),
            )
          : null,
      dispatchedAt: DateTime.parse(dispAtStr),
      status: st,
      resolvedAt: json['resolvedAt'] != null
          ? DateTime.parse(json['resolvedAt'] as String)
          : null,
      errorDetails: json['errorDetails'] as String?,
      attemptCount: parsedAttemptCount,
      lastAttemptAt: parsedLastAttemptAt,
    );
  }
}

/// Durable, restart-resilient recovery journal for stock transfer operations.
/// Follows ThreadStock local storage architecture (%APPDATA%\ThreadStock on Windows,
/// config/ fallback, and custom testing paths) with atomic temporary file writes,
/// serialized async writer queue, backup recovery, corruption guards, and actor/tenant isolation.
class PendingTransferOperationStore {
  PendingTransferOperationStore._();
  static final PendingTransferOperationStore instance =
      PendingTransferOperationStore._();

  static String generateOperationId() {
    final random = Random();
    String hex(int len) =>
        List.generate(len, (_) => random.nextInt(16).toRadixString(16)).join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
  }

  /// Classifies whether an exception is an authoritative, recognized database rejection
  /// strictly using typed Postgres error codes and SQLSTATE evidence:
  /// - 42501 (insufficient privilege / RLS violation)
  /// - P0001 (explicit RAISE EXCEPTION from stored procedure)
  /// - 22023 (invalid parameter value)
  /// - 23503 (foreign key violation)
  /// - 23505 (unique constraint violation)
  /// - P0002 (no data found)
  /// - Class 22 / Class 23 (data / integrity constraint violations)
  ///
  /// CRITICAL: Arbitrary message substring guessing ('invalid', 'unauthorized', etc.)
  /// is strictly excluded. Gateway errors (502, 503, 504), network timeouts, and unknown
  /// exceptions remain indeterminate (outcome_uncertain) after potential dispatch.
  static bool isRecognizedDatabaseRejection(dynamic error) {
    if (error == null) return false;
    if (error is PostgrestException) {
      final code = error.code;
      if (code != null) {
        if (code == '42501' ||
            code == 'P0001' ||
            code == '22023' ||
            code == '23503' ||
            code == '23505' ||
            code == 'P0002' ||
            code.startsWith('22') ||
            code.startsWith('23')) {
          return true;
        }
      }
      return false;
    }
    return false;
  }

  @visibleForTesting
  static String? customStorageFilePathForTesting;

  @visibleForTesting
  static bool forceFailWrites = false;

  @visibleForTesting
  static bool forceFailTmpWrite = false;

  @visibleForTesting
  static bool forceFailPrimaryReplacement = false;

  static bool _previouslyEstablishedPrimary = false;

  static final Map<String, PendingTransferOperation> _cache = {};
  static bool _loaded = false;
  static bool _hasCorruption = false;
  static bool _hasFatalStorageCorruption = false;
  static bool _recoveredFromBackup = false;
  static bool _recoveryRequired = false;
  static String? _recoveryNotice;

  static Future<void>? _saveLock;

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

  bool get isRecoveryRequired {
    _ensureLoaded();
    return _recoveryRequired;
  }

  String? get storageRecoveryNotice {
    _ensureLoaded();
    return _recoveryNotice;
  }

  @visibleForTesting
  static void clearForTesting() {
    forceFailWrites = false;
    forceFailTmpWrite = false;
    forceFailPrimaryReplacement = false;
    _previouslyEstablishedPrimary = false;
    _cache.clear();
    _loaded = false;
    _hasCorruption = false;
    _hasFatalStorageCorruption = false;
    _recoveredFromBackup = false;
    _recoveryRequired = false;
    _recoveryNotice = null;
    _saveLock = null;
    try {
      // ONLY delete disk files if a custom isolated test storage path was explicitly set!
      // NEVER delete or reset the application's real recovery journal.
      if (customStorageFilePathForTesting != null) {
        final file = _resolveStorageFile();
        if (file != null) {
          if (file.existsSync()) file.deleteSync();
          final tmpFile = File('${file.path}.tmp');
          if (tmpFile.existsSync()) tmpFile.deleteSync();
          final bakFile = File('${file.path}.bak');
          if (bakFile.existsSync()) bakFile.deleteSync();
          final lockFile = File('${file.path}.lock');
          if (lockFile.existsSync()) lockFile.deleteSync();
        }
      }
    } catch (error, stackTrace) {
      AppLogger.swallowed('PendingTransferOperationStore', 'Handled exception in clearForTesting', error, stackTrace);
    }
    _loaded = false;
  }

  @visibleForTesting
  static void resetInMemoryCacheForTesting() {
    forceFailWrites = false;
    forceFailTmpWrite = false;
    forceFailPrimaryReplacement = false;
    _cache.clear();
    _loaded = false;
    _hasCorruption = false;
    _hasFatalStorageCorruption = false;
    _recoveredFromBackup = false;
    _recoveryRequired = false;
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
          return File('$appData\\ThreadStock\\pending_transfer_operations.json');
        }
      }
      final configDir = Directory('config');
      if (!configDir.existsSync()) {
        configDir.createSync(recursive: true);
      }
      return File('config/pending_transfer_operations.json');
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

    final file = _resolveStorageFile();
    if (file == null) {
      _loaded = true;
      return;
    }

    final lockFile = File('${file.path}.lock');
    RandomAccessFile? raf;
    try {
      raf = lockFile.openSync(mode: FileMode.write);
      raf.lockSync(FileLock.blockingExclusive);
      _loadFromDiskUnderLock(file);
    } catch (e) {
      _hasCorruption = true;
      _hasFatalStorageCorruption = true;
      debugPrint('[PendingTransferOperationStore] Error during locked initial load: $e');
    } finally {
      if (raf != null) {
        try {
          raf.unlockSync();
        } catch (error, stackTrace) {
          AppLogger.swallowed('PendingTransferOperationStore', 'Handled exception in _loadFromDisk', error, stackTrace);
        }
        try {
          raf.closeSync();
        } catch (error, stackTrace) {
          AppLogger.swallowed('PendingTransferOperationStore', 'Handled exception in _loadFromDisk', error, stackTrace);
        }
      }
      _loaded = true;
    }
  }

  void _loadFromDiskUnderLock(File file) {
    final tmpFile = File('${file.path}.tmp');
    final bakFile = File('${file.path}.bak');

    // Protect startup recovery and tmp promotion against concurrent writers
    dynamic tmpDecoded;
    if (tmpFile.existsSync()) {
      try {
        final tmpContent = tmpFile.readAsStringSync();
        if (tmpContent.trim().isNotEmpty) {
          tmpDecoded = JsonResponseHelper.decodeOptionalJsonResponse<dynamic>(
            tmpContent,
            source: 'PendingTransferOperationStore.loadTmpPreflight',
          );
        }
      } catch (error, stackTrace) {
        AppLogger.swallowed('PendingTransferOperationStore', 'Handled exception in _loadFromDiskUnderLock', error, stackTrace);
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
            '[PendingTransferOperationStore] Error reading primary file: $e');
      }
    }

    dynamic decoded;
    bool primaryCorrupt = false;
    if (content != null && content.trim().isNotEmpty) {
      try {
        decoded = JsonResponseHelper.decodeOptionalJsonResponse<dynamic>(
          content,
          source: 'PendingTransferOperationStore.load',
        );
      } catch (e) {
        primaryCorrupt = true;
        _hasCorruption = true;
        debugPrint(
          '[PendingTransferOperationStore] Primary file JSON decode corrupted: $e',
        );
      }
    } else if (file.existsSync() && content != null && content.trim().isEmpty) {
      primaryCorrupt = true;
      _hasCorruption = true;
    }

    // If tmp had valid data and primary was missing or corrupt, promote tmp
    if (tmpDecoded != null) {
      if (decoded == null) {
        decoded = tmpDecoded;
        try {
          tmpFile.renameSync(file.path);
        } catch (error, stackTrace) {
          AppLogger.swallowed('PendingTransferOperationStore', 'Handled exception in operation', error, stackTrace);
        }
      }
    }

    // If primary file was missing, unreadable, or corrupted, recover from .bak
    if (decoded == null || primaryCorrupt || primaryHadReadError) {
      // Evidence preservation: preserve corrupt primary file so forensics is possible
      if (file.existsSync() && (primaryCorrupt || primaryHadReadError)) {
        try {
          final corruptEvidence = File('${file.path}.corrupt.${DateTime.now().millisecondsSinceEpoch}');
          file.copySync(corruptEvidence.path);
        } catch (error, stackTrace) {
          AppLogger.swallowed('PendingTransferOperationStore', 'Handled exception in operation', error, stackTrace);
        }
      }

      if (bakFile.existsSync()) {
        try {
          final bakContent = bakFile.readAsStringSync();
          final bakDecoded = JsonResponseHelper.decodeOptionalJsonResponse<dynamic>(
            bakContent,
            source: 'PendingTransferOperationStore.loadBak',
          );
          if (bakDecoded != null) {
            decoded = bakDecoded;
            _recoveredFromBackup = true;
            // Stale Backup Safety:
            // An older backup cannot establish journal completeness that no newer intent exists!
            // Block mutations and provide an explicit recovery-required state.
            _recoveryRequired = true;
            _recoveryNotice =
                'Storage integrity notice: primary journal was corrupted. Recovered from local backup, but journal completeness cannot be established. New mutations are blocked until manual recovery and reconciliation are completed.';
            debugPrint('[PendingTransferOperationStore] $_recoveryNotice');
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('PendingTransferOperationStore', 'Handled exception in operation', error, stackTrace);
        }
      }
    }

    // If all files failed or corrupted
    if (decoded == null && (primaryHadReadError || primaryCorrupt || _hasCorruption)) {
      _hasFatalStorageCorruption = true;
      _recoveryRequired = true;
      _recoveryNotice =
          'CRITICAL: Durable pending transfer operations storage and backup are corrupted or unreadable.';
      debugPrint('[PendingTransferOperationStore] $_recoveryNotice');
      return;
    }

    if (decoded != null) {
      bool hadMalformedRecord = false;
      if (decoded is List) {
        for (final item in decoded) {
          if (item is Map) {
            try {
              final op = PendingTransferOperation.fromJson(
                Map<String, dynamic>.from(item),
              );
              if (op.status == 'in_flight') {
                _cache[op.operationId] =
                    op.copyWith(status: 'outcome_uncertain');
              } else {
                _cache[op.operationId] = op;
              }
            } catch (e) {
              hadMalformedRecord = true;
              debugPrint('[PendingTransferOperationStore] Malformed record quarantined: $e');
            }
          } else {
            hadMalformedRecord = true;
          }
        }
      } else if (decoded is Map) {
        decoded.forEach((key, val) {
          if (val is Map) {
            try {
              final op = PendingTransferOperation.fromJson(
                Map<String, dynamic>.from(val),
              );
              if (op.status == 'in_flight') {
                _cache[op.operationId] =
                    op.copyWith(status: 'outcome_uncertain');
              } else {
                _cache[op.operationId] = op;
              }
            } catch (e) {
              hadMalformedRecord = true;
              debugPrint('[PendingTransferOperationStore] Malformed record quarantined: $e');
            }
          } else {
            hadMalformedRecord = true;
          }
        });
      } else {
        hadMalformedRecord = true;
      }

      // Never silently ignore malformed records: quarantine corruption and block mutations
      if (hadMalformedRecord) {
        _hasCorruption = true;
        _hasFatalStorageCorruption = true;
        _recoveryNotice =
            'CRITICAL: Pending transfer operations storage contains malformed records. Quarantined to prevent inventory corruption.';
        debugPrint('[PendingTransferOperationStore] $_recoveryNotice');
      } else if (file.existsSync()) {
        _previouslyEstablishedPrimary = true;
      }
    }
  }

  static void _syncFromDiskUnderLock(File file) {
    final bakFile = File('${file.path}.bak');
    final tmpFile = File('${file.path}.tmp');

    if (!file.existsSync()) {
      final hasBak = bakFile.existsSync() && bakFile.lengthSync() > 0;
      final hasTmp = tmpFile.existsSync() && tmpFile.lengthSync() > 0;
      if (_previouslyEstablishedPrimary || hasBak || hasTmp) {
        _hasFatalStorageCorruption = true;
        _recoveryRequired = true;
        _recoveryNotice =
            'Primary journal missing after establishment or with backup/tmp evidence. Completeness cannot be established.';
        throw FileSystemException(
          'Primary journal missing after establishment or with backup/tmp evidence',
          file.path,
        );
      }
      return;
    }

    String content;
    try {
      content = file.readAsStringSync();
    } catch (e) {
      _hasFatalStorageCorruption = true;
      _recoveryRequired = true;
      _recoveryNotice = 'Failed to read primary journal file under lock: $e';
      throw FileSystemException('Failed to read primary journal under lock: $e', file.path);
    }

    if (content.trim().isEmpty) {
      _hasFatalStorageCorruption = true;
      _recoveryRequired = true;
      _recoveryNotice =
          'Primary journal file is 0 bytes or whitespace. Truncation corruption detected under lock.';
      try {
        final corruptCopy = File('${file.path}.corrupt.${DateTime.now().millisecondsSinceEpoch}');
        file.copySync(corruptCopy.path);
      } catch (error, stackTrace) {
        AppLogger.swallowed('PendingTransferOperationStore', 'Handled exception in FileSystemException', error, stackTrace);
      }
      throw FileSystemException(
        'Empty primary journal detected under lock: truncation corruption',
        file.path,
      );
    }

    dynamic decoded;
    try {
      decoded = JsonResponseHelper.decodeOptionalJsonResponse<dynamic>(
        content,
        source: 'PendingTransferOperationStore.syncDisk',
      );
      if (decoded == null) {
        throw const FormatException('Empty or null decoded JSON');
      }
    } catch (e) {
      _hasFatalStorageCorruption = true;
      _recoveryRequired = true;
      _recoveryNotice = 'Primary journal contains invalid JSON under lock: $e';
      // Evidence preservation: preserve corrupt evidence before failing closed
      try {
        final corruptCopy = File('${file.path}.corrupt.${DateTime.now().millisecondsSinceEpoch}');
        file.copySync(corruptCopy.path);
      } catch (error, stackTrace) {
        AppLogger.swallowed('PendingTransferOperationStore', 'Handled exception in FormatException', error, stackTrace);
      }
      throw FileSystemException('Corrupted journal JSON detected under lock: $e', file.path);
    }

    bool hadMalformed = false;
    final Map<String, PendingTransferOperation> diskOps = {};

    if (decoded is List) {
      for (final item in decoded) {
        if (item is Map) {
          try {
            final op = PendingTransferOperation.fromJson(Map<String, dynamic>.from(item));
            diskOps[op.operationId] = op;
          } catch (e) {
            hadMalformed = true;
            break;
          }
        } else {
          hadMalformed = true;
          break;
        }
      }
    } else if (decoded is Map) {
      for (final entry in decoded.entries) {
        if (entry.value is Map) {
          try {
            final op = PendingTransferOperation.fromJson(Map<String, dynamic>.from(entry.value as Map));
            diskOps[op.operationId] = op;
          } catch (e) {
            hadMalformed = true;
            break;
          }
        } else {
          hadMalformed = true;
          break;
        }
      }
    } else {
      hadMalformed = true;
    }

    if (hadMalformed) {
      _hasFatalStorageCorruption = true;
      _recoveryRequired = true;
      _recoveryNotice = 'Primary journal contains malformed records under lock.';
      try {
        final corruptCopy = File('${file.path}.corrupt.${DateTime.now().millisecondsSinceEpoch}');
        file.copySync(corruptCopy.path);
      } catch (error, stackTrace) {
        AppLogger.swallowed('PendingTransferOperationStore', 'Handled exception in operation', error, stackTrace);
      }
      throw FileSystemException('Malformed record in journal detected under lock', file.path);
    }

    _previouslyEstablishedPrimary = true;

    // Disk read is valid and authoritative. Merge/synchronize into _cache
    for (final op in diskOps.values) {
      final inMemory = _cache[op.operationId];
      if (inMemory == null) {
        _cache[op.operationId] = op;
      } else {
        if (op.isConfirmed || op.isDefinitelyRejected) {
          _cache[op.operationId] = op;
        } else if (inMemory.isConfirmed || inMemory.isDefinitelyRejected) {
          // Retain terminal status
        } else {
          _cache[op.operationId] = op;
        }
      }
    }
  }

  Future<T> _executeLockedTransaction<T>(T Function() action) async {
    _ensureLoaded();
    final prev = _saveLock;
    final completer = Completer<void>();
    _saveLock = completer.future;

    if (prev != null) {
      try {
        await prev;
      } catch (error, stackTrace) {
        AppLogger.swallowed('PendingTransferOperationStore', 'Handled exception in Function', error, stackTrace);
      }
    }

    final file = _resolveStorageFile();
    if (file == null) {
      completer.complete();
      throw const FileSystemException(
        'Could not resolve durable storage location for pending transfer operations',
      );
    }

    final lockFile = File('${file.path}.lock');
    RandomAccessFile? raf;

    try {
      raf = lockFile.openSync(mode: FileMode.write);
      raf.lockSync(FileLock.blockingExclusive);

      // 1. Authoritative sync from disk under lock. Fails closed on corruption!
      _syncFromDiskUnderLock(file);

      // 2. Storage integrity checks
      if (forceFailWrites) {
        throw const FileSystemException(
          'Simulated durable disk write failure for testing fail-closed invariant',
        );
      }
      if (_hasFatalStorageCorruption) {
        throw const FileSystemException(
          'Refusing to overwrite corrupted storage; durable transfer recovery failed closed.',
        );
      }
      if (_recoveryRequired) {
        throw const FileSystemException(
          'Journal completeness cannot be established: recovered from backup or incomplete journal. Manual recovery required before new mutations can proceed.',
        );
      }

      // Snapshot the authoritative cache state prior to executing transaction
      final cacheSnapshot = Map<String, PendingTransferOperation>.from(_cache);
      bool saveAttempted = false;
      bool saveSucceeded = false;

      try {
        // 3. Execute validated transaction logic inside the locked section
        final result = action();
        saveAttempted = true;

        // 4. Save to disk atomically under the same lock
        await _executeSaveToDisk(file);
        saveSucceeded = true;

        return result;
      } catch (e) {
        // 1. RESTORE TRANSACTION ROLLBACK:
        // Restore prior authoritative snapshot if action validation or saving fails.
        // Do not leave a failed confirmation terminal in memory.
        _cache.clear();
        _cache.addAll(cacheSnapshot);

        // If disk outcome is itself uncertain, retain a recovery-required lock
        if (saveAttempted && !saveSucceeded) {
          _recoveryRequired = true;
          _recoveryNotice =
              'Durable save failed during disk write/replacement: disk outcome uncertain ($e). Recovery lock active.';
        }
        rethrow;
      }
    } finally {
      if (raf != null) {
        try {
          raf.unlockSync();
        } catch (error, stackTrace) {
          AppLogger.swallowed('PendingTransferOperationStore', 'Handled exception in uncertain', error, stackTrace);
        }
        try {
          raf.closeSync();
        } catch (error, stackTrace) {
          AppLogger.swallowed('PendingTransferOperationStore', 'Handled exception in uncertain', error, stackTrace);
        }
      }
      completer.complete();
    }
  }

  Future<void> _executeSaveToDisk(File file) async {
    if (forceFailWrites) {
      throw const FileSystemException(
        'Simulated durable disk write failure for testing fail-closed invariant',
      );
    }

    final data = <String, dynamic>{};
    _cache.forEach((key, op) {
      data[key] = op.toJson();
    });
    final jsonStr = jsonEncode(data);

    final tmpFile = File('${file.path}.tmp');
    final bakFile = File('${file.path}.bak');

    try {
      if (forceFailTmpWrite) {
        throw const FileSystemException('Simulated failure during .tmp writing');
      }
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
              '[PendingTransferOperationStore] Preserving existing .bak; current file unparseable');
        }
        try {
          file.deleteSync();
        } catch (error, stackTrace) {
          AppLogger.swallowed('PendingTransferOperationStore', 'Handled exception in FileSystemException', error, stackTrace);
        }
      }
      if (forceFailPrimaryReplacement) {
        throw const FileSystemException('Simulated failure during primary replacement');
      }
      tmpFile.renameSync(file.path);
      _previouslyEstablishedPrimary = true;
    } catch (e) {
      debugPrint(
          '[PendingTransferOperationStore] Critical error saving to disk: $e');
      rethrow;
    }
  }

  void _ensureLoaded() {
    if (!_loaded) {
      _loadFromDisk();
    }
  }

  List<PendingTransferOperation> getAllOperations() {
    _ensureLoaded();
    return _cache.values.toList();
  }

  /// Returns unresolved operations belonging strictly to the requested businessId and authenticated userId.
  /// If userId or businessId is missing or empty, FAILS CLOSED by returning an empty list (never acts as wildcard).
  List<PendingTransferOperation> getUnresolvedOperations({
    required String businessId,
    required String userId,
  }) {
    if (businessId.isEmpty || userId.isEmpty) return const [];
    _ensureLoaded();
    return _cache.values.where((op) {
      return op.businessId == businessId &&
          op.userId == userId &&
          op.isUnresolved;
    }).toList();
  }

  /// Returns the unresolved operation for a specific transfer belonging strictly to the caller's identity.
  /// If userId or businessId is missing or empty, FAILS CLOSED (returns null).
  PendingTransferOperation? getUnresolvedForTransfer({
    required String transferId,
    required String businessId,
    required String userId,
  }) {
    if (transferId.isEmpty || businessId.isEmpty || userId.isEmpty) return null;
    _ensureLoaded();
    return _cache.values.where((op) {
      return op.transferId == transferId &&
          op.businessId == businessId &&
          op.userId == userId &&
          op.isUnresolved;
    }).firstOrNull;
  }

  /// Returns an unresolved create operation for the specified business and actor.
  /// Used to protect against resubmission and concurrent create dispatches when the
  /// backend endpoint (create_stock_transfer) has an idempotency gap.
  PendingTransferOperation? getUnresolvedCreate({
    required String businessId,
    required String userId,
  }) {
    if (businessId.isEmpty || userId.isEmpty) return null;
    _ensureLoaded();
    return _cache.values.where((op) {
      return op.businessId == businessId &&
          op.userId == userId &&
          (op.operationType == 'create' || op.operationType == 'create_and_ship') &&
          op.isUnresolved;
    }).firstOrNull;
  }

  /// Detects whether another actor holds an unresolved operation on this transfer.
  /// Does NOT expose the foreign actor's payload or details when enforcing conflict locks.
  bool hasForeignUnresolvedLock({
    required String transferId,
    required String businessId,
    required String userId,
  }) {
    if (transferId.isEmpty || businessId.isEmpty) return false;
    _ensureLoaded();
    return _cache.values.any((op) {
      return op.transferId == transferId &&
          op.businessId == businessId &&
          op.userId != userId &&
          op.isUnresolved;
    });
  }

  /// Returns the unresolved stock recovery operation matching the exact transfer, line, business, and actor.
  PendingTransferOperation? getUnresolvedForRecovery({
    required String transferId,
    required String lineId,
    required String businessId,
    required String userId,
  }) {
    if (transferId.isEmpty || lineId.isEmpty || businessId.isEmpty || userId.isEmpty) {
      return null;
    }
    _ensureLoaded();
    return _cache.values.where((op) {
      return op.transferId == transferId &&
          op.lineId == lineId &&
          op.businessId == businessId &&
          op.userId == userId &&
          op.operationType == 'recovery' &&
          op.isUnresolved;
    }).firstOrNull;
  }

  /// Checks if ANY unresolved recovery operation exists for this physical transfer line in this business,
  /// across any actor, to enforce physical stock identity invariants and prevent replacement UUID bypass.
  PendingTransferOperation? getAnyUnresolvedForRecovery({
    required String transferId,
    required String lineId,
    required String businessId,
  }) {
    if (transferId.isEmpty || lineId.isEmpty || businessId.isEmpty) return null;
    _ensureLoaded();
    return _cache.values.where((op) {
      return op.transferId == transferId &&
          op.lineId == lineId &&
          op.businessId == businessId &&
          op.operationType == 'recovery' &&
          op.isUnresolved;
    }).firstOrNull;
  }

  PendingTransferOperation? getUnresolvedByRecoveryRequestId(String requestId) {
    if (requestId.isEmpty) return null;
    _ensureLoaded();
    return _cache.values
        .where((op) => op.recoveryRequestId == requestId && op.isUnresolved)
        .firstOrNull;
  }

  /// Persists an operation BEFORE dispatch to PostgreSQL.
  /// Throws FileSystemException if disk write fails or storage is corrupted, ensuring fail-closed safety.
  /// Reverts in-memory cache if durable save fails.
  Future<void> recordInFlight({
    required String operationId,
    required String businessId,
    required String userId,
    required String transferId,
    required String operationType,
    String? sourceLocationId,
    String? destinationLocationId,
    String? lineId,
    String? recoveryRequestId,
    Map<String, dynamic> payload = const {},
    Map<String, dynamic>? baseline,
  }) async {
    await _executeLockedTransaction<void>(() {
      if (businessId.trim().isEmpty) {
        throw ArgumentError.value(businessId, 'businessId', 'Non-empty businessId is required.');
      }
      if (userId.trim().isEmpty) {
        throw ArgumentError.value(userId, 'userId', 'Authenticated actor userId is required.');
      }

      final trimmedBizId = businessId.trim();
      final trimmedUserId = userId.trim();
      final trimmedTransferId = transferId.trim();
      final trimmedOpType = operationType.trim();

      // Enforce established unresolved-create policy for the original actor/business.
      // Creation uses a unique pending_create_<operationId> identifier each time, so
      // matching transfer-ID locks cannot protect an earlier uncertain create.
      // Under the OS lock and fresh disk state, check for prior unresolved creates:
      if (trimmedOpType == 'create' || trimmedOpType == 'create_and_ship') {
        final existingUnresolvedCreate = _cache.values.where((op) {
          return op.businessId == trimmedBizId &&
              op.userId == trimmedUserId &&
              (op.operationType == 'create' || op.operationType == 'create_and_ship') &&
              op.isUnresolved;
        }).firstOrNull;

        if (existingUnresolvedCreate != null) {
          throw StateError(
            'Unresolved create operation in flight: An earlier transfer create operation (${existingUnresolvedCreate.operationId}) is already unresolved for business $trimmedBizId and user $trimmedUserId. Because create_stock_transfer has an explicit backend idempotency gap, resubmission or additional create dispatch is blocked until reconciliation.',
          );
        }
      }

      // Check competing unresolved operations on the SAME transfer (when transferId is not empty)
      if (trimmedTransferId.isNotEmpty) {
        final competingOps = _cache.values.where((op) {
          return op.businessId == trimmedBizId &&
              op.transferId == trimmedTransferId &&
              op.isUnresolved;
        }).toList();

        if (competingOps.isNotEmpty) {
          // Check for the NARROW EXCEPTION: Authorized identical recovery retry
          PendingTransferOperation? authorizedRetryMatch;
          for (final existing in competingOps) {
            if (trimmedOpType == 'recovery' && existing.operationType == 'recovery') {
              final sameLine = (lineId != null && lineId.isNotEmpty && existing.lineId == lineId);
              final sameActor = (existing.userId == trimmedUserId);
              final existingReqId = existing.recoveryRequestId ?? existing.operationId;
              final targetReqId = recoveryRequestId ?? operationId;
              final sameReqId = (existingReqId == targetReqId);
              final oldQty = existing.payload['quantity'] as int?;
              final newQty = payload['quantity'] as int?;
              final sameQty = (oldQty == null && newQty == null) || (oldQty != null && newQty != null && oldQty == newQty);

              if (sameLine && sameActor && sameReqId && sameQty) {
                authorizedRetryMatch = existing;
                break;
              }
            }
          }

          if (authorizedRetryMatch != null) {
            // NARROW EXCEPTION GRANTED: Authorized identical recovery retry.
            // Do NOT replace the original unresolved record on retry.
            // Keep its original UUID, original payload, baseline, timestamp, and prior uncertainty.
            // Track later attempts:
            _cache[authorizedRetryMatch.operationId] = authorizedRetryMatch.copyWith(
              attemptCount: authorizedRetryMatch.attemptCount + 1,
              lastAttemptAt: DateTime.now().toUtc(),
            );
            return;
          }

          // Otherwise, competing unresolved operations on the same transfer are strictly BLOCKED!
          final firstConflict = competingOps.first;
          if (firstConflict.userId != trimmedUserId) {
            // Preserve actor privacy: do not leak another actor's payload, user ID, line ID, or notes
            throw StateError(
              'Concurrent actor conflict: Transfer is locked by an unresolved operation from another user session.',
            );
          } else {
            // Same actor competing action on same transfer
            // Check if it's a recovery with replacement UUID or conflicting payload for clearer diagnosis
            if (trimmedOpType == 'recovery' && firstConflict.operationType == 'recovery') {
              final existingReqId = firstConflict.recoveryRequestId ?? firstConflict.operationId;
              final targetReqId = recoveryRequestId ?? operationId;
              if (existingReqId != targetReqId) {
                throw StateError(
                  'Replacement recovery UUID rejected: line $lineId already has unresolved recovery intent with request UUID $existingReqId. Replay contract forbids new UUIDs.',
                );
              }
              final oldQty = firstConflict.payload['quantity'] as int?;
              final newQty = payload['quantity'] as int?;
              if (oldQty != null && newQty != null && oldQty != newQty) {
                throw StateError(
                  'Payload conflict: Pending recovery already recorded with quantity $oldQty. Refusing new quantity $newQty with same or new request identity without reconciliation.',
                );
              }
            }
            throw StateError(
              'Concurrent operation conflict: Transfer $trimmedTransferId already has an unresolved ${firstConflict.operationType} operation in flight. Competing actions on the same transfer are blocked.',
            );
          }
        }
      }

      final op = PendingTransferOperation(
        operationId: operationId,
        businessId: trimmedBizId,
        userId: trimmedUserId,
        transferId: trimmedTransferId,
        operationType: trimmedOpType,
        sourceLocationId: sourceLocationId,
        destinationLocationId: destinationLocationId,
        lineId: lineId,
        recoveryRequestId: recoveryRequestId,
        payload: payload,
        baseline: baseline,
        dispatchedAt: DateTime.now().toUtc(),
        status: 'in_flight',
        attemptCount: 1,
      );
      _cache[operationId] = op;
    });
  }

  Future<void> markConfirmed(String operationId, {DateTime? resolvedAt}) async {
    await _executeLockedTransaction<void>(() {
      final op = _cache[operationId];
      if (op != null) {
        _cache[operationId] = op.copyWith(
          status: 'confirmed_posted',
          resolvedAt: resolvedAt ?? DateTime.now().toUtc(),
        );
      }
    });
  }

  Future<void> markOutcomeUncertain(String operationId, {String? errorDetails}) async {
    await _executeLockedTransaction<void>(() {
      final op = _cache[operationId];
      if (op != null) {
        _cache[operationId] = op.copyWith(
          status: 'outcome_uncertain',
          errorDetails: errorDetails,
        );
      }
    });
  }

  Future<void> markDefinitelyRejected(String operationId, {String? errorDetails}) async {
    await _executeLockedTransaction<void>(() {
      final op = _cache[operationId];
      if (op != null) {
        // PRESERVE EARLIER UNCERTAIN ATTEMPTS:
        // A rejection of a subsequent invocation must NOT classify an earlier invocation as rolled back!
        if (op.status == 'outcome_uncertain') {
          debugPrint(
            '[PendingTransferOperationStore] Retaining outcome_uncertain for $operationId: subsequent invocation rejection cannot prove rollback of earlier uncertain attempt.',
          );
          return;
        }
        _cache[operationId] = op.copyWith(
          status: 'definitely_rejected',
          resolvedAt: DateTime.now().toUtc(),
          errorDetails: errorDetails,
        );
      }
    });
  }
}
