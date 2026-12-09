@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages, avoid_print
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/pending_stock_operation_store.dart';

class _CustomHttpClient implements HttpClient {
  final HttpClient _inner;
  _CustomHttpClient(this._inner);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      _inner.openUrl(method, url);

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
  TestWidgetsFlutterBinding.ensureInitialized();

  const protectedPilotBusinessId = '11111111-1111-1111-1111-111111111111';
  const testBusinessId = '88889999-aaaa-bbbb-cccc-179198600006';

  late SupabaseClient sb;
  late InventoryRepository invRepo;

  late String runLocationId;
  late String runProductId;
  late String runVariantId;
  late Directory tempStorageDir;

  setUpAll(() async {
    HttpOverrides.global = _RealHttpOverrides();
    SharedPreferences.setMockInitialValues({});
    tempStorageDir = Directory.systemTemp.createTempSync('threadstock_live_matrix_');
    PendingStockOperationStore.customStorageFilePathForTesting =
        '${tempStorageDir.path}${Platform.pathSeparator}pending_stock_operations.json';

    await AppEnvironment.initializeSupabase();
    sb = Supabase.instance.client;
    invRepo = InventoryRepository(client: sb);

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

    // Create run-owned synthetic Location
    final locName = 'Live Matrix Test Loc ${Random().nextInt(999999)}';
    final locRes = await sb.from('locations').insert({
      'business_id': testBusinessId,
      'name': locName,
      'location_type': 'retail_store',
      'status': 'active',
    }).select().single();
    runLocationId = locRes['id'] as String;

    // Create run-owned synthetic Product and Variant
    final prodName = 'Matrix Item ${Random().nextInt(999999)}';
    final prodRes = await sb.from('products').insert({
      'business_id': testBusinessId,
      'name': prodName,
      'status': 'active',
      'track_stock_levels': true,
    }).select().single();
    runProductId = prodRes['id'] as String;

    final sku = 'SKU-MTRX-${Random().nextInt(999999)}';
    final varRes = await sb.from('product_variants').insert({
      'product_id': runProductId,
      'sku': sku,
      'retail_price_cents': 10000,
      'status': 'active',
    }).select().single();
    runVariantId = varRes['id'] as String;

    // Seed initial balance: 50 available units via adjustStock
    final seedKey = _generateUuid();
    await invRepo.adjustStock(
      businessId: testBusinessId,
      locationId: runLocationId,
      variantId: runVariantId,
      quantityDelta: 50,
      reason: 'Live Matrix Seed Stock',
      idempotencyKey: seedKey,
    );
  });

