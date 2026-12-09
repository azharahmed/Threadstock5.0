import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/stock_count_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_count.dart';
import 'package:threadstock/features/inventory/domain/models/stock_count_line.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/presentation/pages/inventory_page.dart';
import 'package:threadstock/features/inventory/presentation/widgets/active_stock_count_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart';

const String testBiz1 = '00000000-0000-0000-0000-000000000001';
const String testBiz2 = '00000000-0000-0000-0000-000000000002';
const String testLoc1 = '11111111-1111-1111-1111-111111111111';
const String testLoc2 = '22222222-2222-2222-2222-222222222222';
const String testCountId1 = '7b4f3b79-5777-40c2-9e99-4d6919dbb3b1';
const String testCountId2 = '8c5f4b80-6888-51d3-0f00-5e7020ecc4c2';
const String testVariantA = 'a3b2c1d0-1111-2222-3333-444455556666';
const String testVariantB = 'b4c3d2e1-2222-3333-4444-555566667777';

class MockLocationRepo extends LocationRepository {
  MockLocationRepo({this.mockLocations = const []});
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

class MockProductRepo extends ProductRepository {
  MockProductRepo();
}

class Stage3MockStockCountRepository extends StockCountRepository {
  Stage3MockStockCountRepository({
    this.countsByScope = const {},
    this.linesByCount = const {},
    this.shouldThrowOnCounts = false,
    this.countsDelay,
    this.linesDelay,
    this.submitDelay,
    this.customGetStockCounts,
    this.customGetStockCountLines,
    this.customStartStockCount,
    this.customSubmitStockCount,
    this.customCancelStockCount,
    this.customCompleteStockCount,
  });

  Map<String, List<StockCount>> countsByScope;
  Map<String, List<StockCountLine>> linesByCount;
  bool shouldThrowOnCounts;
  Duration? countsDelay;
  Duration? linesDelay;
  Duration? submitDelay;

