@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/inventory_file_parser.dart';
import 'package:threadstock/features/inventory/data/inventory_ledger_repository.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/pending_stock_operation_store.dart';
import 'package:threadstock/features/inventory/data/stock_ageing_repository.dart';
import 'package:threadstock/features/inventory/data/stock_count_repository.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_analytics_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_adjustment_view.dart';

class _CustomHttpClient implements HttpClient {
  final HttpClient _inner;
  _CustomHttpClient(this._inner);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    if (_RealHttpOverrides.simulateNetworkFailure) {
      throw const SocketException('Simulated network connection refused');
    }
    return _inner.openUrl(method, url);
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);
  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('DELETE', url);
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('PATCH', url);
  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('HEAD', url);

  @override
  noSuchMethod(Invocation invocation) => invocation.memberName;
}

class _RealHttpOverrides extends HttpOverrides {
  static bool simulateNetworkFailure = false;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _CustomHttpClient(super.createHttpClient(context));
  }
}

String _generateUuid() {
  final random = Random();
  String hex(int len) =>
      List.generate(len, (_) => random.nextInt(16).toRadixString(16)).join();
  return '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
}

void main() {
  const protectedPilotBusinessId = '11111111-1111-1111-1111-111111111111';
  const testBusinessId = '88889999-aaaa-bbbb-cccc-179198600006';

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = _RealHttpOverrides();
    SharedPreferences.setMockInitialValues({});

    await AppEnvironment.initializeSupabase();

    await AuthService.instance.signInWithPassword(
      email: 'owner@pilot.local',
      password: 'Test1234!',
    );
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      roleName: 'Owner',
      permissions: {
        'inventory.view',
        'inventory.manage',
        'inventory.adjust',
        'inventory.counts',
        'inventory.import',
        'locations.manage',
      },
    );
  });

  setUp(() async {
    _RealHttpOverrides.simulateNetworkFailure = false;
    PendingStockOperationStore.customStorageFilePathForTesting =
        'test/tmp/stage5_pending_ops.json';
    PendingStockOperationStore.clearForTesting();
    StockAdjustmentViewState.clearUnresolvedRegistryForTesting();
  });

  tearDown(() async {
    _RealHttpOverrides.simulateNetworkFailure = false;
    PendingStockOperationStore.clearForTesting();
    StockAdjustmentViewState.clearUnresolvedRegistryForTesting();
    final f = File('test/tmp/stage5_pending_ops.json');
    if (f.existsSync()) {
      try {
        f.deleteSync();
      } catch (_) {}
    }
  });

  // ===========================================================================
  // SECTION 1: STOCK ADJUSTMENT — EXACTLY ONCE & TRUTHFUL OUTCOME FEEDBACK
  // ===========================================================================
  group('STAGE 5: Stock Adjustment Truthful Outcome & Safe Retries', () {
    test(
      'A. First submission succeeds and marks durable store resolved',
      () async {
        final sb = Supabase.instance.client;
        final repo = InventoryRepository(client: sb);
        final locRepo = LocationRepository(client: sb);
        final locs = await locRepo.getLocations(businessId: testBusinessId);
        expect(locs.isNotEmpty, isTrue);
        final targetLoc = locs.first;

        // Query an active variant for this business
        final rows = await sb
            .from('product_variants')
            .select('id, sku, products!inner(business_id)')
            .eq('products.business_id', testBusinessId)
            .limit(1);
        expect(rows.isNotEmpty, isTrue);
        final variantId = rows.first['id'] as String;

        // Balance before
        final balBefore = await sb
            .from('inventory_balances')
            .select('available_qty')
            .eq('business_id', testBusinessId)
            .eq('location_id', targetLoc.id)
            .eq('variant_id', variantId)
            .maybeSingle();
        final currentQty = (balBefore?['available_qty'] as num?)?.toInt() ?? 0;

        final opId = _generateUuid();
        final op = PendingStockOperation(
          operationId: opId,
          businessId: testBusinessId,
          userId: AuthService.instance.currentUser!.id,
          locationId: targetLoc.id,
          variantId: variantId,
          quantityDelta: 2,
          expectedCurrentQty: currentQty,
          reason: 'Stage 5 Authoritative Success Test',
          dispatchedAt: DateTime.now(),
          status: 'in_flight',
        );
        await PendingStockOperationStore.instance.recordInFlight(op);

        final res = await repo.adjustStock(
          locationId: targetLoc.id,
          variantId: variantId,
          quantityDelta: 2,
          expectedCurrentQty: currentQty,
          reason: 'Stage 5 Authoritative Success Test',
          idempotencyKey: opId,
        );

        expect(res['success'], isTrue);
        expect(res['idempotent_replay'], isFalse);
        expect(res['new_qty'], equals(currentQty + 2));

        await PendingStockOperationStore.instance.markResolved(
          opId,
          isReplay: false,
          details: 'Success confirmed',
        );

        final record = PendingStockOperationStore.instance
            .getOperationById(opId);
        expect(record?.status, equals('confirmed_posted'));
      },
    );

    test('B. Stale expected quantity returns PT409 Conflict', () async {
      final sb = Supabase.instance.client;
      final repo = InventoryRepository(client: sb);
      final locRepo = LocationRepository(client: sb);
      final locs = await locRepo.getLocations(businessId: testBusinessId);
      final targetLoc = locs.first;

      final rows = await sb
          .from('product_variants')
          .select('id, products!inner(business_id)')
          .eq('products.business_id', testBusinessId)
          .limit(1);
      final variantId = rows.first['id'] as String;

      final opId = _generateUuid();

      // Pass deliberately incorrect expected quantity (-999)
      try {
        await repo.adjustStock(
          locationId: targetLoc.id,
          variantId: variantId,
          quantityDelta: 1,
          expectedCurrentQty: -999,
          reason: 'Conflict Test',
          idempotencyKey: opId,
        );
        fail('Expected PT409 StateError was not thrown');
      } catch (e) {
        expect(
          e.toString().contains('409') ||
              e.toString().contains('PT409') ||
              e is PostgrestException ||
              e is StateError,
          isTrue,
        );
      }
    });

    test(
      'C. Deterministic lost response + Retry with same UUID confirms previously committed operation without duplicate ledger movement',
      () async {
        final sb = Supabase.instance.client;
        final repo = InventoryRepository(client: sb);
        final locRepo = LocationRepository(client: sb);
        final locs = await locRepo.getLocations(businessId: testBusinessId);
        final targetLoc = locs.first;

        final rows = await sb
            .from('product_variants')
            .select('id, products!inner(business_id)')
            .eq('products.business_id', testBusinessId)
            .limit(1);
        final variantId = rows.first['id'] as String;

        final bal = await sb
            .from('inventory_balances')
            .select('available_qty')
            .eq('business_id', testBusinessId)
            .eq('location_id', targetLoc.id)
            .eq('variant_id', variantId)
            .maybeSingle();
        final currentQty = (bal?['available_qty'] as num?)?.toInt() ?? 0;

        final opId = _generateUuid();

        // 1. First execution commits
        final res1 = await repo.adjustStock(
          locationId: targetLoc.id,
          variantId: variantId,
          quantityDelta: 3,
          expectedCurrentQty: currentQty,
          reason: 'Stage 5 Deterministic Replay',
          idempotencyKey: opId,
        );
        expect(res1['idempotent_replay'], isFalse);

        // Count ledger rows for this idempotency key
        final ledger1 = await sb
            .from('inventory_ledger')
            .select('id')
            .eq('business_id', testBusinessId)
            .eq('idempotency_key', opId);
        expect(ledger1.length, equals(1));

        // 2. Simulated response loss: Client times out and retries with exact same UUID
        final res2 = await repo.adjustStock(
          locationId: targetLoc.id,
          variantId: variantId,
          quantityDelta: 3,
          expectedCurrentQty: currentQty,
          reason: 'Stage 5 Deterministic Replay',
          idempotencyKey: opId,
        );

        // Authoritative server response MUST confirm it was an idempotent replay
        expect(res2['idempotent_replay'], isTrue);

        // Zero duplicate ledger movement
        final ledger2 = await sb
            .from('inventory_ledger')
            .select('id')
            .eq('business_id', testBusinessId)
            .eq('idempotency_key', opId);
        expect(ledger2.length, equals(1));
      },
    );
  });

  // ===========================================================================
  // SECTION 2: DAMAGED STOCK — TRUTHFUL OUTCOME & IDEMPOTENCY AUDIT
  // ===========================================================================
  group('STAGE 5: Damaged Stock Truthful Outcomes & Gap Analysis', () {
    test(
      'A. Insufficient stock definitely rejected with 22003 and does not mutate balance',
      () async {
        final sb = Supabase.instance.client;
        final repo = InventoryRepository(client: sb);
        final locRepo = LocationRepository(client: sb);
        final locs = await locRepo.getLocations(businessId: testBusinessId);
        final targetLoc = locs.first;

        final rows = await sb
            .from('product_variants')
            .select('id, products!inner(business_id)')
            .eq('products.business_id', testBusinessId)
            .limit(1);
        final variantId = rows.first['id'] as String;

        // Attempt to mark damaged with excessive quantity (999,999)
        try {
          await repo.recordDamagedStock(
            businessId: testBusinessId,
            locationId: targetLoc.id,
            variantId: variantId,
            action: 'mark_damaged',
            quantity: 999999,
            reason: 'Excessive Quantity Rejection Test',
            idempotencyKey: _generateUuid(),
          );
          fail('Should have been rejected for insufficient available stock');
        } catch (e) {
          expect(e.toString().contains('Insufficient available stock'), isTrue);
        }
      },
    );

    test(
      'B. Valid quarantine, restoration, and write-off reflect truthful balance deltas',
      () async {
        final sb = Supabase.instance.client;
        final repo = InventoryRepository(client: sb);
        final locRepo = LocationRepository(client: sb);
        final locs = await locRepo.getLocations(businessId: testBusinessId);
        final targetLoc = locs.first;

        final rows = await sb
            .from('product_variants')
            .select('id, products!inner(business_id)')
            .eq('products.business_id', testBusinessId)
            .limit(1);
        final variantId = rows.first['id'] as String;

        // Ensure at least 5 units available
        final bal = await sb
            .from('inventory_balances')
            .select('available_qty, damaged_qty')
            .eq('business_id', testBusinessId)
            .eq('location_id', targetLoc.id)
            .eq('variant_id', variantId)
            .maybeSingle();
        final currentAvail = (bal?['available_qty'] as num?)?.toInt() ?? 0;
        if (currentAvail < 5) {
          await repo.adjustStock(
            locationId: targetLoc.id,
            variantId: variantId,
            quantityDelta: 10,
            expectedCurrentQty: currentAvail,
            reason: 'Seed stock for DamagedStock Stage 5 test',
            idempotencyKey: _generateUuid(),
          );
        }

        // 1. Quarantine 2 units
        final qRes = await repo.recordDamagedStock(
          businessId: testBusinessId,
          locationId: targetLoc.id,
          variantId: variantId,
          action: 'mark_damaged',
          quantity: 2,
          reason: 'Stage 5 Quarantine Test',
          idempotencyKey: _generateUuid(),
        );
        expect(qRes['success'], isTrue);
        expect(qRes['action'], equals('mark_damaged'));
        expect(qRes['damaged_delta'], equals(2));
        expect(qRes['available_delta'], equals(-2));

        // 2. Restore 1 unit to sellable
        final rRes = await repo.recordDamagedStock(
          businessId: testBusinessId,
          locationId: targetLoc.id,
          variantId: variantId,
          action: 'restore_sellable',
          quantity: 1,
          reason: 'Stage 5 Restore Test',
          idempotencyKey: _generateUuid(),
        );
        expect(rRes['success'], isTrue);
        expect(rRes['damaged_delta'], equals(-1));
        expect(rRes['available_delta'], equals(1));

        // 3. Write-off 1 unit
        final wRes = await repo.recordDamagedStock(
          businessId: testBusinessId,
          locationId: targetLoc.id,
          variantId: variantId,
          action: 'write_off',
          quantity: 1,
          reason: 'Stage 5 Write-off Test',
          idempotencyKey: _generateUuid(),
        );
        expect(wRes['success'], isTrue);
        expect(wRes['damaged_delta'], equals(-1));
        expect(wRes['quantity_delta'], equals(-1)); // Reduces physical on-hand
      },
    );

    test(
      'C. Idempotency Gap Verification: record_damaged_stock lacks idempotency_key parameter',
      () async {
        final result = await Process.run('docker', [
          'exec',
          'supabase_db_threadstock',
          'psql',
          '-U',
          'postgres',
          '-d',
          'postgres',
          '-t',
          '-c',
          "SELECT prosrc FROM pg_proc WHERE proname = 'record_damaged_stock';",
        ]);
        final sqlSource = result.stdout.toString().toLowerCase();
        expect(sqlSource.isNotEmpty, isTrue);
        expect(
          sqlSource.contains('inventory_idempotency_keys'),
          isFalse,
          reason:
              'record_damaged_stock lacks idempotency key tracking. Retrying on lost response poses duplicate mutation risk.',
        );
      },
    );
  });

  // ===========================================================================
  // SECTION 3: REPOSITORY ERROR INTEGRITY — NO FALSE EMPTY STATES
  // ===========================================================================
  group(
    'STAGE 5: Repository Error Integrity (Invariants 3 & 8 — Never treat caught exception as empty)',
    () {
      test(
        'A. StockCountRepository.getStockCounts rethrows exception on connection failure',
        () async {
          _RealHttpOverrides.simulateNetworkFailure = true;
          final repo = StockCountRepository();

          expect(() async => await repo.getStockCounts(), throwsA(isA<SocketException>()));
        },
      );

      test(
        'B. InventoryLedgerRepository.getLedgerEntries rethrows exception on connection failure',
        () async {
          _RealHttpOverrides.simulateNetworkFailure = true;
          final repo = InventoryLedgerRepository();

          expect(() async => await repo.getLedgerEntries(), throwsA(isA<SocketException>()));
        },
      );

      test(
        'C. StockAgeingRepository.loadStockAgeing rethrows exception on database failure',
        () async {
          _RealHttpOverrides.simulateNetworkFailure = true;
          final repo = StockAgeingRepository();

          expect(() async => await repo.loadStockAgeing(), throwsA(isA<SocketException>()));
        },
      );

      test(
        'D. InventoryRepository.getDamagedBalances rethrows exception on database failure',
        () async {
          _RealHttpOverrides.simulateNetworkFailure = true;
          final repo = InventoryRepository();

          expect(
            () async => await repo.getDamagedBalances(
              businessId: testBusinessId,
            ),
            throwsA(isA<SocketException>()),
          );
        },
      );

      test(
        'E. LocationRepository.updateLocationStatus rethrows remote update failure',
        () async {
          _RealHttpOverrides.simulateNetworkFailure = true;
          final repo = LocationRepository();

          expect(
            () async => await repo.updateLocationStatus(
              locationId: 'loc-test',
              status: 'inactive',
              businessId: testBusinessId,
            ),
            throwsA(isA<SocketException>()),
          );
        },
      );
    },
  );

  // ===========================================================================
  // SECTION 4: INVENTORY IMPORT — ACCURATE COUNTS & NO FAKE COMPLETION
  // ===========================================================================
  group('STAGE 5: Inventory Import Truthful Counts & Rejection Feedback', () {
    test('A. Process inventory import rejects unauthorized user', () async {
      final unauthClient = SupabaseClient(
        AppEnvironment.supabaseUrl,
        AppEnvironment.supabasePublishableKey,
      );

      try {
        await unauthClient.rpc(
          'process_inventory_import',
          params: {
            'payload': {
              'job_id': '00000000-0000-0000-0000-000000000001',
              'business_id': testBusinessId,
              'rows': [],
            },
          },
        );
        fail('Should have failed with Authentication required');
      } catch (e) {
        expect(
          e.toString().contains('Authentication required') ||
              e.toString().contains('42501') ||
              e is PostgrestException,
          isTrue,
        );
      }
    });

    test(
      'B. Parser parses valid rows, calculates accurate counts without fabricating',
      () {
        const parser = InventoryFileParser();
        const csvContent = '''SKU,Product Name,Quantity,Retail Price,Location
TS-001,Premium Linen Shirt,25,1200,Flagship Store
TS-002,Silk Slip Dress,10,2500,Flagship Store
TS-003,Merino Crewneck,15,1800,Flagship Store''';

        final bytes = Uint8List.fromList(csvContent.codeUnits);
        final draft = parser.parse(fileName: 'test_import.csv', bytes: bytes);

        expect(draft.fileName, equals('test_import.csv'));
        expect(draft.totalRows, equals(3));
        expect(draft.headers.length, equals(5));
      },
    );
  });

  // ===========================================================================
  // SECTION 5: PHYSICAL STOCK COUNT — AUTHORITATIVE RECONCILIATION
  // ===========================================================================
  group(
    'STAGE 5: Stock Count Truthful Completion & Concurrency Invariants',
    () {
      test('A. Overlapping active counts for same location are rejected', () async {
        final sb = Supabase.instance.client;
        final countRepo = StockCountRepository(client: sb);
        final locRepo = LocationRepository(client: sb);
        final locs = await locRepo.getLocations(businessId: testBusinessId);
        final targetLoc = locs.first;

        // Cancel any lingering counts first to ensure clean baseline
        final activeCounts = await countRepo.getStockCounts(
          status: 'in_progress',
          locationId: targetLoc.id,
        );
        for (final c in activeCounts) {
          try {
            await countRepo.cancelStockCount(
              countId: c.id,
              reason: 'Stage 5 cleanup',
            );
          } catch (_) {}
        }

        // Start first count
        final startRes = await countRepo.startStockCount(
          locationId: targetLoc.id,
          countType: 'full',
          notes: 'Stage 5 Primary Count',
        );
        expect(startRes['status'], equals('in_progress'));
        final countId = startRes['count_id'] as String;

        try {
          // Attempt overlapping start for same location
          await countRepo.startStockCount(
            locationId: targetLoc.id,
            countType: 'full',
            notes: 'Stage 5 Overlapping Count',
          );
          fail('Should have been rejected with active count constraint');
        } catch (e) {
          expect(e.toString().contains('active stock count already exists'), isTrue);
        } finally {
          // Clean up started count
          try {
            await countRepo.cancelStockCount(
              countId: countId,
              reason: 'Stage 5 tear down',
            );
          } catch (_) {}
        }
      });

      test('B. Complete stock count reconciles and updates balances server-side', () async {
        final sb = Supabase.instance.client;
        final countRepo = StockCountRepository(client: sb);
        final locRepo = LocationRepository(client: sb);
        final locs = await locRepo.getLocations(businessId: testBusinessId);
        final targetLoc = locs.first;

        // Clean any in-progress
        final active = await countRepo.getStockCounts(
          status: 'in_progress',
          locationId: targetLoc.id,
        );
        for (final c in active) {
          try {
            await countRepo.cancelStockCount(countId: c.id, reason: 'Clean');
          } catch (_) {}
        }

        final start = await countRepo.startStockCount(
          locationId: targetLoc.id,
          countType: 'full',
          notes: 'Stage 5 Finalize Reconciliation Test',
        );
        final countId = start['count_id'] as String;

        final lines = await countRepo.getStockCountLines(countId: countId);
        expect(lines.isNotEmpty, isTrue);

        // Submit all lines with exact counted_qty
        final submitLines = lines.map((l) => {
          'variant_id': l.variantId,
          'counted_qty': l.expectedQty,
        }).toList();

        final submitRes = await countRepo.submitStockCount(
          countId: countId,
          lines: submitLines,
        );
        expect(submitRes['status'], equals('submitted'));

        // Finalize reconciliation
        final completeRes = await countRepo.completeStockCount(countId: countId);
        expect(completeRes['success'], isTrue);
        expect(completeRes['status'], equals('completed'));

        // Attempting to complete again MUST be rejected (never report completion twice)
        try {
          await countRepo.completeStockCount(countId: countId);
          fail('Should reject re-completing already completed count');
        } catch (e) {
          expect(e.toString().contains('Cannot reconcile') || e.toString().contains('completed') || e.toString().contains('status'), isTrue);
        }
      });
    },
  );

  // ===========================================================================
  // SECTION 6: INVENTORY ANALYTICS & PROTOTYPE PREVIEW DISCLOSURE
  // ===========================================================================
  group('STAGE 5: Inventory Analytics Preview Labeling Integrity', () {
    testWidgets('Prominently displays SAMPLE PREVIEW and NOT LIVE DATA indicator', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: InventoryAnalyticsView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PROTOTYPE PREVIEW — DEMONSTRATION DATA'), findsOneWidget);
      expect(find.text('NOT LIVE DATA'), findsOneWidget);
      expect(find.textContaining('simulated sample data and do NOT reflect or affect your real PostgreSQL inventory'), findsOneWidget);
    });
  });

  // ===========================================================================
  // SECTION 7: HARD PILOT FIXTURE SAFEGUARD (Invariant 47 Ledger Rows)
  // ===========================================================================
  group('STAGE 5: Protected Pilot Business Fixture Safeguard', () {
    test('Protected pilot business ledger row count remains EXACTLY 47', () async {
      final sb = Supabase.instance.client;
      final countRes = await sb
          .from('inventory_ledger')
          .select('id')
          .eq('business_id', protectedPilotBusinessId);

      expect(
        countRes.length,
        equals(47),
        reason:
            'Pilot ledger invariant VIOLATED: expected exactly 47 rows, found ${countRes.length}.',
      );
    });
  });
}
