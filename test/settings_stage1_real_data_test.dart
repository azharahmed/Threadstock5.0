import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/settings/data/business_profile_repository.dart';
import 'package:threadstock/features/settings/presentation/pages/settings_page.dart';
import 'package:threadstock/features/settings/presentation/widgets/roles_permissions_view.dart';
import 'package:threadstock/features/settings/presentation/widgets/settings_search_results_view.dart';

import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/settings/data/team_roles_repository.dart';
import 'package:threadstock/features/settings/presentation/widgets/team_access_view.dart';

const businessA = '00000000-0000-4000-8000-000000000011';
const businessB = '00000000-0000-4000-8000-000000000022';
const locationA = '00000000-0000-4000-8000-000000000033';
const locationB = '00000000-0000-4000-8000-000000000044';
const roleA = '00000000-0000-4000-8000-000000000055';

class _Auth extends Fake implements GoTrueClient {
  @override
  User? get currentUser => const User(
    id: 'settings-qa-user',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-11-24',
  );

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _Client extends SupabaseClient {
  _Client(Future<http.Response> Function(http.Request) respond)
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
  @override
  Future<List<StockLocation>> getLocations({
    String? businessId,
    bool onlyActive = true,
    bool requireFresh = false,
  }) async {
    expectSync(requireFresh, isTrue);
    return const [
      StockLocation(
        id: locationA,
        businessId: businessA,
        name: 'North Studio',
        locationType: 'retail_store',
        status: 'active',
      ),
      StockLocation(
        id: locationB,
        businessId: businessB,
        name: 'Foreign Studio',
        locationType: 'retail_store',
        status: 'active',
      ),
    ];
  }
}

Map<String, Object> _role(
  String name, {
  String business = businessA,
  String scope = 'selected',
}) => {
  'id': roleA,
  'business_id': business,
  'name': name,
  'is_system': false,
  'location_scope': scope,
};

http.Response _json(Object response, {int status = 200}) => http.Response(
  jsonEncode(response),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, Object?> _invite(String id, String email, {String? locationId}) => {
  'id': id,
  'business_id': businessA,
  'email': email,
  'role_id': roleA,
  'role_name': 'Studio Manager',
  'status': 'pending',
  'location_id': locationId,
  'created_at': '2026-11-24T00:00:00Z',
};

Future<void> _desktop(WidgetTester tester, Widget screen) async {
  await tester.binding.setSurfaceSize(const Size(1600, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
}

void main() {
  testWidgets(
    'tax search offers verified settings and no unsupported shortcuts',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1426, 893));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final sections = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsSearchResultsView(onSelectSection: sections.add),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Default Location Tax assignment'), findsNothing);
      expect(find.text('Automatic Tax Assignment Rules'), findsNothing);
      expect(find.text('Tax-inclusive Pricing toggles'), findsNothing);
      await tester.tap(find.text('Taxes & Currency Settings'));
      expect(sections, ['taxes_currency']);
    },
  );

  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    CurrentBusinessService.instance.setCurrentBusinessId(businessA);
  });
  tearDown(() {
    TeamRolesRepository.clearTestingFixtures();
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.resetForTesting();
  });

  testWidgets('Settings-only user sees denial instead of directory rows', (
    tester,
  ) async {
    AuthorizationService.instance.setPermissionsForTesting(
      permissions: {'settings.view'},
    );
    TeamRolesRepository.setTestingFixtures(
      members: const [
        TeamMemberRecord(
          id: 'member-a',
          fullName: 'Private Directory Member',
          email: 'fixture@example.test',
          roleName: 'Owner',
          locationName: 'All Locations',
          status: 'Active',
        ),
      ],
    );
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SettingsPage(initialSection: 'team_directory')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Team Directory access denied'), findsOneWidget);
    expect(find.text('Private Directory Member'), findsNothing);
  });

  test('an explicitly empty role read stays empty', () async {
    TeamRolesRepository.setTestingFixtures(roles: const []);
    expect(
      await TeamRolesRepository.instance.getRoles(businessId: businessA),
      isEmpty,
    );
  });

  testWidgets(
    'saved same-business location assignment initializes the role editor checkbox',
    (tester) async {
      final repo = TeamRolesRepository(
        client: _Client((request) async {
          final path = request.url.path;
          if (path.endsWith('/roles')) return _json([_role('Studio Manager')]);
          if (path.endsWith('/role_locations')) {
            expectSync(request.url.queryParameters['role_id'], contains(roleA));
            expectSync(
              request.url.queryParameters['locations.business_id'],
              'eq.$businessA',
            );
            return _json([
              {'role_id': roleA, 'location_id': locationA},
            ]);
          }
          return _json([]);
        }),
      );
      await _desktop(
        tester,
        RolesPermissionsView(
          repository: repo,
          locationsRepository: _Locations(),
        ),
      );
      await tester.pumpAndSettle();
      final roleLocationsTab = find.text('Locations').last;
      await tester.ensureVisible(roleLocationsTab);
      await tester.tap(roleLocationsTab);
      await tester.pumpAndSettle();
      final location = find.widgetWithText(CheckboxListTile, 'North Studio');
      expect(location, findsOneWidget);
      expect(tester.widget<CheckboxListTile>(location).value, isTrue);
      expect(find.text('Foreign Studio'), findsNothing);
    },
  );

  testWidgets(
    'directory resolves saved invitation scope and displays only verified role grants',
    (tester) async {
      AuthorizationService.instance.setPermissionsForTesting(
        permissions: {'team.manage'},
      );
      final repo = TeamRolesRepository(
        client: _Client((request) async {
          final path = request.url.path;
          if (path.endsWith('/roles')) return _json([_role('Studio Manager')]);
          if (path.endsWith('/role_permissions')) {
            expectSync(request.url.queryParameters['role_id'], contains(roleA));
            return _json([
              {
                'role_id': roleA,
                'permissions': {'code': 'inventory.view'},
              },
            ]);
          }
          if (path.endsWith('/business_invitations')) {
            return _json([
              {'id': 'three', 'location_was_assigned': false},
            ]);
          }
          if (path.endsWith('/list_team_invitations'))
            return _json([
              _invite('one', 'restricted@example.test', locationId: locationA),
              _invite('two', 'missing@example.test', locationId: locationB),
              _invite('three', 'wide@example.test'),
              _invite('four', 'unknown@example.test'),
            ]);
          return _json([]);
        }),
      );
      await _desktop(
        tester,
        TeamAccessView(repository: repo, locationsRepository: _Locations()),
      );
      await tester.pumpAndSettle();
      expect(find.text('North Studio'), findsWidgets);
      expect(find.text('Location unavailable'), findsOneWidget);
      expect(find.text('All Locations'), findsOneWidget);
      expect(find.text('Location scope unavailable'), findsOneWidget);
      expect(find.text('Foreign Studio'), findsNothing);
      expect(find.text('View Inventory'), findsOneWidget);
      expect(find.text('Direct billing control'), findsNothing);
    },
  );

  testWidgets(
    'All Locations invitation for a Cedar-only role is labelled as invitation location',
    (tester) async {
      AuthorizationService.instance.setPermissionsForTesting(
        permissions: {'team.manage'},
      );
      const roleName = 'QA Studio Reader';
      const cedar = 'QA Cedar Studio';
      const memberEmail = 'cedar-member@example.test';
      const invitationEmail = 'all-locations-invite@example.test';
      final repo = TeamRolesRepository(
        client: _Client((request) async {
          final path = request.url.path;
          if (path.endsWith('/roles')) return _json([_role(roleName)]);
          if (path.endsWith('/role_locations')) {
            return _json([
              {'role_id': roleA, 'location_id': locationA},
            ]);
          }
          if (path.endsWith('/list_team_members')) {
            return _json([
              {
                'id': 'cedar-member',
                'full_name': 'Cedar Member',
                'email': memberEmail,
                'role_id': roleA,
                'role_name': roleName,
                'location_id': locationA,
                'location_name': cedar,
                'status': 'active',
              },
            ]);
          }
          if (path.endsWith('/list_team_invitations')) {
            return _json([_invite('wide', invitationEmail)]);
          }
          if (path.endsWith('/business_invitations')) {
            return _json([
              {'id': 'wide', 'location_was_assigned': false},
            ]);
          }
          return _json([]);
        }),
      );
      await _desktop(tester, TeamAccessView(repository: repo));
      await tester.pumpAndSettle();

      Finder locationValue(String label, String value) {
        final locationLabel = find.text(label);
        expect(locationLabel, findsOneWidget);
        return find.descendant(
          of: find
              .ancestor(of: locationLabel, matching: find.byType(Row))
              .first,
          matching: find.text(value),
        );
      }

      await tester.tap(find.text(invitationEmail));
      await tester.pumpAndSettle();
      expect(
        locationValue('Invitation location', 'All Locations'),
        findsOneWidget,
      );
      expect(find.text('Primary Node Access'), findsNothing);
      expect(find.text('Member location'), findsNothing);

      await tester.tap(find.text(memberEmail));
      await tester.pumpAndSettle();
      expect(locationValue('Member location', cedar), findsOneWidget);
      expect(find.text('Invitation location'), findsNothing);
      expect(find.text('Primary Node Access'), findsNothing);
    },
  );

  testWidgets(
    'active Cedar role separates unset and unresolved member location',
    (tester) async {
      AuthorizationService.instance.setPermissionsForTesting(
        permissions: {'team.view'},
      );
      final repo = TeamRolesRepository(
        client: _Client((request) async {
          switch (request.url.pathSegments.last) {
            case 'roles':
              return _json([_role('Cedar Reader')]);
            case 'role_locations':
              return _json([
                {'role_id': roleA, 'location_id': locationA},
              ]);
            case 'list_team_members':
              return _json([
                {
                  'id': 'unset',
                  'full_name': 'Unset Member',
                  'email': 'unset@example.test',
                  'role_id': roleA,
                  'role_name': 'Cedar Reader',
                  'status': 'active',
                  'location_id': null,
                  'location_name': 'All Locations',
                },
                {
                  'id': 'unknown',
                  'full_name': 'Unknown Member',
                  'email': 'unknown@example.test',
                  'role_id': 'missing-role',
                  'status': 'active',
                },
              ]);
            default:
              return _json([]);
          }
        }),
      );
      await _desktop(
        tester,
        TeamAccessView(repository: repo, locationsRepository: _Locations()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Not assigned'), findsNWidgets(2));
      expect(find.text('All Locations'), findsNothing);
      expect(find.text('Operational access'), findsOneWidget);
      expect(find.text('North Studio'), findsOneWidget);
      await tester.tap(find.text('unknown@example.test'));
      await tester.pumpAndSettle();
      expect(find.text('Location unavailable'), findsNWidgets(2));
      expect(find.text('Operational access unavailable'), findsOneWidget);
      expect(find.text('North Studio'), findsNothing);
    },
  );

  testWidgets('distinct backend-denied, failed and empty directory reads', (
    tester,
  ) async {
    AuthorizationService.instance.setPermissionsForTesting(
      permissions: {'team.view'},
    );
    var status = 503;
    final repo = TeamRolesRepository(
      client: _Client((request) async {
        if (request.url.path.endsWith('/list_team_members') && status != 200) {
          return _json({
            'code': status == 403 ? '42501' : 'PGRST000',
            'message': 'Fixture error',
          }, status: status);
        }
        return _json([]);
      }),
    );
    await _desktop(tester, TeamAccessView(repository: repo));
    await tester.pumpAndSettle();
    expect(find.text('Could not load Team Directory.'), findsOneWidget);
    expect(find.text('Member Details'), findsNothing);
    status = 200;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No team members found'), findsOneWidget);
    expect(find.text('Member Details'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    status = 403;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TeamAccessView(repository: repo)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Team Directory access denied'), findsOneWidget);
  });

  testWidgets('a late role response cannot replace the new workspace roles', (
    tester,
  ) async {
    final oldResponse = Completer<http.Response>();
    var oldStarted = false;
    final repo = TeamRolesRepository(
      client: _Client((request) async {
        if (request.url.path.endsWith('/roles')) {
          if (request.url.queryParameters['business_id'] == 'eq.$businessA') {
            oldStarted = true;
            return oldResponse.future;
          }
          return _json([
            _role('Current Workspace Role', business: businessB, scope: 'all'),
          ]);
        }
        return _json([]);
      }),
    );
    await _desktop(
      tester,
      RolesPermissionsView(repository: repo, locationsRepository: _Locations()),
    );
    await tester.pump();
    expect(oldStarted, isTrue);
    CurrentBusinessService.instance.setCurrentBusinessId(businessB);
    await tester.pumpAndSettle();
    expect(
      find.text('Current Workspace Role'),
      findsWidgets,
      reason: tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data)
          .join(' | '),
    );
    oldResponse.complete(_json([_role('Old Workspace Role')]));
    await tester.pumpAndSettle();
    expect(find.text('Old Workspace Role'), findsNothing);
    expect(
      find.text('Current Workspace Role'),
      findsWidgets,
      reason: tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data)
          .join(' | '),
    );
  });

  test(
    'Business Profile labels cached values and keeps them out of verified tax data',
    () async {
      var failProfiles = false;
      final repo = BusinessProfileRepository(
        client: _Client((request) async {
          final path = request.url.path;
          if (path.endsWith('/businesses'))
            return _json({
              'id': businessA,
              'legal_name': 'Confirmed Boutique',
              'currency_code': 'USD',
            });
          if (path.endsWith('/business_profile_settings')) {
            if (failProfiles)
              return _json({
                'code': 'PGRST000',
                'message': 'Unavailable',
              }, status: 503);
            return _json({
              'display_name': 'Saved Boutique',
              'primary_currency': 'SGD',
            });
          }
          if (path.endsWith('/business_commerce_profiles'))
            return _json({'gst_registered': true, 'tax_system': 'Fixture Tax'});
          return _json([]);
        }),
      );
      final fresh = await repo.loadProfile(businessId: businessA);
      expect(fresh['display_name'], 'Saved Boutique');
      failProfiles = true;
      final cached = await repo.loadProfile(businessId: businessA);
      expect(cached['display_name'], 'Saved Boutique');
      expect(cached['profile_read_status'], 'cached');
      expect(cached['cached_profile_fields'], [
        'display_name',
        'primary_currency',
      ]);
      expect((cached['verified_tax_settings'] as Map)['currency'], 'USD');
    },
  );

  testWidgets('failed role read can recover to a genuinely empty list', (
    tester,
  ) async {
    var available = false;
    final repo = TeamRolesRepository(
      client: _Client(
        (request) async => available
            ? _json([])
            : _json({
                'code': 'PGRST000',
                'message': 'Fixture unavailable',
              }, status: 503),
      ),
    );
    await _desktop(tester, RolesPermissionsView(repository: repo));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not load roles and location assignments.'),
      findsOneWidget,
    );
    expect(find.text('Owner'), findsNothing);
    available = true;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No roles saved for this business.'), findsOneWidget);
    expect(find.text('Owner'), findsNothing);
  });

  testWidgets(
    'a late directory response cannot replace the new workspace directory',
    (tester) async {
      AuthorizationService.instance.setPermissionsForTesting(
        permissions: {'team.view'},
      );
      final oldResponse = Completer<http.Response>();
      var oldStarted = false;
      final repo = TeamRolesRepository(
        client: _Client((request) async {
          if (request.url.path.endsWith('/list_team_members')) {
            if ((jsonDecode(request.body) as Map)['p_business_id'] ==
                businessA) {
              oldStarted = true;
              return oldResponse.future;
            }
            return _json([
              {
                'id': 'new',
                'full_name': 'Current Directory Person',
                'status': 'active',
              },
            ]);
          }
          return _json([]);
        }),
      );
      await _desktop(tester, TeamAccessView(repository: repo));
      await tester.pump();
      expect(oldStarted, isTrue);
      CurrentBusinessService.instance.setCurrentBusinessId(businessB);
      await tester.pumpAndSettle();
      expect(find.text('Current Directory Person'), findsWidgets);
      oldResponse.complete(
        _json([
          {
            'id': 'old',
            'full_name': 'Previous Directory Person',
            'status': 'active',
          },
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.text('Previous Directory Person'), findsNothing);
      expect(find.text('Current Directory Person'), findsWidgets);
    },
  );

  testWidgets(
    'document and workspace security placeholders are explicitly unavailable',
    (tester) async {
      await _desktop(
        tester,
        const SettingsPage(initialSection: 'documents_templates'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Document sequence settings'), findsOneWidget);
      expect(find.text('Unavailable'), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SettingsPage(initialSection: 'security_sso')),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Workspace authentication and session policies'),
        findsOneWidget,
      );
      expect(find.text('Unavailable'), findsOneWidget);
    },
  );
}
