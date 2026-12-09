import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/settings/data/team_roles_repository.dart';
import 'package:threadstock/features/settings/presentation/widgets/team_access_view.dart';

const biz = '78000000-0000-4000-8000-000000000001';
const other = '78000000-0000-4000-8000-000000000002';
const actor = User(
  id: '78000000-0000-4000-8000-000000000003',
  appMetadata: {},
  userMetadata: {},
  aud: 'authenticated',
  createdAt: '2026-11-28',
);
const member = '78000000-0000-4000-8000-000000000004';
const target = '78000000-0000-4000-8000-000000000005';
const oldRole = '78000000-0000-4000-8000-000000000006';
const newRole = '78000000-0000-4000-8000-000000000007';
const membershipId = '78000000-0000-4000-8000-000000000008';
const memberName = 'QA Team Member';
const newRoleName = 'QA Birch Reader';

class _Auth extends Fake implements GoTrueClient {
  @override
  User? get currentUser => actor;
  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _Client extends SupabaseClient {
  _Client(http.Client httpClient)
    : super(
        'https://members.threadstock.test',
        'test_key',
        httpClient: httpClient,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
  final _testAuth = _Auth();
  @override
  GoTrueClient get auth => _testAuth;
}

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

MockClient _mock(FutureOr<http.Response> Function(http.Request) send) =>
    MockClient((request) async {
      final response = await send(request);
      return http.Response.bytes(
        response.bodyBytes,
        response.statusCode,
        headers: response.headers,
        request: request,
      );
    });

Map<String, Object?> _receipt({
  String business = biz,
  String user = target,
  String role = newRole,
}) => {
  'success': true,
  'business_id': business,
  'user_id': user,
  'role_id': role,
};

class _Backend {
  final writes = <(String, Object?)>[];
  final reads = <String>[];
  bool present = true;
  String? membershipStatus = 'active';
  String roleId = oldRole;
  FutureOr<http.Response> Function()? reply;
  http.Response? verificationReadError;
  bool directoryReadFails = false;

  late final repo = TeamRolesRepository(
    client: _Client(
      _mock((request) async {
        final path = request.url.pathSegments.last;
        final query = request.url.queryParameters;
        final body = request.body.isEmpty
            ? null
            : jsonDecode(request.body) as Map<String, dynamic>;
        if (request.method != 'GET' &&
            !{'list_team_members', 'list_team_invitations'}.contains(path)) {
          writes.add((path, body));
          if ({'update_team_member_role', 'remove_team_member'}.contains(path))
            return reply!();
          return _json({'message': 'Unexpected write'}, 500);
        }
        if (path == 'list_team_members') {
          if (directoryReadFails) {
            return _json({'code': 'PGRST000', 'message': 'Unavailable'}, 503);
          }
          if (body!['p_business_id'] == other) {
            return _json([
              {
                'id': other,
                'full_name': 'Other Workspace Member',
                'role_name': 'Cashier',
                'status': 'active',
              },
            ]);
          }
          return _json([
            if (present)
              {
                'id': member,
                'user_id': target,
                'full_name': memberName,
                'email': 'qa@example.test',
                'role_id': roleId,
                'role_name': roleId == oldRole ? 'Cashier' : newRoleName,
                'location_id': null,
                'status': 'active',
              },
          ]);
        }
        if (path == 'roles') {
          return _json([
            for (final (id, name) in [
              (oldRole, 'Cashier'),
              (newRole, newRoleName),
            ])
              {
                'id': id,
                'name': name,
                'business_id': biz,
                'location_scope': 'all',
                'is_system': false,
              },
          ]);
        }
        if (path == 'memberships' ||
            (path == 'team_members' && query['user_id'] != null)) {
          reads.add(path);
          expectSync(query['business_id'], 'eq.$biz');
          expectSync(query['user_id'], 'eq.$target');
          if (path == 'memberships') {
            return _json([
              if (membershipStatus != null)
                {
                  'id': membershipId,
                  'business_id': biz,
                  'user_id': target,
                  'status': membershipStatus,
                },
            ]);
          }
          if (verificationReadError case final error?) return error;
          return _json([
            if (present)
              {
                'id': member,
                'business_id': biz,
                'user_id': target,
                'role_id': roleId,
                'status': 'active',
              },
          ]);
        }
        return _json([]);
      }),
    ),
  );
}

Future<void> _open(WidgetTester tester, _Backend backend) async {
  await tester.binding.setSurfaceSize(const Size(1700, 1150));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: TeamAccessView(repository: backend.repo)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openAction(WidgetTester tester, {required bool remove}) async {
  expect(
    find.text(memberName),
    findsWidgets,
    reason: tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .join(' | '),
  );
  await tester.tap(find.byIcon(Icons.more_horiz_rounded));
  await tester.pumpAndSettle();
  await tester.tap(
    find.text(remove ? 'Remove Member' : 'Change Role & Permissions').last,
  );
  await tester.pumpAndSettle();
  if (!remove) {
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(newRoleName).last);
    await tester.pumpAndSettle();
  }
}

Future<void> _submit(WidgetTester tester, {required bool remove}) async {
  await _openAction(tester, remove: remove);
  await tester.tap(
    find.widgetWithText(FilledButton, remove ? 'Remove Member' : 'Apply Role'),
  );
  await tester.pump(const Duration(milliseconds: 500));
}

void _expectNoSuccess() {
  expect(find.textContaining('Role changed to'), findsNothing);
  expect(find.textContaining('Removed $memberName'), findsNothing);
}

void main() {
  setUp(() {
    final prefs = Directory.systemTemp.createTempSync(
      'threadstock-member-test-',
    );
    AppPreferencesService.customPrefsFilePathForTesting = prefs.uri
        .resolve('prefs.json')
        .toFilePath();
    AppPreferencesService.resetForTesting();
    addTearDown(() {
      AppPreferencesService.customPrefsFilePathForTesting = null;
      prefs.deleteSync(recursive: true);
    });
    GoogleFonts.config.allowRuntimeFetching = false;
    AuthService.instance.setAuthenticatedForTesting(user: actor);
    AuthorizationService.instance.setPermissionsForTesting(
      permissions: {'team.manage'},
    );
    CurrentBusinessService.instance.setCurrentBusinessId(biz);
  });
  tearDown(() {
    AuthService.instance.resetForTesting();
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.resetForTesting();
  });

  testWidgets('confirmed role change uses the same member and business', (
    tester,
  ) async {
    final backend = _Backend();
    backend.reply = () {
      backend.roleId = newRole;
      return _json(_receipt());
    };
    await _open(tester, backend);
    await _submit(tester, remove: false);
    await tester.pumpAndSettle();
    expect(backend.writes, hasLength(1));
    expect(backend.writes.single.$1, 'update_team_member_role');
    expect(backend.writes.single.$2, {
      'p_business_id': biz,
      'p_user_id': target,
      'p_role_id': newRole,
    });
    expect(backend.reads, ['team_members']);
    expect(
      find.text('Role changed to $newRoleName for $memberName.'),
      findsOneWidget,
    );
    expect(find.text(newRoleName), findsWidgets);
  });

  testWidgets('confirmed removal requires both server effects', (tester) async {
    final backend = _Backend();
    backend.reply = () {
      backend.membershipStatus = 'revoked';
      backend.present = false;
      return _json({'success': true});
    };
    await _open(tester, backend);
    await _submit(tester, remove: true);
    await tester.pumpAndSettle();
    expect(backend.writes, hasLength(1));
    expect(backend.writes.single.$1, 'remove_team_member');
    expect(backend.writes.single.$2, {
      'p_business_id': biz,
      'p_user_id': target,
    });
    expect(backend.reads, unorderedEquals(['memberships', 'team_members']));
    expect(find.text('Removed $memberName from the team.'), findsOneWidget);
    expect(find.text(memberName), findsNothing);
  });

  for (final remove in [false, true]) {
    final action = remove ? 'removal' : 'role change';
    testWidgets('denied $action has no fallback write or success', (
      tester,
    ) async {
      final backend = _Backend()
        ..reply = () => _json({'code': '42501', 'message': 'Denied'}, 403);
      await _open(tester, backend);
      await _submit(tester, remove: remove);
      await tester.pumpAndSettle();
      expect(backend.writes, hasLength(1));
      expect(backend.reads, isEmpty);
      expect(find.textContaining('You do not have permission'), findsOneWidget);
      expect(find.text('Refresh Team Directory'), findsNothing);
      _expectNoSuccess();
      expect(find.text(memberName), findsWidgets);
    });

    for (final code in ['42501', 'PGRST202']) {
      testWidgets(
        '$action with successful write and $code verification read needs a fresh directory',
        (tester) async {
          final backend = _Backend();
          backend.reply = () {
            backend.verificationReadError = _json({
              'code': code,
              'message': 'Verification read failed',
            }, code == '42501' ? 403 : 404);
            if (remove) {
              backend.membershipStatus = 'revoked';
              backend.present = false;
              return _json({'success': true});
            }
            backend.roleId = newRole;
            return _json(_receipt());
          };
          await _open(tester, backend);
          await _submit(tester, remove: remove);
          await tester.pumpAndSettle();
          expect(backend.reads, [if (remove) 'memberships', 'team_members']);
          expect(backend.writes, hasLength(1));
          _expectNoSuccess();
          expect(
            find.textContaining('did not confirm the member change'),
            findsOneWidget,
          );
          expect(
            find.textContaining('You do not have permission'),
            findsNothing,
          );
          expect(
            find.text('This action is unavailable on the connected server.'),
            findsNothing,
          );

          await tester.tap(find.byIcon(Icons.more_horiz_rounded));
          await tester.pumpAndSettle();
          for (final action in ['Change Role & Permissions', 'Remove Member']) {
            final menuItem = find.ancestor(
              of: find.text(action),
              matching: find.byWidgetPredicate(
                (widget) => widget is PopupMenuItem,
              ),
            );
            expect(tester.widget<PopupMenuItem>(menuItem).enabled, isFalse);
          }
          await tester.tapAt(const Offset(2, 2));
          await tester.pumpAndSettle();

          backend.directoryReadFails = true;
          await tester.tap(find.text('Refresh Team Directory'));
          await tester.pumpAndSettle();
          expect(find.text('Could not load Team Directory.'), findsOneWidget);
          expect(find.byIcon(Icons.more_horiz_rounded), findsNothing);
          backend.directoryReadFails = false;
          await tester.tap(find.widgetWithText(TextButton, 'Retry'));
          await tester.pumpAndSettle();
          expect(find.text('Refresh Team Directory'), findsNothing);
          if (remove) {
            expect(find.text(memberName), findsNothing);
          } else {
            expect(find.text(newRoleName), findsWidgets);
            await tester.tap(find.byIcon(Icons.more_horiz_rounded));
            await tester.pumpAndSettle();
            final roleAction = find.ancestor(
              of: find.text('Change Role & Permissions'),
              matching: find.byWidgetPredicate(
                (widget) => widget is PopupMenuItem,
              ),
            );
            expect(tester.widget<PopupMenuItem>(roleAction).enabled, isTrue);
          }
          _expectNoSuccess();
          expect(backend.writes, hasLength(1));
        },
      );
    }

    testWidgets('late $action response leaves the new workspace alone', (
      tester,
    ) async {
      final pending = Completer<http.Response>();
      final backend = _Backend()..reply = () => pending.future;
      await _open(tester, backend);
      await _submit(tester, remove: remove);
      expect(backend.writes, hasLength(1));
      _expectNoSuccess();
      CurrentBusinessService.instance.setCurrentBusinessId(other);
      await tester.pump();
      pending.complete(_json(remove ? {'success': true} : _receipt()));
      await tester.pumpAndSettle();
      expect(backend.reads, isEmpty);
      expect(find.text('Other Workspace Member'), findsWidgets);
      expect(find.text(memberName), findsNothing);
      _expectNoSuccess();
      expect(find.textContaining('did not confirm'), findsNothing);
    });
  }

  testWidgets('confirmation opened in another workspace sends no write', (
    tester,
  ) async {
    final backend = _Backend();
    await _open(tester, backend);
    await _openAction(tester, remove: true);
    CurrentBusinessService.instance.setCurrentBusinessId(other);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove Member'));
    await tester.pumpAndSettle();
    expect(backend.writes, isEmpty);
    expect(find.text('Other Workspace Member'), findsWidgets);
    _expectNoSuccess();
  });

  testWidgets('missing removal RPC stays unavailable without a fallback', (
    tester,
  ) async {
    final backend = _Backend()
      ..reply = () => _json({'code': 'PGRST202', 'message': 'Missing'}, 404);
    await _open(tester, backend);
    await _submit(tester, remove: true);
    await tester.pumpAndSettle();
    expect(backend.writes, hasLength(1));
    expect(backend.reads, isEmpty);
    expect(
      find.text('This action is unavailable on the connected server.'),
      findsOneWidget,
    );
    expect(find.text(memberName), findsWidgets);
    _expectNoSuccess();
  });

  testWidgets('revoking team management suppresses a pending confirmation', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    final backend = _Backend()..reply = () => pending.future;
    await _open(tester, backend);
    await _submit(tester, remove: false);
    AuthorizationService.instance.setPermissionsForTesting(
      permissions: {'team.view'},
    );
    pending.complete(_json(_receipt()));
    await tester.pumpAndSettle();
    expect(backend.writes, hasLength(1));
    expect(backend.reads, isEmpty);
    expect(find.byIcon(Icons.more_horiz_rounded), findsNothing);
    expect(find.text(memberName), findsWidgets);
    _expectNoSuccess();
  });

  for (final (name, receipt) in [
    ('wrong business', _receipt(business: other)),
    ('wrong user', _receipt(user: other)),
    ('wrong role', _receipt(role: other)),
    ('unchanged saved role', _receipt()),
  ]) {
    testWidgets('rejects $name in role confirmation', (tester) async {
      final backend = _Backend()..reply = () => _json(receipt);
      await _open(tester, backend);
      await _submit(tester, remove: false);
      await tester.pumpAndSettle();
      expect(backend.writes, hasLength(1));
      expect(find.textContaining('did not confirm'), findsOneWidget);
      _expectNoSuccess();
      expect(find.text(memberName), findsWidgets);
      expect(find.text('Refresh Team Directory'), findsOneWidget);
      await tester.tap(find.text('Refresh Team Directory'));
      await tester.pumpAndSettle();
      expect(find.text('Refresh Team Directory'), findsNothing);
      expect(backend.writes, hasLength(1));
    });
  }

  for (final (state, status, present) in [
    ('a remaining team row', 'revoked', true),
    ('an active membership', 'active', false),
    ('a missing membership', null, false),
  ]) {
    testWidgets('removal remains unconfirmed with $state', (tester) async {
      final backend = _Backend();
      backend.reply = () {
        backend.membershipStatus = status;
        backend.present = present;
        return _json({'success': true});
      };
      await _open(tester, backend);
      await _submit(tester, remove: true);
      await tester.pumpAndSettle();
      expect(backend.writes, hasLength(1));
      expect(find.textContaining('did not confirm'), findsOneWidget);
      _expectNoSuccess();
    });
  }
}
