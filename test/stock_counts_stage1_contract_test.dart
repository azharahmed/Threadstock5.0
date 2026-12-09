// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/inventory/data/stock_count_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_count.dart';
import 'package:threadstock/features/inventory/domain/models/stock_count_line.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart';

const String testCountId = '7b4f3b79-5777-40c2-9e99-4d6919dbb3b1';
const String testVariantA = 'a3b2c1d0-1111-2222-3333-444455556666';
const String testVariantB = 'b4c3d2e1-2222-3333-4444-555566667777';
const String testVariantUncounted = 'c5d4e3f2-3333-4444-5555-666677778888';

class _InjectedSupabaseClient extends SupabaseClient {
  _InjectedSupabaseClient({required http.Client transport})
      : super(
          'https://placeholder-stock-counts.supabase.co',
          'anon-key-placeholder',
          httpClient: transport,
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );
}

/// Test repository that overrides network calls and captures method payloads.
class TestStockCountRepository extends StockCountRepository {
  TestStockCountRepository({
    this.pendingCounts = const [],
    this.countLines = const [],
    this.completeResponse,
    this.completeException,
  });

  List<StockCount> pendingCounts;
  List<StockCountLine> countLines;
  Map<String, dynamic>? completeResponse;
  Object? completeException;

  String? lastCompletedCountId;
  List<Map<String, dynamic>>? lastReconciledLines;
  int completeCallCount = 0;
  int getCountLinesCallCount = 0;

  @override
  Future<List<StockCount>> getStockCounts({
    String? businessId,
    String? status,
    String? locationId,
    int limit = 50,
  }) async {
    return pendingCounts;
  }

  @override
  Future<List<StockCountLine>> getStockCountLines({
    required String countId,
  }) async {
    getCountLinesCallCount++;
    return countLines;
  }

  @override
  Future<Map<String, dynamic>> completeStockCount({
    required String countId,
    List<Map<String, dynamic>>? reconciledLines,
    @Deprecated('Use reconciledLines instead to match the server RPC contract')
    List<Map<String, dynamic>>? lines,
  }) async {
    completeCallCount++;
    lastCompletedCountId = countId;
    lastReconciledLines = reconciledLines ?? lines;

    // Validate payload serialization via repository helper
    buildCompletePayload(
      countId: countId,
      reconciledLines: reconciledLines,
      lines: lines,
    );

    if (completeException != null) {
      throw completeException!;
    }

    return completeResponse ??
        {
          'success': true,
          'count_id': countId,
          'count_number': 'SC-2026-TEST',
          'status': 'completed',
          'lines_reconciled': 1,
          'ledger_adjustments_posted': 0,
          'completed_at': DateTime.now().toIso8601String(),
        };
  }
}

Widget buildTestApp(Widget child) {
  return MaterialApp(
    home: Scaffold(
      body: child,
    ),
  );
}

