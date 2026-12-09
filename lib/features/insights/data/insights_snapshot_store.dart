import 'dart:convert';
import 'dart:io';
import '../domain/models/insights_snapshot_validation.dart';

/// Pure-Dart standard SHA-256 implementation to verify disk payload integrity without external packages.
class _Sha256 {
  static const List<int> _k = [
    0x428a2f98,
    0x71374491,
    0xb5c0fbcf,
    0xe9b5dba5,
    0x3956c25b,
    0x59f111f1,
    0x923f82a4,
    0xab1c5ed5,
    0xd807aa98,
    0x12835b01,
    0x243185be,
    0x550c7dc3,
    0x72be5d74,
    0x80deb1fe,
    0x9bdc06a7,
    0xc19bf174,
    0xe49b69c1,
    0xefbe4786,
    0x0fc19dc6,
    0x240ca1cc,
    0x2de92c6f,
    0x4a7484aa,
    0x5cb0a9dc,
    0x76f988da,
    0x983e5152,
    0xa831c66d,
    0xb00327c8,
    0xbf597fc7,
    0xc6e00bf3,
    0xd5a79147,
    0x06ca6351,
    0x14292967,
    0x27b70a85,
    0x2e1b2138,
    0x4d2c6dfc,
    0x53380d13,
    0x650a7354,
    0x766a0abb,
    0x81c2c92e,
    0x92722c85,
    0xa2bfe8a1,
    0xa81a664b,
    0xc24b8b70,
    0xc76c51a3,
    0xd192e819,
    0xd6990624,
    0xf40e3585,
    0x106aa070,
    0x19a4c116,
    0x1e376c08,
    0x2748774c,
    0x34b0bcb5,
    0x391c0cb3,
    0x4ed8aa4a,
    0x5b9cca4f,
    0x682e6ff3,
    0x748f82ee,
    0x78a5636f,
    0x84c87814,
    0x8cc70208,
    0x90befffa,
    0xa4506ceb,
    0xbef9a3f7,
    0xc67178f2,
  ];

  static String digest(List<int> message) {
    int h0 = 0x6a09e667;
    int h1 = 0xbb67ae85;
    int h2 = 0x3c6ef372;
    int h3 = 0xa54ff53a;
    int h4 = 0x510e527f;
    int h5 = 0x9b05688c;
    int h6 = 0x1f83d9ab;
    int h7 = 0x5be0cd19;

    final bitLength = message.length * 8;
    final padded = <int>[...message, 0x80];
    while ((padded.length % 64) != 56) {
      padded.add(0);
    }
    for (int i = 7; i >= 0; i--) {
      padded.add((bitLength >> (i * 8)) & 0xff);
    }

    final w = List<int>.filled(64, 0);
    for (int i = 0; i < padded.length; i += 64) {
      for (int t = 0; t < 16; t++) {
        w[t] =
            ((padded[i + t * 4] & 0xff) << 24) |
            ((padded[i + t * 4 + 1] & 0xff) << 16) |
            ((padded[i + t * 4 + 2] & 0xff) << 8) |
            (padded[i + t * 4 + 3] & 0xff);
      }
      for (int t = 16; t < 64; t++) {
        final s0 =
            _rotr(w[t - 15], 7) ^ _rotr(w[t - 15], 18) ^ (w[t - 15] >>> 3);
        final s1 =
            _rotr(w[t - 2], 17) ^ _rotr(w[t - 2], 19) ^ (w[t - 2] >>> 10);
        w[t] = (w[t - 16] + s0 + w[t - 7] + s1) & 0xffffffff;
      }

      int a = h0;
      int b = h1;
      int c = h2;
      int d = h3;
      int e = h4;
      int f = h5;
      int g = h6;
      int h = h7;

      for (int t = 0; t < 64; t++) {
        final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final ch = (e & f) ^ ((~e) & g);
        final temp1 = (h + s1 + ch + _k[t] + w[t]) & 0xffffffff;
        final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xffffffff;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }

      h0 = (h0 + a) & 0xffffffff;
      h1 = (h1 + b) & 0xffffffff;
      h2 = (h2 + c) & 0xffffffff;
      h3 = (h3 + d) & 0xffffffff;
      h4 = (h4 + e) & 0xffffffff;
      h5 = (h5 + f) & 0xffffffff;
      h6 = (h6 + g) & 0xffffffff;
      h7 = (h7 + h) & 0xffffffff;
    }

    return [
      h0,
      h1,
      h2,
      h3,
      h4,
      h5,
      h6,
      h7,
    ].map((val) => val.toRadixString(16).padLeft(8, '0')).join();
  }

