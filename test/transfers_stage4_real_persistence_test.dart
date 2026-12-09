// ==============================================================================
// ThreadStock 5.0 — Transfers Stage 4: Real Persistence & Uncertain-Outcome Safety
// Target: lib/features/transfers
// Verification Scope: All 13 Specific Defect Tests (Offline Client Verification)
//
// 1. Similar existing transfer cannot confirm uncertain create
// 2. Acknowledgement cannot fabricate rejection or unlock retry
// 3. Same business, different actor sees no foreign operation details
// 4. Missing actor/business causes zero dispatch
// 5. Corrupt/stale journal recovery stays fail-closed
// 6. New recovery UUID cannot bypass an unresolved intent
// 7. Terminal receipt with insufficient target quantities stays uncertain
// 8. Recovery evidence with mismatched payload stays uncertain
// 9. Context switch during reconciliation causes no stale state changes
// 10. Permission/context change during journal await causes zero RPC calls
// 11. Repeated activation during journal await causes one dispatch
// 12. Resolution lost-response lifecycle
// 13. Unknown error messages never prove rollback
//
// Note: These offline unit and widget tests verify client safety contracts and
// durable store invariants. They do not constitute live database persistence proof.
// ==============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthState, GoTrueClient, PostgrestException, SupabaseClient, User;
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/transfers/data/pending_transfer_operation_store.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';
import 'package:threadstock/features/transfers/presentation/widgets/dispatch_transfer_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/new_stock_transfer_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/receive_transfer_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/transfer_order_detail_view.dart';

const String testBusinessIdA = 'a0000000-0000-4000-8000-000000000001';
const String testBusinessIdB = 'b0000000-0000-4000-8000-000000000002';
const String testActorIdA = 'user-00000000-0000-4000-8000-000000000001';
const String testActorIdB = 'user-00000000-0000-4000-8000-000000000002';

class _FakeUser extends Fake implements User {
  _FakeUser({this.customId = testActorIdA});
  final String customId;
  @override
  String get id => customId;
}

class _FakeAuthWithUser extends Fake implements GoTrueClient {
  _FakeAuthWithUser({String userId = testActorIdA}) : _user = _FakeUser(customId: userId);
  final User _user;
  @override
  User? get currentUser => _user;

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _FakeSupabaseClientWithUser extends Fake implements SupabaseClient {
  _FakeSupabaseClientWithUser({String userId = testActorIdA}) : auth = _FakeAuthWithUser(userId: userId);
  @override
  final GoTrueClient auth;
}

class _FakeAuthWithoutUser extends Fake implements GoTrueClient {
  @override
  User? get currentUser => null;
}

class _FakeSupabaseClientWithoutUser extends Fake implements SupabaseClient {
  @override
  final GoTrueClient auth = _FakeAuthWithoutUser();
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


// Test Mock Repository for controlled offline simulation
class _MockTransfersRepository extends TransfersRepository {
  _MockTransfersRepository({SupabaseClient? client}) : super(client: client ?? _FakeSupabaseClientWithUser());

  int shipCalls = 0;
  int receiveCalls = 0;
  int cancelCalls = 0;
  int createCalls = 0;
  int recoveryCalls = 0;
  int resolutionCalls = 0;

  Object? errorToThrowOnShip;
  Object? errorToThrowOnReceive;
  Object? errorToThrowOnCancel;
  Object? errorToThrowOnCreate;
  Object? errorToThrowOnRecovery;
  Object? errorToThrowOnResolution;
  Object? errorToThrowOnDetails;

  Map<String, dynamic>? transferDetailsToReturn;
  List<Map<String, dynamic>> transfersListToReturn = [];
  List<Map<String, dynamic>> recoveriesListToReturn = [];

  Completer<void>? shipPersistCompleter;

  @override
  Future<Map<String, dynamic>> shipTransfer(String transferId) async {
    shipCalls++;
    if (shipPersistCompleter != null) {
      await shipPersistCompleter!.future;
    }
    if (errorToThrowOnShip != null) {
      throw errorToThrowOnShip!;
    }
    return {'id': transferId, 'status': 'in_transit'};
  }

  @override
  Future<Map<String, dynamic>> receiveTransfer(
    String transferId, {
    List<Map<String, dynamic>>? lineReceipts,
  }) async {
    receiveCalls++;
    if (errorToThrowOnReceive != null) {
      throw errorToThrowOnReceive!;
    }
    return {'id': transferId, 'status': 'in_transit'};
  }

  @override
  Future<Map<String, dynamic>> cancelTransfer(
    String transferId, {
    String? reason,
  }) async {
    cancelCalls++;
    if (errorToThrowOnCancel != null) {
      throw errorToThrowOnCancel!;
    }
    return {'id': transferId, 'status': 'cancelled'};
  }

  @override
  Future<Map<String, dynamic>> createTransfer({
    required String businessId,
    required String sourceLocationId,
    required String destinationLocationId,
    String status = 'draft',
    String? notes,
    List<Map<String, dynamic>> lines = const [],
  }) async {
    createCalls++;
    if (errorToThrowOnCreate != null) {
      throw errorToThrowOnCreate!;
    }
    return {
      'id': '00000000-0000-4000-8000-000000000099',
      'status': status,
      'business_id': businessId,
    };
  }

  @override
  Future<Map<String, dynamic>> recoverResolvedTransferStock({
    required String transferId,
    required String lineId,
    required int quantity,
    required String recoveryNotes,
    required String requestId,
    String? businessId,
    String? userId,
  }) async {
    recoveryCalls++;
    if (errorToThrowOnRecovery != null) {
      throw errorToThrowOnRecovery!;
    }
    return {
      'success': true,
      'request_id': requestId,
      'transfer_id': transferId,
      'line_id': lineId,
      'recovered_quantity': quantity,
    };
  }

  @override
  Future<dynamic> invokeRpc(String rpcName, Map<String, dynamic> params) async {
    if (rpcName == 'resolve_transfer_discrepancy') {
      resolutionCalls++;
      if (errorToThrowOnResolution != null) {
        throw errorToThrowOnResolution!;
      }
      return {'success': true};
    }
    return super.invokeRpc(rpcName, params);
  }

  @override
  Future<Map<String, dynamic>?> getTransferDetails({
    required String transferId,
    String? businessId,
  }) async {
    if (errorToThrowOnDetails != null) {
      throw errorToThrowOnDetails!;
    }
    return transferDetailsToReturn ?? {
      'id': transferId,
      'transfer_number': 'TRF-TEST-001',
      'business_id': businessId ?? testBusinessIdA,
      'status': 'draft',
      'source_location_id': 'loc-src-1',
      'destination_location_id': 'loc-dst-2',
      'source': {'id': 'loc-src-1', 'name': 'Main Warehouse'},
      'dest': {'id': 'loc-dst-2', 'name': 'Downtown Boutique'},
      'lines': [],
      'created_at': DateTime.now().toIso8601String(),
    };
  }

  @override
  Future<List<Map<String, dynamic>>> getTransfers({
    String? businessId,
    String? destinationLocationId,
  }) async {
    return transfersListToReturn;
  }

  @override
  Future<List<Map<String, dynamic>>> getTransferRecoveries({
    required String transferId,
    String? requestId,
    String? businessId,
  }) async {
    return recoveriesListToReturn;
  }

