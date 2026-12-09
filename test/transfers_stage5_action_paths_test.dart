// ==============================================================================
// ThreadStock 5.0 — Stage 5: Remaining Action Paths & Offline Safety Verification
// Scope: Create, Ship, Receive, Cancel Action Paths
// Covers:
//   - Definite database rejection (42501, custom P0001 rejection) with control re-enabling
//   - Response loss after possible commit (network timeout -> outcome_uncertain)
//   - Authoritative reconciliation over real HTTP mock transport (scoped reads, zero mutations)
//   - Strict authoritative confirmation validation against actual RPC contracts (create, ship, receive, cancel)
//   - Genuine concurrent-submission tests (repeated taps before rebuild -> exactly 1 RPC, 1 intent)
// ==============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, AuthState, GoTrueClient, SupabaseClient, User;
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/transfers/data/pending_transfer_operation_store.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/transfers/presentation/widgets/dispatch_transfer_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/new_stock_transfer_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/receive_transfer_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/transfer_order_detail_view.dart';

const String testBizId = '00000000-0000-0000-0000-000000000001';
const String testUserId = 'user-00000000-0000-4000-8000-000000000001';
const String testTransferId = '11111111-1111-1111-1111-111111111111';
const String testLineId = '22222222-2222-2222-2222-222222222222';
const String testSourceLocationId = 'aaaaaaaa-0000-0000-0000-000000000001';
const String testDestinationLocationId = 'bbbbbbbb-0000-0000-0000-000000000002';

class _TestAuthAuthenticated extends Fake implements GoTrueClient {
  _TestAuthAuthenticated({this.userId = testUserId});
  final String userId;

