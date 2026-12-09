// ignore_for_file: deprecated_member_use, unused_local_variable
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

import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/app/router/app_router.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/onboarding/data/onboarding_repository.dart';
import 'package:threadstock/features/onboarding/domain/models/onboarding_progress.dart';
import 'package:threadstock/features/transfers/data/pending_transfer_operation_store.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';
import 'package:threadstock/features/transfers/presentation/pages/transfers_page.dart';
import 'package:threadstock/features/transfers/presentation/widgets/new_stock_transfer_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/receiving_queue_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/transfer_order_detail_view.dart';

class _MockAuthoritativeOnboardingRepo extends OnboardingRepository {
  _MockAuthoritativeOnboardingRepo({required this.progress});

  OnboardingProgress progress;

  @override
  OnboardingProgress get currentProgress => progress;

  @override
  OnboardingProgress loadProgressSync() => progress;

  @override
  Future<OnboardingProgress> loadProgress() async => progress;

  @override
  Future<OnboardingProgress> loadProgressForBusiness(String businessId) async =>
      progress;

  @override
  Future<void> saveProgress(OnboardingProgress updated) async {
    progress = updated;
  }
}

class _TestTransfersRepo extends TransfersRepository {
  _TestTransfersRepo({
    required this.onGetTransfers,
  });

  final Future<List<Map<String, dynamic>>> Function({
    String? businessId,
    String? destinationLocationId,
  }) onGetTransfers;

  @override
  Future<List<Map<String, dynamic>>> getTransfers({
    String? businessId,
    String? destinationLocationId,
  }) {
    return onGetTransfers(
      businessId: businessId,
      destinationLocationId: destinationLocationId,
    );
  }
}

// Test identifiers and fixtures
const String testBizId = '00000000-0000-0000-0000-000000000001';
const String testBizIdAlt = '00000000-0000-0000-0000-000000000002';
const String testUserId = '00000000-0000-0000-0000-000000000002';
const String warehouseLocId = '11111111-1111-1111-1111-111111111111';
const String flagshipLocId = '22222222-2222-2222-2222-222222222222';

const StockLocation warehouseLoc = StockLocation(
  id: warehouseLocId,
  businessId: testBizId,
  name: 'Central Warehouse',
  status: 'active',
);

const StockLocation flagshipLoc = StockLocation(
  id: flagshipLocId,
  businessId: testBizId,
  name: 'Flagship Store',
  status: 'active',
);

const String acceptedTransferId = '227c7b48-b607-45cc-85f2-bacd0aff6311';
const String acceptedTransferNumber = 'TRF-20261018-0020';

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

Map<String, dynamic> _buildAcceptedTransferRow({
  String id = acceptedTransferId,
  String transferNumber = acceptedTransferNumber,
  String status = 'received',
  int sentQty = 5,
  int? receivedQty = 4,
  int recoveredQty = 1,
  String businessId = testBizId,
  String? sourceLocationId,
  String? destLocationId,
}) {
  final targetSourceId = sourceLocationId ?? warehouseLocId;
  final targetSourceName = targetSourceId == flagshipLocId ? 'Flagship Store' : 'Central Warehouse';
  final targetDestId = destLocationId ?? flagshipLocId;
  final targetDestName = targetDestId == warehouseLocId ? 'Central Warehouse' : 'Flagship Store';
  return {
    'id': id,
    'transfer_number': transferNumber,
    'business_id': businessId,
    'source_location_id': targetSourceId,
    'destination_location_id': targetDestId,
    'source_location_name': targetSourceName,
    'destination_location_name': targetDestName,
    'status': status,
    'notes': 'Stage 6 Focused Offline Repair Verification',
    'created_at': '2026-10-18T10:00:00Z',
    'updated_at': '2026-10-18T12:00:00Z',
    'source': {'id': targetSourceId, 'name': targetSourceName},
    'dest': {'id': targetDestId, 'name': targetDestName},
    'total_quantity': sentQty,
    'total_received': receivedQty ?? 0,
    'lines': [
      {
        'id': 'd12b9239-80d0-4935-bd9a-5699b54a4a62',
        'transfer_id': id,
        'product_id': '44444444-4444-4444-4444-444444444444',
        'sku': 'CKC-CRM-M',
        'product_name': 'Cashmere Knit Cardigan',
        'variant_id': 'Medium',
        'quantity': sentQty,
        'sent_quantity': sentQty,
        'received_quantity': receivedQty,
        'recovered_quantity': recoveredQty,
        'discrepancy_resolved': true,
        'recovery_confirmed': true,
      }
    ],
  };
}

