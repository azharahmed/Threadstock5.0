import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/auth/presentation/pages/accept_invitation_page.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/settings/data/team_roles_repository.dart';
import 'package:threadstock/features/settings/presentation/widgets/team_access_view.dart';

const _business = '00000000-0000-4000-8000-000000000011';
const _role = '00000000-0000-4000-8000-000000000022';
const _custom = '00000000-0000-4000-8000-000000000066';
const _foreign = '00000000-0000-4000-8000-000000000077';
const _cedar = '00000000-0000-4000-8000-000000000088';
const _birch = '00000000-0000-4000-8000-000000000099';
const _otherBusiness = '00000000-0000-4000-8000-000000000100';
const _first = '00000000-0000-4000-8000-000000000033';
const _second = '00000000-0000-4000-8000-000000000044';
const _third = '00000000-0000-4000-8000-000000000055';
const _email = 'first@example.test';
final _token = 'a' * 64;
const _user = User(
  id: 'invitation-test-actor',
  appMetadata: {},
  userMetadata: {},
  aud: 'authenticated',
  createdAt: '2026-11-24',
);

class _Auth extends Fake implements GoTrueClient {
  @override
  User? get currentUser => _user;

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _Client extends SupabaseClient {
  _Client(FutureOr<http.Response> Function(http.Request) respond)
    : super(
        'https://test.threadstock.local',
        'dummy_test_anon_key',
        httpClient: MockClient((request) async {
          final response = await respond(request);
          return http.Response.bytes(
            response.bodyBytes,
            response.statusCode,
            headers: response.headers,
            request: request,
          );
        }),
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );

  final _testAuth = _Auth();

  @override
  GoTrueClient get auth => _testAuth;
}

class _Locations extends LocationRepository {
  _Locations([this.rows = const []]);

  final List<StockLocation> rows;