  Future<List<StockCount>> Function({
    String? businessId,
    String? status,
    String? locationId,
    int limit,
  })? customGetStockCounts;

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
    String? reason,
  })? customCancelStockCount;

  Future<Map<String, dynamic>> Function({
    required String countId,
    List<Map<String, dynamic>>? reconciledLines,
    List<Map<String, dynamic>>? lines,
  })? customCompleteStockCount;

  int getStockCountsCalls = 0;
  int getStockCountLinesCalls = 0;
  int startCountCalls = 0;
  int submitCountCalls = 0;
  int cancelCountCalls = 0;
  int completeCountCalls = 0;

  String? lastStartedBusinessId;
  String? lastStartedLocationId;
  String? lastStartedCountType;

  String? lastSubmittedCountId;
  List<Map<String, dynamic>>? lastSubmittedLines;

  String? lastCancelledCountId;
  String? lastCancelledReason;

  String? lastCompletedCountId;
  List<Map<String, dynamic>>? lastCompletedReconciledLines;

  String? lastQueriedBusinessId;
  String? lastQueriedLocationId;
  String? lastQueriedStatus;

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

    if (countsDelay != null) {
      await Future.delayed(countsDelay!);
    }
    if (customGetStockCounts != null) {
      return customGetStockCounts!(
        businessId: businessId,
        status: status,
        locationId: locationId,
        limit: limit,
      );
    }
    if (shouldThrowOnCounts) {
      throw Exception('Network connection timed out');
    }

    final key = _scopeKey(businessId, locationId, status);
    if (countsByScope.containsKey(key)) {
      return countsByScope[key]!;
    }
    final fallbackKey = '${businessId ?? 'any'}:${locationId ?? 'all'}:any';
    if (countsByScope.containsKey(fallbackKey)) {
      return countsByScope[fallbackKey]!;
    }
    final anyKey = 'any:${locationId ?? 'all'}:${status ?? 'any'}';
    if (countsByScope.containsKey(anyKey)) {
      return countsByScope[anyKey]!;
    }

    return [];
  }

  @override
  Future<List<StockCountLine>> getStockCountLines({
    required String countId,
  }) async {
    getStockCountLinesCalls++;
    if (linesDelay != null) {
      await Future.delayed(linesDelay!);
    }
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
    lastStartedBusinessId = businessId;
    lastStartedLocationId = locationId;
    lastStartedCountType = countType;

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
      'count_id': 'sc-new-generated-id',
      'count_number': 'SC-2026-99999',
      'status': 'in_progress',
    };
  }

  @override
  Future<Map<String, dynamic>> submitStockCount({
    required String countId,
    required List<Map<String, dynamic>> lines,
  }) async {
    submitCountCalls++;
    lastSubmittedCountId = countId;
    lastSubmittedLines = lines;
    if (submitDelay != null) {
      await Future.delayed(submitDelay!);
    }
    if (customSubmitStockCount != null) {
      return customSubmitStockCount!(countId: countId, lines: lines);
    }

    return {
      'success': true,
      'count_id': countId,
      'status': 'submitted',
      'lines_submitted': lines.length,
    };
  }

  @override
  Future<Map<String, dynamic>> cancelStockCount({
    required String countId,
    String? reason,
  }) async {
    cancelCountCalls++;
    lastCancelledCountId = countId;
    lastCancelledReason = reason;

    if (customCancelStockCount != null) {
      return customCancelStockCount!(countId: countId, reason: reason);
    }

    return {
      'success': true,
      'count_id': countId,
      'status': 'cancelled',
    };
  }

  @override
  Future<Map<String, dynamic>> completeStockCount({
    required String countId,
    List<Map<String, dynamic>>? reconciledLines,
    @Deprecated('Use reconciledLines') List<Map<String, dynamic>>? lines,
  }) async {
    completeCountCalls++;
    lastCompletedCountId = countId;
    lastCompletedReconciledLines = reconciledLines ?? lines;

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
      'count_number': 'SC-2026-00001',
      'status': 'completed',
      'lines_reconciled': reconciledLines?.length ?? 0,
      'ledger_adjustments_posted': 0,
      'completed_at': DateTime.now().toIso8601String(),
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
  TestWidgetsFlutterBinding.ensureInitialized();

  final sampleLocation1 = const StockLocation(
    id: testLoc1,
    businessId: testBiz1,
    name: 'Downtown Flagship',
    locationType: 'store',
  );

  final sampleLocation2 = const StockLocation(
    id: testLoc2,
    businessId: testBiz1,
    name: 'Central Warehouse',
    locationType: 'warehouse',
  );

  final activeCountLoc1 = StockCount(
    id: testCountId1,
    businessId: testBiz1,
    locationId: testLoc1,
    locationName: 'Downtown Flagship',
    countNumber: 'SC-2026-00001',
    countType: 'full',
    status: 'in_progress',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final activeCountLoc2 = StockCount(
    id: testCountId2,
    businessId: testBiz1,
    locationId: testLoc2,
    locationName: 'Central Warehouse',
    countNumber: 'SC-2026-00002',
    countType: 'full',
    status: 'in_progress',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final countLineA = StockCountLine(
    id: 'line-1',
    businessId: testBiz1,
    countId: testCountId1,
    variantId: testVariantA,
    sku: 'TS-OXFORD-BLU-M',
    productName: 'Oxford Button-Down Shirt',
    expectedQty: 20,
    countedQty: 18,
    status: 'counted',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final countLineConflicted = StockCountLine(
    id: 'line-2',
    businessId: testBiz1,
    countId: testCountId1,
    variantId: testVariantB,
    sku: 'TS-CHINO-KHK-32',
    productName: 'Slim Chino Trousers',
    expectedQty: 10,
    countedQty: 7,
    status: 'requires_recount',
    reason: 'Stock balance version conflict: intervening sale detected',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final pendingCount = StockCount(
    id: testCountId1,
    businessId: testBiz1,
    locationId: testLoc1,
    locationName: 'Downtown Flagship',
    countNumber: 'SC-2026-00001',
    countType: 'full',
    status: 'submitted',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final inReconciliationCount = StockCount(
    id: testCountId1,
    businessId: testBiz1,
    locationId: testLoc1,
    locationName: 'Downtown Flagship',
    countNumber: 'SC-2026-00001',
    countType: 'full',
    status: 'in_reconciliation',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final completedCount = StockCount(
    id: testCountId1,
    businessId: testBiz1,
    locationId: testLoc1,
    locationName: 'Downtown Flagship',
    countNumber: 'SC-2026-00001',
    countType: 'full',
    status: 'completed',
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

  group('Module 08 Stage 3: ActiveStockCountView States & Scoping', () {
    testWidgets('1. Loading spinner and genuine empty state with Start button', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage3MockStockCountRepository(
        countsByScope: {},
        countsDelay: const Duration(milliseconds: 100),
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
            locationRepository: MockLocationRepo(mockLocations: [sampleLocation1]),
          ),
        ),
      );

      // Verify loading state
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pumpAndSettle();

      // Verify genuine empty state
      expect(find.text('No Active Physical Count'), findsOneWidget);
      expect(find.text('Start Stock Count'), findsOneWidget);
    });

    testWidgets('2. Supported count type is full physical count only (no cycle count)', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage3MockStockCountRepository(
        countsByScope: {},
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
            locationRepository: MockLocationRepo(mockLocations: [sampleLocation1]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap "Start Stock Count"
      await tester.tap(find.widgetWithText(ElevatedButton, 'Start Stock Count'));
      await tester.pumpAndSettle();

      // Modal is open
      expect(find.text('Start Physical Stock Count'), findsOneWidget);
      expect(find.text('Full Physical Count (All SKUs)'), findsOneWidget);
      // Ensure cycle count is not present
      expect(find.text('Cycle Count'), findsNothing);

      // Tap "Start Count"
      await tester.tap(find.widgetWithText(ElevatedButton, 'Start Count'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(repo.startCountCalls, equals(1));
      expect(repo.lastStartedCountType, equals('full'));
      expect(repo.lastStartedLocationId, equals(testLoc1));
    });

    testWidgets('3. Business/Location scope switch immediately clears old data and drops stale responses', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage3MockStockCountRepository(
        countsByScope: {
          '$testBiz1:$testLoc1:in_progress': [activeCountLoc1],
          '$testBiz1:$testLoc2:in_progress': [activeCountLoc2],
        },
        linesByCount: {
          testCountId1: [countLineA],
          testCountId2: [countLineConflicted],
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
            locationRepository: MockLocationRepo(mockLocations: [sampleLocation1, sampleLocation2]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Oxford Button-Down Shirt'), findsOneWidget);

      // Switch location to testLoc2
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz1,
            locationId: testLoc2,
            repository: repo,
            locationRepository: MockLocationRepo(mockLocations: [sampleLocation1, sampleLocation2]),
          ),
        ),
      );

      // Initial pump: previous data is immediately cleared
      await tester.pump();
      expect(find.text('Oxford Button-Down Shirt'), findsNothing);

      await tester.pumpAndSettle();
      expect(find.text('Slim Chino Trousers'), findsOneWidget);
    });

    testWidgets('4. Permission denial: lacking inventory.adjust disables mutation buttons', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Remove inventory.adjust
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        permissions: {'inventory.view'},
      );

      final repo = Stage3MockStockCountRepository(
        countsByScope: {
          '$testBiz1:$testLoc1:in_progress': [activeCountLoc1],
        },
        linesByCount: {
          testCountId1: [countLineA],
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
            locationRepository: MockLocationRepo(mockLocations: [sampleLocation1]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Submit and Cancel buttons must be disabled
      final submitFinder = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
      expect(submitFinder, findsOneWidget);
      final submitButton = tester.widget<ElevatedButton>(submitFinder);
      expect(submitButton.onPressed, isNull);

      final cancelFinder = find.widgetWithText(OutlinedButton, 'Cancel Session');
      expect(cancelFinder, findsOneWidget);
      final cancelButton = tester.widget<OutlinedButton>(cancelFinder);
      expect(cancelButton.onPressed, isNull);
    });

    testWidgets('5. Duplicate click prevention during in-flight submit', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage3MockStockCountRepository(
        countsByScope: {
          '$testBiz1:$testLoc1:in_progress': [activeCountLoc1],
        },
        linesByCount: {
          testCountId1: [countLineA],
        },
        submitDelay: const Duration(milliseconds: 300),
      );

      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
            locationRepository: MockLocationRepo(mockLocations: [sampleLocation1]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final submitFinder = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
      await tester.tap(submitFinder);
      await tester.pump(); // Submit is now in flight

      // Verify submit button is disabled in-flight
      final inFlightButton = tester.widget<ElevatedButton>(submitFinder);
      expect(inFlightButton.onPressed, isNull);

      // Attempt second tap while in flight
      await tester.tap(submitFinder, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(repo.submitCountCalls, equals(1));
    });
  });

  group('Module 08 Stage 3: StockCountReconciliationView States & Workflows', () {
    testWidgets('6. Loading, genuine empty state, and error/retry flow', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage3MockStockCountRepository(
        shouldThrowOnCounts: true,
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Error state displayed with retry button
      expect(find.text('Failed to load count data'), findsOneWidget);
      final retryFinder = find.byKey(const ValueKey('stock_count_reconciliation_retry_btn'));
      expect(retryFinder, findsOneWidget);

      // Fix error and retry
      repo.shouldThrowOnCounts = false;
      await tester.tap(retryFinder);
      await tester.pumpAndSettle();

      // Should now display empty state
      expect(find.text('No Count Pending Reconciliation'), findsOneWidget);
    });

    testWidgets('7. Reconciliation conflict alert banner, requires_recount badge, and server reason', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage3MockStockCountRepository(
        countsByScope: {
          '$testBiz1:$testLoc1:submitted': [],
          '$testBiz1:$testLoc1:in_reconciliation': [inReconciliationCount],
        },
        linesByCount: {
          testCountId1: [countLineA, countLineConflicted],
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify conflict banner
      expect(
        find.textContaining('Reconciliation Conflict Detected'),
        findsOneWidget,
      );

      // Verify 'Requires Recount' badge on conflicted item
      expect(find.text('Requires Recount'), findsOneWidget);

      // Verify server reason rendered truthfully
      expect(
        find.text('Reason: Stock balance version conflict: intervening sale detected'),
        findsOneWidget,
      );

      // Finalize button must be disabled when recount lines exist
      final finalizeFinder = find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn'));
      expect(finalizeFinder, findsOneWidget);
      final finalizeButton = tester.widget<ElevatedButton>(finalizeFinder);
      expect(finalizeButton.onPressed, isNull);

      // Submit Recount button must be available
      final recountFinder = find.byKey(const ValueKey('stock_count_reconciliation_recount_btn'));
      expect(recountFinder, findsOneWidget);
      final recountButton = tester.widget<ElevatedButton>(recountFinder);
      expect(recountButton.onPressed, isNotNull);
    });

    testWidgets('8. Submit Recount workflow submits counted lines via accepted contract', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage3MockStockCountRepository(
        countsByScope: {
          '$testBiz1:$testLoc1:submitted': [],
          '$testBiz1:$testLoc1:in_reconciliation': [inReconciliationCount],
        },
        linesByCount: {
          testCountId1: [countLineA, countLineConflicted],
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final recountFinder = find.byKey(const ValueKey('stock_count_reconciliation_recount_btn'));
      await tester.tap(recountFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(repo.submitCountCalls, equals(1));
      expect(repo.lastSubmittedCountId, equals(testCountId1));
      expect(repo.lastSubmittedLines, isNotNull);
      expect(
        find.text('Recount submitted successfully for reconciliation.'),
        findsOneWidget,
      );
    });

    testWidgets('9. Confirmed cancellation from reconciliation calls cancelStockCount', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage3MockStockCountRepository(
        countsByScope: {
          '$testBiz1:$testLoc1:submitted': [pendingCount],
        },
        linesByCount: {
          testCountId1: [countLineA],
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cancelFinder = find.byKey(const ValueKey('stock_count_reconciliation_cancel_btn'));
      expect(cancelFinder, findsOneWidget);
      await tester.tap(cancelFinder);
      await tester.pumpAndSettle();

      // Dialog confirmation
      expect(find.text('Cancel Stock Count'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Cancel Count Session'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(repo.cancelCountCalls, equals(1));
      expect(repo.lastCancelledCountId, equals(testCountId1));
    });

    testWidgets('10. Terminal state (completed) displays locked banner, disables mutation buttons and inputs', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage3MockStockCountRepository(
        countsByScope: {
          '$testBiz1:$testLoc1:submitted': [completedCount],
        },
        linesByCount: {
          testCountId1: [countLineA],
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Terminal banner
      expect(
        find.textContaining('This stock count is completed and is locked from further mutations.'),
        findsOneWidget,
      );

      // Mutation buttons must not be visible on completed record
      expect(find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn')), findsNothing);
      expect(find.byKey(const ValueKey('stock_count_reconciliation_cancel_btn')), findsNothing);
      expect(find.byKey(const ValueKey('stock_count_reconciliation_recount_btn')), findsNothing);

      // TextFormField must be disabled
      final fieldFinder = find.byKey(ValueKey('qty_field_${testCountId1}_$testVariantA'));
      expect(fieldFinder, findsOneWidget);
      final field = tester.widget<TextFormField>(fieldFinder);
      expect(field.enabled, isFalse);
    });

    testWidgets('11. Scope change immediately clears old count lines in reconciliation view', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage3MockStockCountRepository(
        countsByScope: {
          '$testBiz1:$testLoc1:submitted': [pendingCount],
          '$testBiz1:$testLoc2:submitted': [],
        },
        linesByCount: {
          testCountId1: [countLineA],
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Oxford Button-Down Shirt'), findsOneWidget);

      // Switch to testLoc2
      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: testBiz1,
            locationId: testLoc2,
            repository: repo,
          ),
        ),
      );

      // On initial pump: lines must immediately be cleared
      await tester.pump();
      expect(find.text('Oxford Button-Down Shirt'), findsNothing);

      await tester.pumpAndSettle();
      expect(find.text('No Count Pending Reconciliation'), findsOneWidget);
    });
  });

  group('Module 08 Stage 3: Responsive Layout Verification', () {
    testWidgets('12. ActiveStockCountView renders cleanly without overflow on desktop and compact viewports', (tester) async {
      final repo = Stage3MockStockCountRepository(
        countsByScope: {
          '$testBiz1:$testLoc1:in_progress': [
            StockCount(
              id: testCountId1,
              businessId: testBiz1,
              locationId: testLoc1,
              countNumber: 'SC-2026-00001',
              countType: 'full',
              status: 'in_progress',
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
            )
          ],
        },
        linesByCount: {
          testCountId1: [countLineA],
        },
      );

      // Desktop: 1360x800
      tester.view.physicalSize = const Size(1360, 800);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
            locationRepository: MockLocationRepo(mockLocations: [sampleLocation1]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Compact viewport: 800x600
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
            locationRepository: MockLocationRepo(mockLocations: [sampleLocation1]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      tester.view.resetPhysicalSize();
    });

    testWidgets('13. StockCountReconciliationView renders cleanly without overflow on desktop and compact viewports', (tester) async {
      final repo = Stage3MockStockCountRepository(
        countsByScope: {
          '$testBiz1:$testLoc1:submitted': [
            StockCount(
              id: testCountId1,
              businessId: testBiz1,
              locationId: testLoc1,
              countNumber: 'SC-2026-00001',
              countType: 'full',
              status: 'submitted',
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
            )
          ],
        },
        linesByCount: {
          testCountId1: [countLineA],
        },
      );

      // Desktop: 1360x800
      tester.view.physicalSize = const Size(1360, 800);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Compact viewport: 800x600
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      tester.view.resetPhysicalSize();
    });
  });

  group('Module 08 Stage 3: Controlled Pending Futures & Edge Case Integrity', () {
    testWidgets('14. Business and location switches while old loads are pending drop stale data', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final oldLoadCompleter = Completer<List<StockCount>>();

      final countBiz1Loc1 = StockCount(
        id: testCountId1,
        businessId: testBiz1,
        locationId: testLoc1,
        countNumber: 'SC-BIZ1-LOC1',
        countType: 'full',
        status: 'in_progress',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final countBiz2Loc2 = StockCount(
        id: testCountId2,
        businessId: testBiz2,
        locationId: testLoc2,
        countNumber: 'SC-BIZ2-LOC2',
        countType: 'full',
        status: 'in_progress',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage3MockStockCountRepository(
        customGetStockCounts: ({businessId, status, locationId, limit = 50}) {
          if (businessId == testBiz1 && locationId == testLoc1) {
            return oldLoadCompleter.future;
          }
          if (businessId == testBiz2 && locationId == testLoc2) {
            return Future.value([countBiz2Loc2]);
          }
          return Future.value([]);
        },
      );

      // Mount with Biz1/Loc1 -> load is pending
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
            locationRepository: MockLocationRepo(mockLocations: [sampleLocation1]),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Context switches to Biz2/Loc2 while old load is pending
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz2,
            locationId: testLoc2,
            repository: repo,
            locationRepository: MockLocationRepo(mockLocations: [sampleLocation2]),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // Biz2/Loc2 completed
      expect(find.textContaining('SC-BIZ2-LOC2'), findsOneWidget);

      // Now old load for Biz1/Loc1 completes late
      oldLoadCompleter.complete([countBiz1Loc1]);
      await tester.pumpAndSettle();

      // Ensure Biz2/Loc2 remains displayed and Biz1 count was never rendered
      expect(find.textContaining('SC-BIZ2-LOC2'), findsOneWidget);
      expect(find.textContaining('SC-BIZ1-LOC1'), findsNothing);
    });

    testWidgets('15. Old success and old error arriving after new context loads do not corrupt state or show errors', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final oldErrorCompleter = Completer<List<StockCount>>();

      final countBiz2 = StockCount(
        id: testCountId2,
        businessId: testBiz2,
        locationId: testLoc2,
        countNumber: 'SC-CONTEXT-TWO',
        countType: 'full',
        status: 'in_progress',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage3MockStockCountRepository(
        customGetStockCounts: ({businessId, status, locationId, limit = 50}) {
          if (businessId == testBiz1) {
            return oldErrorCompleter.future;
          }
          return Future.value([countBiz2]);
        },
      );

      // Context 1 initiates load
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
            locationRepository: MockLocationRepo(mockLocations: [sampleLocation1]),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Switch to Context 2
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz2,
            locationId: testLoc2,
            repository: repo,
            locationRepository: MockLocationRepo(mockLocations: [sampleLocation2]),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.textContaining('SC-CONTEXT-TWO'), findsOneWidget);

      // Old load completes with an error late
      oldErrorCompleter.completeError(Exception('Old context timeout error'));
      await tester.pumpAndSettle();

      // No unhandled exception and no error banner in new context
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Failed to load'), findsNothing);
      expect(find.textContaining('SC-CONTEXT-TWO'), findsOneWidget);
    });

    testWidgets('16. Context switch while confirmation dialog is open aborts mutation and dispatches zero RPCs', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = Stage3MockStockCountRepository(
        countsByScope: {
          '$testBiz1:$testLoc1:in_progress': [activeCountLoc1],
          '$testBiz2:$testLoc2:in_progress': [activeCountLoc2],
        },
        linesByCount: {
          testCountId1: [countLineA],
          testCountId2: [countLineConflicted],
        },
      );

      // Render with Biz1 / Loc1
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
            locationRepository: MockLocationRepo(mockLocations: [sampleLocation1, sampleLocation2]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Cancel Confirmation Dialog
      final cancelFinder = find.widgetWithText(OutlinedButton, 'Cancel Session');
      expect(cancelFinder, findsOneWidget);
      await tester.tap(cancelFinder);
      await tester.pumpAndSettle();

      expect(find.text('Cancel Stock Count'), findsOneWidget);

      // Switch context to Biz2 / Loc2 while dialog is open
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz2,
            locationId: testLoc2,
            repository: repo,
            locationRepository: MockLocationRepo(mockLocations: [sampleLocation1, sampleLocation2]),
          ),
        ),
      );
      await tester.pump();

      // Tap confirm button in the dialog
      final confirmBtn = find.widgetWithText(ElevatedButton, 'Cancel Count Session');
      expect(confirmBtn, findsOneWidget);
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      // Assert that cancelStockCount was never called!
      expect(repo.cancelCountCalls, equals(0));
    });

    testWidgets('17. Reconciliation finalization conflict triggers pending line reload which is safely discarded on context switch', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final linesCompleter = Completer<List<StockCountLine>>();
      int lineLoadCount = 0;

      final countInRecon = StockCount(
        id: testCountId1,
        businessId: testBiz1,
        locationId: testLoc1,
        countNumber: 'SC-RECON-CONFLICT',
        countType: 'full',
        status: 'in_reconciliation',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage3MockStockCountRepository(
        countsByScope: {
          '$testBiz1:$testLoc1:in_reconciliation': [countInRecon],
          '$testBiz2:$testLoc2:in_reconciliation': [],
        },
        customGetStockCountLines: ({required countId}) {
          lineLoadCount++;
          if (lineLoadCount == 1) {
            return Future.value([countLineA]);
          }
          return linesCompleter.future;
        },
        customCompleteStockCount: ({
          required countId,
          lines,
          reconciledLines,
        }) async {
          return {
            'success': false,
            'reconciliation_required': true,
            'conflicts': [
              {
                'variant_id': testVariantB,
                'sku': 'TS-CHINO-KHK-32',
                'reason': 'Intervening sale detected',
              }
            ],
          };
        },
      );

      // Render reconciliation view for Biz1 / Loc1
      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Oxford Button-Down Shirt'), findsOneWidget);

      final finalizeFinder = find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn'));
      expect(finalizeFinder, findsOneWidget);
      await tester.tap(finalizeFinder);
      await tester.pumpAndSettle();

      final confirmBtn = find.widgetWithText(ElevatedButton, 'Finalize & Post');
      expect(confirmBtn, findsOneWidget);

      // Trigger conflict and begin line reload (held pending on linesCompleter)
      await tester.tap(confirmBtn);
      await tester.pump();

      expect(lineLoadCount, equals(2));

      // Switch context to Biz2 / Loc2 while reload is pending
      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: testBiz2,
            locationId: testLoc2,
            repository: repo,
          ),
        ),
      );
      await tester.pump();

      // Lines completer finishes late
      linesCompleter.complete([countLineConflicted]);
      await tester.pumpAndSettle();

      // Assertions: Stale lines and conflict errors must not corrupt the new context
      expect(find.text('Slim Chino Trousers'), findsNothing);
      expect(find.text('Requires Recount'), findsNothing);
      expect(find.textContaining('Stock levels changed'), findsNothing);
      expect(find.text('No Count Pending Reconciliation'), findsOneWidget);
    });

    testWidgets('18. In-flight mutation completion cannot unlock newer operation or clear busy state across context switch', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final oldSubmitCompleter = Completer<Map<String, dynamic>>();
      final newSubmitCompleter = Completer<Map<String, dynamic>>();

      final countBiz2 = StockCount(
        id: testCountId2,
        businessId: testBiz2,
        locationId: testLoc2,
        countNumber: 'SC-2026-BIZ2',
        countType: 'full',
        status: 'in_progress',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final countLineBiz2 = StockCountLine(
        id: 'line-biz2',
        businessId: testBiz2,
        countId: testCountId2,
        variantId: testVariantB,
        sku: 'TS-CHINO-KHK-32',
        productName: 'Slim Chino Trousers',
        expectedQty: 10,
        countedQty: 10,
        status: 'counted',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage3MockStockCountRepository(
        countsByScope: {
          '$testBiz1:$testLoc1:in_progress': [activeCountLoc1],
          '$testBiz2:$testLoc2:in_progress': [countBiz2],
        },
        linesByCount: {
          testCountId1: [countLineA],
          testCountId2: [countLineBiz2],
        },
        customSubmitStockCount: ({required countId, required lines}) {
          if (countId == testCountId1) {
            return oldSubmitCompleter.future;
          }
          return newSubmitCompleter.future;
        },
      );

      final mockLocRepo = MockLocationRepo(mockLocations: [sampleLocation1, sampleLocation2]);

      // 1. Mount in Context 1
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
            locationRepository: mockLocRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final submitFinder = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
      expect(submitFinder, findsOneWidget);

      // Trigger submit in Context 1
      await tester.tap(submitFinder);
      await tester.pump();

      // Old mutation is in-flight
      expect(repo.submitCountCalls, equals(1));
      expect(repo.lastSubmittedCountId, equals(testCountId1));

      // 2. Switch context to Context 2 while old submit is pending
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz2,
            locationId: testLoc2,
            repository: repo,
            locationRepository: mockLocRepo,
          ),
        ),
      );
      // Pump successive frames to settle Context 2 loading without pumpAndSettle (which hangs on oldSubmitCompleter)
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.textContaining('SC-2026-BIZ2'), findsOneWidget);

      // Start new-context operation
      final submitFinder2 = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
      expect(submitFinder2, findsOneWidget);
      await tester.tap(submitFinder2);
      await tester.pump();

      // Context 2 submit is now in-flight
      expect(repo.submitCountCalls, equals(2));
      expect(repo.lastSubmittedCountId, equals(testCountId2));

      // Context 2 button must be in busy state
      final btnWhileBusy = tester.widget<ElevatedButton>(submitFinder2);
      expect(btnWhileBusy.onPressed, isNull);

      // 3. Complete the OLD mutation
      oldSubmitCompleter.complete({
        'success': true,
        'count_id': testCountId1,
        'count_number': 'SC-2026-00001',
        'status': 'submitted',
      });
      await tester.pump();

      // Verify the newer operation REMAINS busy! Old finally block must NOT unlock new operation.
      final btnStillBusy = tester.widget<ElevatedButton>(submitFinder2);
      expect(btnStillBusy.onPressed, isNull);

      // Duplicate tap while new operation is busy must be ignored
      await tester.tap(submitFinder2, warnIfMissed: false);
      await tester.pump();
      expect(repo.submitCountCalls, equals(2));

      // 4. Complete the NEW mutation
      newSubmitCompleter.complete({
        'success': true,
        'count_id': testCountId2,
        'count_number': 'SC-2026-BIZ2',
        'status': 'submitted',
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 100));

      expect(repo.submitCountCalls, equals(2));
    });

    testWidgets('19. Stale start-count completion while new context is still loading does not clear loading or corrupt state', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final startCompleter = Completer<Map<String, dynamic>>();
      final newContextLoadCompleter = Completer<List<StockCount>>();

      final countBiz2 = StockCount(
        id: testCountId2,
        businessId: testBiz2,
        locationId: testLoc2,
        countNumber: 'SC-BIZ2-LOC2',
        countType: 'full',
        status: 'in_progress',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final repo = Stage3MockStockCountRepository(
        countsByScope: {
          '$testBiz1:$testLoc1:in_progress': [],
        },
        customGetStockCounts: ({businessId, locationId, status, limit = 50}) {
          if (businessId == testBiz2) {
            return newContextLoadCompleter.future;
          }
          return Future.value([]);
        },
        customStartStockCount: ({businessId, required locationId, countType = 'full', notes}) {
          return startCompleter.future;
        },
      );

      final mockLocRepo = MockLocationRepo(mockLocations: [sampleLocation1, sampleLocation2]);

      // Mount in Biz1 / Loc1 (empty count state)
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
            locationRepository: mockLocRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final startFinder = find.widgetWithText(ElevatedButton, 'Start Stock Count');
      expect(startFinder, findsOneWidget);

      // Open start dialog and confirm
      await tester.tap(startFinder);
      await tester.pumpAndSettle();

      final confirmStart = find.widgetWithText(ElevatedButton, 'Start Count');
      expect(confirmStart, findsOneWidget);
      await tester.tap(confirmStart);
      await tester.pump();

      expect(repo.startCountCalls, equals(1));

      // Switch context to Biz2 / Loc2 while startCount is pending
      await tester.pumpWidget(
        buildTestWrapper(
          ActiveStockCountView(
            businessId: testBiz2,
            locationId: testLoc2,
            repository: repo,
            locationRepository: mockLocRepo,
          ),
        ),
      );
      await tester.pump();

      // New context must be loading
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Complete old startCount
      startCompleter.complete({
        'success': true,
        'count_id': testCountId1,
        'count_number': 'SC-OLD-STALE',
        'status': 'in_progress',
      });
      await tester.pump();

      // Verify new context REMAINS in loading state; old count did NOT clear loading or render
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.textContaining('SC-OLD-STALE'), findsNothing);

      // Complete new context load
      newContextLoadCompleter.complete([countBiz2]);
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('SC-BIZ2-LOC2'), findsOneWidget);
    });

    testWidgets('20. Unauthorized reconciliation finalization is visibly disabled and dispatches zero RPCs', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Lacking inventory.adjust
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        permissions: {'inventory.view'},
      );

      final repo = Stage3MockStockCountRepository(
        countsByScope: {
          '$testBiz1:$testLoc1:submitted': [pendingCount],
        },
        linesByCount: {
          testCountId1: [countLineA],
        },
      );

      await tester.pumpWidget(
        buildTestWrapper(
          StockCountReconciliationView(
            businessId: testBiz1,
            locationId: testLoc1,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final finalizeFinder = find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn'));
      expect(finalizeFinder, findsOneWidget);

      // Assert visibly disabled at widget level
      final finalizeButton = tester.widget<ElevatedButton>(finalizeFinder);
      expect(finalizeButton.onPressed, isNull);

      // Attempt tap
      await tester.tap(finalizeFinder, warnIfMissed: false);
      await tester.pumpAndSettle();

      // Dispatches zero RPC calls
      expect(repo.completeCountCalls, equals(0));

      // Displays Access Denied feedback
      expect(
        find.textContaining('Access Denied: You do not have inventory.adjust permission.'),
        findsOneWidget,
      );
    });

    testWidgets('21. Explicit All Locations intent preserves unconstrained queries and specific-to-all transitions', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Set global CurrentBusinessService inventory location to a specific store UUID
      final prevInvLoc = CurrentBusinessService.instance.currentInventoryLocationId;
      addTearDown(() => CurrentBusinessService.instance.setCurrentInventoryLocationId(prevInvLoc));
      CurrentBusinessService.instance.setCurrentInventoryLocationId('store-global-specific-uuid-999');

      final repo = Stage3MockStockCountRepository(
        countsByScope: {
          '$testBiz1:all:in_progress': [activeCountLoc1],
          '$testBiz1:$testLoc1:in_progress': [activeCountLoc1],
          '$testBiz1:all:submitted': [pendingCount],
          '$testBiz1:$testLoc1:submitted': [pendingCount],
        },
        linesByCount: {
          testCountId1: [countLineA],
        },
      );

      final mockLocRepo = MockLocationRepo(
        mockLocations: [sampleLocation1, sampleLocation2],
      );

      // 1. Mount InventoryPage with initialMode: activeStockCount and locationId: 'all'
      await tester.pumpWidget(
        buildTestWrapper(
          InventoryPage(
            initialMode: InventoryPageMode.activeStockCount,
            businessId: testBiz1,
            locationId: 'all',
            stockCountRepository: repo,
            locationRepository: mockLocRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ActiveStockCountView), findsOneWidget);
      // Query must NOT have fallen back to 'store-global-specific-uuid-999'
      expect(repo.lastQueriedBusinessId, equals(testBiz1));
      expect(repo.lastQueriedLocationId, isNull);

      // 2. Mount InventoryPage with initialMode: reconciliation and locationId: 'all'
      await tester.pumpWidget(
        buildTestWrapper(
          InventoryPage(
            initialMode: InventoryPageMode.reconciliation,
            businessId: testBiz1,
            locationId: 'all',
            stockCountRepository: repo,
            locationRepository: mockLocRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(StockCountReconciliationView), findsOneWidget);
      // Query must NOT have fallen back to 'store-global-specific-uuid-999'
      expect(repo.lastQueriedBusinessId, equals(testBiz1));
      expect(repo.lastQueriedLocationId, isNull);

      // 3. Switch InventoryPage to specific location testLoc1
      await tester.pumpWidget(
        buildTestWrapper(
          InventoryPage(
            initialMode: InventoryPageMode.activeStockCount,
            businessId: testBiz1,
            locationId: testLoc1,
            stockCountRepository: repo,
            locationRepository: mockLocRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(repo.lastQueriedLocationId, equals(testLoc1));

      // 4. Transition from specific location testLoc1 back to 'all'
      await tester.pumpWidget(
        buildTestWrapper(
          InventoryPage(
            initialMode: InventoryPageMode.activeStockCount,
            businessId: testBiz1,
            locationId: 'all',
            stockCountRepository: repo,
            locationRepository: mockLocRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify specific-to-all transition preserves unconstrained query
      expect(repo.lastQueriedLocationId, isNull);
    });
  });
}
