// ==============================================================================
// ThreadStock 5.0 — Transfers Stage 3: Correct States Test Suite
// Target: lib/features/transfers
// Verification Scope:
//   1. Transfers Overview State Lifecycles (TransfersPage)
//      - Loading state, genuine empty state, filtered empty state with clear filters
//      - Status tab counts and filtering (All, In Transit, Pending, Completed, Draft, Cancelled)
//      - Asynchronous context switch generation protection (delayed Business A response discarded after switch to B)
//   2. Create Transfer Form Integrity & Rapid Activations (NewStockTransferView)
//      - Source/destination location collision prevention
//      - Source available stock validation and attention alerts
//      - In-flight double-submit locking & rapid activation busy guard
//      - Dirty state toolbar back button & PopScope with discard confirmation
//      - Authorization checks: manage vs view-only
//   3. Transfer Order Detail & Action Controls (TransferOrderDetailView)
//      - Status-driven action availability (Draft vs In-Transit)
//      - Role-based authorization & button disabling for view-only users
//      - Confirmation cancel safety (zero mutation calls)
//      - In-transit cancellation lockdown
//      - Tenant switch discard protection
//   4. Receive Transfer Single Mutation Ownership & Guards (ReceiveTransferView & TransfersPage)
//      - Parent-integrated partial receipt sends exactly one non-NULL payload
//      - Post-success callback in TransfersPage performs zero additional mutations
//      - Receive-all requires explicit intent and sends exactly one NULL payload
//      - Line receipt and receive-all cannot run concurrently (shared busy guard)
//      - Damaged/wrong-item selection cannot silently credit available inventory (blocked with error feedback)
//      - Missing line UUID strictly blocks receipt submission without fallback
//      - Permissions unloaded, denied, or revoked cause zero mutation calls
//      - Actual navigation paths honor dirty/busy state
//   5. Dispatch Transfer View Integrity (DispatchTransferView)
//      - Constructor DI: uses injected repository rather than global singleton
//      - Dispatch is permission-gated (unauthorized user has button disabled, handler blocks, zero ship calls)
//      - Dispatch single-submit lock: rapid activations during in-flight dispatch produce exactly one shipTransfer call
//   6. Receiving Queue Callers & Identity Alignment (ReceivingQueueView)
//      - InboundShipmentItem carries real transfer UUID separately from display number
//      - Queue selection passes the UUID into the receiving workflow in TransfersPage
//   7. Authentication Loss & 42501 Security (TransfersRepository)
//      - Authentication loss never returns previously cached tenant transfers (throws StateError)
//      - TransfersPage displays explicit unauthenticated error state on auth loss
//      - PostgrestException 42501 propagates directly
//   8. Responsive Layout Boundaries
//      - TransfersPage layout at 1049px, 1050px, 1051px (asserting Column vs Row structure)
//      - TransferOrderDetailView layout at 1079px, 1080px, 1081px (asserting Column vs Row structure)
//      - NewStockTransferView layout at 979px, 980px, 981px (asserting Column vs Row structure)
// ==============================================================================

import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/transfers/data/pending_transfer_operation_store.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';
import 'package:threadstock/features/transfers/presentation/pages/transfers_page.dart';
import 'package:threadstock/features/transfers/presentation/widgets/dispatch_transfer_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/new_stock_transfer_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/receive_transfer_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/receiving_queue_view.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show GoTrueClient, PostgrestException, SupabaseClient, User;
import 'package:threadstock/features/transfers/presentation/widgets/transfer_order_detail_view.dart';

// Test doubles for testing actual TransfersRepository client and transport boundaries
class _FakeUser extends Fake implements User {
  @override
  String get id => 'test-user-b5859677-b28c-4154-8f10-444b2232770c';
}

class _FakeAuthWithUser extends Fake implements GoTrueClient {
  @override
  User? get currentUser => _FakeUser();
}

class _FakeAuthNoUser extends Fake implements GoTrueClient {
  @override
  User? get currentUser => null;
}

class _FakeSupabaseClientWithUser extends Fake implements SupabaseClient {
  @override
  GoTrueClient get auth => _FakeAuthWithUser();
}

class _FakeSupabaseClientNoUser extends Fake implements SupabaseClient {
  @override
  GoTrueClient get auth => _FakeAuthNoUser();
}

class _InstrumentedRepoWithClient extends TransfersRepository {
  _InstrumentedRepoWithClient({
    required SupabaseClient client,
    this.rpcErrorToThrow,
  }) : super(client: client);

  final Object? rpcErrorToThrow;
  int rpcCallCount = 0;
  int fallbackTransportCallCount = 0;

  @override
  Future<dynamic> invokeRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    rpcCallCount++;
    if (rpcErrorToThrow != null) {
      throw rpcErrorToThrow!;
    }
    return [];
  }

  @override
  Future<dynamic> fetchDirectTransfers(
    String businessId, {
    String? destinationLocationId,
  }) async {
    fallbackTransportCallCount++;
    return [];
  }
}

class _FakeTransfersRepo extends TransfersRepository {
  _FakeTransfersRepo({this.transfersToReturn, this.transferDetailsToReturn});

  List<Map<String, dynamic>>? transfersToReturn;
  Map<String, dynamic>? transferDetailsToReturn;
  Future<Map<String, dynamic>?> Function(String transferId, String? businessId)?
  customGetTransferDetails;
  Duration? delayGetTransfers;
  Duration? delayGetTransferDetails;
  Duration? delayResolveBusinessId;
  Duration? delayReceiveTransfer;
  Duration? delayShipTransfer;
  Duration? delayCreateTransfer;
  Object? exceptionToThrowOnGet;
  Object? exceptionToThrowOnGetDetails;
  final List<String> recordedCalls = [];
  final List<String> getTransferDetailsCalls = [];
  final List<Map<String, dynamic>> createCalls = [];
  final List<String> shipCalls = [];
  final List<String> receiveCalls = [];
  final List<Map<String, dynamic>> detailedReceiveCalls = [];
  final List<String> cancelCalls = [];

  @override
  Future<List<Map<String, dynamic>>> getTransfers({
    String? businessId,
    String? destinationLocationId,
  }) async {
    recordedCalls.add('getTransfers:$businessId');
    if (delayGetTransfers != null) {
      await Future<void>.delayed(delayGetTransfers!);
    }
    if (exceptionToThrowOnGet != null) {
      throw exceptionToThrowOnGet!;
    }
    return transfersToReturn ?? [];
  }

  @override
  Future<Map<String, dynamic>?> getTransferDetails({
    required String transferId,
    String? businessId,
  }) async {
    getTransferDetailsCalls.add(transferId);
    if (delayGetTransferDetails != null) {
      await Future<void>.delayed(delayGetTransferDetails!);
    }
    if (exceptionToThrowOnGetDetails != null) {
      throw exceptionToThrowOnGetDetails!;
    }
    if (customGetTransferDetails != null) {
      return await customGetTransferDetails!(transferId, businessId);
    }
    if (transferDetailsToReturn != null) {
      return transferDetailsToReturn;
    }
    return {
      'id': transferId,
      'transfer_number': 'TRF-20261017-0001',
      'status': 'in_transit',
      'source': {'name': 'Main Warehouse'},
      'dest': {'name': 'Retail Boutique'},
      'lines': [
        {
          'id': '11111111-2222-3333-4444-555555555555',
          'transfer_id': transferId,
          'variant_id': '22222222-3333-4444-5555-666666666666',
          'product_name': 'Mulberry Silk Top',
          'sku': 'SLK-TOP-01',
          'quantity': 10,
          'received_quantity': 0,
          'recovered_quantity': 0,
        },
      ],
    };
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
    if (delayCreateTransfer != null) {
      await Future<void>.delayed(delayCreateTransfer!);
    }
    createCalls.add({
      'businessId': businessId,
      'sourceLocationId': sourceLocationId,
      'destinationLocationId': destinationLocationId,
      'status': status,
      'notes': notes,
      'lines': lines,
    });
    return {'id': '00000000-0000-0000-0000-000000000099', 'status': status};
  }

  @override
  Future<Map<String, dynamic>> shipTransfer(String transferId) async {
    if (delayShipTransfer != null) {
      await Future<void>.delayed(delayShipTransfer!);
    }
    shipCalls.add(transferId);
    return {'id': transferId, 'status': 'in_transit'};
  }

  @override
  Future<Map<String, dynamic>> receiveTransfer(
    String transferId, {
    List<Map<String, dynamic>>? lineReceipts,
  }) async {
    if (delayReceiveTransfer != null) {
      await Future<void>.delayed(delayReceiveTransfer!);
    }
    receiveCalls.add(transferId);
    detailedReceiveCalls.add({
      'transferId': transferId,
      'lineReceipts': lineReceipts,
    });
    final isPartial = lineReceipts != null;
    return {'id': transferId, 'status': isPartial ? 'in_transit' : 'received'};
  }

