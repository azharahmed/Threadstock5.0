import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/inventory/data/stock_count_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_count.dart';
import 'package:threadstock/features/inventory/domain/models/stock_count_line.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/presentation/widgets/active_stock_count_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart';

const String qaBizId = 'd0000000-0000-0000-0000-000000000008';
const String qaLocId = 'd0000000-0000-0000-0000-000000000001';
const String secondaryLocId = 'd1000000-0000-0000-0000-000000000002';
const String rivalBizId = '99999999-9999-9999-9999-999999999999';

const String variantA = 'd0000000-0000-0000-0000-000000000101';
const String variantB = 'd0000000-0000-0000-0000-000000000201';

const String count1Id = '4952e1de-cee1-4f3b-b19b-30a17c7498f8';
const String count2Id = '62a60702-0947-4642-8e74-e4e196f129e0';
const String count3Id = 'e840ce58-4e1e-43bc-a75c-f992fbc91989';
const String inProgCountId = 'a1a1a1a1-b2b2-c3c3-d4d4-e5e5e5e5e5e5';

/// Mock HTTP transport capturing actual outbound HTTP requests.
class _MockHttpTransport extends http.BaseClient {
  _MockHttpTransport();

  final List<http.BaseRequest> capturedRequests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    capturedRequests.add(request);
    final acceptHeader = request.headers['accept'] ?? '';
    final isSingle = acceptHeader.contains('vnd.pgrst.object+json');
    final responseBody = isSingle ? '{}' : '[]';
    return http.StreamedResponse(
      Stream.value(utf8.encode(responseBody)),
      200,
      request: request,
      headers: {
        'content-type': 'application/json; charset=utf-8',
      },
    );
  }
}

class _InjectedSupabaseClient extends SupabaseClient {
  _InjectedSupabaseClient({required http.Client transport})
      : super(
          'https://placeholder-stock-counts.supabase.co',
          'anon-key-placeholder',
          httpClient: transport,
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );
}

class Stage4MockLocationRepo extends LocationRepository {
  Stage4MockLocationRepo({this.mockLocations = const []});
  final List<StockLocation> mockLocations;

  @override
  Future<List<StockLocation>> getLocations({
    String? businessId,
    bool onlyActive = true,
    bool requireFresh = false,
  }) async {
    return mockLocations;
  }
}

class Stage4MockStockCountRepository extends StockCountRepository {
  Stage4MockStockCountRepository({
    Map<String, List<StockCount>>? initialCountsByScope,
    Map<String, List<StockCountLine>>? initialLinesByCount,
    this.customGetStockCounts,
    this.customGetStockCountLines,
    this.customSubmitStockCount,
    this.customCompleteStockCount,
    this.customCancelStockCount,
    this.customGetStockCountById,
  })  : countsByScope = initialCountsByScope != null
            ? Map<String, List<StockCount>>.from(initialCountsByScope)
            : {},
        linesByCount = initialLinesByCount != null
            ? Map<String, List<StockCountLine>>.from(initialLinesByCount)
            : {};

  Map<String, List<StockCount>> countsByScope;
  Map<String, List<StockCountLine>> linesByCount;

  Future<List<StockCount>> Function({
    String? businessId,
    String? status,
    String? locationId,
    int limit,
  })? customGetStockCounts;

  Future<StockCount?> Function({
    required String countId,
    String? businessId,
  })? customGetStockCountById;

  Future<List<StockCountLine>> Function({
    required String countId,
  })? customGetStockCountLines;

  Future<Map<String, dynamic>> Function({
    required String countId,
    required List<Map<String, dynamic>> lines,
  })? customSubmitStockCount;

  Future<Map<String, dynamic>> Function({
    required String countId,
    List<Map<String, dynamic>>? reconciledLines,
    List<Map<String, dynamic>>? lines,
  })? customCompleteStockCount;

  Future<Map<String, dynamic>> Function({
    required String countId,
    String? reason,
  })? customCancelStockCount;

  int getStockCountsCalls = 0;
  int getStockCountByIdCalls = 0;
  int getStockCountLinesCalls = 0;
  int submitCountCalls = 0;
  int completeCountCalls = 0;
  int cancelCountCalls = 0;

  String? lastQueriedBusinessId;
  String? lastQueriedLocationId;
  String? lastQueriedStatus;
  String? lastQueriedByIdCountId;
  String? lastQueriedByIdBusinessId;

  String _scopeKey(String? businessId, String? locationId, String? status) {
    return '${businessId ?? 'any'}:${locationId ?? 'all'}:${status ?? 'any'}';
  }

  @override
  Future<List<StockCount>> getStockCounts({
    String? businessId,
    String? status,
    String? locationId,
    int limit = 50,
  }) async {
    getStockCountsCalls++;
    lastQueriedBusinessId = businessId;
    lastQueriedLocationId = locationId;
    lastQueriedStatus = status;

    if (customGetStockCounts != null) {
      return customGetStockCounts!(
        businessId: businessId,
        status: status,
        locationId: locationId,
        limit: limit,
      );
    }

    final key = _scopeKey(businessId, locationId, status);
    if (countsByScope.containsKey(key)) {
      return countsByScope[key]!;
    }

    final matching = <StockCount>[];
    for (final entry in countsByScope.entries) {
      final parts = entry.key.split(':');
      if (parts.length < 3) continue;
      final entryBiz = parts[0];
      final entryLoc = parts[1];
      final entryStatus = parts[2];
      final bizMatch = entryBiz == 'any' || businessId == null || entryBiz == businessId;
      final locMatch = locationId == null || locationId == 'all' || entryLoc == 'all' || entryLoc == locationId;
      final statusMatch = status == null || status == 'any' || entryStatus == 'any' || entryStatus == status;
      if (bizMatch && locMatch && statusMatch) {
        for (final item in entry.value) {
          if (!matching.any((m) => m.id == item.id)) {
            matching.add(item);
          }
        }
      }
    }
    if (matching.isNotEmpty) {
      return matching;
    }

    return [];
  }

  @override
  Future<StockCount?> getStockCountById({
    required String countId,
    String? businessId,
  }) async {
    getStockCountByIdCalls++;
    lastQueriedByIdCountId = countId;
    lastQueriedByIdBusinessId = businessId;

    if (customGetStockCountById != null) {
      return customGetStockCountById!(
        countId: countId,
        businessId: businessId,
      );
    }

    for (final counts in countsByScope.values) {
      for (final c in counts) {
        if (c.id == countId) {
          if (businessId == null || c.businessId == businessId) {
            return c;
          }
        }
      }
    }
    return null;
  }

