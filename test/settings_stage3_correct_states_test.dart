import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/router/app_router.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/app/widgets/threadstock_dropdown.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/app_bootstrap_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/core/navigation/navigation_guard.dart';
import 'package:threadstock/core/widgets/safe_image.dart';
import 'package:threadstock/features/auth/presentation/pages/accept_invitation_page.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/onboarding/data/onboarding_repository.dart';
import 'package:threadstock/features/onboarding/presentation/pages/onboarding_page.dart';
import 'package:threadstock/features/sales/presentation/active_sale_session.dart';
import 'package:threadstock/features/sales/presentation/widgets/new_sale_view.dart';

const a = '00000000-0000-4000-8000-000000000010';
const b = '00000000-0000-4000-8000-000000000020';
const cedar = '00000000-0000-4000-8000-000000000030';
const birch = '00000000-0000-4000-8000-000000000040';
const harbor = '00000000-0000-4000-8000-000000000050';
const recipient = '00000000-0000-4000-8000-000000000060';
const otherActor = '00000000-0000-4000-8000-000000000061';
const owner = '00000000-0000-4000-8000-000000000070';
const role = '00000000-0000-4000-8000-000000000080';
const _complete = '2026-11-28T12:00:00Z';
const _harborLogo =
    'https://test.threadstock.local/storage/v1/object/public/product-media/$b/company/harbor.png';

class _InMemoryPkceStorage implements GotrueAsyncStorage {
  final _values = <String, String>{};

  @override
  Future<String?> getItem({required String key}) async => _values[key];

  @override
  Future<void> setItem({required String key, required String value}) async {
    _values[key] = value;
  }

  @override
  Future<void> removeItem({required String key}) async {
    _values.remove(key);
  }
}

class _WorkspaceBackend {
  int accepts = 0;
  bool completionFails = false;
  bool locationFails = false;
  bool incomplete = false;
  String actor = recipient;
  String scope = 'selected';
  bool authorizationFails = false;
  List<String> assigned = [cedar];
  Completer<void>? holdLocations;
  Completer<void>? holdHarborProfile;
  Completer<void>? holdHarborLogo;
  bool denyHarborProfile = false;
  bool harborStorageFails = false;
  final logoPrefixes = <String>[];

  Map<String, Object> get user => {
    'id': actor,
    'aud': 'authenticated',
    'email': 'recipient@example.test',
    'app_metadata': <String, String>{},
    'user_metadata': <String, String>{},
    'created_at': _complete,
  };

