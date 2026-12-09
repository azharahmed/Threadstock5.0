import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/router/app_router.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/core/widgets/safe_image.dart';
import 'package:threadstock/features/settings/data/business_profile_repository.dart';
import 'package:threadstock/features/settings/presentation/widgets/business_profile_view.dart';

const _business = '12000000-0000-4000-8000-000000000511';
const _otherBusiness = '12000000-0000-4000-8000-000000000512';
const _origin = 'https://logo.threadstock.test';
const _previousLogo =
    '$_origin/storage/v1/object/public/product-media/$_business/company/previous.png';
const _redLogo =
    '$_origin/storage/v1/object/public/product-media/$_business/company/logo_red.png';
const _blueLogo =
    '$_origin/storage/v1/object/public/product-media/$_business/company/logo_blue.png';
const _confirmed = 'Company logo updated successfully.';
const _unconfirmed = 'Could not confirm the logo upload.';

class _Auth extends Fake implements GoTrueClient {
  _Auth(this.signedIn);

  final bool signedIn;

  @override
  User? get currentUser => signedIn
      ? const User(
          id: '12000000-0000-4000-8000-000000000513',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-11-24',
        )
      : null;

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _Client extends SupabaseClient {
  _Client(http.Client client, {bool signedIn = true})
    : _auth = _Auth(signedIn),
      super(
        _origin,
        'test_key',
        httpClient: client,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );

  final _Auth _auth;

  @override
  GoTrueClient get auth => _auth;
}

class _LogoPicker extends FilePicker {
  int calls = 0;
  Future<FilePickerResult?>? next;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    calls++;
    final pending = next;
    if (pending != null) return pending;
    return _selectedLogo();
  }
}

FilePickerResult _selectedLogo() {
  final data = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jgFgAAAAASUVORK5CYII=',
  );
  return FilePickerResult([
    PlatformFile(name: 'studio logo.png', size: data.length, bytes: data),
  ]);
}

http.Response _json(http.Request request, Object? body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );

String _objectKey(http.Request request) =>
    request.url.path.substring('/storage/v1/object/'.length);

class _StorageBackend {
  _StorageBackend(this.upload, {this.signedIn = true, this.list});

  final FutureOr<http.Response> Function(http.Request) upload;
  final http.Response Function(http.Request)? list;
  final bool signedIn;
  final uploads = <http.Request>[];
  final lists = <Map<String, dynamic>>[];

  late final repository = BusinessProfileRepository(
    client: _Client(MockClient(_respond), signedIn: signedIn),
  );

  Future<http.Response> _respond(http.Request request) async {
    final path = request.url.path;
    if (path == '/storage/v1/object/list/product-media') {
      lists.add(jsonDecode(request.body) as Map<String, dynamic>);
      return list?.call(request) ?? _json(request, []);
    }
    if (path.startsWith('/storage/v1/object/product-media/')) {
      uploads.add(request);
      return upload(request);
    }
    return _json(request, switch (path) {
      '/rest/v1/businesses' => [
        {'legal_name': 'Studio'},
      ],
      '/rest/v1/business_profile_settings' => [
        {'default_language': 'English (United States)', 'timezone': 'UTC'},
      ],
      '/rest/v1/business_commerce_profiles' => [
        {'tax_system': 'VAT'},
      ],
      _ => throw StateError('Unexpected request path $path'),
    });
  }
}

