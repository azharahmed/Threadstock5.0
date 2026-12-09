// ==============================================================================
// ThreadStock 5.0 — Transfers Stage 5: No-Fake-Success & Item Picker Slice Tests
// Verification Objective:
//   - Fully hermetic: zero live network, zero Docker access, zero Supabase cloud calls.
//   - Enforces truthful error propagation: unauthenticated calls throw StateError,
//     malformed UUIDs throw ArgumentError, query/permission failures rethrow.
//   - Validates canonical UUID text shape (8-4-4-4-12 hex format) allowing valid seeded UUIDs.
//   - Real repository query path verification:
//     * Injected authenticated SupabaseClient with recording mock HTTP transport.
//     * Early-return testing hooks disabled.
//     * Successful empty products response (asserts request counts & filters).
//     * Products-query permission failure (asserts code 42501 rethrow).
//     * Balances-query failure after products load (asserts code 42501 rethrow).
//     * Successful products and balances with exact business & location filters.
//   - Complete lifecycle and deterministic race tests using controlled Completers:
//     * Tenant change while request is pending.
//     * Source-location change while request is pending.
//     * Old success arriving after newer success.
//     * Old error arriving after newer success.
//     * Dialog closed/dismissed before completion.
//     * Parent NewStockTransferView disposed while fetch is pending (success & error).
//     * Retry after context change (with all Completers resolved before teardown).
//     * Old requests cannot clear the new loading state.
//     * Rapid repeated taps on Retry control while replacement request is pending spawn exactly 1 call.
// ==============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';
import 'package:threadstock/features/transfers/presentation/widgets/new_stock_transfer_view.dart';

Future<void> _loadLocalFontsAndIcons() async {
  GoogleFonts.config.allowRuntimeFetching = false;
  final iconFile = File('build/unit_test_assets/fonts/MaterialIcons-Regular.otf');
  final flutterIconFile = File(r'C:\flutter\bin\cache\artifacts\material_fonts\materialicons-regular.otf');
  final targetIconFile = iconFile.existsSync() ? iconFile : (flutterIconFile.existsSync() ? flutterIconFile : null);
  if (targetIconFile != null) {
    final bytes = targetIconFile.readAsBytesSync();
    final loader = FontLoader('MaterialIcons');
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }

  final interFamilyLoader = FontLoader('Inter');
  final fontFiles = {
    'Inter-Regular': File('Assets/fonts/Inter-Regular.ttf'),
    'Inter-Medium': File('Assets/fonts/Inter-Medium.ttf'),
    'Inter-SemiBold': File('Assets/fonts/Inter-SemiBold.ttf'),
    'Inter-Bold': File('Assets/fonts/Inter-Bold.ttf'),
    'Inter-ExtraBold': File('Assets/fonts/Inter-ExtraBold.ttf'),
    'Inter-Italic': File('Assets/fonts/Inter-Italic.ttf'),
  };

  for (final entry in fontFiles.entries) {
    if (entry.value.existsSync()) {
      final bytes = entry.value.readAsBytesSync();
      interFamilyLoader.addFont(Future.value(ByteData.view(bytes.buffer)));

      final variantLoader = FontLoader(entry.key);
      variantLoader.addFont(Future.value(ByteData.view(bytes.buffer)));
      await variantLoader.load();
    }
  }
  await interFamilyLoader.load();
}

// Test Doubles for hermetic offline testing
class _TestUser extends Fake implements User {
  @override
  String get id => '00000000-0000-0000-0000-000000000001';
}

class _TestAuthAuthenticated extends Fake implements GoTrueClient {
  @override
  User? get currentUser => _TestUser();

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _TestAuthUnauthenticated extends Fake implements GoTrueClient {
  @override
  User? get currentUser => null;

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _TestSupabaseClientAuth extends Fake implements SupabaseClient {
  @override
  GoTrueClient get auth => _TestAuthAuthenticated();
}

class _TestSupabaseClientUnauth extends Fake implements SupabaseClient {
  @override
  GoTrueClient get auth => _TestAuthUnauthenticated();
}

class _InjectedTransportClient extends SupabaseClient {
  _InjectedTransportClient({
    required this.mockAuth,
    required http.Client transport,
  }) : super(
          'http://127.0.0.1:55321',
          'anon-key',
          httpClient: transport,
        );

  final GoTrueClient mockAuth;

  @override
  GoTrueClient get auth => mockAuth;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadLocalFontsAndIcons();
  });