  @override
  Future<List<StockLocation>> getLocations({
    String? businessId,
    bool onlyActive = true,
    bool requireFresh = false,
  }) async => rows;
}

http.Response _json(Object data, [int status = 200]) => http.Response(
  jsonEncode(data),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, Object?> _invite(String id, String email) => {
  'id': id,
  'email': email,
  'business_id': _business,
  'role_id': _role,
  'status': 'pending',
  'location_id': null,
  'location_was_assigned': false,
};

Map<String, Object?> _created({String? token}) => {
  'success': true,
  'invitation_id': _first,
  'email': _email,
  'business_id': _business,
  'role_id': _role,
  'location_id': null,
  'phone': null,
  'raw_token': ?token,
};

Future<void> _desktop(WidgetTester tester, Widget widget) async {
  await tester.binding.setSurfaceSize(const Size(1600, 1050));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
  await tester.pumpAndSettle();
}

Future<void> _directory(
  WidgetTester tester, {
  required List<Map<String, Object?>> Function() invitations,
  http.Response Function(http.Request)? mutation,
  FutureOr<http.Response> Function(http.Request)? roleReads,
  List<StockLocation> locations = const [],
}) => _desktop(
  tester,
  TeamAccessView(
    locationsRepository: _Locations(locations),
    repository: TeamRolesRepository(
      client: _Client((request) {
        final path = request.url.path;
        if (path.endsWith('/roles')) {
          if (roleReads != null) return roleReads(request);
          expect(request.url.queryParameters['business_id'], 'eq.$_business');
          return _json([
            {
              'id': _role,
              'name': 'Store Manager',
              'business_id': _business,
              'is_system': true,
              'location_scope': 'all',
            },
          ]);
        }
        if (path.endsWith('/role_permissions')) {
          return _json([
            {
              'role_id': _custom,
              'permissions': {'code': 'inventory.view'},
            },
          ]);
        }
        if (path.endsWith('/role_locations')) {
          return _json([
            {
              'role_id': _custom,
              'location_id': _cedar,
              'locations': {'business_id': _business},
            },
          ]);
        }
        if (path.endsWith('/list_team_invitations'))
          return _json(invitations());
        if (path.endsWith('/create_team_invitation') ||
            path.endsWith('/revoke_team_invitation')) {
          return mutation!(request);
        }
        return _json([]);
      }),
    ),
  ),
);

Future<void> _enterInviteEmail(WidgetTester tester) async {
  final emailField = find.byWidgetPredicate(
    (widget) =>
        widget is TextField &&
        widget.decoration?.hintText == 'colleague@threadstock.ai',
  );
  await tester.ensureVisible(emailField);
  await tester.enterText(emailField, _email);
}

Future<void> _submitInvite(WidgetTester tester) async {
  await tester.tap(find.text('Invite Member').first);
  await tester.pumpAndSettle();
  await _enterInviteEmail(tester);
  await tester.tap(find.text('Send Invite'));
  await tester.pumpAndSettle();
}

Map<String, Object?> _roleRow(String id, String name, String business) => {
  'id': id,
  'name': name,
  'business_id': business,
  'is_system': id == _role,
  'location_scope': id == _custom ? 'selected' : 'all',
};

final _storedRoles = [
  _roleRow(_role, 'Store Manager', _business),
  _roleRow(_custom, 'Cedar Studio Reader', _business),
  _roleRow(_foreign, 'Foreign Studio Reader', _otherBusiness),
];

const _savedLocations = [
  StockLocation(id: _cedar, businessId: _business, name: 'Cedar'),
  StockLocation(id: _birch, businessId: _business, name: 'Birch'),
];

bool _sendEnabled(WidgetTester tester) =>
    tester
        .widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Send Invite'),
        )
        .onPressed !=
    null;

void main() {
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    AuthService.instance.setAuthenticatedForTesting(user: _user);
    AuthorizationService.instance.setPermissionsForTesting(
      permissions: {'team.manage'},
      locationScope: 'all',
    );
    CurrentBusinessService.instance.setCurrentBusinessId(_business);
  });

  testWidgets('scoped delegate sends the saved custom role and Cedar IDs', (
    tester,
  ) async {
    AuthorizationService.instance.setPermissionsForTesting(
      permissions: {'team.manage', 'inventory.view'},
      locationScope: 'selected',
      assignedLocationIds: {_cedar},
    );
    final writes = <Map<String, dynamic>>[];
    await _directory(
      tester,
      invitations: () => [],
      locations: _savedLocations,
      roleReads: (request) {
        expect(request.url.queryParameters['business_id'], 'eq.$_business');
        return _json(_storedRoles);
      },
      mutation: (request) {
        writes.add(jsonDecode(request.body) as Map<String, dynamic>);
        return _json({
          ..._created(token: _token),
          'role_id': _custom,
          'location_id': _cedar,
        });
      },
    );
    await tester.tap(find.text('Invite Member').first);
    await tester.pumpAndSettle();
    expect(_sendEnabled(tester), isFalse);
    await tester.tap(find.text('Select role'));
    await tester.pumpAndSettle();
    expect(find.text('Store Manager'), findsNothing);
    expect(find.text('Foreign Studio Reader'), findsNothing);
    await tester.tap(find.text('Cedar Studio Reader').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select location'));
    await tester.pumpAndSettle();
    expect(find.text('Birch'), findsNothing);
    expect(find.text('All Locations'), findsNothing);
    await tester.tap(find.text('Cedar').last);
    await tester.pumpAndSettle();
    await _enterInviteEmail(tester);
    await tester.tap(find.text('Send Invite'));
    await tester.pumpAndSettle();
    expect(writes.single['p_role_id'], _custom);
    expect(writes.single['p_location_id'], _cedar);
    expect(writes.single['p_business_id'], _business);
    expect(writes.single['p_email'], _email);
  });

  testWidgets('role loading, error, and empty results disable sending', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    var reads = 0;
    await _directory(
      tester,
      invitations: () => [],
      roleReads: (_) => switch (++reads) {
        1 => _json(_storedRoles),
        2 => pending.future,
        _ => _json([_storedRoles.last]),
      },
    );
    await tester.tap(find.text('Invite Member').first);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Loading invitation options…'), findsOneWidget);
    expect(_sendEnabled(tester), isFalse);
    pending.complete(_json({'message': 'role read failed'}, 500));
    await tester.pumpAndSettle();
    expect(find.text('Could not load invitation options.'), findsOneWidget);
    expect(_sendEnabled(tester), isFalse);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No eligible roles are available.'), findsOneWidget);
    expect(_sendEnabled(tester), isFalse);
  });

  testWidgets('an old dialog cannot send after a business round trip', (
    tester,
  ) async {
    var writes = 0;
    await _directory(
      tester,
      invitations: () => [],
      roleReads: (_) => _json(_storedRoles),
      mutation: (_) {
        writes++;
        return _json(_created(token: _token));
      },
    );
    await tester.tap(find.text('Invite Member').first);
    await tester.pumpAndSettle();
    await _enterInviteEmail(tester);
    expect(_sendEnabled(tester), isTrue);
    CurrentBusinessService.instance.setCurrentBusinessId(_otherBusiness);
    await tester.pumpAndSettle();
    CurrentBusinessService.instance.setCurrentBusinessId(_business);
    await tester.pumpAndSettle();
    expect(
      find.text('Reopen this form from the current workspace.'),
      findsOneWidget,
    );
    expect(_sendEnabled(tester), isFalse);
    await tester.tap(find.text('Send Invite'));
    expect(writes, 0);
  });

  testWidgets('a removed role is rejected before the invitation RPC', (
    tester,
  ) async {
    var reads = 0;
    var writes = 0;
    await _directory(
      tester,
      invitations: () => [],
      roleReads: (_) => _json(++reads < 3 ? _storedRoles : []),
      mutation: (_) {
        writes++;
        return _json(_created(token: _token));
      },
    );
    await _submitInvite(tester);
    expect(
      find.text(
        'Invitation options changed. Choose a role and location again.',
      ),
      findsOneWidget,
    );
    expect(_sendEnabled(tester), isFalse);
    expect(writes, 0);
  });
  tearDown(() {
    AuthService.instance.resetForTesting();
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.resetForTesting();
  });

  testWidgets('accept sends p_token and rejects an unconfirmed response', (
    tester,
  ) async {
    final bodies = <Object?>[];
    final client = _Client((request) {
      expect(request.url.path, endsWith('/rpc/accept_team_invitation'));
      bodies.add(jsonDecode(request.body));
      return _json({'success': false, 'business_id': _business});
    });
    await _desktop(
      tester,
      AcceptInvitationPage(initialToken: '  $_token  ', client: client),
    );
    await tester.tap(find.byKey(const Key('invite_accept_button')));
    await tester.pumpAndSettle();
    expect(bodies, [
      {'p_token': _token},
    ]);
    expect(
      find.text('The server did not confirm invitation acceptance.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<ElevatedButton>(find.byKey(const Key('invite_accept_button')))
          .onPressed,
      isNull,
    );
  });

  for (final rejected in [true, false]) {
    testWidgets(
      rejected
          ? 'rejected creation offers no success or link and sends once'
          : 'creation response without a token offers no success or link',
      (tester) async {
        final requests = <Object?>[];
        await _directory(
          tester,
          invitations: () => [],
          mutation: (request) {
            requests.add(jsonDecode(request.body));
            return rejected
                ? _json({'code': '42501', 'message': 'Permission denied'}, 403)
                : _json(_created());
          },
        );
        await _submitInvite(tester);
        expect(requests, [
          {
            'p_business_id': _business,
            'p_email': _email,
            'p_role_id': _role,
            'p_location_id': null,
            'p_expires_in_days': 7,
          },
        ]);
        expect(find.text('Invitation created'), findsNothing);
        expect(find.text('Copy Invite Link'), findsNothing);
        if (!rejected) {
          expect(
            tester
                .widget<ElevatedButton>(
                  find.widgetWithText(ElevatedButton, 'Send Invite'),
                )
                .onPressed,
            isNull,
          );
        }
        expect(
          find.textContaining(
            rejected
                ? 'You do not have permission'
                : 'Invitation creation was not confirmed',
          ),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets(
    'listed invitation without an issued link cannot copy or resend',
    (tester) async {
      await _directory(tester, invitations: () => [_invite(_first, _email)]);
      final copy = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Copy Invite Link'),
      );
      final resend = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Resend unavailable'),
      );
      expect(copy.onPressed, isNull);
      expect(resend.onPressed, isNull);
      expect(find.text('Cancel Invite'), findsOneWidget);
    },
  );

  testWidgets('copy reports the completed clipboard result', (tester) async {
    var clipboard = Completer<void>();
    Object? written;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        written = call.arguments;
        await clipboard.future;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    var created = false;
    await _directory(
      tester,
      invitations: () => [if (created) _invite(_first, _email)],
      mutation: (request) {
        created = true;
        return _json(_created(token: _token));
      },
    );
    await _submitInvite(tester);
    expect(find.text('Invitation created'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Copy Invite Link'),
      ),
    );
    await tester.pump();
    expect(written, {
      'text': 'https://app.threadstock.com/invite/accept?token=$_token',
    });
    expect(find.text('Invite link copied'), findsNothing);
    clipboard.completeError(PlatformException(code: 'write-failed'));
    await tester.pumpAndSettle();
    expect(find.text('Could not copy the invite link.'), findsOneWidget);
    expect(find.text('Invite link copied'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    clipboard = Completer<void>();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Copy Invite Link'),
      ),
    );
    await tester.pump();
    expect(find.text('Invite link copied'), findsNothing);
    clipboard.complete();
    await tester.pumpAndSettle();
    expect(find.text('Invite link copied'), findsOneWidget);
  });

  testWidgets('single cancellation reports the confirmed recipient', (
    tester,
  ) async {
    var revoked = false;
    await _directory(
      tester,
      invitations: () => [if (!revoked) _invite(_first, _email)],
      mutation: (request) {
        expect(request.url.path, endsWith('/rpc/revoke_team_invitation'));
        expect(jsonDecode(request.body), {'p_invitation_id': _first});
        expect(revoked, isFalse);
        revoked = true;
        return _json({
          'success': true,
          'status': 'revoked',
          'invitation_id': _first,
        });
      },
    );
    await tester.ensureVisible(find.text('Cancel Invite'));
    await tester.tap(find.text('Cancel Invite'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel Invitation'));
    await tester.pumpAndSettle();
    expect(revoked, isTrue);
    expect(find.text('$_email — Cancelled'), findsOneWidget);
    expect(find.text('Cancel Invite'), findsNothing);
  });

  testWidgets(
    'bulk cancellation reports confirmed, denied and unconfirmed rows',
    (tester) async {
      final pending = [
        _invite(_first, _email),
        _invite(_second, 'second@example.test'),
        _invite(_third, 'third@example.test'),
      ];
      final revoked = <Object?>[];
      await _directory(
        tester,
        invitations: () => pending,
        mutation: (request) {
          expect(request.url.path, endsWith('/rpc/revoke_team_invitation'));
          final id = (jsonDecode(request.body) as Map)['p_invitation_id'];
          revoked.add(id);
          if (id == _first) {
            pending.removeAt(0);
            return _json({
              'success': true,
              'status': 'revoked',
              'invitation_id': id,
            });
          }
          if (id == _second) {
            return _json({
              'code': '42501',
              'message': 'Permission denied',
            }, 403);
          }
          return _json({
            'success': true,
            'status': 'revoked',
            'invitation_id': _first,
          });
        },
      );
      final checkboxes = find.byIcon(Icons.check_box_outline_blank);
      await tester.tap(checkboxes.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel Invitation'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Cancel Invitations'));
      await tester.pumpAndSettle();
      expect(revoked, [_first, _second, _third]);
      expect(find.text('Invitation cancellation results'), findsOneWidget);
      expect(
        find.textContaining('first@example.test — Cancelled'),
        findsOneWidget,
      );
      expect(
        find.textContaining('second@example.test — Permission denied'),
        findsOneWidget,
      );
      expect(
        find.textContaining('third@example.test — Cancellation not confirmed'),
        findsOneWidget,
      );
    },
  );
}