  static int _rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xffffffff;
}

/// A snapshot binds its payload, coverage, principal, scope, and observation.
/// Local format version 2 rejects older records whose checksum covered only data.
class InsightsSnapshotRecord {
  final String userId, businessId, reportType, filterCriteria, checksum;
  final String? locationId, timezone;
  final DateTime? periodStart, periodEnd;
  final DateTime sourceObservedAt, createdAt, expiresAt;
  final int schemaVersion, calculationVersion;
  final bool isCoverageQualified;
  final Map<String, dynamic> payload;

  const InsightsSnapshotRecord({
    required this.userId,
    required this.businessId,
    this.locationId,
    required this.reportType,
    this.filterCriteria = 'all',
    this.periodStart,
    this.periodEnd,
    this.timezone,
    required this.sourceObservedAt,
    this.schemaVersion = 2,
    this.calculationVersion = 1,
    required this.createdAt,
    required this.expiresAt,
    required this.isCoverageQualified,
    required this.checksum,
    required this.payload,
  });

  String? get normalizedLocationId => normalizeSnapshotLocation(locationId);
  static String computeChecksum(Map<String, dynamic> data) =>
      _Sha256.digest(utf8.encode(jsonEncode(data)));
  Map<String, dynamic> get _checksumContent =>
      {...toJson()}..remove('checksum');

  factory InsightsSnapshotRecord.create({
    required String userId,
    required String businessId,
    String? locationId,
    required String reportType,
    String filterCriteria = 'all',
    DateTime? periodStart,
    DateTime? periodEnd,
    String? timezone,
    required DateTime sourceObservedAt,
    int schemaVersion = 2,
    int calculationVersion = 1,
    required DateTime createdAt,
    Duration ttl = const Duration(hours: 24),
    required bool isCoverageQualified,
    required Map<String, dynamic> payload,
  }) {
    final unsigned = InsightsSnapshotRecord(
      userId: userId.trim(),
      businessId: businessId.trim(),
      locationId: normalizeSnapshotLocation(locationId),
      reportType: reportType.trim().toLowerCase(),
      filterCriteria: filterCriteria.trim().toLowerCase(),
      periodStart: periodStart,
      periodEnd: periodEnd,
      timezone: timezone,
      sourceObservedAt: sourceObservedAt,
      schemaVersion: schemaVersion,
      calculationVersion: calculationVersion,
      createdAt: createdAt,
      expiresAt: sourceObservedAt.add(ttl),
      isCoverageQualified: isCoverageQualified,
      checksum: '',
      payload: payload,
    );
    final json = unsigned.toJson();
    json['checksum'] = computeChecksum(unsigned._checksumContent);
    // Creation checks structure, not freshness, so callers can reject old records
    // on save/read using the same validation contract.
    final result = fromJson(json, checkFreshness: false);
    if (result == null) throw const FormatException('Invalid snapshot record');
    return result;
  }