  @override
  Future<List<StockCountLine>> getStockCountLines({
    required String countId,
  }) async {
    getStockCountLinesCalls++;
    if (customGetStockCountLines != null) {
      return customGetStockCountLines!(countId: countId);
    }
    return linesByCount[countId] ?? [];
  }

  @override
  Future<Map<String, dynamic>> submitStockCount({
    required String countId,
    required List<Map<String, dynamic>> lines,
  }) async {
    submitCountCalls++;
    if (customSubmitStockCount != null) {
      return customSubmitStockCount!(countId: countId, lines: lines);
    }
    return {
      'success': true,
      'count_id': countId,
      'status': 'submitted',
      'lines_processed': lines.length,
    };
  }

  @override
  Future<Map<String, dynamic>> completeStockCount({
    required String countId,
    List<Map<String, dynamic>>? reconciledLines,
    @Deprecated('Use reconciledLines instead to match the server RPC contract')
    List<Map<String, dynamic>>? lines,
  }) async {
    completeCountCalls++;
    if (customCompleteStockCount != null) {
      return customCompleteStockCount!(
        countId: countId,
        reconciledLines: reconciledLines,
        lines: lines,
      );
    }
    return {
      'success': true,
      'count_id': countId,
      'status': 'completed',
      'count_number': 'SC-2026-TEST',
      'lines_reconciled': reconciledLines?.length ?? 0,
      'ledger_adjustments_posted': 0,
    };
  }

  @override
  Future<Map<String, dynamic>> cancelStockCount({
    required String countId,
    String? reason,
  }) async {
    cancelCountCalls++;
    if (customCancelStockCount != null) {
      return customCancelStockCount!(countId: countId, reason: reason);
    }
    return {
      'success': true,
      'count_id': countId,
      'status': 'cancelled',
      'reason': reason,
    };
  }
}

Widget buildTestWrapper(Widget child) {
  return MaterialApp(
    home: Scaffold(
      body: child,
    ),
  );
}