  const validBizId = '11111111-1111-1111-1111-111111111111';
  const validLocId = '22222222-2222-2222-2222-222222222222';
  const validDestLocId = '33333333-3333-3333-3333-333333333333';

  final List<StockLocation> testLocations = [
    const StockLocation(
      id: validLocId,
      businessId: validBizId,
      name: 'Central Warehouse',
      locationType: 'warehouse',
      status: 'active',
    ),
    const StockLocation(
      id: validDestLocId,
      businessId: validBizId,
      name: 'Flagship Store',
      locationType: 'store',
      status: 'active',
    ),
  ];

  final samplePickableVariants = [
    const TransferPickableVariant(
      variantId: '44444444-4444-4444-4444-444444444444',
      productId: '55555555-5555-5555-5555-555555555555',
      productName: 'Signature Linen Shirt',
      sku: 'SLS-WHT-M',
      color: 'White',
      size: 'M',
      availableAtSource: 25,
      unitCost: 1200.0,
    ),
    const TransferPickableVariant(
      variantId: '66666666-6666-6666-6666-666666666666',
      productId: '77777777-7777-7777-7777-777777777777',
      productName: 'Tailored Trousers',
      sku: 'TT-BLK-32',
      color: 'Black',
      size: '32',
      availableAtSource: 0, // Out of stock
      unitCost: 1800.0,
    ),
  ];

  final warehouseVariant = const TransferPickableVariant(
    variantId: '44444444-4444-4444-4444-444444444444',
    productId: '55555555-5555-5555-5555-555555555555',
    productName: 'Warehouse Exclusive Silk',
    sku: 'WES-001',
    color: 'Cream',
    size: 'Free',
    availableAtSource: 40,
    unitCost: 2400.0,
  );

  final flagshipVariant = const TransferPickableVariant(
    variantId: '88888888-8888-8888-8888-888888888888',
    productId: '99999999-9999-9999-9999-999999999999',
    productName: 'Flagship Cashmere Scarf',
    sku: 'FCS-002',
    color: 'Oatmeal',
    size: 'Standard',
    availableAtSource: 15,
    unitCost: 3500.0,
  );

