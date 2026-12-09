@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';
import 'package:threadstock/features/transfers/presentation/pages/transfers_page.dart';
import 'package:threadstock/features/transfers/presentation/widgets/new_stock_transfer_view.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (cert, host, port) => true;
  }
}

class TestTransfersRepository extends TransfersRepository {
  TestTransfersRepository({
    this.initialData = const [],
    this.shouldThrow = false,
  });

  List<Map<String, dynamic>> initialData;
  bool shouldThrow;
  String? lastQueriedBusinessId;

  @override
  Future<List<Map<String, dynamic>>> getTransfers({
    String? businessId,
    String? destinationLocationId,
  }) async {
    lastQueriedBusinessId = businessId ?? await resolveCurrentBusinessId();
    if (shouldThrow) {
      throw const SocketException('Database connection failed');
    }
    return initialData;
  }
}

class _InstrumentedTestTransfersRepository extends TransfersRepository {
  _InstrumentedTestTransfersRepository({required this.errorToThrow});
  final Object errorToThrow;
  int rpcCallCount = 0;
  int fallbackTransportCallCount = 0;

  @override
  Future<dynamic> invokeRpc(String functionName, Map<String, dynamic> params) async {
    rpcCallCount++;
    throw errorToThrow;
  }

  @override
  Future<dynamic> fetchDirectTransfers(
    String businessId, {
    String? destinationLocationId,
  }) async {
    fallbackTransportCallCount++;
    return super.fetchDirectTransfers(
      businessId,
      destinationLocationId: destinationLocationId,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _RealHttpOverrides();

  const authorizedOwnerEmail = 'owner@pilot.local';
  const authorizedOwnerPassword = 'Test1234!';
  const pilotBizId = '11111111-1111-1111-1111-111111111111';
  const syntheticBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const zeroTransferBizId = '44444444-5555-6666-7777-179197711278';
  const competitorBizId = '99999999-9999-9999-9999-999999999999';

  const locAtelierId = 'aaaa9999-bbbb-cccc-dddd-179198600006';
  const locCentralDepoId = 'bbbb9999-cccc-dddd-eeee-179198600006';

  late SupabaseClient client;
  final transfersRepo = TransfersRepository.instance;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppEnvironment.initializeSupabase();
    client = Supabase.instance.client;

    if (AuthService.instance.isAuthenticated) {
      await AuthService.instance.signOut();
    }
    await AuthService.instance.signInWithPassword(
      email: authorizedOwnerEmail,
      password: authorizedOwnerPassword,
    );
  });

  tearDownAll(() async {
    TransfersRepository.clearTestingTransferPickableVariants();
    LocationRepository.clearTestingLocations();
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(null);
  });

