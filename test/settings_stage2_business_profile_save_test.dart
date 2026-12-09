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
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/settings/data/business_profile_repository.dart';
import 'package:threadstock/features/settings/presentation/widgets/business_profile_view.dart';

const business = '12000000-0000-4000-8000-000000000001';
const otherBusiness = '12000000-0000-4000-8000-000000000002';
const actor = '12000000-0000-4000-8000-000000000003';
const location = '12000000-0000-4000-8000-000000000004';
const _saveSucceeded = 'Business profile saved.';
const _unconfirmed = 'Could not confirm the Business Profile save.';

class _Auth extends Fake implements GoTrueClient {
  @override
  User? get currentUser => const User(
    id: actor,
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-11-24',
  );

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _Client extends SupabaseClient {
  _Client(FutureOr<http.Response> Function(http.Request) respond)
    : super(
        'https://profile.threadstock.test',
        'test_key',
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

  final _auth = _Auth();

  @override
  GoTrueClient get auth => _auth;
}

http.Response _json(Object? value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _confirmation(Map<String, dynamic> args) => {
  'success': true,
  'business_id': args['p_business_id'],
  'legal_name': args['p_legal_name'] ?? 'Meridian Limited',
  'profile': {
    'business_id': args['p_business_id'],
    'legal_entity_name': args['p_legal_name'] ?? 'Meridian Limited',
    ...args['p_profile'] as Map<String, dynamic>,
  },
  'commerce': args['p_commerce'],
};

class _ProfileBackend {
  _ProfileBackend(this.save);

  final FutureOr<http.Response> Function(Map<String, dynamic>) save;
  final writes = <Map<String, dynamic>>[];

  late final repository = BusinessProfileRepository(client: _Client(_respond));

  FutureOr<http.Response> _respond(http.Request request) {
    final path = request.url.path;
    final isOther = request.url.queryParameters.values.contains(
      'eq.$otherBusiness',
    );
    if (path == '/rest/v1/rpc/save_business_profile') {
      expectSync(request.method, 'POST');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      writes.add(body);
      return save(body);
    }
    if (path == '/storage/v1/object/list/product-media') return _json([]);
    expectSync(request.method, 'GET', reason: 'Saving must use the atomic RPC');
    return _json(switch (path) {
      '/rest/v1/businesses' => [
        {
          'id': isOther ? otherBusiness : business,
          'legal_name': isOther ? 'Birch Limited' : 'Meridian Limited',
        },
      ],
      '/rest/v1/business_profile_settings' => [
        {
          'display_name': isOther ? 'Birch Boutique' : 'Meridian Boutique',
          'legal_entity_name': 'Old settings alias',
          'default_language': 'English (United States)',
          'timezone': 'India Standard Time (GMT+5:30)',
        },
      ],
      '/rest/v1/business_commerce_profiles' => [
        {
          'gst_registered': true,
          'gstin': 'QA-OLD-GSTIN',
          'tax_system': 'GST — India',
        },
      ],
      _ => throw StateError('Unexpected endpoint $path'),
    });
  }
}

Future<void> _open(WidgetTester tester, _ProfileBackend backend) async {
  await tester.binding.setSurfaceSize(const Size(1600, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: BusinessProfileView(repository: backend.repository)),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _field(String initial) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.controller?.text == initial,
);

Future<void> _save(WidgetTester tester) async {
  final button = find.text('Save Changes');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
}

void main() {
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    CurrentBusinessService.instance.setCurrentBusinessId(business);
    AuthorizationService.instance.setPermissionsForTesting(
      permissions: {'settings.manage'},
      isOwner: true,
    );
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.resetForTesting();
  });

  testWidgets('owner sees success only after all submitted changes confirm', (
    tester,
  ) async {
    final businessService = CurrentBusinessService.instance;
    businessService.setCurrentBusiness(
      Business(
        id: business,
        ownerUserId: actor,
        legalName: 'Meridian Limited',
        businessType: 'Boutique',
        countryCode: 'IN',
        currencyCode: 'INR',
        locationRange: '2-5',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    );
    businessService.setSelectedLocation(location);
    final locationGeneration = businessService.locationGeneration;
    final ack = Completer<http.Response>();
    final backend = _ProfileBackend((_) => ack.future);
    await _open(tester, backend);
    await tester.enterText(_field('Meridian Boutique'), 'Meridian Studio');
    await tester.enterText(_field('Meridian Limited'), 'Meridian Studio Ltd');
    final gstin = _field('QA-OLD-GSTIN');
    await tester.ensureVisible(gstin);
    await tester.enterText(gstin, 'QA-NEW-GSTIN');
    await _save(tester);

    expect(find.text('Saving...'), findsOneWidget);
    expect(find.text(_saveSucceeded), findsNothing);
    expect(businessService.currentBusiness?.legalName, 'Meridian Limited');
    final submitted = backend.writes.single;
    expect(submitted['p_legal_name'], 'Meridian Studio Ltd');
    expect(submitted['p_profile']['display_name'], 'Meridian Studio');
    expect(submitted['p_profile'], isNot(contains('legal_entity_name')));
    expect(submitted['p_commerce'], {
      'gst_registered': true,
      'gstin': 'QA-NEW-GSTIN',
      'tax_system': 'GST — India',
    });
    ack.complete(_json(_confirmation(submitted)));
    await tester.pumpAndSettle();
    expect(find.text(_saveSucceeded), findsOneWidget);
    expect(businessService.currentBusiness?.legalName, 'Meridian Studio Ltd');
    expect(businessService.currentLocationId, location);
    expect(businessService.locationGeneration, locationGeneration);
  });

  testWidgets('delegate saves profile with no legal-name or tax write', (
    tester,
  ) async {
    AuthorizationService.instance.setPermissionsForTesting(
      permissions: {'settings.manage'},
    );
    final backend = _ProfileBackend((args) => _json(_confirmation(args)));
    await _open(tester, backend);
    final legalName = tester.widget<TextField>(_field('Meridian Limited'));
    expect(legalName.readOnly, isTrue);
    await tester.enterText(_field('Meridian Boutique'), 'Meridian Studio');
    await _save(tester);
    await tester.pumpAndSettle();
    expect(
      backend.writes.single.keys,
      unorderedEquals(['p_business_id', 'p_profile']),
    );
    expect(find.text(_saveSucceeded), findsOneWidget);
  });

  testWidgets('server denial shows explicit feedback and no success', (
    tester,
  ) async {
    final backend = _ProfileBackend(
      (_) => _json({'code': '42501', 'message': 'Denied'}, 403),
    );
    await _open(tester, backend);
    await _save(tester);
    await tester.pumpAndSettle();
    expect(backend.writes, hasLength(1));
    expect(
      find.text('You do not have permission to make these changes.'),
      findsOneWidget,
    );
    expect(find.text(_saveSucceeded), findsNothing);
  });

  testWidgets('Settings viewer has no save action', (tester) async {
    AuthorizationService.instance.setPermissionsForTesting(
      permissions: {'settings.view'},
    );
    final backend = _ProfileBackend((_) => throw StateError('Unexpected save'));
    await _open(tester, backend);
    expect(find.text('Save Changes'), findsNothing);
    expect(
      tester.widget<TextField>(_field('Meridian Limited')).readOnly,
      isTrue,
    );
    expect(backend.writes, isEmpty);
  });

  testWidgets('missing RPC has no fallback writes or success', (tester) async {
    final backend = _ProfileBackend(
      (_) => _json({'code': 'PGRST202', 'message': 'Missing function'}, 404),
    );
    await _open(tester, backend);
    await _save(tester);
    await tester.pumpAndSettle();
    expect(backend.writes, hasLength(1));
    expect(
      find.text('Saving the Business Profile is unavailable.'),
      findsOneWidget,
    );
    expect(find.text(_saveSucceeded), findsNothing);
  });

  testWidgets(
    'lost acknowledgement blocks Save until the profile is refreshed',
    (tester) async {
      final backend = _ProfileBackend(
        (_) => throw http.ClientException('Offline'),
      );
      await _open(tester, backend);
      await _save(tester);
      await tester.pumpAndSettle();
      expect(find.text(_unconfirmed), findsOneWidget);
      expect(find.text(_saveSucceeded), findsNothing);
      await tester.tap(find.text('Save Changes'));
      await tester.pump();
      expect(backend.writes, hasLength(1));
      await tester.tap(find.text('Refresh profile'));
      await tester.pumpAndSettle();
      expect(
        find.text('Refresh the profile to verify the last save.'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'partial success acknowledgement cannot confirm the submitted tax change',
    (tester) async {
      final backend = _ProfileBackend((args) {
        final response = _confirmation(args)..remove('commerce');
        return _json(response);
      });
      await _open(tester, backend);
      final gstin = _field('QA-OLD-GSTIN');
      await tester.ensureVisible(gstin);
      await tester.enterText(gstin, 'QA-NEW-GSTIN');
      await _save(tester);
      await tester.pumpAndSettle();
      expect(backend.writes.single, contains('p_commerce'));
      expect(find.text(_unconfirmed), findsOneWidget);
      expect(find.text(_saveSucceeded), findsNothing);
    },
  );

  testWidgets(
    'late acknowledgement cannot announce success in a different business',
    (tester) async {
      final ack = Completer<http.Response>();
      final backend = _ProfileBackend((_) => ack.future);
      await _open(tester, backend);
      await _save(tester);
      CurrentBusinessService.instance.setCurrentBusinessId(otherBusiness);
      ack.complete(_json(_confirmation(backend.writes.single)));
      await tester.pumpAndSettle();
      expect(_field('Birch Boutique'), findsOneWidget);
      expect(find.text(_saveSucceeded), findsNothing);
      expect(find.text('Saving...'), findsNothing);
    },
  );
}