  group('TransfersRepository: Stage 5 Offline Contract Tests', () {
    test('REQ-01: Unauthenticated request throws StateError instead of returning empty catalog', () async {
      final unauthRepo = TransfersRepository(client: _TestSupabaseClientUnauth());

      expect(
        () => unauthRepo.getTransferPickableVariants(
          businessId: validBizId,
          sourceLocationId: validLocId,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Authentication required: user is not authenticated'),
          ),
        ),
      );
    });

    test('REQ-02: Malformed or non-UUID businessId throws ArgumentError with canonical UUID message', () async {
      final authRepo = TransfersRepository(client: _TestSupabaseClientAuth());

      expect(
        () => authRepo.getTransferPickableVariants(
          businessId: 'not-a-valid-uuid-1234567890abcdef!',
          sourceLocationId: validLocId,
        ),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('valid canonical UUID (8-4-4-4-12 hex format) is required'),
          ),
        ),
      );

      expect(
        () => authRepo.getTransferPickableVariants(
          businessId: 'default_business',
          sourceLocationId: validLocId,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('REQ-03: Malformed or non-UUID sourceLocationId throws ArgumentError with canonical UUID message', () async {
      final authRepo = TransfersRepository(client: _TestSupabaseClientAuth());

      expect(
        () => authRepo.getTransferPickableVariants(
          businessId: validBizId,
          sourceLocationId: 'loc-invalid-not-uuid',
        ),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('valid canonical UUID (8-4-4-4-12 hex format) is required'),
          ),
        ),
      );
    });

    test('REQ-03b: Valid canonical UUIDs (including seeded non-v4 UUIDs) pass validation without ArgumentError', () async {
      const seededBiz = '00000000-0000-0000-0000-000000000001';
      const seededLoc = '11111111-1111-1111-1111-111111111111';

      TransfersRepository.setTestingTransferPickableVariants([]);
      final repo = TransfersRepository(client: _TestSupabaseClientAuth());

      final results = await repo.getTransferPickableVariants(
        businessId: seededBiz,
        sourceLocationId: seededLoc,
      );

      expect(results, isEmpty);
      TransfersRepository.clearTestingTransferPickableVariants();
    });
  });

  group('TransfersRepository: Real Transport Query Path & Filter Verification (No Static Hooks)', () {
    setUp(() {
      // Ensure all static early-return hooks are disabled
      TransfersRepository.clearTestingTransferPickableVariants();
    });

    tearDown(() {
      TransfersRepository.clearTestingTransferPickableVariants();
    });

    test('REQ-04a: Real query path — successful empty products response', () async {
      final capturedRequests = <http.Request>[];

      final mockTransport = MockClient((req) async {
        capturedRequests.add(req);

        if (req.url.path.contains('products')) {
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
            request: req,
          );
        }
        if (req.url.path.contains('inventory_balances')) {
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
            request: req,
          );
        }
        return http.Response('{"error":"Unhandled route"}', 404, request: req);
      });

      final client = _InjectedTransportClient(
        mockAuth: _TestAuthAuthenticated(),
        transport: mockTransport,
      );
      final repo = TransfersRepository(client: client);

      final variants = await repo.getTransferPickableVariants(
        businessId: validBizId,
        sourceLocationId: validLocId,
      );

      expect(variants, isEmpty);
      expect(capturedRequests.length, 2);

      // Verify products query filters
      final prodReq = capturedRequests.firstWhere((r) => r.url.path.contains('products'));
      expect(prodReq.url.queryParameters['business_id'], 'eq.$validBizId');
      expect(prodReq.url.queryParameters['status'], 'neq.archived');
      expect(prodReq.url.queryParameters['order'], startsWith('name'));

      // Verify inventory balances query filters
      final balReq = capturedRequests.firstWhere((r) => r.url.path.contains('inventory_balances'));
      expect(balReq.url.queryParameters['business_id'], 'eq.$validBizId');
      expect(balReq.url.queryParameters['location_id'], 'eq.$validLocId');
      expect(balReq.url.queryParameters['select']?.replaceAll(' ', ''), 'variant_id,available_qty');
    });

    test('REQ-05a: Real query path — products-query permission failure rethrows 42501', () async {
      final capturedRequests = <http.Request>[];

      final mockTransport = MockClient((req) async {
        capturedRequests.add(req);

        if (req.url.path.contains('products')) {
          return http.Response(
            jsonEncode({
              'code': '42501',
              'message': 'permission denied for table products',
              'details': null,
              'hint': null,
            }),
            403,
            headers: {'content-type': 'application/json'},
            request: req,
          );
        }
        return http.Response('{"error":"Unhandled route"}', 404, request: req);
      });

      final client = _InjectedTransportClient(
        mockAuth: _TestAuthAuthenticated(),
        transport: mockTransport,
      );
      final repo = TransfersRepository(client: client);

      expect(
        () => repo.getTransferPickableVariants(
          businessId: validBizId,
          sourceLocationId: validLocId,
        ),
        throwsA(
          isA<PostgrestException>()
              .having((e) => e.code, 'code', '42501')
              .having((e) => e.message, 'message', contains('permission denied')),
        ),
      );

      // Settle pending call
      await Future<void>.delayed(Duration.zero);
      expect(capturedRequests.length, 1);
    });

    test('REQ-05b: Real query path — balances-query failure after products load rethrows 42501', () async {
      final capturedRequests = <http.Request>[];

      final mockTransport = MockClient((req) async {
        capturedRequests.add(req);

        if (req.url.path.contains('products')) {
          // Products query succeeds with active product & variant
          return http.Response(
            jsonEncode([
              {
                'id': '55555555-5555-5555-5555-555555555555',
                'name': 'Signature Linen Shirt',
                'sku': 'SLS-PROD',
                'status': 'active',
                'tags': ['Summer', 'Linen'],
                'low_stock_threshold': 10,
                'product_variants': [
                  {
                    'id': '44444444-4444-4444-4444-444444444444',
                    'product_id': '55555555-5555-5555-5555-555555555555',
                    'sku': 'SLS-WHT-M',
                    'barcode': '8901234567890',
                    'color': 'White',
                    'size': 'M',
                    'cost_price_cents': 120000,
                    'retail_price_cents': 240000,
                    'status': 'active',
                    'low_stock_threshold': 5,
                  }
                ],
                'product_media': [],
              }
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: req,
          );
        }

        if (req.url.path.contains('inventory_balances')) {
          // Balances query fails with permission denied
          return http.Response(
            jsonEncode({
              'code': '42501',
              'message': 'permission denied for table inventory_balances',
              'details': null,
              'hint': null,
            }),
            403,
            headers: {'content-type': 'application/json'},
            request: req,
          );
        }

        return http.Response('{"error":"Unhandled route"}', 404, request: req);
      });

      final client = _InjectedTransportClient(
        mockAuth: _TestAuthAuthenticated(),
        transport: mockTransport,
      );
      final repo = TransfersRepository(client: client);

      expect(
        () => repo.getTransferPickableVariants(
          businessId: validBizId,
          sourceLocationId: validLocId,
        ),
        throwsA(
          isA<PostgrestException>()
              .having((e) => e.code, 'code', '42501')
              .having((e) => e.message, 'message', contains('permission denied for table inventory_balances')),
        ),
      );

      await Future<void>.delayed(Duration.zero);
      expect(capturedRequests.length, 2);
    });

    test('REQ-04b: Real query path — successful products and balances with correct business/location filters', () async {
      final capturedRequests = <http.Request>[];

      final mockTransport = MockClient((req) async {
        capturedRequests.add(req);

        if (req.url.path.contains('products')) {
          return http.Response(
            jsonEncode([
              {
                'id': '55555555-5555-5555-5555-555555555555',
                'name': 'Signature Linen Shirt',
                'sku': 'SLS-PROD',
                'status': 'active',
                'tags': ['Summer', 'Linen'],
                'low_stock_threshold': 10,
                'product_variants': [
                  {
                    'id': '44444444-4444-4444-4444-444444444444',
                    'product_id': '55555555-5555-5555-5555-555555555555',
                    'sku': 'SLS-WHT-M',
                    'barcode': '8901234567890',
                    'color': 'White',
                    'size': 'M',
                    'cost_price_cents': 120000,
                    'retail_price_cents': 240000,
                    'status': 'active',
                    'low_stock_threshold': 5,
                  }
                ],
                'product_media': [],
              }
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: req,
          );
        }

        if (req.url.path.contains('inventory_balances')) {
          return http.Response(
            jsonEncode([
              {
                'variant_id': '44444444-4444-4444-4444-444444444444',
                'available_qty': 45,
              }
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: req,
          );
        }

        return http.Response('{"error":"Unhandled route"}', 404, request: req);
      });

      final client = _InjectedTransportClient(
        mockAuth: _TestAuthAuthenticated(),
        transport: mockTransport,
      );
      final repo = TransfersRepository(client: client);

      final variants = await repo.getTransferPickableVariants(
        businessId: validBizId,
        sourceLocationId: validLocId,
      );

      expect(variants.length, 1);
      final v = variants.first;
      expect(v.variantId, '44444444-4444-4444-4444-444444444444');
      expect(v.productName, 'Signature Linen Shirt');
      expect(v.sku, 'SLS-WHT-M');
      expect(v.availableAtSource, 45);
      expect(v.unitCost, 1200.0);

      expect(capturedRequests.length, 2);
      expect(capturedRequests[0].url.queryParameters['business_id'], 'eq.$validBizId');
      expect(capturedRequests[0].url.queryParameters['status'], 'neq.archived');
      expect(capturedRequests[1].url.queryParameters['business_id'], 'eq.$validBizId');
      expect(capturedRequests[1].url.queryParameters['location_id'], 'eq.$validLocId');
    });
  });

  group('NewStockTransferView: Stage 5 UI State & Retry Verification', () {
    setUp(() {
      AuthorizationService.instance.resetForTesting();
      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
      CurrentBusinessService.instance.setCurrentBusinessId(validBizId);
      LocationRepository.setLocationsForTesting(validBizId, testLocations);
      TransfersRepository.clearTestingTransferPickableVariants();
    });

    tearDown(() {
      AuthorizationService.instance.resetForTesting();
      CurrentBusinessService.instance.setCurrentBusinessId(null);
      LocationRepository.clearTestingLocations();
      TransfersRepository.clearTestingTransferPickableVariants();
    });

    Widget buildApp() {
      return MaterialApp(
        theme: ThemeData(
          useMaterial3: true,
          fontFamily: 'Inter',
        ),
        home: const Scaffold(
          body: NewStockTransferView(),
        ),
      );
    }

    testWidgets('REQ-06: Error state renders authoritative heading, truthful detail, and Retry button', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Simulate a server query failure
      TransfersRepository.setTestingError(
        const PostgrestException(
          message: 'statement timeout after 5000ms',
          code: '57014',
        ),
      );

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Open item picker modal
      final openBtn = find.byKey(const Key('add_items_to_manifest_btn'));
      await tester.tap(openBtn);
      await tester.pumpAndSettle();

      // Error heading and message must be present
      expect(find.text('Unable to load transferable inventory'), findsOneWidget);
      expect(find.text('Please check your connection and try again.'), findsOneWidget);
      expect(find.byKey(const Key('transfer_picker_retry_btn')), findsOneWidget);

      // Must NOT display misleading "No stock is available"
      expect(
        find.text('No stock is available to transfer from Central Warehouse.'),
        findsNothing,
      );
    });

    testWidgets('REQ-07: Successful retry clears error state and renders catalog variants', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Start with error
      TransfersRepository.setTestingError(
        Exception('Network connectivity failure'),
      );

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Unable to load transferable inventory'), findsOneWidget);

      // Clear error and configure valid variants
      TransfersRepository.setTestingTransferPickableVariants(samplePickableVariants);

      // Tap Retry button
      await tester.tap(find.byKey(const Key('transfer_picker_retry_btn')));
      await tester.pumpAndSettle();

      // Error must disappear and items must appear
      expect(find.text('Unable to load transferable inventory'), findsNothing);
      expect(find.text('Signature Linen Shirt'), findsOneWidget);
      expect(find.textContaining('SLS-WHT-M'), findsOneWidget);
    });

    testWidgets('REQ-08: Zero-stock items cannot be selected for transfer', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      TransfersRepository.setTestingTransferPickableVariants(samplePickableVariants);

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pumpAndSettle();

      // Tap zero-stock item (Tailored Trousers)
      await tester.tap(find.text('Tailored Trousers'));
      await tester.pumpAndSettle();

      // Should show warning snackbar, not navigate into item detail view
      expect(find.textContaining('Cannot transfer out-of-stock item'), findsOneWidget);
      expect(find.text('Add to Transfer'), findsNothing);
    });

    testWidgets('REQ-09: Location switch purges previous variants and prevents stale data display', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      TransfersRepository.setTestingVariantsByLocation({
        validLocId: [
          const TransferPickableVariant(
            variantId: 'var-wh-1',
            productId: 'prod-wh-1',
            productName: 'Warehouse Exclusive Silk',
            sku: 'WES-001',
            availableAtSource: 40,
          ),
        ],
        validDestLocId: [
          const TransferPickableVariant(
            variantId: 'var-fs-1',
            productId: 'prod-fs-1',
            productName: 'Flagship Cashmere Scarf',
            sku: 'FCS-002',
            availableAtSource: 12,
          ),
        ],
      });

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Check initial location (Central Warehouse)
      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Warehouse Exclusive Silk'), findsOneWidget);
      expect(find.text('Flagship Cashmere Scarf'), findsNothing);

      // Close modal
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Switch From Location to Flagship Store
      await tester.tap(find.byKey(const Key('from_location_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Flagship Store').last);
      await tester.pumpAndSettle();

      // Open item picker modal again
      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pumpAndSettle();

      // Picker must now display Flagship Cashmere Scarf and zero stale Warehouse items
      expect(find.text('Flagship Cashmere Scarf'), findsOneWidget);
      expect(find.text('Warehouse Exclusive Silk'), findsNothing);
    });

    testWidgets('REQ-10: Invalid quantity or empty manifest rejects transfer dispatch', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // With empty manifest, 'Ship Transfer' button is disabled
      final shipBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Ship Transfer'),
      );
      expect(shipBtn.enabled, isFalse);

      // Tapping 'Save Draft' with empty manifest shows authoritative validation snackbar
      final saveDraftBtn = find.widgetWithText(OutlinedButton, 'Save Draft');
      expect(saveDraftBtn, findsOneWidget);
      await tester.tap(saveDraftBtn);
      await tester.pumpAndSettle();

      expect(
        find.text('Add at least one item to the transfer manifest.'),
        findsOneWidget,
      );
    });
  });

  group('NewStockTransferView: Stage 5 Controlled Completer Deterministic Race Tests', () {
    setUp(() {
      AuthorizationService.instance.resetForTesting();
      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
      CurrentBusinessService.instance.setCurrentBusinessId(validBizId);
      LocationRepository.setLocationsForTesting(validBizId, testLocations);
      TransfersRepository.clearTestingTransferPickableVariants();
    });

    tearDown(() {
      AuthorizationService.instance.resetForTesting();
      CurrentBusinessService.instance.setCurrentBusinessId(null);
      LocationRepository.clearTestingLocations();
      TransfersRepository.clearTestingTransferPickableVariants();
    });

    Widget buildApp() {
      return const MaterialApp(
        home: Scaffold(
          body: NewStockTransferView(),
        ),
      );
    }

    testWidgets('RACE-01: Tenant change while request is pending invalidates response and clears visible results', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final c1 = Completer<List<TransferPickableVariant>>();
      TransfersRepository.setTestingAsyncHandler((bizId, locId) => c1.future);

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Open item picker modal
      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pump(); // Start fetch

      expect(find.text('Loading inventory from Central Warehouse...'), findsOneWidget);

      // Tenant changes while request is pending
      CurrentBusinessService.instance.setCurrentBusinessId('99999999-9999-9999-9999-999999999999');
      await tester.pump(); // Trigger listener

      // Old request now completes
      c1.complete([warehouseVariant]);
      await tester.pumpAndSettle();

      // Stale warehouse variant must NEVER appear
      expect(find.text('Warehouse Exclusive Silk'), findsNothing);
      expect(find.textContaining('WES-001'), findsNothing);
    });

    testWidgets('RACE-02: Source-location change while request is pending discards stale completion', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final c1 = Completer<List<TransferPickableVariant>>();
      TransfersRepository.setTestingAsyncHandler((bizId, locId) => c1.future);

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pump(); // Fetch started for Central Warehouse

      expect(find.text('Loading inventory from Central Warehouse...'), findsOneWidget);

      // Source location changes while request 1 is pending
      final state = tester.state<NewStockTransferViewState>(find.byType(NewStockTransferView));
      state.selectFromLocation('Flagship Store');
      await tester.pump();

      // Request 1 completes with old warehouse items
      c1.complete([warehouseVariant]);
      await tester.pumpAndSettle();

      // Stale warehouse variant must NEVER appear
      expect(find.text('Warehouse Exclusive Silk'), findsNothing);
    });

    testWidgets('RACE-03: Old success arriving after newer success is discarded without overwriting newer catalog', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final c1 = Completer<List<TransferPickableVariant>>();
      final c2 = Completer<List<TransferPickableVariant>>();
      int callIndex = 0;

      TransfersRepository.setTestingAsyncHandler((bizId, locId) {
        callIndex++;
        if (callIndex == 1) return c1.future;
        return c2.future;
      });

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Request 1 starts for Central Warehouse
      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pump();

      expect(find.text('Loading inventory from Central Warehouse...'), findsOneWidget);

      // Context changes to Flagship Store
      final state = tester.state<NewStockTransferViewState>(find.byType(NewStockTransferView));
      state.selectFromLocation('Flagship Store');
      await tester.pump();

      // Tap Retry to spawn Request 2 for Flagship Store
      expect(find.byKey(const Key('transfer_picker_retry_btn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('transfer_picker_retry_btn')));
      await tester.pump();

      expect(find.text('Loading inventory from Flagship Store...'), findsOneWidget);

      // Request 2 completes FIRST with flagship variants
      c2.complete([flagshipVariant]);
      await tester.pumpAndSettle();

      // Flagship item is visible
      expect(find.text('Flagship Cashmere Scarf'), findsOneWidget);

      // Request 1 completes LATER with warehouse variants
      c1.complete([warehouseVariant]);
      await tester.pumpAndSettle();

      // Assert: Flagship item is STILL displayed; old warehouse item is completely ignored
      expect(find.text('Flagship Cashmere Scarf'), findsOneWidget);
      expect(find.text('Warehouse Exclusive Silk'), findsNothing);
    });

    testWidgets('RACE-04: Old error arriving after newer success is discarded without corrupting visible catalog', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final c1 = Completer<List<TransferPickableVariant>>();
      final c2 = Completer<List<TransferPickableVariant>>();
      int callIndex = 0;

      TransfersRepository.setTestingAsyncHandler((bizId, locId) {
        callIndex++;
        if (callIndex == 1) return c1.future;
        return c2.future;
      });

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Request 1 starts
      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pump();

      // Context changes
      final state = tester.state<NewStockTransferViewState>(find.byType(NewStockTransferView));
      state.selectFromLocation('Flagship Store');
      await tester.pump();

      // Tap Retry to spawn Request 2
      await tester.tap(find.byKey(const Key('transfer_picker_retry_btn')));
      await tester.pump();

      // Request 2 completes FIRST with success
      c2.complete([flagshipVariant]);
      await tester.pumpAndSettle();

      expect(find.text('Flagship Cashmere Scarf'), findsOneWidget);

      // Old Request 1 completes LATER with error
      c1.completeError(Exception('Old network failure'));
      await tester.pumpAndSettle();

      // Catalog is NOT corrupted by old error
      expect(find.text('Flagship Cashmere Scarf'), findsOneWidget);
      expect(find.text('Unable to load transferable inventory'), findsNothing);
    });

    testWidgets('RACE-05: Picker dialog closed/dismissed before completion does not throw or corrupt state', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final c1 = Completer<List<TransferPickableVariant>>();
      TransfersRepository.setTestingAsyncHandler((bizId, locId) => c1.future);

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pump();

      // Close modal before completion
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Dialog is gone
      expect(find.byType(AlertDialog), findsNothing);

      // Request completes while picker is closed
      c1.complete([warehouseVariant]);
      await tester.pumpAndSettle();

      // Assert no crash or unhandled error
      expect(tester.takeException(), isNull);
    });

    testWidgets('RACE-05b: Parent NewStockTransferView disposal while fetch is pending handles success without setState-after-dispose', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final cSuccess = Completer<List<TransferPickableVariant>>();
      TransfersRepository.setTestingAsyncHandler((bizId, locId) => cSuccess.future);

      final showParent = ValueNotifier<bool>(true);
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: showParent,
            builder: (_, show, _) => show ? const Scaffold(body: NewStockTransferView()) : const SizedBox(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pump();

      // Pop dialog and dispose parent NewStockTransferView while fetch is in-flight
      Navigator.of(tester.element(find.byType(AlertDialog))).pop();
      showParent.value = false;
      await tester.pumpAndSettle();

      // Complete fetch with success after parent disposal
      cSuccess.complete([warehouseVariant]);
      await tester.pump();

      expect(tester.takeException(), isNull);
    });

    testWidgets('RACE-05c: Parent NewStockTransferView disposal while fetch is pending handles error without setState-after-dispose', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final cError = Completer<List<TransferPickableVariant>>();
      TransfersRepository.setTestingAsyncHandler((bizId, locId) => cError.future);

      final showParent = ValueNotifier<bool>(true);
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: showParent,
            builder: (_, show, _) => show ? const Scaffold(body: NewStockTransferView()) : const SizedBox(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pump();

      // Pop dialog and dispose parent NewStockTransferView while fetch is in-flight
      Navigator.of(tester.element(find.byType(AlertDialog))).pop();
      showParent.value = false;
      await tester.pumpAndSettle();

      // Complete fetch with error after parent disposal
      cError.completeError(Exception('Late error after parent view disposal'));
      await tester.pump();

      expect(tester.takeException(), isNull);
    });

    testWidgets('RACE-06: Retry after context change fetches new context variants truthfully (all Completers resolved)', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final c1 = Completer<List<TransferPickableVariant>>();
      final c2 = Completer<List<TransferPickableVariant>>();
      final queriedLocIds = <String>[];

      TransfersRepository.setTestingAsyncHandler((bizId, locId) {
        queriedLocIds.add(locId);
        if (queriedLocIds.length == 1) return c1.future;
        return c2.future;
      });

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Open picker: queries Central Warehouse
      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pump();

      expect(queriedLocIds, [validLocId]);

      // Change location context to Flagship Store
      final state = tester.state<NewStockTransferViewState>(find.byType(NewStockTransferView));
      state.selectFromLocation('Flagship Store');
      await tester.pump();

      // Tap Retry
      await tester.tap(find.byKey(const Key('transfer_picker_retry_btn')));
      await tester.pump();

      // Query 2 must target Flagship Store (validDestLocId)
      expect(queriedLocIds, [validLocId, validDestLocId]);

      // Complete query 2
      c2.complete([flagshipVariant]);
      await tester.pumpAndSettle();

      expect(find.text('Flagship Cashmere Scarf'), findsOneWidget);
      expect(find.text('Warehouse Exclusive Silk'), findsNothing);

      // Cleanly resolve initial pending Completer c1 before teardown
      c1.complete([warehouseVariant]);
      await tester.pumpAndSettle();
    });

    testWidgets('RACE-07: Old requests cannot clear the new loading state while active request is pending', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final c1 = Completer<List<TransferPickableVariant>>();
      final c2 = Completer<List<TransferPickableVariant>>();
      int callCount = 0;

      TransfersRepository.setTestingAsyncHandler((bizId, locId) {
        callCount++;
        if (callCount == 1) return c1.future;
        return c2.future;
      });

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Request 1 starts
      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pump();

      // Context changes and Retry clicked to start Request 2
      final state = tester.state<NewStockTransferViewState>(find.byType(NewStockTransferView));
      state.selectFromLocation('Flagship Store');
      await tester.pump();

      await tester.tap(find.byKey(const Key('transfer_picker_retry_btn')));
      await tester.pump();

      // Loading state for Request 2 is active
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Loading inventory from Flagship Store...'), findsOneWidget);

      // Old Request 1 completes
      c1.complete([warehouseVariant]);
      await tester.pump();

      // Assert: Old request DID NOT clear the loading indicator of Request 2!
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Loading inventory from Flagship Store...'), findsOneWidget);
      expect(find.text('Warehouse Exclusive Silk'), findsNothing);

      // Request 2 completes
      c2.complete([flagshipVariant]);
      await tester.pumpAndSettle();

      // Now loading indicator is cleared and flagship variant is visible
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Flagship Cashmere Scarf'), findsOneWidget);
    });

    testWidgets('RACE-08: Rapid repeated taps on Retry control while replacement request is pending spawn exactly one call', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final cInitial = Completer<List<TransferPickableVariant>>();
      final cReplacement = Completer<List<TransferPickableVariant>>();
      int fetchCallCount = 0;

      TransfersRepository.setTestingAsyncHandler((bizId, locId) {
        fetchCallCount++;
        if (fetchCallCount == 1) return cInitial.future;
        return cReplacement.future;
      });

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Open item picker modal
      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pump();

      expect(fetchCallCount, 1);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Complete initial request with failure so error state & Retry control are rendered
      cInitial.completeError(Exception('Initial network timeout'));
      await tester.pumpAndSettle();

      // Verify authoritative error state and Retry button are displayed
      expect(find.text('Unable to load transferable inventory'), findsOneWidget);
      final retryFinder = find.byKey(const Key('transfer_picker_retry_btn'));
      expect(retryFinder, findsOneWidget);

      // Rapidly invoke the actual Retry control multiple times while replacement request remains pending
      await tester.tap(retryFinder, warnIfMissed: false);
      await tester.tap(retryFinder, warnIfMissed: false);
      await tester.tap(retryFinder, warnIfMissed: false);

      // Pump a frame while replacement request is still pending
      await tester.pump();

      // Assert: exactly one replacement repository call (total 2: 1 initial + 1 replacement)
      expect(fetchCallCount, 2);

      // Assert truthful loading state is active
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Loading inventory from Central Warehouse...'), findsOneWidget);

      // Successfully complete the replacement request
      cReplacement.complete([warehouseVariant]);
      await tester.pumpAndSettle();

      // Assert successful completion and stable call count
      expect(fetchCallCount, 2);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Warehouse Exclusive Silk'), findsOneWidget);
    });
  });
}