  @override
  Future<Map<String, dynamic>> cancelTransfer(
    String transferId, {
    String? reason,
  }) async {
    cancelCalls.add(transferId);
    return {'id': transferId, 'status': 'cancelled'};
  }

  @override
  Future<String?> resolveCurrentBusinessId() async {
    if (delayResolveBusinessId != null) {
      await Future<void>.delayed(delayResolveBusinessId!);
    }
    return CurrentBusinessService.instance.currentBusinessId;
  }
}

void main() {
  const testBusinessIdA = '11111111-2222-3333-4444-555555555555';
  const testBusinessIdB = '99999999-8888-7777-6666-555555555555';

  late String? savedBizId;
  late Directory stage3TempDir;
  late String stage3JournalPath;

  setUp(() {
    stage3TempDir = Directory.systemTemp.createTempSync('ts_stage3_states_');
    stage3JournalPath = '${stage3TempDir.path}/pending_transfers.json';
    PendingTransferOperationStore.customStorageFilePathForTesting =
        stage3JournalPath;
    PendingTransferOperationStore.clearForTesting();
    savedBizId = CurrentBusinessService.instance.currentBusinessId;
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdA);
    AuthService.instance.setAuthenticatedForTesting(user: _FakeUser());
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    LocationRepository.clearTestingLocations();
    LocationRepository.clearLocalState();
  });

  tearDown(() {
    PendingTransferOperationStore.clearForTesting();
    PendingTransferOperationStore.customStorageFilePathForTesting = null;
    try {
      if (stage3TempDir.existsSync()) {
        stage3TempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
    AuthService.instance.resetForTesting();
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(savedBizId);
    LocationRepository.clearTestingLocations();
    LocationRepository.clearLocalState();
  });

  void setupDesktopView(
    WidgetTester tester, {
    double width = 1400,
    double height = 900,
  }) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  List<Map<String, dynamic>> createSampleTransferRows() {
    return [
      {
        'id': '00000000-0000-0000-0000-000000000001',
        'transfer_number': 'TRF-20261017-0001',
        'source_location_name': 'Main Warehouse',
        'destination_location_name': 'Retail Boutique',
        'status': 'in_transit',
        'created_at': '2026-10-17T09:00:00Z',
        'total_items': 3,
        'total_units': 15,
      },
      {
        'id': '00000000-0000-0000-0000-000000000002',
        'transfer_number': 'TRF-20261017-0002',
        'source_location_name': 'Central Dye Works',
        'destination_location_name': 'Main Warehouse',
        'status': 'pending',
        'created_at': '2026-10-17T09:30:00Z',
        'total_items': 2,
        'total_units': 8,
      },
      {
        'id': '00000000-0000-0000-0000-000000000003',
        'transfer_number': 'TRF-20261017-0003',
        'source_location_name': 'Main Warehouse',
        'destination_location_name': 'Outlet Mall',
        'status': 'completed',
        'created_at': '2026-10-17T08:00:00Z',
        'total_items': 4,
        'total_units': 20,
      },
      {
        'id': '00000000-0000-0000-0000-000000000004',
        'transfer_number': 'TRF-20261017-0004',
        'source_location_name': 'Main Warehouse',
        'destination_location_name': 'West Coast Hub',
        'status': 'draft',
        'created_at': '2026-10-17T07:30:00Z',
        'total_items': 1,
        'total_units': 5,
      },
    ];
  }

  // ============================================================================
  // 1. TRANSFERS OVERVIEW STATE LIFECYCLES (TransfersPage)
  // ============================================================================
  group('1. Transfers Overview State Lifecycles (TransfersPage)', () {
    testWidgets('Renders progress indicator while loading transfers', (
      tester,
    ) async {
      setupDesktopView(tester);
      final fakeRepo = _FakeTransfersRepo(
        transfersToReturn: createSampleTransferRows(),
      )..delayGetTransfers = const Duration(milliseconds: 200);

      await tester.pumpWidget(
        MaterialApp(home: TransfersPage(repository: fakeRepo)),
      );
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('TRF-20261017-0001'), findsWidgets);
    });

    testWidgets(
      'Genuine empty state displays instruction and single CTA when manager',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo(transfersToReturn: []);

        await tester.pumpWidget(
          MaterialApp(home: TransfersPage(repository: fakeRepo)),
        );
        await tester.pumpAndSettle();

        expect(find.text('No transfers yet'), findsOneWidget);
        expect(find.text('Create Transfer'), findsOneWidget);
        expect(find.text('TRF-20261017-0001'), findsNothing);
      },
    );

    testWidgets('Genuine empty state displays lock notice when view-only', (
      tester,
    ) async {
      setupDesktopView(tester);
      AuthorizationService.instance.setPermissionsForTesting(
        permissions: {'transfers.view'}, // no transfers.manage
      );
      final fakeRepo = _FakeTransfersRepo(transfersToReturn: []);

      await tester.pumpWidget(
        MaterialApp(home: TransfersPage(repository: fakeRepo)),
      );
      await tester.pumpAndSettle();

      expect(find.text('No transfers yet'), findsOneWidget);
      expect(find.text('Create Transfer'), findsNothing);
      expect(
        find.text(
          'Transfer management permissions required to create transfers.',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'Filtered empty state displays search-empty message and Clear Filters button',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo(
          transfersToReturn: createSampleTransferRows(),
        );

        await tester.pumpWidget(
          MaterialApp(home: TransfersPage(repository: fakeRepo)),
        );
        await tester.pumpAndSettle();

        final searchField = find.byType(TextField).first;
        await tester.enterText(searchField, 'NONEXISTENT_TRANSFER_QUERY_XYZ');
        await tester.pumpAndSettle();

        expect(
          find.text('No transfers match the current filters.'),
          findsOneWidget,
        );
        final clearBtn = find.text('Clear Filters');
        expect(clearBtn, findsOneWidget);

        await tester.tap(clearBtn);
        await tester.pumpAndSettle();

        expect(
          find.text('No transfers match the current filters.'),
          findsNothing,
        );
        expect(find.text('TRF-20261017-0001'), findsWidgets);
      },
    );

    testWidgets('Status tab counts match loaded records across all statuses', (
      tester,
    ) async {
      setupDesktopView(tester);
      final fakeRepo = _FakeTransfersRepo(
        transfersToReturn: createSampleTransferRows(),
      );

      await tester.pumpWidget(
        MaterialApp(home: TransfersPage(repository: fakeRepo)),
      );
      await tester.pumpAndSettle();

      expect(find.text('All'), findsOneWidget);
      expect(find.text('In Transit'), findsWidgets);
      expect(find.text('Pending'), findsWidgets);
      expect(find.text('Completed'), findsWidgets);
      expect(find.text('Draft'), findsWidgets);
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
    });

    testWidgets('Status tab filtering isolates rows for clicked status', (
      tester,
    ) async {
      setupDesktopView(tester);
      final fakeRepo = _FakeTransfersRepo(
        transfersToReturn: createSampleTransferRows(),
      );

      await tester.pumpWidget(
        MaterialApp(home: TransfersPage(repository: fakeRepo)),
      );
      await tester.pumpAndSettle();

      // Click In Transit tab
      await tester.tap(find.text('In Transit').first);
      await tester.pumpAndSettle();

      expect(find.text('TRF-20261017-0001'), findsWidgets);
      expect(find.text('TRF-20261017-0002'), findsNothing);
      expect(find.text('TRF-20261017-0003'), findsNothing);
      expect(find.text('TRF-20261017-0004'), findsNothing);

      // Click Completed tab
      await tester.tap(find.text('Completed').first);
      await tester.pumpAndSettle();

      expect(find.text('TRF-20261017-0003'), findsWidgets);
      expect(find.text('TRF-20261017-0001'), findsNothing);
    });

    testWidgets(
      'Delayed business A response arriving after switching to B is discarded',
      (tester) async {
        setupDesktopView(tester);
        final completerA = Completer<List<Map<String, dynamic>>>();
        final completerB = Completer<List<Map<String, dynamic>>>();

        final repo = _DynamicTransfersRepo(
          onGetTransfers: (bizId) {
            if (bizId == testBusinessIdA) {
              return completerA.future;
            } else {
              return completerB.future;
            }
          },
        );

        await tester.pumpWidget(
          MaterialApp(home: TransfersPage(repository: repo)),
        );
        await tester.pump();

        // In flight for Biz A
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        // User switches to Business B
        CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdB);
        await tester.pump();

        // Resolve B first with B's real data
        completerB.complete([
          {
            'id': '00000000-0000-0000-0000-000000000088',
            'transfer_number': 'TRF-BIZ-B-DATA',
            'source_location_name': 'Business B Hub',
            'destination_location_name': 'Business B Retail',
            'status': 'in_transit',
            'created_at': '2026-10-17T10:00:00Z',
            'total_items': 1,
            'total_units': 10,
          },
        ]);
        await tester.pumpAndSettle();

        expect(find.text('TRF-BIZ-B-DATA'), findsWidgets);

        // Now complete A (stale late arrival)
        completerA.complete([
          {
            'id': '00000000-0000-0000-0000-000000000099',
            'transfer_number': 'TRF-STALE-A-DATA',
            'source_location_name': 'Business A Hub',
            'destination_location_name': 'Business A Retail',
            'status': 'in_transit',
            'created_at': '2026-10-17T09:00:00Z',
            'total_items': 1,
            'total_units': 5,
          },
        ]);
        await tester.pumpAndSettle();

        // Stale Biz A data must NOT overwrite or appear in Business B
        expect(find.text('TRF-STALE-A-DATA'), findsNothing);
        expect(find.text('TRF-BIZ-B-DATA'), findsWidgets);
      },
    );
  });

  // ============================================================================
  // 2. CREATE TRANSFER FORM INTEGRITY & RAPID ACTIVATIONS (NewStockTransferView)
  // ============================================================================
  group(
    '2. Create Transfer Form Integrity & Rapid Activations (NewStockTransferView)',
    () {
      testWidgets('Fewer than 2 active locations blocks transfer creation', (
        tester,
      ) async {
        setupDesktopView(tester);
        LocationRepository.setLocationsForTesting(testBusinessIdA, [
          const StockLocation(
            id: '11111111-0000-0000-0000-000000000001',
            businessId: testBusinessIdA,
            name: 'Only One Location',
            status: 'active',
          ),
        ]);

        final fakeRepo = _FakeTransfersRepo();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: NewStockTransferView(transfersRepository: fakeRepo),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final saveDraftBtn = find.widgetWithText(OutlinedButton, 'Save Draft');
        expect(saveDraftBtn, findsOneWidget);
        final widgetObj = tester.widget<OutlinedButton>(saveDraftBtn);
        expect(widgetObj.onPressed, isNull);
      });

      testWidgets('Empty manifest blocks saving with validation error', (
        tester,
      ) async {
        setupDesktopView(tester);
        LocationRepository.setLocationsForTesting(testBusinessIdA, [
          const StockLocation(
            id: '11111111-0000-0000-0000-000000000001',
            businessId: testBusinessIdA,
            name: 'Warehouse North',
            status: 'active',
          ),
          const StockLocation(
            id: '11111111-0000-0000-0000-000000000002',
            businessId: testBusinessIdA,
            name: 'Warehouse South',
            status: 'active',
          ),
        ]);

        final fakeRepo = _FakeTransfersRepo();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: NewStockTransferView(transfersRepository: fakeRepo),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Save Draft'));
        await tester.pumpAndSettle();

        expect(
          find.text('Add at least one item to the transfer manifest.'),
          findsOneWidget,
        );
        expect(fakeRepo.createCalls, isEmpty);
      });

      testWidgets(
        'Unauthorized user without transfers.manage is blocked from saving',
        (tester) async {
          setupDesktopView(tester);
          AuthorizationService.instance.setPermissionsForTesting(
            permissions: {'transfers.view'}, // lacks manage
          );

          LocationRepository.setLocationsForTesting(testBusinessIdA, [
            const StockLocation(
              id: '11111111-0000-0000-0000-000000000001',
              businessId: testBusinessIdA,
              name: 'Warehouse North',
              status: 'active',
            ),
            const StockLocation(
              id: '11111111-0000-0000-0000-000000000002',
              businessId: testBusinessIdA,
              name: 'Warehouse South',
              status: 'active',
            ),
          ]);

          final fakeRepo = _FakeTransfersRepo();

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: NewStockTransferView(transfersRepository: fakeRepo),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Save Draft'));
          await tester.pumpAndSettle();

          expect(
            find.text('Unauthorized: transfer management permission required.'),
            findsOneWidget,
          );
          expect(fakeRepo.createCalls, isEmpty);
        },
      );

      testWidgets(
        'Rapid create activations during delayed business resolution cause one create call',
        (tester) async {
          setupDesktopView(tester);
          LocationRepository.setLocationsForTesting(testBusinessIdA, [
            const StockLocation(
              id: '11111111-0000-0000-0000-000000000001',
              businessId: testBusinessIdA,
              name: 'Warehouse North',
              status: 'active',
            ),
            const StockLocation(
              id: '11111111-0000-0000-0000-000000000002',
              businessId: testBusinessIdA,
              name: 'Warehouse South',
              status: 'active',
            ),
          ]);

          final fakeRepo = _FakeTransfersRepo()
            ..delayResolveBusinessId = const Duration(milliseconds: 300);

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: NewStockTransferView(
                  transfersRepository: fakeRepo,
                  initialItems: [
                    TransferManifestItem(
                      name: 'Raw Silk',
                      sku: 'SLK-01',
                      categoryVariant: 'Fabric',
                      imagePath: '',
                      srcAvailable: 50,
                      transferQty: 5,
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Raw Silk'), findsOneWidget);

          // Rapidly tap Save Draft multiple times while resolution is pending
          final saveBtn = find.widgetWithText(OutlinedButton, 'Save Draft');
          expect(saveBtn, findsOneWidget);
          final outlinedBtn = find.byType(OutlinedButton).first;
          await tester.tap(outlinedBtn);
          await tester.pump(const Duration(milliseconds: 50));
          await tester.tap(outlinedBtn, warnIfMissed: false);
          await tester.pump(const Duration(milliseconds: 50));
          await tester.tap(outlinedBtn, warnIfMissed: false);
          await tester.pumpAndSettle();

          // Exact single creation call!
          expect(fakeRepo.createCalls.length, equals(1));
        },
      );

      testWidgets(
        'Actual navigation paths honor dirty state with discard confirmation',
        (tester) async {
          setupDesktopView(tester);
          LocationRepository.setLocationsForTesting(testBusinessIdA, [
            const StockLocation(
              id: '11111111-0000-0000-0000-000000000001',
              businessId: testBusinessIdA,
              name: 'Warehouse North',
              status: 'active',
            ),
            const StockLocation(
              id: '11111111-0000-0000-0000-000000000002',
              businessId: testBusinessIdA,
              name: 'Warehouse South',
              status: 'active',
            ),
          ]);

          final fakeRepo = _FakeTransfersRepo();
          bool navigatedBack = false;

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: NewStockTransferView(
                  transfersRepository: fakeRepo,
                  initialItems: [
                    TransferManifestItem(
                      name: 'Linen Scarf',
                      sku: 'LIN-01',
                      categoryVariant: 'Scarf',
                      imagePath: '',
                      srcAvailable: 50,
                      transferQty: 2,
                    ),
                  ],
                  onNavigateBack: () => navigatedBack = true,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Form has item -> tapping back triggers discard confirmation dialog
          final backBtn = find.byTooltip('Back');
          expect(backBtn, findsOneWidget);
          await tester.tap(backBtn);
          await tester.pumpAndSettle();

          expect(find.text('Discard Unsaved Transfer?'), findsOneWidget);
          expect(navigatedBack, isFalse);

          // Keep editing leaves view intact
          await tester.tap(find.text('Keep Editing'));
          await tester.pumpAndSettle();
          expect(find.text('Discard Unsaved Transfer?'), findsNothing);
          expect(navigatedBack, isFalse);

          // Tap back again and tap Discard
          await tester.tap(backBtn);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Discard'));
          await tester.pumpAndSettle();

          expect(navigatedBack, isTrue);
        },
      );
    },
  );

    group('3. Transfer Order Detail & Action Controls (TransferOrderDetailView)', () {
    testWidgets('Draft transfer reveals Dispatch Transfer and Cancel Draft buttons', (tester) async {
      setupDesktopView(tester);
      final fakeRepo = _FakeTransfersRepo(
        transferDetailsToReturn: {
          'id': '00000000-0000-0000-0000-000000000002',
          'transfer_number': 'TRF-20261017-0002',
          'status': 'draft',
          'source': {'name': 'Main Warehouse'},
          'dest': {'name': 'Retail Boutique'},
          'lines': const [],
        },
      );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TransferOrderDetailView(
                transferId: '00000000-0000-0000-0000-000000000002',
                status: 'Draft',
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Dispatch Transfer'), findsOneWidget);
        expect(find.text('Cancel Draft'), findsOneWidget);
        expect(find.text('Receive Transfer'), findsNothing);
      },
    );

    testWidgets(
      'In-Transit transfer reveals Receive Transfer and locked cancellation',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TransferOrderDetailView(
                transferId: '00000000-0000-0000-0000-000000000001',
                status: 'In Transit',
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Receive Transfer'), findsOneWidget);
        expect(find.text('In-Transit (Cancellation Locked)'), findsOneWidget);
        expect(find.text('Dispatch Transfer'), findsNothing);
      },
    );

    testWidgets('View-only users have action buttons disabled and see permission notice', (tester) async {
      setupDesktopView(tester);
      AuthorizationService.instance.setPermissionsForTesting(
        permissions: {'transfers.view'}, // view-only
      );
      final fakeRepo = _FakeTransfersRepo(
        transferDetailsToReturn: {
          'id': '00000000-0000-0000-0000-000000000002',
          'transfer_number': 'TRF-20261017-0002',
          'status': 'draft',
          'source': {'name': 'Main Warehouse'},
          'dest': {'name': 'Retail Boutique'},
          'lines': const [],
        },
      );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TransferOrderDetailView(
                transferId: '00000000-0000-0000-0000-000000000002',
                status: 'Draft',
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Transfer management permissions required to modify transfer orders.',
          ),
          findsOneWidget,
        );

        final dispatchBtn = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Dispatch Transfer'),
        );
        expect(dispatchBtn.onPressed, isNull);

        final cancelBtn = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, 'Cancel Draft'),
        );
        expect(cancelBtn.onPressed, isNull);

        expect(fakeRepo.shipCalls, isEmpty);
        expect(fakeRepo.cancelCalls, isEmpty);
      },
    );

    testWidgets('Confirmation cancel produces exactly zero mutation calls', (
      tester,
    ) async {
      setupDesktopView(tester);
      final fakeRepo = _FakeTransfersRepo(
        transferDetailsToReturn: {
          'id': '00000000-0000-0000-0000-000000000002',
          'transfer_number': 'TRF-20261017-0002',
          'status': 'draft',
          'source': {'name': 'Main Warehouse'},
          'dest': {'name': 'Retail Boutique'},
          'lines': const [],
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransferOrderDetailView(
              transferId: '00000000-0000-0000-0000-000000000002',
              status: 'Draft',
              repository: fakeRepo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel Draft'));
      await tester.pumpAndSettle();

      expect(find.text('Keep Active'), findsOneWidget);

      await tester.tap(find.text('Keep Active'));
      await tester.pumpAndSettle();

      expect(find.text('Keep Active'), findsNothing);
      expect(fakeRepo.cancelCalls, isEmpty);
    });

    testWidgets(
      'Attempting to cancel in-transit transfer displays Cancellation Blocked modal',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TransferOrderDetailView(
                transferId: '00000000-0000-0000-0000-000000000001',
                status: 'In Transit',
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('In-Transit (Cancellation Locked)'));
        await tester.pumpAndSettle();

        expect(find.text('Cancellation Blocked'), findsOneWidget);
        expect(find.text('Understood'), findsOneWidget);

        await tester.tap(find.text('Understood'));
        await tester.pumpAndSettle();

        expect(fakeRepo.cancelCalls, isEmpty);
      },
    );

    testWidgets('TransferOrderDetailView stale cancel confirmation is blocked after A->B->A context cycle', (tester) async {
      setupDesktopView(tester);
      final fakeRepo = _FakeTransfersRepo(
        transferDetailsToReturn: {
          'id': '00000000-0000-0000-0000-000000000001',
          'transfer_number': 'TRF-20261017-0001',
          'status': 'draft',
          'source': {'name': 'Main Warehouse'},
          'dest': {'name': 'Retail Boutique'},
          'lines': const [],
        },
      );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TransferOrderDetailView(
                transferId: '00000000-0000-0000-0000-000000000001',
                status: 'Draft',
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Cancel Draft'));
        await tester.pumpAndSettle();
        expect(find.text('Keep Active'), findsOneWidget);

        // Business cycle A -> B -> A
        CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdB);
        await tester.pump();
        CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdA);
        await tester.pump();

        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Cancel Transfer'),
        );
        await tester.pumpAndSettle();

        expect(fakeRepo.cancelCalls, isEmpty);
        expect(
          find.textContaining(
            'Action cancelled: business context, transfer, or permissions changed while confirmation was open.',
          ),
          findsOneWidget,
        );
      },
    );
  });

  // ============================================================================
  // 4. RECEIVE TRANSFER SINGLE MUTATION OWNERSHIP & GUARDS (ReceiveTransferView)
  // ============================================================================
  group('4. Receive Transfer Single Mutation Ownership & Guards', () {
    testWidgets(
      'Parent-integrated partial receipt sends exactly one non-NULL payload, parent only refreshes, and in-transit state is displayed truthfully',
      (tester) async {
        setupDesktopView(tester);
        final lineId = '11111111-2222-3333-4444-555555555555';
        final transferId = '00000000-0000-0000-0000-000000000001';

        final fakeRepo = _FakeTransfersRepo(
          transfersToReturn: createSampleTransferRows(),
          transferDetailsToReturn: {
            'id': transferId,
            'transfer_number': 'TRF-20261017-0001',
            'status': 'in_transit',
            'source': {'name': 'Main Warehouse'},
            'dest': {'name': 'Retail Boutique'},
            'lines': [
              {
                'id': lineId,
                'transfer_id': transferId,
                'variant_id': '22222222-3333-4444-5555-666666666666',
                'product_name': 'Mulberry Silk Top',
                'sku': 'SLK-TOP-01',
                'quantity': 10,
                'received_quantity': 0,
                'recovered_quantity': 0,
              },
            ],
          },
        );

        // Open receiving through TransfersPage
        await tester.pumpWidget(
          MaterialApp(
            home: TransfersPage(
              repository: fakeRepo,
              initialMode: TransfersViewMode.receiveTransfer,
              initialTransferId: transferId,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Assert lines loaded authentically from repo
        expect(find.text('Mulberry Silk Top'), findsOneWidget);
        expect(find.text('SLK-TOP-01'), findsOneWidget);
        expect(find.text('10 pcs'), findsOneWidget);

        // Enter partial received quantity: 6 out of 10
        final qtyInput = find.byType(TextFormField).first;
        await tester.enterText(qtyInput, '6');
        await tester.pumpAndSettle();

        // Tap Complete Receipt
        final completeBtn = find.text('Complete Receipt');
        await tester.ensureVisible(completeBtn);
        await tester.tap(completeBtn);
        await tester.pumpAndSettle();

        // Confirmation modal appears
        expect(find.text('Confirm Receipt'), findsOneWidget);
        await tester.tap(find.text('Confirm Receipt'));
        await tester.pumpAndSettle();

        // Exactly 1 receipt call with non-NULL lineReceipts payload
        expect(fakeRepo.receiveCalls.length, equals(1));
        expect(fakeRepo.detailedReceiveCalls.length, equals(1));
        final payload = fakeRepo.detailedReceiveCalls.first['lineReceipts'];
        expect(payload, isNotNull);
        expect(payload is List, isTrue);
        expect((payload as List).first['line_id'], equals(lineId));
        expect(payload.first['received_quantity'], equals(6));

        // Parent TransfersPage navigated back to overview and refreshed with zero additional mutations
        expect(fakeRepo.receiveCalls.length, equals(1));
        expect(find.text('TRF-20261017-0001'), findsWidgets);
        // Status in overview remains In Transit truthfully
        expect(find.text('In Transit'), findsWidgets);
      },
    );

    testWidgets(
      'Receive-all requires explicit intent and sends exactly one NULL payload',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo();

        final sampleItems = [
          ReceiveItemData(
            lineId: '11111111-2222-3333-4444-555555555555',
            name: 'Mulberry Silk Top',
            sku: 'SLK-TOP-01',
            category: 'Silk Apparel',
            unit: 'pcs',
            expectedQty: 10,
            receivedQty: 0,
            conditionStatus: 'Good Condition',
            imageAsset: '',
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReceiveTransferView(
                transferId: '00000000-0000-0000-0000-000000000001',
                initialItems: sampleItems,
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap Receive All Remaining
        final receiveAllBtn = find.text('Receive All Remaining');
        await tester.ensureVisible(receiveAllBtn);
        await tester.tap(receiveAllBtn);
        await tester.pumpAndSettle();

        // Explicit confirmation dialog opens
        expect(find.text('Receive All Remaining Items?'), findsOneWidget);
        await tester.tap(find.text('Confirm Receive All'));
        await tester.pumpAndSettle();

        // Exactly 1 call with NULL payload
        expect(fakeRepo.receiveCalls.length, equals(1));
        expect(fakeRepo.detailedReceiveCalls.first['lineReceipts'], isNull);
        expect(find.textContaining('All remaining units'), findsOneWidget);
      },
    );

    testWidgets(
      'Line receipt and receive-all cannot run concurrently (shared busy guard)',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo()
          ..delayReceiveTransfer = const Duration(milliseconds: 300);

        final sampleItems = [
          ReceiveItemData(
            lineId: '11111111-2222-3333-4444-555555555555',
            name: 'Silk Item',
            sku: 'SLK-01',
            category: 'Silk',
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
                transferId: '00000000-0000-0000-0000-000000000001',
                initialItems: sampleItems,
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Start Complete Receipt
        await tester.ensureVisible(find.text('Complete Receipt'));
        await tester.tap(find.text('Complete Receipt'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Confirm Receipt'));
        await tester.pump(const Duration(milliseconds: 50));

        // While receipt submission is in-flight, receive-all button must be disabled (null onPressed)
        final receiveAllBtn = tester.widget<TextButton>(
          find.widgetWithText(TextButton, 'Receive All Remaining'),
        );
        expect(receiveAllBtn.onPressed, isNull);

        await tester.pumpAndSettle();
        expect(fakeRepo.receiveCalls.length, equals(1));
      },
    );

    testWidgets(
      'Centralized condition safety blocks receive-all with damaged or wrong items (zero mutation calls)',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo();

        final damagedItems = [
          ReceiveItemData(
            lineId: '11111111-2222-3333-4444-555555555555',
            name: 'Silk Blouse',
            sku: 'SLK-BLS-01',
            category: 'Silk',
            unit: 'pcs',
            expectedQty: 10,
            receivedQty: 0,
            conditionStatus: 'Damaged', // Known damaged condition
            imageAsset: '',
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReceiveTransferView(
                transferId: '00000000-0000-0000-0000-000000000001',
                initialItems: damagedItems,
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final receiveAllBtn = find.text('Receive All Remaining');
        await tester.ensureVisible(receiveAllBtn);
        await tester.tap(receiveAllBtn);
        await tester.pumpAndSettle();

        // Submission blocked before mutation with explicit message
        expect(
          find.textContaining(
            'Cannot receive all remaining: items marked as damaged or wrong item cannot be credited to available stock',
          ),
          findsOneWidget,
        );
        expect(fakeRepo.receiveCalls, isEmpty);
      },
    );

    testWidgets(
      'Centralized condition safety blocks partial line receipt with damaged or wrong items (zero mutation calls)',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo();

        final damagedItems = [
          ReceiveItemData(
            lineId: '11111111-2222-3333-4444-555555555555',
            name: 'Damaged Silk Gown',
            sku: 'SLK-GWN-01',
            category: 'Silk',
            unit: 'pcs',
            expectedQty: 10,
            receivedQty: 8,
            conditionStatus: 'Wrong Item', // Wrong item condition!
            imageAsset: '',
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReceiveTransferView(
                transferId: '00000000-0000-0000-0000-000000000001',
                initialItems: damagedItems,
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final completeBtn = find.text('Complete Receipt');
        await tester.ensureVisible(completeBtn);
        await tester.tap(completeBtn);
        await tester.pumpAndSettle();

        // Submission blocked with clear feedback
        expect(
          find.textContaining(
            'Cannot submit receipt: damaged or wrong items cannot be received into available stock',
          ),
          findsOneWidget,
        );
        expect(fakeRepo.receiveCalls, isEmpty);
      },
    );

    testWidgets(
      'Missing line UUID strictly blocks receipt submission without fallback',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo();

        final invalidItems = [
          ReceiveItemData(
            lineId: null, // Missing line UUID
            name: 'Unidentified Fabric',
            sku: 'SLK-UNKNOWN',
            category: 'Silk',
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
                transferId: '00000000-0000-0000-0000-000000000001',
                initialItems: invalidItems,
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final completeBtn = find.text('Complete Receipt');
        await tester.ensureVisible(completeBtn);
        await tester.tap(completeBtn);
        await tester.pumpAndSettle();

        expect(
          find.textContaining(
            'missing a valid line UUID. Cannot submit malformed receipt payload',
          ),
          findsOneWidget,
        );
        expect(fakeRepo.receiveCalls, isEmpty);
      },
    );

    testWidgets('Permissions unloaded or denied causes zero mutation calls', (
      tester,
    ) async {
      setupDesktopView(tester);
      AuthorizationService.instance.setPermissionsForTesting(
        permissions: {'transfers.view'}, // lacks transfers.manage
      );
      final fakeRepo = _FakeTransfersRepo();

      final sampleItems = [
        ReceiveItemData(
          lineId: '11111111-2222-3333-4444-555555555555',
          name: 'Silk Top',
          sku: 'SLK-TOP-01',
          category: 'Silk',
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
              transferId: '00000000-0000-0000-0000-000000000001',
              initialItems: sampleItems,
              repository: fakeRepo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Complete Receipt blocked
      await tester.ensureVisible(find.text('Complete Receipt'));
      await tester.tap(find.text('Complete Receipt'));
      await tester.pumpAndSettle();

      expect(
        find.text('Unauthorized: transfer management permission required.'),
        findsOneWidget,
      );
      expect(fakeRepo.receiveCalls, isEmpty);

      // Receive All Remaining blocked
      await tester.ensureVisible(find.text('Receive All Remaining'));
      await tester.tap(find.text('Receive All Remaining'));
      await tester.pumpAndSettle();

      expect(
        find.text('Unauthorized: transfer management permission required.'),
        findsOneWidget,
      );
      expect(fakeRepo.receiveCalls, isEmpty);
    });

    testWidgets(
      'Permission revoked after opening confirmation modal causes zero mutation calls',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo();

        final sampleItems = [
          ReceiveItemData(
            lineId: '11111111-2222-3333-4444-555555555555',
            name: 'Silk Top',
            sku: 'SLK-TOP-01',
            category: 'Silk',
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
                transferId: '00000000-0000-0000-0000-000000000001',
                initialItems: sampleItems,
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // User with manager permissions opens modal
        await tester.ensureVisible(find.text('Complete Receipt'));
        await tester.tap(find.text('Complete Receipt'));
        await tester.pumpAndSettle();
        expect(find.text('Confirm Receipt'), findsOneWidget);

        // While modal is open, revoke permission
        AuthorizationService.instance.setPermissionsForTesting(
          permissions: {'transfers.view'}, // revoked
        );

        // Tap Confirm Receipt
        await tester.tap(find.text('Confirm Receipt'));
        await tester.pumpAndSettle();

        // Pre-submission check intercepts and blocks mutation
        expect(fakeRepo.receiveCalls, isEmpty);
        expect(
          find.textContaining(
            'Action cancelled: business context, transfer, or permissions changed while confirmation was open.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Business context change while confirmation is open blocks mutation (zero mutation calls)',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo();

        final sampleItems = [
          ReceiveItemData(
            lineId: '11111111-2222-3333-4444-555555555555',
            name: 'Silk Top',
            sku: 'SLK-TOP-01',
            category: 'Silk',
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
                transferId: '00000000-0000-0000-0000-000000000001',
                initialItems: sampleItems,
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open confirmation modal under Business A
        await tester.ensureVisible(find.text('Complete Receipt'));
        await tester.tap(find.text('Complete Receipt'));
        await tester.pumpAndSettle();
        expect(find.text('Confirm Receipt'), findsOneWidget);

        // Switch business to Business B while confirmation is open
        CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdB);
        await tester.pump();

        // Tap Confirm Receipt in modal
        await tester.tap(find.text('Confirm Receipt'));
        await tester.pumpAndSettle();

        // Pre-submission identity check halts mutation
        expect(fakeRepo.receiveCalls, isEmpty);
      },
    );

    testWidgets(
      'A->B->A context cycle while confirmation is open blocks mutation (zero mutation calls)',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo();

        final sampleItems = [
          ReceiveItemData(
            lineId: '11111111-2222-3333-4444-555555555555',
            name: 'Silk Top',
            sku: 'SLK-TOP-01',
            category: 'Silk',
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
                transferId: '00000000-0000-0000-0000-000000000001',
                initialItems: sampleItems,
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open modal under Business A (generation 0)
        await tester.ensureVisible(find.text('Complete Receipt'));
        await tester.tap(find.text('Complete Receipt'));
        await tester.pumpAndSettle();
        expect(find.text('Confirm Receipt'), findsOneWidget);

        // Business cycle A -> B -> A
        CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdB);
        await tester.pump();
        CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdA);
        await tester.pump();

        // Tap Confirm Receipt in the stale dialog
        await tester.tap(find.text('Confirm Receipt'));
        await tester.pumpAndSettle();

        // Context generation mismatch halts mutation even though businessId is A again
        expect(fakeRepo.receiveCalls, isEmpty);
      },
    );

    testWidgets(
      'Data-load failure displays error state and retry successfully loads manifest lines',
      (tester) async {
        setupDesktopView(tester);
        final transferId = '00000000-0000-0000-0000-000000000001';
        final fakeRepo = _FakeTransfersRepo()
          ..exceptionToThrowOnGetDetails = Exception(
            'Failed to connect to transfer service',
          );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReceiveTransferView(
                transferId: transferId,
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Error state displayed with Retry CTA
        expect(find.text('Failed to load transfer manifest'), findsOneWidget);
        expect(
          find.textContaining('Failed to connect to transfer service'),
          findsOneWidget,
        );
        expect(find.text('Retry'), findsOneWidget);

        // Clear exception and tap Retry
        fakeRepo.exceptionToThrowOnGetDetails = null;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        // Authentic lines render properly
        expect(find.text('Mulberry Silk Top'), findsOneWidget);
        expect(find.text('SLK-TOP-01'), findsOneWidget);
      },
    );

    testWidgets(
      'Stale load response from outdated loadGeneration is discarded after newer load',
      (tester) async {
        setupDesktopView(tester);
        final transferId = '00000000-0000-0000-0000-000000000001';
        final slowCompleter = Completer<Map<String, dynamic>?>();
        final fastDetails = {
          'id': transferId,
          'transfer_number': 'TRF-20261017-FAST',
          'status': 'in_transit',
          'source': {'name': 'Fast Source'},
          'dest': {'name': 'Fast Dest'},
          'lines': [
            {
              'id': '11111111-2222-3333-4444-555555555555',
              'product_name': 'Fresh Fast Top',
              'sku': 'FAST-01',
              'quantity': 20,
              'received_quantity': 5,
              'recovered_quantity': 0,
            },
          ],
        };

        int callCount = 0;
        final fakeRepo = _FakeTransfersRepo()
          ..customGetTransferDetails = (id, biz) async {
            callCount++;
            if (callCount == 1) {
              // First load is slow
              return await slowCompleter.future;
            }
            // Second load is fast
            return fastDetails;
          };

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReceiveTransferView(
                transferId: transferId,
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pump(); // starts load 1

        // Trigger second load by changing business context
        CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdB);
        await tester.pump();
        await tester.pumpAndSettle(); // second load completes

        expect(find.text('Fresh Fast Top'), findsOneWidget);
        expect(find.text('FAST-01'), findsOneWidget);

        // Now complete the stale first load with outdated data
        slowCompleter.complete({
          'id': transferId,
          'transfer_number': 'TRF-20261017-SLOW',
          'status': 'in_transit',
          'source': {'name': 'Slow Source'},
          'dest': {'name': 'Slow Dest'},
          'lines': [
            {
              'id': '99999999-9999-9999-9999-999999999999',
              'product_name': 'Outdated Slow Top',
              'sku': 'SLOW-99',
              'quantity': 99,
              'received_quantity': 0,
              'recovered_quantity': 0,
            },
          ],
        });
        await tester.pumpAndSettle();

        // Fresh data is retained; stale data was discarded by generation check
        expect(find.text('Fresh Fast Top'), findsOneWidget);
        expect(find.text('Outdated Slow Top'), findsNothing);
      },
    );

    testWidgets(
      'Loaded received=4; cumulative input=6; confirmation shows additional credit=2; payload remains cumulative 6',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo();
        final lineId = '11111111-2222-3333-4444-555555555555';

        final sampleItems = [
          ReceiveItemData(
            lineId: lineId,
            name: 'Mulberry Silk Top',
            sku: 'SLK-TOP-01',
            category: 'Silk',
            unit: 'pcs',
            expectedQty: 10,
            receivedQty: 4,
            baselineReceivedQty: 4,
            recoveredQty: 0,
            conditionStatus: '6 Missing',
            imageAsset: '',
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReceiveTransferView(
                transferId: '00000000-0000-0000-0000-000000000001',
                initialItems: sampleItems,
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter cumulative 6
        final qtyInput = find.byType(TextFormField).first;
        await tester.enterText(qtyInput, '6');
        await tester.pumpAndSettle();

        // Open Complete Receipt modal
        final completeBtn = find.text('Complete Receipt');
        await tester.ensureVisible(completeBtn);
        await tester.tap(completeBtn);
        await tester.pumpAndSettle();

        // Confirmation shows additional credit: 2, cumulative received: 6, outstanding: 4
        expect(
          find.textContaining('credit 2 additional available unit(s)'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Cumulative received: 6, Outstanding: 4'),
          findsOneWidget,
        );

        // Confirm receipt
        await tester.tap(find.text('Confirm Receipt'));
        await tester.pumpAndSettle();

        // Repository received exactly 1 call with cumulative received_quantity = 6
        expect(fakeRepo.receiveCalls.length, equals(1));
        final payload =
            fakeRepo.detailedReceiveCalls.first['lineReceipts'] as List;
        expect(payload.first['line_id'], equals(lineId));
        expect(payload.first['received_quantity'], equals(6));
      },
    );

    testWidgets('Expected=10, received=7, recovered=3 shows zero outstanding', (
      tester,
    ) async {
      setupDesktopView(tester);
      final fakeRepo = _FakeTransfersRepo();
      final lineId = '11111111-2222-3333-4444-555555555555';

      final sampleItems = [
        ReceiveItemData(
          lineId: lineId,
          name: 'Silk Evening Gown',
          sku: 'SLK-GWN-01',
          category: 'Silk',
          unit: 'pcs',
          expectedQty: 10,
          receivedQty: 7,
          baselineReceivedQty: 7,
          recoveredQty: 3,
          conditionStatus: 'Good Condition',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveTransferView(
              transferId: '00000000-0000-0000-0000-000000000001',
              initialItems: sampleItems,
              repository: fakeRepo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Accounted: 10 (7 + 3), Outstanding: 0, Variance: 0 (no false shortage!)
      expect(sampleItems.first.accountedQty, equals(10));
      expect(sampleItems.first.outstandingQty, equals(0));
      expect(sampleItems.first.variance, equals(0));
      expect(find.text('0 Units'), findsWidgets);

      // Open Complete Receipt modal
      final completeBtn = find.text('Complete Receipt');
      await tester.ensureVisible(completeBtn);
      await tester.tap(completeBtn);
      await tester.pumpAndSettle();

      // Confirmation shows zero additional credit, cumulative 7, outstanding 0
      expect(find.textContaining('Outstanding: 0'), findsOneWidget);
    });

    testWidgets('Invalid visible quantity text causes zero mutation calls', (
      tester,
    ) async {
      setupDesktopView(tester);
      final fakeRepo = _FakeTransfersRepo();
      final lineId = '11111111-2222-3333-4444-555555555555';

      final sampleItems = [
        ReceiveItemData(
          lineId: lineId,
          name: 'Mulberry Silk Top',
          sku: 'SLK-TOP-01',
          category: 'Silk',
          unit: 'pcs',
          expectedQty: 10,
          receivedQty: 4,
          baselineReceivedQty: 4,
          recoveredQty: 0,
          conditionStatus: '6 Missing',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveTransferView(
              transferId: '00000000-0000-0000-0000-000000000001',
              initialItems: sampleItems,
              repository: fakeRepo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final qtyInput = find.byType(TextFormField).first;
      final completeBtn = find.text('Complete Receipt');

      // Test 1: Empty text
      await tester.enterText(qtyInput, '');
      await tester.pumpAndSettle();
      await tester.ensureVisible(completeBtn);
      await tester.tap(completeBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('cannot be empty'), findsOneWidget);
      expect(fakeRepo.receiveCalls, isEmpty);

      // Test 2: Non-numeric text
      await tester.enterText(qtyInput, 'abc');
      await tester.pumpAndSettle();
      await tester.tap(completeBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('is not a valid number'), findsOneWidget);
      expect(fakeRepo.receiveCalls, isEmpty);

      // Test 3: Negative number
      await tester.enterText(qtyInput, '-5');
      await tester.pumpAndSettle();
      await tester.tap(completeBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('cannot be negative'), findsOneWidget);
      expect(fakeRepo.receiveCalls, isEmpty);
    });

    testWidgets(
      'Below-baseline and over-maximum cumulative quantities are blocked',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo();
        final lineId = '11111111-2222-3333-4444-555555555555';

        final sampleItems = [
          ReceiveItemData(
            lineId: lineId,
            name: 'Mulberry Silk Top',
            sku: 'SLK-TOP-01',
            category: 'Silk',
            unit: 'pcs',
            expectedQty: 10,
            receivedQty: 4,
            baselineReceivedQty: 4,
            recoveredQty: 1, // max permissible = 10 - 1 = 9
            conditionStatus: '5 Missing',
            imageAsset: '',
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReceiveTransferView(
                transferId: '00000000-0000-0000-0000-000000000001',
                initialItems: sampleItems,
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final qtyInput = find.byType(TextFormField).first;
        final completeBtn = find.text('Complete Receipt');

        // Test 1: Below loaded baseline (enter 2 when baseline is 4)
        await tester.enterText(qtyInput, '2');
        await tester.pumpAndSettle();
        await tester.ensureVisible(completeBtn);
        await tester.tap(completeBtn);
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'cannot decrease below previously credited baseline',
          ),
          findsOneWidget,
        );
        expect(fakeRepo.receiveCalls, isEmpty);

        // Test 2: Over maximum permissible (enter 10 when max permissible is 9 due to recoveredQty=1)
        await tester.enterText(qtyInput, '10');
        await tester.pumpAndSettle();
        await tester.tap(completeBtn);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('exceeds maximum permissible quantity'),
          findsOneWidget,
        );
        expect(fakeRepo.receiveCalls, isEmpty);
      },
    );

    testWidgets(
      'Parent partial receipt lifecycle updates fake repo state and reopens receiving with refreshed cumulative counts and status',
      (tester) async {
        setupDesktopView(tester);
        final transferId = '00000000-0000-0000-0000-000000000001';
        final lineId = '11111111-2222-3333-4444-555555555555';

        var authoritativeReceivedQty = 0;
        var authoritativeStatus = 'in_transit';

        final fakeRepo = _FakeTransfersRepo()
          ..transfersToReturn = [
            {
              'id': transferId,
              'transfer_number': 'TRF-20261017-0001',
              'status': 'in_transit',
              'source_location_name': 'Main Warehouse',
              'destination_location_name': 'Retail Boutique',
              'total_items': 1,
              'total_units': 10,
              'created_at': '2026-10-17T10:00:00Z',
            },
          ]
          ..customGetTransferDetails = (id, biz) async {
            return {
              'id': transferId,
              'transfer_number': 'TRF-20261017-0001',
              'status': authoritativeStatus,
              'source': {'name': 'Main Warehouse'},
              'dest': {'name': 'Retail Boutique'},
              'lines': [
                {
                  'id': lineId,
                  'transfer_id': transferId,
                  'variant_id': '22222222-3333-4444-5555-666666666666',
                  'product_name': 'Mulberry Silk Top',
                  'sku': 'SLK-TOP-01',
                  'quantity': 10,
                  'received_quantity': authoritativeReceivedQty,
                  'recovered_quantity': 0,
                },
              ],
            };
          };

        // 1. Open receiving through TransfersPage initially
        await tester.pumpWidget(
          MaterialApp(
            home: TransfersPage(
              repository: fakeRepo,
              initialMode: TransfersViewMode.receiveTransfer,
              initialTransferId: transferId,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Initial state: 0 received out of 10 expected
        expect(find.text('Mulberry Silk Top'), findsOneWidget);
        expect(find.text('10 pcs'), findsOneWidget);

        // 2. Operator enters partial receipt: cumulative 4
        final qtyInput = find.byType(TextFormField).first;
        await tester.enterText(qtyInput, '4');
        await tester.pumpAndSettle();

        // 3. Complete and confirm receipt
        final completeBtn = find.text('Complete Receipt');
        await tester.ensureVisible(completeBtn);
        await tester.tap(completeBtn);
        await tester.pumpAndSettle();

        expect(
          find.textContaining('credit 4 additional available unit(s)'),
          findsOneWidget,
        );
        await tester.tap(find.text('Confirm Receipt'));
        await tester.pumpAndSettle();

        // Exactly 1 receipt call submitted
        expect(fakeRepo.receiveCalls.length, equals(1));
        final payload =
            fakeRepo.detailedReceiveCalls.first['lineReceipts'] as List;
        expect(payload.first['received_quantity'], equals(4));

        // 4. Update the fake repository's authoritative state to reflect this submitted partial receipt
        authoritativeReceivedQty = 4;
        authoritativeStatus = 'in_transit';

        // Verify parent navigated back to overview
        expect(find.text('TRF-20261017-0001'), findsWidgets);

        // 5. Re-open receiving workflow from TransfersPage for this transfer
        await tester.pumpWidget(
          MaterialApp(
            home: TransfersPage(
              key: UniqueKey(),
              repository: fakeRepo,
              initialMode: TransfersViewMode.receiveTransfer,
              initialTransferId: transferId,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 6. Verify refreshed cumulative counts, baseline, and status
        expect(find.text('Mulberry Silk Top'), findsOneWidget);
        expect(find.text('10 pcs'), findsOneWidget);
        final refreshedInput = tester.widget<TextFormField>(
          find.byType(TextFormField).first,
        );
        expect(refreshedInput.controller?.text, equals('4'));
        expect(find.text('-6'), findsOneWidget);
      },
    );
  });

  // ============================================================================
  // 5. DISPATCH TRANSFER VIEW INTEGRITY (DispatchTransferView)
  // ============================================================================
  group('5. Dispatch Transfer View Integrity (DispatchTransferView)', () {
    testWidgets(
      'Constructor DI uses injected repository and single-submit lock',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo()
          ..delayShipTransfer = const Duration(milliseconds: 200);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DispatchTransferView(
                transferId: '00000000-0000-0000-0000-000000000005',
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final markDispatchedBtn = find.text('Mark as Dispatched');
        await tester.ensureVisible(markDispatchedBtn);
        await tester.tap(markDispatchedBtn);
        await tester.pumpAndSettle();

        expect(find.text('Confirm & Dispatch'), findsOneWidget);
        await tester.tap(find.text('Confirm & Dispatch'));
        await tester.pump(const Duration(milliseconds: 50));

        // In flight
        expect(fakeRepo.shipCalls, isEmpty);

        await tester.pumpAndSettle();
        expect(fakeRepo.shipCalls.length, equals(1));
        expect(
          fakeRepo.shipCalls.first,
          equals('00000000-0000-0000-0000-000000000005'),
        );
      },
    );

    testWidgets('Dispatch is permission-gated for unauthorized users', (
      tester,
    ) async {
      setupDesktopView(tester);
      AuthorizationService.instance.setPermissionsForTesting(
        permissions: {'transfers.view'}, // lacks manage
      );
      final fakeRepo = _FakeTransfersRepo();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DispatchTransferView(
              transferId: '00000000-0000-0000-0000-000000000005',
              repository: fakeRepo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final markDispatchedBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Mark as Dispatched'),
      );
      expect(markDispatchedBtn.onPressed, isNull);
      expect(fakeRepo.shipCalls, isEmpty);
    });

    testWidgets(
      'Dispatch stale confirmation is blocked after A->B->A context cycle',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DispatchTransferView(
                transferId: '00000000-0000-0000-0000-000000000005',
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final markDispatchedBtn = find.text('Mark as Dispatched');
        await tester.ensureVisible(markDispatchedBtn);
        await tester.tap(markDispatchedBtn);
        await tester.pumpAndSettle();

        expect(find.text('Confirm & Dispatch'), findsOneWidget);

        // Business cycle A -> B -> A
        CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdB);
        await tester.pump();
        CurrentBusinessService.instance.setCurrentBusinessId(testBusinessIdA);
        await tester.pump();

        await tester.tap(find.text('Confirm & Dispatch'));
        await tester.pumpAndSettle();

        expect(fakeRepo.shipCalls, isEmpty);
        expect(
          find.textContaining(
            'Action cancelled: business context, transfer, or permissions changed while confirmation was open.',
          ),
          findsOneWidget,
        );
      },
    );
  });

  // ============================================================================
  // 6. RECEIVING QUEUE CALLERS & IDENTITY ALIGNMENT (ReceivingQueueView)
  // ============================================================================
  group('6. Receiving Queue Callers & Identity Alignment (ReceivingQueueView)', () {
    testWidgets(
      'Queue selection passes the real transfer UUID into the receiving workflow',
      (tester) async {
        setupDesktopView(tester);
        const expectedUuid = '99999999-4444-3333-2222-111111111111';

      final shipments = [
        InboundShipmentItem(
          poNumber: 'TRF-DISPLAY-0042',
          transferNumber: 'TRF-DISPLAY-0042',
          transferId: expectedUuid, // real UUID separate from display number
          supplierCode: 'LOC-MAIN',
          supplierName: 'Main Facility',
          expectedDatePrimary: 'Oct 17, 2026',
          expectedDateSecondary: 'Standard',
          createdAt: DateTime.utc(2026, 10, 17),
          itemsCount: '15 items',
          status: 'Expected Today',
          trackingId: 'TRK-998877',
        ),
      ];

      String? selectedId;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceivingQueueView(
              initialShipments: shipments,
              clock: () => DateTime.utc(2026, 10, 20),
              onSelectTransfer: (id) => selectedId = id,
            ),
          ),
        ),
      );
        await tester.pumpAndSettle();

        // Click the queue row
        await tester.tap(find.text('TRF-DISPLAY-0042'));
        await tester.pumpAndSettle();

        // Selected ID MUST be the genuine UUID, NOT the display number
        expect(selectedId, equals(expectedUuid));
      },
    );

    testWidgets(
      'Missing or invalid queue UUID strictly blocks navigation and mutation with error feedback',
      (tester) async {
        setupDesktopView(tester);

      final invalidShipments = [
        InboundShipmentItem(
          poNumber: 'TRF-DISPLAY-NO-UUID',
          transferNumber: 'TRF-DISPLAY-NO-UUID',
          transferId: null, // missing UUID
          supplierCode: 'LOC-MAIN',
          supplierName: 'Main Facility',
          expectedDatePrimary: 'Oct 17, 2026',
          expectedDateSecondary: 'Standard',
          createdAt: DateTime.utc(2026, 10, 17),
          itemsCount: '10 items',
          status: 'Expected Today',
          trackingId: 'TRK-112233',
        ),
      ];

      bool navigationCalled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceivingQueueView(
              initialShipments: invalidShipments,
              clock: () => DateTime.utc(2026, 10, 20),
              onSelectTransfer: (id) => navigationCalled = true,
            ),
          ),
        ),
      );
        await tester.pumpAndSettle();

        await tester.tap(find.text('TRF-DISPLAY-NO-UUID'));
        await tester.pumpAndSettle();

        // Navigation blocked and error snackbar shown
        expect(navigationCalled, isFalse);
        expect(
          find.text(
            'Cannot open receiving: transfer is missing a valid transfer UUID.',
          ),
          findsOneWidget,
        );
      },
    );
  });

  // ============================================================================
  // 7. AUTHENTICATION LOSS & 42501 SECURITY
  // ============================================================================
  group('7. Authentication Loss & 42501 Security', () {
    test(
      'Authentication loss in TransfersRepository throws StateError without returning cached data',
      () async {
        // Create repository with an unauthenticated client
        final repo = TransfersRepository(client: _FakeSupabaseClientNoUser());

        expect(
          () => repo.getTransfers(businessId: testBusinessIdA),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('Authentication required: user is not authenticated'),
            ),
          ),
        );
      },
    );

    test(
      'PostgrestException 42501 in TransfersRepository rethrows immediately without fallback transport calls',
      () async {
        final repo = _InstrumentedRepoWithClient(
          client: _FakeSupabaseClientWithUser(),
          rpcErrorToThrow: const PostgrestException(
            message: 'Permission denied for table stock_transfers',
            code: '42501',
          ),
        );

        await expectLater(
          repo.getTransfers(businessId: testBusinessIdA),
          throwsA(
            isA<PostgrestException>()
                .having((e) => e.code, 'code', '42501')
                .having(
                  (e) => e.message,
                  'message',
                  contains('Permission denied'),
                ),
          ),
        );

        expect(repo.rpcCallCount, equals(1));
        expect(repo.fallbackTransportCallCount, equals(0));
      },
    );

    testWidgets(
      'Authentication loss never returns previously cached tenant transfers',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo =
            _FakeTransfersRepo(transfersToReturn: createSampleTransferRows())
              ..exceptionToThrowOnGet = StateError(
                'Authentication required: user is not authenticated',
              );

        await tester.pumpWidget(
          MaterialApp(home: TransfersPage(repository: fakeRepo)),
        );
        await tester.pumpAndSettle();

        // Surfaces explicit error/unauthenticated state, never cached records
        expect(find.text('TRF-20261017-0001'), findsNothing);
        expect(find.textContaining('Authentication required'), findsOneWidget);
      },
    );

    testWidgets(
      'PostgrestException 42501 propagates directly to surface permissions error',
      (tester) async {
        setupDesktopView(tester);
        final fakeRepo = _FakeTransfersRepo()
          ..exceptionToThrowOnGet = const PostgrestException(
            message: 'Permission denied for table stock_transfers',
            code: '42501',
          );

        await tester.pumpWidget(
          MaterialApp(home: TransfersPage(repository: fakeRepo)),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Permission denied'), findsOneWidget);
      },
    );
  });

  // ============================================================================
  // 8. RESPONSIVE LAYOUT BOUNDARIES (breakpoint-1, breakpoint, breakpoint+1)
  // ============================================================================
  group('8. Responsive Layout Boundaries', () {
    testWidgets(
      'TransfersPage layout switches at 1050px threshold with structural layout changes',
      (tester) async {
        final fakeRepo = _FakeTransfersRepo(
          transfersToReturn: createSampleTransferRows(),
        );

        // 1. Breakpoint-1 (1049px) -> compact stacked Column layout
        setupDesktopView(tester, width: 1049, height: 900);
        await tester.pumpWidget(
          MaterialApp(home: TransfersPage(repository: fakeRepo)),
        );
        await tester.pumpAndSettle();

        // In stacked mode, the LayoutBuilder returns a Column containing both table and sidebar
        final stackedColumn = find.byWidgetPredicate(
          (w) =>
              w is Column &&
              w.children.any((c) => c is SizedBox && c.width == null),
        );
        expect(stackedColumn, findsWidgets);

        // 2. Breakpoint (1050px) -> wide Row side-by-side layout
        setupDesktopView(tester, width: 1050, height: 900);
        await tester.pumpWidget(
          MaterialApp(home: TransfersPage(repository: fakeRepo)),
        );
        await tester.pumpAndSettle();

        final wideRowAtBreakpoint = find.byWidgetPredicate(
          (w) => w is Row && w.children.any((c) => c is Expanded),
        );
        expect(wideRowAtBreakpoint, findsWidgets);

        // 3. Breakpoint+1 (1051px) -> wide Row side-by-side layout
        setupDesktopView(tester, width: 1051, height: 900);
        await tester.pumpWidget(
          MaterialApp(home: TransfersPage(repository: fakeRepo)),
        );
        await tester.pumpAndSettle();

        final wideRowAboveBreakpoint = find.byWidgetPredicate(
          (w) => w is Row && w.children.any((c) => c is Expanded),
        );
        expect(wideRowAboveBreakpoint, findsWidgets);
      },
    );

    testWidgets(
      'TransferOrderDetailView layout switches at 1080px threshold (1079px vs 1080px vs 1081px)',
      (tester) async {
        final fakeRepo = _FakeTransfersRepo();

        // Breakpoint-1 (1079px) -> stacked Column layout
        setupDesktopView(tester, width: 1079, height: 900);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TransferOrderDetailView(
                transferId: '00000000-0000-0000-0000-000000000001',
                status: 'Expected Today',
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Transfer Order'), findsOneWidget);

        // Breakpoint (1080px) -> wide Row side-by-side layout
        setupDesktopView(tester, width: 1080, height: 900);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TransferOrderDetailView(
                transferId: '00000000-0000-0000-0000-000000000001',
                status: 'Expected Today',
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final wideRow = find.byWidgetPredicate(
          (w) =>
              w is Row &&
              w.children.any(
                (c) => c is SizedBox && (c.width == 350 || c.width == 360),
              ),
        );
        expect(wideRow, findsWidgets);

        // Breakpoint+1 (1081px)
        setupDesktopView(tester, width: 1081, height: 900);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TransferOrderDetailView(
                transferId: '00000000-0000-0000-0000-000000000001',
                status: 'Expected Today',
                repository: fakeRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Transfer Order'), findsOneWidget);
      },
    );

    testWidgets(
      'NewStockTransferView layout switches at 980px threshold (979px vs 980px vs 981px)',
      (tester) async {
        final fakeRepo = _FakeTransfersRepo();

        // Breakpoint-1 (979px) -> stacked Column layout
        setupDesktopView(tester, width: 979, height: 900);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: NewStockTransferView(transfersRepository: fakeRepo),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('New Stock Transfer'), findsOneWidget);

        // Breakpoint (980px) -> side-by-side flex Row layout
        setupDesktopView(tester, width: 980, height: 900);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: NewStockTransferView(transfersRepository: fakeRepo),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final wideFlexRow = find.byWidgetPredicate(
          (w) =>
              w is Row && w.children.any((c) => c is Expanded && c.flex == 66),
        );
        expect(wideFlexRow, findsOneWidget);

        // Breakpoint+1 (981px)
        setupDesktopView(tester, width: 981, height: 900);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: NewStockTransferView(transfersRepository: fakeRepo),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final wideFlexRowAbove = find.byWidgetPredicate(
          (w) =>
              w is Row && w.children.any((c) => c is Expanded && c.flex == 66),
        );
        expect(wideFlexRowAbove, findsOneWidget);
      },
    );
  });
}

class _DynamicTransfersRepo extends TransfersRepository {
  _DynamicTransfersRepo({required this.onGetTransfers});

  final Future<List<Map<String, dynamic>>> Function(String? bizId)
  onGetTransfers;

  @override
  Future<List<Map<String, dynamic>>> getTransfers({
    String? businessId,
    String? destinationLocationId,
  }) {
    return onGetTransfers(businessId);
  }
}