  bool get isExpired {
    final now = DateTime.now();
    return !now.isBefore(expiresAt) ||
        now.difference(sourceObservedAt) >= const Duration(hours: 24);
  }

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'businessId': businessId,
    if (locationId != null) 'locationId': locationId,
    'reportType': reportType,
    'filterCriteria': filterCriteria,
    if (periodStart != null) 'periodStart': periodStart!.toIso8601String(),
    if (periodEnd != null) 'periodEnd': periodEnd!.toIso8601String(),
    if (timezone != null) 'timezone': timezone,
    'sourceObservedAt': sourceObservedAt.toIso8601String(),
    'schemaVersion': schemaVersion,
    'calculationVersion': calculationVersion,
    'createdAt': createdAt.toIso8601String(),
    'expiresAt': expiresAt.toIso8601String(),
    'isCoverageQualified': isCoverageQualified,
    'checksum': checksum,
    'payload': payload,
  };

  static const supportedReportTypes = {
    'weekly_sales',
    'location_comparison',
    'profitability',
    'dead_stock',
    'demand_forecast',
  };

  static bool validateRecord(
    InsightsSnapshotRecord r, {
    bool checkFreshness = true,
  }) {
    try {
      if (r.userId.trim().isEmpty ||
          r.businessId.trim().isEmpty ||
          r.userId != r.userId.trim() ||
          r.businessId != r.businessId.trim() ||
          !supportedReportTypes.contains(r.reportType) ||
          r.filterCriteria.isEmpty ||
          r.filterCriteria != r.filterCriteria.trim().toLowerCase() ||
          r.schemaVersion != InsightsSnapshotStore.currentSchemaVersion ||
          r.calculationVersion !=
              InsightsSnapshotStore.currentCalculationVersion)
        return false;
      final now = DateTime.now();
      if (r.sourceObservedAt.isAfter(now.add(const Duration(minutes: 5))) ||
          r.createdAt.isAfter(now.add(const Duration(minutes: 5))) ||
          r.createdAt.isBefore(
            r.sourceObservedAt.subtract(const Duration(minutes: 5)),
          ) ||
          !r.expiresAt.isAfter(r.sourceObservedAt) ||
          r.expiresAt.difference(r.sourceObservedAt) >
              const Duration(hours: 24) ||
          (checkFreshness && r.isExpired))
        return false;
      if (!validateInsightsPayload(r.reportType, r.payload)) return false;
      final rawStock =
          r.reportType == 'dead_stock' && r.payload.containsKey('items');
      if (rawStock) {
        if (r.periodStart != null ||
            r.periodEnd != null ||
            r.timezone != null ||
            r.filterCriteria != 'all')
          return false;
      } else {
        if (r.periodStart == null ||
            r.periodEnd == null ||
            r.timezone == null ||
            r.periodStart!.isAfter(r.periodEnd!))
          return false;
        final offset = int.tryParse(r.timezone!);
        if (r.timezone != 'UTC' && (offset == null || offset.abs() > 840))
          return false;
      }
      if (r.reportType == 'weekly_sales') {
        final start = parseSnapshotDate(r.payload['startDate']);
        final end = parseSnapshotDate(r.payload['endDate']);
        if (start != r.periodStart ||
            end != r.periodEnd ||
            r.payload['timezoneOffsetMinutes'].toString() != r.timezone ||
            normalizeSnapshotLocation(r.payload['locationId'] as String) !=
                r.normalizedLocationId ||
            parseSnapshotDate(r.payload['generatedAt']) != r.sourceObservedAt ||
            r.filterCriteria != 'all')
          return false;
        if (r.isCoverageQualified &&
            !hasCompleteWeeklyDays(start!, end!, r.payload['dailyBars']))
          return false;
      }
      if ((r.reportType == 'location_comparison' ||
              r.reportType == 'profitability') &&
          (r.payload['period'] as String).trim().toLowerCase() !=
              r.filterCriteria)
        return false;
      if (r.reportType == 'location_comparison' &&
          r.normalizedLocationId != null)
        return false;
      if (r.reportType == 'demand_forecast' &&
          (r.filterCriteria != '30_days' ||
              r.timezone != 'UTC' ||
              r.periodEnd!.difference(r.periodStart!) !=
                  const Duration(days: 30)))
        return false;
      if (r.payload.containsKey('isCoverageQualified') &&
          r.payload['isCoverageQualified'] != r.isCoverageQualified)
        return false;
      return computeChecksum(r._checksumContent) == r.checksum;
    } catch (_) {
      return false;
    }
  }

  static InsightsSnapshotRecord? fromJson(
    Map<String, dynamic> j, {
    bool checkFreshness = true,
  }) {
    try {
      if (j['userId'] is! String ||
          j['businessId'] is! String ||
          j['reportType'] is! String ||
          j['filterCriteria'] is! String ||
          j['schemaVersion'] is! int ||
          j['calculationVersion'] is! int ||
          j['isCoverageQualified'] is! bool ||
          j['checksum'] is! String ||
          j['payload'] is! Map<String, dynamic>)
        return null;
      final source = parseSnapshotDate(j['sourceObservedAt']);
      final created = parseSnapshotDate(j['createdAt']);
      final expires = parseSnapshotDate(j['expiresAt']);
      if (source == null || created == null || expires == null) return null;
      final start = parseSnapshotDate(j['periodStart']);
      final end = parseSnapshotDate(j['periodEnd']);
      if ((j['periodStart'] != null && start == null) ||
          (j['periodEnd'] != null && end == null))
        return null;
      final r = InsightsSnapshotRecord(
        userId: j['userId'],
        businessId: j['businessId'],
        locationId: j['locationId'] as String?,
        reportType: j['reportType'],
        filterCriteria: j['filterCriteria'],
        periodStart: start,
        periodEnd: end,
        timezone: j['timezone'] as String?,
        sourceObservedAt: source,
        createdAt: created,
        expiresAt: expires,
        schemaVersion: j['schemaVersion'],
        calculationVersion: j['calculationVersion'],
        isCoverageQualified: j['isCoverageQualified'],
        checksum: j['checksum'],
        payload: j['payload'],
      );
      return validateRecord(r, checkFreshness: checkFreshness) ? r : null;
    } catch (_) {
      return null;
    }
  }
}