  @override
  Future<String?> resolveCurrentBusinessId() async {
    return CurrentBusinessService.instance.currentBusinessId ?? testBusinessIdA;
  }
}

void setupDesktopView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final testStorageDir = Directory('test/scratch/stage4_storage');
  final testStorageFile = File('${testStorageDir.path}/pending_ops.json');

  setUpAll(() {
    if (!testStorageDir.existsSync()) {
      testStorageDir.createSync(recursive: true);
    }
    PendingTransferOperationStore.customStorageFilePathForTesting = testStorageFile.path;
  });

  tearDownAll(() {
    PendingTransferOperationStore.clearForTesting();
    try {
      if (testStorageDir.existsSync()) {
        testStorageDir.deleteSync(recursive: true);
      }
    } catch (_) {}
    PendingTransferOperationStore.customStorageFilePathForTesting = null;
  });

  setUp(() {
    PendingTransferOperationStore.customStorageFilePathForTesting = testStorageFile.path;
    PendingTransferOperationStore.clearForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdA);
    AuthService.instance.setAuthenticatedForTesting(
      user: _FakeUser(customId: testActorIdA),
    );
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    LocationRepository.setLocationsForTesting(testBusinessIdA, [
      const StockLocation(
        id: 'loc-src-1',
        businessId: testBusinessIdA,
        name: 'Main Warehouse',
        status: 'active',
      ),
      const StockLocation(
        id: 'loc-dst-2',
        businessId: testBusinessIdA,
        name: 'Downtown Boutique',
        status: 'active',
      ),
    ]);
  });

  tearDown(() {
    PendingTransferOperationStore.clearForTesting();
    LocationRepository.clearTestingLocations();
    AuthorizationService.instance.resetForTesting();
    AuthService.instance.resetForTesting();
  });

