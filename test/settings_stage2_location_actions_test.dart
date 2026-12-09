import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/settings/presentation/widgets/add_location_view.dart';
import 'package:threadstock/features/settings/presentation/widgets/locations_view.dart';

const _business = '12000000-0000-4000-8000-000000000101';
const _other = '12000000-0000-4000-8000-000000000102';
const _cedar = '12000000-0000-4000-8000-000000000103';
const _birch = '12000000-0000-4000-8000-000000000104';
const _newId = '12000000-0000-4000-8000-000000000105';
const _name = 'Pearl Stockroom';
const _unconfirmed =
    'Could not confirm the location change. Check Locations before trying again.';

class _Auth extends Fake implements GoTrueClient {
  @override
  User? get currentUser => const User(
    id: '12000000-0000-4000-8000-000000000106',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-11-25',
  );

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _Client extends SupabaseClient {
  _Client(http.Client httpClient)
    : super(
        'https://locations.threadstock.test',
        'test_key',
        httpClient: httpClient,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );

  final _auth = _Auth();

  @override
  GoTrueClient get auth => _auth;
}

Map<String, dynamic> _row(
  String businessId,
  String id,
  String name,
  String status,
) => {
  'business_id': businessId,
  'id': id,
  'name': name,
  'status': status,
  'location_type': 'retail_store',
};

http.Response _json(Object value, {int status = 200}) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json'},
);

class _Backend {
  _Backend(this.respondToWrite);

  final FutureOr<http.Response> Function(http.Request, Map<String, dynamic>)
  respondToWrite;
  final writes = <http.Request>[];
  final payloads = <Map<String, dynamic>>[];
  String cedarStatus = 'active';
  final addedRows = <Map<String, dynamic>>[];

  late final repository = LocationRepository(
    client: _Client(
      MockClient((request) async {
        expectSync(request.url.path, '/rest/v1/locations');
        final response = await _respond(request);
        return http.Response.bytes(
          response.bodyBytes,
          response.statusCode,
          headers: response.headers,
          request: request,
        );
      }),
    ),
  );

  FutureOr<http.Response> _respond(http.Request request) {
    if (request.method == 'GET') {
      final tenant = request.url.queryParameters['business_id'];
      expectSync(tenant, anyOf('eq.$_business', 'eq.$_other'));
      if (request.url.queryParameters['select'] == 'name') {
        return _json([
          {'name': 'Cedar Studio'},
        ]);
      }
      return _json(
        tenant == 'eq.$_other'
            ? [_row(_other, _birch, 'Birch Studio', 'active')]
            : [
                _row(_business, _cedar, 'Cedar Studio', cedarStatus),
                ...addedRows,
              ],
      );
    }
    expectSync(request.headers['prefer'], contains('return=representation'));
    final payload = jsonDecode(request.body) as Map<String, dynamic>;
    writes.add(request);
    payloads.add(payload);
    return respondToWrite(request, payload);
  }
}

Future<void> _open(WidgetTester tester, Widget view) async {
  await tester.binding.setSurfaceSize(const Size(1426, 893));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(home: view));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String text) async {
  final finder = find.text(text);
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pump();
}