/// Stages of snapshot disk save where simulated failure can be injected.
enum SaveFailureStage {
  none,
  beforeWrite,
  beforeBackup,
  duringBackup,
  afterBackupRotation,
  beforeReplace,
  duringReplace,
}

/// Durable, multi-tenant file-backed storage manager for offline insight snapshots.
/// Uses recoverable rename rotation with validated backups, strict schema validation,
/// and SHA-256 payload checksums.
class InsightsSnapshotStore {
  InsightsSnapshotStore._();
  static InsightsSnapshotStore _instance = InsightsSnapshotStore._();
  static InsightsSnapshotStore get instance => _instance;

  static const int currentSchemaVersion = 2;
  static const int currentCalculationVersion = 1;
  static const Duration defaultSnapshotTtl = Duration(hours: 24);

  final Map<String, InsightsSnapshotRecord> _cache = {};
  bool _loaded = false;

  static String? _testStoragePath;
  static String? _testPrincipal;
  static bool _testPrincipalSet = false;
  static bool Function(
    String businessId,
    String? locationId,
    String reportType,
  )?
  _testAuthorizer;
  static String? Function()? _principalResolver;
  static bool Function(
    String businessId,
    String? locationId,
    String reportType,
  )?
  _businessAuthorizer;
  static SaveFailureStage simulateFailureStage = SaveFailureStage.none;

  static bool get simulateSaveFailure =>
      simulateFailureStage != SaveFailureStage.none;
  static set simulateSaveFailure(bool value) {
    simulateFailureStage = value
        ? SaveFailureStage.beforeWrite
        : SaveFailureStage.none;
  }

  static void configureApplicationAccess({
    required String? Function() principalResolver,
    required bool Function(
      String businessId,
      String? locationId,
      String reportType,
    )
    businessAuthorizer,
  }) {
    _principalResolver = principalResolver;
    _businessAuthorizer = businessAuthorizer;
  }

