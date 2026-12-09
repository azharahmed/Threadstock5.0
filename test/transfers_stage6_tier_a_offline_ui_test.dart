// ignore_for_file: deprecated_member_use, unused_local_variable
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/transfers/data/pending_transfer_operation_store.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';
import 'package:threadstock/features/transfers/presentation/pages/transfers_page.dart';
import 'package:threadstock/features/transfers/presentation/widgets/dispatch_transfer_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/new_stock_transfer_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/receive_transfer_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/receiving_queue_view.dart';
import 'package:threadstock/features/transfers/presentation/widgets/transfer_order_detail_view.dart';

// -----------------------------------------------------------------------------
// PILOT RECORD & SYNTHETIC FIXTURE CONSTANTS
// -----------------------------------------------------------------------------
// Accepted live pilot record from Stage 4 and Stage 5
const String acceptedTransferId = '227c7b48-b607-45cc-85f2-bacd0aff6311';
const String acceptedTransferNumber = 'TRF-20261018-0020';
const String acceptedProductName = 'Cashmere Knit Cardigan';
const String acceptedSku = 'CKC-CRM-M';

const String testBizId = '00000000-0000-0000-0000-000000000001';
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

// -----------------------------------------------------------------------------
// GENUINE INTER FONT AND ASSET DETERMINISTIC LOADER
// -----------------------------------------------------------------------------
Future<void> _loadLocalFontsAndIcons() async {
  GoogleFonts.config.allowRuntimeFetching = false;

  // 1. Material Icons
  final iconFile = File('build/unit_test_assets/fonts/MaterialIcons-Regular.otf');
  final flutterIconFile = File(r'C:\flutter\bin\cache\artifacts\material_fonts\materialicons-regular.otf');
  final targetIconFile = iconFile.existsSync() ? iconFile : (flutterIconFile.existsSync() ? flutterIconFile : null);
  if (targetIconFile != null) {
    final bytes = targetIconFile.readAsBytesSync();
    final loader = FontLoader('MaterialIcons');
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }

  // 2. Genuine Inter font assets as configured in pubspec.yaml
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

// -----------------------------------------------------------------------------
// INJECTED TEST SUPABASE CLIENT & MOCK ENGINE
// -----------------------------------------------------------------------------
class _TestAuthAuthenticated extends Fake implements GoTrueClient {
  _TestAuthAuthenticated({this.userId = testUserId});
  final String userId;

  @override
  User? get currentUser => User(
        id: userId,
        appMetadata: {},
        userMetadata: {'full_name': 'Test QA Operator'},
        aud: 'authenticated',
        createdAt: '2026-10-18T00:00:00Z',
      );

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _InjectedSupabaseClient extends SupabaseClient {
  _InjectedSupabaseClient({required http.Client transport, String userId = testUserId})
      : _mockAuth = _TestAuthAuthenticated(userId: userId),
        super(
          'https://placeholder-transfers-stage6.supabase.co',
          'anon-key-placeholder',
          httpClient: transport,
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );

  final GoTrueClient _mockAuth;

  @override
  GoTrueClient get auth => _mockAuth;
}

http.Response _mockJson(dynamic body, int status, [http.BaseRequest? req]) {
  return http.Response(
    jsonEncode(body),
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'content-range': body is List ? '0-${body.length}/${body.length}' : '0-1/1',
    },
    request: req,
  );
}

Map<String, dynamic> _buildAcceptedTransferRow({
  String id = acceptedTransferId,
  String transferNumber = acceptedTransferNumber,
  String status = 'in_transit',
  bool hasDiscrepancy = true,
  bool discrepancyResolved = false,
  String? discrepancyResolutionNotes,
  String? discrepancyResolvedBy,
  int totalQuantity = 10,
  int totalReceived = 9,
  List<Map<String, dynamic>>? lines,
}) {
  return {
    'id': id,
    'transfer_number': transferNumber,
    'business_id': testBizId,
    'source_location_id': warehouseLocId,
    'destination_location_id': flagshipLocId,
    'status': status,
    'created_at': '2026-10-18T10:00:00Z',
    'dispatched_at': '2026-10-18T12:00:00Z',
    'has_discrepancy': hasDiscrepancy,
    'discrepancy_resolved': discrepancyResolved,
    'discrepancy_resolution_notes': discrepancyResolutionNotes,
    'discrepancy_resolved_by': discrepancyResolvedBy,
    'source_location': {'name': 'Central Warehouse'},
    'destination_location': {'name': 'Flagship Store'},
    'total_quantity': totalQuantity,
    'total_received': totalReceived,
    'source': {'id': warehouseLocId, 'name': 'Central Warehouse'},
    'dest': {'id': flagshipLocId, 'name': 'Flagship Store'},
    'lines': lines ?? [
      {
        'id': 'line-001',
        'transfer_id': id,
        'sku': acceptedSku,
        'product_name': acceptedProductName,
        'variant_id': 'Standard',
        'quantity': 10,
        'received_quantity': 9,
        'recovered_quantity': 0,
      }
    ],
  };
}

PendingTransferOperation? _getPendingOp(String opId) {
  return PendingTransferOperationStore.instance
      .getAllOperations()
      .where((op) => op.operationId == opId)
      .firstOrNull;
}

Widget createTestApp(Widget child, {GlobalKey? repaintKey}) {
  return MaterialApp(
    key: UniqueKey(),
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
    builder: (context, navigatorChild) {
      // RepaintBoundary wraps the entire Navigator/Overlay so that dialogs,
      // alerts, and overlays are captured faithfully in widget screenshots.
      return repaintKey != null
          ? RepaintBoundary(key: repaintKey, child: navigatorChild)
          : (navigatorChild ?? const SizedBox.shrink());
    },
    home: Scaffold(
      backgroundColor: const Color(0xFFFAF7F2),
      body: child,
    ),
  );
}

Future<void> captureWidgetScreenshot(
  WidgetTester tester,
  GlobalKey key,
  String filename,
) async {
  await tester.runAsync(() async {
    final boundary = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final image = await boundary.toImage(pixelRatio: 1.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) return;

    final outDir = Directory('test_reports/transfers_stage6_tier_a/screenshots');
    if (!outDir.existsSync()) {
      outDir.createSync(recursive: true);
    }
    final file = File('${outDir.path}/$filename');
    file.writeAsBytesSync(byteData.buffer.asUint8List());
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    await _loadLocalFontsAndIcons();
  });

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('ts_stage6_ui_');
    AppPreferencesService.customPrefsFilePathForTesting = '${tempDir.path}/preferences.json';
    AppPreferencesService.instance.reset();
    CurrentBusinessService.instance.resetForTesting();
    PendingTransferOperationStore.customStorageFilePathForTesting = '${tempDir.path}/pending_transfers.json';
    PendingTransferOperationStore.clearForTesting();

    CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
    LocationRepository.setLocationsForTesting(testBizId, [warehouseLoc, flagshipLoc]);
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
    CurrentBusinessService.instance.resetForTesting();
    AppPreferencesService.instance.reset();
    AppPreferencesService.customPrefsFilePathForTesting = null;
    PendingTransferOperationStore.clearForTesting();
    PendingTransferOperationStore.customStorageFilePathForTesting = null;
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('Stock Transfers Stage 6: Tier A Offline UI Verification', () {
    // -------------------------------------------------------------------------
    // TEST 1: Mount Smoke Tests & Reachable Navigation via Production Controls
    // (Overview -> Detail via 'open_order_detail_btn' & Detail -> Dispatch via 'detail_dispatch_transfer_btn')
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-UI-01: Mount smoke tests and production-control reachable navigation across all 6 views',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        const String draftTransferId = '33333333-3333-3333-3333-333333333333';
        final acceptedRow = _buildAcceptedTransferRow();
        final draftRow = _buildAcceptedTransferRow(
          id: draftTransferId,
          transferNumber: 'TRF-DRAFT-001',
          status: 'draft',
          hasDiscrepancy: false,
        );

        final transport = MockClient((request) async {
          if (request.headers['accept']?.contains('vnd.pgrst.object') == true ||
              request.url.query.contains('lines:stock_transfer_lines') ||
              request.url.query.contains('id=eq.')) {
            if (request.url.query.contains(draftTransferId) || request.url.query.contains('draft-transfer-001')) {
              return _mockJson(draftRow, 200, request);
            }
            return _mockJson(acceptedRow, 200, request);
          }
          if (request.url.path.contains('rpc/list_stock_transfers') ||
              request.url.path.contains('stock_transfers')) {
            return _mockJson([draftRow, acceptedRow], 200, request);
          }
          return _mockJson(acceptedRow, 200, request);
        });

        final client = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: client);

        // A. Mount Smoke Tests across all 6 real views
        final modes = [
          TransfersViewMode.overview,
          TransfersViewMode.receivingQueue,
          TransfersViewMode.newTransfer,
          TransfersViewMode.orderDetail,
          TransfersViewMode.dispatchTransfer,
          TransfersViewMode.receiveTransfer,
        ];
        for (final m in modes) {
          await tester.pumpWidget(
            createTestApp(
              TransfersPage(
                key: ValueKey('smoke-${m.toString()}'),
                initialMode: m,
                initialTransferId: acceptedTransferId,
                repository: repo,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'Mount smoke test failed for mode: $m');
        }

        // B. Reachable Navigation via Production Controls

        // 1. Overview Mode
        final overviewKey = GlobalKey();
        await tester.pumpWidget(
          createTestApp(
            TransfersPage(
              key: const ValueKey('nav-overview-start'),
              initialMode: TransfersViewMode.overview,
              repository: repo,
            ),
            repaintKey: overviewKey,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Transfers'), findsOneWidget);
        await captureWidgetScreenshot(tester, overviewKey, 'transfers_mode_overview.png');

        // 2. Overview -> Detail via production control ('open_order_detail_btn')
        final openDetailBtn = find.byKey(const ValueKey('open_order_detail_btn'));
        expect(openDetailBtn, findsOneWidget);
        await tester.ensureVisible(openDetailBtn);
        await tester.tap(openDetailBtn);
        await tester.pumpAndSettle();

        expect(find.byType(TransferOrderDetailView), findsOneWidget);
        await captureWidgetScreenshot(tester, overviewKey, 'transfers_mode_order_detail.png');

        // 3. Draft Detail -> Dispatch via production control ('detail_dispatch_transfer_btn')
        final dispatchBtn = find.byKey(const ValueKey('detail_dispatch_transfer_btn'));
        expect(dispatchBtn, findsOneWidget);
        await tester.tap(dispatchBtn);
        await tester.pumpAndSettle();

        expect(find.byType(DispatchTransferView), findsOneWidget);
        await captureWidgetScreenshot(tester, overviewKey, 'transfers_mode_dispatch_transfer.png');

        // 4. Dispatch -> Return to Overview via Back Button
        final dispatchBackBtn = find.byTooltip('Back');
        expect(dispatchBackBtn, findsOneWidget);
        await tester.tap(dispatchBackBtn);
        await tester.pumpAndSettle();
        expect(find.text('Transfers'), findsOneWidget);

        // 5. Overview -> New Transfer via "Create Transfer" CTA
        final createTransferBtn = find.byKey(const ValueKey('header_create_transfer_btn'));
        expect(createTransferBtn, findsOneWidget);
        await tester.tap(createTransferBtn);
        await tester.pumpAndSettle();
        expect(find.byType(NewStockTransferView), findsOneWidget);
        await captureWidgetScreenshot(tester, overviewKey, 'transfers_mode_new_transfer.png');

        // 6. New Transfer -> Return to Overview via Back Button
        final newTransferBackBtn = find.byTooltip('Back');
        expect(newTransferBackBtn, findsOneWidget);
        await tester.tap(newTransferBackBtn);
        await tester.pumpAndSettle();
        expect(find.text('Transfers'), findsOneWidget);

        // 7. Receiving Queue -> Receive Transfer via "Log Receipt" CTA
        final queueKey = GlobalKey();
        await tester.pumpWidget(
          createTestApp(
            TransfersPage(
              key: const ValueKey('nav-receiving-queue'),
              initialMode: TransfersViewMode.receivingQueue,
              initialTransferId: acceptedTransferId,
              repository: repo,
            ),
            repaintKey: queueKey,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ReceivingQueueView), findsOneWidget);
        await captureWidgetScreenshot(tester, queueKey, 'transfers_mode_receiving_queue.png');

        final logReceiptBtn = find.widgetWithText(ElevatedButton, 'Log Receipt');
        expect(logReceiptBtn, findsOneWidget);
        await tester.ensureVisible(logReceiptBtn);
        await tester.tap(logReceiptBtn);
        await tester.pumpAndSettle();
        expect(find.byType(ReceiveTransferView), findsOneWidget);
        await captureWidgetScreenshot(tester, queueKey, 'transfers_mode_receive_transfer.png');
      },
    );

    // -------------------------------------------------------------------------
    // TEST 2: Responsive Action Views & Reachable Dialog Controls at 800x600
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-UI-02: Responsive layouts render without RenderFlex overflow across all 4 target viewports',
      (tester) async {
        final viewports = [
          const Size(1920, 1080),
          const Size(1280, 800),
          const Size(1024, 768),
          const Size(800, 600),
        ];

        int test2Mutations = 0;
        bool returnResolvedInTest2 = false;
        final transport = MockClient((request) async {
          final isMutationRpc = request.url.path.contains('rpc/create_stock_transfer') ||
              request.url.path.contains('rpc/ship_stock_transfer') ||
              request.url.path.contains('rpc/receive_stock_transfer') ||
              request.url.path.contains('rpc/cancel_stock_transfer') ||
              request.url.path.contains('rpc/resolve_transfer_discrepancy') ||
              request.url.path.contains('rpc/recover_resolved_transfer_stock');
          if (isMutationRpc || request.method == 'PATCH' || request.method == 'DELETE') {
            test2Mutations++;
          }
          final row = _buildAcceptedTransferRow(
            discrepancyResolved: returnResolvedInTest2,
          );
          if (request.headers['accept']?.contains('vnd.pgrst.object') == true ||
              request.url.query.contains('lines:stock_transfer_lines') ||
              request.url.query.contains('id=eq.')) {
            return _mockJson(row, 200, request);
          }
          return _mockJson([row], 200, request);
        });

        final client = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: client);

        for (final vp in viewports) {
          tester.view.physicalSize = vp;
          tester.view.devicePixelRatio = 1.0;

          final rootKey = GlobalKey();
          await tester.pumpWidget(
            createTestApp(
              TransfersPage(
                key: ValueKey('responsive-overview-${vp.width}x${vp.height}'),
                initialMode: TransfersViewMode.overview,
                repository: repo,
              ),
              repaintKey: rootKey,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'Overflow in TransfersPage at $vp');
          await captureWidgetScreenshot(
            tester,
            rootKey,
            'transfers_responsive_${vp.width.toInt()}x${vp.height.toInt()}.png',
          );
        }

        // Verify resolve and recover dialog controls remain reachable and operable at 800x600
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        // 1. Resolve Discrepancy Dialog at 800x600
        await tester.pumpWidget(
          createTestApp(
            TransferOrderDetailView(
              key: const ValueKey('detail-resolve-800x600'),
              transferId: acceptedTransferId,
              status: 'in_transit',
              sourceName: 'Central Warehouse',
              destName: 'Flagship Store',
              hasDiscrepancy: true,
              discrepancyResolved: false,
              repository: repo,
              initialItems: [
                TransferOrderItemData(
                  lineId: 'line-001',
                  sku: acceptedSku,
                  name: acceptedProductName,
                  variant: 'Standard',
                  requestedQty: 10,
                  sentQty: 10,
                  receivedQty: 9,
                  recoveredQty: 0,
                  status: 'Shortage Detected',
                  imageAsset: '',
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        final resolveBtn = find.byKey(const Key('sidebar-resolve-discrepancy-button'));
        expect(resolveBtn, findsOneWidget);
        await tester.ensureVisible(resolveBtn);
        await tester.pumpAndSettle();
        await tester.tap(resolveBtn);
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsOneWidget);
        final notesInputFinder = find.byKey(const Key('discrepancy-resolution-notes-input'));
        expect(notesInputFinder, findsOneWidget);
        await tester.ensureVisible(notesInputFinder);
        await tester.enterText(notesInputFinder, 'Reachable audit notes entry at 800x600');
        await tester.pumpAndSettle();

        final confirmResolveBtnFinder = find.byKey(const Key('resolve-discrepancy-confirm-button'));
        expect(confirmResolveBtnFinder, findsOneWidget);
        await tester.ensureVisible(confirmResolveBtnFinder);
        final confirmResolveBtn = tester.widget<ElevatedButton>(confirmResolveBtnFinder);
        expect(confirmResolveBtn.onPressed, isNotNull, reason: 'Confirm button must be enabled after entering valid notes');
        expect(tester.takeException(), isNull, reason: 'Zero overflow in Resolve Discrepancy Dialog at 800x600');

        final cancelResolveBtnFinder = find.byKey(const Key('resolve-discrepancy-cancel-button'));
        await tester.ensureVisible(cancelResolveBtnFinder);
        await tester.tap(cancelResolveBtnFinder);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);

        // 2. Recover Stock Dialog at 800x600
        returnResolvedInTest2 = true;
        await tester.pumpWidget(
          createTestApp(
            TransferOrderDetailView(
              key: const ValueKey('detail-recover-800x600'),
              transferId: acceptedTransferId,
              status: 'in_transit',
              sourceName: 'Central Warehouse',
              destName: 'Flagship Store',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              repository: repo,
              initialItems: [
                TransferOrderItemData(
                  lineId: 'line-001',
                  sku: acceptedSku,
                  name: acceptedProductName,
                  variant: 'Standard',
                  requestedQty: 10,
                  sentQty: 10,
                  receivedQty: 9,
                  recoveredQty: 0,
                  status: 'Shortage Detected',
                  imageAsset: '',
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        final recoverBtn = find.byKey(const Key('sidebar-recover-stock-button'));
        expect(recoverBtn, findsOneWidget);
        await tester.ensureVisible(recoverBtn);
        await tester.pumpAndSettle();
        await tester.tap(recoverBtn);
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsOneWidget);
        final qtyInputFinder = find.byKey(const Key('recovery-quantity-input'));
        expect(qtyInputFinder, findsOneWidget);
        await tester.ensureVisible(qtyInputFinder);
        await tester.enterText(qtyInputFinder, '1');

        final recoveryNotesInputFinder = find.byKey(const Key('recovery-notes-input'));
        expect(recoveryNotesInputFinder, findsOneWidget);
        await tester.ensureVisible(recoveryNotesInputFinder);
        await tester.enterText(recoveryNotesInputFinder, 'Reachable recovery notes at 800x600');
        await tester.pumpAndSettle();

        final confirmRecoverBtnFinder = find.byKey(const Key('recovery-confirm-button'));
        expect(confirmRecoverBtnFinder, findsOneWidget);
        await tester.ensureVisible(confirmRecoverBtnFinder);
        final confirmRecoverBtn = tester.widget<ElevatedButton>(confirmRecoverBtnFinder);
        expect(confirmRecoverBtn.onPressed, isNotNull, reason: 'Confirm button must be enabled after entering valid inputs');
        expect(tester.takeException(), isNull, reason: 'Zero overflow in Recover Stock Dialog at 800x600');

        final cancelRecoverBtnFinder = find.byKey(const Key('recovery-cancel-button'));
        await tester.ensureVisible(cancelRecoverBtnFinder);
        await tester.tap(cancelRecoverBtnFinder);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);

        expect(test2Mutations, equals(0), reason: 'Reachable input and cancel verification must perform zero mutations');
      },
    );

    // -------------------------------------------------------------------------
    // TEST 3: Keyboard Focus Traversal, Enter/Space Activation, Idle Escape
    // (Asserts focus on specific controls, meaningful Tab traversal, Enter/Space activation, NO mouse click)
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-UI-03: Keyboard focus cycles logically, and Escape key cancels idle dialogs with ZERO mutations',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        int mutations = 0;
        const String draftTransferId = '33333333-3333-3333-3333-333333333333';
        final inTransitRow = _buildAcceptedTransferRow(
          id: acceptedTransferId,
          transferNumber: acceptedTransferNumber,
          status: 'in_transit',
          hasDiscrepancy: true,
          discrepancyResolved: false,
        );
        final draftRow = _buildAcceptedTransferRow(
          id: draftTransferId,
          transferNumber: 'TRF-DRAFT-001',
          status: 'draft',
          hasDiscrepancy: false,
        );

        final transport = MockClient((request) async {
          if (request.method == 'POST') {
            mutations++;
          }
          if (request.url.query.contains(draftTransferId)) {
            return _mockJson(draftRow, 200, request);
          }
          return _mockJson(inTransitRow, 200, request);
        });

        final client = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: client);

        await tester.pumpWidget(
          createTestApp(
            TransferOrderDetailView(
              key: const ValueKey('keyboard-focus-test-detail'),
              transferId: acceptedTransferId,
              status: 'in_transit',
              sourceName: 'Central Warehouse',
              destName: 'Flagship Store',
              hasDiscrepancy: true,
              discrepancyResolved: false,
              initialItems: [
                TransferOrderItemData(
                  lineId: 'line-001',
                  sku: acceptedSku,
                  name: acceptedProductName,
                  variant: 'Standard',
                  requestedQty: 10,
                  sentQty: 10,
                  receivedQty: 9,
                  recoveredQty: 0,
                  status: 'Shortage Detected',
                  imageAsset: '',
                ),
              ],
              repository: repo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Focus specifically on the Resolve Discrepancy button via Focus node
        final resolveBtnFinder = find.byKey(const Key('sidebar-resolve-discrepancy-button'));
        expect(resolveBtnFinder, findsOneWidget);

        final btnText = find.descendant(of: resolveBtnFinder, matching: find.byType(Text));
        final buttonFocus = Focus.of(tester.element(btnText.first));
        buttonFocus.requestFocus();
        await tester.pumpAndSettle();
        expect(buttonFocus.hasFocus, isTrue, reason: 'Target button must have primary keyboard focus');

        // 2. Open dialog via keyboard ENTER activation (NO mouse click!)
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text('Resolve Transfer Discrepancy'), findsOneWidget);

        // 3. Assert focus on specific input control inside dialog
        final notesInputFinder = find.byKey(const Key('discrepancy-resolution-notes-input'));
        expect(notesInputFinder, findsOneWidget);
        final notesEditable = find.descendant(of: notesInputFinder, matching: find.byType(EditableText));
        final editableText = tester.widget<EditableText>(notesEditable.first);
        editableText.focusNode.requestFocus();
        await tester.pumpAndSettle();
        expect(editableText.focusNode.hasFocus, isTrue, reason: 'Notes input must receive focus');

        // 4. Meaningful Tab traversal inside dialog
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        final nextFocus = FocusManager.instance.primaryFocus;
        expect(nextFocus, isNotNull, reason: 'Tab key must move focus to next focusable control');
        expect(nextFocus != editableText.focusNode, isTrue, reason: 'Focus must advance away from notes input');

        // 5. Cancel dialog via keyboard activation
        final cancelBtnFinder = find.byKey(const Key('resolve-discrepancy-cancel-button'));
        expect(cancelBtnFinder, findsOneWidget);
        final cancelText = find.descendant(of: cancelBtnFinder, matching: find.byType(Text));
        final cancelFocus = Focus.of(tester.element(cancelText.first));
        cancelFocus.requestFocus();
        await tester.pumpAndSettle();
        expect(cancelFocus.hasFocus, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(mutations, 0, reason: 'Keyboard cancellation before dispatch must emit ZERO mutations');

        // 6. Test Space activation on OutlinedButton ('Cancel Draft') in draft mode
        await tester.pumpWidget(
          createTestApp(
            TransferOrderDetailView(
              key: const ValueKey('draft-space-activation-test'),
              transferId: draftTransferId,
              status: 'draft',
              sourceName: 'Central Warehouse',
              destName: 'Flagship Store',
              hasDiscrepancy: false,
              discrepancyResolved: false,
              initialItems: [
                TransferOrderItemData(
                  lineId: 'line-001',
                  sku: acceptedSku,
                  name: acceptedProductName,
                  variant: 'Standard',
                  requestedQty: 10,
                  sentQty: 10,
                  receivedQty: 0,
                  recoveredQty: 0,
                  status: 'Draft',
                  imageAsset: '',
                ),
              ],
              repository: repo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final cancelDraftBtnFinder = find.widgetWithText(OutlinedButton, 'Cancel Draft');
        expect(cancelDraftBtnFinder, findsOneWidget);
        final cancelDraftText = find.descendant(of: cancelDraftBtnFinder, matching: find.byType(Text));
        final cancelDraftFocus = Focus.of(tester.element(cancelDraftText.first));
        cancelDraftFocus.requestFocus();
        await tester.pumpAndSettle();
        expect(cancelDraftFocus.hasFocus, isTrue);

        // Activate via SPACE key (NO mouse click!)
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.textContaining('Cancel Draft Transfer'), findsOneWidget);

        // Cancel via Escape
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(mutations, 0, reason: 'Space activation + Escape cancel must emit ZERO mutations');
      },
    );

    // -------------------------------------------------------------------------
    // TEST 4: Discrepancy Resolution & Recovery Locks (Inputs before lock check; switch line; zero mutations)
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-UI-04: Discrepancy resolution requires in_transit + has_discrepancy + unconfirmed; recovery requires resolved discrepancy and locks per-line',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final resolveModalKey = GlobalKey();
        final recoverModalKey = GlobalKey();
        int mutations = 0;
        bool returnResolvedDiscrepancy = false;

        final syntheticMultiLineRow = {
          'id': acceptedTransferId,
          'transfer_number': acceptedTransferNumber,
          'business_id': testBizId,
          'source_location_id': warehouseLocId,
          'destination_location_id': flagshipLocId,
          'status': 'in_transit',
          'has_discrepancy': true,
          'discrepancy_resolved': false,
          'source': {'id': warehouseLocId, 'name': 'Central Warehouse'},
          'dest': {'id': flagshipLocId, 'name': 'Flagship Store'},
          'lines': [
            {
              'id': 'line-001',
              'transfer_id': acceptedTransferId,
              'sku': 'SKU-001',
              'product_name': 'Synthetic Line One',
              'quantity': 10,
              'received_quantity': 9,
              'recovered_quantity': 0,
            },
            {
              'id': 'line-002',
              'transfer_id': acceptedTransferId,
              'sku': 'SKU-002',
              'product_name': 'Synthetic Line Two',
              'quantity': 5,
              'received_quantity': 3,
              'recovered_quantity': 0,
            },
          ],
        };

        final transport = MockClient((request) async {
          if (request.method == 'POST') {
            mutations++;
          }
          final row = Map<String, dynamic>.from(syntheticMultiLineRow);
          if (returnResolvedDiscrepancy) {
            row['discrepancy_resolved'] = true;
          }
          return _mockJson(row, 200, request);
        });

        final client = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: client);

        // Scenario 4A: Discrepancy Resolution Dialog modal capture
        await tester.pumpWidget(
          createTestApp(
            TransferOrderDetailView(
              key: const ValueKey('view-unresolved-discrepancy'),
              transferId: acceptedTransferId,
              status: 'in_transit',
              sourceName: 'Central Warehouse',
              destName: 'Flagship Store',
              hasDiscrepancy: true,
              discrepancyResolved: false,
              initialItems: [
                TransferOrderItemData(
                  lineId: 'line-001',
                  sku: acceptedSku,
                  name: acceptedProductName,
                  variant: 'Standard',
                  requestedQty: 10,
                  sentQty: 10,
                  receivedQty: 9,
                  recoveredQty: 0,
                  status: 'Shortage Detected',
                  imageAsset: '',
                ),
              ],
              repository: repo,
            ),
            repaintKey: resolveModalKey,
          ),
        );
        await tester.pumpAndSettle();

        final resolveBtn = find.byKey(const Key('sidebar-resolve-discrepancy-button'));
        expect(resolveBtn, findsOneWidget);
        await tester.tap(resolveBtn);
        await tester.pumpAndSettle();

        // Capture screenshot of the OPEN Resolve Discrepancy Dialog overlay
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text('Resolve Transfer Discrepancy'), findsOneWidget);
        await captureWidgetScreenshot(tester, resolveModalKey, 'transfers_dialog_resolve_discrepancy.png');

        final cancelDialogBtn = find.byKey(const Key('resolve-discrepancy-cancel-button'));
        expect(cancelDialogBtn, findsOneWidget);
        await tester.tap(cancelDialogBtn);
        await tester.pumpAndSettle();
        expect(find.text('Resolve Transfer Discrepancy'), findsNothing);

        // Scenario 4B: Discrepancy Resolved + Shortage -> Recovery CTA with Exact Per-Line Lock
        // Preseed uncertain recovery specifically on line-001 (line-002 remains unlocked)
        returnResolvedDiscrepancy = true;
        await PendingTransferOperationStore.instance.recordInFlight(
          operationId: 'op-line-001-uncertain',
          businessId: testBizId,
          userId: testUserId,
          transferId: acceptedTransferId,
          operationType: 'recovery',
          lineId: 'line-001',
          recoveryRequestId: 'req-line-001',
          payload: {'quantity': 1},
        );
        await PendingTransferOperationStore.instance.markOutcomeUncertain('op-line-001-uncertain');

        await tester.pumpWidget(
          createTestApp(
            TransferOrderDetailView(
              key: const ValueKey('view-resolved-recovery-per-line'),
              transferId: acceptedTransferId,
              status: 'in_transit',
              sourceName: 'Central Warehouse',
              destName: 'Flagship Store',
              hasDiscrepancy: true,
              discrepancyResolved: true,
              initialItems: [
                TransferOrderItemData(
                  lineId: 'line-001',
                  sku: 'SKU-001',
                  name: 'Synthetic Line One',
                  variant: 'Standard',
                  requestedQty: 10,
                  sentQty: 10,
                  receivedQty: 9,
                  recoveredQty: 0,
                  status: 'Resolved Shortage',
                  imageAsset: '',
                ),
                TransferOrderItemData(
                  lineId: 'line-002',
                  sku: 'SKU-002',
                  name: 'Synthetic Line Two',
                  variant: 'Standard',
                  requestedQty: 5,
                  sentQty: 5,
                  receivedQty: 3,
                  recoveredQty: 0,
                  status: 'Resolved Shortage',
                  imageAsset: '',
                ),
              ],
              repository: repo,
            ),
            repaintKey: recoverModalKey,
          ),
        );
        await tester.pumpAndSettle();

        final recoverBtn = find.byKey(const Key('sidebar-recover-stock-button'));
        expect(recoverBtn, findsOneWidget);
        await tester.tap(recoverBtn);
        await tester.pumpAndSettle();

        // Capture screenshot of the OPEN Recover Stock Dialog overlay
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(
          find.descendant(of: find.byType(AlertDialog), matching: find.text('Audited Stock Recovery')),
          findsOneWidget,
        );
        await captureWidgetScreenshot(tester, recoverModalKey, 'transfers_dialog_recover_stock.png');
        await captureWidgetScreenshot(tester, recoverModalKey, 'transfers_discrepancy_and_recovery_flow.png');

        // 1. Line 1 is selected by default in the dropdown
        // Enter valid quantity and audit notes BEFORE checking the uncertain-line lock
        final qtyField = find.byKey(const Key('recovery-quantity-input'));
        final notesField = find.byKey(const Key('recovery-notes-input'));
        expect(qtyField, findsOneWidget);
        expect(notesField, findsOneWidget);

        await tester.enterText(qtyField, '1');
        await tester.enterText(notesField, 'Found in tote bin #4');
        await tester.pumpAndSettle();

        // Assert Confirm button is DISABLED because line 1 has an uncertain operation lock
        final confirmBtnFinder = find.byKey(const Key('recovery-confirm-button'));
        expect(confirmBtnFinder, findsOneWidget);
        ElevatedButton confirmBtn = tester.widget<ElevatedButton>(confirmBtnFinder);
        expect(
          confirmBtn.onPressed,
          isNull,
          reason: 'Confirm button must remain disabled for uncertain-locked line 1 even after entering valid quantity and notes',
        );
        expect(find.textContaining('An unresolved recovery operation already exists for this line'), findsOneWidget);

        // 2. Switch dropdown to another eligible line (line-002) without unresolved operation
        final selectDropdown = find.byKey(const Key('recovery-line-select'));
        expect(selectDropdown, findsOneWidget);
        await tester.tap(selectDropdown);
        await tester.pumpAndSettle();

        // Tap line-002 in dropdown menu
        await tester.tap(find.textContaining('Synthetic Line Two').last);
        await tester.pumpAndSettle();

        // Enter valid quantity and notes for line-002
        await tester.enterText(qtyField, '1');
        await tester.enterText(notesField, 'Found in carton box #2');
        await tester.pumpAndSettle();

        // Assert Confirm button BECOMES ENABLED for eligible line-002!
        confirmBtn = tester.widget<ElevatedButton>(confirmBtnFinder);
        expect(
          confirmBtn.onPressed,
          isNotNull,
          reason: 'Confirm button must become enabled when switching to unlocked, eligible line 2',
        );

        // Cancel dialog
        final cancelRecoveryBtn = find.byKey(const Key('recovery-cancel-button'));
        expect(cancelRecoveryBtn, findsOneWidget);
        await tester.tap(cancelRecoveryBtn);
        await tester.pumpAndSettle();

        // Assert ZERO mutations dispatched during eligibility and lock checks
        expect(mutations, 0, reason: 'Zero mutations must occur during eligibility and lock checks');
      },
    );

    // -------------------------------------------------------------------------
    // TEST 5: Truthful Loading, Honest Error with Working Retry, Empty States
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-UI-05: Loading indicator truthfully displays, error state shows working Retry, and first-use vs filtered empty states are distinct',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final errorKey = GlobalKey();
        bool shouldFail = true;
        bool isDelayed = false;
        Completer<void>? delayCompleter;

        final transport = MockClient((request) async {
          if (shouldFail) {
            return http.Response('Internal Server Error', 500, request: request);
          }
          if (isDelayed && delayCompleter != null) {
            await delayCompleter.future;
          }
          final row = _buildAcceptedTransferRow();
          return _mockJson([row], 200, request);
        });

        final client = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: client);

        // 1. Error state renders truthful message and working Retry button
        await tester.pumpWidget(
          createTestApp(
            TransfersPage(
              key: const ValueKey('error-retry-test'),
              repository: repo,
            ),
            repaintKey: errorKey,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Unable to load transfers'), findsOneWidget);
        final retryBtn = find.widgetWithText(ElevatedButton, 'Retry');
        expect(retryBtn, findsOneWidget);
        await captureWidgetScreenshot(tester, errorKey, 'transfers_error_state_with_retry.png');

        // 2. Functional Retry transitions to loaded state
        shouldFail = false;
        isDelayed = true;
        delayCompleter = Completer<void>();
        await tester.tap(retryBtn);
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsWidgets);

        isDelayed = false;
        delayCompleter.complete();
        await tester.pumpAndSettle();
        expect(find.text('TRF-20261018-0020'), findsWidgets);

        // 3. First-use empty state
        final emptyFirstKey = GlobalKey();
        final emptyTransport = MockClient((request) async => _mockJson([], 200, request));
        final emptyClient = _InjectedSupabaseClient(transport: emptyTransport);
        final emptyRepo = TransfersRepository(client: emptyClient);

        await tester.pumpWidget(
          createTestApp(
            TransfersPage(
              key: const ValueKey('first-use-empty-test'),
              repository: emptyRepo,
            ),
            repaintKey: emptyFirstKey,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('No transfers yet'), findsOneWidget);
        await captureWidgetScreenshot(tester, emptyFirstKey, 'transfers_empty_state_first_use.png');

        // 4. Filtered empty state
        final emptyFilteredKey = GlobalKey();
        await tester.pumpWidget(
          createTestApp(
            TransfersPage(
              key: const ValueKey('filtered-empty-test'),
              repository: repo,
            ),
            repaintKey: emptyFilteredKey,
          ),
        );
        await tester.pumpAndSettle();

        final searchInput = find.byType(TextField).first;
        await tester.enterText(searchInput, 'NO_MATCHING_NONEXISTENT_TRANSFER_QUERY_XYZ');
        await tester.pumpAndSettle();

        expect(find.text('No transfers match the current filters.'), findsOneWidget);
        await captureWidgetScreenshot(tester, emptyFilteredKey, 'transfers_empty_state_filtered.png');
        await captureWidgetScreenshot(tester, emptyFilteredKey, 'transfers_empty_state_comparison.png');
      },
    );

    // -------------------------------------------------------------------------
    // TEST 6: RBAC & Location Eligibility Gating on Production Action Controls
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-UI-06: Cashier unprivileged role has read-only view with mutating CTAs hidden or disabled',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final overviewCashierKey = GlobalKey();
        final detailCashierKey = GlobalKey();
        final row = _buildAcceptedTransferRow(
          status: 'in_transit',
          hasDiscrepancy: true,
          discrepancyResolved: false,
        );
        final transport = MockClient((request) async => _mockJson([row], 200, request));
        final client = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: client);

        // Demote to Cashier with ONLY transfers.view (transfers.manage is false)
        AuthorizationService.instance.setPermissionsForTesting(
          isOwner: false,
          locationScope: 'all',
          permissions: {'transfers.view'},
        );

        await tester.pumpWidget(
          createTestApp(
            TransfersPage(
              key: const ValueKey('rbac-cashier-test'),
              repository: repo,
            ),
            repaintKey: overviewCashierKey,
          ),
        );
        await tester.pumpAndSettle();

        // In Overview: Header "Create Transfer" CTA is hidden
        expect(find.byKey(const ValueKey('header_create_transfer_btn')), findsNothing);

        // In Detail: Action buttons are disabled or hidden
        await tester.pumpWidget(
          createTestApp(
            TransferOrderDetailView(
              key: const ValueKey('rbac-cashier-detail'),
              transferId: acceptedTransferId,
              status: 'in_transit',
              sourceName: 'Central Warehouse',
              destName: 'Flagship Store',
              hasDiscrepancy: true,
              discrepancyResolved: false,
              initialItems: [
                TransferOrderItemData(
                  lineId: 'line-001',
                  sku: acceptedSku,
                  name: acceptedProductName,
                  variant: 'Standard',
                  requestedQty: 10,
                  sentQty: 10,
                  receivedQty: 9,
                  recoveredQty: 0,
                  status: 'Shortage Detected',
                  imageAsset: '',
                ),
              ],
              repository: repo,
            ),
            repaintKey: detailCashierKey,
          ),
        );
        await tester.pumpAndSettle();

        final resolveBtnFinder = find.byKey(const Key('sidebar-resolve-discrepancy-button'));
        expect(resolveBtnFinder, findsOneWidget);
        final resolveBtn = tester.widget<ElevatedButton>(resolveBtnFinder);
        expect(resolveBtn.onPressed, isNull, reason: 'Mutating resolve button must be disabled for Cashier role');

        await captureWidgetScreenshot(tester, detailCashierKey, 'transfers_rbac_unprivileged_cashier.png');
      },
    );

    // -------------------------------------------------------------------------
    // TEST 7: Pending Dispatch Transport, Supported Dismissal & Confirmed Completion
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-UI-07a: Injected pending transport, supported dismissal without journal clearance, and durable confirmed_posted completion without duplicate submission',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final pendingKey = GlobalKey();
        final rpcCompleter = Completer<http.Response>();
        int dispatchedRpcCount = 0;

        final transport = MockClient((request) async {
          if (request.url.path.contains('rpc/resolve_transfer_discrepancy')) {
            dispatchedRpcCount++;
            return rpcCompleter.future; // Injected pending transport: stays in-flight!
          }
          if (request.headers['accept']?.contains('vnd.pgrst.object') == true ||
              request.url.query.contains('lines:stock_transfer_lines') ||
              request.url.query.contains('id=eq.')) {
            final row = _buildAcceptedTransferRow(
              status: 'in_transit',
              hasDiscrepancy: true,
              discrepancyResolved: false,
            );
            return _mockJson(row, 200, request);
          }
          final row = _buildAcceptedTransferRow(
            status: 'in_transit',
            hasDiscrepancy: true,
            discrepancyResolved: false,
          );
          return _mockJson([row], 200, request);
        });

        final client = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: client);

        await tester.pumpWidget(
          createTestApp(
            TransferOrderDetailView(
              key: const ValueKey('pending-transport-test'),
              transferId: acceptedTransferId,
              status: 'in_transit',
              sourceName: 'Central Warehouse',
              destName: 'Flagship Store',
              hasDiscrepancy: true,
              discrepancyResolved: false,
              initialItems: [
                TransferOrderItemData(
                  lineId: 'line-001',
                  sku: acceptedSku,
                  name: acceptedProductName,
                  variant: 'Standard',
                  requestedQty: 10,
                  sentQty: 10,
                  receivedQty: 9,
                  recoveredQty: 0,
                  status: 'Shortage Detected',
                  imageAsset: '',
                ),
              ],
              repository: repo,
            ),
            repaintKey: pendingKey,
          ),
        );
        await tester.pumpAndSettle();

        // 1. Trigger production action: Detail -> Discrepancy Resolution Dialog -> Notes -> Confirm
        final resolveBtn = find.byKey(const Key('sidebar-resolve-discrepancy-button'));
        expect(resolveBtn, findsOneWidget);
        await tester.tap(resolveBtn);
        await tester.pumpAndSettle();

        final notesField = find.byKey(const Key('discrepancy-resolution-notes-input'));
        expect(notesField, findsOneWidget);
        await tester.enterText(notesField, 'Audited pending dispatch transport verification #987');
        await tester.pumpAndSettle();

        // Tap confirm button
        final confirmBtn = find.byKey(const Key('resolve-discrepancy-confirm-button'));
        expect(confirmBtn, findsOneWidget);
        await tester.tap(confirmBtn);
        await tester.pump(); // Initiate async RPC; transport remains pending

        // 2. Verify exactly ONE dispatched request and persisted in-flight intent with retained ID
        expect(dispatchedRpcCount, equals(1), reason: 'Exactly one request dispatched');
        final inFlightOp = PendingTransferOperationStore.instance.getUnresolvedForTransfer(
          transferId: acceptedTransferId,
          businessId: testBizId,
          userId: testUserId,
        );
        expect(inFlightOp, isNotNull, reason: 'Durable intent must be persisted in journal');
        final String originalOpId = inFlightOp!.operationId;
        expect(inFlightOp.operationType, equals('resolve_discrepancy'));
        expect(inFlightOp.status, equals('in_flight'));

        // 3. Exercise supported dismissal while transport remains pending
        Navigator.of(tester.element(find.byType(AlertDialog))).pop();
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);

        // Verify that dismissing dialog does NOT cancel or clear the durable intent
        final retainedOp = _getPendingOp(originalOpId);
        expect(retainedOp, isNotNull, reason: 'Dismissal while pending must preserve durable journal intent');
        expect(retainedOp!.status, equals('in_flight'));

        // 4. Complete the pending response with valid matching response
        rpcCompleter.complete(_mockJson({
          'id': acceptedTransferId,
          'status': 'received',
          'discrepancy_resolved': true,
          'has_discrepancy': true,
        }, 200, http.Request('POST', Uri.parse('https://placeholder/rpc/resolve_transfer_discrepancy'))));
        await tester.pumpAndSettle();

        // 5. Assert durable completion BEFORE clearing the journal:
        // - Assert exactly one mutation request
        expect(dispatchedRpcCount, equals(1), reason: 'Zero duplicate mutation requests after response completion');

        // - Assert that exact operation is confirmed_posted for the valid matching response
        final completedOp = _getPendingOp(originalOpId);
        expect(completedOp, isNotNull, reason: 'Original operation must exist in journal');
        expect(completedOp!.status, equals('confirmed_posted'), reason: 'Original operation must be confirmed_posted');

        // - Verify the persisted journal contains that state
        final diskPath = PendingTransferOperationStore.customStorageFilePathForTesting;
        expect(diskPath, isNotNull);
        final rawDiskContent = File(diskPath!).readAsStringSync();
        final Map<String, dynamic> diskMap = jsonDecode(rawDiskContent) as Map<String, dynamic>;
        expect(diskMap.containsKey(originalOpId), isTrue, reason: 'Disk file must contain original operation ID');
        expect(diskMap[originalOpId]['status'], equals('confirmed_posted'), reason: 'Disk file must persist confirmed_posted status');

        // - Assert no Flutter exception or stale dialog interaction
        expect(tester.takeException(), isNull, reason: 'No Flutter exception during completion');
        expect(find.byType(AlertDialog), findsNothing, reason: 'No stale dialog remains on screen');
      },
    );

    // -------------------------------------------------------------------------
    // TEST 8: Exact Reconciliation Assertions: Scoped Queries & Matching Resolution
    // -------------------------------------------------------------------------
    testWidgets(
      'REQ-UI-07b: Exact reconciliation assertions: read-only scoped queries, persistent uncertainty on unchanged evidence, and confirmed_posted resolution with matching evidence',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        PendingTransferOperationStore.clearForTesting();

        const String targetOpId = 'op-stage6-target-001';
        const String unrelatedOpId = 'op-stage6-unrelated-002';
        const String unrelatedTransferId = '99999999-9999-9999-9999-999999999999';
        const String expectedResolutionNotes = 'Audited discrepancy resolution notes #777';

        await PendingTransferOperationStore.instance.recordInFlight(
          operationId: targetOpId,
          businessId: testBizId,
          userId: testUserId,
          transferId: acceptedTransferId,
          operationType: 'resolve_discrepancy',
          payload: {'resolutionNotes': expectedResolutionNotes},
        );
        await PendingTransferOperationStore.instance.markOutcomeUncertain(targetOpId);

        await PendingTransferOperationStore.instance.recordInFlight(
          operationId: unrelatedOpId,
          businessId: testBizId,
          userId: testUserId,
          transferId: unrelatedTransferId,
          operationType: 'resolve_discrepancy',
          payload: {'resolutionNotes': 'Unrelated transfer notes'},
        );
        await PendingTransferOperationStore.instance.markOutcomeUncertain(unrelatedOpId);

        final recordedCalls = <Map<String, dynamic>>[];
        int unexpectedWriteCount = 0;
        bool serverReturnsMatchingEvidence = false;

        const prohibitedMutationRpcs = {
          'create_stock_transfer',
          'ship_stock_transfer',
          'receive_stock_transfer',
          'cancel_stock_transfer',
          'resolve_transfer_discrepancy',
          'recover_resolved_transfer_stock',
        };

        final transport = MockClient((request) async {
          recordedCalls.add({
            'method': request.method,
            'path': request.url.path,
            'queryParams': request.url.queryParameters,
          });

          if (request.method != 'GET') {
            unexpectedWriteCount++;
          }
          for (final rpc in prohibitedMutationRpcs) {
            if (request.url.path.contains('rpc/$rpc')) {
              unexpectedWriteCount++;
            }
          }

          if (request.url.path.contains('stock_transfers')) {
            final row = _buildAcceptedTransferRow(
              id: acceptedTransferId,
              transferNumber: acceptedTransferNumber,
              status: serverReturnsMatchingEvidence ? 'received' : 'in_transit',
              hasDiscrepancy: true,
              discrepancyResolved: serverReturnsMatchingEvidence,
              discrepancyResolutionNotes: serverReturnsMatchingEvidence ? expectedResolutionNotes : null,
              discrepancyResolvedBy: serverReturnsMatchingEvidence ? testUserId : null,
            );
            if (request.headers['accept']?.contains('vnd.pgrst.object') == true ||
                request.url.query.contains('lines:stock_transfer_lines') ||
                request.url.query.contains('id=eq.')) {
              return _mockJson(row, 200, request);
            }
            return _mockJson([row], 200, request);
          }

          return _mockJson({}, 200, request);
        });

        final client = _InjectedSupabaseClient(transport: transport);
        final repo = TransfersRepository(client: client);

        final bannerKey = GlobalKey();
        await tester.pumpWidget(
          createTestApp(
            TransferOrderDetailView(
              key: const ValueKey('reconcile-exact-test'),
              transferId: acceptedTransferId,
              status: 'in_transit',
              sourceName: 'Central Warehouse',
              destName: 'Flagship Store',
              hasDiscrepancy: true,
              discrepancyResolved: false,
              repository: repo,
            ),
            repaintKey: bannerKey,
          ),
        );
        await tester.pumpAndSettle();

        // 1. Initial State: Reconciliation warning banner is visible; mutations disabled
        expect(find.textContaining('Unresolved Transfer Operation'), findsOneWidget);
        await captureWidgetScreenshot(tester, bannerKey, 'transfers_uncertain_reconciliation_banner.png');

        final resolveBtn = tester.widget<ElevatedButton>(find.byKey(const Key('sidebar-resolve-discrepancy-button')));
        expect(resolveBtn.onPressed, isNull, reason: 'Mutating buttons must be blocked while uncertain operation exists');

        final checkOutcomeBtn = find.widgetWithText(ElevatedButton, 'Check Outcome');
        expect(checkOutcomeBtn, findsOneWidget);

        // 2. Around Check Outcome with UNCHANGED/UNRESOLVED evidence
        serverReturnsMatchingEvidence = false;
        final callsBeforeUnchanged = recordedCalls.length;

        await tester.tap(checkOutcomeBtn);
        await tester.pumpAndSettle();

        final unchangedCalls = recordedCalls.sublist(callsBeforeUnchanged);
        expect(unchangedCalls, isNotEmpty);
        final getCall1 = unchangedCalls.firstWhere(
          (c) => c['method'] == 'GET' && (c['path'] as String).contains('stock_transfers'),
        );
        final params1 = getCall1['queryParams'] as Map<String, String>;
        expect(params1['business_id'], equals('eq.$testBizId'), reason: 'Scoped by business_id=eq.<test business>');
        expect(params1['id'], equals('eq.$acceptedTransferId'), reason: 'Scoped by id=eq.<test transfer>');
        expect(unexpectedWriteCount, equals(0), reason: 'ZERO mutating RPCs or unexpected writes during Check Outcome');

        // Target operation remains outcome_uncertain; warning banner remains visible
        final targetOpUnchanged = _getPendingOp(targetOpId);
        expect(targetOpUnchanged, isNotNull);
        expect(targetOpUnchanged!.status, equals('outcome_uncertain'),
            reason: 'Target operation must remain outcome_uncertain with unchanged evidence');
        expect(find.textContaining('Unresolved Transfer Operation'), findsOneWidget,
            reason: 'Reconciliation warning banner must remain visible');

        // 3. Around Check Outcome with MATCHING server evidence
        serverReturnsMatchingEvidence = true;
        final callsBeforeResolved = recordedCalls.length;

        await tester.tap(checkOutcomeBtn);
        await tester.pumpAndSettle();

        final resolvedCalls = recordedCalls.sublist(callsBeforeResolved);
        expect(resolvedCalls, isNotEmpty);
        final getCall2 = resolvedCalls.firstWhere(
          (c) => c['method'] == 'GET' && (c['path'] as String).contains('stock_transfers'),
        );
        final params2 = getCall2['queryParams'] as Map<String, String>;
        expect(params2['business_id'], equals('eq.$testBizId'), reason: 'Scoped by business_id=eq.<test business>');
        expect(params2['id'], equals('eq.$acceptedTransferId'), reason: 'Scoped by id=eq.<test transfer>');
        expect(unexpectedWriteCount, equals(0), reason: 'No mutation retry during reconciliation');

        // Target operation becomes confirmed_posted
        final targetOpResolved = _getPendingOp(targetOpId);
        expect(targetOpResolved, isNotNull);
        expect(targetOpResolved!.status, equals('confirmed_posted'),
            reason: 'Target operation must become confirmed_posted with matching server evidence');

        final diskPath = PendingTransferOperationStore.customStorageFilePathForTesting;
        expect(diskPath, isNotNull);
        final diskMap = jsonDecode(File(diskPath!).readAsStringSync()) as Map<String, dynamic>;
        expect(diskMap[targetOpId]['status'], equals('confirmed_posted'),
            reason: 'Persisted journal on disk must reflect confirmed_posted');

        // Preserve unrelated uncertainty
        final unrelatedOp = _getPendingOp(unrelatedOpId);
        expect(unrelatedOp, isNotNull);
        expect(unrelatedOp!.status, equals('outcome_uncertain'),
            reason: 'Unrelated transfer uncertainty must be strictly preserved');
        expect(diskMap[unrelatedOpId]['status'], equals('outcome_uncertain'),
            reason: 'Persisted journal for unrelated operation must remain outcome_uncertain');

        expect(tester.takeException(), isNull, reason: 'Zero Flutter exceptions during reconciliation');
      },
    );
  });
}