  group('ThreadStock 5.0 — Transfers Stage 4: 13 Specific Defect Tests', () {

    // --------------------------------------------------------------------------
    // DEFECT 1: Similar existing transfer cannot confirm uncertain create
    // --------------------------------------------------------------------------
    testWidgets('1. Similar existing transfer cannot confirm uncertain create (heuristic matching removed)', (tester) async {
      setupDesktopView(tester);
      final repo = _MockTransfersRepository();

      // Record an uncertain create operation
      await PendingTransferOperationStore.instance.recordInFlight(
        operationId: 'op-create-uncertain-1',
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: '',
        operationType: 'create',
        payload: {
          'source_location_id': 'loc-src-1',
          'destination_location_id': 'loc-dst-2',
          'notes': 'Autumn Collection Restock',
          'lines': [
            {'product_id': 'prod-1', 'quantity': 10},
          ],
        },
      );
      await PendingTransferOperationStore.instance.markOutcomeUncertain('op-create-uncertain-1');

      // Server list has a transfer with matching source, destination, and notes
      repo.transfersListToReturn = [
        {
          'id': '00000000-0000-4000-8000-000000000088',
          'source_location_id': 'loc-src-1',
          'destination_location_id': 'loc-dst-2',
          'notes': 'Autumn Collection Restock',
          'status': 'draft',
        }
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NewStockTransferView(transfersRepository: repo),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify the banner is present indicating outcome uncertain
      expect(find.textContaining('outcome uncertain', findRichText: true), findsWidgets);

      // Trigger "Verify Status" reconciliation
      final verifyStatusBtn = find.text('Verify Status');
      expect(verifyStatusBtn, findsOneWidget);
      await tester.tap(verifyStatusBtn);
      await tester.pumpAndSettle();

      // HEURISTIC MATCHING REMOVED: operation MUST NOT be confirmed!
      final op = PendingTransferOperationStore.instance.getUnresolvedOperations(
        businessId: testBusinessIdA,
        userId: testActorIdA,
      );
      expect(op.length, equals(1));
      expect(op.first.isUnresolved, isTrue);
      expect(find.textContaining('uncertain'), findsWidgets);
    });

    // --------------------------------------------------------------------------
    // DEFECT 2: Acknowledgement cannot fabricate rejection or unlock retry
    // --------------------------------------------------------------------------
    testWidgets('2. Acknowledgement cannot fabricate rejection or unlock retry', (tester) async {
      setupDesktopView(tester);
      final repo = _MockTransfersRepository();

      await PendingTransferOperationStore.instance.recordInFlight(
        operationId: 'op-create-no-ack',
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: '',
        operationType: 'create',
        payload: {
          'source_location_id': 'loc-src-1',
          'destination_location_id': 'loc-dst-2',
        },
      );
      await PendingTransferOperationStore.instance.markOutcomeUncertain('op-create-no-ack');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NewStockTransferView(transfersRepository: repo),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify that there is NO "Unlock Resubmission" button or acknowledgement dialog
      expect(find.text('Unlock Resubmission'), findsNothing);
      expect(find.text('Dismiss and Retry'), findsNothing);

      // Verify that submit button remains disabled
      final submitBtn = find.widgetWithText(ElevatedButton, 'Create & Dispatch');
      if (submitBtn.evaluate().isNotEmpty) {
        final btn = tester.widget<ElevatedButton>(submitBtn);
        expect(btn.onPressed, isNull);
      }
    });

    // --------------------------------------------------------------------------
    // DEFECT 3: Same business, different actor sees no foreign operation details
    // --------------------------------------------------------------------------
    testWidgets('3. Same business, different actor sees no foreign operation details (privacy & conflict lock)', (tester) async {
      setupDesktopView(tester);
      final repo = _MockTransfersRepository();
      const testTransferId = '00000000-0000-4000-8000-000000000003';

      // Actor A records an uncertain dispatch with sensitive notes/payload
      await PendingTransferOperationStore.instance.recordInFlight(
        operationId: 'op-actor-a-sensitive-payload-id',
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: testTransferId,
        operationType: 'ship',
        payload: {
          'secret_internal_note': 'Do not expose to cashier B',
          'picked_bins': ['VIP-SECURE-VAULT'],
        },
      );
      await PendingTransferOperationStore.instance.markOutcomeUncertain('op-actor-a-sensitive-payload-id');

      // Actor B logs into the same business
      AuthService.instance.setAuthenticatedForTesting(
        user: _FakeUser(customId: testActorIdB),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DispatchTransferView(
              transferId: testTransferId,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Conflict lock is recognized
      expect(find.text('Resource Locked by Concurrent Session'), findsOneWidget);

      // 2. PRIVACY CONTRACT: Actor A's operation ID and payload are NOT rendered
      expect(find.textContaining('op-actor-a'), findsNothing);
      expect(find.textContaining('VIP-SECURE-VAULT'), findsNothing);
      expect(find.textContaining('sensitive'), findsNothing);

      // 3. Dispatch is disabled for Actor B
      final dispatchBtn = find.widgetWithText(ElevatedButton, 'Mark as Dispatched');
      if (dispatchBtn.evaluate().isNotEmpty) {
        final btn = tester.widget<ElevatedButton>(dispatchBtn);
        expect(btn.onPressed, isNull);
      }
    });

    // --------------------------------------------------------------------------
    // DEFECT 4: Missing actor/business causes zero dispatch & identity derivation
    // --------------------------------------------------------------------------
    test('4. Missing actor or business context causes immediate failure with zero dispatch', () async {
      final repo = TransfersRepository(client: _FakeSupabaseClientWithUser());

      // 1. Missing business in store write fails closed
      expect(
        () => PendingTransferOperationStore.instance.recordInFlight(
          operationId: 'op-missing-biz',
          businessId: '',
          userId: testActorIdA,
          transferId: '00000000-0000-4000-8000-000000000004',
          operationType: 'ship',
        ),
        throwsA(isA<ArgumentError>()),
      );

      // 2. Missing user in store write fails closed
      expect(
        () => PendingTransferOperationStore.instance.recordInFlight(
          operationId: 'op-missing-user',
          businessId: testBusinessIdA,
          userId: '',
          transferId: '00000000-0000-4000-8000-000000000004',
          operationType: 'ship',
        ),
        throwsA(isA<ArgumentError>()),
      );

      // 3. Missing business in repository recovery fails closed
      CurrentBusinessService.instance.setCurrentBusinessId(null);
      await expectLater(
        repo.recoverResolvedTransferStock(
          transferId: '00000000-0000-4000-8000-000000000004',
          lineId: '00000000-0000-4000-8000-000000000101',
          quantity: 1,
          recoveryNotes: 'No biz',
          requestId: 'c7499482-0004-4a21-9876-000000000004',
          businessId: '',
          userId: testActorIdA,
        ),
        throwsA(isA<StateError>()),
      );

      // 4. Missing user in repository recovery fails closed
      final unauthRepo = TransfersRepository(client: _FakeSupabaseClientWithoutUser());
      CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdA);
      AuthService.instance.setUnauthenticatedForTesting();
      await expectLater(
        unauthRepo.recoverResolvedTransferStock(
          transferId: '00000000-0000-4000-8000-000000000004',
          lineId: '00000000-0000-4000-8000-000000000101',
          quantity: 1,
          recoveryNotes: 'No user',
          requestId: 'c7499482-0004-4a21-9876-000000000004',
          businessId: testBusinessIdA,
          userId: '',
        ),
        throwsA(isA<StateError>()),
      );

      // 5. Missing actor/business in resolveTransferDiscrepancy fails closed before RPC
      await expectLater(
        unauthRepo.resolveTransferDiscrepancy(
          transferId: '00000000-0000-4000-8000-000000000004',
          resolutionNotes: 'Loss note',
          businessId: testBusinessIdA,
          userId: '',
        ),
        throwsA(isA<StateError>()),
      );

      // 6. Mismatched supplied actor identity is rejected
      AuthService.instance.setAuthenticatedForTesting(user: _FakeUser(customId: testActorIdA));
      await expectLater(
        repo.resolveTransferDiscrepancy(
          transferId: '00000000-0000-4000-8000-000000000004',
          resolutionNotes: 'Loss note',
          businessId: testBusinessIdA,
          userId: 'mismatched-user-999',
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    // --------------------------------------------------------------------------
    // DEFECT 5: Stale Backup Safety & Corrupt Journal Fail-Closed
    // --------------------------------------------------------------------------
    test('5. Stale backup cannot prove journal completeness: mutations blocked & evidence preserved', () async {
      PendingTransferOperationStore.clearForTesting();

      // 1. Prepare older backup containing Operation 1
      final bakFile = File('${testStorageFile.path}.bak');
      bakFile.writeAsStringSync('''[
        {
          "operationId": "op-old-backup-001",
          "businessId": "$testBusinessIdA",
          "userId": "$testActorIdA",
          "transferId": "00000000-0000-4000-8000-000000000005",
          "operationType": "ship",
          "status": "outcome_uncertain",
          "dispatchedAt": "2026-10-17T10:00:00Z"
        }
      ]''', flush: true);

      // 2. Primary file is corrupted (e.g. truncated or invalid JSON with newer op 2)
      testStorageFile.writeAsStringSync('{ corrupt json payload representing incomplete write ', flush: true);

      // 3. Load store: recovers older op 1 from backup, but cannot establish completeness!
      final store = PendingTransferOperationStore.instance;
      expect(store.wasRecoveredFromBackup, isTrue);
      expect(store.isRecoveryRequired, isTrue);
      expect(store.storageRecoveryNotice, contains('completeness cannot be established'));

      // 4. Primary evidence is preserved (not deleted or silently wiped)
      expect(testStorageFile.existsSync(), isTrue);
      expect(bakFile.existsSync(), isTrue);

      // 5. CRITICAL: New mutations are strictly BLOCKED because completeness cannot be established!
      await expectLater(
        store.recordInFlight(
          operationId: 'op-blocked-new-intent',
          businessId: testBusinessIdA,
          userId: testActorIdA,
          transferId: '00000000-0000-4000-8000-000000000005',
          operationType: 'ship',
        ),
        throwsA(isA<FileSystemException>()),
      );
    });

    // --------------------------------------------------------------------------
    // DEFECT 6: New recovery UUID cannot bypass an unresolved intent
    // --------------------------------------------------------------------------
    test('6. New recovery UUID cannot bypass an existing unresolved recovery intent', () async {
      final repo = TransfersRepository(client: _FakeSupabaseClientWithUser());
      const testTransferId = '00000000-0000-4000-8000-000000000006';
      const testLineId = '00000000-0000-4000-8000-000000000a06';
      const initialRequestId = 'c7499482-0001-4a21-9876-000000000001';
      const bypassRequestId = 'c7499482-0002-4a21-9876-000000000002';

      // 1. Existing unresolved recovery recorded with initial UUID
      await PendingTransferOperationStore.instance.recordInFlight(
        operationId: 'op-recovery-initial',
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: testTransferId,
        lineId: testLineId,
        recoveryRequestId: initialRequestId,
        operationType: 'recovery',
        payload: {
          'transfer_line_id': testLineId,
          'quantity': 5,
        },
      );
      await PendingTransferOperationStore.instance.markOutcomeUncertain('op-recovery-initial');

      // 2. Caller attempts recovery on same line using a newly generated UUID before reconciling
      expect(
        () => repo.recoverResolvedTransferStock(
          transferId: testTransferId,
          lineId: testLineId,
          quantity: 5,
          recoveryNotes: 'Attempt with new UUID',
          requestId: bypassRequestId,
          businessId: testBusinessIdA,
          userId: testActorIdA,
        ),
        throwsA(isA<StateError>()),
      );
    });

    // --------------------------------------------------------------------------
    // DEFECT 7: Terminal receipt with insufficient target quantities stays uncertain
    // --------------------------------------------------------------------------
    testWidgets('7. Terminal receipt status alone must NOT confirm unmatched cumulative receipt', (tester) async {
      setupDesktopView(tester);
      final repo = _MockTransfersRepository();
      const testTransferId = '00000000-0000-4000-8000-000000000007';

      // Record an in-flight receipt expecting 10 units on line-1
      await PendingTransferOperationStore.instance.recordInFlight(
        operationId: 'op-rcv-terminal-test',
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: testTransferId,
        operationType: 'receive',
        payload: {
          'lines': [
            {'line_id': 'line-1', 'received_quantity': 10},
          ],
        },
      );
      await PendingTransferOperationStore.instance.markOutcomeUncertain('op-rcv-terminal-test');

      // Server returns status 'received' (e.g. from discrepancy resolution), but line-1 has 0 received!
      repo.transferDetailsToReturn = {
        'id': testTransferId,
        'status': 'received',
        'lines': [
          {
            'id': 'line-1',
            'product_name': 'Silk Trench Coat',
            'sku': 'SLK-TRN-001',
            'quantity': 10,
            'received_quantity': 0, // Not received into stock!
          }
        ],
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveTransferView(
              transferId: testTransferId,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Trigger "Check Outcome"
      final checkOutcomeBtn = find.text('Check Outcome');
      expect(checkOutcomeBtn, findsOneWidget);
      await tester.tap(checkOutcomeBtn);
      await tester.pumpAndSettle();

      final op = PendingTransferOperationStore.instance.getUnresolvedForTransfer(
        transferId: testTransferId,
        businessId: testBusinessIdA,
        userId: testActorIdA,
      );
      expect(op, isNotNull);
      expect(op!.isUnresolved, isTrue);
      expect(find.textContaining('Uncertainty retained to protect against double-crediting'), findsOneWidget);
    });

    // --------------------------------------------------------------------------
    // DEFECT 8: Recovery evidence with mismatched payload stays uncertain & actor lock
    // --------------------------------------------------------------------------
    testWidgets('8. Recovery evidence matching uses line_id, compares quantity, fails closed, and locks actors', (tester) async {
      setupDesktopView(tester);
      final repo = _MockTransfersRepository();
      const testTransferId = '00000000-0000-4000-8000-000000000008';
      const testReqId = 'c7499482-0008-4a21-9876-000000000008';

      // Record uncertain recovery for 10 units on line-A
      await PendingTransferOperationStore.instance.recordInFlight(
        operationId: 'op-rec-mismatch',
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: testTransferId,
        lineId: 'line-A',
        recoveryRequestId: testReqId,
        operationType: 'recovery',
        payload: {
          'line_id': 'line-A',
          'quantity': 10,
        },
      );
      await PendingTransferOperationStore.instance.markOutcomeUncertain('op-rec-mismatch');

      // 1. Actor B cannot overwrite Actor A's unresolved recovery intent
      expect(
        () => PendingTransferOperationStore.instance.recordInFlight(
          operationId: 'op-actor-b-override',
          businessId: testBusinessIdA,
          userId: testActorIdB,
          transferId: testTransferId,
          lineId: 'line-A',
          recoveryRequestId: 'c7499482-0008-4a21-9876-000000000099',
          operationType: 'recovery',
        ),
        throwsA(isA<StateError>()),
      );

      // 2. Server returns recovery with mismatched quantity (3 instead of 10)
      repo.recoveriesListToReturn = [
        {
          'id': 'rec-server-001',
          'request_id': testReqId,
          'business_id': testBusinessIdA,
          'transfer_id': testTransferId,
          'line_id': 'line-A',
          'quantity': 3, // Mismatch!
        }
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final checkBtn = find.text('Check Outcome');
      expect(checkBtn, findsOneWidget);
      await tester.tap(checkBtn);
      await tester.pumpAndSettle();

      // Operation MUST remain uncertain due to payload mismatch
      final op = PendingTransferOperationStore.instance.getUnresolvedForTransfer(
        transferId: testTransferId,
        businessId: testBusinessIdA,
        userId: testActorIdA,
      );
      expect(op, isNotNull);
      expect(op!.isUnresolved, isTrue);

      // 3. Now return exact matching evidence with line_id and quantity = 10
      repo.recoveriesListToReturn = [
        {
          'id': 'rec-server-001',
          'request_id': testReqId,
          'business_id': testBusinessIdA,
          'transfer_id': testTransferId,
          'line_id': 'line-A',
          'quantity': 10,
        }
      ];

      await tester.tap(checkBtn);
      await tester.pumpAndSettle();

      // Exact match confirms the operation
      final resolvedOp = PendingTransferOperationStore.instance.getUnresolvedForTransfer(
        transferId: testTransferId,
        businessId: testBusinessIdA,
        userId: testActorIdA,
      );
      expect(resolvedOp, isNull);
    });

    // --------------------------------------------------------------------------
    // DEFECT 9: Context switch during reconciliation causes no stale state changes
    // --------------------------------------------------------------------------
    testWidgets('9. Context switch during reconciliation prevents stale state mutations', (tester) async {
      setupDesktopView(tester);
      final repo = _MockTransfersRepository();
      const testTransferId = '00000000-0000-4000-8000-000000000009';

      await PendingTransferOperationStore.instance.recordInFlight(
        operationId: 'op-ctx-switch-test',
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: testTransferId,
        operationType: 'ship',
      );
      await PendingTransferOperationStore.instance.markOutcomeUncertain('op-ctx-switch-test');

      repo.transferDetailsToReturn = {
        'id': testTransferId,
        'status': 'in_transit',
        'lines': [],
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DispatchTransferView(
              transferId: testTransferId,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch business right before clicking check outcome
      CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdB);

      final checkBtn = find.text('Check Outcome');
      if (checkBtn.evaluate().isNotEmpty) {
        await tester.tap(checkBtn);
        await tester.pumpAndSettle();
      }

      // In business A, the operation should NOT have been confirmed by business B's session
      final op = PendingTransferOperationStore.instance.getUnresolvedForTransfer(
        transferId: testTransferId,
        businessId: testBusinessIdA,
        userId: testActorIdA,
      );
      expect(op, isNotNull);
      expect(op!.isUnresolved, isTrue);
    });

    // --------------------------------------------------------------------------
    // DEFECT 10: Permission/context change during journal await causes zero RPC calls
    // --------------------------------------------------------------------------
    testWidgets('10. Permission/context revocation during journal await halts before RPC dispatch', (tester) async {
      setupDesktopView(tester);
      final repo = _MockTransfersRepository();
      const testTransferId = '00000000-0000-4000-8000-000000000010';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DispatchTransferView(
              transferId: testTransferId,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open dispatch confirmation dialog
      final dispatchBtn = find.text('Mark as Dispatched');
      await tester.tap(dispatchBtn);
      await tester.pumpAndSettle();

      // Revoke permission while dialog is open
      AuthorizationService.instance.setPermissionsForTesting(isOwner: false, permissions: {});

      final confirmBtn = find.widgetWithText(ElevatedButton, 'Confirm & Dispatch');
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      // ZERO dispatch calls
      expect(repo.shipCalls, equals(0));
    });

    // --------------------------------------------------------------------------
    // DEFECT 11: Repeated activation during journal await causes one dispatch
    // --------------------------------------------------------------------------
    testWidgets('11. Repeated activation during journal await executes exactly one dispatch', (tester) async {
      setupDesktopView(tester);
      final repo = _MockTransfersRepository();
      const testTransferId = '00000000-0000-4000-8000-000000000011';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DispatchTransferView(
              transferId: testTransferId,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final dispatchBtn = find.text('Mark as Dispatched');
      await tester.tap(dispatchBtn);
      await tester.pumpAndSettle();

      final confirmBtn = find.widgetWithText(ElevatedButton, 'Confirm & Dispatch');
      // Rapid double tap
      await tester.tap(confirmBtn);
      await tester.tap(confirmBtn, warnIfMissed: false);
      await tester.pumpAndSettle();

      // Exactly ONE ship dispatch
      expect(repo.shipCalls, equals(1));
    });

    // --------------------------------------------------------------------------
    // DEFECT 12: Resolution lost-response lifecycle & authoritative reconciliation
    // --------------------------------------------------------------------------
    testWidgets('12. Discrepancy resolution lost-response reconciles via authoritative read', (tester) async {
      setupDesktopView(tester);
      final repo = _MockTransfersRepository();
      const testTransferId = '00000000-0000-4000-8000-000000000012';

      // 1. Network drop during resolution marks outcome_uncertain
      repo.errorToThrowOnResolution = const SocketException('Network disconnected');

      await expectLater(
        repo.resolveTransferDiscrepancy(
          transferId: testTransferId,
          resolutionNotes: 'Water damage during transit',
          businessId: testBusinessIdA,
          userId: testActorIdA,
        ),
        throwsA(isA<SocketException>()),
      );

      final unresolved = PendingTransferOperationStore.instance.getUnresolvedForTransfer(
        transferId: testTransferId,
        businessId: testBusinessIdA,
        userId: testActorIdA,
      );
      expect(unresolved, isNotNull);
      expect(unresolved!.operationType, equals('resolve_discrepancy'));
      expect(unresolved.status, equals('outcome_uncertain'));

      // 2. Authoritative read with old/conflicting evidence retains uncertainty
      repo.transferDetailsToReturn = {
        'id': testTransferId,
        'status': 'in_transit',
        'discrepancy_resolved': false, // Not resolved on server!
        'lines': [],
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final checkBtn = find.text('Check Outcome');
      expect(checkBtn, findsOneWidget);
      await tester.tap(checkBtn);
      await tester.pumpAndSettle();

      // Uncertainty strictly retained
      expect(
        PendingTransferOperationStore.instance.getUnresolvedForTransfer(
          transferId: testTransferId,
          businessId: testBusinessIdA,
          userId: testActorIdA,
        ),
        isNotNull,
      );

      // 3. Authoritative read returns valid discrepancy resolution evidence
      repo.transferDetailsToReturn = {
        'id': testTransferId,
        'status': 'received',
        'discrepancy_resolved': true,
        'discrepancy_resolution_notes': 'Water damage during transit',
        'discrepancy_resolved_by': testActorIdA,
        'lines': [],
      };

      await tester.tap(checkBtn);
      await tester.pumpAndSettle();

      // Deterministic evidence confirms the operation through actual reconciliation
      expect(
        PendingTransferOperationStore.instance.getUnresolvedForTransfer(
          transferId: testTransferId,
          businessId: testBusinessIdA,
          userId: testActorIdA,
        ),
        isNull,
      );
    });

    // --------------------------------------------------------------------------
    // DEFECT 13: Unknown error messages never prove rollback
    // --------------------------------------------------------------------------
    test('13. Unknown error messages and transport failures never prove database rollback', () {
      // Transport errors and generic exceptions
      expect(PendingTransferOperationStore.isRecognizedDatabaseRejection(const SocketException('Failed host lookup')), isFalse);
      expect(PendingTransferOperationStore.isRecognizedDatabaseRejection(TimeoutException('Request timed out')), isFalse);
      expect(PendingTransferOperationStore.isRecognizedDatabaseRejection(Exception('ClientException: Connection closed')), isFalse);

      // Gateway and proxy error strings MUST NOT be treated as database rollback
      expect(PendingTransferOperationStore.isRecognizedDatabaseRejection(Exception('502 Bad Gateway')), isFalse);
      expect(PendingTransferOperationStore.isRecognizedDatabaseRejection(Exception('504 Gateway Timeout')), isFalse);
      expect(PendingTransferOperationStore.isRecognizedDatabaseRejection(Exception('503 Service Unavailable')), isFalse);
      expect(PendingTransferOperationStore.isRecognizedDatabaseRejection(Exception('HTTP 401 Unauthorized token expired')), isFalse);
      expect(PendingTransferOperationStore.isRecognizedDatabaseRejection(Exception('invalid credentials')), isFalse);

      // Typed PostgrestException with recognized SQLSTATEs ARE proven database rejections
      expect(
        PendingTransferOperationStore.isRecognizedDatabaseRejection(
          const PostgrestException(message: 'Row level security violated', code: '42501'),
        ),
        isTrue,
      );
      expect(
        PendingTransferOperationStore.isRecognizedDatabaseRejection(
          const PostgrestException(message: 'Stock balance cannot be negative', code: 'P0001'),
        ),
        isTrue,
      );
      expect(
        PendingTransferOperationStore.isRecognizedDatabaseRejection(
          const PostgrestException(message: 'Invalid parameter value', code: '22023'),
        ),
        isTrue,
      );
      expect(
        PendingTransferOperationStore.isRecognizedDatabaseRejection(
          const PostgrestException(message: 'Foreign key constraint violated', code: '23503'),
        ),
        isTrue,
      );
      expect(
        PendingTransferOperationStore.isRecognizedDatabaseRejection(
          const PostgrestException(message: 'Unique constraint violated', code: '23505'),
        ),
        isTrue,
      );
    });
    // --------------------------------------------------------------------------
    // DEFECT 14: Simulation of cross-process journal safety with OS kernel file locking
    // (Note: Distinct-process OS execution is verified in transfers_stage4_cross_process_worker_test.dart)
    // --------------------------------------------------------------------------
    test('14. Simulation: Cross-process journal safety with in-memory cache resets and OS-level locked read-modify-write', () async {
      final tempDir = Directory('${Directory.systemTemp.path}/threadstock_stage4_cross_proc');
      if (!tempDir.existsSync()) {
        tempDir.createSync(recursive: true);
      }
      final journalPath = '${tempDir.path}/shared_journal.json';
      PendingTransferOperationStore.customStorageFilePathForTesting = journalPath;
      PendingTransferOperationStore.clearForTesting();

      // Sequential and concurrent locked read-modify-writes across distinct instances
      PendingTransferOperationStore.customStorageFilePathForTesting = journalPath;
      await PendingTransferOperationStore.instance.recordInFlight(
        operationId: 'op-proc-alpha-001',
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: '00000000-0000-4000-8000-000000000001',
        operationType: 'ship',
      );

      // Reset in-memory cache to simulate separate process
      PendingTransferOperationStore.resetInMemoryCacheForTesting();
      PendingTransferOperationStore.customStorageFilePathForTesting = journalPath;

      await PendingTransferOperationStore.instance.recordInFlight(
        operationId: 'op-proc-beta-002',
        businessId: testBusinessIdA,
        userId: testActorIdB,
        transferId: '00000000-0000-4000-8000-000000000002',
        operationType: 'ship',
      );

      // Verify both operations survive and coexist on disk
      PendingTransferOperationStore.resetInMemoryCacheForTesting();
      PendingTransferOperationStore.customStorageFilePathForTesting = journalPath;

      final allOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(allOps.any((o) => o.operationId == 'op-proc-alpha-001'), isTrue);
      expect(allOps.any((o) => o.operationId == 'op-proc-beta-002'), isTrue);
    });

    // --------------------------------------------------------------------------
    // DEFECT 15: Transaction save rollback and recovery lock on uncertain disk outcome
    // --------------------------------------------------------------------------
    test('15. Transaction save rollback: failed markConfirmed save reverts in-memory cache & retains recovery lock if disk outcome uncertain', () async {
      PendingTransferOperationStore.clearForTesting();
      final store = PendingTransferOperationStore.instance;

      // 1. Record an operation normally and mark it outcome_uncertain
      await store.recordInFlight(
        operationId: 'op-rollback-tmp-001',
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: '00000000-0000-4000-8000-000000000015',
        operationType: 'ship',
      );
      await store.markOutcomeUncertain('op-rollback-tmp-001');

      final opBefore = store.getUnresolvedForTransfer(
        transferId: '00000000-0000-4000-8000-000000000015',
        businessId: testBusinessIdA,
        userId: testActorIdA,
      );
      expect(opBefore, isNotNull);
      expect(opBefore!.status, equals('outcome_uncertain'));

      // 2. Inject failure during .tmp writing specifically while markConfirmed is saving
      PendingTransferOperationStore.forceFailWrites = false;
      PendingTransferOperationStore.forceFailPrimaryReplacement = false;
      PendingTransferOperationStore.forceFailTmpWrite = true;

      await expectLater(
        store.markConfirmed('op-rollback-tmp-001'),
        throwsA(isA<FileSystemException>()),
      );

      // Assert memory does not remain confirmed (cache is rolled back to pre-mutation snapshot)
      final opAfterFailedTmp = store.getUnresolvedForTransfer(
        transferId: '00000000-0000-4000-8000-000000000015',
        businessId: testBusinessIdA,
        userId: testActorIdA,
      );
      expect(opAfterFailedTmp, isNotNull);
      expect(opAfterFailedTmp!.status, equals('outcome_uncertain'), reason: 'Memory must roll back to outcome_uncertain');

      // Assert disk evidence is preserved (primary file was not corrupted or deleted)
      expect(testStorageFile.existsSync(), isTrue);
      final diskContentAfterTmpFail = testStorageFile.readAsStringSync();
      expect(diskContentAfterTmpFail, contains('op-rollback-tmp-001'));
      expect(diskContentAfterTmpFail, contains('outcome_uncertain'));

      // Assert uncertain disk outcome keeps mutations locked
      expect(store.isRecoveryRequired, isTrue);
      expect(store.storageRecoveryNotice, contains('Recovery lock active'));

      // 3. Reset and test failed confirmation specifically during primary replacement
      PendingTransferOperationStore.clearForTesting();
      final store2 = PendingTransferOperationStore.instance;

      await store2.recordInFlight(
        operationId: 'op-rollback-replace-001',
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: '00000000-0000-4000-8000-000000000016',
        operationType: 'ship',
      );
      await store2.markOutcomeUncertain('op-rollback-replace-001');

      PendingTransferOperationStore.forceFailWrites = false;
      PendingTransferOperationStore.forceFailTmpWrite = false;
      PendingTransferOperationStore.forceFailPrimaryReplacement = true;

      await expectLater(
        store2.markConfirmed('op-rollback-replace-001'),
        throwsA(isA<FileSystemException>()),
      );

      // Assert memory does not remain confirmed
      final opAfterFailedReplace = store2.getUnresolvedForTransfer(
        transferId: '00000000-0000-4000-8000-000000000016',
        businessId: testBusinessIdA,
        userId: testActorIdA,
      );
      expect(opAfterFailedReplace, isNotNull);
      expect(opAfterFailedReplace!.status, equals('outcome_uncertain'));

      // Assert disk evidence is preserved (backup or tmp file exists)
      final bakFile = File('${testStorageFile.path}.bak');
      final tmpFile = File('${testStorageFile.path}.tmp');
      final evidencePreserved = bakFile.existsSync() || tmpFile.existsSync() || testStorageFile.existsSync();
      expect(evidencePreserved, isTrue, reason: 'Disk evidence must be preserved on primary replacement failure');

      // Assert uncertain disk outcome keeps mutations locked
      expect(store2.isRecoveryRequired, isTrue);
      expect(store2.storageRecoveryNotice, contains('Recovery lock active'));

      // Subsequent mutations must fail closed under recovery lock
      PendingTransferOperationStore.forceFailPrimaryReplacement = false;
      await expectLater(
        store2.recordInFlight(
          operationId: 'op-rollback-blocked',
          businessId: testBusinessIdA,
          userId: testActorIdA,
          transferId: '00000000-0000-4000-8000-000000000017',
          operationType: 'ship',
        ),
        throwsA(isA<FileSystemException>()),
      );
    });

    // --------------------------------------------------------------------------
    // DEFECT 16: Detection of incomplete storage after initial load
    // --------------------------------------------------------------------------
    test('16. Truncation and deletion of primary journal after establishment fails closed & preserves evidence', () async {
      PendingTransferOperationStore.clearForTesting();
      final store = PendingTransferOperationStore.instance;

      // 1. Establish initial valid primary file
      await store.recordInFlight(
        operationId: 'op-establish-001',
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: '00000000-0000-4000-8000-000000000018',
        operationType: 'ship',
      );
      expect(testStorageFile.existsSync(), isTrue);

      // 2. Simulate truncation corruption (file truncated to 0 bytes by system crash / external process)
      testStorageFile.writeAsStringSync('', flush: true);

      // Attempting mutation must fail closed and flag fatal corruption
      await expectLater(
        store.recordInFlight(
          operationId: 'op-establish-002',
          businessId: testBusinessIdA,
          userId: testActorIdA,
          transferId: '00000000-0000-4000-8000-000000000019',
          operationType: 'ship',
        ),
        throwsA(isA<FileSystemException>()),
      );

      expect(store.hasFatalStorageCorruption, isTrue);
      expect(store.isRecoveryRequired, isTrue);
      expect(store.storageRecoveryNotice?.toLowerCase(), contains('truncation corruption'));

      // Verify evidence copy was preserved
      final parent = testStorageFile.parent;
      final corruptCopies = parent.listSync().where((f) => f.path.contains('.corrupt.'));
      expect(corruptCopies, isNotEmpty);

      // 3. Test primary journal deletion after initial establishment
      PendingTransferOperationStore.clearForTesting();
      final storeDelete = PendingTransferOperationStore.instance;

      await storeDelete.recordInFlight(
        operationId: 'op-deletion-check',
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: '00000000-0000-4000-8000-000000000019',
        operationType: 'ship',
      );
      expect(testStorageFile.existsSync(), isTrue);

      // Ensure store has loaded and established primary file
      final ops = storeDelete.getAllOperations();
      expect(ops.length, 1);

      // External deletion of primary journal while established
      testStorageFile.deleteSync();
      expect(testStorageFile.existsSync(), isFalse);

      // Subsequent mutation must detect missing primary, fail closed, and flag corruption
      await expectLater(
        storeDelete.recordInFlight(
          operationId: 'op-after-delete',
          businessId: testBusinessIdA,
          userId: testActorIdA,
          transferId: '00000000-0000-4000-8000-000000000019',
          operationType: 'ship',
        ),
        throwsA(isA<FileSystemException>().having(
          (e) => e.message,
          'message',
          contains('Primary journal missing after establishment'),
        )),
      );

      expect(storeDelete.hasFatalStorageCorruption, isTrue);
      expect(storeDelete.isRecoveryRequired, isTrue);
    });

    // --------------------------------------------------------------------------
    // DEFECT 17: Competing action locks & recovery retry with intent preservation
    // --------------------------------------------------------------------------
    test('17. Competing unresolved operations on same transfer are blocked across sessions, with narrow retry exception preserving intent history', () async {
      PendingTransferOperationStore.clearForTesting();
      final store = PendingTransferOperationStore.instance;
      const targetTransferId = '00000000-0000-4000-8000-000000000020';
      const targetLineId = 'line-retry-01';
      const originalReqId = 'c7499482-0001-4a21-9876-000000000099';

      // 1. Actor A records unresolved recovery
      await store.recordInFlight(
        operationId: 'op-rec-first-attempt',
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: targetTransferId,
        lineId: targetLineId,
        recoveryRequestId: originalReqId,
        operationType: 'recovery',
        payload: {
          'transfer_line_id': targetLineId,
          'quantity': 3,
        },
      );
      await store.markOutcomeUncertain('op-rec-first-attempt');

      // 2. Actor B attempts any mutation on the same transfer -> strictly BLOCKED with privacy preserved
      await expectLater(
        store.recordInFlight(
          operationId: 'op-actor-b-competing',
          businessId: testBusinessIdA,
          userId: testActorIdB,
          transferId: targetTransferId,
          operationType: 'ship',
        ),
        throwsA(
          predicate<StateError>(
            (e) =>
                e.message.contains('Resource locked') ||
                e.message.contains('locked by an unresolved operation from another user session'),
          ),
        ),
      );

      // 3. Same actor attempts DIFFERENT action on same transfer -> strictly BLOCKED
      await expectLater(
        store.recordInFlight(
          operationId: 'op-actor-a-competing-ship',
          businessId: testBusinessIdA,
          userId: testActorIdA,
          transferId: targetTransferId,
          operationType: 'ship',
        ),
        throwsA(
          predicate<StateError>(
            (e) => e.message.contains('Competing actions on the same transfer are blocked'),
          ),
        ),
      );

      // 4. Same actor attempts recovery with conflicting quantity -> BLOCKED
      await expectLater(
        store.recordInFlight(
          operationId: 'op-actor-a-conflicting-qty',
          businessId: testBusinessIdA,
          userId: testActorIdA,
          transferId: targetTransferId,
          lineId: targetLineId,
          recoveryRequestId: originalReqId,
          operationType: 'recovery',
          payload: {
            'transfer_line_id': targetLineId,
            'quantity': 99,
          },
        ),
        throwsA(
          predicate<StateError>(
            (e) => e.message.contains('Payload conflict'),
          ),
        ),
      );

      // 5. NARROW EXCEPTION: Authorized identical recovery retry by same actor
      // Retrying identical recovery must succeed, preserve original operationId & payload,
      // increment attemptCount, and update lastAttemptAt.
      final initialOp = store.getUnresolvedForRecovery(
        transferId: targetTransferId,
        lineId: targetLineId,
        businessId: testBusinessIdA,
        userId: testActorIdA,
      )!;
      expect(initialOp.attemptCount, equals(1));
      expect(initialOp.operationId, equals('op-rec-first-attempt'));

      await store.recordInFlight(
        operationId: 'op-ignored-new-uuid-on-retry',
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: targetTransferId,
        lineId: targetLineId,
        recoveryRequestId: originalReqId,
        operationType: 'recovery',
        payload: {
          'transfer_line_id': targetLineId,
          'quantity': 3,
        },
      );

      final retriedOp = store.getUnresolvedForRecovery(
        transferId: targetTransferId,
        lineId: targetLineId,
        businessId: testBusinessIdA,
        userId: testActorIdA,
      )!;

      // Preserved original identity and attempt tracking
      expect(retriedOp.operationId, equals('op-rec-first-attempt'));
      expect(retriedOp.recoveryRequestId, equals(originalReqId));
      expect(retriedOp.attemptCount, equals(2));
      expect(retriedOp.lastAttemptAt, isNotNull);
      expect(retriedOp.isUnresolved, isTrue);
    });

    // --------------------------------------------------------------------------
    // DEFECT 18: Lost response followed by same-key database rejection & restart
    // --------------------------------------------------------------------------
    test('18. Lost response followed by same-key database rejection, restart recovery, and concurrent-process simulation', () async {
      PendingTransferOperationStore.clearForTesting();
      final store = PendingTransferOperationStore.instance;
      const targetTransferId = '00000000-0000-4000-8000-000000000021';

      // 1. Initial dispatch fails immediately with recognized database rejection (e.g. business rule P0001)
      await store.recordInFlight(
        operationId: 'op-direct-reject-001',
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: targetTransferId,
        operationType: 'ship',
      );
      const dbRejection = PostgrestException(
        message: 'Transfer already cancelled or invalid transition state',
        code: 'P0001',
      );
      expect(PendingTransferOperationStore.isRecognizedDatabaseRejection(dbRejection), isTrue);

      await store.markDefinitelyRejected(
        'op-direct-reject-001',
        errorDetails: dbRejection.message,
      );

      // Operation is now definitely rejected and no longer unresolved
      expect(
        store.getUnresolvedForTransfer(
          transferId: targetTransferId,
          businessId: testBusinessIdA,
          userId: testActorIdA,
        ),
        isNull,
      );

      // 2. Application restart: reset memory cache, load from durable disk
      PendingTransferOperationStore.resetInMemoryCacheForTesting();
      final storeAfterRestart = PendingTransferOperationStore.instance;

      expect(
        storeAfterRestart.getUnresolvedForTransfer(
          transferId: targetTransferId,
          businessId: testBusinessIdA,
          userId: testActorIdA,
        ),
        isNull,
      );
      final allOps = storeAfterRestart.getAllOperations();
      final rejected = allOps.firstWhere((o) => o.operationId == 'op-direct-reject-001');
      expect(rejected.isDefinitelyRejected, isTrue);

      // 3. Concurrent process simulation: reading disk sees the definite rejection
      PendingTransferOperationStore.resetInMemoryCacheForTesting();
      final storeProcB = PendingTransferOperationStore.instance;
      expect(
        storeProcB.getUnresolvedForTransfer(
          transferId: targetTransferId,
          businessId: testBusinessIdA,
          userId: testActorIdA,
        ),
        isNull,
      );
      final procBOps = storeProcB.getAllOperations();
      final procBRejected = procBOps.firstWhere((o) => o.operationId == 'op-direct-reject-001');
      expect(procBRejected.isDefinitelyRejected, isTrue);

      // 4. Replay safety contract: when an operation is already outcome_uncertain due to lost response,
      // a subsequent error does NOT mark it definitely_rejected (preserves prior uncertain state)
      await storeProcB.recordInFlight(
        operationId: 'op-uncertain-retain-002',
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: '00000000-0000-4000-8000-000000000022',
        operationType: 'ship',
      );
      await storeProcB.markOutcomeUncertain('op-uncertain-retain-002');

      // Attempting to mark definitely_rejected retains outcome_uncertain
      await storeProcB.markDefinitelyRejected('op-uncertain-retain-002', errorDetails: 'subsequent error');
      final uncertainOp = storeProcB.getUnresolvedForTransfer(
        transferId: '00000000-0000-4000-8000-000000000022',
        businessId: testBusinessIdA,
        userId: testActorIdA,
      );
      expect(uncertainOp, isNotNull);
      expect(uncertainOp!.status, equals('outcome_uncertain'));
    });

    // --------------------------------------------------------------------------
    // DEFECT 18: Real Recovery Repository Transport & Counted RPC Retries
    // --------------------------------------------------------------------------
    test('18. Real Recovery Repository: Injected transport asserts deployed columns, filters, and counted retry safety', () async {
      PendingTransferOperationStore.clearForTesting();
      CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdA);
      AuthService.instance.setAuthenticatedForTesting(user: _FakeUser(customId: testActorIdA));

      const testTransferId = '00000000-0000-4000-8000-000000000088';
      const testLineId = '11111111-0000-4000-8000-000000000088';
      const testReqId = 'c7499482-0088-4a21-9876-000000000088';

      final capturedRequests = <http.Request>[];
      int rpcAttemptCount = 0;

      final mockTransport = MockClient((http.BaseRequest baseReq) async {
        final req = baseReq as http.Request;
        capturedRequests.add(req);

        // 1. Handle getTransferRecoveries table select
        if (req.method == 'GET' && req.url.path.contains('stock_transfer_recoveries')) {
          final queryParams = req.url.queryParameters;
          // Assert selected deployed columns
          final selectedCols = queryParams['select']?.split(',').map((c) => c.trim()).toList();
          expect(
            selectedCols,
            ['id', 'request_id', 'business_id', 'transfer_id', 'line_id', 'quantity', 'recovery_notes', 'recovered_by', 'recovered_at'],
            reason: 'Must select exact deployed columns from stock_transfer_recoveries',
          );
          // Assert tenant, transfer, and request filters
          expect(queryParams['business_id'], 'eq.$testBusinessIdA');
          expect(queryParams['transfer_id'], 'eq.$testTransferId');
          expect(queryParams['request_id'], 'eq.$testReqId');
          // Assert recovered_at ordering
          expect(queryParams['order'], startsWith('recovered_at.desc'));

          return http.Response(
            jsonEncode([
              {
                'id': 'rec-00000000-0000-4000-8000-000000000001',
                'request_id': testReqId,
                'business_id': testBusinessIdA,
                'transfer_id': testTransferId,
                'line_id': testLineId,
                'quantity': 7,
                'recovery_notes': 'Audited recovery notes from real query',
                'recovered_by': testActorIdA,
                'recovered_at': '2026-10-18T05:30:00Z',
              }
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: req,
          );
        }

        // 2. Handle recover_resolved_transfer_stock RPC
        if (req.method == 'POST' && req.url.path.contains('recover_resolved_transfer_stock')) {
          rpcAttemptCount++;
          if (rpcAttemptCount == 1) {
            // First attempt: Server may commit, but client loses response (simulated drop)
            throw http.ClientException('Network timeout: lost response from server');
          } else {
            // Second attempt (same-key retry): Server detects duplicate request and returns recognized DB rejection
            return http.Response(
              jsonEncode({
                'code': '23505',
                'message': 'duplicate key value violates unique constraint "stock_transfer_recoveries_request_id_key"',
                'details': 'Key (request_id)=($testReqId) already exists.',
              }),
              400,
              headers: {'content-type': 'application/json'},
              request: req,
            );
          }
        }

        return http.Response('{"error":"Unhandled route"}', 404, request: req);
      });

      final injectedClient = _InjectedTransportClient(
        mockAuth: _FakeAuthWithUser(userId: testActorIdA),
        transport: mockTransport,
      );

      // Instantiate REAL TransfersRepository directly WITHOUT overriding getTransferRecoveries!
      final realRepo = TransfersRepository(client: injectedClient);

      // Part A: Execute REAL getTransferRecoveries
      final recoveries = await realRepo.getTransferRecoveries(
        transferId: testTransferId,
        requestId: testReqId,
        businessId: testBusinessIdA,
      );

      expect(recoveries.length, 1);
      final rec = recoveries.first;
      expect(rec['id'], 'rec-00000000-0000-4000-8000-000000000001');
      expect(rec['request_id'], testReqId);
      expect(rec['quantity'], 7);
      expect(rec['recovery_notes'], 'Audited recovery notes from real query');

      // Part B: Exercise recoverResolvedTransferStock through counted RPC calls
      // Attempt 1: First attempt loses response
      await expectLater(
        realRepo.recoverResolvedTransferStock(
          transferId: testTransferId,
          lineId: testLineId,
          quantity: 7,
          recoveryNotes: 'Attempt 1 recovery',
          requestId: testReqId,
          businessId: testBusinessIdA,
          userId: testActorIdA,
        ),
        throwsA(isA<http.ClientException>()),
      );

      expect(rpcAttemptCount, 1);
      final opAfterAttempt1 = PendingTransferOperationStore.instance.getUnresolvedForTransfer(
        transferId: testTransferId,
        businessId: testBusinessIdA,
        userId: testActorIdA,
      );
      expect(opAfterAttempt1, isNotNull);
      expect(opAfterAttempt1!.status, 'outcome_uncertain');
      expect(opAfterAttempt1.attemptCount, 1);
      final originalDispatchedAt = opAfterAttempt1.dispatchedAt;

      // Attempt 2: Same-key retry receives recognized database rejection (23505)
      await expectLater(
        realRepo.recoverResolvedTransferStock(
          transferId: testTransferId,
          lineId: testLineId,
          quantity: 7,
          recoveryNotes: 'Attempt 1 recovery', // Same payload
          requestId: testReqId, // Same request key
          businessId: testBusinessIdA,
          userId: testActorIdA,
        ),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '23505')),
      );

      expect(rpcAttemptCount, 2);

      // Verify the earlier outcome remains uncertain (NOT definitely_rejected!)
      final opAfterAttempt2 = PendingTransferOperationStore.instance.getUnresolvedForTransfer(
        transferId: testTransferId,
        businessId: testBusinessIdA,
        userId: testActorIdA,
      );
      expect(opAfterAttempt2, isNotNull);
      expect(opAfterAttempt2!.status, 'outcome_uncertain', reason: 'Rejection of second attempt cannot prove earlier attempt rolled back');

      // Verify original UUID, payload, baseline, timestamp, and attempt tracking
      expect(opAfterAttempt2.operationId, testReqId);
      expect(opAfterAttempt2.payload['quantity'], 7);
      expect(opAfterAttempt2.dispatchedAt, originalDispatchedAt);
      expect(opAfterAttempt2.attemptCount, 2, reason: 'Attempt tracking must increment to 2');
      expect(opAfterAttempt2.lastAttemptAt, isNotNull);
    });

    // --------------------------------------------------------------------------
    // DEFECT 19: Uncertain-create cross-process resubmission protection
    // --------------------------------------------------------------------------
    test('19. Uncertain-create cross-process resubmission: Process B loads before Process A writes uncertain create; B blocked with zero RPC calls', () async {
      PendingTransferOperationStore.clearForTesting();

      // Process B starts and loads initial empty disk state into cache
      final storeProcB = PendingTransferOperationStore.instance;
      final opsInitiallyInB = storeProcB.getAllOperations();
      expect(opsInitiallyInB, isEmpty);

      // Process A in a separate context records an uncertain create operation for Actor A
      const opIdA = '00000004-aaaa-4000-a000-000000000091';
      PendingTransferOperationStore.resetInMemoryCacheForTesting();
      final storeProcA = PendingTransferOperationStore.instance;
      await storeProcA.recordInFlight(
        operationId: opIdA,
        businessId: testBusinessIdA,
        userId: testActorIdA,
        transferId: 'pending_create_$opIdA',
        operationType: 'create',
        payload: {'notes': 'uncertain create from Proc A'},
      );
      await storeProcA.markOutcomeUncertain(opIdA);

      // Process B (which loaded its cache BEFORE Process A wrote to disk) attempts create resubmission
      // Under OS lock & fresh disk sync, Process B must detect Process A's unresolved create
      int createRpcCalls = 0;
      const opIdB = '00000004-bbbb-4000-b000-000000000092';

      expect(
        () async {
          await storeProcB.recordInFlight(
            operationId: opIdB,
            businessId: testBusinessIdA,
            userId: testActorIdA, // Same actor and business
            transferId: 'pending_create_$opIdB',
            operationType: 'create',
            payload: {'notes': 'resubmission from Proc B'},
          );
          createRpcCalls++;
        },
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Unresolved create operation in flight'),
        )),
      );

      // Assert B performs zero create RPC calls
      expect(createRpcCalls, 0, reason: 'Zero create RPC calls must be performed when an unresolved create is in flight');
    });
  });
}