  static void _requireIsolatedTestStorage() {
    if (const bool.fromEnvironment('dart.vm.product') ||
        _testStoragePath == null) {
      throw StateError(
        'Snapshot test injection requires an explicit isolated test file',
      );
    }
  }

  static void setPrincipalForTesting(String? userId) {
    _requireIsolatedTestStorage();
    _testPrincipalSet = true;
    _testPrincipal = userId;
  }

  static void setAuthorizerForTesting(
    bool Function(String, String?, String)? authorizer,
  ) {
    _requireIsolatedTestStorage();
    _testAuthorizer = authorizer;
  }

  static void setStorageFileForTesting(File? file) {
    if (const bool.fromEnvironment('dart.vm.product'))
      throw StateError('Test storage is unavailable in release');
    _testStoragePath = file?.absolute.path;
    instance._loaded = false;
    instance._cache.clear();
    if (file == null) {
      _testPrincipalSet = false;
      _testPrincipal = null;
      _testAuthorizer = null;
    }
  }

  static String? get currentAuthenticatedPrincipalId {
    try {
      final value = _testPrincipalSet
          ? _testPrincipal
          : _principalResolver?.call();
      return value == null || value.trim().isEmpty ? null : value.trim();
    } catch (_) {
      return null;
    }
  }

  static String? resolveCurrentPrincipalId([String? explicitUserId]) {
    final trusted = currentAuthenticatedPrincipalId;
    if (trusted == null) return null;
    if (explicitUserId != null && explicitUserId.trim() != trusted) return null;
    return trusted;
  }

  static bool _canAccess(
    String businessId,
    String? locationId,
    String reportType,
  ) {
    try {
      final check = _testAuthorizer ?? _businessAuthorizer;
      return currentAuthenticatedPrincipalId != null &&
          check != null &&
          check(businessId, normalizeSnapshotLocation(locationId), reportType);
    } catch (_) {
      return false;
    }
  }

  /// Creates a different store object, preserving only the configured disk path
  /// and auth providers. This is not a native application process restart.
  static void reconstructForTesting() {
    _requireIsolatedTestStorage();
    _instance = InsightsSnapshotStore._();
  }