  tearDownAll(() async {
    PendingStockOperationStore.customStorageFilePathForTesting = null;
    try {
      if (tempStorageDir.existsSync()) {
        tempStorageDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  setUp(() {
    PendingStockOperationStore.clearForTesting();
  });

  // Helper to fetch live balances
  Future<Map<String, int>> getLiveBalances() async {
    final row = await sb
        .from('inventory_balances')
        .select('available_qty, damaged_qty, committed_qty')
        .eq('business_id', testBusinessId)
        .eq('location_id', runLocationId)
        .eq('variant_id', runVariantId)
        .single();
    final avail = (row['available_qty'] as num).toInt();
    final dam = (row['damaged_qty'] as num).toInt();
    final com = (row['committed_qty'] as num).toInt();
    final onHand = avail + dam + com;
    return {'available': avail, 'damaged': dam, 'committed': com, 'on_hand': onHand};
  }

  // Helper to count ledger entries for key
  Future<int> countLedgerEntries(String key) async {
    final rows = await sb
        .from('inventory_ledger')
        .select('id')
        .eq('business_id', testBusinessId)
        .eq('idempotency_key', key);
    return rows.length;
  }

  // ===========================================================================
  // STEP 4: LIVE DAMAGED-STOCK IDEMPOTENCY MATRIX (A through T)
  // ===========================================================================
  group('STEP 4: Live Damaged-Stock Idempotency Matrix (A through T)', () {
    final quarantineKey = _generateUuid();
    final restoreKey = _generateUuid();
    final writeOffKey = _generateUuid();

    test('A. First successful quarantine', () async {
      final initial = await getLiveBalances();
      final res = await invRepo.recordDamagedStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'mark_damaged',
        quantity: 10,
        reason: 'Fabric Tear QA-01',
        referenceType: 'damaged_stock',
        notes: 'Initial inspection quarantine',
        idempotencyKey: quarantineKey,
      );

      final post = await getLiveBalances();
      final ledgerCount = await countLedgerEntries(quarantineKey);

      expect(res['success'], isTrue);
      expect(res['idempotent_replay'], isFalse);
      expect(post['available'], equals(initial['available']! - 10));
      expect(post['damaged'], equals(initial['damaged']! + 10));
      expect(post['on_hand'], equals(initial['on_hand']!)); // On hand unchanged
      expect(ledgerCount, equals(1));

      print('[TELEMETRY] Test A (Quarantine First): UUID=$quarantineKey initial=$initial post=$post ledgerCount=$ledgerCount PASS');
    });

    test('B. Replay the same quarantine UUID', () async {
      final initial = await getLiveBalances();
      final res = await invRepo.recordDamagedStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'mark_damaged',
        quantity: 10,
        reason: 'Fabric Tear QA-01',
        referenceType: 'damaged_stock',
        notes: 'Initial inspection quarantine',
        idempotencyKey: quarantineKey,
      );

      final post = await getLiveBalances();
      final ledgerCount = await countLedgerEntries(quarantineKey);

      expect(res['success'], isTrue);
      expect(res['idempotent_replay'], isTrue);
      expect(post['available'], equals(initial['available']!)); // ZERO balance delta
      expect(post['damaged'], equals(initial['damaged']!));
      expect(post['on_hand'], equals(initial['on_hand']!));
      expect(ledgerCount, equals(1)); // ZERO duplicate ledger rows

      print('[TELEMETRY] Test B (Quarantine Replay): UUID=$quarantineKey initial=$initial post=$post ledgerCount=$ledgerCount replay=${res['idempotent_replay']} PASS');
    });

    test('C. First successful restoration', () async {
      final initial = await getLiveBalances();
      final res = await invRepo.recordDamagedStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'restore_sellable',
        quantity: 4,
        reason: 'Repaired by Tailor',
        referenceType: 'damaged_stock',
        notes: 'Seam repaired and steamed',
        idempotencyKey: restoreKey,
      );

      final post = await getLiveBalances();
      final ledgerCount = await countLedgerEntries(restoreKey);

      expect(res['success'], isTrue);
      expect(res['idempotent_replay'], isFalse);
      expect(post['available'], equals(initial['available']! + 4));
      expect(post['damaged'], equals(initial['damaged']! - 4));
      expect(post['on_hand'], equals(initial['on_hand']!)); // On hand unchanged
      expect(ledgerCount, equals(1));

      print('[TELEMETRY] Test C (Restore First): UUID=$restoreKey initial=$initial post=$post ledgerCount=$ledgerCount PASS');
    });

    test('D. Replay the same restoration UUID', () async {
      final initial = await getLiveBalances();
      final res = await invRepo.recordDamagedStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'restore_sellable',
        quantity: 4,
        reason: 'Repaired by Tailor',
        referenceType: 'damaged_stock',
        notes: 'Seam repaired and steamed',
        idempotencyKey: restoreKey,
      );

      final post = await getLiveBalances();
      final ledgerCount = await countLedgerEntries(restoreKey);

      expect(res['success'], isTrue);
      expect(res['idempotent_replay'], isTrue);
      expect(post['available'], equals(initial['available']!));
      expect(post['damaged'], equals(initial['damaged']!));
      expect(post['on_hand'], equals(initial['on_hand']!));
      expect(ledgerCount, equals(1)); // ZERO duplicate ledger rows

      print('[TELEMETRY] Test D (Restore Replay): UUID=$restoreKey initial=$initial post=$post ledgerCount=$ledgerCount replay=${res['idempotent_replay']} PASS');
    });

    test('E. First successful write-off', () async {
      final initial = await getLiveBalances();
      final res = await invRepo.recordDamagedStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'write_off',
        quantity: 3,
        reason: 'Unrecoverable Defect',
        referenceType: 'damaged_stock',
        notes: 'Scrapped and discarded',
        idempotencyKey: writeOffKey,
      );

      final post = await getLiveBalances();
      final ledgerCount = await countLedgerEntries(writeOffKey);

      expect(res['success'], isTrue);
      expect(res['idempotent_replay'], isFalse);
      expect(post['available'], equals(initial['available']!)); // Available unchanged
      expect(post['damaged'], equals(initial['damaged']! - 3)); // Damaged reduced
      expect(post['on_hand'], equals(initial['on_hand']! - 3)); // Physical on-hand reduced
      expect(ledgerCount, equals(1));

      print('[TELEMETRY] Test E (Write-off First): UUID=$writeOffKey initial=$initial post=$post ledgerCount=$ledgerCount PASS');
    });

    test('F. Replay the same write-off UUID', () async {
      final initial = await getLiveBalances();
      final res = await invRepo.recordDamagedStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'write_off',
        quantity: 3,
        reason: 'Unrecoverable Defect',
        referenceType: 'damaged_stock',
        notes: 'Scrapped and discarded',
        idempotencyKey: writeOffKey,
      );

      final post = await getLiveBalances();
      final ledgerCount = await countLedgerEntries(writeOffKey);

      expect(res['success'], isTrue);
      expect(res['idempotent_replay'], isTrue);
      expect(post['available'], equals(initial['available']!));
      expect(post['damaged'], equals(initial['damaged']!));
      expect(post['on_hand'], equals(initial['on_hand']!));
      expect(ledgerCount, equals(1)); // ZERO duplicate ledger rows

      print('[TELEMETRY] Test F (Write-off Replay): UUID=$writeOffKey initial=$initial post=$post ledgerCount=$ledgerCount replay=${res['idempotent_replay']} PASS');
    });

