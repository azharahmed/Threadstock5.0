import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/network/unconfirmed_write.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/settings/data/team_roles_repository.dart';
import 'package:threadstock/features/settings/presentation/widgets/roles_permissions_view.dart';

const _business = '77000000-0000-4000-8000-000000000001';
const _other = '77000000-0000-4000-8000-000000000002';
const _actor = '77000000-0000-4000-8000-000000000003';
const _role = '77000000-0000-4000-8000-000000000004';
const _cedar = '77000000-0000-4000-8000-000000000005';
const _birch = '77000000-0000-4000-8000-000000000006';
const _audit = '77000000-0000-4000-8000-000000000007';
const _name = 'QA Merchandiser';
const _confirmError =
    'The server did not confirm the role change. Reload Roles & Permissions before trying again.';

class _TestAuth extends Fake implements GoTrueClient {
  @override
  User? get currentUser => const User(
    id: _actor,
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-11-27',
  );

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _TestClient extends SupabaseClient {
  _TestClient(FutureOr<http.Response> Function(http.Request) send)
    : super(
        'https://roles.threadstock.test',
        'test_key',
        httpClient: MockClient((req) async {
          final response = await send(req);
          return http.Response.bytes(
            response.bodyBytes,
            response.statusCode,
            headers: response.headers,
            request: req,
          );
        }),
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );

  final _auth = _TestAuth();

  @override
  GoTrueClient get auth => _auth;
}

http.Response _json(Object? body, {int status = 200}) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, Object?> _record({
  String business = _business,
  String name = _name,
  bool system = false,
  String scope = 'selected',
  List<String> grants = const ['inventory.view'],
  List<String> locations = const [_cedar],
  String locationBusiness = _business,
}) => {
  'id': _role,
  'business_id': business,
  'name': name,
  'description': 'Custom access role',
  'is_system': system,
  'location_scope': scope,
  'created_at': '2026-11-27T12:30:00Z',
  'updated_at': '2026-11-27T12:31:00Z',
  'role_permissions': [
    for (final code in grants)
      {
        'permissions': {'code': code},
      },
  ],
  'role_locations': [
    for (final id in locations)
      {
        'location_id': id,
        'locations': {'business_id': locationBusiness},
      },
  ],
};

Map<String, Object?> _receipt() => {
  'deleted': true,
  'business_id': _business,
  'role_id': _role,
  'role_name': _name,
  'actor_user_id': _actor,
  'event_type': 'role.deleted',
  'audit_event_id': _audit,
};

class _Backend {
  _Backend(this.send);
  final FutureOr<http.Response> Function(http.Request) send;
  final requests = <http.Request>[];
  late final repo = TeamRolesRepository(
    client: _TestClient((request) {
      requests.add(request);
      if (request.method != 'GET') {
        expectSync(request.method, 'POST');
        expectSync(request.url.path, startsWith('/rest/v1/rpc/'));
      }
      return send(request);
    }),
  );
}

Future<AppRole> _create(TeamRolesRepository repo) => repo.createCustomRole(
  businessId: _business,
  name: ' $_name ',
  description: '',
  permissionCodes: {'inventory.view'},
  locationScope: 'selected',
  locationIds: [_cedar],
);

Future<void> _update(TeamRolesRepository repo) => repo.updateRolePermissions(
  businessId: _business,
  roleId: _role,
  permissionCodes: {'sales.view', 'inventory.view'},
  locationScope: 'selected',
  locationIds: [_birch, _cedar],
);

Matcher _error(String value) =>
    throwsA(isA<StateError>().having((e) => e.message, 'message', value));

class _Locations extends LocationRepository {
  @override
  Future<List<StockLocation>> getLocations({
    String? businessId,
    bool onlyActive = true,
    bool requireFresh = false,
  }) async => const [
    StockLocation(id: _cedar, businessId: _business, name: 'Cedar'),
    StockLocation(id: _birch, businessId: _business, name: 'Birch'),
  ];
}

void main() {
  final business = CurrentBusinessService.instance;
  final auth = AuthorizationService.instance;
  setUp(() {
    TeamRolesRepository.clearTestingFixtures();
    GoogleFonts.config.allowRuntimeFetching = false;
    business.setCurrentBusinessId(_business);
    auth.setPermissionsForTesting(permissions: {'settings.manage'});
  });

  tearDown(() {
    auth.resetForTesting();
    business.resetForTesting();
  });

  test('create confirms server identity and exact saved sets', () async {
    final state = _record();
    final backend = _Backend((req) {
      if (req.method == 'POST') {
        expectSync(req.url.path, '/rest/v1/rpc/create_custom_role');
        expectSync(jsonDecode(req.body), {
          'p_business_id': _business,
          'p_name': _name,
          'p_description': '',
          'p_permission_codes': ['inventory.view'],
          'p_location_scope': 'selected',
          'p_location_ids': [_cedar],
        });
        return _json(state);
      }
      expectSync(req.url.queryParameters['business_id'], 'eq.$_business');
      expectSync(req.url.queryParameters['id'], 'eq.$_role');
      expectSync(req.url.queryParameters['select'], contains('role_locations'));
      return _json([state]);
    });
    final saved = await _create(backend.repo);
    expect(saved.name, _name);
    expect(saved.businessId, _business);
    expect(saved.permissionCodes, {'inventory.view'});
    expect(saved.locationIds, [_cedar]);
    expect(saved.createdAt, DateTime.utc(2026, 11, 27, 12, 30));
    expect(backend.requests.map((r) => r.method), ['POST', 'GET']);
  });

  test('denied create does not use direct tables or notify', () async {
    final backend = _Backend(
      (_) => _json({'code': '42501', 'message': 'denied'}, status: 403),
    );
    var notifications = 0;
    backend.repo.addListener(() => notifications++);
    await expectLater(
      _create(backend.repo),
      _error('You do not have permission to change this role.'),
    );
    expect(backend.requests.single.url.path, '/rest/v1/rpc/create_custom_role');
    expect(notifications, 0);
  });

  for (final mode in [
    'wrong business',
    'missing grant',
    'foreign assignment',
  ]) {
    test('create rejects $mode without recording success', () async {
      final backend = _Backend((request) {
        if (request.method == 'POST') {
          return _json(
            _record(business: mode == 'wrong business' ? _other : _business),
          );
        }
        return _json([
          _record(
            grants: mode == 'missing grant' ? [] : ['inventory.view'],
            locationBusiness: mode == 'foreign assignment' ? _other : _business,
          ),
        ]);
      });
      await expectLater(_create(backend.repo), _error(_confirmError));
      expect(backend.requests.where((r) => r.method == 'POST'), hasLength(1));
    });
  }

  test(
    'save reads back both the exact grants and locations after true',
    () async {
      var mutated = false;
      final backend = _Backend((req) {
        if (req.method == 'POST') {
          expectSync(req.url.path, '/rest/v1/rpc/update_role_permissions');
          expectSync(jsonDecode(req.body), {
            'p_role_id': _role,
            'p_permission_codes': ['inventory.view', 'sales.view'],
            'p_location_scope': 'selected',
            'p_location_ids': [_cedar, _birch],
          });
          mutated = true;
          return _json(true);
        }
        return _json([
          mutated
              ? _record(
                  grants: ['sales.view', 'inventory.view'],
                  locations: [_birch, _cedar],
                )
              : _record(),
        ]);
      });
      await _update(backend.repo);
      expect(backend.requests.map((r) => r.method), ['GET', 'POST', 'GET']);
    },
  );

  test('save rejects a false acknowledgement and a stale assignment', () async {
    final falseReceipt = _Backend(
      (req) => req.method == 'GET' ? _json([_record()]) : _json(false),
    );
    await expectLater(_update(falseReceipt.repo), _error(_confirmError));
    expect(falseReceipt.requests.map((r) => r.method), ['GET', 'POST']);
    final staleAssignment = _Backend(
      (req) => req.method == 'GET'
          ? _json([
              _record(grants: ['inventory.view', 'sales.view']),
            ])
          : _json(true),
    );
    await expectLater(_update(staleAssignment.repo), _error(_confirmError));
    expect(staleAssignment.requests.map((r) => r.method), [
      'GET',
      'POST',
      'GET',
    ]);
  });

  test(
    'all-location scope sends and confirms zero explicit assignments',
    () async {
      var updated = false;
      final backend = _Backend((req) {
        if (req.method == 'POST') {
          expectSync(jsonDecode(req.body)['p_location_ids'], isEmpty);
          updated = true;
          return _json(true);
        }
        return _json([
          updated ? _record(scope: 'all', locations: []) : _record(),
        ]);
      });
      await backend.repo.updateRolePermissions(
        businessId: _business,
        roleId: _role,
        permissionCodes: {'inventory.view'},
        locationIds: [_cedar],
      );
    },
  );

  test(
    'late create response cannot notify or read after a business switch',
    () async {
      final response = Completer<http.Response>();
      final sent = Completer<void>();
      final backend = _Backend((_) {
        sent.complete();
        return response.future;
      });
      var changes = 0;
      backend.repo.addListener(() => changes++);
      final pending = expectLater(_create(backend.repo), _error(_confirmError));
      await sent.future;
      business.setCurrentBusinessId(_other);
      response.complete(_json(_record()));
      await pending;
      expect(changes, 0);
      expect(backend.requests, hasLength(1));
    },
  );

  test('delete requires a bound audit receipt and confirmed absence', () async {
    var deleted = false;
    final backend = _Backend((req) {
      if (req.method == 'POST') {
        expectSync(req.url.path, '/rest/v1/rpc/delete_custom_role_confirmed');
        expectSync(jsonDecode(req.body), {
          'p_business_id': _business,
          'p_role_id': _role,
        });
        deleted = true;
        return _json(_receipt());
      }
      return _json(deleted ? [] : [_record()]);
    });
    await backend.repo.deleteCustomRole(_role, businessId: _business);
    expect(backend.requests.map((r) => r.method), ['GET', 'POST', 'GET']);
  });

  test('a protected role never dispatches delete', () async {
    final backend = _Backend((_) => _json([_record(system: true)]));
    await expectLater(
      backend.repo.deleteCustomRole(_role, businessId: _business),
      _error('System roles cannot be deleted.'),
    );
    expect(backend.requests.single.method, 'GET');
  });

  test(
    'a referenced role surfaces denial without a fallback or success',
    () async {
      final backend = _Backend(
        (req) => req.method == 'GET'
            ? _json([_record()])
            : _json({
                'code': '23503',
                'message': 'This role is still referenced.',
              }, status: 409),
      );
      var changes = 0;
      backend.repo.addListener(() => changes++);
      await expectLater(
        backend.repo.deleteCustomRole(_role, businessId: _business),
        _error('This role is assigned to team members or invitations.'),
      );
      expect(backend.requests.map((r) => r.method), ['GET', 'POST']);
      expect(changes, 0);
    },
  );

  for (final mode in ['wrong audit', 'remaining row', 'missing RPC']) {
    test('delete reports no success for $mode', () async {
      final backend = _Backend((req) {
        if (req.method == 'GET') return _json([_record()]);
        if (mode == 'missing RPC') {
          return _json({'code': 'PGRST202', 'message': 'missing'}, status: 404);
        }
        return _json({
          ..._receipt(),
          if (mode == 'wrong audit') 'actor_user_id': _other,
        });
      });
      await expectLater(
        backend.repo.deleteCustomRole(_role, businessId: _business),
        _error(
          mode == 'missing RPC'
              ? 'This action is unavailable on the connected server.'
              : _confirmError,
        ),
      );
      expect(backend.requests.where((r) => r.method == 'POST'), hasLength(1));
    });
  }

  for (final (code, message, status) in [
    ('42501', 'denied', 403),
    ('23503', 'This role is still referenced.', 409),
    ('PGRST202', 'missing', 404),
  ]) {
    test(
      'update and deletion treat a verification read $code as unconfirmed',
      () async {
        for (final deleting in [false, true]) {
          var wrote = false;
          final backend = _Backend((request) {
            if (request.method == 'POST') {
              wrote = true;
              return _json(deleting ? _receipt() : true);
            }
            return wrote
                ? _json({'code': code, 'message': message}, status: status)
                : _json([_record()]);
          });
          var notifications = 0;
          backend.repo.addListener(() => notifications++);
          await expectLater(
            deleting
                ? backend.repo.deleteCustomRole(_role, businessId: _business)
                : _update(backend.repo),
            throwsA(
              isA<UnconfirmedWrite>().having(
                (error) => error.message,
                'message',
                _confirmError,
              ),
            ),
          );
          expect(backend.requests.map((request) => request.method), [
            'GET',
            'POST',
            'GET',
          ]);
          expect(notifications, 0);
        }
      },
    );
  }

  for (final outcome in [
    'denial',
    'an unconfirmed receipt',
    'a denied verification read',
  ]) {
    final denied = outcome == 'denial';
    final deniedRead = outcome == 'a denied verification read';
    testWidgets('create stays in the dialog after $outcome', (tester) async {
      var saved = false;
      var refreshAllowed = false;
      final role = _record(scope: 'all', grants: [], locations: []);
      final backend = _Backend((req) {
        if (req.url.path.endsWith('/rpc/create_custom_role')) {
          if (denied)
            return _json({'code': '42501', 'message': 'denied'}, status: 403);
          if (!deniedRead) return _json({'id': _role, 'business_id': _other});
          saved = true;
          return _json(role);
        }
        if (saved && req.url.path.endsWith('/roles')) {
          if (!refreshAllowed) {
            return _json({'code': '42501', 'message': 'denied'}, status: 403);
          }
          return _json([role]);
        }
        return _json([]);
      });
      await tester.binding.setSurfaceSize(const Size(1426, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RolesPermissionsView(
              repository: backend.repo,
              locationsRepository: _Locations(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create Role'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, _name);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Create Role'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.text(
          denied
              ? 'You do not have permission to change this role.'
              : _confirmError,
        ),
        findsOneWidget,
      );
      expect(find.text('Custom role "$_name" created.'), findsNothing);
      final create = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(ElevatedButton, 'Create Role'),
      );
      final writes = backend.requests.where(
        (request) =>
            request.method == 'POST' &&
            request.url.path.endsWith('/rpc/create_custom_role'),
      );
      expect(writes, hasLength(1));
      expect(
        tester.widget<ElevatedButton>(create).onPressed,
        denied ? isNotNull : isNull,
      );
      if (deniedRead) {
        expect(
          find.text('You do not have permission to change this role.'),
          findsNothing,
        );
        expect(
          backend.requests.where(
            (request) => request.url.queryParameters['id'] == 'eq.$_role',
          ),
          hasLength(1),
        );
      }
      if (!denied) {
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        final createAction = find.widgetWithText(OutlinedButton, 'Create Role');
        expect(tester.widget<OutlinedButton>(createAction).onPressed, isNull);
        await tester.tap(find.text('Refresh roles'));
        await tester.pumpAndSettle();
        if (deniedRead) {
          expect(
            find.text('Could not load roles and location assignments.'),
            findsOneWidget,
          );
          expect(createAction, findsNothing);
          refreshAllowed = true;
          await tester.tap(find.widgetWithText(TextButton, 'Retry'));
          await tester.pumpAndSettle();
          expect(find.text(_name), findsWidgets);
        }
        expect(
          tester.widget<OutlinedButton>(createAction).onPressed,
          isNotNull,
        );
        expect(find.text('Refresh roles'), findsNothing);
        expect(writes, hasLength(1));
      }
    });
  }
}
