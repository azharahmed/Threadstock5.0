import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/ai_studio/data/demand_forecast_repository.dart';
import 'package:threadstock/features/insights/data/insights_repository.dart';
import 'package:threadstock/features/insights/data/insights_snapshot_access.dart';
import 'package:threadstock/features/insights/data/insights_snapshot_store.dart';
import 'package:threadstock/features/insights/domain/models/insights_models.dart';
import 'package:threadstock/features/insights/presentation/widgets/insights_state_widgets.dart';
import 'package:threadstock/features/insights/presentation/widgets/weekly_sales_summary_view.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/stock_ageing_repository.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';

const biz = '00000000-0000-0000-0000-000000000001';
const loc = '00000000-0000-0000-0000-000000000010';
const userA = 'offline-user-a';
const userB = 'offline-user-b';
void _authenticate(String id) {
  final user = User(
    id: id,
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-01-01T00:00:00Z',
  );
  AuthService.instance.setAuthenticatedForTesting(
    user: user,
    session: Session(
      accessToken: 'offline-test-session',
      tokenType: 'bearer',
      user: user,
      expiresIn: 3600,
    ),
  );
  AuthorizationService.instance.setPermissionsForTesting(
    isOwner: true,
    userId: id,
    businessId: biz,
  );
}

class _Auth extends Fake implements GoTrueClient {
  final String id;
  _Auth(this.id);
  @override
  User get currentUser => User(
    id: id,
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-01-01T00:00:00Z',
  );
  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _Client extends SupabaseClient {
  final _Auth fakeAuth;
  _Client(http.Client transport, {String user = userA})
    : fakeAuth = _Auth(user),
      super(
        'https://test.threadstock.local',
        'dummy_test_anon_key_for_hermetic_unit_tests_only',
        httpClient: transport,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
  @override
  GoTrueClient get auth => fakeAuth;
}

/// Every request terminates in this in-memory transport; no network fallback.
class _Backend {
  bool transient = false,
      denied = false,
      stockDenied = false,
      missingStock = false,
      incompleteChart = false,
      forgedChart = false;
  int? serverCap;
  final requests = <Uri>[];
  final DateTime now = DateTime.now().toUtc();
  late final _Client client = _Client(MockClient(_respond));
  late final products = List.generate(
    3,
    (i) => <String, dynamic>{
      'id': 'p$i',
      'name': 'Retail Shirt $i',
      'status': 'active',
      'category_id': 'c1',
      'created_at': now.subtract(const Duration(days: 150)).toIso8601String(),
    },
  );
  late final variants = List.generate(
    3,
    (i) => <String, dynamic>{
      'id': 'v$i',
      'product_id': 'p$i',
      'sku': 'SKU$i',
      'status': 'active',
      'cost_price_cents': 4000,
      'retail_price_cents': 10000,
      'created_at': now.subtract(const Duration(days: 150)).toIso8601String(),
    },
  );
  late final balances = List.generate(
    3,
    (i) => <String, dynamic>{
      'id': 'b$i',
      'location_id': loc,
      'variant_id': 'v$i',
      'available_qty': 10,
    },
  );
  late final List<Map<String, dynamic>> ledger = [
    for (var i = 0; i < 3; i++)
      {
        'id': 'receipt$i',
        'variant_id': 'v$i',
        'location_id': loc,
        'event_type': 'receipt',
        'quantity_delta': 30,
        'occurred_at': now
            .subtract(const Duration(days: 120))
            .toIso8601String(),
      },
    for (var i = 0; i < 14; i++)
      {
        'id': 'demand$i',
        'variant_id': 'v${i % 3}',
        'location_id': loc,
        'event_type': 'sale',
        'quantity_delta': -1,
        'occurred_at': now
            .subtract(Duration(days: 1 + i ~/ 2))
            .toIso8601String(),
      },
  ];
  late final List<Map<String, dynamic>> sales = [
    {
      'id': 'sale-1',
      'business_id': biz,
      'location_id': loc,
      'status': 'completed',
      'sale_number': 'TS-OFFLINE-1',
      'subtotal_minor': 20000,
      'tax_minor': 1000,
      'total_minor': 21000,
      'completed_at': now.toIso8601String(),
      'created_at': now.toIso8601String(),
      'sale_items': [
        {
          'id': 'line1',
          'sale_id': 'sale-1',
          'product_id': 'p0',
          'variant_id': 'v0',
          'quantity': 2,
          'unit_price_minor': 10000,
          'line_total_minor': 20000,
          'product_name_snapshot': 'Retail Shirt 0',
          'sku_snapshot': 'SKU0',
          'cost_price_minor': 4000,
        },
      ],
    },
  ];
  http.Response _json(
    dynamic data,
    http.Request r, {
    int status = 200,
    int? total,
  }) => http.Response(
    jsonEncode(data),
    status,
    request: r,
    headers: {
      'content-type': 'application/json',
      if (total != null) 'content-range': '0-${math.max(0, total - 1)}/$total',
    },
  );
  Future<http.Response> _respond(http.Request r) async {
    requests.add(r.url);
    final table = r.url.path.split('/').last;
    if (denied)
      return _json(
        {'message': 'permission denied', 'code': '42501'},
        r,
        status: 403,
      );
    if (stockDenied &&
        (table == 'products' ||
            table == 'inventory_balances' ||
            table == 'inventory_ledger' ||
            table == 'product_variants')) {
      return _json(
        {'message': 'permission denied', 'code': '42501'},
        r,
        status: 403,
      );
    }
    if (r.url.queryParameters['select'] == 'timezone')
      return _json({'timezone': 'UTC'}, r);
    if (transient)
      throw const SocketException('Offline test transport failure');
    if (r.url.path.contains('/rpc/')) {
      if (table == 'get_sales_overview_metrics' &&
          (incompleteChart || forgedChart)) {
        final today = DateTime.utc(now.year, now.month, now.day);
        return _json({
          'success': true,
          'today': {},
          'chart': List.generate(
            incompleteChart ? 6 : 7,
            (i) => {
              'fullDate': today
                  .subtract(Duration(days: 6 - i))
                  .toIso8601String()
                  .substring(0, 10),
              'date': 'day',
              'net_sales_minor': forgedChart ? 999 : (i == 6 ? 20000 : 0),
              'orders_count': i == 6 ? 1 : 0,
            },
          ),
        }, r);
      }
      return _json(
        {'message': 'not installed', 'code': 'PGRST202'},
        r,
        status: 404,
      );
    }
    if (missingStock && table == 'inventory_balances')
      throw const SocketException('Stock inputs unavailable');
    final List<Map<String, dynamic>> rows;
    switch (table) {
      case 'products':
        rows = products;
      case 'product_variants':
        rows = variants;
      case 'categories':
        rows = [
          {'id': 'c1', 'name': 'Shirts'},
        ];
      case 'locations':
        rows = [
          {
            'id': loc,
            'business_id': biz,
            'name': 'Test Store',
            'timezone': 'UTC',
            'location_type': 'store',
            'status': 'active',
          },
        ];
      case 'inventory_balances':
        rows = balances;
      case 'inventory_ledger':
        rows = ledger;
      case 'sales':
        rows = sales;
      case 'sale_returns':
        rows = [];
      default:
        throw StateError('Unexpected offline endpoint: $table');
    }
    final offset = int.tryParse(r.url.queryParameters['offset'] ?? '') ?? 0;
    final limit =
        int.tryParse(r.url.queryParameters['limit'] ?? '') ?? rows.length;
    final cap = serverCap == null ? limit : math.min(limit, serverCap!);
    return _json(
      offset >= rows.length
          ? []
          : rows.sublist(offset, math.min(rows.length, offset + cap)),
      r,
      total: rows.length,
    );
  }
}

InsightsSnapshotRecord _weekly({
  String user = userA,
  int revenue = 12000,
  DateTime? observed,
  bool qualified = true,
}) {
  final at = observed ?? DateTime.now().toUtc();
  final end = DateTime.utc(at.year, at.month, at.day);
  final start = end.subtract(const Duration(days: 6));
  final payload = WeeklySalesSummaryModel(
    startDate: start,
    endDate: end,
    locationId: loc,
    locationName: 'Test Store',
    netRevenueMinor: revenue,
    unitsSold: 2,
    ordersCount: 1,
    averageOrderValueMinor: revenue,
    onHandUnits: 30,
    dailyBars: List.generate(
      7,
      (i) => WeeklyDailyBar(
        day: 'Day $i',
        dateIso: start
            .add(Duration(days: i))
            .toIso8601String()
            .substring(0, 10),
        netSalesMinor: i == 6 ? revenue : 0,
        ordersCount: i == 6 ? 1 : 0,
        fraction: 1,
        isPeak: i == 6,
      ),
    ),
    topStyles: const [],
    hasData: true,
    reportReference: 'TS-REP-OFFLINE',
    generatedAt: at,
    timezoneOffset: Duration.zero,
    isCoverageQualified: qualified,
  ).toJson();
  return InsightsSnapshotRecord.create(
    userId: user,
    businessId: biz,
    locationId: loc,
    reportType: 'weekly_sales',
    periodStart: start,
    periodEnd: end,
    timezone: '0',
    sourceObservedAt: at,
    createdAt: at,
    isCoverageQualified: qualified,
    payload: payload,
  );
}

InsightsSnapshotRecord? _readWeekly(
  InsightsSnapshotRecord r, {
  String? user,
  String? business,
  String? timezone,
}) => InsightsSnapshotStore.instance.getSnapshot(
  businessId: business ?? r.businessId,
  locationId: r.locationId,
  reportType: r.reportType,
  filterCriteria: r.filterCriteria,
  periodStart: r.periodStart,
  periodEnd: r.periodEnd,
  timezone: timezone ?? r.timezone,
  userId: user,
);
Map<String, dynamic> _clone(Map<String, dynamic> j) =>
    jsonDecode(jsonEncode(j)) as Map<String, dynamic>;
void _resign(Map<String, dynamic> j) {
  final content = {...j}..remove('checksum');
  j['checksum'] = InsightsSnapshotRecord.computeChecksum(content);
}

InsightsSnapshotRecord _unchecked(Map<String, dynamic> j) =>
    InsightsSnapshotRecord(
      userId: j['userId'],
      businessId: j['businessId'],
      locationId: j['locationId'],
      reportType: j['reportType'],
      filterCriteria: j['filterCriteria'],
      periodStart: j['periodStart'] == null
          ? null
          : DateTime.parse(j['periodStart']),
      periodEnd: j['periodEnd'] == null ? null : DateTime.parse(j['periodEnd']),
      timezone: j['timezone'],
      sourceObservedAt: DateTime.parse(j['sourceObservedAt']),
      createdAt: DateTime.parse(j['createdAt']),
      expiresAt: DateTime.parse(j['expiresAt']),
      schemaVersion: j['schemaVersion'],
      calculationVersion: j['calculationVersion'],
      isCoverageQualified: j['isCoverageQualified'],
      checksum: j['checksum'],
      payload: j['payload'],
    );
void _writeGeneration(File f, Map<String, dynamic> j) => f.writeAsStringSync(
  jsonEncode({
    'schemaVersion': InsightsSnapshotStore.currentSchemaVersion,
    'calculationVersion': InsightsSnapshotStore.currentCalculationVersion,
    'snapshots': [j],
  }),
  flush: true,
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  late Directory temp;
  late File file;
  final projectRoot = Directory.current.path;
  setUp(() {
    InsightsSnapshotStore.clearForTesting();
    temp = Directory.systemTemp.createTempSync('insights-bounded-');
    file = File('${temp.path}/snapshots.json');
    Directory.current = temp;
    InsightsSnapshotStore.setStorageFileForTesting(file);
    InsightsRepository.clearForTesting();
    StockAgeingRepository.clearCacheForTesting();
    LocationRepository.clearLocalState();
    SalesRepository.clearLocalRecordsForTesting();
    AuthService.instance.resetForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(biz);
    CurrentBusinessService.instance.setSelectedLocation(loc);
    _authenticate(userA);
    bindInsightsSnapshotAccess();
  });
  tearDown(() {
    InsightsSnapshotStore.clearForTesting();
    InsightsSnapshotStore.setStorageFileForTesting(null);
    InsightsRepository.instance.setClientForTesting(null);
    SalesRepository.instance.setClientForTesting(null);
    DemandForecastRepository.setClientForTesting(null);
    AuthService.instance.resetForTesting();
    CurrentBusinessService.instance.clear();
    AuthorizationService.instance.resetForTesting();
    Directory.current = projectRoot;
    if (temp.existsSync())
      temp.deleteSync(recursive: true); // Only this test's temporary directory.
  });
  group('Trusted principal and existing authorization', () {
    test('B cannot supply A identity for lookup or save', () {
      final r = _weekly();
      InsightsSnapshotStore.instance.saveSnapshot(r);
      _authenticate(userB);
      expect(InsightsSnapshotStore.resolveCurrentPrincipalId(userA), isNull);
      expect(_readWeekly(r, user: userA), isNull);
      expect(
        () => InsightsSnapshotStore.instance.saveSnapshot(r),
        throwsStateError,
      );
    });
    test('Signed-out caller cannot supply A identity', () {
      final r = _weekly();
      InsightsSnapshotStore.instance.saveSnapshot(r);
      AuthService.instance.setUnauthenticatedForTesting();
      expect(InsightsSnapshotStore.resolveCurrentPrincipalId(userA), isNull);
      expect(_readWeekly(r, user: userA), isNull);
      expect(
        () => InsightsSnapshotStore.instance.saveSnapshot(r),
        throwsStateError,
      );
    });
    test(
      'Two authorized users retain same business report independently on disk',
      () {
        final a = _weekly();
        InsightsSnapshotStore.instance.saveSnapshot(a);
        _authenticate(userB);
        final b = _weekly(user: userB, revenue: 24000);
        InsightsSnapshotStore.instance.saveSnapshot(b);
        InsightsSnapshotStore.reconstructForTesting();
        expect(_readWeekly(b)!.payload['netRevenueMinor'], 24000);
        _authenticate(userA);
        expect(_readWeekly(a)!.payload['netRevenueMinor'], 12000);
        expect(
          (jsonDecode(file.readAsStringSync())['snapshots'] as List).length,
          2,
        );
      },
    );
    test('Known business access removal rejects cached reads and writes', () {
      final r = _weekly();
      InsightsSnapshotStore.instance.saveSnapshot(r);
      AuthorizationService.instance.clear();
      expect(_readWeekly(r), isNull);
      expect(
        () => InsightsSnapshotStore.instance.saveSnapshot(r),
        throwsStateError,
      );
    });
    test('Known location assignment removal rejects cached data', () {
      AuthorizationService.instance.setPermissionsForTesting(
        permissions: {'insights.view'},
        locationScope: 'selected',
        assignedLocationIds: {loc},
      );
      final r = _weekly();
      InsightsSnapshotStore.instance.saveSnapshot(r);
      AuthorizationService.instance.setPermissionsForTesting(
        permissions: {'insights.view'},
        locationScope: 'selected',
        assignedLocationIds: {'other-location'},
      );
      expect(_readWeekly(r), isNull);
    });
    test('Selected-location role cannot read whole-business cache', () {
      final now = DateTime.now().toUtc();
      final r = InsightsSnapshotRecord.create(
        userId: userA,
        businessId: biz,
        reportType: 'dead_stock',
        sourceObservedAt: now,
        createdAt: now,
        isCoverageQualified: true,
        payload: {'totalUnits': 0, 'items': []},
      );
      InsightsSnapshotStore.instance.saveSnapshot(r);
      AuthorizationService.instance.setPermissionsForTesting(
        permissions: {'inventory.view'},
        locationScope: 'selected',
        assignedLocationIds: {loc},
      );
      expect(
        InsightsSnapshotStore.instance.getSnapshot(
          businessId: biz,
          reportType: 'dead_stock',
        ),
        isNull,
      );
    });
    test('Missing or changed business context cannot retrieve cache', () {
      final r = _weekly();
      InsightsSnapshotStore.instance.saveSnapshot(r);
      expect(_readWeekly(r, business: ''), isNull);
      CurrentBusinessService.instance.setCurrentBusinessId('other');
      expect(_readWeekly(r), isNull);
    });
    test('Unvalidated cached session cannot authorize cache access', () {
      final r = _weekly();
      InsightsSnapshotStore.instance.saveSnapshot(r);
      AuthService.instance.setCachedSessionForTesting(
        user: AuthService.instance.currentUser,
        session: AuthService.instance.currentSession,
        status: AuthStatus.networkUnavailable,
      );
      expect(_readWeekly(r), isNull);
    });
    test('Validated unexpired session survives transient auth failure', () {
      final r = _weekly();
      InsightsSnapshotStore.instance.saveSnapshot(r);
      AuthService.instance.handleAuthStreamErrorForTesting(
        const SocketException('network unavailable'),
      );
      expect(_readWeekly(r), isNotNull);
    });
  });
  group('One validation contract', () {
    final defects = <String, void Function(Map<String, dynamic>)>{
      'schema version': (j) => j['schemaVersion'] = 999,
      'calculation version': (j) => j['calculationVersion'] = 999,
      'unsupported report': (j) => j['reportType'] = 'unsupported',
      'future observation': (j) => j['sourceObservedAt'] = DateTime.now()
          .toUtc()
          .add(const Duration(days: 2))
          .toIso8601String(),
      'inverted period': (j) => j['periodEnd'] = DateTime.parse(
        j['periodStart'],
      ).subtract(const Duration(days: 1)).toIso8601String(),
      'missing timezone': (j) => j['timezone'] = null,
      'unsupported timezone': (j) => j['timezone'] = 'fictional/zone',
      'wrong payload location': (j) =>
          j['payload']['locationId'] = 'wrong-location',
      'missing financial metric': (j) => j['payload'].remove('netRevenueMinor'),
      'nested row type': (j) => j['payload']['dailyBars'][1] = 'invalid-row',
      'nested numeric type': (j) =>
          j['payload']['dailyBars'][1]['netSalesMinor'] = '100',
      'malformed generated date': (j) =>
          j['payload']['generatedAt'] = 'yesterday',
      'duplicate report day': (j) => j['payload']['dailyBars'][1]['dateIso'] =
          j['payload']['dailyBars'][0]['dateIso'],
      'coverage disagrees with payload': (j) =>
          j['isCoverageQualified'] = false,
    };
    for (final defect in defects.entries) {
      test(
        '${defect.key} independently fails save and disk read with valid checksum',
        () {
          final valid = _weekly();
          expect(
            InsightsSnapshotRecord.fromJson(valid.toJson()),
            isNotNull,
            reason: 'Otherwise valid control fixture',
          );
          final bad = _clone(valid.toJson());
          defect.value(bad);
          _resign(bad);
          expect(InsightsSnapshotRecord.fromJson(bad), isNull);
          expect(
            () => InsightsSnapshotStore.instance.saveSnapshot(_unchecked(bad)),
            throwsArgumentError,
          );
          _writeGeneration(file, bad);
          InsightsSnapshotStore.reconstructForTesting();
          expect(_readWeekly(valid), isNull);
        },
      );
    }
    for (final field in [
      'periodStart',
      'periodEnd',
      'sourceObservedAt',
      'createdAt',
      'expiresAt',
    ]) {
      test(
        'Malformed $field is rejected rather than replaced with null or now',
        () {
          final valid = _weekly();
          expect(InsightsSnapshotRecord.fromJson(valid.toJson()), isNotNull);
          final bad = _clone(valid.toJson());
          bad[field] = '2026-02-31T00:00:00Z';
          _resign(bad);
          expect(InsightsSnapshotRecord.fromJson(bad), isNull);
        },
      );
    }
    test('Checksum binds payload and coverage metadata', () {
      final r = _weekly();
      final bad = _clone(r.toJson());
      bad['payload']['netRevenueMinor'] = 777;
      expect(InsightsSnapshotRecord.fromJson(bad), isNull);
      final coverage = _clone(r.toJson());
      coverage['isCoverageQualified'] = false;
      coverage['payload']['isCoverageQualified'] = false;
      expect(InsightsSnapshotRecord.fromJson(coverage), isNull);
    });
    test('Expired observation rejected at save and disk read', () {
      final r = _weekly(
        observed: DateTime.now().toUtc().subtract(const Duration(hours: 25)),
      );
      expect(
        () => InsightsSnapshotStore.instance.saveSnapshot(r),
        throwsArgumentError,
      );
      _writeGeneration(file, r.toJson());
      InsightsSnapshotStore.reconstructForTesting();
      expect(_readWeekly(r), isNull);
    });
    test('Expiry cannot extend original observation beyond 24 hours', () {
      final r = _weekly();
      final bad = _clone(r.toJson());
      bad['expiresAt'] = r.sourceObservedAt
          .add(const Duration(hours: 25))
          .toIso8601String();
      _resign(bad);
      expect(InsightsSnapshotRecord.fromJson(bad), isNull);
    });
    test(
      'Memory reads enforce the same expiry boundary as disk reads',
      () async {
        final r = _weekly();
        final json = _clone(r.toJson());
        json['expiresAt'] = DateTime.now()
            .toUtc()
            .add(const Duration(seconds: 3))
            .toIso8601String();
        _resign(json);
        final shortLived = _unchecked(json);
        InsightsSnapshotStore.instance.saveSnapshot(shortLived);
        expect(_readWeekly(shortLived), isNotNull);
        await Future<void>.delayed(const Duration(milliseconds: 3150));
        expect(_readWeekly(shortLived), isNull);
        InsightsSnapshotStore.reconstructForTesting();
        expect(_readWeekly(shortLived), isNull);
      },
    );
    test(
      'Repeated memory reads preserve observation and creation timestamps',
      () {
        final r = _weekly(
          observed: DateTime.now().toUtc().subtract(const Duration(hours: 2)),
        );
        InsightsSnapshotStore.instance.saveSnapshot(r);
        for (var i = 0; i < 3; i++) {
          final read = _readWeekly(r)!;
          expect(read.sourceObservedAt, r.sourceObservedAt);
          expect(read.createdAt, r.createdAt);
          expect(read.expiresAt, r.expiresAt);
        }
      },
    );
    test(
      'Caller and returned-map mutations cannot poison validated memory data',
      () {
        final r = _weekly();
        InsightsSnapshotStore.instance.saveSnapshot(r);
        r.payload['netRevenueMinor'] = 'invalid';
        final read = _readWeekly(r)!;
        read.payload['dailyBars'][0] = 'invalid';
        expect(_readWeekly(r)!.payload['netRevenueMinor'], 12000);
        expect(_readWeekly(r)!.payload['dailyBars'][0], isA<Map>());
      },
    );
    test('Exact timezone and period are part of memory lookup identity', () {
      final r = _weekly();
      InsightsSnapshotStore.instance.saveSnapshot(r);
      expect(_readWeekly(r, timezone: '330'), isNull);
      expect(
        InsightsSnapshotStore.instance.getSnapshot(
          businessId: biz,
          locationId: loc,
          reportType: 'weekly_sales',
          periodStart: r.periodStart!.subtract(const Duration(days: 1)),
          periodEnd: r.periodEnd,
          timezone: '0',
        ),
        isNull,
      );
    });
    test(
      'Negative net revenue and average order value survive disk reconstruction',
      () {
        final r = _weekly(revenue: -12000);
        InsightsSnapshotStore.instance.saveSnapshot(r);
        InsightsSnapshotStore.reconstructForTesting();
        final restored = WeeklySalesSummaryModel.fromJson(
          _readWeekly(r)!.payload,
        );
        expect(restored.netRevenueMinor, -12000);
        expect(restored.averageOrderValueMinor, -12000);
      },
    );
    test(
      'Model restoration rejects malformed nested row rather than silently dropping it',
      () {
        final p = _clone(_weekly().payload);
        p['dailyBars'].add('bad');
        expect(
          () => WeeklySalesSummaryModel.fromJson(p),
          throwsFormatException,
        );
      },
    );
  });
  test(
    'Restoration labels the original observation even when disk creation was later',
    () async {
      final original = _weekly(
        observed: DateTime.now().toUtc().subtract(const Duration(hours: 2)),
      );
      final json = _clone(original.toJson());
      json['createdAt'] = DateTime.now().toUtc().toIso8601String();
      _resign(json);
      InsightsSnapshotStore.instance.saveSnapshot(_unchecked(json));
      InsightsSnapshotStore.reconstructForTesting();
      final failure = _Client(
        MockClient(
          (_) async => throw StateError('Transient unavailable report service'),
        ),
      );
      SalesRepository.instance.setClientForTesting(failure);
      final restored = await InsightsRepository(client: failure)
          .getWeeklySalesSummary(
            businessId: biz,
            locationId: loc,
            referenceDate: original.sourceObservedAt,
            timezoneOffset: Duration.zero,
          );
      expect(restored.cachedAt, original.sourceObservedAt);
      expect(restored.cachedAt, isNot(DateTime.parse(json['createdAt'])));
    },
  );
  test('Malformed ISO timezone offsets are rejected', () {
    final valid = _weekly();
    expect(InsightsSnapshotRecord.fromJson(valid.toJson()), isNotNull);
    final bad = _clone(valid.toJson());
    bad['periodStart'] = '2026-10-20T00:00:00+99:99';
    _resign(bad);
    expect(InsightsSnapshotRecord.fromJson(bad), isNull);
  });
  group('Recoverable generations and staged failures', () {
    for (final stage in SaveFailureStage.values.where(
      (s) => s != SaveFailureStage.none,
    )) {
      test(
        'Failure at ${stage.name} preserves last committed disk and memory state',
        () {
          final original = _weekly();
          InsightsSnapshotStore.instance.saveSnapshot(original);
          InsightsSnapshotStore.simulateFailureStage = stage;
          expect(
            () => InsightsSnapshotStore.instance.saveSnapshot(
              _weekly(revenue: 24000),
            ),
            throwsA(isA<FileSystemException>()),
          );
          InsightsSnapshotStore.simulateFailureStage = SaveFailureStage.none;
          expect(_readWeekly(original)!.payload['netRevenueMinor'], 12000);
          final old = InsightsSnapshotStore.instance;
          InsightsSnapshotStore.reconstructForTesting();
          expect(identical(old, InsightsSnapshotStore.instance), isFalse);
          expect(_readWeekly(original)!.payload['netRevenueMinor'], 12000);
        },
      );
    }
    test('Invalid main rows cannot overwrite known-good backup', () {
      final first = _weekly();
      InsightsSnapshotStore.instance.saveSnapshot(first);
      InsightsSnapshotStore.instance.saveSnapshot(_weekly(revenue: 24000));
      final backup = File('${file.path}.bak');
      final bytes = backup.readAsBytesSync();
      final bad = _clone(first.toJson());
      bad['payload']['dailyBars'][0] = 'bad';
      _resign(bad);
      _writeGeneration(file, bad);
      InsightsSnapshotStore.reconstructForTesting();
      InsightsSnapshotStore.simulateFailureStage =
          SaveFailureStage.beforeReplace;
      expect(
        () => InsightsSnapshotStore.instance.saveSnapshot(
          _weekly(revenue: 36000),
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(backup.readAsBytesSync(), bytes);
      InsightsSnapshotStore.simulateFailureStage = SaveFailureStage.none;
      InsightsSnapshotStore.reconstructForTesting();
      expect(_readWeekly(first)!.payload['netRevenueMinor'], 12000);
    });
    test(
      'Corrupt main and uncommitted staging data recover validated previous generation',
      () {
        final first = _weekly();
        InsightsSnapshotStore.instance.saveSnapshot(first);
        InsightsSnapshotStore.instance.saveSnapshot(_weekly(revenue: 24000));
        file.writeAsStringSync('{interrupted');
        File('${file.path}.tmp').writeAsStringSync('{partial');
        InsightsSnapshotStore.reconstructForTesting();
        expect(_readWeekly(first)!.payload['netRevenueMinor'], 12000);
      },
    );
    test(
      'Independent Dart processes recover interruption after main rename',
      () async {
        final dart = File('C:/flutter/bin/cache/dart-sdk/bin/dart.exe').existsSync()
            ? 'C:/flutter/bin/cache/dart-sdk/bin/dart.exe'
            : (Platform.resolvedExecutable.contains('dart')
                ? Platform.resolvedExecutable
                : 'dart');
        Future<ProcessResult> worker(String command, {bool fail = false}) =>
            Process.run(dart, [
              'run',
              'test/insights_stage4_cross_process_worker.dart',
              command,
              '--storage-path',
              file.path,
              '--user-id',
              userA,
              '--business-id',
              biz,
              '--location-id',
              loc,
              '--report-type',
              'dead_stock',
              if (command == 'write') ...[
                '--payload',
                jsonEncode({'totalUnits': 0, 'items': []}),
              ],
              if (fail) ...['--failure-stage', 'duringReplace'],
            ], workingDirectory: projectRoot);
        final write = await worker('write');
        expect(write.exitCode, 0, reason: '${write.stderr}');
        final before = jsonDecode(write.stdout as String) as Map;
        final interrupted = await worker('write', fail: true);
        expect(interrupted.exitCode, isNot(0));
        expect(
          file.existsSync(),
          isFalse,
          reason: 'Injected failure is after main rename',
        );
        expect(File('${file.path}.previous').existsSync(), isTrue);
        final read = await worker('read');
        expect(read.exitCode, 0, reason: '${read.stderr}');
        final after = jsonDecode(read.stdout as String) as Map;
        expect(after['pid'], isNot(before['pid']));
        expect(after['record'], before['record']);
      },
    );
  });
  group('Nested payload contracts across every supported report', () {
    for (final report in [
      'location_comparison',
      'profitability',
      'dead_stock',
      'demand_forecast',
    ]) {
      test(
        '$report rejects an independently malformed nested field with a valid checksum',
        () async {
          final backend = _Backend();
          SalesRepository.instance.setClientForTesting(backend.client);
          final repo = InsightsRepository(client: backend.client);
          switch (report) {
            case 'location_comparison':
              await repo.getLocationComparison(
                businessId: biz,
                period: 'Past 7 Days',
                referenceDate: backend.now,
                timezoneOffset: Duration.zero,
              );
            case 'profitability':
              await repo.getProfitabilityAnalysis(
                businessId: biz,
                locationId: loc,
                period: 'Past 7 Days',
                referenceDate: backend.now,
                timezoneOffset: Duration.zero,
              );
            case 'dead_stock':
              await StockAgeingRepository(
                client: backend.client,
              ).loadStockAgeing(businessId: biz, locationId: loc);
            case 'demand_forecast':
              await DemandForecastRepository(
                client: backend.client,
              ).loadDemandForecast(
                businessId: biz,
                locationId: loc,
                referenceDate: backend.now,
              );
          }
          final rows = jsonDecode(file.readAsStringSync())['snapshots'] as List;
          final good = Map<String, dynamic>.from(
            rows.where((r) => r['reportType'] == report).single,
          );
          expect(
            InsightsSnapshotRecord.fromJson(good),
            isNotNull,
            reason: 'Valid production control fixture',
          );
          final bad = _clone(good);
          switch (report) {
            case 'location_comparison':
              bad['payload']['locations'][0]['stockUnits'] = 'ten';
            case 'profitability':
              bad['payload']['productBreakdown'][0]['costMinor'] = 'unknown';
            case 'dead_stock':
              bad['payload']['items'][0]['qty'] = 'ten';
            case 'demand_forecast':
              bad['payload']['productsRequiringAttention'][0]['currentStock'] =
                  10;
          }
          _resign(bad);
          expect(InsightsSnapshotRecord.fromJson(bad), isNull);
          expect(
            () => InsightsSnapshotStore.instance.saveSnapshot(_unchecked(bad)),
            throwsArgumentError,
          );
        },
      );
    }
    test(
      'Negative profitability revenue cost reversal units and margin remain valid',
      () async {
        final backend = _Backend();
        await InsightsRepository(
          client: backend.client,
        ).getProfitabilityAnalysis(
          businessId: biz,
          locationId: loc,
          period: 'Past 7 Days',
          referenceDate: backend.now,
          timezoneOffset: Duration.zero,
        );
        final good = Map<String, dynamic>.from(
          (jsonDecode(file.readAsStringSync())['snapshots'] as List)
              .where((r) => r['reportType'] == 'profitability')
              .single,
        );
        expect(InsightsSnapshotRecord.fromJson(good), isNotNull);
        good['payload']['netRevenueMinor'] = -12000;
        good['payload']['cogsMinor'] = -6000;
        good['payload']['grossProfitMinor'] = -6000;
        good['payload']['marginPercentage'] = -50.0;
        good['payload']['productBreakdown'][0]['unitsSold'] = -2;
        good['payload']['productBreakdown'][0]['revenueMinor'] = -12000;
        good['payload']['productBreakdown'][0]['costMinor'] = -6000;
        _resign(good);
        expect(InsightsSnapshotRecord.fromJson(good), isNotNull);
        InsightsSnapshotStore.instance.saveSnapshot(_unchecked(good));
      },
    );
    test(
      'Malformed derived dead-stock rows are rejected before model defaults',
      () async {
        final backend = _Backend();
        backend.ledger.removeWhere((r) => r['event_type'] == 'sale');
        final analysis = await InsightsRepository(
          client: backend.client,
        ).getDeadStockAnalysis(businessId: biz, locationId: loc);
        final payload = _clone(analysis.toJson());
        expect(payload['stagnantItems'], isNotEmpty);
        expect(() => DeadStockAnalysisModel.fromJson(payload), returnsNormally);
        payload['stagnantItems'][0]['inactivityDays'] = 'unknown';
        expect(
          () => DeadStockAnalysisModel.fromJson(payload),
          throwsFormatException,
        );
      },
    );
  });
  group('Production fetch and restoration through mock transport', () {
    test(
      'Weekly fetch derives qualification without manual coverage grant',
      () async {
        final backend = _Backend();
        SalesRepository.instance.setClientForTesting(backend.client);
        final result = await InsightsRepository(
          client: backend.client,
        ).getWeeklySalesSummary(businessId: biz, locationId: loc);
        expect(result.netRevenueMinor, 20000);
        expect(result.isCoverageQualified, isTrue);
        expect(InsightsRepository.isOfflineCoverageVerified(biz), isFalse);
        expect(file.existsSync(), isTrue);
        final saved = (jsonDecode(file.readAsStringSync())['snapshots'] as List)
            .where((r) => r['reportType'] == 'weekly_sales')
            .single;
        expect(saved['isCoverageQualified'], isTrue);
        expect(saved['payload']['isCoverageQualified'], isTrue);
        expect(saved['payload']['netRevenueMinor'], result.netRevenueMinor);
      },
    );
    for (final failure in [
      'missing stock',
      'incomplete daily inputs',
      'successful but inconsistent metrics',
    ]) {
      test('$failure cannot qualify weekly snapshot', () async {
        final backend = _Backend();
        backend.missingStock = failure == 'missing stock';
        backend.incompleteChart = failure == 'incomplete daily inputs';
        backend.forgedChart = failure == 'successful but inconsistent metrics';
        SalesRepository.instance.setClientForTesting(backend.client);
        final result = await InsightsRepository(
          client: backend.client,
        ).getWeeklySalesSummary(businessId: biz, locationId: loc);
        expect(result.isCoverageQualified, isFalse);
        if (file.existsSync()) {
          for (final row in jsonDecode(file.readAsStringSync())['snapshots']) {
            if (row['reportType'] == 'weekly_sales')
              expect(row['isCoverageQualified'], isFalse);
          }
        }
      });
    }
    test(
      'Truncated sales input cannot be marked complete even with seven generated bars',
      () async {
        final backend = _Backend();
        backend.sales[0].remove('subtotal_minor');
        SalesRepository.instance.setClientForTesting(backend.client);
        await expectLater(
          InsightsRepository(
            client: backend.client,
          ).getWeeklySalesSummary(businessId: biz, locationId: loc),
          throwsStateError,
        );
        if (file.existsSync())
          expect(
            (jsonDecode(file.readAsStringSync())['snapshots'] as List).where(
              (r) => r['reportType'] == 'weekly_sales',
            ),
            isEmpty,
          );
      },
    );
    test(
      'Server-capped sales pages are followed and incomplete aggregate cannot qualify',
      () async {
        final backend = _Backend();
        final base = _clone(backend.sales.single);
        for (var i = 1; i < 3; i++) {
          final sale = _clone(base);
          sale['id'] = 'sale-${i + 1}';
          backend.sales.add(sale);
        }
        backend.serverCap = 2;
        SalesRepository.instance.setClientForTesting(backend.client);
        final report = await InsightsRepository(
          client: backend.client,
        ).getWeeklySalesSummary(businessId: biz, locationId: loc);
        expect(report.isCoverageQualified, isFalse);
        expect(
          backend.requests.any(
            (u) =>
                u.path.endsWith('/sales') && u.queryParameters['offset'] == '2',
          ),
          isTrue,
        );
      },
    );
    test('Verified empty report differs from missing source inputs', () async {
      final backend = _Backend();
      backend.products.clear();
      backend.sales.clear();
      SalesRepository.instance.setClientForTesting(backend.client);
      final report = await InsightsRepository(
        client: backend.client,
      ).getWeeklySalesSummary(businessId: biz, locationId: loc);
      expect(report.hasData, isFalse);
      expect(report.isCoverageQualified, isTrue);
      expect(report.netRevenueMinor, 0);
    });
    test(
      'Stock-ageing production fetch restores through new store and repository',
      () async {
        final backend = _Backend();
        final first = await StockAgeingRepository(
          client: backend.client,
        ).loadStockAgeing(businessId: biz, locationId: loc);
        expect(first.totalUnits, 30);
        expect(file.existsSync(), isTrue);
        final observed =
            (jsonDecode(file.readAsStringSync())['snapshots'] as List)
                .single['sourceObservedAt'];
        StockAgeingRepository.clearMemoryCacheOnlyForTesting();
        InsightsSnapshotStore.reconstructForTesting();
        backend.transient = true;
        final restored = await StockAgeingRepository(
          client: backend.client,
        ).loadStockAgeing(businessId: biz, locationId: loc);
        expect(restored.totalUnits, first.totalUnits);
        expect(restored.cachedAt, DateTime.parse(observed));
        expect(restored.isUnavailable, isFalse);
        expect(restored.items.first.variantId, first.items.first.variantId);
      },
    );
    test(
      'Forecast production fetch restores string-valued rows and readiness',
      () async {
        final backend = _Backend();
        final first = await DemandForecastRepository(client: backend.client)
            .loadDemandForecast(
              businessId: biz,
              locationId: loc,
              referenceDate: backend.now,
            );
        expect(first.isReady, isTrue);
        expect(first.productsCount, 3);
        expect(first.demandObservationsCount, 14);
        expect(first.distinctDaysCount, 7);
        expect(file.existsSync(), isTrue);
        InsightsSnapshotStore.reconstructForTesting();
        backend.transient = true;
        final restored = await DemandForecastRepository(client: backend.client)
            .loadDemandForecast(
              businessId: biz,
              locationId: loc,
              referenceDate: backend.now,
            );
        expect(restored.isReady, isTrue);
        expect(restored.cachedAt, isNotNull);
        expect(
          restored.productsRequiringAttention.first.toJson(),
          first.productsRequiringAttention.first.toJson(),
        );
      },
    );
    for (final report in ['location_comparison', 'profitability']) {
      test(
        '$report production fetch survives repository and store reconstruction',
        () async {
          final backend = _Backend();
          SalesRepository.instance.setClientForTesting(backend.client);
          final repo = InsightsRepository(client: backend.client);
          final Object first = report == 'location_comparison'
              ? await repo.getLocationComparison(
                  businessId: biz,
                  period: 'Past 7 Days',
                  referenceDate: backend.now,
                  timezoneOffset: Duration.zero,
                )
              : await repo.getProfitabilityAnalysis(
                  businessId: biz,
                  locationId: loc,
                  period: 'Past 7 Days',
                  referenceDate: backend.now,
                  timezoneOffset: Duration.zero,
                );
          expect(file.existsSync(), isTrue);
          InsightsSnapshotStore.reconstructForTesting();
          backend.transient = true;
          final fresh = InsightsRepository(client: backend.client);
          if (first is LocationComparisonModel) {
            final restored = await fresh.getLocationComparison(
              businessId: biz,
              period: 'Past 7 Days',
              referenceDate: backend.now,
              timezoneOffset: Duration.zero,
            );
            expect(restored.cachedAt, isNotNull);
            expect(
              restored.locations.first.revenueMinor,
              first.locations.first.revenueMinor,
            );
          } else {
            final restored = await fresh.getProfitabilityAnalysis(
              businessId: biz,
              locationId: loc,
              period: 'Past 7 Days',
              referenceDate: backend.now,
              timezoneOffset: Duration.zero,
            );
            expect(restored.cachedAt, isNotNull);
            expect(
              restored.netRevenueMinor,
              (first as ProfitabilityAnalysisModel).netRevenueMinor,
            );
          }
        },
      );
    }
    test('Permission rejection cannot restore a qualified snapshot', () async {
      final backend = _Backend();
      SalesRepository.instance.setClientForTesting(backend.client);
      await InsightsRepository(
        client: backend.client,
      ).getWeeklySalesSummary(businessId: biz, locationId: loc);
      expect(file.existsSync(), isTrue);
      backend.denied = true;
      await expectLater(
        InsightsRepository(
          client: backend.client,
        ).getWeeklySalesSummary(businessId: biz, locationId: loc),
        throwsA(anything),
      );
    });
    test(
      'Weekly fallback preserves requested timezone and rejects mismatched UTC snapshot',
      () async {
        final backend = _Backend();
        SalesRepository.instance.setClientForTesting(backend.client);
        final repo = InsightsRepository(client: backend.client);
        final utcReport = await repo.getWeeklySalesSummary(
          businessId: biz,
          locationId: loc,
          timezoneOffset: Duration.zero,
          referenceDate: backend.now,
        );
        expect(utcReport.isCoverageQualified, isTrue);
        expect(file.existsSync(), isTrue);

        // Under transient failure, requesting a different timezone MUST NOT return the UTC snapshot
        backend.transient = true;
        const differentOffset = Duration(hours: 5, minutes: 30);
        await expectLater(
          repo.getWeeklySalesSummary(
            businessId: biz,
            locationId: loc,
            timezoneOffset: differentOffset,
            referenceDate: backend.now,
          ),
          throwsA(isA<SocketException>()),
        );

        // Exact match timezone still restores, preserving dates, timezone, and source timestamp
        final restored = await repo.getWeeklySalesSummary(
          businessId: biz,
          locationId: loc,
          timezoneOffset: Duration.zero,
          referenceDate: backend.now,
        );
        expect(restored.cachedAt, isNotNull);
        expect(restored.startDate, utcReport.startDate);
        expect(restored.endDate, utcReport.endDate);
        expect(restored.timezoneOffset, Duration.zero);
        expect(restored.netRevenueMinor, utcReport.netRevenueMinor);
        final snapshotRows =
            jsonDecode(file.readAsStringSync())['snapshots'] as List;
        final snap = snapshotRows.singleWhere(
          (r) => r['reportType'] == 'weekly_sales',
        );
        expect(
          restored.cachedAt,
          DateTime.parse(snap['sourceObservedAt'] as String),
        );
      },
    );
    test(
      'Location comparison does not qualify or persist unavailable stock as verified zero',
      () async {
        final backend = _Backend();
        backend.missingStock = true;
        SalesRepository.instance.setClientForTesting(backend.client);
        final repo = InsightsRepository(client: backend.client);
        final result = await repo.getLocationComparison(
          businessId: biz,
          period: 'Past 7 Days',
          referenceDate: backend.now,
          timezoneOffset: Duration.zero,
        );
        // Missing stock must NOT be qualified
        expect(result.isCoverageQualified, isFalse);
        // And unavailable stock must NOT be persisted as qualified zeros
        if (file.existsSync()) {
          final rows = jsonDecode(file.readAsStringSync())['snapshots'] as List;
          expect(
            rows.where((r) => r['reportType'] == 'location_comparison'),
            isEmpty,
          );
        }
      },
    );
    test(
      'Location comparison propagates explicit permission denial from stock inputs',
      () async {
        final backend = _Backend();
        backend.stockDenied = true;
        SalesRepository.instance.setClientForTesting(backend.client);
        final repo = InsightsRepository(client: backend.client);
        await expectLater(
          repo.getLocationComparison(
            businessId: biz,
            period: 'Past 7 Days',
            referenceDate: backend.now,
            timezoneOffset: Duration.zero,
          ),
          throwsA(anything),
        );
      },
    );
    test(
      'Location comparison distinguishes genuine zero stock and qualifies report',
      () async {
        final backend = _Backend();
        // Clear balances so available quantity is genuinely zero for all variants
        backend.balances.clear();
        SalesRepository.instance.setClientForTesting(backend.client);
        final repo = InsightsRepository(client: backend.client);
        final result = await repo.getLocationComparison(
          businessId: biz,
          period: 'Past 7 Days',
          referenceDate: backend.now,
          timezoneOffset: Duration.zero,
        );
        expect(result.isCoverageQualified, isTrue);
        expect(result.locations.first.stockUnits, 0);
        expect(result.locations.first.stockValueMinor, 0);
        expect(file.existsSync(), isTrue);
        final rows = jsonDecode(file.readAsStringSync())['snapshots'] as List;
        final saved = rows.singleWhere(
          (r) => r['reportType'] == 'location_comparison',
        );
        expect(saved['isCoverageQualified'], isTrue);
        expect(saved['payload']['locations'][0]['stockUnits'], 0);
      },
    );
    test(
      'Location comparison preserves actual constituent observation age and does not renew freshness',
      () async {
        final backend = _Backend();
        SalesRepository.instance.setClientForTesting(backend.client);
        final originalObserved = backend.now.subtract(const Duration(hours: 5));

        final item = StockAgeingItem(
          productId: 'p0',
          variantId: 'v0',
          name: 'Retail Shirt 0',
          sku: 'SKU0',
          category: 'Shirts',
          ageDays: 10,
          qty: 30,
          numericValue: 300.0,
          valueFormatted: '₹300',
          location: loc,
          riskLevel: 'low',
          riskBg: Colors.white,
          riskColor: Colors.black,
          monthlyCarryingCost: '₹30',
          aiSuggestion: 'None',
        );
        final ageingRecord = InsightsSnapshotRecord.create(
          userId: userA,
          businessId: biz,
          locationId: loc,
          reportType: 'dead_stock',
          sourceObservedAt: originalObserved,
          createdAt: originalObserved,
          isCoverageQualified: true,
          payload: {
            'totalUnits': 30,
            'items': [item.toJson()],
          },
        );
        InsightsSnapshotStore.instance.saveSnapshot(ageingRecord);
        StockAgeingRepository.clearMemoryCacheOnlyForTesting();

        // Make stock fetch transient so StockAgeingRepository restores from its 5-hour-old cached snapshot
        backend.missingStock = true;
        final repo = InsightsRepository(client: backend.client);
        final result = await repo.getLocationComparison(
          businessId: biz,
          period: 'Past 7 Days',
          referenceDate: backend.now,
          timezoneOffset: Duration.zero,
        );

        expect(result.isCoverageQualified, isTrue);
        expect(result.cachedAt, originalObserved);
        expect(result.locations.first.stockUnits, 30);

        final rows = jsonDecode(file.readAsStringSync())['snapshots'] as List;
        final compSnap = rows.singleWhere(
          (r) => r['reportType'] == 'location_comparison',
        );
        // Observation timestamp must match the constituent observation, NOT renewed with now
        expect(
          DateTime.parse(compSnap['sourceObservedAt'] as String),
          originalObserved,
        );
      },
    );
    testWidgets(
      'Widget disposal and fresh store/repository restore disk metrics without initialSummary',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final backend = _Backend();
        SalesRepository.instance.setClientForTesting(backend.client);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: WeeklySalesSummaryView(
                repository: InsightsRepository(client: backend.client),
              ),
            ),
          ),
        );
        for (var i = 0; i < 600; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(InsightsTransientErrorCard), findsNothing);
        expect(file.existsSync(), isTrue);
        final rows = jsonDecode(file.readAsStringSync())['snapshots'] as List;
        final original =
            rows.where((r) => r['reportType'] == 'weekly_sales').single as Map;
        expect(original['payload']['netRevenueMinor'], 20000);
        expect(find.byType(InsightsCacheSnapshotBanner), findsNothing);
        expect(original['isCoverageQualified'], isTrue);
        final reference = original['payload']['reportReference'];
        expect(find.textContaining(reference), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        InsightsRepository.clearMemoryCacheOnlyForTesting();
        StockAgeingRepository.clearMemoryCacheOnlyForTesting();
        final old = InsightsSnapshotStore.instance;
        InsightsSnapshotStore.reconstructForTesting();
        expect(identical(old, InsightsSnapshotStore.instance), isFalse);
        backend.transient = true;
        SalesRepository.instance.setClientForTesting(backend.client);
        final fresh = InsightsRepository(client: backend.client);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: WeeklySalesSummaryView(repository: fresh)),
          ),
        );
        for (var i = 0; i < 600; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(InsightsCacheSnapshotBanner), findsOneWidget);
        expect(find.byType(InsightsTransientErrorCard), findsNothing);
        final banner = tester.widget<InsightsCacheSnapshotBanner>(
          find.byType(InsightsCacheSnapshotBanner),
        );
        expect(banner.cachedAt, DateTime.parse(original['sourceObservedAt']));
        expect(banner.isCoverageQualified, isTrue);
        expect(find.textContaining(reference), findsOneWidget);
        expect(find.text('\u20b9200'), findsWidgets);
        expect(find.text('2'), findsWidgets);
        final unchanged =
            jsonDecode(file.readAsStringSync())['snapshots'] as List;
        expect(
          unchanged
              .where((r) => r['reportType'] == 'weekly_sales')
              .single['sourceObservedAt'],
          original['sourceObservedAt'],
        );
        await tester.pumpWidget(const SizedBox());
      },
    );
  });
}