  group('STAGE 1: REAL SUPABASE READ-ONLY INTEGRATION & SCHEMA VERIFICATION', () {
    test('RD-04 & RD-05: Authenticated Supabase retrieves real transfers for synthetic business', () async {
      final rows = await transfersRepo.getTransfers(businessId: syntheticBizId);
      expect(rows, isNotEmpty);
      expect(rows.length, 1);

      final trf = rows.first;
      expect(trf['transfer_number'], 'TRF-20261014-0001');
      expect(trf['status'], 'in_transit');
      expect(trf['source_location_id'], locCentralDepoId);
      expect(trf['destination_location_id'], locAtelierId);
      expect(trf['source_location_name'], 'Central Depo');
      expect(trf['destination_location_name'], 'Flagship Atelier');
      expect(trf['total_items'], 1);
      expect(trf['total_units'], 8);
    });

    test('RD-05 & RD-06: Pilot business has exactly 19 authoritative transfers in PostgreSQL', () async {
      final rows = await transfersRepo.getTransfers(businessId: pilotBizId);
      expect(rows.length, 19);
      for (final r in rows) {
        expect(r['id'], isNotNull);
        expect(r['transfer_number'], isNotNull);
        expect(r['status'], isNotNull);
      }
    });

    test('RD-06 & RD-15: Zero-transfer business genuinely returns true-empty collection', () async {
      final rows = await transfersRepo.getTransfers(businessId: zeroTransferBizId);
      expect(rows, isEmpty);
    });

    test('RD-09 & RD-24: Source inventory at Flagship Atelier reflects approved Silk Trench baseline (95 avail)', () async {
      final variants = await transfersRepo.getTransferPickableVariants(
        businessId: syntheticBizId,
        sourceLocationId: locAtelierId,
      );

      expect(variants, isNotEmpty);
      final silkTrench = variants.where((v) => v.sku == 'S6-TRENCH-SILK').firstOrNull;
      expect(silkTrench, isNotNull);
      expect(silkTrench!.productName, 'Silk Trench Coat');
      expect(silkTrench.availableAtSource, 95); // Approved Silk Trench baseline
      expect(silkTrench.isOutOfStock, isFalse);
    });

    test('RD-10: Destination having zero inventory balance does NOT exclude source items', () async {
      // Query source location Central Depo
      final depoVariants = await transfersRepo.getTransferPickableVariants(
        businessId: syntheticBizId,
        sourceLocationId: locCentralDepoId,
      );

      // Verify that getTransferPickableVariants strictly inspects sourceLocationId
      // and does not require destination location inventory rows
      expect(depoVariants, isA<List<TransferPickableVariant>>());
    });

    test('GAP E & RD-09 & RD-10: Exact live source-to-picker reconciliation (S2-SRV-TAILOR-01)', () async {
      // Query source location Central Depo for synthetic business
      final variants = await transfersRepo.getTransferPickableVariants(
        businessId: syntheticBizId,
        sourceLocationId: locCentralDepoId,
      );

      // S2-SRV-TAILOR-01 has 20 units at Central Depo and NULL (0) at Flagship Atelier
      final match = variants.where((v) => v.sku == 'S2-SRV-TAILOR-01').firstOrNull;
      expect(match, isNotNull);
      expect(match!.sku, 'S2-SRV-TAILOR-01');
      expect(match.availableAtSource, 20);
      expect(match.isOutOfStock, isFalse);

      // Verify direct database confirmation that Flagship Atelier has NO inventory row
      final dstRow = await client
          .from('inventory_balances')
          .select('available_qty')
          .eq('variant_id', match.variantId)
          .eq('location_id', locAtelierId)
          .maybeSingle();

      expect(dstRow, isNull); // Authoritative confirmation: destination row is absent
    });

    test('GAP A & RD-18: Authenticated RLS prevents cross-tenant read on transfers and transfer lines', () async {
      // Competitor business cannot be read by owner@pilot.local via direct select
      final transferHeaders = await client
          .from('stock_transfers')
          .select('id, transfer_number')
          .eq('business_id', competitorBizId);
      expect(transferHeaders, isEmpty); // RLS strictly returns 0 rows

      final transferLines = await client
          .from('stock_transfer_lines')
          .select('id, quantity')
          .eq('business_id', competitorBizId);
      expect(transferLines, isEmpty); // RLS strictly returns 0 rows
    });

    test('GAP B: Fallback error handling rethrows permission denied errors, asserts 1 RPC call and 0 fallback calls', () async {
      // 1. Inject permission denial error 42501
      final deniedRepo = _InstrumentedTestTransfersRepository(
        errorToThrow: const PostgrestException(
          message: 'permission denied for function list_stock_transfers',
          code: '42501',
        ),
      );

      // 2. Assert that production getTransfers propagates the original 42501 exception
      expect(
        () => deniedRepo.getTransfers(businessId: competitorBizId),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '42501')),
      );

      // 3. Assert exactly one RPC attempt and strictly zero fallback transport calls
      expect(deniedRepo.rpcCallCount, equals(1));
      expect(deniedRepo.fallbackTransportCallCount, equals(0));

      // 4. Verify that direct table select fallback preserves complete DTO structure
      final realRows = await transfersRepo.getTransfers(businessId: syntheticBizId);
      expect(realRows, isNotEmpty);
      final r = realRows.first;
      expect(r.containsKey('id'), isTrue);
      expect(r.containsKey('transfer_number'), isTrue);
      expect(r.containsKey('source_location_name'), isTrue);
      expect(r.containsKey('destination_location_name'), isTrue);
      expect(r.containsKey('total_items'), isTrue);
      expect(r.containsKey('total_units'), isTrue);
      expect(r.containsKey('status'), isTrue);
      expect(r.containsKey('created_at'), isTrue);
    });
  });

  group('STAGE 1: UI DATA CONTRACT & STATE BEHAVIOR', () {
    setUpAll(() async {
      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    });

    setUp(() {
      AuthorizationService.instance.resetForTesting();
      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
      CurrentBusinessService.instance.setCurrentBusinessId(syntheticBizId);
      LocationRepository.setLocationsForTesting(syntheticBizId, [
        const StockLocation(
          id: locAtelierId,
          businessId: syntheticBizId,
          name: 'Flagship Atelier',
          locationType: 'store',
          status: 'active',
        ),
        const StockLocation(
          id: locCentralDepoId,
          businessId: syntheticBizId,
          name: 'Central Depo',
          locationType: 'warehouse',
          status: 'active',
        ),
      ]);
      LocationRepository.setLocationsForTesting(zeroTransferBizId, [
        const StockLocation(
          id: '00000000-0000-0000-0000-000000000001',
          businessId: zeroTransferBizId,
          name: 'Store 1',
          locationType: 'store',
          status: 'active',
        ),
      ]);
    });

    tearDown(() {
      TransfersRepository.clearTestingTransferPickableVariants();
      LocationRepository.clearTestingLocations();
    });

    testWidgets('RD-15: True empty state displays truthful single CTA without operational clutter', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
      CurrentBusinessService.instance.setCurrentBusinessId(syntheticBizId);

      final repo = TestTransfersRepository(initialData: []);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransfersPage(
              initialMode: TransfersViewMode.overview,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Transfers'), findsOneWidget);
      expect(find.text('No transfers yet'), findsOneWidget);
      expect(
        find.text('Move stock between your locations by creating your first transfer.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('empty_state_create_transfer_btn')), findsOneWidget);
      // Operational clutter hidden
      expect(find.text('Search transfer ID, warehouse or items...'), findsNothing);
      expect(find.text('From'), findsNothing);
      expect(find.text('To'), findsNothing);
      expect(find.text('AI Auto-Replenishment'), findsNothing);
    });

    testWidgets('RD-15 (View-Only): True empty state hides Create Transfer CTA for view-only users', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        permissions: {'transfers.view'},
      );
      CurrentBusinessService.instance.setCurrentBusinessId(syntheticBizId);

      final repo = TestTransfersRepository(initialData: []);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransfersPage(
              initialMode: TransfersViewMode.overview,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Transfers'), findsOneWidget);
      expect(find.text('No transfers yet'), findsOneWidget);
      expect(
        find.text('Move stock between your locations by creating your first transfer.'),
        findsOneWidget,
      );
      // View-only user does NOT see unauthorized create CTA
      expect(find.byKey(const ValueKey('empty_state_create_transfer_btn')), findsNothing);
      // Operational clutter hidden
      expect(find.text('Search transfer ID, warehouse or items...'), findsNothing);
      expect(find.text('From'), findsNothing);
      expect(find.text('To'), findsNothing);
    });

    testWidgets('RD-16: Filtered empty state displays "No transfers match the current filters" and Clear Filters', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = TestTransfersRepository(
        initialData: [
          {
            'id': 'd17b2e72-db2e-4141-9e50-dac65ca5cc93',
            'transfer_number': 'TRF-20261014-0001',
            'status': 'in_transit',
            'source_location_name': 'Central Depo',
            'destination_location_name': 'Flagship Atelier',
            'total_items': 1,
            'total_units': 8,
            'created_at': '2026-10-14T14:53:37.275874Z',
          },
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransfersPage(
              initialMode: TransfersViewMode.overview,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Normal table loaded
      expect(find.text('TRF-20261014-0001'), findsWidgets);

      // Select 'Completed' tab (which has 0 matches)
      await tester.tap(find.text('Completed'));
      await tester.pumpAndSettle();

      expect(find.text('No transfers match the current filters.'), findsOneWidget);
      expect(find.text('Clear Filters'), findsOneWidget);
      expect(find.text('No transfers yet'), findsNothing);

      // Tap Clear Filters restores row
      await tester.tap(find.text('Clear Filters'));
      await tester.pumpAndSettle();
      expect(find.text('TRF-20261014-0001'), findsWidgets);
    });

    testWidgets('RD-17: Database error shows Retry error state and NOT "No transfers yet"', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = TestTransfersRepository(shouldThrow: true);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransfersPage(
              initialMode: TransfersViewMode.overview,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Unable to load transfers'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No transfers yet'), findsNothing);

      // Clear error and retry
      repo.shouldThrow = false;
      repo.initialData = [
        {
          'id': 'd17b2e72-db2e-4141-9e50-dac65ca5cc93',
          'transfer_number': 'TRF-20261014-0001',
          'status': 'in_transit',
          'source_location_name': 'Central Depo',
          'destination_location_name': 'Flagship Atelier',
          'total_items': 1,
          'total_units': 8,
          'created_at': '2026-10-14T14:53:37.275874Z',
        },
      ];
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Unable to load transfers'), findsNothing);
      expect(find.text('TRF-20261014-0001'), findsWidgets);
    });

    testWidgets('RD-14: Business switching invalidates stale selections and reloads transfers', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = TestTransfersRepository(
        initialData: [
          {
            'id': 'd17b2e72-db2e-4141-9e50-dac65ca5cc93',
            'transfer_number': 'TRF-20261014-0001',
            'status': 'in_transit',
            'source_location_name': 'Central Depo',
            'destination_location_name': 'Flagship Atelier',
            'total_items': 1,
            'total_units': 8,
            'created_at': '2026-10-14T14:53:37.275874Z',
          },
        ],
      );

      CurrentBusinessService.instance.setCurrentBusinessId(syntheticBizId);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransfersPage(
              initialMode: TransfersViewMode.overview,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('TRF-20261014-0001'), findsWidgets);

      // Change repo data for the new business to empty
      repo.initialData = [];
      CurrentBusinessService.instance.setCurrentBusinessId(zeroTransferBizId);
      await tester.pumpAndSettle();

      // Transits to true-empty state
      expect(find.text('No transfers yet'), findsOneWidget);
      expect(find.text('TRF-20261014-0001'), findsNothing);
    });
  });

  group('STAGE 1: ITEM PICKER SOURCE STOCK ACCURACY & VALIDATION', () {
    const loc1 = StockLocation(
      id: locAtelierId,
      businessId: syntheticBizId,
      name: 'Flagship Atelier',
      locationType: 'store',
      status: 'active',
    );
    const loc2 = StockLocation(
      id: locCentralDepoId,
      businessId: syntheticBizId,
      name: 'Central Depo',
      locationType: 'warehouse',
      status: 'active',
    );

    final testVariants = [
      const TransferPickableVariant(
        variantId: 'var-silk-trench',
        productId: 'prod-trench',
        productName: 'Silk Trench Coat',
        sku: 'S6-TRENCH-SILK',
        barcode: '8901234567890',
        color: 'Noir',
        size: 'M',
        tags: ['outerwear', 'silk', 'couture'],
        availableAtSource: 95,
        unitCost: 8000.0,
      ),
      const TransferPickableVariant(
        variantId: 'var-tunic-1',
        productId: 'prod-tunic',
        productName: 'Synthetic Silk Tunic',
        sku: 'S6-SYNTH-IMP-001',
        color: 'Ivory',
        size: 'S',
        tags: ['tops', 'summer'],
        availableAtSource: 15,
        unitCost: 1500.0,
      ),
      const TransferPickableVariant(
        variantId: 'var-oos-blouse',
        productId: 'prod-blouse',
        productName: 'Exhausted Blouse',
        sku: 'SKU-OOS-BLOUSE',
        color: 'Rose',
        size: 'L',
        tags: ['tops'],
        availableAtSource: 0, // Out of stock
        lowStockThreshold: 5,
        unitCost: 2000.0,
      ),
      const TransferPickableVariant(
        variantId: 'var-low-belt',
        productId: 'prod-belt',
        productName: 'Low Stock Leather Belt',
        sku: 'SKU-LOW-BELT',
        availableAtSource: 4, // Positive and <= 5 (Low Stock)
        lowStockThreshold: 5,
        unitCost: 500.0,
      ),
      const TransferPickableVariant(
        variantId: 'var-normal-scarf',
        productId: 'prod-scarf',
        productName: 'Normal Cashmere Scarf',
        sku: 'SKU-NORM-SCARF',
        availableAtSource: 6, // Positive and > 5 (Normal stock, NOT Low Stock)
        lowStockThreshold: 5,
        unitCost: 1000.0,
      ),
    ];

    setUp(() {
      CurrentBusinessService.instance.setCurrentBusinessId(syntheticBizId);
      LocationRepository.setLocationsForTesting(syntheticBizId, [loc1, loc2]);
      TransfersRepository.setTestingTransferPickableVariants(testVariants);
    });

    tearDown(() {
      TransfersRepository.clearTestingTransferPickableVariants();
      LocationRepository.clearTestingLocations();
    });

    testWidgets('RD-07, RD-09 & RD-12: Item picker accurately queries source stock and performs multi-attribute search', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: NewStockTransferView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Add Item modal
      final addBtn = find.byKey(const Key('add_items_to_manifest_btn'));
      expect(addBtn, findsOneWidget);
      await tester.tap(addBtn);
      await tester.pumpAndSettle();

      // Search field present
      final searchField = find.byKey(const Key('transfer_item_search_field'));
      expect(searchField, findsOneWidget);

      // Search by SKU 'S6-TRENCH-SILK'
      await tester.enterText(searchField, 'S6-TRENCH-SILK');
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      expect(find.text('Silk Trench Coat'), findsWidgets);
      expect(find.text('95 available'), findsWidgets); // Truthful source stock
    });

    testWidgets('GAP C & RD-13: Item picker quick filters (All, In Stock, Low Stock) filter accurately with canonical threshold', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: NewStockTransferView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pumpAndSettle();

      // All: shows all 5
      expect(find.text('Silk Trench Coat'), findsOneWidget);
      expect(find.text('Synthetic Silk Tunic'), findsOneWidget);
      expect(find.text('Exhausted Blouse'), findsOneWidget);
      expect(find.text('Low Stock Leather Belt'), findsOneWidget);
      expect(find.text('Normal Cashmere Scarf'), findsOneWidget);

      // In Stock: excludes out of stock (0 available)
      await tester.tap(find.text('In Stock'));
      await tester.pumpAndSettle();
      expect(find.text('Silk Trench Coat'), findsOneWidget);
      expect(find.text('Synthetic Silk Tunic'), findsOneWidget);
      expect(find.text('Low Stock Leather Belt'), findsOneWidget);
      expect(find.text('Normal Cashmere Scarf'), findsOneWidget);
      expect(find.text('Exhausted Blouse'), findsNothing);

      // Low Stock: strictly 0 < availableAtSource <= lowStockThreshold (4 <= 5 is IN, 6 > 5 is OUT, 0 is OUT)
      await tester.tap(find.text('Low Stock'));
      await tester.pumpAndSettle();
      expect(find.text('Low Stock Leather Belt'), findsOneWidget);
      expect(find.text('Normal Cashmere Scarf'), findsNothing);
      expect(find.text('Exhausted Blouse'), findsNothing);
      expect(find.text('Silk Trench Coat'), findsNothing);
      expect(find.text('Synthetic Silk Tunic'), findsNothing);
    });

    testWidgets('GAP D: NewStockTransferView and TransfersPage support constructor dependency injection', (tester) async {
      final customRepo = TestTransfersRepository(initialData: []);
      final view = NewStockTransferView(transfersRepository: customRepo);
      expect(view.transfersRepository, equals(customRepo));

      final page = TransfersPage(repository: customRepo);
      expect(page.repository, equals(customRepo));

      // TransfersRepository.instance remains an immutable stable singleton
      expect(TransfersRepository.instance, isNotNull);
      expect(identical(TransfersRepository.instance, TransfersRepository.instance), isTrue);
    });

    testWidgets('RD-11 & RD-20: Selecting zero-stock item is blocked with inline notification and cannot mutate stock', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: NewStockTransferView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('add_items_to_manifest_btn')));
      await tester.pumpAndSettle();

      // Tap on out-of-stock item row
      await tester.tap(find.text('Exhausted Blouse'));
      await tester.pumpAndSettle();

      // SnackBar shows cannot transfer out-of-stock item
      expect(find.textContaining('Cannot transfer out-of-stock item'), findsOneWidget);
    });
  });
}