Future<void> _startCreate(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField).first, _name);
  await _tap(tester, 'Create Location');
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _confirmStatus(WidgetTester tester, String action) async {
  await _tap(tester, '$action Location');
  await tester.pumpAndSettle();
  await _tap(tester, action);
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  final business = CurrentBusinessService.instance;
  final authorization = AuthorizationService.instance;
  late Directory cacheDirectory;

  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    cacheDirectory = Directory.systemTemp.createTempSync('location-actions-');
    LocationRepository.customCacheFileForTesting = File(
      '${cacheDirectory.path}/locations.json',
    );
    LocationRepository.clearLocalState();
    business.setCurrentBusinessId(_business);
    authorization.setPermissionsForTesting(permissions: {'settings.manage'});
  });

  tearDown(() {
    authorization.resetForTesting();
    business.resetForTesting();
    LocationRepository.clearLocalState();
    LocationRepository.customCacheFileForTesting = null;
    cacheDirectory.deleteSync();
  });

  testWidgets('create sends supported fields and waits for the matching row', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    final backend = _Backend((_, _) => pending.future);
    final created = <String>[];
    await _open(
      tester,
      AddLocationView(repository: backend.repository, onCreated: created.add),
    );
    expect(find.text('UNAVAILABLE LOCATION SETTINGS'), findsOneWidget);
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(4));
    await tester.enterText(fields.at(0), '  $_name  ');
    await tester.enterText(fields.at(1), ' 14 Market Road ');
    await tester.enterText(fields.at(2), ' London ');
    await tester.enterText(fields.at(3), ' SW1A 1AA ');
    await _tap(tester, 'Retail Store');
    await tester.pumpAndSettle();
    await _tap(tester, 'Storage Node / Warehouse');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not set').first);
    await tester.pumpAndSettle();
    await _tap(tester, 'United Kingdom (GB)');
    await tester.pumpAndSettle();
    await _tap(tester, 'Not set');
    await tester.pumpAndSettle();
    await _tap(tester, 'United Kingdom (London)');
    await tester.pumpAndSettle();
    await _tap(tester, 'Create Location');
    await tester.pump(const Duration(milliseconds: 100));

    final fieldsOnServer = {
      'business_id': _business,
      'name': _name,
      'location_type': 'warehouse',
      'status': 'active',
      'street_address': '14 Market Road',
      'city': 'London',
      'postal_code': 'SW1A 1AA',
      'country_code': 'GB',
      'timezone': 'Europe/London',
    };
    expect(backend.writes.single.method, 'POST');
    expect(backend.payloads.single, fieldsOnServer);
    expect(created, isEmpty);
    expect(find.text('Location "$_name" created.'), findsNothing);
    pending.complete(
      _json([
        {'id': _newId, ...fieldsOnServer},
      ], status: 201),
    );
    await tester.pumpAndSettle();
    expect(created, [_name]);
    expect(find.text('Location "$_name" created.'), findsOneWidget);
  });

  for (final result in ['denied', 'missing', 'contradictory']) {
    testWidgets('create with a $result reply stays on the form', (
      tester,
    ) async {
      final backend = _Backend(
        (_, payload) => switch (result) {
          'denied' => _json({
            'code': '42501',
            'message': 'Fixture denied',
          }, status: 403),
          'missing' => _json([], status: 201),
          _ => _json([
            {'id': _newId, ...payload, 'business_id': _other},
          ], status: 201),
        },
      );
      final created = <String>[];
      await _open(
        tester,
        AddLocationView(repository: backend.repository, onCreated: created.add),
      );
      await _startCreate(tester);
      await tester.pumpAndSettle();
      expect(created, isEmpty);
      expect(find.text('Location "$_name" created.'), findsNothing);
      expect(
        find.text(
          result == 'denied'
              ? 'You do not have permission to change locations.'
              : _unconfirmed,
        ),
        findsOneWidget,
      );
      expect(find.text(_name), findsOneWidget);
      if (result != 'denied') {
        expect(find.text('Check saved location'), findsOneWidget);
        await tester.tap(
          find.text('Create Location').last,
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
        expect(backend.writes, hasLength(1));
      }
    });
  }

  testWidgets(
    'missing receipt checks the saved row without retrying creation',
    (tester) async {
      late final _Backend backend;
      backend = _Backend((_, payload) {
        backend.addedRows.add({'id': _newId, ...payload});
        return _json([], status: 201);
      });
      final created = <String>[];
      await _open(
        tester,
        AddLocationView(repository: backend.repository, onCreated: created.add),
      );
      await _startCreate(tester);
      await tester.pumpAndSettle();
      await _tap(tester, 'Check saved location');
      await tester.pumpAndSettle();
      expect(
        find.text(
          'A location named "$_name" is saved. Open Locations to review it.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Create Location').last, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(backend.writes, hasLength(1));
      expect(created, isEmpty);
    },
  );

  testWidgets(
    'late create cannot announce success or navigate after a workspace switch',
    (tester) async {
      final pending = Completer<http.Response>();
      final backend = _Backend((_, _) => pending.future);
      final created = <String>[];
      await _open(
        tester,
        AddLocationView(repository: backend.repository, onCreated: created.add),
      );
      await _startCreate(tester);
      expect(backend.writes, hasLength(1));
      business.setCurrentBusinessId(_other);
      await tester.pump();
      pending.complete(
        _json([
          {'id': _newId, ...backend.payloads.single},
        ], status: 201),
      );
      await tester.pumpAndSettle();
      expect(created, isEmpty);
      expect(find.text('Location "$_name" created.'), findsNothing);
      expect(find.text(_name), findsNothing);
      expect(find.text('Create Location'), findsOneWidget);
    },
  );

  testWidgets('deactivate and reactivate confirm the same scoped row', (
    tester,
  ) async {
    late final _Backend backend;
    backend = _Backend((request, payload) {
      expectSync(request.method, 'PATCH');
      expectSync(
        request.url.queryParameters,
        containsPair('business_id', 'eq.$_business'),
      );
      expectSync(request.url.queryParameters, containsPair('id', 'eq.$_cedar'));
      expectSync(
        request.url.queryParameters,
        containsPair('status', 'eq.${backend.cedarStatus}'),
      );
      backend.cedarStatus = payload['status'] as String;
      return _json([
        _row(_business, _cedar, 'Cedar Studio', backend.cedarStatus),
      ]);
    });
    await _open(tester, LocationsView(repository: backend.repository));
    await _confirmStatus(tester, 'Deactivate');
    await tester.pumpAndSettle();
    expect(backend.payloads.single, {'status': 'inactive'});
    expect(find.text('Location "Cedar Studio" deactivated.'), findsOneWidget);
    expect(find.text('inactive'), findsWidgets);
    expect(find.text('Reactivate Location'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await _confirmStatus(tester, 'Reactivate');
    await tester.pumpAndSettle();
    expect(backend.payloads.last, {'status': 'active'});
    expect(backend.writes, hasLength(2));
    expect(find.text('Location "Cedar Studio" reactivated.'), findsOneWidget);
    expect(find.text('Deactivate Location'), findsOneWidget);
  });

  for (final reply in ['denied', 'no row', 'wrong row', 'wrong status']) {
    testWidgets('status change with $reply keeps the visible status', (
      tester,
    ) async {
      final backend = _Backend(
        (_, _) => switch (reply) {
          'denied' => _json({
            'code': '42501',
            'message': 'Fixture denied',
          }, status: 403),
          'no row' => _json([]),
          'wrong row' => _json([
            _row(_business, _newId, 'Another Store', 'inactive'),
          ]),
          _ => _json([_row(_business, _cedar, 'Cedar Studio', 'active')]),
        },
      );
      await _open(tester, LocationsView(repository: backend.repository));
      await _confirmStatus(tester, 'Deactivate');
      await tester.pumpAndSettle();
      expect(backend.writes, hasLength(1));
      expect(
        find.text(
          reply == 'denied'
              ? 'You do not have permission to change locations.'
              : _unconfirmed,
        ),
        findsOneWidget,
      );
      expect(find.text('Refresh locations'), findsOneWidget);
      expect(find.text('Location "Cedar Studio" deactivated.'), findsNothing);
      expect(find.text('Deactivate Location'), findsOneWidget);
      if (reply != 'denied') {
        await tester.tap(find.text('Deactivate Location'), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(find.text('Deactivate location?'), findsNothing);
        expect(backend.writes, hasLength(1));
      }
    });
  }

  testWidgets(
    'late status response cannot change the new workspace or show success',
    (tester) async {
      final pending = Completer<http.Response>();
      final backend = _Backend((_, _) => pending.future);
      await _open(tester, LocationsView(repository: backend.repository));
      await _confirmStatus(tester, 'Deactivate');
      expect(backend.writes, hasLength(1));
      business.setCurrentBusinessId(_other);
      await tester.pump();
      pending.complete(
        _json([_row(_business, _cedar, 'Cedar Studio', 'inactive')]),
      );
      await tester.pumpAndSettle();
      expect(find.text('Birch Studio'), findsWidgets);
      expect(find.text('Cedar Studio'), findsNothing);
      expect(find.text('Location "Cedar Studio" deactivated.'), findsNothing);
      expect(find.text('Deactivate Location'), findsOneWidget);
    },
  );

  testWidgets('a reader sees rows but no write controls', (tester) async {
    authorization.setPermissionsForTesting(permissions: {'settings.view'});
    final backend = _Backend((_, _) => throw StateError('Unexpected write'));
    await _open(tester, LocationsView(repository: backend.repository));
    expect(find.text('Cedar Studio'), findsWidgets);
    expect(find.text('Add Location'), findsNothing);
    expect(find.text('Deactivate Location'), findsNothing);
    expect(find.text('Reactivate Location'), findsNothing);
    expect(backend.writes, isEmpty);
  });

  testWidgets('the Locations fallback opens the real create form', (
    tester,
  ) async {
    final backend = _Backend(
      (_, payload) => _json([
        {'id': _newId, ...payload},
      ], status: 201),
    );
    await _open(tester, LocationsView(repository: backend.repository));
    await _tap(tester, 'Add Location');
    await tester.pumpAndSettle();
    expect(find.byType(AddLocationView), findsOneWidget);
    await _startCreate(tester);
    await tester.pumpAndSettle();
    expect(backend.writes.single.method, 'POST');
    expect(find.byType(AddLocationView), findsNothing);
    expect(find.text('Location "$_name" created.'), findsOneWidget);
  });
}