  @override
  User? get currentUser => User(
        id: userId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: DateTime.now().toIso8601String(),
      );

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _InjectedTransportClient extends SupabaseClient {
  _InjectedTransportClient({
    required http.Client transport,
    String userId = testUserId,
  })  : _mockAuth = _TestAuthAuthenticated(userId: userId),
        super(
          'https://test.supabase.co',
          'test-anon-key',
          httpClient: transport,
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );

  final GoTrueClient _mockAuth;

  @override
  GoTrueClient get auth => _mockAuth;
}

http.Response _mockJsonResponse(
  dynamic body,
  int statusCode,
  http.BaseRequest request,
) {
  final String bodyStr = body is String ? body : jsonEncode(body);
  return http.Response(
    bodyStr,
    statusCode,
    headers: {'content-type': 'application/json'},
    request: request,
  );
}

Map<String, dynamic> _mockTransferDetailsMap({
  String id = testTransferId,
  String businessId = testBizId,
  String status = 'in_transit',
  String sourceLocationId = testSourceLocationId,
  String destinationLocationId = testDestinationLocationId,
  bool hasDiscrepancy = true,
  bool discrepancyResolved = false,
  String? discrepancyResolvedAt,
  String? discrepancyResolvedBy,
  String? discrepancyResolutionNotes,
  List<Map<String, dynamic>>? lines,
}) {
  return {
    'id': id,
    'transfer_number': 'TRF-TEST-001',
    'business_id': businessId,
    'status': status,
    'source_location_id': sourceLocationId,
    'destination_location_id': destinationLocationId,
    'notes': 'Test transfer details',
    'has_discrepancy': hasDiscrepancy,
    'discrepancy_resolved': discrepancyResolved,
    'discrepancy_resolved_at': discrepancyResolvedAt,
    'discrepancy_resolved_by': discrepancyResolvedBy,
    'discrepancy_resolution_notes': discrepancyResolutionNotes,
    'created_at': DateTime.now().toIso8601String(),
    'updated_at': DateTime.now().toIso8601String(),
    'source': {'id': sourceLocationId, 'name': 'Central Warehouse'},
    'dest': {'id': destinationLocationId, 'name': 'Flagship Store'},
    'lines': lines ?? [
      {
        'id': testLineId,
        'transfer_id': id,
        'variant_id': 'variant-001',
        'product_name': 'Silk Trench Coat',
        'sku': 'SLK-TRN-01',
        'quantity': 5,
        'received_quantity': 3,
        'recovered_quantity': 0,
      },
    ],
  };
}

http.Response _mockTransferDetailsResponse(
  http.BaseRequest request, {
  String id = testTransferId,
  String businessId = testBizId,
  String status = 'in_transit',
  String sourceLocationId = testSourceLocationId,
  String destinationLocationId = testDestinationLocationId,
  bool hasDiscrepancy = true,
  bool discrepancyResolved = false,
  String? discrepancyResolvedAt,
  String? discrepancyResolvedBy,
  String? discrepancyResolutionNotes,
  List<Map<String, dynamic>>? lines,
}) {
  return _mockJsonResponse([
    _mockTransferDetailsMap(
      id: id,
      businessId: businessId,
      status: status,
      sourceLocationId: sourceLocationId,
      destinationLocationId: destinationLocationId,
      hasDiscrepancy: hasDiscrepancy,
      discrepancyResolved: discrepancyResolved,
      discrepancyResolvedAt: discrepancyResolvedAt,
      discrepancyResolvedBy: discrepancyResolvedBy,
      discrepancyResolutionNotes: discrepancyResolutionNotes,
      lines: lines,
    )
  ], 200, request);
}

void main() {
  late Directory tempDir;
  late String tempJournalPath;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('ts_stage5_actions_');
    tempJournalPath = '${tempDir.path}/pending_transfers.json';
    PendingTransferOperationStore.customStorageFilePathForTesting = tempJournalPath;
    PendingTransferOperationStore.clearForTesting();

    CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
    CurrentBusinessService.instance.setCurrentLocationId(testDestinationLocationId);
    CurrentBusinessService.instance.setCurrentInventoryLocationId(testDestinationLocationId);
    AuthService.instance.setAuthenticatedForTesting(
      user: User(
        id: testUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: DateTime.now().toIso8601String(),
      ),
      session: null,
    );
    AuthorizationService.instance.resetForTesting();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    TransfersRepository.setTestingTransferDetails(_mockTransferDetailsMap());
  });

  tearDown(() {
    TransfersRepository.setTestingTransferDetails(null);
    AuthorizationService.instance.resetForTesting();
    PendingTransferOperationStore.clearForTesting();
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('Transfers Stage 5: Remaining Action Paths & Offline Safety Verification', () {
    // --------------------------------------------------------------------------
    // 1. Definite Database Rejections & Control Re-enabling
    // --------------------------------------------------------------------------
    testWidgets('ACT-01: shipTransfer definite Postgrest 42501 permission rejection marks definitely_rejected and re-enables control', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/ship_stock_transfer')) {
          return _mockJsonResponse({
            'message': 'Access denied: requires transfers.manage permission',
            'code': '42501',
            'details': null,
            'hint': null,
          }, 403, request);
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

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

      final markBtnFinder = find.widgetWithText(ElevatedButton, 'Mark as Dispatched');
      expect(markBtnFinder, findsOneWidget);
      await tester.ensureVisible(markBtnFinder);
      await tester.tap(markBtnFinder);
      await tester.pumpAndSettle();

      final dialogConfirmBtn = find.widgetWithText(ElevatedButton, 'Confirm & Dispatch');
      expect(dialogConfirmBtn, findsOneWidget);
      await tester.tap(dialogConfirmBtn);
      await tester.pumpAndSettle();

      // Authoritative assertions:
      final allOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(allOps, hasLength(1));
      expect(allOps.first.status, 'definitely_rejected');
      expect(allOps.first.errorDetails, contains('42501'));

      // Truthful error notification shown
      expect(find.textContaining('Dispatch rejected:'), findsOneWidget);
      expect(find.textContaining('Access denied'), findsOneWidget);

      // Verify control is re-enabled, not just present
      final markBtnWidget = tester.widget<ElevatedButton>(markBtnFinder);
      expect(markBtnWidget.enabled, isTrue);
    });

    testWidgets('ACT-02: receiveTransfer definite database rejection marks definitely_rejected and re-enables control', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/receive_stock_transfer')) {
          return _mockJsonResponse({
            'message': 'Received quantity exceeds dispatched transfer quantity',
            'code': 'P0001',
            'details': null,
            'hint': null,
          }, 400, request);
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      final items = [
        ReceiveItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          category: 'Outerwear',
          unit: 'pcs',
          expectedQty: 5,
          receivedQty: 5,
          conditionStatus: 'Good Condition',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveTransferView(
              transferId: testTransferId,
              initialItems: items,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final completeBtnFinder = find.widgetWithText(ElevatedButton, 'Complete Receipt');
      await tester.ensureVisible(completeBtnFinder);
      await tester.tap(completeBtnFinder);
      await tester.pumpAndSettle();

      final dialogConfirm = find.text('Confirm Receipt');
      await tester.tap(dialogConfirm);
      await tester.pumpAndSettle();

      // Authoritative assertions:
      final allOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(allOps, hasLength(1));
      expect(allOps.first.status, 'definitely_rejected');
      expect(allOps.first.errorDetails, contains('Received quantity exceeds'));
      expect(find.textContaining('Receipt rejected:'), findsOneWidget);
      expect(find.textContaining('Received quantity exceeds'), findsOneWidget);

      // Verify control is re-enabled
      final completeBtnWidget = tester.widget<ElevatedButton>(completeBtnFinder);
      expect(completeBtnWidget.enabled, isTrue);
    });

    testWidgets('ACT-03: cancelTransfer definite rejection on non-draft status marks definitely_rejected and re-enables control', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/cancel_stock_transfer')) {
          return _mockJsonResponse({
            'message': 'Cannot cancel transfer: transfer is already in_transit',
            'code': 'P0001',
            'details': null,
            'hint': null,
          }, 400, request);
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'draft',
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cancelBtnFinder = find.widgetWithText(OutlinedButton, 'Cancel Draft');
      await tester.ensureVisible(cancelBtnFinder);
      await tester.tap(cancelBtnFinder);
      await tester.pumpAndSettle();

      final dialogConfirm = find.widgetWithText(ElevatedButton, 'Cancel Transfer');
      await tester.tap(dialogConfirm);
      await tester.pumpAndSettle();

      final allOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(allOps, hasLength(1));
      expect(allOps.first.status, 'definitely_rejected');
      expect(find.textContaining('Error cancelling transfer:'), findsOneWidget);
      expect(find.textContaining('Cannot cancel transfer'), findsOneWidget);

      // Verify control is re-enabled
      final cancelBtnWidget = tester.widget<OutlinedButton>(cancelBtnFinder);
      expect(cancelBtnWidget.enabled, isTrue);
    });

    // --------------------------------------------------------------------------
    // 2. Response Loss After Possible Commit (Timeout / Network Drop)
    // --------------------------------------------------------------------------
    testWidgets('ACT-04: shipTransfer response loss marks outcome_uncertain and shows reconciliation banner', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/ship_stock_transfer')) {
          throw http.ClientException('Connection reset by peer');
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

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

      final markBtn = find.text('Mark as Dispatched');
      await tester.ensureVisible(markBtn);
      await tester.tap(markBtn);
      await tester.pumpAndSettle();

      final dialogConfirmBtn = find.widgetWithText(ElevatedButton, 'Confirm & Dispatch');
      await tester.tap(dialogConfirmBtn);
      await tester.pumpAndSettle();

      final allOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(allOps, hasLength(1));
      expect(allOps.first.status, 'outcome_uncertain');

      expect(find.textContaining('Unresolved Dispatch Operation (Outcome Uncertain)'), findsOneWidget);
      expect(find.text('Check Outcome'), findsOneWidget);
      expect(find.textContaining('Dispatch outcome uncertain due to network'), findsOneWidget);
    });

    // --------------------------------------------------------------------------
    // 3. Strengthened Authoritative Reconciliation (Scoped Reads, Zero Mutations)
    // --------------------------------------------------------------------------
    testWidgets('ACT-05: Check Outcome performs only scoped reads (zero mutations), retains uncertainty on inaccessible/unchanged/conflicting, and resolves only matching operation', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Pre-seed target uncertain ship operation
      await PendingTransferOperationStore.instance.recordInFlight(
        operationId: 'op-uncertain-ship-001',
        businessId: testBizId,
        userId: testUserId,
        transferId: testTransferId,
        operationType: 'ship',
        payload: {'picked_units': 5},
      );
      await PendingTransferOperationStore.instance.markOutcomeUncertain(
        'op-uncertain-ship-001',
        errorDetails: 'Connection reset by peer',
      );

      // Pre-seed a second uncertain operation for another transfer to verify isolation
      await PendingTransferOperationStore.instance.recordInFlight(
        operationId: 'op-other-transfer-002',
        businessId: testBizId,
        userId: testUserId,
        transferId: '33333333-3333-3333-3333-333333333333',
        operationType: 'ship',
        payload: {'picked_units': 2},
      );
      await PendingTransferOperationStore.instance.markOutcomeUncertain(
        'op-other-transfer-002',
        errorDetails: 'Timeout on secondary',
      );

      final recordedRequests = <http.BaseRequest>[];
      dynamic currentServerRecord; // Controlled by test steps below

      final transport = MockClient((request) async {
        recordedRequests.add(request);
        if (request.url.path.contains('stock_transfers')) {
          if (currentServerRecord == null) {
            return _mockJsonResponse([], 200, request);
          }
          return _mockJsonResponse([currentServerRecord], 200, request);
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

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

      final checkOutcomeBtn = find.text('Check Outcome');
      expect(checkOutcomeBtn, findsOneWidget);

      // --- Case A: Inaccessible / Not Found -> retains uncertainty ---
      currentServerRecord = null;
      recordedRequests.clear();
      await tester.tap(checkOutcomeBtn);
      await tester.pumpAndSettle();

      expect(recordedRequests.every((r) => r.method == 'GET'), isTrue);
      expect(recordedRequests.any((r) => r.method == 'POST'), isFalse); // ZERO mutations
      expect(recordedRequests.last.url.queryParameters['business_id'], 'eq.$testBizId');
      expect(recordedRequests.last.url.queryParameters['id'], 'eq.$testTransferId');

      expect(find.textContaining('Transfer record not found or inaccessible'), findsOneWidget);
      expect(PendingTransferOperationStore.instance.getAllOperations().firstWhere((o) => o.operationId == 'op-uncertain-ship-001').status, 'outcome_uncertain');

      // --- Case B: Unchanged status ('draft') -> retains uncertainty ---
      currentServerRecord = {
        'id': testTransferId,
        'status': 'draft',
        'transfer_number': 'TRF-001',
        'lines': [],
      };
      recordedRequests.clear();
      await tester.tap(checkOutcomeBtn);
      await tester.pumpAndSettle();

      expect(recordedRequests.every((r) => r.method == 'GET'), isTrue);
      expect(recordedRequests.any((r) => r.method == 'POST'), isFalse);
      expect(find.textContaining('still in draft status. Uncertainty retained'), findsOneWidget);
      expect(PendingTransferOperationStore.instance.getAllOperations().firstWhere((o) => o.operationId == 'op-uncertain-ship-001').status, 'outcome_uncertain');

      // --- Case C: Conflicting status ('cancelled') -> retains uncertainty ---
      currentServerRecord = {
        'id': testTransferId,
        'status': 'cancelled',
        'transfer_number': 'TRF-001',
        'lines': [],
      };
      recordedRequests.clear();
      await tester.tap(checkOutcomeBtn);
      await tester.pumpAndSettle();

      expect(recordedRequests.every((r) => r.method == 'GET'), isTrue);
      expect(recordedRequests.any((r) => r.method == 'POST'), isFalse);
      expect(find.textContaining('still in cancelled status. Uncertainty retained'), findsOneWidget);
      expect(PendingTransferOperationStore.instance.getAllOperations().firstWhere((o) => o.operationId == 'op-uncertain-ship-001').status, 'outcome_uncertain');

      // --- Case D: Matching evidence ('in_transit') -> resolves ONLY intended operation ---
      currentServerRecord = {
        'id': testTransferId,
        'status': 'in_transit',
        'transfer_number': 'TRF-001',
        'lines': [],
      };
      recordedRequests.clear();
      await tester.tap(checkOutcomeBtn);
      await tester.pumpAndSettle();

      expect(recordedRequests.every((r) => r.method == 'GET'), isTrue);
      expect(recordedRequests.any((r) => r.method == 'POST'), isFalse);

      final opsAfterMatch = PendingTransferOperationStore.instance.getAllOperations();
      final targetOp = opsAfterMatch.firstWhere((o) => o.operationId == 'op-uncertain-ship-001');
      final otherOp = opsAfterMatch.firstWhere((o) => o.operationId == 'op-other-transfer-002');

      expect(targetOp.status, 'confirmed_posted');
      expect(otherOp.status, 'outcome_uncertain'); // Isolated! Did not resolve unrelated operation

      expect(find.textContaining('Unresolved Dispatch Operation'), findsNothing);
      expect(find.textContaining('reconciled successfully. Transfer is in transit.'), findsOneWidget);
    });

    // --------------------------------------------------------------------------
    // 4. Focused Authoritative Confirmation Validations (create, ship, receive, cancel)
    // --------------------------------------------------------------------------
    test('ACT-06a: TransfersRepository.createTransfer repository confirmation rejects non-string, 36 hyphens, misplaced hyphens, contradictory status, and accepts valid seeded non-v4 UUID', () async {
      dynamic rpcResponse;
      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/create_stock_transfer')) {
          return _mockJsonResponse(rpcResponse, 200, request);
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      // Negative: Empty map
      rpcResponse = {};
      await expectLater(
        repo.createTransfer(
          businessId: testBizId,
          sourceLocationId: '00000000-0000-0000-0000-000000000001',
          destinationLocationId: '00000000-0000-0000-0000-000000000002',
        ),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('Authoritative confirmation failed'))),
      );

      // Negative: Non-string identifier (integer)
      rpcResponse = {'id': 12345, 'transfer_number': 'TRF-20261019-0001', 'status': 'draft'};
      await expectLater(
        repo.createTransfer(
          businessId: testBizId,
          sourceLocationId: '00000000-0000-0000-0000-000000000001',
          destinationLocationId: '00000000-0000-0000-0000-000000000002',
        ),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('invalid, mismatched, or contradictory response'))),
      );

      // Negative: Non-string identifier (list)
      rpcResponse = {'id': ['00000000-0000-0000-0000-000000000001'], 'transfer_number': 'TRF-20261019-0001', 'status': 'draft'};
      await expectLater(
        repo.createTransfer(
          businessId: testBizId,
          sourceLocationId: '00000000-0000-0000-0000-000000000001',
          destinationLocationId: '00000000-0000-0000-0000-000000000002',
        ),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('invalid, mismatched, or contradictory response'))),
      );

      // Negative: 36 hyphens (passes permissive regex but rejected by canonicalUuidRegex)
      rpcResponse = {'id': '------------------------------------', 'transfer_number': 'TRF-20261019-0001', 'status': 'draft'};
      await expectLater(
        repo.createTransfer(
          businessId: testBizId,
          sourceLocationId: '00000000-0000-0000-0000-000000000001',
          destinationLocationId: '00000000-0000-0000-0000-000000000002',
        ),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('invalid, mismatched, or contradictory response'))),
      );

      // Negative: Incorrectly positioned hyphens (e.g. 9-3-4-4-12 instead of 8-4-4-4-12)
      rpcResponse = {'id': '111111111-111-1111-1111-111111111111', 'transfer_number': 'TRF-20261019-0001', 'status': 'draft'};
      await expectLater(
        repo.createTransfer(
          businessId: testBizId,
          sourceLocationId: '00000000-0000-0000-0000-000000000001',
          destinationLocationId: '00000000-0000-0000-0000-000000000002',
        ),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('invalid, mismatched, or contradictory response'))),
      );

      // Negative: Contradictory status (requested draft, returned received)
      rpcResponse = {'id': testTransferId, 'transfer_number': 'TRF-20261019-0001', 'status': 'received'};
      await expectLater(
        repo.createTransfer(
          businessId: testBizId,
          sourceLocationId: '00000000-0000-0000-0000-000000000001',
          destinationLocationId: '00000000-0000-0000-0000-000000000002',
          status: 'draft',
        ),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('expected_status: draft'))),
      );

      // Positive: Valid seeded non-v4 UUID (accepted by canonicalUuidRegex)
      const nonV4Uuid = '00000000-0000-0000-0000-000000000001';
      rpcResponse = {'id': nonV4Uuid, 'transfer_number': 'TRF-20261019-0001', 'status': 'draft'};
      final validNonV4 = await repo.createTransfer(
        businessId: testBizId,
        sourceLocationId: '00000000-0000-0000-0000-000000000001',
        destinationLocationId: '00000000-0000-0000-0000-000000000002',
        status: 'draft',
      );
      expect(validNonV4['id'], nonV4Uuid);
      expect(validNonV4['status'], 'draft');

      // Positive: Standard valid UUID
      rpcResponse = {'id': testTransferId, 'transfer_number': 'TRF-20261019-0002', 'status': 'draft'};
      final validDraft = await repo.createTransfer(
        businessId: testBizId,
        sourceLocationId: '00000000-0000-0000-0000-000000000001',
        destinationLocationId: '00000000-0000-0000-0000-000000000002',
        status: 'draft',
      );
      expect(validDraft['id'], testTransferId);
      expect(validDraft['status'], 'draft');
    });

    test('ACT-06b: TransfersRepository.shipTransfer repository confirmation enforces exact UUID and in_transit status', () async {
      dynamic rpcResponse;
      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/ship_stock_transfer')) {
          return _mockJsonResponse(rpcResponse, 200, request);
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      // Negative: Mismatched ID
      rpcResponse = {'id': '99999999-9999-9999-9999-999999999999', 'status': 'in_transit'};
      await expectLater(
        repo.shipTransfer(testTransferId),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('mismatched, or contradictory response'))),
      );

      // Negative: Contradictory status
      rpcResponse = {'id': testTransferId, 'status': 'draft'};
      await expectLater(
        repo.shipTransfer(testTransferId),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('expected_status: in_transit'))),
      );

      // Positive: Valid ship confirmation
      rpcResponse = {'id': testTransferId, 'status': 'in_transit', 'message': 'Transfer shipped successfully'};
      final validRes = await repo.shipTransfer(testTransferId);
      expect(validRes['id'], testTransferId);
      expect(validRes['status'], 'in_transit');
    });

    test('ACT-06c: TransfersRepository.receiveTransfer repository confirmation enforces whole-unit quantities, rejects negative/fractional/non-numeric/non-finite, and enforces contract invariants', () async {
      dynamic rpcResponse;
      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/receive_stock_transfer')) {
          return _mockJsonResponse(rpcResponse, 200, request);
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      // Negative: Mismatched ID
      rpcResponse = {
        'id': '99999999-9999-9999-9999-999999999999',
        'status': 'received',
        'units_credited': 5,
        'total_shipped': 5,
        'total_received': 5,
      };
      await expectLater(
        repo.receiveTransfer(testTransferId),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('mismatched'))),
      );

      // Negative: Contradictory status (cancelled)
      rpcResponse = {
        'id': testTransferId,
        'status': 'cancelled',
        'units_credited': 5,
        'total_shipped': 5,
        'total_received': 5,
      };
      await expectLater(
        repo.receiveTransfer(testTransferId),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('contradictory response'))),
      );

      // Negative: Negative units_credited
      rpcResponse = {
        'id': testTransferId,
        'status': 'received',
        'units_credited': -1,
        'total_shipped': 5,
        'total_received': 5,
      };
      await expectLater(
        repo.receiveTransfer(testTransferId),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('invalid, mismatched, or contradictory response'))),
      );

      // Negative: Fractional units_credited (2.5) — must not be truncated by toInt()
      rpcResponse = {
        'id': testTransferId,
        'status': 'received',
        'units_credited': 2.5,
        'total_shipped': 5,
        'total_received': 5,
      };
      await expectLater(
        repo.receiveTransfer(testTransferId),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('invalid, mismatched, or contradictory response'))),
      );

      // Negative: Non-numeric units_credited ('five')
      rpcResponse = {
        'id': testTransferId,
        'status': 'received',
        'units_credited': 'five',
        'total_shipped': 5,
        'total_received': 5,
      };
      await expectLater(
        repo.receiveTransfer(testTransferId),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('invalid, mismatched, or contradictory response'))),
      );

      // Negative: Non-finite units_credited (NaN / Infinity represented in JSON)
      rpcResponse = '{"id": "$testTransferId", "status": "received", "units_credited": "NaN", "total_shipped": 5, "total_received": 5}';
      await expectLater(
        repo.receiveTransfer(testTransferId),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('invalid, mismatched, or contradictory response'))),
      );

      rpcResponse = '{"id": "$testTransferId", "status": "received", "units_credited": "Infinity", "total_shipped": 5, "total_received": 5}';
      await expectLater(
        repo.receiveTransfer(testTransferId),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('invalid, mismatched, or contradictory response'))),
      );

      // Negative: Contract contradiction: total_received > total_shipped
      rpcResponse = {
        'id': testTransferId,
        'status': 'received',
        'units_credited': 10,
        'total_shipped': 5,
        'total_received': 10,
      };
      await expectLater(
        repo.receiveTransfer(testTransferId),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('invalid, mismatched, or contradictory response'))),
      );

      // Negative: Contract contradiction: status received but total_received < total_shipped
      rpcResponse = {
        'id': testTransferId,
        'status': 'received',
        'units_credited': 2,
        'total_shipped': 5,
        'total_received': 2,
      };
      await expectLater(
        repo.receiveTransfer(testTransferId),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('invalid, mismatched, or contradictory response'))),
      );

      // Positive: Full receipt with whole-unit quantities
      rpcResponse = {
        'id': testTransferId,
        'status': 'received',
        'units_credited': 5,
        'total_shipped': 5,
        'total_received': 5,
      };
      final fullRes = await repo.receiveTransfer(testTransferId);
      expect(fullRes['status'], 'received');
      expect(fullRes['units_credited'], 5);

      // Positive: Partial receipt preserves in_transit with whole-unit quantities
      rpcResponse = {
        'id': testTransferId,
        'status': 'in_transit',
        'units_credited': 2,
        'total_shipped': 5,
        'total_received': 2,
        'has_discrepancy': true,
      };
      final partialRes = await repo.receiveTransfer(testTransferId);
      expect(partialRes['status'], 'in_transit');
      expect(partialRes['units_credited'], 2);

      // Positive: Idempotent replay response (contract omits quantity deltas; units_credited is optional)
      rpcResponse = {
        'id': testTransferId,
        'status': 'received',
        'idempotent_replay': true,
        'received_lines': 0,
        'discrepancy_resolved': false,
        'message': 'No new units received (idempotent replay)',
      };
      final replayRes = await repo.receiveTransfer(testTransferId);
      expect(replayRes['status'], 'received');
      expect(replayRes['idempotent_replay'], isTrue);
    });

    test('ACT-06d: TransfersRepository.cancelTransfer repository confirmation enforces exact UUID and cancelled status', () async {
      dynamic rpcResponse;
      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/cancel_stock_transfer')) {
          return _mockJsonResponse(rpcResponse, 200, request);
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      // Negative: Mismatched ID
      rpcResponse = {'id': '99999999-9999-9999-9999-999999999999', 'status': 'cancelled'};
      await expectLater(
        repo.cancelTransfer(testTransferId),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('mismatched'))),
      );

      // Negative: Contradictory status
      rpcResponse = {'id': testTransferId, 'status': 'in_transit'};
      await expectLater(
        repo.cancelTransfer(testTransferId),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('expected_status: cancelled'))),
      );

      // Positive: Valid cancel confirmation
      rpcResponse = {'id': testTransferId, 'status': 'cancelled', 'message': 'Draft transfer cancelled successfully'};
      final cancelRes = await repo.cancelTransfer(testTransferId);
      expect(cancelRes['id'], testTransferId);
      expect(cancelRes['status'], 'cancelled');
    });

    // --------------------------------------------------------------------------
    // 4b. Focused Production Caller Behavior Tests (Create and Receive Paths)
    // --------------------------------------------------------------------------
    testWidgets('ACT-06e: NewStockTransferView caller handles malformed create HTTP response: marks outcome_uncertain, suppresses success notification/confirmed_posted, and blocks blind resubmission', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int rpcCallCount = 0;
      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/create_stock_transfer')) {
          rpcCallCount++;
          // 200 OK from gateway/server, but malformed body (36 hyphens invalid UUID)
          return _mockJsonResponse({
            'id': '------------------------------------',
            'transfer_number': 'TRF-20261019-0001',
            'status': 'draft',
          }, 200, request);
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      LocationRepository.setLocationsForTesting(testBizId, [
        const StockLocation(
          id: '00000000-0000-0000-0000-000000000001',
          businessId: testBizId,
          name: 'Central Warehouse',
          status: 'active',
        ),
        const StockLocation(
          id: '00000000-0000-0000-0000-000000000002',
          businessId: testBizId,
          name: 'Flagship Store',
          status: 'active',
        ),
      ]);
      addTearDown(LocationRepository.clearTestingLocations);

      final manifestItems = [
        TransferManifestItem(
          name: 'Silk Trench Coat',
          categoryVariant: 'Outerwear',
          sku: 'SLK-TRN-01',
          imagePath: '',
          srcAvailable: 10,
          transferQty: 2,
          unit: 'pcs',
          isSelected: true,
          variantId: '00000000-0000-0000-0000-000000000003',
          productId: '00000000-0000-0000-0000-000000000004',
          unitCost: 150.0,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NewStockTransferView(
              transfersRepository: repo,
              initialItems: manifestItems,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final saveDraftBtn = find.widgetWithText(OutlinedButton, 'Save Draft');
      expect(saveDraftBtn, findsOneWidget);
      await tester.tap(saveDraftBtn);
      await tester.pumpAndSettle();

      // Assert 1: RPC was called once
      expect(rpcCallCount, 1);

      // Assert 2: Operation remains outcome_uncertain in durable journal
      final ops = PendingTransferOperationStore.instance.getAllOperations();
      expect(ops, hasLength(1));
      expect(ops.first.status, 'outcome_uncertain');

      // Assert 3: No success notification or confirmed_posted transition occurred
      expect(find.textContaining('successfully'), findsNothing);
      expect(find.textContaining('Transfer draft saved successfully'), findsNothing);
      expect(find.textContaining('Authoritative confirmation failed: response was invalid or contradictory. Outcome is uncertain.'), findsOneWidget);
      expect(find.textContaining('Network drop or timeout'), findsNothing);

      // Assert 4: Blind resubmission dispatches NO additional mutation
      await tester.tap(saveDraftBtn, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(rpcCallCount, 1); // Strictly zero additional mutation dispatched!
    });

    testWidgets('ACT-06f: ReceiveTransferView caller handles malformed receive HTTP response: marks outcome_uncertain, suppresses success notification/confirmed_posted, and blocks blind resubmission', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int rpcCallCount = 0;
      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/receive_stock_transfer')) {
          rpcCallCount++;
          // 200 OK, but contradictory quantities (total_received > total_shipped)
          return _mockJsonResponse({
            'id': testTransferId,
            'status': 'received',
            'units_credited': 10,
            'total_shipped': 5,
            'total_received': 10,
          }, 200, request);
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      final items = [
        ReceiveItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          category: 'Outerwear',
          unit: 'pcs',
          expectedQty: 5,
          receivedQty: 5,
          conditionStatus: 'Good Condition',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveTransferView(
              transferId: testTransferId,
              initialItems: items,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final completeBtn = find.text('Complete Receipt');
      await tester.ensureVisible(completeBtn);
      await tester.tap(completeBtn);
      await tester.pumpAndSettle();

      final dialogConfirm = find.text('Confirm Receipt');
      expect(dialogConfirm, findsOneWidget);
      await tester.tap(dialogConfirm);
      await tester.pumpAndSettle();

      // Assert 1: RPC was called once
      expect(rpcCallCount, 1);

      // Assert 2: Operation remains outcome_uncertain in durable journal
      final ops = PendingTransferOperationStore.instance.getAllOperations();
      expect(ops, hasLength(1));
      expect(ops.first.status, 'outcome_uncertain');

      // Assert 3: No success notification or confirmed_posted transition occurred
      expect(find.textContaining('completed successfully'), findsNothing);
      expect(find.textContaining('Receipt outcome uncertain'), findsOneWidget);
      expect(find.text('Check Outcome'), findsOneWidget);

      // Assert 4: Button is disabled and blind resubmission dispatches NO additional mutation
      final completeBtnWidget = tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Complete Receipt'));
      expect(completeBtnWidget.enabled, isFalse);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Complete Receipt'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(rpcCallCount, 1); // Strictly zero additional mutation dispatched!
    });

    // --------------------------------------------------------------------------
    // 5. Genuine Concurrent Submission Tests (Repeated Taps Before Rebuild)
    // --------------------------------------------------------------------------
    testWidgets('ACT-07: DispatchTransferView rapid confirmation taps before rebuild spawn exactly 1 RPC and 1 durable intent', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final completer = Completer<http.Response>();
      int rpcCallCount = 0;

      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/ship_stock_transfer')) {
          rpcCallCount++;
          return completer.future;
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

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

      final markBtn = find.text('Mark as Dispatched');
      await tester.ensureVisible(markBtn);
      await tester.tap(markBtn);
      await tester.pumpAndSettle();

      final dialogConfirmBtn = find.widgetWithText(ElevatedButton, 'Confirm & Dispatch');
      expect(dialogConfirmBtn, findsOneWidget);

      // Genuine concurrency: invoke confirmation control repeatedly before rebuilding
      await tester.tap(dialogConfirmBtn);
      await tester.tap(dialogConfirmBtn, warnIfMissed: false);
      await tester.tap(dialogConfirmBtn, warnIfMissed: false);

      await tester.pump(); // Starts asynchronous execution while completer is pending

      // Assert exactly one mutation request was dispatched and exactly one intent recorded
      expect(rpcCallCount, 1);
      final inFlightOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(inFlightOps, hasLength(1));
      expect(inFlightOps.first.operationType, 'ship');

      // Resolve pending request cleanly
      completer.complete(
        _mockJsonResponse({
          'id': testTransferId,
          'status': 'in_transit',
          'message': 'Transfer shipped successfully',
        }, 200, http.Request('POST', Uri.parse('https://test.supabase.co/rest/v1/rpc/ship_stock_transfer'))),
      );
      await tester.pumpAndSettle();

      expect(rpcCallCount, 1);
      final allOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(allOps, hasLength(1));
      expect(allOps.first.status, 'confirmed_posted');
      expect(find.textContaining('dispatched successfully'), findsOneWidget);
    });

    testWidgets('ACT-08: ReceiveTransferView rapid confirmation taps before rebuild spawn exactly 1 RPC and 1 durable intent', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final completer = Completer<http.Response>();
      int rpcCallCount = 0;

      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/receive_stock_transfer')) {
          rpcCallCount++;
          return completer.future;
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      final items = [
        ReceiveItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          category: 'Outerwear',
          unit: 'pcs',
          expectedQty: 5,
          receivedQty: 5,
          conditionStatus: 'Good Condition',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveTransferView(
              transferId: testTransferId,
              initialItems: items,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final completeBtn = find.text('Complete Receipt');
      await tester.ensureVisible(completeBtn);
      await tester.tap(completeBtn);
      await tester.pumpAndSettle();

      final dialogConfirm = find.text('Confirm Receipt');
      expect(dialogConfirm, findsOneWidget);

      // Genuine concurrency: invoke repeatedly before rebuild
      await tester.tap(dialogConfirm);
      await tester.tap(dialogConfirm, warnIfMissed: false);
      await tester.tap(dialogConfirm, warnIfMissed: false);

      await tester.pump(); // Starts asynchronous execution

      expect(rpcCallCount, 1);
      final inFlightOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(inFlightOps, hasLength(1));
      expect(inFlightOps.first.operationType, 'receive');

      completer.complete(
        _mockJsonResponse({
          'id': testTransferId,
          'status': 'received',
          'units_credited': 5,
          'total_shipped': 5,
          'total_received': 5,
        }, 200, http.Request('POST', Uri.parse('https://test.supabase.co/rest/v1/rpc/receive_stock_transfer'))),
      );
      await tester.pumpAndSettle();

      expect(rpcCallCount, 1);
      final allOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(allOps, hasLength(1));
      expect(allOps.first.status, 'confirmed_posted');
      expect(find.textContaining('completed successfully'), findsOneWidget);
    });

    testWidgets('ACT-09: TransferOrderDetailView rapid cancel confirmation taps before rebuild spawn exactly 1 RPC and 1 durable intent', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final completer = Completer<http.Response>();
      int rpcCallCount = 0;

      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/cancel_stock_transfer')) {
          rpcCallCount++;
          return completer.future;
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'draft',
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cancelBtn = find.text('Cancel Draft');
      await tester.ensureVisible(cancelBtn);
      await tester.tap(cancelBtn);
      await tester.pumpAndSettle();

      final dialogConfirm = find.widgetWithText(ElevatedButton, 'Cancel Transfer');
      expect(dialogConfirm, findsOneWidget);

      // Genuine concurrency: invoke repeatedly before rebuild
      await tester.tap(dialogConfirm);
      await tester.tap(dialogConfirm, warnIfMissed: false);
      await tester.tap(dialogConfirm, warnIfMissed: false);

      await tester.pump(); // Starts asynchronous execution

      expect(rpcCallCount, 1);
      final inFlightOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(inFlightOps, hasLength(1));
      expect(inFlightOps.first.operationType, 'cancel');

      completer.complete(
        _mockJsonResponse({
          'id': testTransferId,
          'status': 'cancelled',
          'message': 'Draft transfer cancelled successfully',
        }, 200, http.Request('POST', Uri.parse('https://test.supabase.co/rest/v1/rpc/cancel_stock_transfer'))),
      );
      await tester.pumpAndSettle();

      expect(rpcCallCount, 1);
      final allOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(allOps, hasLength(1));
      expect(allOps.first.status, 'confirmed_posted');
      expect(find.textContaining('Draft transfer $testTransferId was cancelled'), findsOneWidget);
    });

    // --------------------------------------------------------------------------
    // 5. Discrepancy Resolution & Audited Stock Recovery UI Verification
    // --------------------------------------------------------------------------
    testWidgets('ACT-10a: Discrepancy resolution button is enabled when permitted and disabled when forbidden', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      // 1. Permitted: Owner has transfers.manage
      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'in_transit',
              hasDiscrepancy: true,
              discrepancyResolved: false,
              initialItems: items,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final resolveBtn = find.byKey(const Key('resolve-discrepancy-button'));
      expect(resolveBtn, findsOneWidget);
      final btnWidget = tester.widget<ElevatedButton>(resolveBtn);
      expect(btnWidget.onPressed, isNotNull, reason: 'Permitted user must have enabled Resolve Discrepancy button');

      // 2. Forbidden: Permissions revoked
      AuthorizationService.instance.setPermissionsForTesting(isOwner: false, permissions: <String>{});

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'in_transit',
              hasDiscrepancy: true,
              discrepancyResolved: false,
              initialItems: items,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final resolveBtnForbidden = find.byKey(const Key('resolve-discrepancy-button'));
      expect(resolveBtnForbidden, findsOneWidget);
      final btnWidgetForbidden = tester.widget<ElevatedButton>(resolveBtnForbidden);
      expect(btnWidgetForbidden.onPressed, isNull, reason: 'Forbidden user must have disabled Resolve Discrepancy button');
    });

    testWidgets('ACT-10b: Stock recovery button is enabled when permitted and disabled when forbidden', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      // 1. Permitted: Owner has transfers.manage
      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
      TransfersRepository.setTestingTransferDetails({
        'id': testTransferId,
        'transfer_number': 'TRF-TEST-001',
        'business_id': testBizId,
        'status': 'received',
        'source_location_id': testSourceLocationId,
        'destination_location_id': testDestinationLocationId,
        'notes': 'Test transfer details',
        'has_discrepancy': true,
        'discrepancy_resolved': true,
        'discrepancy_resolved_at': DateTime.now().toIso8601String(),
        'discrepancy_resolved_by': testUserId,
        'discrepancy_resolution_notes': 'Transit loss formalized; 2 units missing',
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
        'source': {'id': testSourceLocationId, 'name': 'Central Warehouse'},
        'dest': {'id': testDestinationLocationId, 'name': 'Flagship Store'},
        'lines': [
          {
            'id': testLineId,
            'transfer_id': testTransferId,
            'variant_id': 'variant-001',
            'product_name': 'Silk Trench Coat',
            'sku': 'SLK-TRN-01',
            'quantity': 5,
            'received_quantity': 3,
            'recovered_quantity': 0,
          },
        ],
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
              initialItems: items,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final recoverBtn = find.byKey(const Key('recover-stock-button'));
      expect(recoverBtn, findsOneWidget);
      final btnWidget = tester.widget<ElevatedButton>(recoverBtn);
      expect(btnWidget.onPressed, isNotNull, reason: 'Permitted user must have enabled Recover Found Stock button');

      // 2. Forbidden: Permissions revoked
      AuthorizationService.instance.setPermissionsForTesting(isOwner: false, permissions: <String>{});

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
              initialItems: items,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final recoverBtnForbidden = find.byKey(const Key('recover-stock-button'));
      expect(recoverBtnForbidden, findsOneWidget);
      final btnWidgetForbidden = tester.widget<ElevatedButton>(recoverBtnForbidden);
      expect(btnWidgetForbidden.onPressed, isNull, reason: 'Forbidden user must have disabled Recover Found Stock button');
    });

    testWidgets('ACT-11a: Discrepancy resolution requires non-empty audit notes before dispatch', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int rpcCallCount = 0;
      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/resolve_transfer_discrepancy')) {
          rpcCallCount++;
        }
        if (request.url.path.contains('stock_transfers')) {
          return _mockTransferDetailsResponse(
            request,
            status: 'in_transit',
            hasDiscrepancy: true,
            discrepancyResolved: false,
          );
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'in_transit',
              hasDiscrepancy: true,
              discrepancyResolved: false,
              initialItems: items,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open dialog
      await tester.tap(find.byKey(const Key('resolve-discrepancy-button')));
      await tester.pumpAndSettle();

      // Tap confirm with empty notes
      final confirmBtn = find.byKey(const Key('resolve-discrepancy-confirm-button'));
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(find.text('Resolution notes are required to resolve a discrepancy.'), findsOneWidget);
      expect(rpcCallCount, 0, reason: 'Empty notes must not dispatch RPC');

      // Tap confirm with whitespace notes
      await tester.enterText(find.byKey(const Key('discrepancy-resolution-notes-input')), '   ');
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(find.text('Resolution notes are required to resolve a discrepancy.'), findsOneWidget);
      expect(rpcCallCount, 0, reason: 'Whitespace notes must not dispatch RPC');
    });

    testWidgets('ACT-11b: Stock recovery validates whole-unit quantity and required notes before dispatch', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int rpcCallCount = 0;
      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/recover_resolved_transfer_stock')) {
          rpcCallCount++;
        }
        if (request.url.path.contains('stock_transfers')) {
          return _mockTransferDetailsResponse(
            request,
            status: 'received',
            hasDiscrepancy: true,
            discrepancyResolved: true,
            discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
          );
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
              initialItems: items,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open recovery dialog
      await tester.tap(find.byKey(const Key('recover-stock-button')));
      await tester.pumpAndSettle();

      final qtyField = find.byKey(const Key('recovery-quantity-input'));
      final notesField = find.byKey(const Key('recovery-notes-input'));
      final confirmBtn = find.byKey(const Key('recovery-confirm-button'));

      // 1. Zero quantity rejection
      await tester.enterText(qtyField, '0');
      await tester.enterText(notesField, 'Found in staging');
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(find.text('Quantity must be a positive whole number between 1 and 2.'), findsOneWidget);
      expect(rpcCallCount, 0);

      // 2. Negative quantity rejection
      await tester.enterText(qtyField, '-1');
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(find.text('Quantity must be a positive whole number between 1 and 2.'), findsOneWidget);
      expect(rpcCallCount, 0);

      // 3. Fractional quantity rejection
      await tester.enterText(qtyField, '1.5');
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(find.text('Quantity must be a positive whole number between 1 and 2.'), findsOneWidget);
      expect(rpcCallCount, 0);

      // 4. Exceeding quantity rejection (remaining is 2)
      await tester.enterText(qtyField, '3');
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(find.text('Quantity must be a positive whole number between 1 and 2.'), findsOneWidget);
      expect(rpcCallCount, 0);

      // 5. Missing notes rejection
      await tester.enterText(qtyField, '1');
      await tester.enterText(notesField, '   ');
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(find.text('Recovery notes are mandatory for audited recovery.'), findsOneWidget);
      expect(rpcCallCount, 0);
    });

    testWidgets('ACT-12a: Discrepancy resolution dialog cancel dismisses without RPC dispatch', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int rpcCallCount = 0;
      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/')) {
          rpcCallCount++;
        }
        if (request.url.path.contains('stock_transfers')) {
          return _mockTransferDetailsResponse(
            request,
            status: 'in_transit',
            hasDiscrepancy: true,
            discrepancyResolved: false,
          );
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'in_transit',
              hasDiscrepancy: true,
              discrepancyResolved: false,
              initialItems: items,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('resolve-discrepancy-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('discrepancy-resolution-notes-input')), findsOneWidget);

      await tester.tap(find.byKey(const Key('resolve-discrepancy-cancel-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('discrepancy-resolution-notes-input')), findsNothing);
      expect(rpcCallCount, 0, reason: 'Cancellation must dispatch zero RPC mutations');
    });

    testWidgets('ACT-12b: Stock recovery dialog cancel dismisses without RPC dispatch', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int rpcCallCount = 0;
      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/')) {
          rpcCallCount++;
        }
        if (request.url.path.contains('stock_transfers')) {
          return _mockTransferDetailsResponse(
            request,
            status: 'received',
            hasDiscrepancy: true,
            discrepancyResolved: true,
            discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
          );
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
              initialItems: items,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('recover-stock-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('recovery-quantity-input')), findsOneWidget);

      await tester.tap(find.byKey(const Key('recovery-cancel-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('recovery-quantity-input')), findsNothing);
      expect(rpcCallCount, 0, reason: 'Cancellation must dispatch zero RPC mutations');
    });

    testWidgets('ACT-13a: Rapid confirmation taps on Discrepancy Resolution dispatch exactly 1 RPC and 1 durable intent', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final completer = Completer<http.Response>();
      int rpcCallCount = 0;

      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/resolve_transfer_discrepancy')) {
          rpcCallCount++;
          return completer.future;
        }
        if (request.url.path.contains('stock_transfers')) {
          return _mockTransferDetailsResponse(
            request,
            status: 'in_transit',
            hasDiscrepancy: true,
            discrepancyResolved: false,
          );
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'in_transit',
              hasDiscrepancy: true,
              discrepancyResolved: false,
              initialItems: items,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('resolve-discrepancy-button')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('discrepancy-resolution-notes-input')),
        'Shortage confirmed with courier, formalizing transit loss',
      );
      await tester.pumpAndSettle();

      final confirmBtn = find.byKey(const Key('resolve-discrepancy-confirm-button'));

      // Concurrency test: repeated clicks before rebuild
      await tester.tap(confirmBtn);
      await tester.tap(confirmBtn, warnIfMissed: false);
      await tester.tap(confirmBtn, warnIfMissed: false);

      await tester.pump(); // Start async dispatch

      expect(rpcCallCount, 1, reason: 'Repeated clicks must dispatch exactly 1 RPC');
      final inFlightOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(inFlightOps, hasLength(1));
      expect(inFlightOps.first.operationType, 'resolve_discrepancy');

      completer.complete(
        _mockJsonResponse({
          'id': testTransferId,
          'status': 'received',
          'discrepancy_resolved': true,
          'idempotent_replay': false,
          'message': 'Transfer discrepancy resolved and transfer closed without duplicate stock deduction',
        }, 200, http.Request('POST', Uri.parse('https://test.supabase.co/rest/v1/rpc/resolve_transfer_discrepancy'))),
      );
      await tester.pumpAndSettle();

      expect(rpcCallCount, 1);
      final allOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(allOps, hasLength(1));
      expect(allOps.first.status, 'confirmed_posted');
      expect(find.textContaining('Transfer discrepancy resolved successfully.'), findsOneWidget);
    });

    testWidgets('ACT-13b: Rapid confirmation taps on Stock Recovery dispatch exactly 1 RPC and 1 durable intent', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final completer = Completer<http.Response>();
      int rpcCallCount = 0;
      String? capturedReqId;

      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/recover_resolved_transfer_stock')) {
          rpcCallCount++;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          capturedReqId = body['p_request_id']?.toString();
          return completer.future;
        }
        if (request.url.path.contains('stock_transfers')) {
          return _mockTransferDetailsResponse(
            request,
            status: 'received',
            hasDiscrepancy: true,
            discrepancyResolved: true,
            discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
          );
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
              initialItems: items,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('recover-stock-button')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('recovery-quantity-input')), '1');
      await tester.enterText(find.byKey(const Key('recovery-notes-input')), 'Found 1 unit in dock inspection');
      await tester.pumpAndSettle();

      final confirmBtn = find.byKey(const Key('recovery-confirm-button'));

      // Concurrency test: repeated clicks before rebuild
      await tester.tap(confirmBtn);
      await tester.tap(confirmBtn, warnIfMissed: false);
      await tester.tap(confirmBtn, warnIfMissed: false);

      await tester.pump(); // Start async dispatch

      expect(rpcCallCount, 1, reason: 'Repeated recovery clicks must dispatch exactly 1 RPC');
      final inFlightOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(inFlightOps, hasLength(1));
      expect(inFlightOps.first.operationType, 'recovery');

      completer.complete(
        _mockJsonResponse({
          'id': testTransferId,
          'line_id': testLineId,
          'request_id': capturedReqId!,
          'recovered_quantity': 1,
          'new_total_accounted': 4,
          'all_accounted': false,
          'idempotent_replay': false,
          'message': 'Resolved stock recovered and credited to destination with audit trail',
        }, 200, http.Request('POST', Uri.parse('https://test.supabase.co/rest/v1/rpc/recover_resolved_transfer_stock'))),
      );
      await tester.pumpAndSettle();

      expect(rpcCallCount, 1);
      final allOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(allOps, hasLength(1));
      expect(allOps.first.status, 'confirmed_posted');
      expect(find.textContaining('Recovered 1 unit(s) credited to destination inventory.'), findsOneWidget);
    });

    testWidgets('ACT-14a: Definite database rejection on discrepancy resolution marks definitely_rejected', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/resolve_transfer_discrepancy')) {
          return _mockJsonResponse({
            'message': 'User does not have permission to manage transfers',
            'code': '42501',
            'details': null,
            'hint': null,
          }, 403, request);
        }
        if (request.url.path.contains('stock_transfers')) {
          return _mockTransferDetailsResponse(
            request,
            status: 'in_transit',
            hasDiscrepancy: true,
            discrepancyResolved: false,
          );
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'in_transit',
              hasDiscrepancy: true,
              discrepancyResolved: false,
              initialItems: items,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('resolve-discrepancy-button')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('discrepancy-resolution-notes-input')),
        'Attempting resolution with revoked permission',
      );
      await tester.tap(find.byKey(const Key('resolve-discrepancy-confirm-button')));
      await tester.pumpAndSettle();

      final allOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(allOps, hasLength(1));
      expect(allOps.first.status, 'definitely_rejected');
      expect(find.textContaining('Discrepancy resolution rejected'), findsOneWidget);
    });

    testWidgets('ACT-14b: Malformed 200 response on recovery marks outcome_uncertain without falsely claiming network drop', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/recover_resolved_transfer_stock')) {
          // Contradictory / malformed payload (wrong transfer ID)
          return _mockJsonResponse({
            'id': '99999999-9999-9999-9999-999999999999',
            'line_id': testLineId,
            'request_id': '00000000-0000-0000-0000-000000000001',
            'recovered_quantity': 1,
          }, 200, request);
        }
        if (request.url.path.contains('stock_transfers')) {
          return _mockTransferDetailsResponse(
            request,
            status: 'received',
            hasDiscrepancy: true,
            discrepancyResolved: true,
            discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
          );
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
              initialItems: items,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('recover-stock-button')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('recovery-quantity-input')), '1');
      await tester.enterText(find.byKey(const Key('recovery-notes-input')), 'Found 1 unit in dock inspection');
      await tester.tap(find.byKey(const Key('recovery-confirm-button')));
      await tester.pumpAndSettle();

      final allOps = PendingTransferOperationStore.instance.getAllOperations();
      expect(allOps, hasLength(1));
      expect(allOps.first.status, 'outcome_uncertain', reason: 'Malformed response must retain outcome uncertainty');

      // Assert error message accurately reflects confirmation failure without falsely claiming network drop
      expect(find.textContaining('Authoritative confirmation failed: response was invalid or contradictory. Outcome is uncertain.'), findsOneWidget);
      expect(find.textContaining('Network drop or timeout'), findsNothing);

      // Reconciliation banner with Check Outcome must be rendered
      expect(find.textContaining('Unresolved Transfer Operation (Outcome Uncertain)'), findsOneWidget);
      expect(find.text('Check Outcome'), findsOneWidget);
    });

    testWidgets('ACT-15: Recovery request UUID is preserved on uncertain outcome, preventing blind retry or replacement UUID', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      TransfersRepository.setTestingTransferDetails(_mockTransferDetailsMap(
        status: 'received',
        hasDiscrepancy: true,
        discrepancyResolved: true,
        discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
      ));

      const preservedReqId = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';

      // Seed an uncertain recovery operation for this transfer and line
      await PendingTransferOperationStore.instance.recordInFlight(
        operationId: preservedReqId,
        businessId: testBizId,
        userId: testUserId,
        transferId: testTransferId,
        operationType: 'recovery',
        lineId: testLineId,
        recoveryRequestId: preservedReqId,
        payload: {
          'quantity': 1,
          'recoveryNotes': 'Initial uncertain recovery',
        },
      );
      await PendingTransferOperationStore.instance.markOutcomeUncertain(
        preservedReqId,
        errorDetails: 'Transport timeout after dispatch',
      );

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
              initialItems: items,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open recovery dialog
      await tester.tap(find.byKey(const Key('recover-stock-button')));
      await tester.pumpAndSettle();

      // Assert the dialog displays the preserved Request UUID
      expect(find.textContaining('Request UUID: $preservedReqId'), findsOneWidget);

      // Assert the warning notice is displayed
      expect(find.textContaining('An unresolved recovery operation already exists for this line with Request ID $preservedReqId. Blind resubmission is blocked; please use Check Outcome to reconcile.'), findsOneWidget);

      // Assert Confirm Recovery button is disabled
      final confirmBtn = tester.widget<ElevatedButton>(find.byKey(const Key('recovery-confirm-button')));
      expect(confirmBtn.onPressed, isNull, reason: 'Confirm button must be disabled to prevent blind retry of uncertain recovery');
    });

    testWidgets('ACT-16: Contradictory recovery responses retain outcome_uncertainty without success message or blind retry', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // --- Subcase A: requested 1, returned 0 on new execution (idempotent_replay: false) -> contradictory -> outcome_uncertain
      int rpcCount = 0;
      final transportA = MockClient((request) async {
        if (request.url.path.contains('rpc/recover_resolved_transfer_stock')) {
          rpcCount++;
          final body = jsonDecode(request.body) as Map;
          return _mockJsonResponse({
            'id': testTransferId,
            'line_id': testLineId,
            'request_id': body['p_request_id'],
            'recovered_quantity': 0, // Contradictory! New execution requested 1, returned 0
            'new_total_accounted': 3,
            'all_accounted': false,
            'idempotent_replay': false,
            'message': 'Stock recovered',
          }, 200, request);
        }
        if (request.url.path.contains('stock_transfers')) {
          return _mockTransferDetailsResponse(
            request,
            status: 'received',
            hasDiscrepancy: true,
            discrepancyResolved: true,
            discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
          );
        }
        return _mockJsonResponse([], 200, request);
      });

      final clientA = _InjectedTransportClient(transport: transportA);
      final repoA = TransfersRepository(client: clientA);

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
              initialItems: items,
              repository: repoA,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('recover-stock-button')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('recovery-quantity-input')), '1');
      await tester.enterText(find.byKey(const Key('recovery-notes-input')), 'Dock inspection test');
      await tester.tap(find.byKey(const Key('recovery-confirm-button')));
      await tester.pumpAndSettle();

      expect(rpcCount, 1);
      final opsA = PendingTransferOperationStore.instance.getAllOperations();
      expect(opsA, hasLength(1));
      expect(opsA.first.status, 'outcome_uncertain', reason: 'Requested 1, returned 0 on new execution must trigger outcome_uncertain');
      expect(find.textContaining('Authoritative confirmation failed: response was invalid or contradictory.'), findsOneWidget);
      expect(find.textContaining('credited to destination inventory'), findsNothing, reason: 'Never display invented credit on contradictory response');

      // --- Subcase B: requested 1, returned 2 -> contradictory -> outcome_uncertain
      PendingTransferOperationStore.clearForTesting();
      rpcCount = 0;
      final transportB = MockClient((request) async {
        if (request.url.path.contains('rpc/recover_resolved_transfer_stock')) {
          rpcCount++;
          final body = jsonDecode(request.body) as Map;
          return _mockJsonResponse({
            'id': testTransferId,
            'line_id': testLineId,
            'request_id': body['p_request_id'],
            'recovered_quantity': 2, // Contradictory! Requested 1, returned 2
            'new_total_accounted': 5,
            'all_accounted': true,
            'idempotent_replay': false,
            'message': 'Stock recovered',
          }, 200, request);
        }
        if (request.url.path.contains('stock_transfers')) {
          return _mockTransferDetailsResponse(
            request,
            status: 'received',
            hasDiscrepancy: true,
            discrepancyResolved: true,
            discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
          );
        }
        return _mockJsonResponse([], 200, request);
      });

      final clientB = _InjectedTransportClient(transport: transportB);
      final repoB = TransfersRepository(client: clientB);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
              initialItems: items,
              repository: repoB,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('recover-stock-button')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('recovery-quantity-input')), '1');
      await tester.enterText(find.byKey(const Key('recovery-notes-input')), 'Dock inspection test 2');
      await tester.tap(find.byKey(const Key('recovery-confirm-button')));
      await tester.pumpAndSettle();

      expect(rpcCount, 1);
      final opsB = PendingTransferOperationStore.instance.getAllOperations();
      expect(opsB, hasLength(1));
      expect(opsB.first.status, 'outcome_uncertain', reason: 'Requested 1, returned 2 on new execution must trigger outcome_uncertain');
      expect(find.textContaining('credited to destination inventory'), findsNothing);

      // --- Subcase C: valid execution (requested 1, returned 1, replay: false) -> confirmed_posted, 1 credited
      PendingTransferOperationStore.clearForTesting();
      rpcCount = 0;
      final transportC = MockClient((request) async {
        if (request.url.path.contains('rpc/recover_resolved_transfer_stock')) {
          rpcCount++;
          final body = jsonDecode(request.body) as Map;
          return _mockJsonResponse({
            'id': testTransferId,
            'line_id': testLineId,
            'request_id': body['p_request_id'],
            'recovered_quantity': 1,
            'new_total_accounted': 4,
            'all_accounted': false,
            'idempotent_replay': false,
            'message': 'Stock recovered',
          }, 200, request);
        }
        if (request.url.path.contains('stock_transfers')) {
          return _mockJsonResponse([
            {
              'id': testTransferId,
              'business_id': testBizId,
              'status': 'received',
              'has_discrepancy': true,
              'discrepancy_resolved': true,
              'discrepancy_resolution_notes': 'Transit loss',
              'lines': [
                {
                  'id': testLineId,
                  'product_name': 'Silk Trench Coat',
                  'sku': 'SLK-TRN-01',
                  'variant_id': 'variant-001',
                  'quantity': 5,
                  'received_quantity': 3,
                  'recovered_quantity': 1,
                }
              ]
            }
          ], 200, request);
        }
        return _mockJsonResponse([], 200, request);
      });

      final clientC = _InjectedTransportClient(transport: transportC);
      final repoC = TransfersRepository(client: clientC);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
              initialItems: items,
              repository: repoC,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('recover-stock-button')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('recovery-quantity-input')), '1');
      await tester.enterText(find.byKey(const Key('recovery-notes-input')), 'Valid recovery test');
      await tester.tap(find.byKey(const Key('recovery-confirm-button')));
      await tester.pumpAndSettle();

      expect(rpcCount, 1);
      final opsC = PendingTransferOperationStore.instance.getAllOperations();
      expect(opsC, hasLength(1));
      expect(opsC.first.status, 'confirmed_posted');
      expect(find.textContaining('Recovered 1 unit(s) credited to destination inventory.'), findsOneWidget);

      // --- Subcase D: valid idempotent replay (requested 1, returned 0, replay: true) -> confirmed_posted, 0 new units
      PendingTransferOperationStore.clearForTesting();
      rpcCount = 0;
      final transportD = MockClient((request) async {
        if (request.url.path.contains('rpc/recover_resolved_transfer_stock')) {
          rpcCount++;
          final body = jsonDecode(request.body) as Map;
          return _mockJsonResponse({
            'id': testTransferId,
            'line_id': testLineId,
            'request_id': body['p_request_id'],
            'recovered_quantity': 0, // Valid replay contract from Migration 070
            'new_total_accounted': 4,
            'all_accounted': false,
            'idempotent_replay': true,
            'message': 'Recovery already processed',
          }, 200, request);
        }
        if (request.url.path.contains('stock_transfers')) {
          return _mockJsonResponse([
            {
              'id': testTransferId,
              'business_id': testBizId,
              'status': 'received',
              'has_discrepancy': true,
              'discrepancy_resolved': true,
              'discrepancy_resolution_notes': 'Transit loss',
              'lines': [
                {
                  'id': testLineId,
                  'product_name': 'Silk Trench Coat',
                  'sku': 'SLK-TRN-01',
                  'variant_id': 'variant-001',
                  'quantity': 5,
                  'received_quantity': 3,
                  'recovered_quantity': 1,
                }
              ]
            }
          ], 200, request);
        }
        return _mockJsonResponse([], 200, request);
      });

      final clientD = _InjectedTransportClient(transport: transportD);
      final repoD = TransfersRepository(client: clientD);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
              initialItems: items,
              repository: repoD,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('recover-stock-button')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('recovery-quantity-input')), '1');
      await tester.enterText(find.byKey(const Key('recovery-notes-input')), 'Replay test');
      await tester.tap(find.byKey(const Key('recovery-confirm-button')));
      await tester.pumpAndSettle();

      expect(rpcCount, 1);
      final opsD = PendingTransferOperationStore.instance.getAllOperations();
      expect(opsD, hasLength(1));
      expect(opsD.first.status, 'confirmed_posted');
      expect(find.textContaining('Audited recovery already processed with identical request ID (0 new units credited).'), findsOneWidget);
      expect(find.textContaining('Recovered 1 unit(s) credited'), findsNothing);
    });

    testWidgets('ACT-17: Detail loading safety across independent tenant, actor, and location context changes', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // --- Part A: Tenant context change during in-flight detail loading ---
      Completer<http.Response> completerA = Completer<http.Response>();
      final transportA = MockClient((request) async {
        if (request.url.path.contains('stock_transfers')) {
          return completerA.future;
        }
        return _mockJsonResponse([], 200, request);
      });

      final repoA = TransfersRepository(client: _InjectedTransportClient(transport: transportA));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'in_transit',
              repository: repoA,
            ),
          ),
        ),
      );
      await tester.pump(); // Start detail loading

      // Change tenant context while read is in-flight!
      CurrentBusinessService.instance.setCurrentBusinessId('00000000-0000-0000-0000-000000000099');

      completerA.complete(
        _mockJsonResponse([
          {
            'id': testTransferId,
            'business_id': testBizId,
            'status': 'in_transit',
            'lines': [
              {
                'id': testLineId,
                'product_name': 'Stale Tenant Product',
                'sku': 'STL-01',
                'variant_id': 'v-01',
                'quantity': 10,
                'received_quantity': 0,
                'recovered_quantity': 0,
              }
            ]
          }
        ], 200, http.Request('GET', Uri.parse('https://test.supabase.co/rest/v1/stock_transfers'))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Stale Tenant Product'), findsNothing, reason: 'Stale detail response across tenant change must be discarded');

      // --- Part B: Actor context change during in-flight detail loading ---
      CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
      Completer<http.Response> completerB = Completer<http.Response>();
      final transportB = MockClient((request) async {
        if (request.url.path.contains('stock_transfers')) {
          return completerB.future;
        }
        return _mockJsonResponse([], 200, request);
      });

      final repoB = TransfersRepository(client: _InjectedTransportClient(transport: transportB));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              key: const Key('detail-actor-test'),
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'in_transit',
              repository: repoB,
            ),
          ),
        ),
      );
      await tester.pump(); // Start detail loading

      // Change authenticated actor while read is in-flight!
      AuthService.instance.setAuthenticatedForTesting(
        user: User(
          id: 'user-00000000-0000-4000-8000-000000000099',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: DateTime.now().toIso8601String(),
        ),
        session: null,
      );

      completerB.complete(
        _mockJsonResponse([
          {
            'id': testTransferId,
            'business_id': testBizId,
            'status': 'in_transit',
            'lines': [
              {
                'id': testLineId,
                'product_name': 'Stale Actor Product',
                'sku': 'STL-02',
                'variant_id': 'v-02',
                'quantity': 10,
                'received_quantity': 0,
                'recovered_quantity': 0,
              }
            ]
          }
        ], 200, http.Request('GET', Uri.parse('https://test.supabase.co/rest/v1/stock_transfers'))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Stale Actor Product'), findsNothing, reason: 'Stale detail response across actor change must be discarded');

      // Restore actor
      AuthService.instance.setAuthenticatedForTesting(
        user: User(
          id: testUserId,
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: DateTime.now().toIso8601String(),
        ),
        session: null,
      );

      // --- Part C: Location context change during in-flight detail loading ---
      Completer<http.Response> completerC = Completer<http.Response>();
      int reqCountC = 0;
      final transportC = MockClient((request) async {
        if (request.url.path.contains('stock_transfers')) {
          reqCountC++;
          if (reqCountC == 1) {
            return completerC.future;
          }
        }
        return _mockJsonResponse([], 200, request);
      });

      final repoC = TransfersRepository(client: _InjectedTransportClient(transport: transportC));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              key: const Key('detail-location-test'),
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'in_transit',
              repository: repoC,
            ),
          ),
        ),
      );
      await tester.pump(); // Start detail loading

      // Change location generation while read is in-flight!
      CurrentBusinessService.instance.setCurrentLocationId('location-00000000-0000-0000-0000-000000000099');

      completerC.complete(
        _mockJsonResponse([
          {
            'id': testTransferId,
            'business_id': testBizId,
            'status': 'in_transit',
            'lines': [
              {
                'id': testLineId,
                'product_name': 'Stale Location Product',
                'sku': 'STL-03',
                'variant_id': 'v-03',
                'quantity': 10,
                'received_quantity': 0,
                'recovered_quantity': 0,
              }
            ]
          }
        ], 200, http.Request('GET', Uri.parse('https://test.supabase.co/rest/v1/stock_transfers'))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Stale Location Product'), findsNothing, reason: 'Stale detail response across location change must be discarded');

      // Restore location
      CurrentBusinessService.instance.setCurrentLocationId(testDestinationLocationId);
    });

    testWidgets('ACT-18: Discrepancy and recovery dialogs abort without mutation dispatch if tenant, actor, or location context changes while open', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      bool isPart2 = false;
      int rpcCount = 0;
      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/')) {
          rpcCount++;
        }
        if (request.url.path.contains('stock_transfers')) {
          return _mockTransferDetailsResponse(
            request,
            status: isPart2 ? 'received' : 'in_transit',
            hasDiscrepancy: true,
            discrepancyResolved: isPart2,
            discrepancyResolutionNotes: isPart2 ? 'Transit loss formalized; 2 units missing' : null,
          );
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      // Part 1: Discrepancy Dialog context change
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              key: const Key('act-18-discrepancy-view'),
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'in_transit',
              hasDiscrepancy: true,
              discrepancyResolved: false,
              initialItems: items,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('resolve-discrepancy-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('discrepancy-resolution-notes-input')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('discrepancy-resolution-notes-input')), 'Audit notes');

      // Change business while dialog is open!
      CurrentBusinessService.instance.setCurrentBusinessId('00000000-0000-0000-0000-000000000099');

      await tester.tap(find.byKey(const Key('resolve-discrepancy-confirm-button')));
      await tester.pumpAndSettle();

      // Dialog should have closed safely with 0 RPCs dispatched
      expect(rpcCount, 0, reason: 'Context change while discrepancy dialog is open must abort with 0 RPCs');
      expect(find.byKey(const Key('discrepancy-resolution-notes-input')), findsNothing);

      // Restore business and location for Part 2
      CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
      CurrentBusinessService.instance.setCurrentLocationId(testDestinationLocationId);
      CurrentBusinessService.instance.setCurrentInventoryLocationId(testDestinationLocationId);
      isPart2 = true;

      // Part 2: Recovery Dialog context change
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              key: const Key('act-18-recovery-view'),
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
              initialItems: items,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('recover-stock-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recovery-quantity-input')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('recovery-quantity-input')), '1');
      await tester.enterText(find.byKey(const Key('recovery-notes-input')), 'Notes');

      // Change actor while recovery dialog is open!
      AuthService.instance.setAuthenticatedForTesting(
        user: User(
          id: 'user-00000000-0000-4000-8000-000000000099',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: DateTime.now().toIso8601String(),
        ),
        session: null,
      );

      await tester.tap(find.byKey(const Key('recovery-confirm-button')));
      await tester.pumpAndSettle();

      // Dialog should have closed safely with 0 RPCs dispatched
      expect(rpcCount, 0, reason: 'Actor change while recovery dialog is open must abort with 0 RPCs');
      expect(find.byKey(const Key('recovery-quantity-input')), findsNothing);

      // Restore actor and location for subsequent tests
      AuthService.instance.setAuthenticatedForTesting(
        user: User(
          id: testUserId,
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: DateTime.now().toIso8601String(),
        ),
        session: null,
      );
      CurrentBusinessService.instance.setCurrentLocationId(testDestinationLocationId);
      CurrentBusinessService.instance.setCurrentInventoryLocationId(testDestinationLocationId);
    });

    testWidgets('ACT-19: Authoritative location eligibility and independent read verification with zero mutation requests', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sourceLoc = testSourceLocationId;
      final destLoc = testDestinationLocationId;
      const otherLoc = '33333333-0000-0000-0000-000000000003';

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      TransfersRepository.setTestingTransferDetails(_mockTransferDetailsMap(
        sourceLocationId: sourceLoc,
        destinationLocationId: destLoc,
        status: 'in_transit',
        hasDiscrepancy: true,
        discrepancyResolved: false,
      ));

      // -----------------------------------------------------------------------
      // 1. Selecting an unassigned target location does not grant access.
      // -----------------------------------------------------------------------
      // User has role with locationScope: 'selected', assigned strictly to 'otherLoc'
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        permissions: {'transfers.manage'},
        locationScope: 'selected',
        assignedLocationIds: {otherLoc},
      );
      // User selects target destination in UI display selection / filter
      CurrentBusinessService.instance.setCurrentLocationId(destLoc);
      CurrentBusinessService.instance.setCurrentInventoryLocationId(destLoc);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              key: const Key('view-req1-unassigned-selection-resolution'),
              transferId: testTransferId,
              sourceLocationId: sourceLoc,
              destinationLocationId: destLoc,
              status: 'in_transit',
              hasDiscrepancy: true,
              discrepancyResolved: false,
              initialItems: items,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final discBtnReq1 = tester.widget<ElevatedButton>(find.byKey(const Key('resolve-discrepancy-button')));
      expect(discBtnReq1.onPressed, isNull, reason: 'Selecting an unassigned target location in display must not grant resolution access');
      expect(find.byKey(const Key('discrepancy-disabled-reason')), findsOneWidget);
      expect(find.textContaining('your role is not assigned'), findsOneWidget);

      // Same check for stock recovery
      TransfersRepository.setTestingTransferDetails(_mockTransferDetailsMap(
        sourceLocationId: sourceLoc,
        destinationLocationId: destLoc,
        status: 'received',
        hasDiscrepancy: true,
        discrepancyResolved: true,
        discrepancyResolutionNotes: 'Shortage noted',
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              key: const Key('view-req1-unassigned-selection-recovery'),
              transferId: testTransferId,
              sourceLocationId: sourceLoc,
              destinationLocationId: destLoc,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Shortage noted',
              initialItems: items,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final recBtnReq1 = tester.widget<ElevatedButton>(find.byKey(const Key('recover-stock-button')));
      expect(recBtnReq1.onPressed, isNull, reason: 'Selecting an unassigned target location in display must not grant recovery access');
      expect(find.byKey(const Key('recovery-disabled-reason')), findsOneWidget);
      expect(find.textContaining('your role is not assigned'), findsOneWidget);
      expect(PendingTransferOperationStore.instance.getAllOperations(), isEmpty, reason: 'Denied state must produce zero mutation requests');

      // -----------------------------------------------------------------------
      // 2. An assigned user retains correct eligibility independently of display filters.
      // -----------------------------------------------------------------------
      // User is assigned to destination location
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        permissions: {'transfers.manage'},
        locationScope: 'selected',
        assignedLocationIds: {destLoc},
      );
      // Display filter is set to "All Locations" or unrelated 'otherLoc'
      CurrentBusinessService.instance.setCurrentLocationId('all');
      CurrentBusinessService.instance.setCurrentInventoryLocationId('all');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              key: const Key('view-req2-assigned-with-all-filter-recovery'),
              transferId: testTransferId,
              sourceLocationId: sourceLoc,
              destinationLocationId: destLoc,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Shortage noted',
              initialItems: items,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final recBtnReq2 = tester.widget<ElevatedButton>(find.byKey(const Key('recover-stock-button')));
      expect(recBtnReq2.onPressed, isNotNull, reason: 'Assigned user retains recovery eligibility independently of "all" display filter');

      // Also verify when display selection is 'otherLoc'
      CurrentBusinessService.instance.setCurrentLocationId(otherLoc);
      CurrentBusinessService.instance.setCurrentInventoryLocationId(otherLoc);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              key: const Key('view-req2-assigned-with-other-filter-recovery'),
              transferId: testTransferId,
              sourceLocationId: sourceLoc,
              destinationLocationId: destLoc,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Shortage noted',
              initialItems: items,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final recBtnReq2Other = tester.widget<ElevatedButton>(find.byKey(const Key('recover-stock-button')));
      expect(recBtnReq2Other.onPressed, isNotNull, reason: 'Assigned user retains recovery eligibility independently of display selection');

      // -----------------------------------------------------------------------
      // 3. A legitimate all-location role follows the established authorization contract.
      // -----------------------------------------------------------------------
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        permissions: {'transfers.manage'},
        locationScope: 'all',
      );
      CurrentBusinessService.instance.setCurrentLocationId('all');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              key: const Key('view-req3-all-location-role-recovery'),
              transferId: testTransferId,
              sourceLocationId: sourceLoc,
              destinationLocationId: destLoc,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Shortage noted',
              initialItems: items,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final recBtnReq3 = tester.widget<ElevatedButton>(find.byKey(const Key('recover-stock-button')));
      expect(recBtnReq3.onPressed, isNotNull, reason: 'Legitimate all-location role has access across all locations independently of filter');

      // -----------------------------------------------------------------------
      // 4. initialItems plus pending/failed/inaccessible authoritative reads cannot enable mutation.
      // -----------------------------------------------------------------------
      // Subcase 4A: Authoritative read fails / record inaccessible (backend returns empty)
      final transportFailing = MockClient((request) async {
        if (request.url.path.contains('stock_transfers')) {
          return _mockJsonResponse([], 200, request);
        }
        return _mockJsonResponse([], 200, request);
      });
      final repoFailing = TransfersRepository(client: _InjectedTransportClient(transport: transportFailing));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              key: const Key('view-req4-initial-items-with-failed-read'),
              transferId: testTransferId,
              sourceLocationId: sourceLoc,
              destinationLocationId: destLoc,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Shortage noted',
              initialItems: items, // Cached initialItems supplied
              repository: repoFailing,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final recBtnReq4 = tester.widget<ElevatedButton>(find.byKey(const Key('recover-stock-button')));
      expect(recBtnReq4.onPressed, isNull, reason: 'initialItems with failed/inaccessible authoritative read must not enable stock recovery');
      expect(find.byKey(const Key('recovery-disabled-reason')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('recovery-disabled-reason'))).data, contains('Transfer details missing or inaccessible in current tenant.'));

      // Subcase 4B: Authoritative read returns cross-tenant transfer record
      final transportCrossTenant = MockClient((request) async {
        if (request.url.path.contains('stock_transfers')) {
          return _mockTransferDetailsResponse(
            request,
            businessId: 'competitor-business-0000-0000-000000000099',
            status: 'received',
            hasDiscrepancy: true,
            discrepancyResolved: true,
          );
        }
        return _mockJsonResponse([], 200, request);
      });
      final repoCrossTenant = TransfersRepository(client: _InjectedTransportClient(transport: transportCrossTenant));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              key: const Key('view-req4-cross-tenant-read'),
              transferId: testTransferId,
              sourceLocationId: sourceLoc,
              destinationLocationId: destLoc,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Shortage noted',
              initialItems: items,
              repository: repoCrossTenant,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final recBtnReq4B = tester.widget<ElevatedButton>(find.byKey(const Key('recover-stock-button')));
      expect(recBtnReq4B.onPressed, isNull, reason: 'Cross-tenant authoritative read must not enable stock recovery');
      expect(find.byKey(const Key('recovery-disabled-reason')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('recovery-disabled-reason'))).data, contains('Transfer details missing or inaccessible in current tenant.'));
      expect(PendingTransferOperationStore.instance.getAllOperations(), isEmpty, reason: 'Denied state must produce zero mutation requests');

      // -----------------------------------------------------------------------
      // 5. Valid current evidence enables the appropriate action.
      // -----------------------------------------------------------------------
      TransfersRepository.setTestingTransferDetails(_mockTransferDetailsMap(
        sourceLocationId: sourceLoc,
        destinationLocationId: destLoc,
        status: 'received',
        hasDiscrepancy: true,
        discrepancyResolved: true,
        discrepancyResolutionNotes: 'Shortage noted',
      ));
      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
      CurrentBusinessService.instance.setCurrentLocationId(destLoc);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              key: const Key('view-req5-valid-current-evidence'),
              transferId: testTransferId,
              sourceLocationId: sourceLoc,
              destinationLocationId: destLoc,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Shortage noted',
              initialItems: items,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final recBtnReq5 = tester.widget<ElevatedButton>(find.byKey(const Key('recover-stock-button')));
      expect(recBtnReq5.onPressed, isNotNull, reason: 'Valid current evidence must enable the appropriate action');

      // Restore owner permissions and location
      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
      CurrentBusinessService.instance.setCurrentLocationId(testDestinationLocationId);
      CurrentBusinessService.instance.setCurrentInventoryLocationId(testDestinationLocationId);
    });

    testWidgets('ACT-20: Parent widget disposal during pending discrepancy resolution and stock recovery completes safely with valid matching responses', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      // --- Part A: Discrepancy Resolution Disposal with valid matching response ---
      final completerA = Completer<http.Response>();
      final transportA = MockClient((request) async {
        if (request.url.path.contains('rpc/resolve_transfer_discrepancy')) {
          return completerA.future;
        }
        if (request.url.path.contains('stock_transfers')) {
          return _mockTransferDetailsResponse(
            request,
            status: 'in_transit',
            hasDiscrepancy: true,
            discrepancyResolved: false,
          );
        }
        return _mockJsonResponse([], 200, request);
      });

      final repoA = TransfersRepository(client: _InjectedTransportClient(transport: transportA));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'in_transit',
              hasDiscrepancy: true,
              discrepancyResolved: false,
              initialItems: items,
              repository: repoA,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('resolve-discrepancy-button')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('discrepancy-resolution-notes-input')), 'Audit loss approved');
      await tester.tap(find.byKey(const Key('resolve-discrepancy-confirm-button')));
      await tester.pump(); // In-flight

      // Dispose parent view
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('Navigated away A'))));

      // Complete RPC with valid matching response
      completerA.complete(
        _mockJsonResponse({
          'id': testTransferId,
          'status': 'received',
          'discrepancy_resolved': true,
          'idempotent_replay': false,
          'message': 'Transfer discrepancy resolved and transfer closed without duplicate stock deduction',
        }, 200, http.Request('POST', Uri.parse('https://test.supabase.co/rest/v1/rpc/resolve_transfer_discrepancy'))),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull, reason: 'Parent disposal during pending discrepancy resolution must not throw unmounted setState error');

      // --- Part B: Stock Recovery Disposal with captured request UUID ---
      PendingTransferOperationStore.clearForTesting();
      final completerB = Completer<http.Response>();
      String? capturedReqId;

      final transportB = MockClient((request) async {
        if (request.url.path.contains('rpc/recover_resolved_transfer_stock')) {
          final body = jsonDecode(request.body) as Map;
          capturedReqId = body['p_request_id'] as String?;
          return completerB.future;
        }
        if (request.url.path.contains('stock_transfers')) {
          return _mockTransferDetailsResponse(
            request,
            status: 'received',
            hasDiscrepancy: true,
            discrepancyResolved: true,
            discrepancyResolutionNotes: 'Shortage',
          );
        }
        return _mockJsonResponse([], 200, request);
      });

      final repoB = TransfersRepository(client: _InjectedTransportClient(transport: transportB));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Shortage',
              initialItems: items,
              repository: repoB,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('recover-stock-button')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('recovery-quantity-input')), '1');
      await tester.enterText(find.byKey(const Key('recovery-notes-input')), 'Found');
      await tester.tap(find.byKey(const Key('recovery-confirm-button')));
      await tester.pump(); // In-flight

      // Dispose parent view
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('Navigated away B'))));

      // Complete delayed response using the actual captured request UUID so recovery confirmation succeeds
      expect(capturedReqId, isNotNull);
      completerB.complete(
        _mockJsonResponse({
          'id': testTransferId,
          'line_id': testLineId,
          'request_id': capturedReqId,
          'recovered_quantity': 1,
          'new_total_accounted': 4,
          'all_accounted': false,
          'idempotent_replay': false,
          'message': 'Resolved stock recovered and credited to destination with audit trail',
        }, 200, http.Request('POST', Uri.parse('https://test.supabase.co/rest/v1/rpc/recover_resolved_transfer_stock'))),
      );
      await tester.pumpAndSettle();

      // No unmounted setState error should be thrown
      expect(tester.takeException(), isNull, reason: 'Parent disposal during pending recovery must not throw unmounted setState error');
      final ops = PendingTransferOperationStore.instance.getAllOperations();
      expect(ops, hasLength(1));
      expect(ops.first.status, 'confirmed_posted', reason: 'Durable recovery operation must be successfully marked confirmed_posted');
    });

    testWidgets('ACT-21: Two recoverable lines in recovery dialog: switching to uncertain line disables confirm; switching back re-enables; no UUID collision', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const lineAId = '22222222-2222-2222-2222-222222222222';
      const lineBId = '33333333-3333-3333-3333-333333333333';
      const lineBReqId = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';

      TransfersRepository.setTestingTransferDetails(_mockTransferDetailsMap(
        status: 'received',
        hasDiscrepancy: true,
        discrepancyResolved: true,
        discrepancyResolutionNotes: 'Shortage on both items',
        lines: [
          {
            'id': lineAId,
            'transfer_id': testTransferId,
            'variant_id': 'variant-001',
            'product_name': 'Silk Trench Coat',
            'sku': 'SLK-TRN-01',
            'quantity': 5,
            'received_quantity': 3,
            'recovered_quantity': 0,
          },
          {
            'id': lineBId,
            'transfer_id': testTransferId,
            'variant_id': 'variant-002',
            'product_name': 'Cashmere Scarf',
            'sku': 'CSH-SCF-02',
            'quantity': 10,
            'received_quantity': 7,
            'recovered_quantity': 0,
          },
        ],
      ));

      // Seed an outcome_uncertain operation for Line B
      await PendingTransferOperationStore.instance.recordInFlight(
        operationId: lineBReqId,
        businessId: testBizId,
        userId: testUserId,
        transferId: testTransferId,
        operationType: 'recovery',
        lineId: lineBId,
        recoveryRequestId: lineBReqId,
        payload: {
          'quantity': 2,
          'recoveryNotes': 'Uncertain recovery on line B',
        },
      );
      await PendingTransferOperationStore.instance.markOutcomeUncertain(
        lineBReqId,
        errorDetails: 'Timeout on line B',
      );

      final items = [
        TransferOrderItemData(
          lineId: lineAId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
        TransferOrderItemData(
          lineId: lineBId,
          name: 'Cashmere Scarf',
          sku: 'CSH-SCF-02',
          variant: 'variant-002',
          requestedQty: 10,
          sentQty: 10,
          receivedQty: 7,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Shortage on both items',
              initialItems: items,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('recover-stock-button')));
      await tester.pumpAndSettle();

      // Line A is selected by default: confirm button is enabled, no uncertain warning
      expect(find.textContaining('An unresolved recovery operation already exists'), findsNothing);
      final confirmBtnA = tester.widget<ElevatedButton>(find.byKey(const Key('recovery-confirm-button')));
      expect(confirmBtnA.onPressed, isNotNull, reason: 'Line A has no unresolved operation; confirm button enabled');

      // Capture Line A's generated request UUID
      final reqIdTextFinderA = find.textContaining('Request UUID: ');
      expect(reqIdTextFinderA, findsOneWidget);
      final reqIdTextA = (tester.widget(reqIdTextFinderA) as Text).data!;
      expect(reqIdTextA, isNot(contains(lineBReqId)));

      // Switch dropdown to Line B
      await tester.tap(find.byKey(const Key('recovery-line-select')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Cashmere Scarf').last);
      await tester.pumpAndSettle();

      // Line B is selected: preserved UUID must match lineBReqId, warning notice must appear, confirm disabled
      expect(find.textContaining('Request UUID: $lineBReqId'), findsOneWidget);
      expect(find.textContaining('An unresolved recovery operation already exists for this line with Request ID $lineBReqId.'), findsOneWidget);
      final confirmBtnB = tester.widget<ElevatedButton>(find.byKey(const Key('recovery-confirm-button')));
      expect(confirmBtnB.onPressed, isNull, reason: 'Line B has uncertain operation; confirm button must be disabled');

      // Preserved payload was pre-filled
      final qtyInput = tester.widget<TextField>(find.byKey(const Key('recovery-quantity-input')));
      expect(qtyInput.controller?.text, '2');
      expect(find.text('Uncertain recovery on line B'), findsOneWidget);

      // Switch dropdown BACK to Line A
      await tester.tap(find.byKey(const Key('recovery-line-select')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Silk Trench Coat').last);
      await tester.pumpAndSettle();

      // Line A warning disappears, confirm button is re-enabled, and Line A request UUID is preserved (not corrupted by Line B)
      expect(find.textContaining('An unresolved recovery operation already exists'), findsNothing);
      final confirmBtnARe = tester.widget<ElevatedButton>(find.byKey(const Key('recovery-confirm-button')));
      expect(confirmBtnARe.onPressed, isNotNull, reason: 'Switching back to Line A must re-enable confirm button');
      expect(find.text(reqIdTextA), findsOneWidget, reason: 'Line A request UUID must remain stable and not contaminated by Line B');
    });

    testWidgets('ACT-22: Authoritative refresh updates remaining shortage after confirmed recovery', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      bool recovered = false;
      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/recover_resolved_transfer_stock')) {
          recovered = true;
          final body = jsonDecode(request.body) as Map;
          return _mockJsonResponse({
            'id': testTransferId,
            'line_id': testLineId,
            'request_id': body['p_request_id'],
            'recovered_quantity': 1,
            'new_total_accounted': 4,
            'all_accounted': false,
            'idempotent_replay': false,
            'message': 'Stock recovered',
          }, 200, request);
        }
        if (request.url.path.contains('stock_transfers')) {
          // Authoritative detail read
          return _mockJsonResponse([
            {
              'id': testTransferId,
              'business_id': testBizId,
              'status': 'received',
              'has_discrepancy': true,
              'discrepancy_resolved': true,
              'discrepancy_resolution_notes': 'Formalized shortage',
              'lines': [
                {
                  'id': testLineId,
                  'product_name': 'Silk Trench Coat',
                  'sku': 'SLK-TRN-01',
                  'variant_id': 'variant-001',
                  'quantity': 5,
                  'received_quantity': 3,
                  'recovered_quantity': recovered ? 1 : 0,
                }
              ]
            }
          ], 200, request);
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Formalized shortage',
              initialItems: items,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify initial shortage is 2
      expect(find.textContaining('Recoverable transit loss: 2 unit(s)'), findsOneWidget);
      expect(find.textContaining('Sent: 5 | Received: 3 | Recovered: 0 | Remaining: 2'), findsOneWidget);

      await tester.tap(find.byKey(const Key('recover-stock-button')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('recovery-quantity-input')), '1');
      await tester.enterText(find.byKey(const Key('recovery-notes-input')), 'Found 1 coat in storage room');
      await tester.tap(find.byKey(const Key('recovery-confirm-button')));
      await tester.pumpAndSettle();

      // Assert authoritative refresh updated the remaining shortage from 2 to 1
      expect(find.textContaining('Recoverable transit loss: 1 unit(s)'), findsOneWidget);
      expect(find.textContaining('Sent: 5 | Received: 3 | Recovered: 1 | Remaining: 1'), findsOneWidget);
    });

    testWidgets('ACT-23: Context change while post-confirmation refresh is pending suppresses success feedback and stale data, prevents repeated mutations, and preserves confirmed durable journal state', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      PendingTransferOperationStore.clearForTesting();
      int rpcCount = 0;
      final refreshCompleter = Completer<http.Response>();

      bool isInitialLoad = true;
      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/recover_resolved_transfer_stock')) {
          rpcCount++;
          final body = jsonDecode(request.body) as Map;
          return _mockJsonResponse({
            'id': testTransferId,
            'line_id': testLineId,
            'request_id': body['p_request_id'],
            'recovered_quantity': 1,
            'new_total_accounted': 4,
            'all_accounted': false,
            'idempotent_replay': false,
            'message': 'Resolved stock recovered',
          }, 200, request);
        }
        if (request.url.path.contains('stock_transfers')) {
          if (isInitialLoad) {
            isInitialLoad = false;
            return _mockTransferDetailsResponse(
              request,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
            );
          }
          // Hold the post-confirmation refresh in-flight
          return refreshCompleter.future;
        }
        return _mockJsonResponse([], 200, request);
      });

      final client = _InjectedTransportClient(transport: transport);
      final repo = TransfersRepository(client: client);

      final items = [
        TransferOrderItemData(
          lineId: testLineId,
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          variant: 'variant-001',
          requestedQty: 5,
          sentQty: 5,
          receivedQty: 3,
          recoveredQty: 0,
          status: 'Partially Received',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: testTransferId,
              sourceLocationId: testSourceLocationId,
              destinationLocationId: testDestinationLocationId,
              status: 'received',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              discrepancyResolutionNotes: 'Transit loss formalized; 2 units missing',
              initialItems: items,
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('recover-stock-button')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('recovery-quantity-input')), '1');
      await tester.enterText(find.byKey(const Key('recovery-notes-input')), 'Dock inspection test');
      await tester.tap(find.byKey(const Key('recovery-confirm-button')));
      await tester.pump(); // RPC completes, post-confirmation _loadTransferDetails is now awaiting!

      // Verify the mutation ran and journal was marked confirmed
      expect(rpcCount, 1);
      final ops = PendingTransferOperationStore.instance.getAllOperations();
      expect(ops, hasLength(1));
      expect(ops.first.status, 'confirmed_posted');

      // Change tenant context while post-confirmation refresh is pending!
      CurrentBusinessService.instance.setCurrentBusinessId('00000000-0000-0000-0000-000000000099');

      // Now complete the delayed detail refresh
      refreshCompleter.complete(
        _mockJsonResponse([
          {
            'id': testTransferId,
            'business_id': testBizId,
            'status': 'received',
            'has_discrepancy': true,
            'discrepancy_resolved': true,
            'lines': [
              {
                'id': testLineId,
                'product_name': 'Silk Trench Coat',
                'sku': 'SLK-TRN-01',
                'variant_id': 'variant-001',
                'quantity': 5,
                'received_quantity': 3,
                'recovered_quantity': 1,
              }
            ]
          }
        ], 200, http.Request('GET', Uri.parse('https://test.supabase.co/rest/v1/stock_transfers'))),
      );
      await tester.pumpAndSettle();

      // 1. Success feedback must NOT be published in the new context
      expect(find.textContaining('credited to destination inventory'), findsNothing,
          reason: 'Stale success toast must be suppressed when context changes across refresh boundary');
      expect(find.textContaining('resolved successfully'), findsNothing);

      // 2. Stale items must NOT be published in the new context
      expect(find.text('Silk Trench Coat'), findsNothing,
          reason: 'Stale items from prior tenant must not be retained');

      // 3. Durable journal must remain confirmed_posted (not reclassified or retried)
      final opsAfter = PendingTransferOperationStore.instance.getAllOperations();
      expect(opsAfter, hasLength(1));
      expect(opsAfter.first.status, 'confirmed_posted');
      expect(rpcCount, 1, reason: 'Zero repeated mutations on context shift');

      // Restore business
      CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
    });
  });
}
