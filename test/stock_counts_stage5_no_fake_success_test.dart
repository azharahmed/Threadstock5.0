// test/stock_counts_stage5_no_fake_success_test.dart
//
// Module 08 Stage 5: No Fake Success Offline Verification
// Covers start, submit, recount, finalize, and cancellation responses across both views,
// ensuring strict semantic validation, contract adherence (lines_count, lines_processed, reason),
// explicit zero preservation, truthful partial status, and no false notifications or callbacks.

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/stock_count_repository.dart';
import 'package:threadstock/features/inventory/domain/inventory_change_notifier.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/domain/models/stock_count.dart';
import 'package:threadstock/features/inventory/domain/models/stock_count_line.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/presentation/widgets/active_stock_count_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart';

class _MockHttpTransport extends http.BaseClient {
  _MockHttpTransport({this.handler});

  Future<http.Response> Function(http.BaseRequest request)? handler;
  final List<http.BaseRequest> capturedRequests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    capturedRequests.add(request);
    if (handler != null) {
      final res = await handler!(request);
      return http.StreamedResponse(
        Stream.value(res.bodyBytes),
        res.statusCode,
        headers: res.headers,
        request: request,
      );
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode('[]')),
      200,
      headers: {'content-type': 'application/json'},
      request: request,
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

class Stage5MockLocationRepo extends LocationRepository {
  Stage5MockLocationRepo({this.mockLocations = const []});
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

class Stage5MockProductRepo extends ProductRepository {
  Stage5MockProductRepo({this.customFindVariantBySkuOrBarcode});
  final Future<ProductVariant?> Function(String query)? customFindVariantBySkuOrBarcode;

  @override
  Future<ProductVariant?> findVariantBySkuOrBarcode(
    String query, {
    String? businessId,
  }) async {
    if (customFindVariantBySkuOrBarcode != null) {
      return customFindVariantBySkuOrBarcode!(query);
    }
    return null;
  }
}

class Stage5MockStockCountRepository extends StockCountRepository {
  Stage5MockStockCountRepository({
    Map<String, List<StockCount>>? initialCountsByScope,
    Map<String, List<StockCountLine>>? initialLinesByCount,
    this.customGetStockCounts,
    this.customGetStockCountLines,
    this.customStartStockCount,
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
    String? businessId,
    required String locationId,
    String countType,
    String? notes,
  })? customStartStockCount;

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
  int startCountCalls = 0;
  int submitCountCalls = 0;
  int completeCountCalls = 0;
  int cancelCountCalls = 0;

  List<Map<String, dynamic>>? lastSubmittedLines;
  String? lastCancelledReason;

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
    if (customGetStockCounts != null) {
      return customGetStockCounts!(
        businessId: businessId,
        status: status,
        locationId: locationId,
        limit: limit,
      );
    }
    final key = _scopeKey(businessId, locationId, status);
    if (countsByScope.containsKey(key)) return countsByScope[key]!;
    final wildcardKey = _scopeKey(businessId, 'all', status);
    if (countsByScope.containsKey(wildcardKey)) return countsByScope[wildcardKey]!;
    return [];
  }