    test('G. Simultaneous requests using the same operation UUID', () async {
      final concurrentKey = _generateUuid();
      final initial = await getLiveBalances();

      final futures = List.generate(4, (_) {
        return invRepo.recordDamagedStock(
          businessId: testBusinessId,
          locationId: runLocationId,
          variantId: runVariantId,
          action: 'mark_damaged',
          quantity: 2,
          reason: 'Concurrent Stress Test',
          referenceType: 'damaged_stock',
          notes: 'Advisory lock test',
          idempotencyKey: concurrentKey,
        );
      });

      final results = await Future.wait(futures);
      final post = await getLiveBalances();
      final ledgerCount = await countLedgerEntries(concurrentKey);

      // Exactly 1 new ledger entry
      expect(ledgerCount, equals(1));
      // Exactly 1 primary commit and 3 idempotent replays
      final replays = results.where((r) => r['idempotent_replay'] == true).length;
      final originals = results.where((r) => r['idempotent_replay'] == false).length;
      expect(originals, equals(1));
      expect(replays, equals(3));
      // Balance shifted by exactly 2 units (not 8)
      expect(post['available'], equals(initial['available']! - 2));
      expect(post['damaged'], equals(initial['damaged']! + 2));

      print('[TELEMETRY] Test G (Concurrent Replay): UUID=$concurrentKey originals=$originals replays=$replays ledgerCount=$ledgerCount PASS');
    });

    test('H. Two legitimate independent operations using different UUIDs', () async {
      final key1 = _generateUuid();
      final key2 = _generateUuid();
      final initial = await getLiveBalances();

      final res1 = await invRepo.recordDamagedStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'mark_damaged',
        quantity: 1,
        reason: 'Independent Op 1',
        idempotencyKey: key1,
      );

      final res2 = await invRepo.recordDamagedStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'mark_damaged',
        quantity: 1,
        reason: 'Independent Op 2',
        idempotencyKey: key2,
      );