void main() {
  final qaLocation = StockLocation(
    id: qaLocId,
    businessId: qaBizId,
    name: 'QA Count Location',
    locationType: 'store',
    status: 'active',
  );

  final qaLocationSecondary = StockLocation(
    id: secondaryLocId,
    businessId: qaBizId,
    name: 'Secondary Location',
    locationType: 'warehouse',
    status: 'active',
  );

  final locRepo = Stage4MockLocationRepo(mockLocations: [qaLocation, qaLocationSecondary]);

  final count1Completed = StockCount(
    id: count1Id,
    businessId: qaBizId,
    locationId: qaLocId,
    locationName: 'QA Count Location',
    countNumber: 'SC-2026-00001',
    countType: 'full',
    status: 'completed',
    completedAt: DateTime.parse('2026-10-25T10:00:00Z'),
    createdAt: DateTime.parse('2026-10-25T09:00:00Z'),
    updatedAt: DateTime.parse('2026-10-25T10:00:00Z'),
  );

  final count2Cancelled = StockCount(
    id: count2Id,
    businessId: qaBizId,
    locationId: qaLocId,
    locationName: 'QA Count Location',
    countNumber: 'SC-2026-00002',
    countType: 'full',
    status: 'cancelled',
    notes: 'Count aborted by store manager due to shift handover',
    cancelledAt: DateTime.parse('2026-10-25T11:00:00Z'),
    createdAt: DateTime.parse('2026-10-25T10:30:00Z'),
    updatedAt: DateTime.parse('2026-10-25T11:00:00Z'),
  );

  final activeCountSession = StockCount(
    id: inProgCountId,
    businessId: qaBizId,
    locationId: qaLocId,
    locationName: 'QA Count Location',
    countNumber: 'SC-2026-00004',
    countType: 'full',
    status: 'in_progress',
    startedAt: DateTime.now(),
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final lineA = StockCountLine(
    id: 'line-qa-a',
    businessId: qaBizId,
    countId: inProgCountId,
    variantId: variantA,
    sku: 'TS-OXFORD-BLU-M',
    productName: 'Oxford Button-Down Shirt',
    expectedQty: 25,
    countedQty: 25,
    status: 'counted',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final lineBRequiresRecount = StockCountLine(
    id: 'line-qa-b',
    businessId: qaBizId,
    countId: inProgCountId,
    variantId: variantB,
    sku: 'TS-CHINO-KHK-32',
    productName: 'Slim Chino Trousers',
    expectedQty: 10,
    countedQty: 12,
    discrepancy: 2,
    reason: 'Stock balance version drift: intervening sale detected',
    status: 'requires_recount',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final lineAApproved = StockCountLine(
    id: 'line-c1-a',
    businessId: qaBizId,
    countId: count1Id,
    variantId: variantA,
    sku: 'TS-OXFORD-BLU-M',
    productName: 'Oxford Button-Down Shirt',
    expectedQty: 25,
    countedQty: 25,
    reconciledQty: 25,
    discrepancy: 0,
    status: 'approved',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final lineBApproved = StockCountLine(
    id: 'line-c1-b',
    businessId: qaBizId,
    countId: count1Id,
    variantId: variantB,
    sku: 'TS-CHINO-KHK-32',
    productName: 'Slim Chino Trousers',
    expectedQty: 10,
    countedQty: 12,
    reconciledQty: 14,
    discrepancy: 4,
    reason: 'Manager recount confirmed 14',
    status: 'approved',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  setUp(() {
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      permissions: {'inventory.view', 'inventory.adjust'},
    );
  });

  group('Module 08 Stage 4: Stock Count Persistence Verification', () {
    testWidgets('1. Unmount and remount of ActiveStockCountView restores committed data and discards unsaved text inputs', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage4MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeCountSession],
        },
        initialLinesByCount: {
          inProgCountId: [lineA],
        },
      );

      // 1. Mount ActiveStockCountView
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Oxford Button-Down Shirt'), findsOneWidget);

      // Find the quantity text input field
      final qtyFieldFinder = find.byType(TextFormField).first;
      expect(qtyFieldFinder, findsOneWidget);

      // User enters an uncommitted counted quantity '99'
      await tester.enterText(qtyFieldFinder, '99');
      await tester.pump();

      expect(find.text('99'), findsOneWidget);

      // 2. Unmount the widget entirely (user navigates away)
      await tester.pumpWidget(
        buildTestWrapper(
          const SizedBox(key: ValueKey('empty_placeholder')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ActiveStockCountView), findsNothing);
      expect(find.text('99'), findsNothing);

      // 3. Remount ActiveStockCountView
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Fresh lines reloaded from repository
      expect(find.text('Oxford Button-Down Shirt'), findsOneWidget);
      // Unsaved input '99' was ephemeral and MUST be discarded
      expect(find.text('99'), findsNothing);
    });

    testWidgets('2. Unmount and remount of StockCountReconciliationView restores committed lines and discards unsaved recount inputs', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final submittedSession = StockCount(
        id: inProgCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'QA Count Location',
        countNumber: 'SC-2026-00004',
        countType: 'full',
        status: 'in_reconciliation',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage4MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_reconciliation': [submittedSession],
          '$qaBizId:$qaLocId:submitted': [submittedSession],
        },
        initialLinesByCount: {
          inProgCountId: [lineBRequiresRecount],
        },
      );

      // 1. Mount StockCountReconciliationView
      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Requires Recount'), findsOneWidget);

      final recountFieldFinder = find.byType(TextFormField).first;
      expect(recountFieldFinder, findsOneWidget);

      // User types an uncommitted recount override '15'
      await tester.enterText(recountFieldFinder, '15');
      await tester.pump();
      expect(find.text('15'), findsOneWidget);

      // 2. Unmount the view
      await tester.pumpWidget(
        buildTestWrapper(
          const SizedBox(key: ValueKey('empty_reconciliation_placeholder')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(StockCountReconciliationView), findsNothing);
      expect(find.text('15'), findsNothing);

      // 3. Remount StockCountReconciliationView
      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Restored from repository: initial counted qty was 12
      expect(find.text('12'), findsOneWidget);
      expect(find.text('15'), findsNothing);
    });

    test('3. Fresh repository instances issue fresh transport reads (actual StockCountRepository + mocked HTTP transport)', () async {
      // Scope label: Mocked transport tests verify HTTP request dispatch and fresh querying;
      // they do not establish live server-side RLS enforcement.
      final transport = _MockHttpTransport();
      final client1 = _InjectedSupabaseClient(transport: transport);
      final client2 = _InjectedSupabaseClient(transport: transport);

      final repo1 = StockCountRepository(client: client1);
      final repo2 = StockCountRepository(client: client2);

      expect(transport.capturedRequests.length, equals(0));

      // Call 1 on instance 1
      await repo1.getStockCounts(businessId: qaBizId, locationId: qaLocId, status: 'in_progress');
      expect(transport.capturedRequests.length, equals(1));
      expect(transport.capturedRequests[0].method, equals('GET'));
      expect(transport.capturedRequests[0].url.path, contains('/rest/v1/stock_counts'));

      // Call 2 on separate instance 2 (must issue a fresh request without in-memory caching)
      await repo2.getStockCounts(businessId: qaBizId, locationId: qaLocId, status: 'in_progress');
      expect(transport.capturedRequests.length, equals(2));
      expect(transport.capturedRequests[1].method, equals('GET'));
      expect(transport.capturedRequests[1].url.path, contains('/rest/v1/stock_counts'));
    });

    test('4. Production StockCountRepository HTTP request query filters and explicit All Locations fidelity', () async {
      // Scope label: Mocked transport tests verify HTTP request serialization and filtering only;
      // they do not establish live server-side RLS enforcement.
      final transport = _MockHttpTransport();
      final client = _InjectedSupabaseClient(transport: transport);
      final repo = StockCountRepository(client: client);

      // Request 1: Specific location and specific status
      await repo.getStockCounts(
        businessId: qaBizId,
        locationId: qaLocId,
        status: 'in_progress',
      );
      expect(transport.capturedRequests.length, equals(1));
      final query1 = transport.capturedRequests[0].url.queryParameters;
      expect(query1['business_id'], equals('eq.$qaBizId'));
      expect(query1['location_id'], equals('eq.$qaLocId'));
      expect(query1['status'], equals('eq.in_progress'));

      // Request 2: Explicit All Locations ('all')
      await repo.getStockCounts(
        businessId: qaBizId,
        locationId: 'all',
        status: 'submitted',
      );
      expect(transport.capturedRequests.length, equals(2));
      final query2 = transport.capturedRequests[1].url.queryParameters;
      expect(query2['business_id'], equals('eq.$qaBizId'));
      expect(query2['status'], equals('eq.submitted'));
      // Invariant: Explicit All Locations MUST omit location_id filter
      expect(query2.containsKey('location_id'), isFalse);

      // Request 3: All Statuses ('all')
      await repo.getStockCounts(
        businessId: qaBizId,
        locationId: qaLocId,
        status: 'all',
      );
      expect(transport.capturedRequests.length, equals(3));
      final query3 = transport.capturedRequests[2].url.queryParameters;
      expect(query3['business_id'], equals('eq.$qaBizId'));
      expect(query3['location_id'], equals('eq.$qaLocId'));
      // Invariant: Status 'all' MUST omit status filter
      expect(query3.containsKey('status'), isFalse);

      // Request 4: Exact-ID retrieval (getStockCountById) scoped to business
      await repo.getStockCountById(
        countId: inProgCountId,
        businessId: qaBizId,
      );
      expect(transport.capturedRequests.length, equals(4));
      final query4 = transport.capturedRequests[3].url.queryParameters;
      expect(query4['business_id'], equals('eq.$qaBizId'));
      expect(query4['id'], equals('eq.$inProgCountId'));
      expect(transport.capturedRequests[3].method, equals('GET'));
    });

    testWidgets('5. Mocked terminal rendering: Completed count retains saved status, approved lines, and renders read-only locked state', (tester) async {
      // Scope note: Production navigation routes active counts to ActiveStockCountView and pending reconciliation
      // to StockCountReconciliationView. Terminal records (completed) are rendered in locked mode when accessed.
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage4MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:submitted': [count1Completed],
          '$qaBizId:$qaLocId:completed': [count1Completed],
        },
        initialLinesByCount: {
          count1Id: [lineAApproved, lineBApproved],
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Assert terminal locked banner is displayed
      expect(find.textContaining('is completed and is locked from further mutations'), findsOneWidget);

      // Assert mutation action buttons are NOT present or rendered
      expect(find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn')), findsNothing);
      expect(find.byKey(const ValueKey('stock_count_reconciliation_cancel_btn')), findsNothing);

      // Direct repository contract verification
      final terminalRecords = await repo.getStockCounts(businessId: qaBizId, status: 'completed');
      expect(terminalRecords.length, equals(1));
      expect(terminalRecords.first.isCompleted, isTrue);
    });

    testWidgets('6. Mocked terminal rendering: Cancelled count retains saved cancellation state and rejects further mutations', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage4MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:submitted': [count2Cancelled],
          '$qaBizId:$qaLocId:cancelled': [count2Cancelled],
        },
        initialLinesByCount: {
          count2Id: [],
        },
        customCompleteStockCount: ({required countId, reconciledLines, lines}) async {
          throw Exception('Cannot complete stock count: session was cancelled.');
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Assert locked banner reflects cancelled status
      expect(find.textContaining('is cancelled and is locked from further mutations'), findsOneWidget);

      // Verify cancellation rejection invariant
      expect(
        () => repo.completeStockCount(countId: count2Id),
        throwsA(isA<Exception>().having((e) => e.toString(), 'msg', contains('cancelled'))),
      );
    });

    testWidgets('7. Definite save rejection never produces false success', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage4MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeCountSession],
        },
        initialLinesByCount: {
          inProgCountId: [lineA],
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          throw Exception('Permission denied: inventory.adjust required (42501)');
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final submitBtn = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
      expect(submitBtn, findsOneWidget);

      // User initiates submit
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      // If uncounted dialog appears, tap Proceed & Submit
      final proceedBtn = find.widgetWithText(ElevatedButton, 'Proceed & Submit');
      if (proceedBtn.evaluate().isNotEmpty) {
        await tester.tap(proceedBtn);
        await tester.pumpAndSettle();
      }

      // Assert definite error feedback displayed
      expect(find.textContaining('Submission failed: Exception: Permission denied'), findsOneWidget);

      // Assert button is re-enabled (busy state cleared) and no false success banner is shown
      final btnAfterFail = tester.widget<ElevatedButton>(submitBtn);
      expect(btnAfterFail.onPressed, isNotNull);
      expect(find.textContaining('submitted successfully'), findsNothing);
    });

    testWidgets('8A. ActiveStockCountView uncertain-save recovery: guarded fresh read resolves server commit', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool serverCommitted = false;
      bool navigatedToReconciliation = false;

      final submittedCountSession = StockCount(
        id: inProgCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'QA Count Location',
        countNumber: 'SC-2026-00004',
        countType: 'full',
        status: 'submitted',
        submittedAt: DateTime.now(),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage4MockStockCountRepository(
        initialLinesByCount: {
          inProgCountId: [lineA],
        },
        customGetStockCounts: ({businessId, locationId, status, limit = 50}) async {
          if (serverCommitted) return [];
          return [activeCountSession];
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          // Server commits successfully to PostgreSQL...
          serverCommitted = true;
          // ...but transport response is lost
          throw http.ClientException('Connection reset by peer');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          expect(countId, equals(inProgCountId));
          expect(businessId, equals(qaBizId));
          if (serverCommitted) return submittedCountSession;
          return activeCountSession;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
            onGoToReconciliation: () {
              navigatedToReconciliation = true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final submitBtn = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      final proceedBtn = find.widgetWithText(ElevatedButton, 'Proceed & Submit');
      if (proceedBtn.evaluate().isNotEmpty) {
        await tester.tap(proceedBtn);
        await tester.pumpAndSettle();
      }

      // Invariant: The UI did NOT assume rollback or throw an uncaught error.
      // Instead, it automatically executed the guarded fresh-state read, discovered
      // status 'submitted', displayed truthful success, called navigation, and cleared active session.
      expect(navigatedToReconciliation, isTrue);
      expect(find.textContaining('submitted for reconciliation'), findsOneWidget);
      expect(find.text('No Active Physical Count'), findsOneWidget);
    });

    testWidgets('8B. ActiveStockCountView uncertain-save recovery: read failure enters unresolved state with read-only retry', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool serverCommitted = false;
      bool failRecoveryRead = false;

      final submittedCountSession = StockCount(
        id: inProgCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'QA Count Location',
        countNumber: 'SC-2026-00004',
        countType: 'full',
        status: 'submitted',
        submittedAt: DateTime.now(),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage4MockStockCountRepository(
        initialLinesByCount: {
          inProgCountId: [lineA],
        },
        customGetStockCounts: ({businessId, locationId, status, limit = 50}) async {
          if (serverCommitted) return [];
          return [activeCountSession];
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          serverCommitted = true;
          failRecoveryRead = true;
          throw http.ClientException('Connection reset by peer');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          if (failRecoveryRead) {
            throw http.ClientException('Network unreachable on verification');
          }
          if (serverCommitted) return submittedCountSession;
          return activeCountSession;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // User entered counted quantity '99'
      final qtyFieldFinder = find.byType(TextFormField).first;
      await tester.enterText(qtyFieldFinder, '99');
      await tester.pump();
      expect(find.text('99'), findsOneWidget);

      final submitBtn = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      final proceedBtn = find.widgetWithText(ElevatedButton, 'Proceed & Submit');
      if (proceedBtn.evaluate().isNotEmpty) {
        await tester.tap(proceedBtn);
        await tester.pumpAndSettle();
      }

      // Invariant: Read failed, so UI entered unresolved outcome state
      expect(find.byKey(const ValueKey('active_count_unresolved_banner')), findsOneWidget);
      expect(find.text('Submission Outcome Unresolved'), findsOneWidget);

      // Invariant: Entered values are preserved in UI
      expect(find.text('99'), findsOneWidget);

      // Invariant: Mutation buttons are DISABLED (onPressed == null) while outcome is unresolved
      final submitBtnWidget = tester.widget<ElevatedButton>(submitBtn);
      expect(submitBtnWidget.onPressed, isNull);

      // Invariant: Automatic retry is NEVER dispatched
      expect(repo.submitCountCalls, equals(1));

      // Network recovers: user taps 'Check Status' (read-only retry)
      failRecoveryRead = false;
      final checkStatusBtn = find.byKey(const ValueKey('active_count_check_status_retry_btn'));
      expect(checkStatusBtn, findsOneWidget);
      await tester.tap(checkStatusBtn);
      await tester.pumpAndSettle();

      // Guarded read succeeds and establishes server commit
      expect(find.byKey(const ValueKey('active_count_unresolved_banner')), findsNothing);
      expect(find.textContaining('submitted for reconciliation'), findsOneWidget);
      expect(find.text('No Active Physical Count'), findsOneWidget);
      // Still exactly 1 submit call (read-only retry dispatched getStockCounts, not submit)
      expect(repo.submitCountCalls, equals(1));
    });

    testWidgets('8C. StockCountReconciliationView uncertain-save recovery: guarded fresh read resolves server finalization', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool serverFinalized = false;
      bool reconciliationCallbackInvoked = false;

      final countInReconcile = StockCount(
        id: inProgCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'QA Count Location',
        countNumber: 'SC-2026-00004',
        countType: 'full',
        status: 'submitted',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final finalizedCount = StockCount(
        id: inProgCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'QA Count Location',
        countNumber: 'SC-2026-00004',
        countType: 'full',
        status: 'completed',
        completedAt: DateTime.now(),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage4MockStockCountRepository(
        initialLinesByCount: {
          inProgCountId: [lineAApproved],
        },
        customGetStockCounts: ({businessId, locationId, status, limit = 50}) async {
          return [countInReconcile];
        },
        customCompleteStockCount: ({required countId, reconciledLines, lines}) async {
          serverFinalized = true;
          throw http.ClientException('Broken pipe on response');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          expect(countId, equals(inProgCountId));
          expect(businessId, equals(qaBizId));
          if (serverFinalized) return finalizedCount;
          return countInReconcile;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            onReconciliationCompleted: () {
              reconciliationCallbackInvoked = true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final finalizeBtn = find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn'));
      expect(finalizeBtn, findsOneWidget);
      await tester.tap(finalizeBtn);
      await tester.pumpAndSettle();

      final confirmBtn = find.widgetWithText(ElevatedButton, 'Finalize & Post');
      expect(confirmBtn, findsOneWidget);
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      // Guarded recovery read discovers completed status
      expect(reconciliationCallbackInvoked, isTrue);
      expect(find.textContaining('finalized successfully'), findsOneWidget);
    });

    testWidgets('8D. StockCountReconciliationView uncertain-save recovery: read failure enters unresolved state with read-only retry', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool serverFinalized = false;
      bool failRecoveryRead = false;

      final countInReconcile = StockCount(
        id: inProgCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'QA Count Location',
        countNumber: 'SC-2026-00004',
        countType: 'full',
        status: 'submitted',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final finalizedCount = StockCount(
        id: inProgCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'QA Count Location',
        countNumber: 'SC-2026-00004',
        countType: 'full',
        status: 'completed',
        completedAt: DateTime.now(),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage4MockStockCountRepository(
        initialLinesByCount: {
          inProgCountId: [lineAApproved],
        },
        customGetStockCounts: ({businessId, locationId, status, limit = 50}) async {
          return [countInReconcile];
        },
        customCompleteStockCount: ({required countId, reconciledLines, lines}) async {
          serverFinalized = true;
          failRecoveryRead = true;
          throw http.ClientException('Broken pipe on response');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          if (failRecoveryRead) {
            throw http.ClientException('Network down during verification');
          }
          if (serverFinalized) return finalizedCount;
          return countInReconcile;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final finalizeBtn = find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn'));
      await tester.tap(finalizeBtn);
      await tester.pumpAndSettle();

      final confirmBtn = find.widgetWithText(ElevatedButton, 'Finalize & Post');
      expect(confirmBtn, findsOneWidget);
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      // Assert unresolved banner shown
      expect(find.byKey(const ValueKey('reconciliation_unresolved_banner')), findsOneWidget);
      expect(find.text('Finalization Outcome Unresolved'), findsOneWidget);

      // Invariant: Finalize button is disabled
      final finalizeWidget = tester.widget<ElevatedButton>(finalizeBtn);
      expect(finalizeWidget.onPressed, isNull);

      // Network recovers: tap Check Status (read-only retry)
      failRecoveryRead = false;
      final checkStatusBtn = find.byKey(const ValueKey('reconciliation_check_status_retry_btn'));
      expect(checkStatusBtn, findsOneWidget);
      await tester.tap(checkStatusBtn);
      await tester.pumpAndSettle();

      // Resolves to finalized
      expect(find.byKey(const ValueKey('reconciliation_unresolved_banner')), findsNothing);
      expect(find.textContaining('finalized successfully'), findsOneWidget);
    });

    testWidgets('8E. Context switch during uncertain-save recovery invalidates stale operation and drops stale result', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool submitTriggered = false;

      final repo = Stage4MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeCountSession],
          '$qaBizId:$secondaryLocId:in_progress': [],
        },
        initialLinesByCount: {
          inProgCountId: [lineA],
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          submitTriggered = true;
          throw http.ClientException('Lost connection');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          // Slow recovery read for primary location
          await Future.delayed(const Duration(milliseconds: 100));
          return null;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final submitBtn = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      final proceedBtn = find.widgetWithText(ElevatedButton, 'Proceed & Submit');
      if (proceedBtn.evaluate().isNotEmpty) {
        await tester.tap(proceedBtn);
        await tester.pump();
      }

      // Switch location context while recovery is in-flight
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: secondaryLocId,
            repository: repo,
            locationRepository: locRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Invariant: New context is clean and has no stale banner or error
      expect(submitTriggered, isTrue);
      expect(find.byKey(const ValueKey('active_count_unresolved_banner')), findsNothing);
      expect(find.text('No Active Physical Count'), findsOneWidget);
    });

    testWidgets('8F. ActiveStockCountView uncertain save: target count absent or inaccessible on server remains unresolved', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage4MockStockCountRepository(
        initialLinesByCount: {
          inProgCountId: [lineA],
        },
        customGetStockCounts: ({businessId, locationId, status, limit = 50}) async {
          return [activeCountSession];
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          throw http.ClientException('Connection reset by peer');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          // Record is absent or inaccessible (returns null)
          return null;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final qtyFieldFinder = find.byType(TextFormField).first;
      await tester.enterText(qtyFieldFinder, '99');
      await tester.pump();

      final submitBtn = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      final proceedBtn = find.widgetWithText(ElevatedButton, 'Proceed & Submit');
      if (proceedBtn.evaluate().isNotEmpty) {
        await tester.tap(proceedBtn);
        await tester.pumpAndSettle();
      }

      // Invariant: Target absent does NOT produce false failure; remains unresolved with retry
      expect(find.byKey(const ValueKey('active_count_unresolved_banner')), findsOneWidget);
      expect(find.text('Submission Outcome Unresolved'), findsOneWidget);
      expect(find.text('99'), findsOneWidget);

      // Invariant: Mutation controls are disabled (onPressed == null)
      final submitBtnWidget = tester.widget<ElevatedButton>(submitBtn);
      expect(submitBtnWidget.onPressed, isNull);

      // Invariant: Exactly one submit call was made (never automatically retried)
      expect(repo.submitCountCalls, equals(1));
    });

    testWidgets('8G. ActiveStockCountView uncertain save: verified cancelled status transitions to locked terminal state', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage4MockStockCountRepository(
        initialLinesByCount: {
          inProgCountId: [lineA],
        },
        customGetStockCounts: ({businessId, locationId, status, limit = 50}) async {
          return [activeCountSession];
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          throw http.ClientException('Connection reset by peer');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          // Server shows count was cancelled
          return count2Cancelled;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final submitBtn = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      final proceedBtn = find.widgetWithText(ElevatedButton, 'Proceed & Submit');
      if (proceedBtn.evaluate().isNotEmpty) {
        await tester.tap(proceedBtn);
        await tester.pumpAndSettle();
      }

      // Invariant: Cancelled terminal state recognized
      expect(find.textContaining('cancelled and locked'), findsOneWidget);
    });

    testWidgets('8H. ActiveStockCountView uncertain save: unexpected status remains unresolved with retry', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final unexpectedCount = StockCount(
        id: inProgCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'QA Count Location',
        countNumber: 'SC-2026-00004',
        countType: 'full',
        status: 'archived', // Unexpected status
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage4MockStockCountRepository(
        initialLinesByCount: {
          inProgCountId: [lineA],
        },
        customGetStockCounts: ({businessId, locationId, status, limit = 50}) async {
          return [activeCountSession];
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          throw http.ClientException('Connection reset by peer');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          return unexpectedCount;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final submitBtn = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      final proceedBtn = find.widgetWithText(ElevatedButton, 'Proceed & Submit');
      if (proceedBtn.evaluate().isNotEmpty) {
        await tester.tap(proceedBtn);
        await tester.pumpAndSettle();
      }

      // Invariant: Unexpected status remains unresolved with banner
      expect(find.byKey(const ValueKey('active_count_unresolved_banner')), findsOneWidget);
      expect(find.text('Submission Outcome Unresolved'), findsOneWidget);
      expect(find.textContaining('unexpected status "archived"'), findsOneWidget);
      final submitBtnWidget = tester.widget<ElevatedButton>(submitBtn);
      expect(submitBtnWidget.onPressed, isNull);
    });

    testWidgets('8I. StockCountReconciliationView uncertain save: eligible nonterminal status (submitted) restores overrides and informs operator', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final countInReconcile = StockCount(
        id: inProgCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'QA Count Location',
        countNumber: 'SC-2026-00004',
        countType: 'full',
        status: 'submitted',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage4MockStockCountRepository(
        initialLinesByCount: {
          inProgCountId: [lineAApproved],
        },
        customGetStockCounts: ({businessId, locationId, status, limit = 50}) async {
          return [countInReconcile];
        },
        customCompleteStockCount: ({required countId, reconciledLines, lines}) async {
          throw http.ClientException('Broken pipe on response');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          // Finalization was not recorded on server; status is still 'submitted'
          return countInReconcile;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter recount override '15'
      final recountField = find.byType(TextFormField).first;
      await tester.enterText(recountField, '15');
      await tester.pump();
      expect(find.text('15'), findsOneWidget);

      final finalizeBtn = find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn'));
      await tester.tap(finalizeBtn);
      await tester.pumpAndSettle();

      final confirmBtn = find.widgetWithText(ElevatedButton, 'Finalize & Post');
      expect(confirmBtn, findsOneWidget);
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      // Invariant: Nonterminal state discovered; recount override preserved, operator informed
      expect(find.text('15'), findsOneWidget);
      expect(find.textContaining('remains in reconciliation. Entered recount overrides have been preserved'), findsOneWidget);
      expect(repo.completeCountCalls, equals(1)); // zero automatic retries
    });

    testWidgets('8J. ActiveStockCountView ordinary refresh during unresolved outcome cannot unlock mutations or wipe inputs', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage4MockStockCountRepository(
        initialLinesByCount: {
          inProgCountId: [lineA],
        },
        customGetStockCounts: ({businessId, locationId, status, limit = 50}) async {
          return [activeCountSession];
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          throw http.ClientException('Connection reset by peer');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          throw http.ClientException('Network unreachable');
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final qtyFieldFinder = find.byType(TextFormField).first;
      await tester.enterText(qtyFieldFinder, '99');
      await tester.pump();

      final submitBtn = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      final proceedBtn = find.widgetWithText(ElevatedButton, 'Proceed & Submit');
      if (proceedBtn.evaluate().isNotEmpty) {
        await tester.tap(proceedBtn);
        await tester.pumpAndSettle();
      }

      // Verify unresolved state active
      expect(find.byKey(const ValueKey('active_count_unresolved_banner')), findsOneWidget);
      expect(find.text('99'), findsOneWidget);

      // Attempt ordinary refresh by re-mounting with identical context
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Invariant: Unresolved outcome protection and preserved input persist
      expect(find.byKey(const ValueKey('active_count_unresolved_banner')), findsOneWidget);
      expect(find.text('99'), findsOneWidget);
      final submitBtnWidget = tester.widget<ElevatedButton>(submitBtn);
      expect(submitBtnWidget.onPressed, isNull);
    });

    testWidgets('8K. StockCountReconciliationView ordinary refresh during unresolved outcome cannot unlock mutations or wipe inputs', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final countInReconcile = StockCount(
        id: inProgCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'QA Count Location',
        countNumber: 'SC-2026-00004',
        countType: 'full',
        status: 'submitted',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage4MockStockCountRepository(
        initialLinesByCount: {
          inProgCountId: [lineAApproved],
        },
        customGetStockCounts: ({businessId, locationId, status, limit = 50}) async {
          return [countInReconcile];
        },
        customCompleteStockCount: ({required countId, reconciledLines, lines}) async {
          throw http.ClientException('Broken pipe on response');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          throw http.ClientException('Network down');
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final recountField = find.byType(TextFormField).first;
      await tester.enterText(recountField, '15');
      await tester.pump();
      expect(find.text('15'), findsOneWidget);

      final finalizeBtn = find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn'));
      await tester.tap(finalizeBtn);
      await tester.pumpAndSettle();

      final confirmBtn = find.widgetWithText(ElevatedButton, 'Finalize & Post');
      expect(confirmBtn, findsOneWidget);
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      // Verify unresolved state active
      expect(find.byKey(const ValueKey('reconciliation_unresolved_banner')), findsOneWidget);
      expect(find.text('15'), findsOneWidget);

      // Attempt ordinary refresh by re-mounting with identical context
      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Invariant: Unresolved protection and preserved input persist
      expect(find.byKey(const ValueKey('reconciliation_unresolved_banner')), findsOneWidget);
      expect(find.text('15'), findsOneWidget);
      final finalizeWidget = tester.widget<ElevatedButton>(finalizeBtn);
      expect(finalizeWidget.onPressed, isNull);
    });

    testWidgets('8L. ActiveStockCountView uncertain save: line read held pending keeps recovery locked and mutations unavailable', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      int linesCallCount = 0;
      Completer<List<StockCountLine>> recoveryLinesCompleter = Completer<List<StockCountLine>>();

      final repo = Stage4MockStockCountRepository(
        initialLinesByCount: {
          inProgCountId: [lineA],
        },
        customGetStockCounts: ({businessId, locationId, status, limit = 50}) async {
          return [activeCountSession];
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          throw http.ClientException('Connection reset by peer');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          return activeCountSession; // in_progress
        },
        customGetStockCountLines: ({required countId}) async {
          linesCallCount++;
          if (linesCallCount == 1) {
            return [lineA];
          }
          return recoveryLinesCompleter.future;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // User enters counted quantity '99'
      final qtyFieldFinder = find.byType(TextFormField).first;
      await tester.enterText(qtyFieldFinder, '99');
      await tester.pump();
      expect(find.text('99'), findsOneWidget);

      final submitBtn = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
      await tester.tap(submitBtn);
      await tester.pump();

      // Exact-ID header read finished and line read is currently pending
      // Invariant: Recovery remains locked; all mutations unavailable; no second mutation call
      final submitBtnWidget = tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Submit for Reconciliation'));
      expect(submitBtnWidget.onPressed, isNull);

      final cancelBtnWidget = tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Cancel Session'));
      expect(cancelBtnWidget.onPressed, isNull);

      final removeStepper = tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.remove_circle_outline).first);
      expect(removeStepper.onPressed, isNull);

      final addStepper = tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.add_circle_outline).first);
      expect(addStepper.onPressed, isNull);

      final activeQtyField = tester.widget<TextFormField>(find.byType(TextFormField).first);
      expect(activeQtyField.enabled, isFalse);

      expect(repo.submitCountCalls, equals(1));

      // Fail that line read
      recoveryLinesCompleter.completeError(http.ClientException('Line refresh timed out'));
      await tester.pumpAndSettle();

      // Outcome remains unresolved with preserved inputs and retry
      expect(find.byKey(const ValueKey('active_count_unresolved_banner')), findsOneWidget);
      expect(find.textContaining('authoritative count lines could not be refreshed'), findsOneWidget);
      expect(find.text('99'), findsOneWidget);

      // Retry successfully through UI
      recoveryLinesCompleter = Completer<List<StockCountLine>>()..complete([lineA]);
      final checkStatusBtn = find.byKey(const ValueKey('active_count_check_status_retry_btn'));
      await tester.tap(checkStatusBtn);
      await tester.pumpAndSettle();

      // Recovery complete
      expect(find.byKey(const ValueKey('active_count_unresolved_banner')), findsNothing);
      expect(find.textContaining('remains in progress. Entered quantities have been preserved for review'), findsOneWidget);
      expect(find.text('99'), findsOneWidget);
      expect(repo.submitCountCalls, equals(1));
    });

    testWidgets('8M. ActiveStockCountView uncertain save: context switch while line read is pending drops stale result cleanly', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      int linesCallCount = 0;
      final recoveryLinesCompleter = Completer<List<StockCountLine>>();

      final repo = Stage4MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeCountSession],
          '$qaBizId:$secondaryLocId:in_progress': [],
        },
        initialLinesByCount: {
          inProgCountId: [lineA],
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          throw http.ClientException('Connection reset by peer');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          return activeCountSession;
        },
        customGetStockCountLines: ({required countId}) async {
          linesCallCount++;
          if (linesCallCount == 1) {
            return [lineA];
          }
          return recoveryLinesCompleter.future;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final submitBtn = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
      await tester.tap(submitBtn);
      await tester.pump();

      final proceedBtn = find.widgetWithText(ElevatedButton, 'Proceed & Submit');
      if (proceedBtn.evaluate().isNotEmpty) {
        await tester.tap(proceedBtn);
        await tester.pump();
      }

      // Switch context while line read is pending
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: secondaryLocId,
            repository: repo,
            locationRepository: locRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Complete old line read
      recoveryLinesCompleter.complete([lineA]);
      await tester.pumpAndSettle();

      // Invariant: New context is clean and has no stale banner or error
      expect(find.byKey(const ValueKey('active_count_unresolved_banner')), findsNothing);
      expect(find.text('No Active Physical Count'), findsOneWidget);
    });

    testWidgets('8N. StockCountReconciliationView uncertain save: line read held pending keeps recovery locked and mutations unavailable', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final countInReconcile = StockCount(
        id: inProgCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'QA Count Location',
        countNumber: 'SC-2026-00004',
        countType: 'full',
        status: 'submitted',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      int linesCallCount = 0;
      Completer<List<StockCountLine>> recoveryLinesCompleter = Completer<List<StockCountLine>>();

      final repo = Stage4MockStockCountRepository(
        initialLinesByCount: {
          inProgCountId: [lineAApproved],
        },
        customGetStockCounts: ({businessId, locationId, status, limit = 50}) async {
          return [countInReconcile];
        },
        customCompleteStockCount: ({required countId, reconciledLines, lines}) async {
          throw http.ClientException('Broken pipe on response');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          return countInReconcile;
        },
        customGetStockCountLines: ({required countId}) async {
          linesCallCount++;
          if (linesCallCount == 1) {
            return [lineAApproved];
          }
          return recoveryLinesCompleter.future;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter recount override '15'
      final recountField = find.byType(TextFormField).first;
      await tester.enterText(recountField, '15');
      await tester.pump();
      expect(find.text('15'), findsOneWidget);

      final finalizeBtn = find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn'));
      await tester.tap(finalizeBtn);
      await tester.pumpAndSettle();

      final confirmBtn = find.widgetWithText(ElevatedButton, 'Finalize & Post');
      expect(confirmBtn, findsOneWidget);
      await tester.tap(confirmBtn);
      await tester.pump();

      // Line read is pending: verify mutations and inputs locked
      final finalizeBtnWidget = tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Apply Adjustments & Finalize'));
      expect(finalizeBtnWidget.onPressed, isNull);

      final cancelBtnWidget = tester.widget<OutlinedButton>(find.byKey(const ValueKey('stock_count_reconciliation_cancel_btn')));
      expect(cancelBtnWidget.onPressed, isNull);

      final recountInput = tester.widget<TextFormField>(find.byType(TextFormField).first);
      expect(recountInput.enabled, isFalse);

      expect(repo.completeCountCalls, equals(1));

      // Fail that line read
      recoveryLinesCompleter.completeError(http.ClientException('Reconciliation line refresh failed'));
      await tester.pumpAndSettle();

      // Outcome remains unresolved with preserved inputs and retry
      expect(find.byKey(const ValueKey('reconciliation_unresolved_banner')), findsOneWidget);
      expect(find.textContaining('authoritative lines could not be refreshed'), findsOneWidget);
      expect(find.text('15'), findsOneWidget);

      // Retry successfully through UI
      recoveryLinesCompleter = Completer<List<StockCountLine>>()..complete([lineAApproved]);
      final checkStatusBtn = find.byKey(const ValueKey('reconciliation_check_status_retry_btn'));
      await tester.tap(checkStatusBtn);
      await tester.pumpAndSettle();

      // Recovery complete
      expect(find.byKey(const ValueKey('reconciliation_unresolved_banner')), findsNothing);
      expect(find.textContaining('remains in reconciliation. Entered recount overrides have been preserved'), findsOneWidget);
      expect(find.text('15'), findsOneWidget);
      expect(repo.completeCountCalls, equals(1));
    });

    testWidgets('8O. StockCountReconciliationView uncertain save: context switch while line read is pending drops stale result cleanly', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final countInReconcile = StockCount(
        id: inProgCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'QA Count Location',
        countNumber: 'SC-2026-00004',
        countType: 'full',
        status: 'submitted',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      int linesCallCount = 0;
      final recoveryLinesCompleter = Completer<List<StockCountLine>>();

      final repo = Stage4MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:submitted': [countInReconcile],
          '$qaBizId:$secondaryLocId:submitted': [],
        },
        initialLinesByCount: {
          inProgCountId: [lineAApproved],
        },
        customCompleteStockCount: ({required countId, reconciledLines, lines}) async {
          throw http.ClientException('Broken pipe on response');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          return countInReconcile;
        },
        customGetStockCountLines: ({required countId}) async {
          linesCallCount++;
          if (linesCallCount == 1) {
            return [lineAApproved];
          }
          return recoveryLinesCompleter.future;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final finalizeBtn = find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn'));
      await tester.tap(finalizeBtn);
      await tester.pumpAndSettle();

      final confirmBtn = find.widgetWithText(ElevatedButton, 'Finalize & Post');
      expect(confirmBtn, findsOneWidget);
      await tester.tap(confirmBtn);
      await tester.pump();

      // Switch context while line read is pending
      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: secondaryLocId,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Complete old line read
      recoveryLinesCompleter.complete([lineAApproved]);
      await tester.pumpAndSettle();

      // Invariant: New context is clean and has no stale banner or error
      expect(find.byKey(const ValueKey('reconciliation_unresolved_banner')), findsNothing);
      expect(find.text('No Count Pending Reconciliation'), findsOneWidget);
    });

    test('9. Authoritative Stage 2 baseline verification against checksum-verified post_run_qa_state.json fixture', () async {
      // Exact verified SHA-256 digests of the Attempt 4 archive fixture under
      // Windows CRLF checkout and POSIX LF checkout.
      const validFixtureSha256s = <String>{
        '08e05292b7bb9d5ad4638118c9b22480edf3690d54bd3c6b2c1a0e88e33dcd90',
        'bb569ef02899bfec51174f0abc960fe26666e9ee00648232c0f6d0ce3ec61bd1',
      };
      final fixtureFile = File('test/fixtures/stock_counts_stage2_attempt4_post_run_qa_state.json');
      expect(fixtureFile.existsSync(), isTrue, reason: 'Attempt 4 evidence fixture must exist');

      final String actualSha256;
      if (Platform.isWindows) {
        final hashResult = Process.runSync('powershell', [
          '-NoProfile',
          '-Command',
          r'(Get-FileHash -Algorithm SHA256 test/fixtures/stock_counts_stage2_attempt4_post_run_qa_state.json).Hash.ToLower()',
        ]);
        actualSha256 = hashResult.stdout.toString().trim();
      } else {
        final hashResult = Process.runSync('sha256sum', [
          fixtureFile.path,
        ]);
        actualSha256 = hashResult.stdout.toString().trim().split(RegExp(r'\s+')).first.toLowerCase();
      }
      expect(
        validFixtureSha256s.contains(actualSha256),
        isTrue,
        reason: 'Fixture SHA-256 ($actualSha256) must match Attempt 4 archive',
      );

      final fixtureBytes = fixtureFile.readAsBytesSync();
      final jsonMap = jsonDecode(utf8.decode(fixtureBytes)) as Map<String, dynamic>;

      // Verify captured summary numbers
      expect(jsonMap['stock_counts'], equals(3));
      expect(jsonMap['stock_count_lines'], equals(6));
      expect(jsonMap['inventory_ledger'], equals(4));

      // Verify exact count sessions and statuses
      final countIds = (jsonMap['count_ids'] as List).cast<Map<String, dynamic>>();
      expect(countIds.length, equals(3));
      expect(countIds[0]['id'], equals('4952e1de-cee1-4f3b-b19b-30a17c7498f8'));
      expect(countIds[0]['count_number'], equals('SC-2026-00001'));
      expect(countIds[0]['status'], equals('completed'));

      expect(countIds[1]['id'], equals('62a60702-0947-4642-8e74-e4e196f129e0'));
      expect(countIds[1]['count_number'], equals('SC-2026-00002'));
      expect(countIds[1]['status'], equals('cancelled'));

      expect(countIds[2]['id'], equals('e840ce58-4e1e-43bc-a75c-f992fbc91989'));
      expect(countIds[2]['count_number'], equals('SC-2026-00003'));
      expect(countIds[2]['status'], equals('completed'));

      // Verify exact ledger rows
      final ledgerRows = (jsonMap['ledger_rows'] as List).cast<Map<String, dynamic>>();
      expect(ledgerRows.length, equals(4));
      expect(ledgerRows[0]['quantity_delta'], equals(4));
      expect(ledgerRows[1]['quantity_delta'], equals(5));
      expect(ledgerRows[2]['quantity_delta'], equals(3));
      expect(ledgerRows[3]['quantity_delta'], equals(2));

      // Verify exact final balances
      final balances = (jsonMap['balances'] as List).cast<Map<String, dynamic>>();
      expect(balances.length, equals(2));
      final balA = balances.firstWhere((b) => b['variant_id'] == variantA);
      final balB = balances.firstWhere((b) => b['variant_id'] == variantB);

      expect(balA['available_qty'], equals(30));
      expect(balA['version'], equals(4));
      expect(balB['available_qty'], equals(19));
      expect(balB['version'], equals(4));

      // Explicit Invariant Documentation:
      // Note: Fields not present in this evidence fixture:
      // - reference_id is not stored in post_run_qa_state.json ledger rows.
      // - individual line quantities (expected_qty, counted_qty) are not stored in post_run_qa_state.json.
      // - location_id is not in post_run_qa_state.json balance rows.
      // This test verifies the authentic captured evidence without inventing uncaptured fields.
    });
  });
}