Future<void> _open(WidgetTester tester, _StorageBackend backend) async {
  await tester.binding.setSurfaceSize(const Size(1440, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: BusinessProfileView(repository: backend.repository)),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _logoButton([String label = 'Upload Logo']) =>
    find.widgetWithText(OutlinedButton, label);

Finder _logoPreview(String url) => find.byWidgetPredicate(
  (widget) => widget is SafeImage && widget.source == url,
);

Map<String, dynamic> _logoObject(String name, String createdAt) => {
  'id': name,
  'name': name,
  'created_at': createdAt,
};

void main() {
  final preferences = AppPreferencesService.instance;
  late _LogoPicker picker;

  setUp(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await preferences.setCompanyLogoUrl(_business, null);
    await preferences.setCompanyLogoUrl(_otherBusiness, null);
    CurrentBusinessService.instance.setCurrentBusinessId(_business);
    AuthorizationService.instance.setPermissionsForTesting(
      permissions: {'settings.view', 'inventory.manage'},
    );
    picker = _LogoPicker();
    FilePicker.platform = picker;
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.resetForTesting();
  });

  testWidgets(
    'mounted sidebar replaces red only after Storage confirms blue for its business',
    (tester) async {
      await preferences.setCompanyLogoUrl(_business, _redLogo);
      await preferences.setDashboardSearchShortcutHintSeen(true);
      AppRouter.setAuthOverrideForTesting(true);
      addTearDown(() => AppRouter.setAuthOverrideForTesting(null));
      await tester.binding.setSurfaceSize(const Size(1440, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var storageAvailable = false;
      final backend = _StorageBackend(
        (_) => throw StateError('Unexpected upload'),
        list: (request) => storageAvailable
            ? _json(request, [
                _logoObject('logo_blue.png', '2026-11-25T12:00:00Z'),
                _logoObject('logo_red.png', '2026-11-25T11:00:00Z'),
              ])
            : _json(request, {
                'statusCode': '503',
                'message': 'Unavailable',
              }, 503),
      );
      await tester.pumpWidget(
        const MaterialApp(home: AppShell(initialIndex: 9)),
      );
      await tester.pumpAndSettle();
      final shell = tester.state(find.byType(AppShell));
      expect(_logoPreview(_redLogo), findsOneWidget);

      await backend.repository.loadProfile(businessId: _business);
      await tester.pumpAndSettle();
      expect(_logoPreview(_redLogo), findsOneWidget);

      await preferences.setCompanyLogoUrl(_otherBusiness, _blueLogo);
      await tester.pumpAndSettle();
      expect(_logoPreview(_redLogo), findsOneWidget);
      expect(_logoPreview(_blueLogo), findsNothing);

      storageAvailable = true;
      await backend.repository.loadProfile(businessId: _business);
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(AppShell)), same(shell));
      expect(_logoPreview(_blueLogo), findsOneWidget);
      expect(_logoPreview(_redLogo), findsNothing);
    },
  );

  testWidgets(
    'reopening displays and caches the newer blue logo over cached red',
    (tester) async {
      await preferences.setCompanyLogoUrl(_business, _redLogo);
      final backend = _StorageBackend(
        (_) => throw StateError('Unexpected upload'),
        list: (request) => _json(request, [
          _logoObject('logo_blue.png', '2026-11-25T12:00:00Z'),
          _logoObject('logo_red.png', '2026-11-25T11:00:00Z'),
        ]),
      );
      await _open(tester, backend);
      expect(backend.lists.single['prefix'], '$_business/company');
      expect(backend.lists.single['sortBy'], {
        'column': 'created_at',
        'order': 'desc',
      });
      expect(_logoPreview(_blueLogo), findsOneWidget);
      expect(_logoPreview(_redLogo), findsNothing);
      expect(preferences.getCompanyLogoUrl(_business), _blueLogo);
      expect(preferences.getCompanyLogoUrl(_otherBusiness), isNull);
      expect(backend.uploads, isEmpty);
    },
  );

  testWidgets(
    'failed Storage lookup displays and keeps the last confirmed logo',
    (tester) async {
      await preferences.setCompanyLogoUrl(_business, _redLogo);
      final backend = _StorageBackend(
        (_) => throw StateError('Unexpected upload'),
        list: (request) => _json(request, {
          'statusCode': '503',
          'message': 'Unavailable',
        }, 503),
      );
      await _open(tester, backend);
      expect(backend.lists.single['prefix'], '$_business/company');
      expect(_logoPreview(_redLogo), findsOneWidget);
      expect(preferences.getCompanyLogoUrl(_business), _redLogo);
      expect(backend.uploads, isEmpty);
    },
  );

  testWidgets('inventory grant waits for the exact Storage object key', (
    tester,
  ) async {
    final receipt = Completer<http.Response>();
    final backend = _StorageBackend((_) => receipt.future);
    await _open(tester, backend);
    await tester.tap(_logoButton());
    await tester.pump();
    expect(picker.calls, 1);
    expect(tester.widget<OutlinedButton>(_logoButton()).onPressed, isNull);
    expect(find.text(_confirmed), findsNothing);
    expect(preferences.getCompanyLogoUrl(_business), isNull);

    final request = backend.uploads.single;
    expect(request.method, 'POST');
    expect(request.headers['x-upsert'], 'false');
    final key = _objectKey(request);
    expect(key, startsWith('product-media/$_business/company/logo_'));
    expect(
      key,
      matches(
        RegExp(
          '^product-media/$_business/company/logo_[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\\.png\$',
        ),
      ),
    );
    receipt.complete(_json(request, {'Key': key}));
    await tester.pumpAndSettle();
    expect(find.text(_confirmed), findsOneWidget);
    expect(_logoButton('Change Logo'), findsOneWidget);
    expect(
      preferences.getCompanyLogoUrl(_business),
      '$_origin/storage/v1/object/public/$key',
    );
    expect(preferences.getCompanyLogoUrl(_otherBusiness), isNull);
  });

  testWidgets('Settings-only actor cannot start the picker or upload', (
    tester,
  ) async {
    AuthorizationService.instance.setPermissionsForTesting(
      permissions: {'settings.view', 'settings.manage'},
    );
    final backend = _StorageBackend(
      (_) => throw StateError('Unexpected upload'),
    );
    await _open(tester, backend);
    expect(tester.widget<OutlinedButton>(_logoButton()).onPressed, isNull);
    expect(
      find.text('Changing the logo requires permission to manage inventory.'),
      findsOneWidget,
    );
    await tester.tap(_logoButton());
    await tester.pump();
    expect(picker.calls, 0);
    expect(backend.uploads, isEmpty);
  });

  testWidgets(
    'legacy offline placeholder does not appear as an uploaded logo',
    (tester) async {
      await preferences.setCompanyLogoUrl(
        _business,
        'mock_logo_123_studio.png',
      );
      final backend = _StorageBackend(
        (_) => throw StateError('Unexpected upload'),
      );
      await _open(tester, backend);
      expect(_logoButton(), findsOneWidget);
      expect(_logoButton('Change Logo'), findsNothing);
    },
  );

  testWidgets('Storage permission denial retains the previous logo', (
    tester,
  ) async {
    await preferences.setCompanyLogoUrl(_business, _previousLogo);
    final backend = _StorageBackend(
      (request) => _json(request, {
        'statusCode': '403',
        'error': 'Unauthorized',
        'message': 'Denied by Storage policy',
      }, 403),
      list: (request) =>
          _json(request, [_logoObject('previous.png', '2026-11-25T11:00:00Z')]),
    );
    await _open(tester, backend);
    await tester.tap(_logoButton('Change Logo'));
    await tester.pumpAndSettle();
    expect(
      find.text('You do not have permission to change the company logo.'),
      findsOneWidget,
    );
    expect(find.text(_confirmed), findsNothing);
    expect(preferences.getCompanyLogoUrl(_business), _previousLogo);
    expect(backend.uploads, hasLength(1));
  });

  testWidgets('failed Storage upload retains the previous logo', (
    tester,
  ) async {
    await preferences.setCompanyLogoUrl(_business, _previousLogo);
    final backend = _StorageBackend(
      (request) => _json(request, {
        'statusCode': '500',
        'error': 'Internal error',
        'message': 'Failed upload',
      }, 500),
      list: (request) =>
          _json(request, [_logoObject('previous.png', '2026-11-25T11:00:00Z')]),
    );
    await _open(tester, backend);
    await tester.tap(_logoButton('Change Logo'));
    await tester.pumpAndSettle();
    expect(find.text(_unconfirmed), findsOneWidget);
    expect(find.text(_confirmed), findsNothing);
    expect(preferences.getCompanyLogoUrl(_business), _previousLogo);
    expect(backend.uploads, hasLength(1));
    expect(
      tester.widget<OutlinedButton>(_logoButton('Change Logo')).onPressed,
      isNull,
    );
    expect(find.text('Refresh profile'), findsOneWidget);
  });

  testWidgets('different business key gives no confirmation or cache update', (
    tester,
  ) async {
    final backend = _StorageBackend(
      (request) => _json(request, {
        'Key': _objectKey(request).replaceFirst(_business, _otherBusiness),
      }),
    );
    await _open(tester, backend);
    await tester.tap(_logoButton());
    await tester.pumpAndSettle();
    expect(find.text(_unconfirmed), findsOneWidget);
    expect(find.text(_confirmed), findsNothing);
    expect(_logoButton(), findsOneWidget);
    expect(preferences.getCompanyLogoUrl(_business), isNull);
    expect(preferences.getCompanyLogoUrl(_otherBusiness), isNull);
  });

  testWidgets(
    'switching business while the picker is open dispatches no upload',
    (tester) async {
      final pending = Completer<FilePickerResult?>();
      picker.next = pending.future;
      final backend = _StorageBackend(
        (_) => throw StateError('Unexpected upload'),
      );
      await _open(tester, backend);
      await tester.tap(_logoButton());
      await tester.pump();
      CurrentBusinessService.instance.setCurrentBusinessId(_otherBusiness);
      pending.complete(_selectedLogo());
      await tester.pumpAndSettle();
      expect(backend.uploads, isEmpty);
      expect(find.text(_confirmed), findsNothing);
      expect(tester.widget<OutlinedButton>(_logoButton()).onPressed, isNotNull);
    },
  );

  testWidgets(
    'late Storage confirmation never replaces the next business logo',
    (tester) async {
      final pending = Completer<http.Response>();
      final backend = _StorageBackend((_) => pending.future);
      await _open(tester, backend);
      await tester.tap(_logoButton());
      await tester.pump();
      final request = backend.uploads.single;
      CurrentBusinessService.instance.setCurrentBusinessId(_otherBusiness);
      pending.complete(_json(request, {'Key': _objectKey(request)}));
      await tester.pumpAndSettle();
      expect(_logoButton(), findsOneWidget);
      expect(find.text(_confirmed), findsNothing);
      expect(preferences.getCompanyLogoUrl(_otherBusiness), isNull);
    },
  );

  test('local cache failure preserves a matching Storage confirmation', () async {
    final backend = _StorageBackend(
      (request) => _json(request, {'Key': _objectKey(request)}),
    );
    AppPreferencesService.saveFailureSimulatedForTesting = true;
    addTearDown(
      () => AppPreferencesService.saveFailureSimulatedForTesting = false,
    );
    final url = await backend.repository.uploadLogo(
      businessId: _business,
      bytes: [1],
      fileName: 'logo.png',
    );
    expect(
      url,
      '$_origin/storage/v1/object/public/${_objectKey(backend.uploads.single)}',
    );
  });

  test('signed-out upload never writes a synthetic logo preference', () async {
    final backend = _StorageBackend(
      (_) => throw StateError('Unexpected upload'),
      signedIn: false,
    );
    await expectLater(
      backend.repository.uploadLogo(
        businessId: _business,
        bytes: [1],
        fileName: 'logo.png',
      ),
      throwsA(isA<StorageException>()),
    );
    expect(backend.uploads, isEmpty);
    expect(preferences.getCompanyLogoUrl(_business), isNull);
  });
}