http.Response _mockJson(dynamic body, int status, http.BaseRequest req) {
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AuthorizationService.instance.resetForTesting();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
  });

  group('StockCountRepository: HTTP Transport & Request Serialization', () {
    test('completeStockCount sends reconciled_lines over HTTP and never sends lines', () async {
      http.Request? capturedRequest;
      Map<String, dynamic>? capturedBody;

      final transport = MockClient((request) async {
        if (request.url.path.endsWith('/rpc/complete_stock_count')) {
          capturedRequest = request;
          capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
          return _mockJson({
            'success': true,
            'count_id': testCountId,
            'count_number': 'SC-2026-00001',
            'status': 'completed',
            'lines_reconciled': 1,
            'ledger_adjustments_posted': 1,
            'completed_at': DateTime.now().toIso8601String(),
          }, 200, request);
        }
        return _mockJson({'error': 'Not Found'}, 404, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = StockCountRepository(client: client);

      final res = await repo.completeStockCount(
        countId: testCountId,
        reconciledLines: [
          {
            'variant_id': testVariantA,
            'reconciled_qty': 15,
            'reason': 'Recount verification override',
          },
        ],
      );

      expect(res['success'], isTrue);
      expect(capturedRequest, isNotNull);
      expect(capturedRequest!.url.path.endsWith('/rpc/complete_stock_count'), isTrue);

      expect(capturedBody, isNotNull);
      final payload = capturedBody!['payload'] as Map<String, dynamic>;
      expect(payload['count_id'], equals(testCountId));

      // Must be under reconciled_lines and NOT lines
      expect(payload.containsKey('reconciled_lines'), isTrue);
      expect(payload.containsKey('lines'), isFalse);

      final lines = payload['reconciled_lines'] as List;
      expect(lines.length, equals(1));
      expect(lines[0]['variant_id'], equals(testVariantA));
      expect(lines[0]['reconciled_qty'], equals(15));
      expect(lines[0]['reason'], equals('Recount verification override'));
    });

    test('completeStockCount with legacy lines alias maps to reconciled_lines over HTTP', () async {
      Map<String, dynamic>? capturedBody;

      final transport = MockClient((request) async {
        if (request.url.path.endsWith('/rpc/complete_stock_count')) {
          capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
          return _mockJson({
            'success': true,
            'count_id': testCountId,
            'status': 'completed',
            'lines_reconciled': 1,
            'ledger_adjustments_posted': 0,
          }, 200, request);
        }
        return _mockJson({'error': 'Not Found'}, 404, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = StockCountRepository(client: client);

      // Call via deprecated lines parameter
      // ignore: deprecated_member_use_from_same_package
      await repo.completeStockCount(
        countId: testCountId,
        lines: [
          {
            'variant_id': testVariantB,
            'reconciled_qty': 8,
          },
        ],
      );

      expect(capturedBody, isNotNull);
      final payload = capturedBody!['payload'] as Map<String, dynamic>;
      expect(payload['count_id'], equals(testCountId));
      expect(payload.containsKey('reconciled_lines'), isTrue);
      expect(payload.containsKey('lines'), isFalse);
    });

    test('completeStockCount with null overrides omits reconciled_lines entirely', () async {
      Map<String, dynamic>? capturedBody;

      final transport = MockClient((request) async {
        if (request.url.path.endsWith('/rpc/complete_stock_count')) {
          capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
          return _mockJson({
            'success': true,
            'count_id': testCountId,
            'status': 'completed',
            'lines_reconciled': 0,
            'ledger_adjustments_posted': 0,
          }, 200, request);
        }
        return _mockJson({'error': 'Not Found'}, 404, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = StockCountRepository(client: client);

      await repo.completeStockCount(countId: testCountId);

      expect(capturedBody, isNotNull);
      final payload = capturedBody!['payload'] as Map<String, dynamic>;
      expect(payload['count_id'], equals(testCountId));
      expect(payload.containsKey('reconciled_lines'), isFalse);
      expect(payload.containsKey('lines'), isFalse);
    });
  });

  group('StockCountRepository: Strict Pre-Flight Validation', () {
    final repo = StockCountRepository();

    test('rejects non-UUID countId', () {
      expect(
        () => repo.buildCompletePayload(countId: 'invalid-count-id'),
        throwsA(isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          contains('countId must be a valid UUID string'),
        )),
      );
    });

    test('rejects non-string variant_id (int, bool, null)', () {
      expect(
        () => repo.buildCompletePayload(
          countId: testCountId,
          reconciledLines: [
            {'variant_id': 12345, 'reconciled_qty': 5},
          ],
        ),
        throwsA(isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          contains('Each override must include a valid UUID variant_id'),
        )),
      );

      expect(
        () => repo.buildCompletePayload(
          countId: testCountId,
          reconciledLines: [
            {'variant_id': true, 'reconciled_qty': 5},
          ],
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('rejects malformed non-UUID variant_id string', () {
      expect(
        () => repo.buildCompletePayload(
          countId: testCountId,
          reconciledLines: [
            {'variant_id': 'not-a-uuid', 'reconciled_qty': 5},
          ],
        ),
        throwsA(isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          contains('Each override must include a valid UUID variant_id'),
        )),
      );
    });

    test('rejects non-integer and negative quantities', () {
      expect(
        () => repo.buildCompletePayload(
          countId: testCountId,
          reconciledLines: [
            {'variant_id': testVariantA, 'reconciled_qty': -1},
          ],
        ),
        throwsA(isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          contains('reconciled_qty must be a non-negative integer'),
        )),
      );

      expect(
        () => repo.buildCompletePayload(
          countId: testCountId,
          reconciledLines: [
            {'variant_id': testVariantA, 'reconciled_qty': 4.5},
          ],
        ),
        throwsA(isA<ArgumentError>()),
      );

      expect(
        () => repo.buildCompletePayload(
          countId: testCountId,
          reconciledLines: [
            {'variant_id': testVariantA, 'reconciled_qty': '10'},
          ],
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('StockCountReconciliationView (UI Response & Conflict Handling)', () {
    final sampleCount = StockCount(
      id: testCountId,
      businessId: '00000000-0000-0000-0000-000000000001',
      locationId: '11111111-1111-1111-1111-111111111111',
      locationName: 'Central Depot',
      countNumber: 'SC-2026-00001',
      countType: 'full',
      status: 'submitted',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final lineA = StockCountLine(
      id: 'line-1',
      businessId: '00000000-0000-0000-0000-000000000001',
      countId: testCountId,
      variantId: testVariantA,
      sku: 'SKU-SHIRT-M',
      productName: 'Classic Linen Shirt',
      expectedQty: 10,
      countedQty: 8,
      status: 'counted',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final lineB = StockCountLine(
      id: 'line-2',
      businessId: '00000000-0000-0000-0000-000000000001',
      countId: testCountId,
      variantId: testVariantB,
      sku: 'SKU-PANTS-32',
      productName: 'Pleated Chinos',
      expectedQty: 5,
      countedQty: 5,
      status: 'counted',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    testWidgets('successful reconciliation with non-empty adjustments displays truthful banner', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool completedCallbackFired = false;
      final testRepo = TestStockCountRepository(
        pendingCounts: [sampleCount],
        countLines: [lineA, lineB],
        completeResponse: {
          'success': true,
          'count_id': sampleCount.id,
          'count_number': sampleCount.countNumber,
          'status': 'completed',
          'lines_reconciled': 2,
          'ledger_adjustments_posted': 1,
          'completed_at': DateTime.now().toIso8601String(),
        },
      );

      await tester.pumpWidget(
        buildTestApp(
          StockCountReconciliationView(
            repository: testRepo,
            onReconciliationCompleted: () => completedCallbackFired = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('SC-2026-00001'), findsWidgets);
      expect(find.text('Classic Linen Shirt'), findsOneWidget);
      expect(find.text('Pleated Chinos'), findsOneWidget);

      await tester.tap(find.text('Apply Adjustments & Finalize'));
      await tester.pumpAndSettle();

      expect(find.text('Confirm Physical Count Reconciliation'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Finalize & Post'));
      await tester.pumpAndSettle();

      expect(testRepo.completeCallCount, equals(1));
      expect(testRepo.lastCompletedCountId, equals(sampleCount.id));
      expect(testRepo.lastReconciledLines, isNotNull);
      expect(testRepo.lastReconciledLines!.length, equals(2));

      expect(
        find.text('Stock count SC-2026-00001 finalized: 2 lines reconciled, 1 ledger adjustment posted.'),
        findsOneWidget,
      );
      expect(completedCallbackFired, isTrue);
    });

    testWidgets('missing or null summary counts produce truthful generic success message without invented numbers', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool completedCallbackFired = false;
      final testRepo = TestStockCountRepository(
        pendingCounts: [sampleCount],
        countLines: [lineA],
        completeResponse: {
          'success': true,
          'count_id': sampleCount.id,
          'count_number': sampleCount.countNumber,
          'status': 'completed',
          'lines_reconciled': null, // Missing summary field
          'ledger_adjustments_posted': null, // Missing summary field
          'completed_at': DateTime.now().toIso8601String(),
        },
      );

      await tester.pumpWidget(
        buildTestApp(
          StockCountReconciliationView(
            repository: testRepo,
            onReconciliationCompleted: () => completedCallbackFired = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Apply Adjustments & Finalize'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Finalize & Post'));
      await tester.pumpAndSettle();

      // Generic completion message must be displayed without invented numbers
      expect(find.text('Stock count SC-2026-00001 finalized successfully.'), findsOneWidget);

      // Must never claim lines reconciled or ledger adjustments when unverified
      expect(find.textContaining('lines reconciled'), findsNothing);
      expect(find.textContaining('ledger adjustment'), findsNothing);
      expect(find.textContaining('null'), findsNothing);
      expect(completedCallbackFired, isTrue);
    });

    testWidgets('malformed or negative summary counts fall back safely to generic success', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final testRepo = TestStockCountRepository(
        pendingCounts: [sampleCount],
        countLines: [lineA],
        completeResponse: {
          'success': true,
          'count_id': sampleCount.id,
          'count_number': sampleCount.countNumber,
          'status': 'completed',
          'lines_reconciled': 'invalid_string', // Malformed
          'ledger_adjustments_posted': -1, // Invalid negative
        },
      );

      await tester.pumpWidget(
        buildTestApp(
          StockCountReconciliationView(
            repository: testRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Apply Adjustments & Finalize'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Finalize & Post'));
      await tester.pumpAndSettle();

      expect(find.text('Stock count SC-2026-00001 finalized successfully.'), findsOneWidget);
      expect(find.textContaining('lines reconciled'), findsNothing);
      expect(find.textContaining('ledger adjustment'), findsNothing);
    });

    testWidgets('successful reconciliation with zero adjustments displays truthful zero-adjustment banner', (tester) async {
      final testRepo = TestStockCountRepository(
        pendingCounts: [sampleCount],
        countLines: [lineB],
        completeResponse: {
          'success': true,
          'count_id': sampleCount.id,
          'count_number': sampleCount.countNumber,
          'status': 'completed',
          'lines_reconciled': 1,
          'ledger_adjustments_posted': 0,
          'completed_at': DateTime.now().toIso8601String(),
        },
      );

      await tester.pumpWidget(
        buildTestApp(
          StockCountReconciliationView(
            repository: testRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Apply Adjustments & Finalize'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Finalize & Post'));
      await tester.pumpAndSettle();

      expect(
        find.text('Stock count SC-2026-00001 finalized: 1 lines reconciled, 0 ledger adjustments posted.'),
        findsOneWidget,
      );
    });

    testWidgets('blocked reconciliation (in_reconciliation) displays error banner and prevents fake success', (tester) async {
      bool completedCallbackFired = false;
      final testRepo = TestStockCountRepository(
        pendingCounts: [sampleCount],
        countLines: [lineA],
        completeResponse: {
          'success': false,
          'count_id': sampleCount.id,
          'count_number': sampleCount.countNumber,
          'status': 'in_reconciliation',
          'conflict_count': 1,
          'conflicts': [
            {
              'line_id': 'line-1',
              'variant_id': testVariantA,
              'variant_sku': 'SKU-SHIRT-M',
              'product_name': 'Classic Linen Shirt',
              'conflict': 'Negative stock conflict: live available (2) cannot absorb audit variance (-5)',
            }
          ],
          'message': 'Stock count has lines requiring recount or review. No inventory balances were modified.',
        },
      );

      await tester.pumpWidget(
        buildTestApp(
          StockCountReconciliationView(
            repository: testRepo,
            onReconciliationCompleted: () => completedCallbackFired = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Apply Adjustments & Finalize'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Finalize & Post'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Stock count has lines requiring recount or review. No inventory balances were modified.'),
        findsOneWidget,
      );
      expect(find.textContaining('1 item needs review'), findsOneWidget);
      expect(completedCallbackFired, isFalse);
      expect(testRepo.getCountLinesCallCount, greaterThanOrEqualTo(2));
    });

    testWidgets('RPC permission exception displays error and never invokes completion callback', (tester) async {
      bool completedCallbackFired = false;
      final testRepo = TestStockCountRepository(
        pendingCounts: [sampleCount],
        countLines: [lineA],
        completeException: const PostgrestException(
          message: 'Permission denied: inventory.adjust required',
          code: '42501',
        ),
      );

      await tester.pumpWidget(
        buildTestApp(
          StockCountReconciliationView(
            repository: testRepo,
            onReconciliationCompleted: () => completedCallbackFired = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Apply Adjustments & Finalize'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Finalize & Post'));
      await tester.pumpAndSettle();

      // Error snackbar must be displayed
      expect(find.textContaining('Reconciliation Failed:'), findsOneWidget);
      expect(find.textContaining('Permission denied'), findsOneWidget);

      // Must NEVER fire completion callback
      expect(completedCallbackFired, isFalse);
    });

    testWidgets('uncounted line without explicit reconciliation is NOT serialized as expected stock', (tester) async {
      final uncountedLine = StockCountLine(
        id: 'line-uncounted',
        businessId: '00000000-0000-0000-0000-000000000001',
        countId: testCountId,
        variantId: testVariantUncounted,
        sku: 'SKU-UNCOUNTED-1',
        productName: 'Untouched Silk Tie',
        expectedQty: 7,
        countedQty: null, // Staff physically skipped this SKU
        reconciledQty: null,
        status: 'pending',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final testRepo = TestStockCountRepository(
        pendingCounts: [sampleCount],
        countLines: [uncountedLine],
        completeResponse: {
          'success': true,
          'count_id': sampleCount.id,
          'count_number': sampleCount.countNumber,
          'status': 'completed',
          'lines_reconciled': 0,
          'ledger_adjustments_posted': 0,
        },
      );

      await tester.pumpWidget(
        buildTestApp(
          StockCountReconciliationView(
            repository: testRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Truthful uncounted indicator displayed
      expect(find.text('Uncounted'), findsWidgets);
      expect(find.textContaining('Physically Counted: Uncounted'), findsOneWidget);

      // Finalize without entering any override for the uncounted line
      await tester.tap(find.text('Apply Adjustments & Finalize'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Finalize & Post'));
      await tester.pumpAndSettle();

      // Assert that uncounted line was NOT converted to an override with expectedQty
      expect(testRepo.completeCallCount, equals(1));
      // Since no lines had physical count or manager override, lastReconciledLines is null
      expect(testRepo.lastReconciledLines, isNull);
    });

    testWidgets('permission denied blocks finalization before dialog or network call', (tester) async {
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        permissions: {'inventory.view'}, // lacks inventory.adjust
      );

      final testRepo = TestStockCountRepository(
        pendingCounts: [sampleCount],
        countLines: [lineA],
      );

      await tester.pumpWidget(
        buildTestApp(
          StockCountReconciliationView(
            repository: testRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Apply Adjustments & Finalize'));
      await tester.pumpAndSettle();

      expect(
        find.text('Access Denied: You do not have inventory.adjust permission.'),
        findsOneWidget,
      );
      expect(find.text('Confirm Physical Count Reconciliation'), findsNothing);
      expect(testRepo.completeCallCount, equals(0));
    });

    testWidgets('editing existing quantity to negative input displays inline error and blocks finalization', (tester) async {
      final testRepo = TestStockCountRepository(
        pendingCounts: [sampleCount],
        countLines: [lineA], // expected: 10, counted: 8
      );

      await tester.pumpWidget(
        buildTestApp(
          StockCountReconciliationView(
            repository: testRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Starts at initial count 8
      expect(find.text('8'), findsOneWidget);

      // Enter negative quantity
      await tester.enterText(find.byType(TextFormField).first, '-1');
      await tester.pumpAndSettle();

      // Inline error and badge update
      expect(find.text('Cannot be negative'), findsOneWidget);
      expect(find.text('Invalid'), findsOneWidget);

      // Attempt to finalize
      await tester.tap(find.text('Apply Adjustments & Finalize'));
      await tester.pumpAndSettle();

      // Blocked before confirmation dialog
      expect(find.text('Confirm Physical Count Reconciliation'), findsNothing);
      expect(
        find.text('Cannot finalize: please resolve all invalid quantity errors first.'),
        findsOneWidget,
      );
      expect(testRepo.completeCallCount, equals(0));
    });

    testWidgets('editing existing quantity to non-integer input displays inline error and blocks finalization', (tester) async {
      final testRepo = TestStockCountRepository(
        pendingCounts: [sampleCount],
        countLines: [lineA],
      );

      await tester.pumpWidget(
        buildTestApp(
          StockCountReconciliationView(
            repository: testRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter non-integer text
      await tester.enterText(find.byType(TextFormField).first, 'invalid_abc');
      await tester.pumpAndSettle();

      // Inline error and badge update
      expect(find.text('Must be an integer'), findsOneWidget);
      expect(find.text('Invalid'), findsOneWidget);

      // Attempt to finalize
      await tester.tap(find.text('Apply Adjustments & Finalize'));
      await tester.pumpAndSettle();

      // Blocked before confirmation dialog
      expect(find.text('Confirm Physical Count Reconciliation'), findsNothing);
      expect(
        find.text('Cannot finalize: please resolve all invalid quantity errors first.'),
        findsOneWidget,
      );
      expect(testRepo.completeCallCount, equals(0));
    });

    testWidgets('correcting invalid input back to valid quantity clears errors and submits exactly the displayed quantity', (tester) async {
      final testRepo = TestStockCountRepository(
        pendingCounts: [sampleCount],
        countLines: [lineA],
        completeResponse: {
          'success': true,
          'count_id': sampleCount.id,
          'count_number': sampleCount.countNumber,
          'status': 'completed',
          'lines_reconciled': 1,
          'ledger_adjustments_posted': 1,
        },
      );

      await tester.pumpWidget(
        buildTestApp(
          StockCountReconciliationView(
            repository: testRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // First enter invalid negative input
      await tester.enterText(find.byType(TextFormField).first, '-5');
      await tester.pumpAndSettle();
      expect(find.text('Cannot be negative'), findsOneWidget);

      // Correct back to valid quantity 12
      await tester.enterText(find.byType(TextFormField).first, '12');
      await tester.pumpAndSettle();

      // Errors must be cleared
      expect(find.text('Cannot be negative'), findsNothing);
      expect(find.text('Must be an integer'), findsNothing);
      expect(find.text('Invalid'), findsNothing);
      // Variance from expected 10 is +2
      expect(find.text('Variance: +2'), findsOneWidget);

      // Finalize reconciliation
      await tester.tap(find.text('Apply Adjustments & Finalize'));
      await tester.pumpAndSettle();

      // Dialog opens successfully
      expect(find.text('Confirm Physical Count Reconciliation'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Finalize & Post'));
      await tester.pumpAndSettle();

      // Assert completion called exactly once with corrected displayed quantity
      expect(testRepo.completeCallCount, equals(1));
      expect(testRepo.lastReconciledLines, isNotNull);
      expect(testRepo.lastReconciledLines!.length, equals(1));
      expect(testRepo.lastReconciledLines!.first['variant_id'], equals(lineA.variantId));
      expect(testRepo.lastReconciledLines!.first['reconciled_qty'], equals(12));
    });
  });
}