  @override
  Future<StockCount?> getStockCountById({
    required String countId,
    String? businessId,
  }) async {
    getStockCountByIdCalls++;
    if (customGetStockCountById != null) {
      return customGetStockCountById!(countId: countId, businessId: businessId);
    }
    for (final list in countsByScope.values) {
      for (final sc in list) {
        if (sc.id == countId) return sc;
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
  Future<Map<String, dynamic>> startStockCount({
    String? businessId,
    required String locationId,
    String countType = 'full',
    String? notes,
  }) async {
    startCountCalls++;
    if (customStartStockCount != null) {
      return customStartStockCount!(
        businessId: businessId,
        locationId: locationId,
        countType: countType,
        notes: notes,
      );
    }
    return {
      'success': true,
      'count_id': 'a0000000-0000-0000-0000-000000000005',
      'count_number': 'SC-2026-STAGE5',
      'status': 'in_progress',
      'lines_count': 10,
    };
  }

  @override
  Future<Map<String, dynamic>> submitStockCount({
    required String countId,
    required List<Map<String, dynamic>> lines,
  }) async {
    submitCountCalls++;
    lastSubmittedLines = lines;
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
      'count_number': 'SC-2026-STAGE5',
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
    lastCancelledReason = reason;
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
  const qaBizId = 'biz-stage5-qa';
  const qaLocId = 'loc-stage5-qa';
  const sessionCountId = 'a0000000-0000-0000-0000-000000000005';

  final locRepo = Stage5MockLocationRepo(
    mockLocations: [
      StockLocation(
        id: qaLocId,
        businessId: qaBizId,
        name: 'Stage 5 Testing Location',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    ],
  );

  final activeSession = StockCount(
    id: sessionCountId,
    businessId: qaBizId,
    locationId: qaLocId,
    locationName: 'Stage 5 Testing Location',
    countNumber: 'SC-2026-00005',
    countType: 'full',
    status: 'in_progress',
    startedAt: DateTime.now(),
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final lineItem1 = StockCountLine(
    id: 'line-item-1',
    businessId: qaBizId,
    countId: sessionCountId,
    variantId: 'var-item-1',
    sku: 'TS-TEE-BLK-M',
    productName: 'Signature Crew Tee',
    expectedQty: 20,
    countedQty: null,
    status: 'pending',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final lineItem2 = StockCountLine(
    id: 'line-item-2',
    businessId: qaBizId,
    countId: sessionCountId,
    variantId: 'var-item-2',
    sku: 'TS-TEE-WHT-L',
    productName: 'Signature Crew Tee',
    expectedQty: 10,
    countedQty: 14,
    status: 'counted',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final lineItemConflicted = StockCountLine(
    id: 'line-item-reconcile-1',
    businessId: qaBizId,
    countId: sessionCountId,
    variantId: 'var-item-3',
    sku: 'TS-HOOD-BLK-L',
    productName: 'Heavyweight Hoodie',
    expectedQty: 5,
    countedQty: 4,
    reconciledQty: 4,
    reason: 'Balance version drift',
    status: 'requires_recount',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  setUp(() {
    AuthorizationService.instance.resetForTesting();
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      permissions: {'inventory.adjust', 'inventory.view'},
    );
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
  });

  group('Module 08 Stage 5: No Fake Success - Repository & Notification Guarantees', () {
    test('1A. completeStockCount notifies InventoryChangeNotifier ONLY on semantic success with status completed and matching count_id', () async {
      int notifications = 0;
      void listener() => notifications++;
      InventoryChangeNotifier.instance.addListener(listener);
      addTearDown(() => InventoryChangeNotifier.instance.removeListener(listener));

      final transport = _MockHttpTransport(
        handler: (req) async {
          expect(req.url.path, contains('complete_stock_count'));
          return http.Response(
            jsonEncode({
              'success': true,
              'status': 'completed',
              'count_id': sessionCountId,
              'lines_reconciled': 2,
              'ledger_adjustments_posted': 1,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        },
      );

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = StockCountRepository(client: client);

      final result = await repo.completeStockCount(countId: sessionCountId);
      expect(result['success'], isTrue);
      expect(result['status'], equals('completed'));
      expect(result['count_id'], equals(sessionCountId));
      expect(notifications, equals(1));
    });

    test('1B. completeStockCount does NOT notify InventoryChangeNotifier on semantic failure or conflict', () async {
      int notifications = 0;
      void listener() => notifications++;
      InventoryChangeNotifier.instance.addListener(listener);
      addTearDown(() => InventoryChangeNotifier.instance.removeListener(listener));

      final transport = _MockHttpTransport(
        handler: (req) async {
          return http.Response(
            jsonEncode({
              'success': false,
              'status': 'in_reconciliation',
              'message': 'Cannot complete: 1 item requires recount',
              'conflict_count': 1,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        },
      );

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = StockCountRepository(client: client);

      final result = await repo.completeStockCount(countId: sessionCountId);
      expect(result['success'], isFalse);
      expect(result['status'], equals('in_reconciliation'));
      // Invariant: Notifications must NOT fire on semantic failure
      expect(notifications, equals(0));
    });

    test('1C. completeStockCount does NOT notify InventoryChangeNotifier on empty or malformed server response', () async {
      int notifications = 0;
      void listener() => notifications++;
      InventoryChangeNotifier.instance.addListener(listener);
      addTearDown(() => InventoryChangeNotifier.instance.removeListener(listener));

      final transport = _MockHttpTransport(
        handler: (req) async {
          return http.Response(
            jsonEncode({}),
            200,
            headers: {'content-type': 'application/json'},
          );
        },
      );

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = StockCountRepository(client: client);

      final result = await repo.completeStockCount(countId: sessionCountId);
      expect(result['success'], isNull);
      expect(notifications, equals(0));
    });

    test('1D. completeStockCount does NOT notify InventoryChangeNotifier when returned count_id is mismatched or missing', () async {
      int notifications = 0;
      void listener() => notifications++;
      InventoryChangeNotifier.instance.addListener(listener);
      addTearDown(() => InventoryChangeNotifier.instance.removeListener(listener));

      final transport = _MockHttpTransport(
        handler: (req) async {
          return http.Response(
            jsonEncode({
              'success': true,
              'status': 'completed',
              'count_id': 'b0000000-0000-0000-0000-999999999999', // wrong ID!
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        },
      );

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = StockCountRepository(client: client);

      final result = await repo.completeStockCount(countId: sessionCountId);
      expect(result['count_id'], isNot(equals(sessionCountId)));
      // Invariant: Notifications must NOT fire when identity does not match
      expect(notifications, equals(0));
    });

    test('1E. completeStockCount does NOT notify InventoryChangeNotifier when success is string "true"', () async {
      int notifications = 0;
      void listener() => notifications++;
      InventoryChangeNotifier.instance.addListener(listener);
      addTearDown(() => InventoryChangeNotifier.instance.removeListener(listener));

      final transport = _MockHttpTransport(
        handler: (req) async {
          return http.Response(
            jsonEncode({
              'success': 'true', // string, not boolean!
              'status': 'completed',
              'count_id': sessionCountId,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        },
      );

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = StockCountRepository(client: client);

      final result = await repo.completeStockCount(countId: sessionCountId);
      expect(result['success'], equals('true'));
      expect(notifications, equals(0));
    });
  });

  group('Module 08 Stage 5: ActiveStockCountView - Start Count Contract Adherence', () {
    testWidgets('2A. Start count with valid success and lines_count displays truthful scope', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {},
        customStartStockCount: ({businessId, required locationId, countType = 'full', notes}) async {
          return {
            'success': true,
            'status': 'in_progress',
            'count_id': 'b0000000-0000-0000-0000-000000000042',
            'count_number': 'SC-2026-00042',
            'lines_count': 14,
          };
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

      final startBtn = find.widgetWithText(ElevatedButton, 'Start Stock Count');
      expect(startBtn, findsOneWidget);
      await tester.tap(startBtn);
      await tester.pumpAndSettle();

      final modalStartBtn = find.widgetWithText(ElevatedButton, 'Start Count');
      expect(modalStartBtn, findsOneWidget);
      await tester.tap(modalStartBtn);
      await tester.pumpAndSettle();

      expect(repo.startCountCalls, equals(1));
      expect(find.text('Count started successfully: SC-2026-00042 (14 items in scope)'), findsOneWidget);
    });

    testWidgets('2B. Start count with missing lines_count produces truthful generic text without invented numbers', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {},
        customStartStockCount: ({businessId, required locationId, countType = 'full', notes}) async {
          return {
            'success': true,
            'status': 'in_progress',
            'count_id': 'b0000000-0000-0000-0000-000000000043',
            'count_number': 'SC-2026-00043',
            // lines_count omitted
          };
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

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start Stock Count'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start Count'));
      await tester.pumpAndSettle();

      // Truthful generic text without invented numbers or blank parentheses
      expect(find.text('Count started successfully: SC-2026-00043'), findsOneWidget);
      expect(find.textContaining('items in scope'), findsNothing);
    });

    testWidgets('2C. Non-throwing start failure (success=false) displays error without false success or data reload', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {},
        customStartStockCount: ({businessId, required locationId, countType = 'full', notes}) async {
          return {
            'success': false,
            'message': 'Location already has an active session',
          };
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

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start Stock Count'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start Count'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Location already has an active session'), findsOneWidget);
      expect(find.textContaining('started successfully'), findsNothing);
    });

    testWidgets('2D1. Start count with non-UUID or missing count_id is treated as unverified failure', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {},
        customStartStockCount: ({businessId, required locationId, countType = 'full', notes}) async {
          return {
            'success': true,
            'status': 'in_progress',
            'count_id': 'malformed-not-a-uuid',
            'count_number': 'SC-2026-00044',
          };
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

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start Stock Count'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start Count'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to start count: server returned an invalid or unsuccessful response.'), findsOneWidget);
      expect(find.textContaining('started successfully'), findsNothing);
    });

    testWidgets('2D2. Start count with valid count_id but string success="true" is treated as unverified failure', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {},
        customStartStockCount: ({businessId, required locationId, countType = 'full', notes}) async {
          return {
            'success': 'true', // string, not boolean!
            'status': 'in_progress',
            'count_id': '00000000-0000-0000-0000-000000000001',
            'count_number': 'SC-2026-00044',
          };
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

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start Stock Count'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Start Count'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to start count: server returned an invalid or unsuccessful response.'), findsOneWidget);
      expect(find.textContaining('started successfully'), findsNothing);
    });
  });

  group('Module 08 Stage 5: ActiveStockCountView - Explicit Zero & Submit Validation', () {
    testWidgets('3A. Explicit zero count is preserved as valid and serialized in payload', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem1], // uncounted item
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

      // Enter explicit 0 for lineItem1
      final qtyField = find.byType(TextFormField).first;
      await tester.enterText(qtyField, '0');
      await tester.pump();

      // Submit
      final submitBtn = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      // Invariant: The line has an explicit count (0), so NO uncounted dialog is displayed
      expect(find.text('Uncounted Items Remain'), findsNothing);

      // Verify payload serialized explicit 0
      expect(repo.submitCountCalls, equals(1));
      expect(repo.lastSubmittedLines, isNotNull);
      final submitted1 = repo.lastSubmittedLines!.firstWhere((l) => l['variant_id'] == 'var-item-1');
      expect(submitted1['counted_qty'], equals(0));
    });

    testWidgets('3B. Uncounted line guides operator back to enter missing counts; reviewing cancels submit without auto-zeroing', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem1], // uncounted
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

      expect(find.text('Uncounted Items Remain'), findsOneWidget);
      expect(find.textContaining('All items must have an explicit count recorded before submission'), findsOneWidget);
      expect(find.text('Proceed & Submit'), findsNothing);

      // Tap Review & Count Items
      await tester.tap(find.widgetWithText(ElevatedButton, 'Review & Count Items'));
      await tester.pumpAndSettle();

      expect(repo.submitCountCalls, equals(0));
    });

    testWidgets('3C. Submit count uses lines_processed contract field and triggers onGoToReconciliation', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool navigated = false;

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2], // already counted
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          return {
            'success': true,
            'count_id': countId,
            'count_number': 'SC-2026-00005',
            'status': 'submitted',
            'lines_processed': 1,
          };
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
            onGoToReconciliation: () => navigated = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit for Reconciliation'));
      await tester.pumpAndSettle();

      expect(navigated, isTrue);
      expect(find.text('Stock count SC-2026-00005 submitted for reconciliation (1 lines processed).'), findsOneWidget);
    });

    testWidgets('3D. Non-throwing submit rejection (success=false) suppresses navigation and preserves inputs', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool navigated = false;

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          return {
            'success': false,
            'message': 'Cannot submit: session already completed by another user',
          };
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
            onGoToReconciliation: () => navigated = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit for Reconciliation'));
      await tester.pumpAndSettle();

      expect(navigated, isFalse);
      expect(find.textContaining('Cannot submit: session already completed'), findsOneWidget);
      expect(find.text('14'), findsOneWidget); // input preserved
    });

    testWidgets('3E1. Submit count with success=true but wrong count_id is treated as unverified failure', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool navigated = false;

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          return {
            'success': true,
            'count_id': 'b0000000-0000-0000-0000-888888888888', // mismatched ID!
            'status': 'submitted',
          };
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
            onGoToReconciliation: () => navigated = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit for Reconciliation'));
      await tester.pumpAndSettle();

      expect(navigated, isFalse);
      expect(find.textContaining('Submission rejected: server returned an invalid or unsuccessful response.'), findsOneWidget);
    });

    testWidgets('3E2. Submit count with correct count_id but string success="true" is treated as unverified failure', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool navigated = false;

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          return {
            'success': 'true', // string, not boolean!
            'count_id': sessionCountId, // correct ID!
            'status': 'submitted',
          };
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
            onGoToReconciliation: () => navigated = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit for Reconciliation'));
      await tester.pumpAndSettle();

      expect(navigated, isFalse);
      expect(find.textContaining('Submission rejected: server returned an invalid or unsuccessful response.'), findsOneWidget);
    });

    testWidgets('3F. Context change while uncounted items dialog is open: zero RPCs and no quantity contamination', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeSession],
          '$qaBizId:loc-other:in_progress': [],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem1],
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

      // Tap submit to trigger uncounted dialog
      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit for Reconciliation'));
      await tester.pumpAndSettle();
      expect(find.text('Uncounted Items Remain'), findsOneWidget);

      // Context change: switch location while dialog is open!
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: 'loc-other',
            repository: repo,
            locationRepository: locRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Dismiss dialog
      if (find.widgetWithText(ElevatedButton, 'Review & Count Items').evaluate().isNotEmpty) {
        await tester.tap(find.widgetWithText(ElevatedButton, 'Review & Count Items'));
        await tester.pumpAndSettle();
      }

      // Assert zero mutation RPCs fired and no contamination
      expect(repo.submitCountCalls, equals(0));
    });
  });

  group('Module 08 Stage 5: ActiveStockCountView - Cancellation & Uncertain Recovery', () {
    testWidgets('4A. Valid cancellation confirms terminal status and reloads session', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customCancelStockCount: ({required countId, reason}) async {
          return {
            'success': true,
            'count_id': countId,
            'count_number': 'SC-2026-00005',
            'status': 'cancelled',
          };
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

      final cancelBtn = find.widgetWithText(OutlinedButton, 'Cancel Session');
      expect(cancelBtn, findsOneWidget);
      await tester.tap(cancelBtn);
      await tester.pumpAndSettle();

      final confirmBtn = find.widgetWithText(ElevatedButton, 'Cancel Count Session');
      expect(confirmBtn, findsOneWidget);
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(repo.cancelCountCalls, equals(1));
      expect(find.text('Stock count SC-2026-00005 cancelled.'), findsOneWidget);
    });

    testWidgets('4B. Non-throwing cancellation rejection (success=false) displays error without false success', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customCancelStockCount: ({required countId, reason}) async {
          return {
            'success': false,
            'message': 'Cannot cancel: session is already locked in reconciliation',
          };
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

      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel Session'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel Count Session'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Cannot cancel: session is already locked'), findsOneWidget);
      expect(find.textContaining('cancelled.'), findsNothing);
    });

    testWidgets('4C1. Cancellation response with success=true but wrong count_id is treated as unverified failure', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customCancelStockCount: ({required countId, reason}) async {
          return {
            'success': true,
            'count_id': 'b0000000-0000-0000-0000-777777777777', // wrong ID!
            'status': 'cancelled',
          };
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

      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel Session'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel Count Session'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Cancellation rejected: server returned an invalid or unsuccessful response.'), findsOneWidget);
    });

    testWidgets('4C2. Cancellation response with correct count_id but string success="true" is treated as unverified failure', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customCancelStockCount: ({required countId, reason}) async {
          return {
            'success': 'true', // string, not boolean!
            'count_id': sessionCountId,
            'status': 'cancelled',
          };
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

      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel Session'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel Count Session'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Cancellation rejected: server returned an invalid or unsuccessful response.'), findsOneWidget);
    });

    testWidgets('4D. Discovered unexpected SKU shows unsaved status in subtitle and is preserved upon failed submission', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const unexpectedVariant = ProductVariant(
        id: 'var-unexpected-1',
        productId: 'prod-unexpected',
        sku: 'TS-UNEXPECTED-RED-L',
        color: 'Red',
        size: 'L',
      );

      final productRepo = Stage5MockProductRepo(
        customFindVariantBySkuOrBarcode: (query) async {
          if (query == 'TS-UNEXPECTED-RED-L') return unexpectedVariant;
          return null;
        },
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          return {
            'success': false,
            'message': 'Server rejected unexpected SKU payload',
          };
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
            productRepository: productRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Add unexpected SKU
      await tester.tap(find.text('Scan Unexpected SKU'));
      await tester.pumpAndSettle();

      final dialogFinder = find.byType(AlertDialog);
      final skuInput = find.descendant(of: dialogFinder, matching: find.byType(TextField)).first;
      await tester.enterText(skuInput, 'TS-UNEXPECTED-RED-L');
      await tester.tap(find.descendant(of: dialogFinder, matching: find.widgetWithText(ElevatedButton, 'Lookup')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Red / L'), findsOneWidget);
      await tester.tap(find.descendant(of: dialogFinder, matching: find.widgetWithText(ElevatedButton, 'Add to Count')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Invariant: Unsaved indicator is visible in subtitle
      expect(find.textContaining('(Unsaved - Pending Submission)'), findsOneWidget);

      // Now tap submit (which will be rejected)
      await tester.tap(find.widgetWithText(ElevatedButton, 'Submit for Reconciliation'));
      await tester.pumpAndSettle();

      // Assert error displayed
      expect(find.textContaining('Server rejected unexpected SKU payload'), findsOneWidget);

      // Invariant: The unexpected SKU line is NOT lost and still shows unsaved indicator
      expect(find.text('Red / L'), findsOneWidget);
      expect(find.textContaining('(Unsaved - Pending Submission)'), findsOneWidget);
    });

    testWidgets('4E1. Controlled-future cancellation recovery in ActiveStockCountView dispatches read-only check and handles completed status without false callbacks', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool onGoToReconcileCalled = false;
      int readCalls = 0;
      final verifyCompleter = Completer<StockCount?>();

      final completedSession = StockCount(
        id: sessionCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-00005',
        countType: 'full',
        status: 'completed',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customCancelStockCount: ({required countId, reason}) async {
          throw http.ClientException('Transport connection terminated');
        },
        customGetStockCountById: ({required countId, businessId}) {
          readCalls++;
          expect(countId, equals(sessionCountId));
          if (readCalls == 1) {
            return Future.value(null);
          }
          return verifyCompleter.future;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
            onGoToReconciliation: () => onGoToReconcileCalled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel Session'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel Count Session'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('active_count_unresolved_banner')), findsOneWidget);
      expect(find.text('Cancellation Outcome Unresolved'), findsOneWidget);
      expect(onGoToReconcileCalled, isFalse);

      final checkStatusBtn = find.byKey(const ValueKey('active_count_check_status_retry_btn'));
      expect(checkStatusBtn, findsOneWidget);
      await tester.tap(checkStatusBtn);
      await tester.pump();

      expect(verifyCompleter.isCompleted, isFalse);
      verifyCompleter.complete(completedSession);
      await tester.pumpAndSettle();

      expect(find.textContaining('completed on server'), findsOneWidget);
      expect(onGoToReconcileCalled, isFalse);
      expect(repo.cancelCountCalls, equals(1));
    });

    testWidgets('4E2. Controlled-future cancellation recovery in ActiveStockCountView keeps controls locked until line refresh completes and preserves inputs', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool onGoToReconcileCalled = false;
      int readCalls = 0;
      final linesCompleter = Completer<List<StockCountLine>>();

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customCancelStockCount: ({required countId, reason}) async {
          throw http.ClientException('Transport connection terminated');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          readCalls++;
          if (readCalls == 1) return null;
          return activeSession;
        },
        customGetStockCountLines: ({required countId}) {
          if (readCalls > 1) {
            return linesCompleter.future;
          }
          return Future.value([lineItem2]);
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
            onGoToReconciliation: () => onGoToReconcileCalled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel Session'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel Count Session'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('active_count_unresolved_banner')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('active_count_check_status_retry_btn')));
      await tester.pump();

      expect(linesCompleter.isCompleted, isFalse);

      linesCompleter.complete([lineItem2]);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('active_count_unresolved_banner')), findsNothing);
      expect(find.textContaining('Cancellation was not recorded on server; session remains in progress'), findsOneWidget);
      expect(onGoToReconcileCalled, isFalse);
      expect(repo.cancelCountCalls, equals(1));
    });

    testWidgets('4E3. Cancellation recovery in ActiveStockCountView preserves lock and inputs when line refresh fails', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      int readCalls = 0;

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customCancelStockCount: ({required countId, reason}) async {
          throw http.ClientException('Transport connection terminated');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          readCalls++;
          if (readCalls == 1) return null;
          return activeSession;
        },
        customGetStockCountLines: ({required countId}) async {
          if (readCalls > 1) {
            throw http.ClientException('Failed to fetch lines during recovery');
          }
          return [lineItem2];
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

      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel Session'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel Count Session'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('active_count_check_status_retry_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('active_count_unresolved_banner')), findsOneWidget);
      expect(find.textContaining('authoritative count lines could not be refreshed'), findsOneWidget);
      expect(find.textContaining('Entered quantities have been preserved.'), findsOneWidget);
      expect(repo.cancelCountCalls, equals(1));
    });

    testWidgets('4E4. Cancellation recovery in ActiveStockCountView drops late results if context changes while verification is pending', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool onGoToReconcileCalled = false;
      int readCalls = 0;
      final pendingCompleter = Completer<StockCount?>();

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_progress': [activeSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customCancelStockCount: ({required countId, reason}) async {
          throw http.ClientException('Transport connection terminated');
        },
        customGetStockCountById: ({required countId, businessId}) {
          readCalls++;
          if (readCalls == 1) return Future.value(null);
          return pendingCompleter.future;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            locationRepository: locRepo,
            onGoToReconciliation: () => onGoToReconcileCalled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel Session'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel Count Session'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('active_count_check_status_retry_btn')));
      await tester.pump();

      // Switch context while verification is pending
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: qaBizId,
            locationId: 'loc-stage5-other',
            repository: repo,
            locationRepository: locRepo,
            onGoToReconciliation: () => onGoToReconcileCalled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Complete late
      pendingCompleter.complete(activeSession);
      await tester.pumpAndSettle();

      expect(onGoToReconcileCalled, isFalse);
      expect(repo.cancelCountCalls, equals(1));
    });
  });

  group('Module 08 Stage 5: StockCountReconciliationView - Recount, Finalization & Cancellation Recovery', () {
    testWidgets('5A. Recount payload serializes authoritative reason field and handles partial recount status', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final recountCountSession = StockCount(
        id: sessionCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-00005',
        countType: 'full',
        status: 'in_reconciliation',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_reconciliation': [recountCountSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItemConflicted],
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          return {
            'success': true,
            'count_id': countId,
            'status': 'in_reconciliation', // partial recount!
            'lines_processed': lines.length,
          };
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

      // Tap Submit Recount
      final recountBtn = find.byKey(const ValueKey('stock_count_reconciliation_recount_btn'));
      await tester.tap(recountBtn);
      await tester.pumpAndSettle();

      expect(repo.submitCountCalls, equals(1));
      expect(repo.lastSubmittedLines, isNotNull);
      final submittedLine = repo.lastSubmittedLines!.first;
      // Invariant: field name must be 'reason', NOT 'notes'
      expect(submittedLine['reason'], equals('Balance version drift'));
      expect(submittedLine.containsKey('notes'), isFalse);

      // Invariant: partial recount status accurately reported
      expect(find.textContaining('Partial recount submitted: items still require review'), findsOneWidget);
    });

    testWidgets('5B. Complete recount (status=submitted) confirms all items ready for finalization', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final recountCountSession = StockCount(
        id: sessionCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-00005',
        countType: 'full',
        status: 'in_reconciliation',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_reconciliation': [recountCountSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItemConflicted],
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          return {
            'success': true,
            'count_id': countId,
            'status': 'submitted', // all resolved!
            'lines_processed': 1,
          };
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

      await tester.tap(find.byKey(const ValueKey('stock_count_reconciliation_recount_btn')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Recount submitted successfully for reconciliation (1 lines processed).'), findsOneWidget);
    });

    testWidgets('5C1. Recount response with success=true but wrong count_id is treated as unverified failure', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final recountCountSession = StockCount(
        id: sessionCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-00005',
        countType: 'full',
        status: 'in_reconciliation',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_reconciliation': [recountCountSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItemConflicted],
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          return {
            'success': true,
            'count_id': 'b0000000-0000-0000-0000-666666666666', // mismatched count ID!
            'status': 'submitted',
          };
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

      await tester.tap(find.byKey(const ValueKey('stock_count_reconciliation_recount_btn')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Recount submission rejected: server returned an invalid or unsuccessful response.'), findsOneWidget);
    });

    testWidgets('5C2. Recount response with correct count_id but string success="true" is treated as unverified failure', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final recountCountSession = StockCount(
        id: sessionCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-00005',
        countType: 'full',
        status: 'in_reconciliation',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_reconciliation': [recountCountSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItemConflicted],
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          return {
            'success': 'true', // string, not boolean!
            'count_id': sessionCountId,
            'status': 'submitted',
          };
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

      await tester.tap(find.byKey(const ValueKey('stock_count_reconciliation_recount_btn')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Recount submission rejected: server returned an invalid or unsuccessful response.'), findsOneWidget);
    });

    testWidgets('5D. Finalize rejection (success=false) displays conflict details and suppresses onReconciliationCompleted', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool completedCalled = false;

      final submittedSession = StockCount(
        id: sessionCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-00005',
        countType: 'full',
        status: 'submitted',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:submitted': [submittedSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customCompleteStockCount: ({required countId, reconciledLines, lines}) async {
          return {
            'success': false,
            'status': 'in_reconciliation',
            'message': 'Intervening sale detected during finalization',
            'conflict_count': 1,
          };
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            onReconciliationCompleted: () => completedCalled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final finalizeBtn = find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn'));
      await tester.tap(finalizeBtn);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Finalize & Post'));
      await tester.pumpAndSettle();

      expect(completedCalled, isFalse);
      expect(find.textContaining('Intervening sale detected during finalization (1 item needs review)'), findsOneWidget);
    });

    testWidgets('5E1. Finalize response with success=true but wrong count_id is treated as unverified failure', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool completedCalled = false;

      final submittedSession = StockCount(
        id: sessionCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-00005',
        countType: 'full',
        status: 'submitted',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:submitted': [submittedSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customCompleteStockCount: ({required countId, reconciledLines, lines}) async {
          return {
            'success': true,
            'count_id': 'b0000000-0000-0000-0000-555555555555', // mismatched count_id!
            'status': 'completed',
          };
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            onReconciliationCompleted: () => completedCalled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Finalize & Post'));
      await tester.pumpAndSettle();

      expect(completedCalled, isFalse);
      expect(find.textContaining('Finalization was not recorded; session remains in reconciliation'), findsOneWidget);
    });

    testWidgets('5E2. Finalize response with correct count_id but string success="true" is treated as unverified failure', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool completedCalled = false;

      final submittedSession = StockCount(
        id: sessionCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-00005',
        countType: 'full',
        status: 'submitted',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:submitted': [submittedSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customCompleteStockCount: ({required countId, reconciledLines, lines}) async {
          return {
            'success': 'true', // string, not boolean!
            'count_id': sessionCountId,
            'status': 'completed',
          };
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            onReconciliationCompleted: () => completedCalled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Finalize & Post'));
      await tester.pumpAndSettle();

      expect(completedCalled, isFalse);
      expect(find.textContaining('Finalization was not recorded; session remains in reconciliation'), findsOneWidget);
    });

    testWidgets('5E3. Preserves operator-edited quantities, notes and validation state after invalid finalization response', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool completedCalled = false;

      final submittedSession = StockCount(
        id: sessionCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-00005',
        countType: 'full',
        status: 'submitted',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final lineToEdit = StockCountLine(
        id: 'line-item-edit-1',
        businessId: qaBizId,
        countId: sessionCountId,
        variantId: 'var-item-3',
        sku: 'TS-HOOD-BLK-L',
        productName: 'Heavyweight Hoodie',
        expectedQty: 5,
        countedQty: 4,
        reconciledQty: 4,
        reason: 'Initial variance note',
        status: 'counted',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:submitted': [submittedSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineToEdit],
        },
        customCompleteStockCount: ({required countId, reconciledLines, lines}) async {
          return {
            'success': true,
            'count_id': 'b0000000-0000-0000-0000-999999999999', // invalid / mismatched
            'status': 'completed',
          };
        },
        customGetStockCountById: ({required countId, businessId}) async {
          return null; // stays unresolved
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            onReconciliationCompleted: () => completedCalled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Edit quantity to 42
      final qtyInput = find.byKey(ValueKey('qty_field_${sessionCountId}_var-item-3'));
      expect(qtyInput, findsOneWidget);
      await tester.enterText(qtyInput, '42');
      await tester.pumpAndSettle();

      // Edit reason
      final reasonWidget = find.byKey(const ValueKey('edit_reason_var-item-3'));
      expect(reasonWidget, findsOneWidget);
      await tester.tap(reasonWidget);
      await tester.pumpAndSettle();

      final reasonDialogInput = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
      await tester.enterText(reasonDialogInput, 'Damaged in transit');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save Reason'));
      await tester.pumpAndSettle();

      expect(find.text('Reason: Damaged in transit'), findsOneWidget);

      // Finalize
      final finalizeBtn = find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn'));
      await tester.tap(finalizeBtn);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Finalize & Post'));
      await tester.pumpAndSettle();

      expect(completedCalled, isFalse);
      expect(repo.completeCountCalls, equals(1));
      expect(find.byKey(const ValueKey('reconciliation_unresolved_banner')), findsOneWidget);
      expect(find.text('Finalization Outcome Unresolved'), findsOneWidget);

      // Verify exact quantity and reason remained intact!
      expect(find.text('42'), findsOneWidget);
      expect(find.text('Reason: Damaged in transit'), findsOneWidget);
    });

    testWidgets('5F1. Controlled-future cancellation recovery in StockCountReconciliationView dispatches read-only check and handles completed status without false completion callbacks', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool completedCalled = false;
      int readCalls = 0;
      final verifyCompleter = Completer<StockCount?>();

      final submittedSession = StockCount(
        id: sessionCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-00005',
        countType: 'full',
        status: 'submitted',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final completedSession = StockCount(
        id: sessionCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-00005',
        countType: 'full',
        status: 'completed',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:submitted': [submittedSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customCancelStockCount: ({required countId, reason}) async {
          throw http.ClientException('Transport connection terminated');
        },
        customGetStockCountById: ({required countId, businessId}) {
          readCalls++;
          expect(countId, equals(sessionCountId));
          if (readCalls == 1) return Future.value(null);
          return verifyCompleter.future;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            onReconciliationCompleted: () => completedCalled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cancelBtn = find.byKey(const ValueKey('stock_count_reconciliation_cancel_btn'));
      await tester.tap(cancelBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel Count Session'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('reconciliation_unresolved_banner')), findsOneWidget);
      expect(find.text('Cancellation Outcome Unresolved'), findsOneWidget);
      expect(completedCalled, isFalse);

      final checkStatusBtn = find.byKey(const ValueKey('reconciliation_check_status_retry_btn'));
      expect(checkStatusBtn, findsOneWidget);
      await tester.tap(checkStatusBtn);
      await tester.pump();

      expect(verifyCompleter.isCompleted, isFalse);
      verifyCompleter.complete(completedSession);
      await tester.pumpAndSettle();

      expect(find.textContaining('already completed on server'), findsOneWidget);
      expect(completedCalled, isFalse);
      expect(repo.cancelCountCalls, equals(1));
    });

    testWidgets('5F2. Controlled-future cancellation recovery in StockCountReconciliationView keeps controls locked until line refresh completes and preserves inputs', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool completedCalled = false;
      int readCalls = 0;
      final linesCompleter = Completer<List<StockCountLine>>();

      final submittedSession = StockCount(
        id: sessionCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-00005',
        countType: 'full',
        status: 'submitted',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:submitted': [submittedSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customCancelStockCount: ({required countId, reason}) async {
          throw http.ClientException('Transport connection terminated');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          readCalls++;
          if (readCalls == 1) return null;
          return submittedSession;
        },
        customGetStockCountLines: ({required countId}) {
          if (readCalls > 1) {
            return linesCompleter.future;
          }
          return Future.value([lineItem2]);
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            onReconciliationCompleted: () => completedCalled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cancelBtn = find.byKey(const ValueKey('stock_count_reconciliation_cancel_btn'));
      await tester.tap(cancelBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel Count Session'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('reconciliation_unresolved_banner')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('reconciliation_check_status_retry_btn')));
      await tester.pump();

      expect(linesCompleter.isCompleted, isFalse);

      linesCompleter.complete([lineItem2]);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('reconciliation_unresolved_banner')), findsNothing);
      expect(find.textContaining('Cancellation was not recorded; session remains in reconciliation'), findsOneWidget);
      expect(completedCalled, isFalse);
      expect(repo.cancelCountCalls, equals(1));
    });

    testWidgets('5F3. Cancellation recovery in StockCountReconciliationView preserves lock and inputs when line refresh fails', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool completedCalled = false;
      int readCalls = 0;

      final submittedSession = StockCount(
        id: sessionCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-00005',
        countType: 'full',
        status: 'submitted',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:submitted': [submittedSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customCancelStockCount: ({required countId, reason}) async {
          throw http.ClientException('Transport connection terminated');
        },
        customGetStockCountById: ({required countId, businessId}) async {
          readCalls++;
          if (readCalls == 1) return null;
          return submittedSession;
        },
        customGetStockCountLines: ({required countId}) async {
          if (readCalls > 1) {
            throw http.ClientException('Line refresh error');
          }
          return [lineItem2];
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            onReconciliationCompleted: () => completedCalled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cancelBtn = find.byKey(const ValueKey('stock_count_reconciliation_cancel_btn'));
      await tester.tap(cancelBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel Count Session'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('reconciliation_check_status_retry_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('reconciliation_unresolved_banner')), findsOneWidget);
      expect(find.textContaining('authoritative lines could not be refreshed'), findsOneWidget);
      expect(find.textContaining('Entered recount overrides are preserved.'), findsOneWidget);
      expect(completedCalled, isFalse);
      expect(repo.cancelCountCalls, equals(1));
    });

    testWidgets('5F4. Cancellation recovery in StockCountReconciliationView drops late results if context changes while verification is pending', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool completedCalled = false;
      int readCalls = 0;
      final pendingCompleter = Completer<StockCount?>();

      final submittedSession = StockCount(
        id: sessionCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-00005',
        countType: 'full',
        status: 'submitted',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final cancelledSession = StockCount(
        id: sessionCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-00005',
        countType: 'full',
        status: 'cancelled',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:submitted': [submittedSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem2],
        },
        customCancelStockCount: ({required countId, reason}) async {
          throw http.ClientException('Transport connection terminated');
        },
        customGetStockCountById: ({required countId, businessId}) {
          readCalls++;
          if (readCalls == 1) return Future.value(null);
          return pendingCompleter.future;
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            repository: repo,
            onReconciliationCompleted: () => completedCalled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cancelBtn = find.byKey(const ValueKey('stock_count_reconciliation_cancel_btn'));
      await tester.tap(cancelBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel Count Session'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('reconciliation_check_status_retry_btn')));
      await tester.pump();

      // Switch context while verification is pending
      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: 'loc-stage5-other',
            repository: repo,
            onReconciliationCompleted: () => completedCalled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      pendingCompleter.complete(cancelledSession);
      await tester.pumpAndSettle();

      expect(completedCalled, isFalse);
      expect(repo.cancelCountCalls, equals(1));
    });

    testWidgets('5G1. Open reason dialog for count A, switch to count B containing the same variant, then save: B reason remains unchanged', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final countIdA = 'b0000000-0000-0000-0000-aaaaaaaaaaaa';
      final countIdB = 'b0000000-0000-0000-0000-bbbbbbbbbbbb';

      final countSessionA = StockCount(
        id: countIdA,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-0000A',
        countType: 'full',
        status: 'in_reconciliation',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final countSessionB = StockCount(
        id: countIdB,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-0000B',
        countType: 'full',
        status: 'in_reconciliation',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final lineA = StockCountLine(
        id: 'line-item-a',
        businessId: qaBizId,
        countId: countIdA,
        variantId: 'var-shared-1',
        sku: 'TS-SHARED-01',
        productName: 'Shared Variant Product',
        expectedQty: 10,
        countedQty: 8,
        reason: 'Original Reason Count A',
        status: 'requires_recount',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final lineB = StockCountLine(
        id: 'line-item-b',
        businessId: qaBizId,
        countId: countIdB,
        variantId: 'var-shared-1',
        sku: 'TS-SHARED-01',
        productName: 'Shared Variant Product',
        expectedQty: 15,
        countedQty: 12,
        reason: 'Original Reason Count B',
        status: 'requires_recount',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_reconciliation': [countSessionA, countSessionB],
        },
        initialLinesByCount: {
          countIdA: [lineA],
          countIdB: [lineB],
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            countId: countIdA,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reason: Original Reason Count A'), findsOneWidget);

      // Open edit reason dialog for Count A
      await tester.tap(find.byKey(const ValueKey('edit_reason_var-shared-1')));
      await tester.pumpAndSettle();

      expect(find.text('Edit Reconciliation Reason'), findsOneWidget);

      final textField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(textField, findsOneWidget);
      await tester.enterText(textField, 'Stale Note Meant For Count A');
      await tester.pump();

      // Switch to Count B while dialog is still open
      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: qaLocId,
            countId: countIdB,
            repository: repo,
          ),
        ),
      );
      await tester.pump();

      // Tap Save Reason in the open dialog
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save Reason'));
      await tester.pumpAndSettle();

      // Assert: B's reason must remain unchanged, and stale reason from A must NOT contaminate B
      expect(find.text('Reason: Original Reason Count B'), findsOneWidget);
      expect(find.text('Reason: Stale Note Meant For Count A'), findsNothing);
    });

    testWidgets('5G2. Change business or location while reason dialog is open: saving must not contaminate the new context', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final countIdLoc1 = 'b0000000-0000-0000-0000-111111111111';
      final countIdLoc2 = 'b0000000-0000-0000-0000-222222222222';

      final countLoc1 = StockCount(
        id: countIdLoc1,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Location 1',
        countNumber: 'SC-2026-LOC1',
        countType: 'full',
        status: 'in_reconciliation',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final countLoc2 = StockCount(
        id: countIdLoc2,
        businessId: qaBizId,
        locationId: 'loc-other-qa',
        locationName: 'Location 2',
        countNumber: 'SC-2026-LOC2',
        countType: 'full',
        status: 'in_reconciliation',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final lineLoc1 = StockCountLine(
        id: 'line-loc-1',
        businessId: qaBizId,
        countId: countIdLoc1,
        variantId: 'var-contam-1',
        sku: 'TS-CONTAM-01',
        productName: 'Contamination Check Shirt',
        expectedQty: 5,
        countedQty: 4,
        reason: 'Loc 1 initial note',
        status: 'requires_recount',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final lineLoc2 = StockCountLine(
        id: 'line-loc-2',
        businessId: qaBizId,
        countId: countIdLoc2,
        variantId: 'var-contam-1',
        sku: 'TS-CONTAM-01',
        productName: 'Contamination Check Shirt',
        expectedQty: 5,
        countedQty: 3,
        reason: 'Loc 2 clean note',
        status: 'requires_recount',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_reconciliation': [countLoc1],
          '$qaBizId:loc-other-qa:in_reconciliation': [countLoc2],
        },
        initialLinesByCount: {
          countIdLoc1: [lineLoc1],
          countIdLoc2: [lineLoc2],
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

      expect(find.text('Reason: Loc 1 initial note'), findsOneWidget);

      // Open reason dialog for Loc 1
      await tester.tap(find.byKey(const ValueKey('edit_reason_var-contam-1')));
      await tester.pumpAndSettle();

      final textField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(textField, findsOneWidget);
      await tester.enterText(textField, 'Contaminating reason from Loc 1');
      await tester.pump();

      // Change location context while dialog is open!
      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: qaBizId,
            locationId: 'loc-other-qa',
            repository: repo,
          ),
        ),
      );
      await tester.pump();

      // Tap Save Reason
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save Reason'));
      await tester.pumpAndSettle();

      // Loc 2 clean note must remain intact; no contamination
      expect(find.text('Reason: Loc 2 clean note'), findsOneWidget);
      expect(find.text('Reason: Contaminating reason from Loc 1'), findsNothing);
    });

    testWidgets('5G3. An unchanged-context edit saves and serializes the entered reason correctly upon submit', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final recountCountSession = StockCount(
        id: sessionCountId,
        businessId: qaBizId,
        locationId: qaLocId,
        locationName: 'Stage 5 Testing Location',
        countNumber: 'SC-2026-00005',
        countType: 'full',
        status: 'in_reconciliation',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final lineItem = StockCountLine(
        id: 'line-item-edit-reason',
        businessId: qaBizId,
        countId: sessionCountId,
        variantId: 'var-item-reason-1',
        sku: 'TS-REASON-01',
        productName: 'Reason Edit Product',
        expectedQty: 10,
        countedQty: 8,
        reason: 'Initial variance note',
        status: 'requires_recount',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage5MockStockCountRepository(
        initialCountsByScope: {
          '$qaBizId:$qaLocId:in_reconciliation': [recountCountSession],
        },
        initialLinesByCount: {
          sessionCountId: [lineItem],
        },
        customSubmitStockCount: ({required countId, required lines}) async {
          return {
            'success': true,
            'count_id': countId,
            'status': 'submitted',
            'lines_processed': lines.length,
          };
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

      expect(find.text('Reason: Initial variance note'), findsOneWidget);

      // Open reason dialog
      await tester.tap(find.byKey(const ValueKey('edit_reason_var-item-reason-1')));
      await tester.pumpAndSettle();

      // Enter updated reason in same unchanged context
      final textField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(textField, findsOneWidget);
      await tester.enterText(textField, 'Verified shrinkage: shelf audit complete');
      await tester.pump();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save Reason'));
      await tester.pumpAndSettle();

      // Verify UI immediately shows updated reason
      expect(find.text('Reason: Verified shrinkage: shelf audit complete'), findsOneWidget);

      // Submit recount and verify serialized reason in payload
      await tester.tap(find.byKey(const ValueKey('stock_count_reconciliation_recount_btn')));
      await tester.pumpAndSettle();

      expect(repo.submitCountCalls, equals(1));
      expect(repo.lastSubmittedLines, isNotNull);
      final submittedLine = repo.lastSubmittedLines!.firstWhere((l) => l['variant_id'] == 'var-item-reason-1');
      expect(submittedLine['reason'], equals('Verified shrinkage: shelf audit complete'));
    });
  });
}