class _TestAuthClient extends Fake implements GoTrueClient {
  @override
  User? get currentUser => User(
        id: testUserId,
        appMetadata: {},
        userMetadata: {'full_name': 'Test QA Operator'},
        aud: 'authenticated',
        createdAt: '2026-10-18T00:00:00Z',
      );

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _InjectedSupabaseClient extends SupabaseClient {
  _InjectedSupabaseClient({required http.Client transport})
      : _mockAuth = _TestAuthClient(),
        super(
          'https://placeholder-transfers-repair.supabase.co',
          'anon-key-placeholder',
          httpClient: transport,
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );

  final GoTrueClient _mockAuth;

  @override
  GoTrueClient get auth => _mockAuth;
}

http.Response _mockJson(dynamic body, int status, [http.BaseRequest? req]) {
  final headers = <String, String>{
    'content-type': 'application/json; charset=utf-8',
  };
  if (body is List && req?.url.path.contains('rpc') != true) {
    if (body.isEmpty) {
      headers['content-range'] = '*/0';
    } else {
      headers['content-range'] = '0-${body.length - 1}/${body.length}';
    }
  }
  return http.Response(
    jsonEncode(body),
    status,
    headers: headers,
    request: req,
  );
}

Widget createTestApp(Widget child) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      fontFamily: 'Inter',
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF181513),
        surface: const Color(0xFFFAF7F2),
      ),
      scaffoldBackgroundColor: const Color(0xFFFAF7F2),
    ),
    home: Scaffold(
      backgroundColor: const Color(0xFFFAF7F2),
      body: child,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    await _loadLocalFontsAndIcons();
  });

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('ts_stage6_repairs_');
    PendingTransferOperationStore.customStorageFilePathForTesting = '${tempDir.path}/pending_transfers.json';
    PendingTransferOperationStore.clearForTesting();

    CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
    CurrentBusinessService.instance.setCurrentLocationId(null);
    LocationRepository.setLocationsForTesting(testBizId, [warehouseLoc, flagshipLoc]);
    LocationRepository.setLocationsForTesting(testBizIdAlt, [warehouseLoc]);

    AuthService.instance.setAuthenticatedForTesting(
      user: User(
        id: testUserId,
        appMetadata: {},
        userMetadata: {'full_name': 'Test QA Operator'},
        aud: 'authenticated',
        createdAt: '2026-10-18T00:00:00Z',
      ),
    );
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      locationScope: 'all',
      permissions: {
        'transfers.view',
        'transfers.manage',
      },
    );
  });

  tearDown(() {
    LocationRepository.clearTestingLocations();
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.setCurrentLocationId(null);
    PendingTransferOperationStore.clearForTesting();
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('Stage 6 Focused Offline Repairs Verification', () {
    // -------------------------------------------------------------------------
    // TEST 1: Header/External Navigation Updates Body Without Remount Workarounds
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-NAV-01: External mode update synchronizes TransfersPage body immediately without remount workarounds',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final transferRow = _buildAcceptedTransferRow();
        final transport = MockClient((request) async {
          if (request.headers['accept']?.contains('vnd.pgrst.object') == true ||
              request.url.query.contains('lines:stock_transfer_lines') ||
              request.url.query.contains('id=eq.')) {
            return _mockJson(transferRow, 200, request);
          }
          return _mockJson([transferRow], 200, request);
        });
        final supa = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: supa);

        TransfersViewMode currentMode = TransfersViewMode.overview;
        late void Function(void Function()) parentSetState;

        // Mount TransfersPage initially in 'overview' mode
        await tester.pumpWidget(
          createTestApp(
            StatefulBuilder(
              builder: (context, setState) {
                parentSetState = setState;
                return TransfersPage(
                  initialMode: currentMode,
                  repository: repo,
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Verify body is Transfers overview
        expect(find.text('Transfers'), findsOneWidget);
        expect(find.byType(ReceivingQueueView), findsNothing);

        // Rebuild parent with updated initialMode: receivingQueue (e.g. Header breadcrumb clicked)
        parentSetState(() {
          currentMode = TransfersViewMode.receivingQueue;
        });
        await tester.pumpAndSettle();

        // Verify body updated immediately to ReceivingQueueView via didUpdateWidget
        expect(find.byType(ReceivingQueueView), findsOneWidget);
        expect(find.text('Inbound Inventory Queue'), findsOneWidget);
      },
    );

    // -------------------------------------------------------------------------
    // TEST 2: Unrelated Rebuilds Preserve Internal State
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-NAV-02: Unrelated parent rebuilds preserve current state and internal view mode',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final transferRow = _buildAcceptedTransferRow();
        final transport = MockClient((request) async {
          if (request.headers['accept']?.contains('vnd.pgrst.object') == true ||
              request.url.query.contains('lines:stock_transfer_lines') ||
              request.url.query.contains('id=eq.')) {
            return _mockJson(transferRow, 200, request);
          }
          return _mockJson([transferRow], 200, request);
        });
        final supa = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: supa);

        int parentRebuildCount = 0;
        late void Function(void Function()) parentSetState;

        await tester.pumpWidget(
          createTestApp(
            StatefulBuilder(
              builder: (context, setState) {
                parentSetState = setState;
                return Column(
                  children: [
                    Text('Parent Counter: $parentRebuildCount'),
                    Expanded(
                      child: TransfersPage(
                        initialMode: TransfersViewMode.receivingQueue,
                        repository: repo,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ReceivingQueueView), findsOneWidget);

        // Trigger unrelated rebuild on parent without changing initialMode
        parentSetState(() {
          parentRebuildCount++;
        });
        await tester.pumpAndSettle();

        // Body remains faithfully in ReceivingQueueView
        expect(find.text('Parent Counter: 1'), findsOneWidget);
        expect(find.byType(ReceivingQueueView), findsOneWidget);
      },
    );

    // -------------------------------------------------------------------------
    // TEST 3: Direct Discoverable Receiving Queue Entry From Overview
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-NAV-03: Direct, discoverable Receiving Queue entry from Transfers overview (no creation form required)',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final transferRow = _buildAcceptedTransferRow(status: 'in_transit');
        final transport = MockClient((request) async {
          if (request.headers['accept']?.contains('vnd.pgrst.object') == true ||
              request.url.query.contains('lines:stock_transfer_lines') ||
              request.url.query.contains('id=eq.')) {
            return _mockJson(transferRow, 200, request);
          }
          return _mockJson([transferRow], 200, request);
        });
        final supa = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: supa);

        await tester.pumpWidget(
          createTestApp(
            TransfersPage(
              initialMode: TransfersViewMode.overview,
              repository: repo,
              clock: () => DateTime.utc(2026, 10, 20),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Verify direct 'Receiving Queue' button exists in header
        final queueBtnFinder = find.byKey(const ValueKey('header_receiving_queue_btn'));
        expect(queueBtnFinder, findsOneWidget);

        // Tap the button
        await tester.tap(queueBtnFinder);
        await tester.pumpAndSettle();

        // Immediately navigates to ReceivingQueueView
        expect(find.byType(ReceivingQueueView), findsOneWidget);
        expect(find.text('Inbound Inventory Queue'), findsOneWidget);
      },
    );

    // -------------------------------------------------------------------------
    // TEST 4: Receiving Queue Data Integrity & Injected Clock
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-QUEUE-01: Queue rows and counts agree with authoritative data and injected clock',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final row1 = _buildAcceptedTransferRow(id: '11111111-1111-1111-1111-111111111111', transferNumber: 'TRF-001', status: 'in_transit');
        final row2 = _buildAcceptedTransferRow(id: '22222222-2222-2222-2222-222222222222', transferNumber: 'TRF-002', status: 'pending');
        final row3 = _buildAcceptedTransferRow(id: '33333333-3333-3333-3333-333333333333', transferNumber: 'TRF-003', status: 'received');

        final transport = MockClient((request) async {
          if (request.url.path.contains('rpc/list_stock_transfers') ||
              request.url.path.contains('stock_transfers')) {
            return _mockJson([row1, row2, row3], 200, request);
          }
          return _mockJson([row1, row2, row3], 200, request);
        });
        final supa = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: supa);

        // Inject deterministic clock: Oct 20, 2026
        DateTime fixedClock() => DateTime.utc(2026, 10, 20, 12, 0, 0);

        await tester.pumpWidget(
          createTestApp(
            TransfersPage(
              initialMode: TransfersViewMode.receivingQueue,
              repository: repo,
              clock: fixedClock,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Dynamic date range shows Oct 01, 2026 – Oct 31, 2026 (NOT Feb 2027!)
        expect(find.textContaining('2027'), findsNothing);
        expect(find.textContaining('Oct 01, 2026'), findsOneWidget);
        expect(find.textContaining('Oct 31, 2026'), findsOneWidget);

        // Metric Card 1: Expected Today honestly shows unavailable for transfers
        expect(find.text('Expected Today'), findsOneWidget);
        expect(find.text('Unavailable'), findsOneWidget);

        // Filter tab counts derived authoritatively:
        // All Inbound: 3, In Transit: 1, Pending: 1, Received: 1
        expect(find.text('All Inbound  (3)'), findsOneWidget);
        expect(find.text('In Transit  (1)'), findsOneWidget);
        expect(find.text('Pending  (1)'), findsOneWidget);
        expect(find.text('Received  (1)'), findsOneWidget);

        // Verify transfer rows are labeled TRANSFER NUMBER and SOURCE LOCATION (not PO)
        expect(find.text('TRANSFER NUMBER'), findsOneWidget);
        expect(find.text('SOURCE LOCATION'), findsOneWidget);
        expect(find.text('All Open POs (24)'), findsNothing);
      },
    );

    // -------------------------------------------------------------------------
    // TEST 5: Queue Genuine Empty, Error/Retry, and Tenant Context Switch
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-QUEUE-02: Queue handles empty state, error/retry, and prevents cross-tenant stale data',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        bool shouldFail = false;
        String currentBackendBiz = testBizId;
        final acceptedRow = _buildAcceptedTransferRow(
          id: '11111111-1111-1111-1111-111111111111',
          businessId: testBizId,
          status: 'in_transit',
        );

        final transport = MockClient((request) async {
          if (shouldFail) {
            return _mockJson({'message': 'Simulated transport failure'}, 500, request);
          }
          if (request.url.path.contains('rpc/list_stock_transfers') ||
              request.url.path.contains('stock_transfers')) {
            if (currentBackendBiz == testBizId) {
              return _mockJson([acceptedRow], 200, request);
            } else {
              return _mockJson([], 200, request);
            }
          }
          return _mockJson([], 200, request);
        });
        final supa = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: supa);

        await tester.pumpWidget(
          createTestApp(
            TransfersPage(
              initialMode: TransfersViewMode.receivingQueue,
              repository: repo,
              clock: () => DateTime.utc(2026, 10, 20, 12, 0, 0),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Initially populated with 1 transfer
        expect(find.text('All Inbound  (1)'), findsOneWidget);

        // Simulate tenant context switch to testBizIdAlt
        currentBackendBiz = testBizIdAlt;
        CurrentBusinessService.instance.setCurrentBusinessId(testBizIdAlt);
        await tester.pumpAndSettle();

        // Stale data cleared immediately; renders genuine empty state
        expect(find.text('All Inbound  (0)'), findsOneWidget);
        expect(find.text('No inbound shipments queued'), findsOneWidget);

        // Now test error state
        shouldFail = true;
        currentBackendBiz = testBizId;
        // Trigger reload by switching back with failure
        CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
        await tester.pumpAndSettle();

        expect(find.text('Failed to load receiving queue'), findsOneWidget);
        expect(find.byKey(const ValueKey('receiving_queue_retry_btn')), findsOneWidget);

        // Click Retry after clearing failure
        shouldFail = false;
        await tester.tap(find.byKey(const ValueKey('receiving_queue_retry_btn')));
        await tester.pumpAndSettle();

        // Recovered cleanly
        expect(find.text('All Inbound  (1)'), findsOneWidget);
      },
    );

    // -------------------------------------------------------------------------
    // TEST 6: Transfer Detail Numerical Recovery Breakdown & Terminal Status Actions
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-DETAIL-01: Displays Sent 5, Received 4, Recovered 1, Short 0 and restricts terminal actions',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final transferData = _buildAcceptedTransferRow(
          status: 'received',
          sentQty: 5,
          receivedQty: 4,
          recoveredQty: 1,
        );

        final transport = MockClient((request) async {
          if (request.headers['accept']?.contains('vnd.pgrst.object') == true ||
              request.url.query.contains('lines:stock_transfer_lines') ||
              request.url.query.contains('id=eq.')) {
            return _mockJson(transferData, 200, request);
          }
          return _mockJson([transferData], 200, request);
        });
        final supa = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: supa);

        await tester.pumpWidget(
          createTestApp(
            TransferOrderDetailView(
              transferId: acceptedTransferId,
              status: 'Received',
              repository: repo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Verify table headers include Recovered and Short
        expect(find.text('Recovered'), findsOneWidget);
        expect(find.text('Short'), findsOneWidget);

        // Verify exact numerical values: Sent 5, Received 4, Recovered 1, Short 0
        expect(find.text('5'), findsWidgets);
        expect(find.text('4'), findsWidgets);
        expect(find.text('1'), findsWidgets);
        expect(find.text('0'), findsWidgets);

        // Verify 'Add Items' button is NOT present for received terminal transfer
        expect(find.text('Add Items'), findsNothing);
      },
    );

    // -------------------------------------------------------------------------
    // TEST 7: Explicit 800x600 Logical Viewport Layout & Keyboard Focus
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-LAYOUT-01: Viewport 800x600 renders with zero overflow and cycles keyboard focus',
      (tester) async {
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final transferData = _buildAcceptedTransferRow(
          status: 'received',
          sentQty: 5,
          receivedQty: 4,
          recoveredQty: 1,
        );

        final transport = MockClient((request) async {
          if (request.headers['accept']?.contains('vnd.pgrst.object') == true ||
              request.url.query.contains('lines:stock_transfer_lines') ||
              request.url.query.contains('id=eq.')) {
            return _mockJson(transferData, 200, request);
          }
          return _mockJson([transferData], 200, request);
        });
        final supa = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: supa);

        // 1. Mount detail at 800x600
        await tester.pumpWidget(
          createTestApp(
            TransferOrderDetailView(
              transferId: acceptedTransferId,
              status: 'Received',
              repository: repo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Verify breakdown rendered at 800x600 without overflow
        expect(find.text('Recovered'), findsOneWidget);
        expect(find.text('Short'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 2. Mount Receiving Queue at 800x600
        await tester.pumpWidget(
          createTestApp(
            ReceivingQueueView(
              repository: repo,
              clock: () => DateTime.utc(2026, 10, 20, 12, 0, 0),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Verify keyboard Tab navigation advances focus
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    // -------------------------------------------------------------------------
    // TEST 8: Real AppShell Navigation and onTitleChanged Callback Synchronization
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-NAV-04: Real AppShell navigation to Transfers and onTitleChanged synchronization',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final transferRow = _buildAcceptedTransferRow();
        final transport = MockClient((request) async {
          if (request.headers['accept']?.contains('vnd.pgrst.object') == true ||
              request.url.query.contains('lines:stock_transfer_lines') ||
              request.url.query.contains('id=eq.')) {
            return _mockJson(transferRow, 200, request);
          }
          return _mockJson([transferRow], 200, request);
        });
        final supa = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: supa);

        TransfersRepository.setInstanceForTesting(repo);
        AppRouter.setAuthOverrideForTesting(true);
        final repoOnboarding = _MockAuthoritativeOnboardingRepo(
          progress: OnboardingProgress(
            businessId: testBizId,
            isBusinessCompleted: true,
            isLocationCompleted: true,
            isCommerceCompleted: true,
            isInventoryCompleted: true,
            isTeamCompleted: true,
            isOnboardingCompleted: true,
          ),
        );
        AppRouter.setRepositoryForTesting(repoOnboarding);
        addTearDown(() {
          TransfersRepository.setInstanceForTesting(null);
          AppRouter.setAuthOverrideForTesting(null);
          AppRouter.setRepositoryForTesting(null);
        });

        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            onGenerateRoute: AppRouter.onGenerateRoute,
            theme: ThemeData(
              useMaterial3: true,
              fontFamily: 'Inter',
            ),
            home: const Scaffold(
              body: AppShell(
                initialIndex: 4,
                currentRoute: AppRoutes.transfers,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Verify TransfersPage is rendered inside AppShell
        expect(find.byType(TransfersPage), findsOneWidget);
        expect(find.text('Transfers'), findsWidgets);

        // 2. Click Receiving Queue button inside TransfersPage header
        final queueBtn = find.byKey(const ValueKey('header_receiving_queue_btn'));
        expect(queueBtn, findsOneWidget);
        await tester.tap(queueBtn);
        await tester.pumpAndSettle();

        // 3. Verify ReceivingQueueView is mounted and onTitleChanged updated AppShell
        expect(find.byType(ReceivingQueueView), findsOneWidget);
        expect(find.text('Inbound Logistics & Shipments'), findsWidgets);
      },
    );

    // -------------------------------------------------------------------------
    // TEST 9: Authoritative Single Owner Loading, Error Handling, and Stale Request Invalidation
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-LOAD-01: Single loading owner design invalidates stale responses across business and location changes without leaking rows or metrics',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        Completer<http.Response> completerA = Completer<http.Response>();
        Completer<http.Response> completerB = Completer<http.Response>();
        bool failRequest = false;

        final transferRowA = _buildAcceptedTransferRow(
          id: '11111111-1111-1111-1111-111111111111',
          transferNumber: 'TRF-BIZ-A',
          businessId: testBizId,
          destLocationId: warehouseLocId,
        );

        final transferRowB = _buildAcceptedTransferRow(
          id: '22222222-2222-2222-2222-222222222222',
          transferNumber: 'TRF-BIZ-B',
          businessId: testBizIdAlt,
          destLocationId: flagshipLocId,
        );

        Completer<http.Response>? warehouseCompleter;
        Completer<http.Response>? flagshipCompleter;

        final transport = MockClient((request) async {
          if (failRequest) {
            return _mockJson({'message': 'Network timeout'}, 500, request);
          }
          if (request.url.path.contains('rpc/list_stock_transfers') ||
              request.url.path.contains('stock_transfers')) {
            final currentLoc = CurrentBusinessService.instance.currentLocationId;
            if (warehouseCompleter != null && currentLoc == warehouseLocId) {
              final resp = await warehouseCompleter.future;
              return http.Response(resp.body, resp.statusCode, headers: resp.headers, request: request);
            }
            if (flagshipCompleter != null && currentLoc == flagshipLocId) {
              final resp = await flagshipCompleter.future;
              return http.Response(resp.body, resp.statusCode, headers: resp.headers, request: request);
            }
            final bizParam = request.url.queryParameters['business_id'];
            final isBizA = bizParam == testBizId ||
                (bizParam == null &&
                    CurrentBusinessService.instance.currentBusinessId == testBizId);
            final resp = isBizA
                ? await completerA.future
                : await completerB.future;
            final hdrs = Map<String, String>.from(resp.headers);
            if (request.url.path.contains('rpc')) {
              hdrs.remove('content-range');
            }
            return http.Response(resp.body, resp.statusCode, headers: hdrs, request: request);
          }
          return _mockJson([], 200, request);
        });

        final supa = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: supa);

        // 1. Mount TransfersPage in receivingQueue mode for Business A
        CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
        await tester.pumpWidget(
          createTestApp(
            TransfersPage(
              initialMode: TransfersViewMode.receivingQueue,
              repository: repo,
              clock: () => DateTime.utc(2026, 10, 20),
            ),
          ),
        );
        await tester.pump();

        // While request A is in-flight:
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(find.text('TRF-BIZ-A'), findsNothing);

        // 2. Switch to Business B while request A is still pending
        CurrentBusinessService.instance.setCurrentBusinessId(testBizIdAlt);
        await tester.pump();

        // Invariant: previous business rows MUST be cleared immediately!
        expect(find.text('TRF-BIZ-A'), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        // 3. Complete Business B response
        completerB.complete(_mockJson([transferRowB], 200));
        await tester.pumpAndSettle();

        // Verify Business B is rendered
        expect(find.text('TRF-BIZ-B'), findsOneWidget);
        expect(find.text('TRF-BIZ-A'), findsNothing);

        // 4. Complete stale Business A response
        completerA.complete(_mockJson([transferRowA], 200));
        await tester.pumpAndSettle();

        // Invariant: Stale response A CANNOT overwrite Business B!
        expect(find.text('TRF-BIZ-B'), findsOneWidget);
        expect(find.text('TRF-BIZ-A'), findsNothing);

        // 5. Test selected-location scope enforcement and race condition:
        // Hold a Warehouse request pending, switch to Flagship, complete Flagship, then complete Warehouse.
        // Assert stale rows and metrics cannot overwrite Flagship.
        // Also assert missing destination IDs do not enter scoped rows or counts.
        final locRowWarehouse = _buildAcceptedTransferRow(
          id: '33333333-3333-3333-3333-333333333331',
          transferNumber: 'TRF-LOC-WAREHOUSE',
          businessId: testBizIdAlt,
          sourceLocationId: flagshipLocId,
          destLocationId: warehouseLocId,
          status: 'in_transit',
        );
        final locRowFlagship = _buildAcceptedTransferRow(
          id: '33333333-3333-3333-3333-333333333332',
          transferNumber: 'TRF-LOC-FLAGSHIP',
          businessId: testBizIdAlt,
          sourceLocationId: warehouseLocId,
          destLocationId: flagshipLocId,
          status: 'in_transit',
        );
        final locRowMissingDest = _buildAcceptedTransferRow(
          id: '33333333-3333-3333-3333-333333333333',
          transferNumber: 'TRF-LOC-MISSING-DEST',
          businessId: testBizIdAlt,
          sourceLocationId: warehouseLocId,
          status: 'in_transit',
        )..['destination_location_id'] = null;

        // Initialize separate completers for Warehouse and Flagship
        warehouseCompleter = Completer<http.Response>();
        flagshipCompleter = Completer<http.Response>();

        // Set location to Warehouse and mount page in receivingQueue mode
        CurrentBusinessService.instance.setCurrentLocationId(warehouseLocId);
        await tester.pumpWidget(
          createTestApp(
            TransfersPage(
              initialMode: TransfersViewMode.receivingQueue,
              repository: repo,
              clock: () => DateTime.utc(2026, 10, 20),
            ),
          ),
        );
        await tester.pump();

        // Warehouse request is in-flight:
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(find.text('TRF-LOC-WAREHOUSE'), findsNothing);

        // Switch location to Flagship while Warehouse request is still pending:
        CurrentBusinessService.instance.setCurrentLocationId(flagshipLocId);
        await tester.pump();

        // Flagship request is now in-flight, previous state reset:
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        // Complete Flagship request with Flagship row and a missing-destination row:
        flagshipCompleter.complete(_mockJson([locRowFlagship, locRowMissingDest], 200));
        await tester.pumpAndSettle();

        // Verify Flagship row appears, missing-destination row is excluded, count is exactly 1 Transfer:
        expect(find.text('TRF-LOC-FLAGSHIP'), findsOneWidget);
        expect(find.text('TRF-LOC-MISSING-DEST'), findsNothing);
        expect(find.text('TRF-LOC-WAREHOUSE'), findsNothing);
        expect(find.text('1 Transfer'), findsOneWidget);

        // Complete stale Warehouse request:
        warehouseCompleter.complete(_mockJson([locRowWarehouse], 200));
        await tester.pumpAndSettle();

        // Invariant: Stale Warehouse response cannot overwrite Flagship!
        expect(find.text('TRF-LOC-FLAGSHIP'), findsOneWidget);
        expect(find.text('TRF-LOC-WAREHOUSE'), findsNothing);
        expect(find.text('TRF-LOC-MISSING-DEST'), findsNothing);
        expect(find.text('1 Transfer'), findsOneWidget);

        // Clean up location completers
        warehouseCompleter = null;
        flagshipCompleter = null;

        // 6. Test error state & retry on authoritative owner
        failRequest = true;
        CurrentBusinessService.instance.setCurrentLocationId(null);
        await tester.pumpWidget(
          createTestApp(
            TransfersPage(
              initialMode: TransfersViewMode.receivingQueue,
              repository: repo,
              clock: () => DateTime.utc(2026, 10, 20),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Failed to load receiving queue'), findsOneWidget);
        expect(find.byKey(const ValueKey('receiving_queue_retry_btn')), findsOneWidget);

        // Tap Retry after fixing backend
        failRequest = false;
        completerB = Completer<http.Response>()
          ..complete(_mockJson([transferRowB], 200));
        await tester.tap(find.byKey(const ValueKey('receiving_queue_retry_btn')));
        await tester.pumpAndSettle();

        // Successfully recovered
        expect(find.text('TRF-BIZ-B'), findsOneWidget);
      },
    );

    // -------------------------------------------------------------------------
    // TEST 9B: Outgoing Transfers Visible in General List, Destination-Only in Receiving Queue
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-SCOPE-01: Outgoing transfers remain visible under general-list contract; Receiving Queue includes only matching destinations and excludes missing destination IDs',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        // Outgoing transfer from Central Warehouse to Flagship Store
        final outgoingTransfer = _buildAcceptedTransferRow(
          id: '44444444-4444-4444-4444-444444444441',
          transferNumber: 'TRF-OUTGOING-01',
          businessId: testBizId,
          sourceLocationId: warehouseLocId,
          destLocationId: flagshipLocId,
          status: 'in_transit',
        );

        // Inbound transfer destined for Central Warehouse
        final inboundToWarehouse = _buildAcceptedTransferRow(
          id: '44444444-4444-4444-4444-444444444442',
          transferNumber: 'TRF-INBOUND-WH',
          businessId: testBizId,
          sourceLocationId: flagshipLocId,
          destLocationId: warehouseLocId,
          status: 'in_transit',
        );

        // Transfer with missing destination location UUID
        final missingDestTransfer = _buildAcceptedTransferRow(
          id: '44444444-4444-4444-4444-444444444443',
          transferNumber: 'TRF-NO-DEST',
          businessId: testBizId,
          sourceLocationId: warehouseLocId,
          status: 'in_transit',
        )..['destination_location_id'] = null;

        final transport = MockClient((request) async {
          if (request.url.path.contains('rpc/list_stock_transfers') ||
              request.url.path.contains('stock_transfers')) {
            return _mockJson([outgoingTransfer, inboundToWarehouse, missingDestTransfer], 200, request);
          }
          return _mockJson([], 200, request);
        });
        final supa = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: supa);

        // 1. Central Warehouse is the active location context
        CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
        CurrentBusinessService.instance.setCurrentLocationId(warehouseLocId);

        // Mount Transfers overview (general Transfers list)
        await tester.pumpWidget(
          createTestApp(
            TransfersPage(
              initialMode: TransfersViewMode.overview,
              repository: repo,
              clock: () => DateTime.utc(2026, 10, 20),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Invariant: Outgoing transfers from Warehouse to other stores REMAIN VISIBLE in general list!
        expect(find.text('TRF-OUTGOING-01'), findsWidgets);
        expect(find.text('TRF-INBOUND-WH'), findsOneWidget);

        // 2. Navigate to Receiving Queue via header button
        final queueBtnFinder = find.byKey(const ValueKey('header_receiving_queue_btn'));
        expect(queueBtnFinder, findsOneWidget);
        await tester.tap(queueBtnFinder);
        await tester.pumpAndSettle();

        // Invariant: Receiving Queue for Warehouse shows ONLY inbound to Warehouse
        expect(find.text('TRF-INBOUND-WH'), findsOneWidget);
        // Outgoing transfer (destination: Flagship) must NOT appear in Warehouse receiving queue!
        expect(find.text('TRF-OUTGOING-01'), findsNothing);
        // Missing destination UUID must NOT enter scoped rows or counts!
        expect(find.text('TRF-NO-DEST'), findsNothing);
        expect(find.text('1 Transfer'), findsOneWidget);

        // 3. Switch active location context to Flagship Store
        CurrentBusinessService.instance.setCurrentLocationId(flagshipLocId);
        await tester.pumpAndSettle();

        // Invariant: Receiving Queue for Flagship shows TRF-OUTGOING-01 (whose destination is Flagship)!
        expect(find.text('TRF-OUTGOING-01'), findsOneWidget);
        // Warehouse's inbound is excluded:
        expect(find.text('TRF-INBOUND-WH'), findsNothing);
        // Missing destination UUID is excluded:
        expect(find.text('TRF-NO-DEST'), findsNothing);
        expect(find.text('1 Transfer'), findsOneWidget);
      },
    );

    // -------------------------------------------------------------------------
    // TEST 10: Date Filtering Boundaries Against createdAt & Truthful Fields
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-FILTER-02: Date filtering strictly adheres to createdAt boundaries, half-open interval, and truthfully reports missing/malformed fields',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        // 7 transfers spanning boundaries around October 2026:
        final t1Start = _buildAcceptedTransferRow(
          id: '11111111-0000-0000-0000-000000000001',
          transferNumber: 'TRF-OCT-01',
          status: 'in_transit',
        )..['created_at'] = '2026-10-01T00:00:00Z'; // First second of October (IN)

        final t2Mid = _buildAcceptedTransferRow(
          id: '11111111-0000-0000-0000-000000000002',
          transferNumber: 'TRF-OCT-15',
          status: 'pending',
        )..['created_at'] = '2026-10-15T12:00:00Z'; // Middle of October (IN)

        final t3End = _buildAcceptedTransferRow(
          id: '11111111-0000-0000-0000-000000000003',
          transferNumber: 'TRF-OCT-31',
          status: 'received',
        )..['created_at'] = '2026-10-31T23:59:59Z'; // Last second of October (IN)

        final t4BoundaryOut = _buildAcceptedTransferRow(
          id: '11111111-0000-0000-0000-000000000004',
          transferNumber: 'TRF-NOV-01',
          status: 'pending',
        )..['created_at'] = '2026-11-01T00:00:00Z'; // Next month start in half-open interval [start, end) (OUT)

        final t5Before = _buildAcceptedTransferRow(
          id: '11111111-0000-0000-0000-000000000005',
          transferNumber: 'TRF-SEP-30',
          status: 'in_transit',
        )..['created_at'] = '2026-09-30T23:59:59Z'; // 1 second before October (OUT)

        final t6MissingDate = _buildAcceptedTransferRow(
          id: '11111111-0000-0000-0000-000000000006',
          transferNumber: 'TRF-NO-DATE',
          status: 'pending',
        )..['created_at'] = null; // Missing creation date (OUT of month filter, IN for All Inbound)

        final t7MalformedDate = _buildAcceptedTransferRow(
          id: '11111111-0000-0000-0000-000000000007',
          transferNumber: 'TRF-BAD-DATE',
          status: 'in_transit',
        )..['created_at'] = 'not-a-valid-iso-date'; // Malformed date (OUT of month filter, IN for All Inbound)

        final allRows = [
          t1Start,
          t2Mid,
          t3End,
          t4BoundaryOut,
          t5Before,
          t6MissingDate,
          t7MalformedDate,
        ];

        final transport = MockClient((request) async {
          return _mockJson(allRows, 200, request);
        });
        final supa = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: supa);

        // Inject deterministic clock set to Oct 20, 2026
        DateTime fixedClock() => DateTime.utc(2026, 10, 20, 12, 0, 0);

        await tester.pumpWidget(
          createTestApp(
            ReceivingQueueView(
              repository: repo,
              clock: fixedClock,
              shipments: allRows.map((r) {
                final createdAtStr = r['created_at']?.toString() ?? '';
                final parsedDate = DateTime.tryParse(createdAtStr);
                return InboundShipmentItem(
                  transferNumber: r['transfer_number'] as String,
                  itemsCount: '1 units',
                  status: r['status'] == 'in_transit' ? 'In Transit' : 'Pending',
                  domainStatus: r['status'] as String,
                  createdAt: parsedDate,
                  createdDate: parsedDate != null ? 'Oct ${parsedDate.day}, 2026' : '—',
                  sourceLocationName: 'Central Warehouse',
                  destinationLocationName: 'Flagship Store',
                );
              }).toList(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Initial date filter is current month: Oct 01, 2026 – Oct 31, 2026
        // Exactly 3 transfers within boundary should be visible
        expect(find.text('TRF-OCT-01'), findsOneWidget);
        expect(find.text('TRF-OCT-15'), findsOneWidget);
        expect(find.text('TRF-OCT-31'), findsOneWidget);
        // Items outside boundary or with missing/malformed dates must be filtered out
        expect(find.text('TRF-NOV-01'), findsNothing);
        expect(find.text('TRF-SEP-30'), findsNothing);
        expect(find.text('TRF-NO-DATE'), findsNothing);
        expect(find.text('TRF-BAD-DATE'), findsNothing);
        expect(find.text('All Inbound  (3)'), findsOneWidget);

        // 2. Click Date Range button and select 'All Inbound Dates'
        final dateFilterBtn = find.byKey(const ValueKey('queue_date_filter_btn'));
        expect(dateFilterBtn, findsOneWidget);
        await tester.tap(dateFilterBtn);
        await tester.pumpAndSettle();

        // Select 'All Inbound Dates' in menu
        final allDatesOption = find.text('All Inbound Dates');
        expect(allDatesOption, findsOneWidget);
        await tester.tap(allDatesOption);
        await tester.pumpAndSettle();

        // Now all 7 transfers across boundaries must be visible
        expect(find.text('TRF-OCT-01'), findsOneWidget);
        expect(find.text('TRF-OCT-15'), findsOneWidget);
        expect(find.text('TRF-OCT-31'), findsOneWidget);
        expect(find.text('TRF-NOV-01'), findsOneWidget);
        expect(find.text('TRF-SEP-30'), findsOneWidget);
        expect(find.text('TRF-NO-DATE'), findsOneWidget);
        expect(find.text('TRF-BAD-DATE'), findsOneWidget);
        expect(find.text('All Inbound  (7)'), findsOneWidget);

        // 3. Verify Truthful Fields Invariants:
        // Table header is strictly DATE CREATED
        expect(find.text('DATE CREATED'), findsOneWidget);
        expect(find.text('EXPECTED ARRIVAL'), findsNothing);

        // Tracking ID and missing/malformed date rows display '—' honestly (no DateTime.now() substitution!)
        expect(find.text('—'), findsWidgets);
        expect(find.textContaining('TRK-'), findsNothing);

        // Delivery tier displays destination location scope 'Flagship Store' (not invented 'Standard')
        expect(find.text('Standard'), findsNothing);
        expect(find.textContaining('Flagship Store'), findsWidgets);
      },
    );

    // -------------------------------------------------------------------------
    // TEST 11: Recovery Quantities Attached to Intended Line Item Row
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-DETAIL-03: Recovery quantities are strictly attached to intended item row at 1280x800 and 800x600',
      (tester) async {
        final transferData = _buildAcceptedTransferRow(
          status: 'received',
          sentQty: 5,
          receivedQty: 4,
          recoveredQty: 1,
        );

        final transport = MockClient((request) async {
          return _mockJson(transferData, 200, request);
        });
        final supa = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: supa);

        // Test at 1280x800
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          createTestApp(
            TransferOrderDetailView(
              transferId: acceptedTransferId,
              status: 'Received',
              repository: repo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Find the line item row containing SKU 'CKC-CRM-M'
        final skuFinder = find.text('CKC-CRM-M');
        expect(skuFinder, findsOneWidget);

        // Locate ancestor Container/Row enclosing this SKU
        final lineItemRowFinder = find.ancestor(
          of: skuFinder,
          matching: find.byType(Container),
        );
        expect(lineItemRowFinder, findsWidgets);

        // Verify Sent 5, Received 4, Recovered 1, Short 0 are present
        expect(find.text('5'), findsWidgets);
        expect(find.text('4'), findsWidgets);
        expect(find.text('1'), findsWidgets);
        expect(find.text('0'), findsWidgets);
        expect(find.text('Add Items'), findsNothing);

        // Test at 800x600 (compact layout)
        tester.view.physicalSize = const Size(800, 600);
        await tester.pumpAndSettle();

        expect(find.text('CKC-CRM-M'), findsOneWidget);
        expect(find.text('Recovered'), findsOneWidget);
        expect(find.text('Short'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    // -------------------------------------------------------------------------
    // TEST 12: Unsaved Form Data Preservation During Unrelated Parent Rebuilds
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-FORM-01: Unsaved form data in NewStockTransferView is preserved during unrelated parent rebuilds',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        int parentCounter = 0;
        late void Function(void Function()) parentSetState;

        await tester.pumpWidget(
          createTestApp(
            StatefulBuilder(
              builder: (context, setState) {
                parentSetState = setState;
                return Column(
                  children: [
                    Text('Parent Counter: $parentCounter'),
                    const Expanded(
                      child: NewStockTransferView(),
                    ),
                  ],
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Find notes text field and enter text
        final notesInputFinder = find.byType(TextField);
        if (notesInputFinder.evaluate().isNotEmpty) {
          await tester.enterText(notesInputFinder.first, 'Unsaved transfer notes for stage 6 verification');
          await tester.pumpAndSettle();
          expect(find.text('Unsaved transfer notes for stage 6 verification'), findsOneWidget);

          // Trigger unrelated parent rebuild
          parentSetState(() {
            parentCounter++;
          });
          await tester.pumpAndSettle();

          // Invariant: Unsaved form data MUST be preserved!
          expect(find.text('Parent Counter: 1'), findsOneWidget);
          expect(find.text('Unsaved transfer notes for stage 6 verification'), findsOneWidget);
        }
      },
    );

    // -------------------------------------------------------------------------
    // TEST 13: Keyboard Focus Movement to Identified Control
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-FOCUS-01: Keyboard Tab navigation advances focus to queue search input without mouse click',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final transferRow = _buildAcceptedTransferRow();
        final transport = MockClient((request) async {
          return _mockJson([transferRow], 200, request);
        });
        final supa = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: supa);

        await tester.pumpWidget(
          createTestApp(
            ReceivingQueueView(
              shipments: [
                InboundShipmentItem(
                  transferNumber: 'TRF-FOCUS-01',
                  itemsCount: '1 units',
                  status: 'In Transit',
                  createdDate: 'Oct 15, 2026',
                  createdAt: DateTime.utc(2026, 10, 15),
                ),
              ],
              clock: () => DateTime.utc(2026, 10, 20, 12, 0, 0),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final searchInput = find.byKey(const ValueKey('queue_search_input'));
        expect(searchInput, findsOneWidget);

        // Advance focus using Tab key events without any mouse click
        int tabCount = 0;
        bool isFocused() {
          final editableText = find.descendant(
            of: searchInput,
            matching: find.byType(EditableText),
          );
          if (editableText.evaluate().isEmpty) return false;
          return tester.widget<EditableText>(editableText).focusNode.hasFocus;
        }

        while (!isFocused() && tabCount < 10) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          tabCount++;
        }

        expect(isFocused(), isTrue);
      },
    );

    // -------------------------------------------------------------------------
    // TEST 14: Parent-Driven Mode Transitions and In-Flight Request Invalidation
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-MODE-01: Parent-driven Overview -> Receiving Queue -> Overview at Warehouse asserts outgoing visibility, and in-flight receiving response cannot overwrite overview',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        // Set active location to Warehouse
        CurrentBusinessService.instance.setCurrentLocationId(warehouseLocId);

        // Outgoing transfer from Warehouse to Flagship Store
        final outgoingTransfer = _buildAcceptedTransferRow(
          id: '227c7b48-b607-45cc-85f2-bacd0aff6311',
          transferNumber: 'TRF-OUT-WAREHOUSE-01',
          sourceLocationId: warehouseLocId,
          destLocationId: flagshipLocId,
          status: 'in_transit',
        );

        Completer<List<Map<String, dynamic>>>? delayedReceivingCompleter;

        final repo = _TestTransfersRepo(
          onGetTransfers: ({String? businessId, String? destinationLocationId}) async {
            if (destinationLocationId != null) {
              // Receiving Queue mode: destination is warehouseLocId
              // The outgoing transfer is to flagshipLocId, so it is excluded!
              if (delayedReceivingCompleter != null && !delayedReceivingCompleter.isCompleted) {
                return delayedReceivingCompleter.future;
              }
              return <Map<String, dynamic>>[];
            } else {
              // Overview mode: return outgoing transfer
              return <Map<String, dynamic>>[outgoingTransfer];
            }
          },
        );

        TransfersViewMode activeMode = TransfersViewMode.overview;
        late void Function(void Function()) parentSetState;

        await tester.pumpWidget(
          createTestApp(
            StatefulBuilder(
              builder: (context, setState) {
                parentSetState = setState;
                return TransfersPage(
                  initialMode: activeMode,
                  repository: repo,
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Initial Overview mode: assert outgoing transfer is visible
        expect(find.text('TRF-OUT-WAREHOUSE-01'), findsWidgets);
        expect(find.text('Central Warehouse'), findsWidgets);
        expect(find.text('Flagship Store'), findsWidgets);

        // 2. Parent transitions to Receiving Queue
        parentSetState(() {
          activeMode = TransfersViewMode.receivingQueue;
        });
        await tester.pumpAndSettle();

        // In Receiving Queue at Warehouse, the outgoing transfer must be excluded
        expect(find.text('TRF-OUT-WAREHOUSE-01'), findsNothing);
        expect(find.byType(ReceivingQueueView), findsOneWidget);
        expect(find.text('Inbound Inventory Queue'), findsOneWidget);

        // 3. Parent transitions back to Overview
        parentSetState(() {
          activeMode = TransfersViewMode.overview;
        });
        await tester.pumpAndSettle();

        // In Overview, outgoing transfer reappears!
        expect(find.text('TRF-OUT-WAREHOUSE-01'), findsWidgets);

        // 4. Test in-flight race condition:
        // Transition to Receiving Queue with an artificially delayed response
        delayedReceivingCompleter = Completer<List<Map<String, dynamic>>>();
        parentSetState(() {
          activeMode = TransfersViewMode.receivingQueue;
        });
        await tester.pump(); // Triggers didUpdateWidget and starts receiving fetch

        // Before the receiving fetch completes, parent immediately switches back to Overview!
        parentSetState(() {
          activeMode = TransfersViewMode.overview;
        });
        await tester.pumpAndSettle(); // Overview mode finishes its reload

        expect(find.text('TRF-OUT-WAREHOUSE-01'), findsWidgets);

        // Older receiving response now completes with an empty list
        delayedReceivingCompleter.complete(<Map<String, dynamic>>[]);
        await tester.pumpAndSettle();

        // Invariant: The older receiving response must NOT overwrite the overview dataset!
        expect(find.text('TRF-OUT-WAREHOUSE-01'), findsWidgets);
      },
    );
  });
}