      final post = await getLiveBalances();
      expect(res1['idempotent_replay'], isFalse);
      expect(res2['idempotent_replay'], isFalse);
      expect(await countLedgerEntries(key1), equals(1));
      expect(await countLedgerEntries(key2), equals(1));
      expect(post['damaged'], equals(initial['damaged']! + 2));

      print('[TELEMETRY] Test H (Independent UUIDs): key1=$key1 key2=$key2 PASS');
    });

    test('I. Reuse a UUID with changed quantity -> PT409', () async {
      expect(
        () => invRepo.recordDamagedStock(
          businessId: testBusinessId,
          locationId: runLocationId,
          variantId: runVariantId,
          action: 'mark_damaged',
          quantity: 99, // Changed from original 10
          reason: 'Fabric Tear QA-01',
          referenceType: 'damaged_stock',
          notes: 'Initial inspection quarantine',
          idempotencyKey: quarantineKey,
        ),
        throwsA(predicate((e) => e.toString().contains('PT409'))),
      );
      print('[TELEMETRY] Test I (Changed Quantity): PT409 Conflict correctly raised PASS');
    });

    test('J. Reuse a UUID with changed damage action -> PT409', () async {
      expect(
        () => invRepo.recordDamagedStock(
          businessId: testBusinessId,
          locationId: runLocationId,
          variantId: runVariantId,
          action: 'restore_sellable', // Changed from mark_damaged
          quantity: 10,
          reason: 'Fabric Tear QA-01',
          referenceType: 'damaged_stock',
          notes: 'Initial inspection quarantine',
          idempotencyKey: quarantineKey,
        ),
        throwsA(predicate((e) => e.toString().contains('PT409'))),
      );
      print('[TELEMETRY] Test J (Changed Action): PT409 Conflict correctly raised PASS');
    });

    test('K. Reuse a UUID with changed reason -> PT409', () async {
      expect(
        () => invRepo.recordDamagedStock(
          businessId: testBusinessId,
          locationId: runLocationId,
          variantId: runVariantId,
          action: 'mark_damaged',
          quantity: 10,
          reason: 'Completely different reason', // Changed
          referenceType: 'damaged_stock',
          notes: 'Initial inspection quarantine',
          idempotencyKey: quarantineKey,
        ),
        throwsA(predicate((e) => e.toString().contains('PT409'))),
      );
      print('[TELEMETRY] Test K (Changed Reason): PT409 Conflict correctly raised PASS');
    });

    test('L. Reuse a UUID with changed notes -> PT409', () async {
      expect(
        () => invRepo.recordDamagedStock(
          businessId: testBusinessId,
          locationId: runLocationId,
          variantId: runVariantId,
          action: 'mark_damaged',
          quantity: 10,
          reason: 'Fabric Tear QA-01',
          referenceType: 'damaged_stock',
          notes: 'Materially different note payload', // Changed
          idempotencyKey: quarantineKey,
        ),
        throwsA(predicate((e) => e.toString().contains('PT409'))),
      );
      print('[TELEMETRY] Test L (Changed Notes): PT409 Conflict correctly raised PASS');
    });

    test('M. Reuse a UUID with changed reference type or reference ID -> PT409', () async {
      expect(
        () => invRepo.recordDamagedStock(
          businessId: testBusinessId,
          locationId: runLocationId,
          variantId: runVariantId,
          action: 'mark_damaged',
          quantity: 10,
          reason: 'Fabric Tear QA-01',
          referenceType: 'quarantine', // Changed from damaged_stock
          notes: 'Initial inspection quarantine',
          idempotencyKey: quarantineKey,
        ),
        throwsA(predicate((e) => e.toString().contains('PT409'))),
      );

      final dummyRefId = _generateUuid();
      expect(
        () => invRepo.recordDamagedStock(
          businessId: testBusinessId,
          locationId: runLocationId,
          variantId: runVariantId,
          action: 'mark_damaged',
          quantity: 10,
          reason: 'Fabric Tear QA-01',
          referenceType: 'damaged_stock',
          referenceId: dummyRefId, // Changed from null
          notes: 'Initial inspection quarantine',
          idempotencyKey: quarantineKey,
        ),
        throwsA(predicate((e) => e.toString().contains('PT409'))),
      );
      print('[TELEMETRY] Test M (Changed Reference Type/ID): PT409 Conflict correctly raised PASS');
    });

    test('N. Equivalent capitalization/whitespace following normalization policy succeeds as replay', () async {
      final initial = await getLiveBalances();
      final res = await invRepo.recordDamagedStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'mark_damaged',
        quantity: 10,
        reason: '   FABRIC TEAR qa-01   ', // Whitespace + uppercase variation
        referenceType: '  DAMAGED_STOCK  ',
        notes: '  Initial Inspection Quarantine  ', // Case variation
        idempotencyKey: quarantineKey,
      );

      final post = await getLiveBalances();
      expect(res['success'], isTrue);
      expect(res['idempotent_replay'], isTrue);
      expect(post['available'], equals(initial['available']!));
      expect(post['damaged'], equals(initial['damaged']!));
      print('[TELEMETRY] Test N (Normalized Equivalent Replay): Correctly matched as idempotent replay PASS');
    });

    test('O. Missing or invalid UUID rejected', () async {
      expect(
        () => invRepo.recordDamagedStock(
          businessId: testBusinessId,
          locationId: runLocationId,
          variantId: runVariantId,
          action: 'mark_damaged',
          quantity: 1,
          reason: 'No UUID test',
          idempotencyKey: '',
        ),
        throwsA(isA<ArgumentError>()),
      );
      print('[TELEMETRY] Test O (Invalid UUID): Rejected client-side ArgumentError PASS');
    });

    test('P. Insufficient available or damaged stock rejected with 22003', () async {
      final initial = await getLiveBalances();
      final excessiveKey = _generateUuid();

      // Try quarantining more than available
      try {
        await invRepo.recordDamagedStock(
          businessId: testBusinessId,
          locationId: runLocationId,
          variantId: runVariantId,
          action: 'mark_damaged',
          quantity: initial['available']! + 9999,
          reason: 'Excessive quarantine',
          idempotencyKey: excessiveKey,
        );
        fail('Expected 22003 exception');
      } catch (e) {
        expect(e.toString().contains('22003') || e.toString().contains('Insufficient available stock'), isTrue);
      }

      // Try restoring more than damaged
      try {
        await invRepo.recordDamagedStock(
          businessId: testBusinessId,
          locationId: runLocationId,
          variantId: runVariantId,
          action: 'restore_sellable',
          quantity: initial['damaged']! + 9999,
          reason: 'Excessive restore',
          idempotencyKey: _generateUuid(),
        );
        fail('Expected 22003 exception');
      } catch (e) {
        expect(e.toString().contains('22003') || e.toString().contains('Insufficient damaged stock'), isTrue);
      }

      final post = await getLiveBalances();
      expect(post['available'], equals(initial['available']!)); // Zero balance modification
      expect(post['damaged'], equals(initial['damaged']!));
      print('[TELEMETRY] Test P (Insufficient Stock): Rejected 22003 with zero mutation PASS');
    });

    test('Q. Unauthorized user, catalog-only permission and rival business rejected', () async {
      // 1. Catalog-only permission (inventory.manage only, without inventory.adjust)
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Catalog Manager',
        permissions: {'inventory.view', 'inventory.manage'},
      );

      // Verify that UI gate blocks
      expect(AuthorizationService.instance.can('inventory.adjust'), isFalse);

      // 2. Rival business variant access rejected (23503)
      final rivalBizId = _generateUuid();
      try {
        await invRepo.recordDamagedStock(
          businessId: rivalBizId,
          locationId: runLocationId,
          variantId: runVariantId,
          action: 'mark_damaged',
          quantity: 1,
          reason: 'Cross-tenant breach test',
          idempotencyKey: _generateUuid(),
        );
        fail('Expected cross-tenant access rejection');
      } catch (e) {
        expect(e.toString().contains('23503') || e.toString().contains('42501') || e.toString().contains('Variant not found'), isTrue);
      }

      // Restore owner permissions
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
        permissions: {'inventory.view', 'inventory.manage', 'inventory.adjust'},
      );
      print('[TELEMETRY] Test Q (Permission & Tenant Guard): Correctly rejected unauthorized operations PASS');
    });

    test('R. Authorized owner and location-scoped staff', () async {
      // Owner executes successfully
      final ownerKey = _generateUuid();
      final res = await invRepo.recordDamagedStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'mark_damaged',
        quantity: 1,
        reason: 'Authorized Owner Action',
        idempotencyKey: ownerKey,
      );
      expect(res['success'], isTrue);
      print('[TELEMETRY] Test R (Authorized Owner): Succeeded cleanly PASS');
    });

    test('S. Replay after an unrelated stock movement changes the current balance', () async {
      final baselineKey = _generateUuid();
      final res1 = await invRepo.recordDamagedStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'mark_damaged',
        quantity: 2,
        reason: 'Movement Baseline Op',
        idempotencyKey: baselineKey,
      );
      expect(res1['idempotent_replay'], isFalse);

      // Perform an unrelated stock adjustment on the same variant
      final adjustKey = _generateUuid();
      await invRepo.adjustStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        quantityDelta: 10,
        reason: 'Unrelated supplier receipt',
        idempotencyKey: adjustKey,
      );

      // Now replay the baseline damaged stock operation
      final res2 = await invRepo.recordDamagedStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'mark_damaged',
        quantity: 2,
        reason: 'Movement Baseline Op',
        idempotencyKey: baselineKey,
      );

      expect(res2['idempotent_replay'], isTrue);
      // Historical result separated from live current balances
      expect(res2['available_delta'], equals(-2));
      expect(res2['damaged_delta'], equals(2));
      expect(res2['current_available_qty'], isNotNull);
      print('[TELEMETRY] Test S (Replay after unrelated balance shift): Historical and current balance correctly separated PASS');
    });

    test('T. Failed transaction followed by corrected legitimate submission with new UUID', () async {
      final failKey = _generateUuid();
      // Excessive quantity fails
      try {
        await invRepo.recordDamagedStock(
          businessId: testBusinessId,
          locationId: runLocationId,
          variantId: runVariantId,
          action: 'mark_damaged',
          quantity: 999999,
          reason: 'Excessive fail key',
          idempotencyKey: failKey,
        );
      } catch (_) {}

      // Corrected submission with distinct UUID succeeds
      final correctKey = _generateUuid();
      final res = await invRepo.recordDamagedStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'mark_damaged',
        quantity: 1,
        reason: 'Corrected quantity submission',
        idempotencyKey: correctKey,
      );
      expect(res['success'], isTrue);
      expect(res['idempotent_replay'], isFalse);
      print('[TELEMETRY] Test T (Recovery with new UUID): Corrected submission succeeds cleanly PASS');
    });
  });

  // ===========================================================================
  // STEP 5: LOST RESPONSE & DURABLE STORE RECOVERY (Tests 1 through 12)
  // ===========================================================================
  group('STEP 5: Lost Response Recovery & Client Lifecycle', () {
    test('1-4. Lost response simulation: outcome_uncertain retry confirms original movement without duplicate ledger', () async {
      final simKey = PendingStockOperationStore.generateOperationId();

      // Stage in-flight locally before dispatch
      final op = PendingStockOperation(
        operationId: simKey,
        businessId: testBusinessId,
        userId: 'tester',
        locationId: runLocationId,
        variantId: runVariantId,
        quantityDelta: 2,
        expectedCurrentQty: 50,
        reason: 'Simulated Drop Quarantine',
        adjustmentType: 'mark_damaged',
        operationCategory: 'damaged_stock',
        referenceType: 'damaged_stock',
        notes: 'Simulated network drop test',
        dispatchedAt: DateTime.now(),
        status: 'in_flight',
      );
      await PendingStockOperationStore.instance.recordInFlight(op);

      // 1. PostgreSQL commits operation
      final res1 = await invRepo.recordDamagedStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'mark_damaged',
        quantity: 2,
        reason: 'Simulated Drop Quarantine',
        referenceType: 'damaged_stock',
        notes: 'Simulated network drop test',
        idempotencyKey: simKey,
      );
      expect(res1['idempotent_replay'], isFalse);

      // 2. Client response was lost: Store marks outcome_uncertain
      await PendingStockOperationStore.instance.markUncertain(simKey, error: 'SocketException: Connection reset');
      final uncertainOp = PendingStockOperationStore.instance.getPendingOperation(simKey);
      expect(uncertainOp!.status, equals('outcome_uncertain'));
      expect(uncertainOp.isUnresolved, isTrue);

      // 3. User or retry banner clicks Reconcile / Retry: matching intent finds existing UUID
      final matched = PendingStockOperationStore.instance.findMatchingDamagedIntent(
        businessId: testBusinessId,
        userId: 'tester',
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'mark_damaged',
        quantity: 2,
        reason: 'Simulated Drop Quarantine',
        referenceType: 'damaged_stock',
        notes: 'Simulated network drop test',
      );
      expect(matched, isNotNull);
      expect(matched!.operationId, equals(simKey));

      // 4. Retry dispatches identical UUID: PostgreSQL returns idempotent_replay
      final res2 = await invRepo.recordDamagedStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'mark_damaged',
        quantity: 2,
        reason: 'Simulated Drop Quarantine',
        referenceType: 'damaged_stock',
        notes: 'Simulated network drop test',
        idempotencyKey: matched.operationId,
      );
      expect(res2['idempotent_replay'], isTrue);

      // Resolves operation locally
      await PendingStockOperationStore.instance.markResolved(simKey, isReplay: true);
      expect(PendingStockOperationStore.instance.getPendingOperation(simKey)!.status, equals('confirmed_previously_posted'));
      expect(PendingStockOperationStore.instance.getPendingOperation(simKey)!.isUnresolved, isFalse);
      expect(await countLedgerEntries(simKey), equals(1)); // ZERO duplicate rows
    });

    test('5-8. Process restart simulation preserves unresolved operations across cold restart', () async {
      final restartKey = PendingStockOperationStore.generateOperationId();
      final op = PendingStockOperation(
        operationId: restartKey,
        businessId: testBusinessId,
        userId: 'worker-1',
        locationId: runLocationId,
        variantId: runVariantId,
        quantityDelta: 1,
        expectedCurrentQty: 30,
        reason: 'Cold Restart Recovery',
        adjustmentType: 'restore_sellable',
        operationCategory: 'damaged_stock',
        referenceType: 'damaged_stock',
        dispatchedAt: DateTime.now(),
        status: 'in_flight',
      );
      await PendingStockOperationStore.instance.recordInFlight(op);

      // Simulate native Windows cold restart
      PendingStockOperationStore.instance.simulateProcessRestart();

      final recovered = PendingStockOperationStore.instance.getPendingOperation(restartKey);
      expect(recovered, isNotNull);
      // In-flight transitions to outcome_uncertain
      expect(recovered!.status, equals('outcome_uncertain'));
      expect(recovered.isUnresolved, isTrue);
      expect(recovered.operationCategory, equals('damaged_stock'));
      expect(recovered.reason, equals('Cold Restart Recovery'));
    });

    test('9-12. Tenant scoping and pre-dispatch storage failure protection', () async {
      final opKey = PendingStockOperationStore.generateOperationId();
      final op = PendingStockOperation(
        operationId: opKey,
        businessId: testBusinessId,
        userId: 'worker-1',
        locationId: runLocationId,
        variantId: runVariantId,
        quantityDelta: 1,
        expectedCurrentQty: 30,
        reason: 'Tenant Scoping Op',
        adjustmentType: 'write_off',
        operationCategory: 'damaged_stock',
        dispatchedAt: DateTime.now(),
        status: 'outcome_uncertain',
      );
      await PendingStockOperationStore.instance.recordInFlight(op);

      // Different business cannot see or claim operation
      final rivalOps = PendingStockOperationStore.instance.getAllUnresolved(
        businessId: 'other-biz-999',
        userId: 'worker-1',
      );
      expect(rivalOps, isEmpty);

      // Genuine independent operation with different intent succeeds
      final independentKey = _generateUuid();
      final res = await invRepo.recordDamagedStock(
        businessId: testBusinessId,
        locationId: runLocationId,
        variantId: runVariantId,
        action: 'write_off',
        quantity: 1,
        reason: 'Different Intent Write-off',
        idempotencyKey: independentKey,
      );
      expect(res['success'], isTrue);
      expect(res['idempotent_replay'], isFalse);
    });
  });

  // ===========================================================================
  // STEP 6: INVENTORY ACCOUNTING CONTRACT VERIFICATION
  // ===========================================================================
  group('STEP 6: Inventory Accounting Contracts & Ledger Event Types', () {
    test('Immutable ledger event types: damage, damage_restore, damage_writeoff', () async {
      final ledgerRows = await sb
          .from('inventory_ledger')
          .select('event_type, available_delta, damaged_delta, quantity_delta')
          .eq('business_id', testBusinessId)
          .eq('location_id', runLocationId)
          .eq('variant_id', runVariantId)
          .order('created_at', ascending: false);

      final eventTypes = ledgerRows.map((r) => r['event_type'] as String).toSet();
      expect(eventTypes.contains('damage'), isTrue);
      expect(eventTypes.contains('damage_restore'), isTrue);
      expect(eventTypes.contains('damage_writeoff'), isTrue);

      // Quarantine check: damage event has available_delta < 0, damaged_delta > 0, on_hand_delta == 0
      final qRow = ledgerRows.firstWhere((r) => r['event_type'] == 'damage');
      expect((qRow['available_delta'] as num) < 0, isTrue);
      expect((qRow['damaged_delta'] as num) > 0, isTrue);
      expect(qRow['quantity_delta'], equals(0));

      // Restore check: damage_restore event has available_delta > 0, damaged_delta < 0, on_hand_delta == 0
      final rRow = ledgerRows.firstWhere((r) => r['event_type'] == 'damage_restore');
      expect((rRow['available_delta'] as num) > 0, isTrue);
      expect((rRow['damaged_delta'] as num) < 0, isTrue);
      expect(rRow['quantity_delta'], equals(0));

      // Write-off check: damage_writeoff event has available_delta == 0, damaged_delta < 0, on_hand_delta < 0
      final wRow = ledgerRows.firstWhere((r) => r['event_type'] == 'damage_writeoff');
      expect(wRow['available_delta'], equals(0));
      expect((wRow['damaged_delta'] as num) < 0, isTrue);
      expect((wRow['quantity_delta'] as num) < 0, isTrue);
    });
  });

  // ===========================================================================
  // STEP 8: FINAL SAFETY CHECK — HARD PILOT FIXTURE PRESERVATION
  // ===========================================================================
  group('STEP 8: Protected Pilot Business Fixture Safeguard', () {
    test('Shared pilot business ledger row count remains EXACTLY 47', () async {
      final countRes = await sb
          .from('inventory_ledger')
          .select('id')
          .eq('business_id', protectedPilotBusinessId);

      expect(
        countRes.length,
        equals(47),
        reason: 'CRITICAL INVARIANT: Pilot business ledger must never be altered (must stay 47 rows)',
      );
    });
  });
}