  Future<http.Response> respond(http.Request request) async {
    final query = request.url.queryParameters;
    final select = query['select'] ?? '';
    final singular =
        request.headers['accept']?.contains('object+json') ?? false;
    final biz = (query['business_id'] ?? query['id']) == 'eq.$b' ? b : a;
    final business = {
      'id': biz,
      'legal_name': biz == a ? 'Cedar Atelier' : 'Harbor Atelier',
      'owner_user_id': biz == a && incomplete ? actor : owner,
    };
    http.Response json(Object? value, [int status = 200]) => http.Response(
      jsonEncode(value),
      status,
      request: request,
      headers: {'content-type': 'application/json'},
    );
    final resource = request.url.pathSegments.last;
    if (request.url.path == '/storage/v1/object/list/product-media') {
      final prefix = jsonDecode(request.body)['prefix'] as String;
      logoPrefixes.add(prefix);
      if (prefix != '$b/company') return json([]);
      await holdHarborLogo?.future;
      if (harborStorageFails) {
        return json({'message': 'Storage unavailable'}, 503);
      }
      return json([
        {'id': 'harbor-logo', 'name': 'harbor.png', 'created_at': _complete},
      ]);
    }
    switch (resource) {
      case 'token':
        final payload = base64Url
            .encode(utf8.encode(jsonEncode({'sub': actor, 'exp': 4102444800})))
            .replaceAll('=', '');
        return json({
          'access_token': 'e30.$payload.mock',
          'refresh_token': 'mock',
          'expires_in': 3600,
          'token_type': 'bearer',
          'user': user,
        });
      case 'user':
        return json(user);
      case 'logout':
        return http.Response('', 204, request: request);
      case 'accept_team_invitation':
        accepts++;
        return json({'success': true, 'business_id': a});
      case 'businesses':
        if (query.containsKey('owner_user_id') &&
            business['owner_user_id'] != actor) {
          return json(singular ? null : []);
        }
        return json(singular ? business : [business]);
      case 'memberships':
        final membership = {
          'business_id': biz,
          'status': 'active',
          'businesses': business,
        };
        return json(singular ? membership : [membership]);
      case 'team_members':
        if (authorizationFails)
          return json({'message': 'Authorization read failed'}, 403);
        final member = {
          'id': 'member',
          'status': 'active',
          'role_id': role,
          'roles': {
            'id': role,
            'name': 'Studio Reader',
            'location_scope': scope,
          },
        };
        return json(singular ? member : [member]);
      case 'role_permissions':
        return json([
          {
            'permissions': {'code': 'inventory.view'},
          },
        ]);
      case 'role_locations':
        return json([
          for (final id in assigned) {'location_id': id},
        ]);
      case 'locations':
        if (biz == a && select == '*') {
          final wait = holdLocations;
          if (wait != null) await wait.future;
          if (locationFails)
            return json({'message': 'Location read failed'}, 503);
        }
        return json([
          for (final (id, name)
              in biz == a
                  ? [(birch, 'Birch'), (cedar, 'Cedar')]
                  : [(harbor, 'Harbor')])
            {'id': id, 'business_id': biz, 'name': name, 'status': 'active'},
        ]);
      case 'business_profile_settings':
        if (biz == b && denyHarborProfile) {
          return json({'code': '42501', 'message': 'Permission denied'}, 403);
        }
        if (biz == b) await holdHarborProfile?.future;
        final profile = {
          'display_name': biz == a ? 'Cedar Workspace' : 'Harbor Workspace',
        };
        return json(singular ? profile : [profile]);
      case 'business_commerce_profiles':
        if (completionFails)
          return json({'message': 'Completion read failed'}, 503);
        if (incomplete && biz == a) return json([]);
        return json([
          {
            'business_id': biz,
            'sales_channels': ['Online'],
          },
        ]);
      case 'onboarding_sessions':
        final sessions = [
          for (var i = 0; i < (biz == a ? 3 : 1); i++)
            {
              'business_id': biz,
              'status': 'complete',
              'completed_at': _complete,
              'team_setup_status': 'skipped',
              'inventory_start_method': 'manual',
            },
        ];
        if (singular && sessions.length > 1 && query['limit'] != '1') {
          return json({
            'code': 'PGRST116',
            'message': 'Multiple rows returned',
          }, 406);
        }
        return json(
          singular
              ? sessions.first
              : query['limit'] == '1'
              ? sessions.take(1).toList()
              : sessions,
        );
      default:
        return json(singular ? null : []);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _WorkspaceBackend backend;
  SupabaseClient sb() => Supabase.instance.client;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await Supabase.initialize(
      url: 'https://test.threadstock.local',
      publishableKey: 'mock-key',
      httpClient: MockClient((request) => backend.respond(request)),
      authOptions: FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        persistSession: false,
        pkceAsyncStorage: _InMemoryPkceStorage(),
      ),
    );
  });

  setUp(() async {
    backend = _WorkspaceBackend();
    ActiveSaleSession.instance.clear();
    AppPreferencesService.resetForTesting();
    LocationRepository.clearTestingLocations();
    AppBootstrapService.resetForTesting();
    NavigationGuard.resetForTesting();
    CurrentBusinessService.instance.resetForTesting();
    OnboardingRepository.instance.clearCache();
    AuthorizationService.instance.resetForTesting();
    AuthService.instance.resetForTesting();
    final login = await sb().auth.signInWithPassword(
      email: 'recipient@example.test',
      password: 'mock',
    );
    AuthService.instance.setAuthenticatedForTesting(
      user: login.user,
      session: login.session,
    );
    CurrentBusinessService.instance.setCurrentBusinessId(a);
    await AuthorizationService.instance.refreshAuthorization(businessId: a);
  });

  tearDown(() async {
    await sb().auth.signOut();
    AuthService.instance.resetForTesting();
    AppBootstrapService.resetForTesting();
    AuthorizationService.instance.resetForTesting();
  });
  tearDownAll(() => Supabase.instance.dispose());

  Future<void> desktop(
    WidgetTester tester,
    Widget child, {
    bool router = false,
    bool settle = true,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1500, 990));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: child,
        onGenerateRoute: router ? AppRouter.onGenerateRoute : null,
        navigatorObservers: [if (router) NavigationGuard.observer],
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  Finder sidebarLogo(String source) => find.byWidgetPredicate(
    (widget) => widget is SafeImage && widget.source == source,
  );

  Future<void> selectHarbor() async {
    await AppPreferencesService.instance.setCompanyLogoUrl(a, null);
    await AppPreferencesService.instance.setCompanyLogoUrl(b, null);
    backend.denyHarborProfile = true;
    backend.assigned = [harbor];
    CurrentBusinessService.instance.setCurrentBusinessId(b);
    await AuthorizationService.instance.refreshAuthorization(businessId: b);
  }

  testWidgets(
    'direct Harbor workspace loads the sidebar logo without Settings access',
    (tester) async {
      await selectHarbor();
      final preferences = AppPreferencesService.instance;
      expect(preferences.getCompanyLogoUrl(b), isNull);
      expect(AuthorizationService.instance.can('settings.view'), isFalse);

      // A denied page avoids incidental Overview or Profile logo reads.
      await desktop(tester, const AppShell(initialIndex: 9));

      expect(sidebarLogo(_harborLogo), findsOneWidget);
      expect(preferences.getCompanyLogoUrl(b), _harborLogo);
      expect(preferences.getCompanyLogoUrl(a), isNull);
      expect(backend.logoPrefixes, ['$b/company']);
      expect(AuthorizationService.instance.can('settings.view'), isFalse);
    },
  );

  testWidgets('failed sidebar Storage read keeps the confirmed logo', (
    tester,
  ) async {
    await selectHarbor();
    backend.harborStorageFails = true;
    final preferences = AppPreferencesService.instance;
    await preferences.setCompanyLogoUrl(b, _harborLogo);

    await desktop(tester, const AppShell(initialIndex: 9));

    expect(backend.logoPrefixes, ['$b/company']);
    expect(sidebarLogo(_harborLogo), findsOneWidget);
    expect(preferences.getCompanyLogoUrl(b), _harborLogo);
  });

  testWidgets('late Harbor sidebar logo cannot survive a business switch', (
    tester,
  ) async {
    await selectHarbor();
    final pending = backend.holdHarborLogo = Completer<void>();
    await desktop(tester, const AppShell(initialIndex: 9));
    expect(backend.logoPrefixes, ['$b/company']);
    expect(sidebarLogo(_harborLogo), findsNothing);

    backend.assigned = [cedar];
    CurrentBusinessService.instance.setCurrentBusinessId(a);
    await AuthorizationService.instance.refreshAuthorization(businessId: a);
    pending.complete();
    await tester.pumpAndSettle();

    expect(sidebarLogo(_harborLogo), findsNothing);
    expect(AppPreferencesService.instance.getCompanyLogoUrl(b), isNull);
    expect(backend.logoPrefixes, ['$b/company', '$a/company']);
  });

  for (final stale in [false, true]) {
    testWidgets(
      'accepted recipient enters completed multi-session business (stale=$stale)',
      (tester) async {
        if (stale) {
          await OnboardingRepository.instance.loadProgressForBusiness(b);
          expect(OnboardingRepository.instance.currentProgress.businessId, b);
        }
        AppBootstrapService.setLastResultForTesting(
          const BootstrapResult(
            initialRoute: AppRoutes.onboarding,
            isOnboardingCompleted: false,
            resumeStep: 1,
          ),
        );
        await desktop(
          tester,
          const AcceptInvitationPage(initialToken: 'mock-invite'),
          router: true,
        );
        await tester.tap(find.byKey(const Key('invite_accept_button')));
        await tester.pumpAndSettle();
        expect(backend.accepts, 1);
        expect(find.byType(AppShell), findsOneWidget);
        expect(find.byType(OnboardingPage), findsNothing);
        expect(CurrentBusinessService.instance.currentBusinessId, a);
        expect(AuthorizationService.instance.hasLocationAccess(cedar), isTrue);
      },
    );
  }

  testWidgets('accepted invitation survives failed workspace read and retry', (
    tester,
  ) async {
    backend.completionFails = true;
    AppBootstrapService.setLastResultForTesting(
      const BootstrapResult(
        initialRoute: AppRoutes.onboarding,
        isOnboardingCompleted: false,
        resumeStep: 1,
      ),
    );
    await desktop(
      tester,
      const AcceptInvitationPage(initialToken: 'mock-invite'),
      router: true,
    );
    await tester.tap(find.byKey(const Key('invite_accept_button')));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingPage), findsNothing);
    expect(find.text('Retry workspace'), findsOneWidget);
    backend.completionFails = false;
    await tester.tap(find.text('Retry workspace'));
    await tester.pumpAndSettle();
    expect(find.byType(AppShell), findsOneWidget);
    expect(backend.accepts, 1);
  });

  test(
    'bootstrap rejects an unauthorized saved location and applies both contexts',
    () async {
      CurrentBusinessService.instance.setSelectedLocation(birch);
      final result = await AppBootstrapService.bootstrap(client: sb());
      expect(result.initialRoute, AppRoutes.overview);
      expect(CurrentBusinessService.instance.currentLocationId, cedar);
      expect(CurrentBusinessService.instance.currentInventoryLocationId, cedar);
    },
  );

  test('genuinely incomplete owner still resumes onboarding', () async {
    backend.incomplete = true;
    final result = await AppBootstrapService.bootstrap(client: sb());
    expect(result.initialRoute, AppRoutes.onboardingCommerce);
  });

  test(
    'bootstrap with no grant clears saved context after loading progress',
    () async {
      CurrentBusinessService.instance.setSelectedLocation(birch);
      backend.assigned = [];
      await AuthorizationService.instance.refreshAuthorization(
        forceRefresh: true,
      );
      final result = await AppBootstrapService.bootstrap(client: sb());
      expect(result.initialRoute, AppRoutes.overview);
      expect(CurrentBusinessService.instance.currentLocationId, isNull);
      expect(
        CurrentBusinessService.instance.currentInventoryLocationId,
        'none',
      );
    },
  );

  final topbar = find.byKey(const ValueKey('topbar_location_dropdown'));
  ThreadStockDropdown<String> dropdown(WidgetTester tester) =>
      tester.widget(topbar);

  testWidgets('shell hides the previous workspace name during a switch', (
    tester,
  ) async {
    await desktop(tester, const AppShell());
    expect(find.text('CEDAR WORKSPACE'), findsOneWidget);

    final wait = backend.holdHarborProfile = Completer<void>();
    backend.assigned = [harbor];
    CurrentBusinessService.instance.setCurrentBusinessId(b);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('CEDAR WORKSPACE'), findsNothing);
    expect(find.text('HARBOR WORKSPACE'), findsNothing);

    wait.complete();
    await tester.pumpAndSettle();
    expect(find.text('HARBOR WORKSPACE'), findsOneWidget);
  });

  for (final preference in [birch, 'all']) {
    testWidgets(
      'shell restores only Cedar from $preference and clears revoked scope',
      (tester) async {
        CurrentBusinessService.instance.setSelectedLocation(preference);
        await desktop(tester, const AppShell());
        expect(dropdown(tester).value, cedar);
        expect(dropdown(tester).items.map((item) => item.value), [cedar]);
        expect(
          find.descendant(of: topbar, matching: find.text('Cedar')),
          findsOneWidget,
        );
        expect(CurrentBusinessService.instance.currentLocationId, cedar);
        expect(
          CurrentBusinessService.instance.currentInventoryLocationId,
          cedar,
        );
        backend.assigned = [];
        unawaited(
          AuthorizationService.instance.refreshAuthorization(
            forceRefresh: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('No accessible locations'), findsOneWidget);
        expect(topbar, findsNothing);
        expect(CurrentBusinessService.instance.currentLocationId, isNull);
        expect(
          CurrentBusinessService.instance.currentInventoryLocationId,
          'none',
        );
      },
    );
  }

  testWidgets(
    'location failures and loading do not masquerade as no locations',
    (tester) async {
      final wait = backend.holdLocations = Completer<void>();
      await desktop(tester, const AppShell(), settle: false);
      expect(find.text('Loading locations…'), findsOneWidget);
      backend.locationFails = true;
      wait.complete();
      await tester.pumpAndSettle();
      expect(find.text('Location access unavailable'), findsOneWidget);
      expect(find.text('No accessible locations'), findsNothing);
      expect(
        CurrentBusinessService.instance.currentInventoryLocationId,
        'none',
      );
    },
  );

  testWidgets(
    'late location response cannot restore another business or actor context',
    (tester) async {
      final wait = backend.holdLocations = Completer<void>();
      await desktop(tester, const AppShell(), settle: false);
      backend.actor = otherActor;
      backend.assigned = [harbor];
      final other = await sb().auth.signInWithPassword(
        email: 'other@example.test',
        password: 'mock',
      );
      AuthService.instance.setAuthenticatedForTesting(
        user: other.user,
        session: other.session,
      );
      CurrentBusinessService.instance.setCurrentBusinessId(b);
      await AuthorizationService.instance.refreshAuthorization(businessId: b);
      await tester.pump(const Duration(milliseconds: 300));
      expect(dropdown(tester).value, harbor);
      wait.complete();
      await tester.pumpAndSettle();
      expect(dropdown(tester).items.map((item) => item.value), [harbor]);
      expect(CurrentBusinessService.instance.currentLocationId, harbor);
      expect(
        CurrentBusinessService.instance.currentInventoryLocationId,
        harbor,
      );
    },
  );

  testWidgets(
    'failed authorization clears applied context and reports unavailable',
    (tester) async {
      await desktop(tester, const AppShell());
      expect(dropdown(tester).value, cedar);
      backend.authorizationFails = true;
      await AuthorizationService.instance.refreshAuthorization(
        forceRefresh: true,
      );
      await tester.pumpAndSettle();
      expect(find.text('Location access unavailable'), findsOneWidget);
      expect(topbar, findsNothing);
      expect(CurrentBusinessService.instance.currentLocationId, isNull);
      expect(
        CurrentBusinessService.instance.currentInventoryLocationId,
        'none',
      );
    },
  );

  testWidgets('verified all-scope actor retains All Locations choice', (
    tester,
  ) async {
    backend.scope = 'all';
    unawaited(
      AuthorizationService.instance.refreshAuthorization(forceRefresh: true),
    );
    CurrentBusinessService.instance.setSelectedLocation('all');
    await desktop(tester, const AppShell());
    expect(dropdown(tester).value, 'all');
    expect(dropdown(tester).items.map((item) => item.value), [
      'all',
      birch,
      cedar,
    ]);
  });

  testWidgets(
    'POS cannot restore a saved Birch or select one after scope is revoked',
    (tester) async {
      final business = CurrentBusinessService.instance;
      ActiveSaleSession.instance.locationId = birch;
      business.setSelectedLocation(cedar);
      await desktop(tester, const NewSaleView());
      expect(ActiveSaleSession.instance.locationId, cedar);
      await tester.pumpWidget(const SizedBox.shrink());

      backend.assigned = [];
      await AuthorizationService.instance.refreshAuthorization(
        forceRefresh: true,
      );
      business.clearOperationalLocation();
      await desktop(tester, const NewSaleView());
      expect(business.currentLocationId, isNull);
      expect(business.currentInventoryLocationId, 'none');
      expect(ActiveSaleSession.instance.locationId, isNull);
    },
  );

  for (final cleared in [false, true]) {
    testWidgets(
      'signed-out POS ignores cached, saved and session locations (cleared=$cleared)',
      (tester) async {
        await sb().auth.signOut();
        AuthService.instance.setUnauthenticatedForTesting();
        final business = CurrentBusinessService.instance;
        business.setCurrentBusinessId(a);
        LocationRepository.setLocationsForTesting(a, const [
          StockLocation(id: cedar, businessId: a, name: 'Cedar'),
        ]);
        await AppPreferencesService.instance.setCurrentLocationId(a, cedar);
        ActiveSaleSession.instance.locationId = cedar;
        if (cleared) business.clearOperationalLocation();
        expect(AuthService.instance.currentUser, isNull);
        expect(business.currentLocationId, isNull);

        final applied = <String>[];
        void recordLocation() {
          final id = business.currentLocationId;
          if (id != null) applied.add(id);
        }

        business.addListener(recordLocation);
        addTearDown(() => business.removeListener(recordLocation));

        await desktop(tester, const NewSaleView());
        expect(applied, isEmpty);
        expect(business.currentLocationId, isNull);
        expect(ActiveSaleSession.instance.locationId, isNull);
        expect(find.text('Cedar'), findsNothing);
        expect(find.text('No Location'), findsWidgets);
        if (cleared) expect(business.currentInventoryLocationId, 'none');
        expect(AppPreferencesService.instance.getCurrentLocationId(a), cedar);
      },
    );
  }
}