  static File? _resolveStorageFile() {
    try {
      if (_testStoragePath != null) {
        final customFile = File(_testStoragePath!);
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
          return File('$appData\\ThreadStock\\insights_snapshots.json');
        }
      }

      final configDir = Directory('config');
      if (!configDir.existsSync()) {
        configDir.createSync(recursive: true);
      }
      return File('config/insights_snapshots.json');
    } catch (_) {
      try {
        final configDir = Directory('config');
        if (!configDir.existsSync()) {
          configDir.createSync(recursive: true);
        }
        return File('config/insights_snapshots.json');
      } catch (_) {
        return null;
      }
    }
  }

  void _ensureLoaded() {
    if (!_loaded) {
      _loadFromDisk();
    }
  }

  /// Decode a whole generation before trusting it as a backup. An invalid row
  /// invalidates the generation; expired (but structurally valid) rows are never
  /// served, and are pruned on the next successful save.
  Map<String, InsightsSnapshotRecord>? _readGeneration(File file) {
    try {
      if (!file.existsSync()) return null;
      final root = jsonDecode(file.readAsStringSync());
      if (root is! Map ||
          root['schemaVersion'] != currentSchemaVersion ||
          root['calculationVersion'] != currentCalculationVersion ||
          root['snapshots'] is! List)
        return null;
      final records = <String, InsightsSnapshotRecord>{};
      for (final row in root['snapshots']) {
        if (row is! Map<String, dynamic>) return null;
        final record = InsightsSnapshotRecord.fromJson(
          row,
          checkFreshness: false,
        );
        if (record == null) return null;
        final key = _keyFor(record);
        if (records.containsKey(key)) return null;
        records[key] = record;
      }
      return records;
    } catch (_) {
      return null;
    }
  }

  void _loadFromDisk() {
    _cache.clear();
    _loaded = true;
    final file = _resolveStorageFile();
    if (file == null) return;
    // Never recover an uncommitted .tmp or .bak.pending generation.
    for (final path in [
      file.path,
      '${file.path}.previous',
      '${file.path}.bak',
      '${file.path}.bak.previous',
    ]) {
      final records = _readGeneration(File(path));
      if (records != null) {
        _cache.addAll(records);
        return;
      }
    }
  }

  static void _failAt(SaveFailureStage stage) {
    if (simulateFailureStage == stage)
      throw FileSystemException(
        'Injected snapshot save failure: ${stage.name}',
      );
  }

  void _saveToDisk() {
    _failAt(SaveFailureStage.beforeWrite);
    final file = _resolveStorageFile();
    if (file == null)
      throw const FileSystemException('Snapshot storage is unavailable');
    final tmp = File('${file.path}.tmp');
    final backupPending = File('${file.path}.bak.pending');
    final backup = File('${file.path}.bak');
    final backupPrevious = File('${file.path}.bak.previous');
    final previous = File('${file.path}.previous');
    final encoded = jsonEncode({
      'schemaVersion': currentSchemaVersion,
      'calculationVersion': currentCalculationVersion,
      'snapshots': _cache.values.map((r) => r.toJson()).toList(),
    });
    tmp.writeAsStringSync(encoded, flush: true);
    if (_readGeneration(tmp) == null)
      throw const FormatException('Invalid snapshot staging generation');
    _failAt(SaveFailureStage.beforeBackup);

    // Staging writes may be interrupted. A known-good backup is never copied
    // over in place, and invalid main records never replace it.
    if (_readGeneration(file) != null) {
      final oldBytes = file.readAsBytesSync();
      if (simulateFailureStage == SaveFailureStage.duringBackup) {
        backupPending.writeAsBytesSync(
          oldBytes.take(oldBytes.length ~/ 2).toList(),
          flush: true,
        );
        _failAt(SaveFailureStage.duringBackup);
      }
      backupPending.writeAsBytesSync(oldBytes, flush: true);
      if (_readGeneration(backupPending) == null)
        throw const FormatException('Invalid staged backup');
      if (backup.existsSync()) {
        if (backupPrevious.existsSync()) backupPrevious.deleteSync();
        backup.renameSync(backupPrevious.path);
      }
      _failAt(SaveFailureStage.afterBackupRotation);
      backupPending.renameSync(backup.path);
    }
    _failAt(SaveFailureStage.beforeReplace);

    // Recoverable rename rotation, not a claim of cross-file atomicity or
    // power-loss durability. At the main-file gap, .previous/.bak survive.
    if (file.existsSync()) {
      if (previous.existsSync()) previous.deleteSync();
      file.renameSync(previous.path);
    }
    _failAt(SaveFailureStage.duringReplace);
    tmp.renameSync(file.path); // No copy fallback over the committed file.
    // Main rename is the commit point. No fallible operation follows it.
  }

  static String _keyFor(InsightsSnapshotRecord r) => _buildKey(
    userId: r.userId,
    businessId: r.businessId,
    locationId: r.locationId,
    reportType: r.reportType,
    filterCriteria: r.filterCriteria,
    periodStart: r.periodStart,
    periodEnd: r.periodEnd,
    timezone: r.timezone,
    calculationVersion: r.calculationVersion,
  );

  static String _buildKey({
    required String userId,
    required String businessId,
    String? locationId,
    required String reportType,
    String filterCriteria = 'all',
    DateTime? periodStart,
    DateTime? periodEnd,
    String? timezone,
    int calculationVersion = 1,
  }) {
    final normUser = userId.trim();
    final normBiz = businessId.trim();
    final normLoc =
        (locationId == null ||
            locationId.trim().isEmpty ||
            locationId.trim().toLowerCase() == 'all')
        ? 'all'
        : locationId.trim();
    final normReport = reportType.trim().toLowerCase();
    final normFilter = filterCriteria.trim().toLowerCase();
    final pStartStr = periodStart != null
        ? periodStart.toUtc().toIso8601String()
        : 'none';
    final pEndStr = periodEnd != null
        ? periodEnd.toUtc().toIso8601String()
        : 'none';
    final tzStr = timezone != null && timezone.trim().isNotEmpty
        ? timezone.trim()
        : 'none';

    return jsonEncode([
      normUser,
      normBiz,
      normLoc,
      normReport,
      normFilter,
      pStartStr,
      pEndStr,
      tzStr,
      calculationVersion,
    ]);
  }

  /// Saves a complete, validated report snapshot to durable disk storage.
  /// Strictly checks authenticated identity, business scoping, and unified invariant validation.
  /// Rolls back in-memory state if durable save fails.
  void saveSnapshot(InsightsSnapshotRecord snapshot) {
    _ensureLoaded();

    // 1. Resolve identity from trusted application auth context
    final authUid = currentAuthenticatedPrincipalId;
    if (authUid == null || authUid.isEmpty) {
      throw StateError(
        'Cannot persist snapshot without an authenticated principal',
      );
    }

    // 2. Authoritative check: snapshot.userId must match authenticated principal
    if (snapshot.userId.trim() != authUid) {
      throw StateError(
        'Snapshot principal (${snapshot.userId}) does not match authenticated user context ($authUid)',
      );
    }

    // 3. Multi-tenant and business scoping validation
    if (snapshot.businessId.trim().isEmpty) {
      throw StateError('Cannot persist snapshot without a valid businessId');
    }
    if (!_canAccess(
      snapshot.businessId,
      snapshot.locationId,
      snapshot.reportType,
    )) {
      throw StateError('Snapshot scope is not authorized');
    }

    // 4. Single unified invariant validation path before adding to memory or disk
    if (!InsightsSnapshotRecord.validateRecord(snapshot)) {
      throw ArgumentError('Snapshot record failed invariant validation');
    }

    final key = _buildKey(
      userId: snapshot.userId,
      businessId: snapshot.businessId,
      locationId: snapshot.locationId,
      reportType: snapshot.reportType,
      filterCriteria: snapshot.filterCriteria,
      periodStart: snapshot.periodStart,
      periodEnd: snapshot.periodEnd,
      timezone: snapshot.timezone,
      calculationVersion: snapshot.calculationVersion,
    );

    final previousCache = Map<String, InsightsSnapshotRecord>.from(_cache);
    _cache.removeWhere((_, r) => r.isExpired);
    // Copy the complete JSON tree so caller mutation cannot change memory after validation.
    _cache[key] = InsightsSnapshotRecord.fromJson(
      jsonDecode(jsonEncode(snapshot.toJson())) as Map<String, dynamic>,
    )!;

    try {
      _saveToDisk();
    } catch (e) {
      _cache.clear();
      _cache.addAll(previousCache);
      // A failed replacement may have rotated main to .previous. Re-read the
      // durable recovery generation so memory cannot claim an uncommitted save.
      _loaded = false;
      rethrow;
    }
  }

  /// Retrieves a snapshot, strictly validating:
  /// 1. Authenticated principal identity matching candidate's userId.
  /// 2. Non-empty caller businessId matching snapshot.
  /// 3. Matching normalized locationId.
  /// 4. Matching reportType and filterCriteria.
  /// 5. Matching period boundaries and timezone.
  /// 6. Schema and calculation version compatibility.
  /// 7. Freshness (rejecting expired snapshots past 24h of observation).
  /// 8. Authoritative coverage qualification (rejecting incomplete snapshots).
  /// 9. Single unified invariant validation path (checksum, nested rows, payload schema).
  InsightsSnapshotRecord? getSnapshot({
    required String businessId,
    String? locationId,
    required String reportType,
    String filterCriteria = 'all',
    DateTime? periodStart,
    DateTime? periodEnd,
    String? timezone,
    int calculationVersion = currentCalculationVersion,
    String? userId,
  }) {
    final effectiveBiz = businessId.trim();
    if (effectiveBiz.isEmpty) return null;

    // 1. Resolve identity from trusted authentication context and compare supplied ID
    final callerPrincipal = resolveCurrentPrincipalId(userId);
    if (callerPrincipal == null || callerPrincipal.isEmpty) {
      return null; // Reject unauthenticated access or mismatched caller ID
    }

    // 2. Business authorization check
    if (!_canAccess(effectiveBiz, locationId, reportType)) return null;

    _ensureLoaded();

    // 3. User ID is included in the storage key
    final key = _buildKey(
      userId: callerPrincipal,
      businessId: effectiveBiz,
      locationId: locationId,
      reportType: reportType,
      filterCriteria: filterCriteria,
      periodStart: periodStart,
      periodEnd: periodEnd,
      timezone: timezone,
      calculationVersion: calculationVersion,
    );

    final candidate = _cache[key];
    if (candidate == null) return null;

    // 4. Strict candidate principal match
    if (candidate.userId != callerPrincipal) {
      return null;
    }

    // 5. Strict multi-tenant security
    if (candidate.businessId != effectiveBiz) {
      return null;
    }

    // 6. Normalized location comparison
    final normReqLoc =
        (locationId == null ||
            locationId.trim().isEmpty ||
            locationId.trim().toLowerCase() == 'all')
        ? 'all'
        : locationId.trim();
    final normCandLoc =
        (candidate.locationId == null ||
            candidate.locationId!.trim().isEmpty ||
            candidate.locationId!.trim().toLowerCase() == 'all')
        ? 'all'
        : candidate.locationId!.trim();
    if (normReqLoc != normCandLoc) {
      return null;
    }

    // 7. Report type & filter match
    if (candidate.reportType != reportType.trim().toLowerCase()) return null;
    if (candidate.filterCriteria != filterCriteria.trim().toLowerCase())
      return null;

    // 8. Schema and calculation version check
    if (candidate.schemaVersion != currentSchemaVersion) return null;
    if (candidate.calculationVersion != calculationVersion) return null;

    // 9. Single unified invariant validation path for memory read
    if (!InsightsSnapshotRecord.validateRecord(candidate)) {
      _cache.remove(key);
      return null;
    }

    // 10. Freshness check: Expired snapshots (>24h) must remain unavailable
    if (candidate.isExpired) {
      _cache.remove(key);
      return null;
    }

    // 11. Coverage completeness check
    if (!candidate.isCoverageQualified) {
      return null;
    }

    return InsightsSnapshotRecord.fromJson(
      jsonDecode(jsonEncode(candidate.toJson())) as Map<String, dynamic>,
    );
  }

  /// Reloads this store from disk in the same process (not a native app restart).
  void simulateProcessRestart() {
    _loaded = false;
    _cache.clear();
    _loadFromDisk();
  }

  /// Resets only the explicitly configured test file. Never resolves or deletes
  /// the application's real snapshot file during a test reset.
  static void clearForTesting() {
    instance._cache.clear();
    instance._loaded = false;
    simulateFailureStage = SaveFailureStage.none;
    _testPrincipal = null;
    _testPrincipalSet = false;
    _testAuthorizer = null;
    final path = _testStoragePath;
    if (path == null) return;
    for (final suffix in [
      '',
      '.tmp',
      '.previous',
      '.bak',
      '.bak.pending',
      '.bak.previous',
    ]) {
      final file = File('$path$suffix');
      if (file.existsSync()) file.deleteSync();
    }
  }
}
