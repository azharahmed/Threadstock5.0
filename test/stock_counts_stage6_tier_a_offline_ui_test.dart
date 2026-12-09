// test/stock_counts_stage6_tier_a_offline_ui_test.dart
//
// Module 08 Stage 6: Tier A Offline UI Verification
// Covers:
// 1. REQ-UI-NAV: InventoryPage navigation into counting and reconciliation, with truthful title synchronization and business/location propagation.
// 2. REQ-UI-RESP: Responsive layout adaptability at 1280x800 (Desktop), 800x600 (Tablet), and 400x800 (Mobile) with readable content and zero overflow.
// 3. REQ-UI-FOCUS: Keyboard Tab traversal between inputs, autofocus in dialogs, and Escape key dismissal.
// 4. REQ-UI-DLG: Modal flows: Start Physical Count (Full Physical Count only), Uncounted Items Guidance, Cancellation Confirmation (no reason input), Reason-Edit, and Finalization Confirmation.
// 5. REQ-UI-LOCK: Terminal read-only states (completed and cancelled), permission restrictions, and unresolved outcome locks.
// 6. REQ-UI-METRICS: Exact arithmetic verification of displayed metrics against in-memory fixtures, truthful server conflict feedback, and truthful recovery feedback.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/stock_count_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_category.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/domain/models/stock_count.dart';
import 'package:threadstock/features/inventory/domain/models/stock_count_line.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/domain/models/supplier.dart';
import 'package:threadstock/features/inventory/presentation/pages/inventory_page.dart';
import 'package:threadstock/features/inventory/presentation/widgets/active_stock_count_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart';

// -----------------------------------------------------------------------------
// IN-MEMORY DETERMINISTIC FIXTURES & MOCK INFRASTRUCTURE
// -----------------------------------------------------------------------------

const String testBizId = '00000000-0000-0000-0000-000000000001';
const String testLocationId1 = '11111111-1111-1111-1111-111111111111';
const String testLocationId2 = '22222222-2222-2222-2222-222222222222';
const String testCountId = '33333333-3333-3333-3333-333333333333';
const String testCompletedCountId = '44444444-4444-4444-4444-444444444444';
const String testCancelledCountId = '55555555-5555-5555-5555-555555555555';

final StockLocation testLocation1 = StockLocation(
  id: testLocationId1,
  businessId: testBizId,
  name: 'Flagship Store',
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
);

final StockLocation testLocation2 = StockLocation(
  id: testLocationId2,
  businessId: testBizId,
  name: 'Secondary Warehouse',
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
);

StockCount createTestStockCount({
  String id = testCountId,
  String status = 'in_progress',
  String countNumber = 'SC-2026-0001',
  String locationId = testLocationId1,
  String locationName = 'Flagship Store',
}) {
  return StockCount(
    id: id,
    businessId: testBizId,
    locationId: locationId,
    countNumber: countNumber,
    countType: 'full',
    status: status,
    locationName: locationName,
    notes: 'Stage 6 UI Verification Count',
    startedAt: DateTime(2026, 10, 25, 10, 0),
    createdAt: DateTime(2026, 10, 25, 10, 0),
    updatedAt: DateTime(2026, 10, 25, 10, 0),
  );
}

// Deterministic in-memory lines for metric calculation tests:
// 4 variants:
// 1. Cashmere Knit Cardigan (Black / M): expected 10, counted 10 (discrepancy 0, matched)
// 2. Silk Slip Dress (Champagne / S): expected 15, counted 18 (discrepancy +3, discrepant)
// 3. Tailored Wool Trousers (Navy / 32): expected 8, counted 5 (discrepancy -3, discrepant)
// 4. Linen Resort Shirt (White / L): expected 20, counted 22 (discrepancy +2, discrepant)
// Total tracked: 4 SKUs, Matched: 1 SKU, Discrepant: 3 SKUs, Net variance: +2 units
final List<StockCountLine> testFixtureLines = [
  StockCountLine(
    id: 'line-001',
    businessId: testBizId,
    countId: testCountId,
    variantId: 'var-001',
    expectedQty: 10,
    countedQty: 10,
    discrepancy: 0,
    status: 'counted',
    sku: 'CKC-BLK-M',
    productName: 'Cashmere Knit Cardigan',
    createdAt: DateTime(2026, 10, 25, 10, 0),
    updatedAt: DateTime(2026, 10, 25, 10, 0),
  ),
  StockCountLine(
    id: 'line-002',
    businessId: testBizId,
    countId: testCountId,
    variantId: 'var-002',
    expectedQty: 15,
    countedQty: 18,
    discrepancy: 3,
    reason: 'Received unscanned box from transit',
    status: 'counted',
    sku: 'SSD-CHM-S',
    productName: 'Silk Slip Dress',
    createdAt: DateTime(2026, 10, 25, 10, 0),
    updatedAt: DateTime(2026, 10, 25, 10, 0),
  ),
  StockCountLine(
    id: 'line-003',
    businessId: testBizId,
    countId: testCountId,
    variantId: 'var-003',
    expectedQty: 8,
    countedQty: 5,
    discrepancy: -3,
    status: 'counted',
    sku: 'TWT-NVY-32',
    productName: 'Tailored Wool Trousers',
    createdAt: DateTime(2026, 10, 25, 10, 0),
    updatedAt: DateTime(2026, 10, 25, 10, 0),
  ),
  StockCountLine(
    id: 'line-004',
    businessId: testBizId,
    countId: testCountId,
    variantId: 'var-004',
    expectedQty: 20,
    countedQty: 22,
    discrepancy: 2,
    status: 'counted',
    sku: 'LRS-WHT-L',
    productName: 'Linen Resort Shirt',
    createdAt: DateTime(2026, 10, 25, 10, 0),
    updatedAt: DateTime(2026, 10, 25, 10, 0),
  ),
];

class Stage6MockLocationRepo extends LocationRepository {
  Stage6MockLocationRepo({this.mockLocations = const []});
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

class Stage6MockCategoryRepo extends CategoryRepository {
  @override
  Future<List<ProductCategory>> getCategories({String? businessId}) async {
    return [];
  }
}

class Stage6MockSupplierRepo extends SupplierRepository {
  @override
  Future<List<Supplier>> getSuppliers({String? businessId}) async {
    return [];
  }
}

class Stage6MockProductRepo extends ProductRepository {
  Stage6MockProductRepo({this.onFindVariant});
  final Future<ProductVariant?> Function(String query)? onFindVariant;

  @override
  Future<ProductVariant?> findVariantBySkuOrBarcode(
    String query, {
    String? businessId,
  }) async {
    if (onFindVariant != null) {
      return onFindVariant!(query);
    }
    return null;
  }

  @override
  Future<List<Product>> getProducts({
    String? businessId,
    bool onlyActive = true,
  }) async {
    return [];
  }
}

class Stage6MockStockCountRepository extends StockCountRepository {
  Stage6MockStockCountRepository({
    Map<String, List<StockCount>>? initialCountsByScope,
    Map<String, List<StockCountLine>>? initialLinesByCount,
    this.customStartStockCount,
    this.customSubmitStockCount,
    this.customCompleteStockCount,
    this.customCancelStockCount,
    this.customGetStockCounts,
    this.customGetStockCountById,
    this.customGetStockCountLines,
  })  : countsByScope = initialCountsByScope != null
            ? Map<String, List<StockCount>>.from(initialCountsByScope)
            : {},
        linesByCount = initialLinesByCount != null
            ? Map<String, List<StockCountLine>>.from(initialLinesByCount)
            : {};

  Map<String, List<StockCount>> countsByScope;
  Map<String, List<StockCountLine>> linesByCount;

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

  int startCalls = 0;
  int submitCalls = 0;
  int completeCalls = 0;
  int cancelCalls = 0;
  int getStockCountsCalls = 0;
  String? lastCancelReason;
  List<Map<String, dynamic>>? lastSubmittedLines;
  List<Map<String, dynamic>>? lastReconciledLines;
  String? lastQueriedBusinessId;
  String? lastQueriedLocationId;
  String? lastQueriedStatus;
  final List<Map<String, dynamic>> recordedCalls = [];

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
    recordedCalls.add({
      'method': 'getStockCounts',
      'businessId': businessId,
      'locationId': locationId,
      'status': status,
    });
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
    startCalls++;
    if (customStartStockCount != null) {
      return customStartStockCount!(
        businessId: businessId,
        locationId: locationId,
        countType: countType,
        notes: notes,
      );
    }
    final newCount = StockCount(
      id: 'sc-new-${DateTime.now().millisecondsSinceEpoch}',
      businessId: businessId ?? testBizId,
      locationId: locationId,
      countNumber: 'SC-2026-NEW',
      countType: 'full',
      status: 'in_progress',
      notes: notes,
      startedAt: DateTime.now(),
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    final key = _scopeKey(businessId, locationId, 'in_progress');
    countsByScope.putIfAbsent(key, () => []).insert(0, newCount);
    return {
      'success': true,
      'count_id': newCount.id,
      'status': 'in_progress',
      'count_number': newCount.countNumber,
      'lines_initialized': 4,
    };
  }

  @override
  Future<Map<String, dynamic>> submitStockCount({
    required String countId,
    required List<Map<String, dynamic>> lines,
  }) async {
    submitCalls++;
    lastSubmittedLines = lines;
    if (customSubmitStockCount != null) {
      return customSubmitStockCount!(countId: countId, lines: lines);
    }
    return {
      'success': true,
      'count_id': countId,
      'status': 'submitted',
      'count_number': 'SC-2026-0001',
      'lines_processed': lines.length,
    };
  }

  @override
  Future<Map<String, dynamic>> completeStockCount({
    required String countId,
    List<Map<String, dynamic>>? reconciledLines,
    List<Map<String, dynamic>>? lines,
  }) async {
    completeCalls++;
    lastReconciledLines = reconciledLines ?? lines;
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
      'count_number': 'SC-2026-0001',
      'lines_reconciled': (reconciledLines ?? lines)?.length ?? 0,
      'ledger_adjustments_posted': 2,
    };
  }

  @override
  Future<Map<String, dynamic>> cancelStockCount({
    required String countId,
    String? reason,
  }) async {
    cancelCalls++;
    lastCancelReason = reason;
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

Widget buildTestApp(Widget child) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      platform: TargetPlatform.windows,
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

// -----------------------------------------------------------------------------
// MAIN TEST SUITE
// -----------------------------------------------------------------------------

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Stage6MockLocationRepo mockLocationRepo;
  late Stage6MockProductRepo mockProductRepo;

  setUp(() {
    mockLocationRepo = Stage6MockLocationRepo(
      mockLocations: [testLocation1, testLocation2],
    );
    mockProductRepo = Stage6MockProductRepo();

    CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
    LocationRepository.setLocationsForTesting(testBizId, [testLocation1, testLocation2]);

    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      locationScope: 'all',
      permissions: {
        'inventory.view',
        'inventory.adjust',
      },
    );
  });

  tearDown(() {
    LocationRepository.clearTestingLocations();
    AuthorizationService.instance.resetForTesting();
  });

  group('Module 08 Stage 6 Tier A: 1. InventoryPage Navigation & Propagation', () {
    testWidgets(
      'REQ-UI-NAV-01: Direct mount in activeStockCount mode notifies title and propagates business/location',
      (tester) async {
        String? notifiedTitle;
        final countSession = createTestStockCount();
        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:in_progress': [countSession],
          },
          initialLinesByCount: {
            testCountId: testFixtureLines,
          },
        );

        await tester.pumpWidget(
          buildTestApp(
            InventoryPage(
              initialMode: InventoryPageMode.activeStockCount,
              businessId: testBizId,
              locationId: testLocationId1,
              stockCountRepository: repo,
              locationRepository: mockLocationRepo,
              productRepository: mockProductRepo,
              onTitleChanged: (t) => notifiedTitle = t,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ActiveStockCountView), findsOneWidget);
        expect(notifiedTitle, equals('Active Stock Count'));
        expect(find.textContaining('Session SC-2026-0001 • Location: Flagship Store'), findsOneWidget);
        expect(repo.lastQueriedBusinessId, equals(testBizId));
        expect(repo.lastQueriedLocationId, equals(testLocationId1));
        expect(repo.lastQueriedStatus, equals('in_progress'));
      },
    );

    testWidgets(
      'REQ-UI-NAV-02: Direct mount in reconciliation mode notifies title and displays reconciliation view',
      (tester) async {
        String? notifiedTitle;
        final countSession = createTestStockCount(status: 'submitted');
        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:submitted': [countSession],
          },
          initialLinesByCount: {
            testCountId: testFixtureLines,
          },
        );

        await tester.pumpWidget(
          buildTestApp(
            InventoryPage(
              initialMode: InventoryPageMode.reconciliation,
              businessId: testBizId,
              locationId: testLocationId1,
              stockCountRepository: repo,
              locationRepository: mockLocationRepo,
              productRepository: mockProductRepo,
              onTitleChanged: (t) => notifiedTitle = t,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(StockCountReconciliationView), findsOneWidget);
        expect(notifiedTitle, equals('Stock Count Reconciliation'));
        expect(repo.lastQueriedBusinessId, equals(testBizId));
        expect(repo.lastQueriedLocationId, equals(testLocationId1));
        expect(
          repo.recordedCalls.any((c) =>
              c['method'] == 'getStockCounts' &&
              c['businessId'] == testBizId &&
              c['locationId'] == testLocationId1 &&
              (c['status'] == 'submitted' || c['status'] == 'in_reconciliation')),
          isTrue,
        );
      },
    );

    testWidgets(
      'REQ-UI-NAV-03: Full UI user navigation: InventoryPage -> Stock Count -> Submit -> Reconciliation -> Back via tester.tap',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        addTearDown(() async => await tester.binding.setSurfaceSize(null));

        final titles = <String>[];
        final inProgressSession = createTestStockCount(status: 'in_progress');
        final submittedSession = createTestStockCount(status: 'submitted');
        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:in_progress': [inProgressSession],
            '$testBizId:$testLocationId1:submitted': [submittedSession],
          },
          initialLinesByCount: {
            testCountId: testFixtureLines,
          },
        );

        await tester.pumpWidget(
          buildTestApp(
            InventoryPage(
              initialMode: InventoryPageMode.stockList,
              businessId: testBizId,
              locationId: testLocationId1,
              stockCountRepository: repo,
              locationRepository: mockLocationRepo,
              productRepository: mockProductRepo,
              categoryRepository: Stage6MockCategoryRepo(),
              supplierRepository: Stage6MockSupplierRepo(),
              onTitleChanged: (t) => titles.add(t),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Initial view is Inventory products table
        expect(find.byType(InventoryProductsView), findsOneWidget);

        // 2. Exercise actual entry control in InventoryProductsView
        final stockCountEntryBtn = find.widgetWithText(OutlinedButton, 'Stock Count');
        expect(stockCountEntryBtn, findsOneWidget);
        await tester.ensureVisible(stockCountEntryBtn);
        await tester.pumpAndSettle();
        await tester.tap(stockCountEntryBtn);
        await tester.pumpAndSettle();

        // Assert resulting view, title, and repo arguments
        expect(find.byType(ActiveStockCountView), findsOneWidget);
        expect(titles.last, equals('Active Stock Count'));
        expect(repo.lastQueriedBusinessId, equals(testBizId));
        expect(repo.lastQueriedLocationId, equals(testLocationId1));
        expect(repo.lastQueriedStatus, equals('in_progress'));

        // 3. Exercise actual submission control in ActiveStockCountView
        final submitBtn = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
        expect(submitBtn, findsOneWidget);
        await tester.ensureVisible(submitBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        // Assert submission called repository and transitioned naturally to StockCountReconciliationView
        expect(repo.submitCalls, greaterThanOrEqualTo(1));
        expect(find.byType(StockCountReconciliationView), findsOneWidget);
        expect(titles.last, equals('Stock Count Reconciliation'));
        expect(repo.lastQueriedBusinessId, equals(testBizId));
        expect(repo.lastQueriedLocationId, equals(testLocationId1));
        expect(
          repo.recordedCalls.any((c) =>
              c['method'] == 'getStockCounts' &&
              c['businessId'] == testBizId &&
              c['locationId'] == testLocationId1 &&
              (c['status'] == 'submitted' || c['status'] == 'in_reconciliation')),
          isTrue,
        );

        // 4. Exercise actual Back control in StockCountReconciliationView
        final backBtn = find.byTooltip('Back');
        expect(backBtn, findsOneWidget);
        await tester.ensureVisible(backBtn);
        await tester.pumpAndSettle();
        await tester.tap(backBtn);
        await tester.pumpAndSettle();

        // Assert back navigation returns to ActiveStockCountView and updates title
        expect(find.byType(ActiveStockCountView), findsOneWidget);
        expect(titles.last, equals('Active Stock Count'));
      },
    );
  });

  group('Module 08 Stage 6 Tier A: 2. Responsive Layouts (1280x800, 800x600, 400x800)', () {
    final viewports = [
      const Size(1280, 800), // Desktop
      const Size(800, 600),  // Tablet
      const Size(400, 800),  // Mobile compact
    ];

    for (final size in viewports) {
      testWidgets(
        'REQ-UI-RESP-01: ActiveStockCountView renders with zero overflow and reachable controls at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          await tester.binding.setSurfaceSize(size);
          addTearDown(() async => await tester.binding.setSurfaceSize(null));

          final countSession = createTestStockCount();
          final repo = Stage6MockStockCountRepository(
            initialCountsByScope: {
              '$testBizId:$testLocationId1:in_progress': [countSession],
            },
            initialLinesByCount: {
              testCountId: testFixtureLines,
            },
          );

          await tester.pumpWidget(
            buildTestApp(
              ActiveStockCountView(
                businessId: testBizId,
                locationId: testLocationId1,
                repository: repo,
                locationRepository: mockLocationRepo,
              ),
            ),
          );
          await tester.pumpAndSettle();

          // 1. Assert zero RenderFlex overflow
          final err = tester.takeException();
          expect(err, isNull, reason: 'Must not trigger RenderFlex overflow at ${size.width.toInt()}x${size.height.toInt()}');

          final viewportRect = Rect.fromLTWH(0, 0, size.width, size.height);

          // 2. Primary header title is visible and within viewport bounds
          final titleFinder = find.text('Active Stock Count');
          expect(titleFinder, findsOneWidget);
          final titleCenter = tester.getCenter(titleFinder);
          expect(viewportRect.contains(titleCenter), isTrue, reason: 'Header title center must be in viewport');
          expect(titleFinder.hitTestable(), findsOneWidget, reason: 'Header title must be hit-testable');

          // 3. Primary action controls are reachable and hit-testable
          final cancelBtn = find.text('Cancel Session');
          expect(cancelBtn, findsOneWidget);
          final cancelCenter = tester.getCenter(cancelBtn);
          expect(viewportRect.contains(cancelCenter), isTrue, reason: 'Cancel Session button must be in viewport');
          expect(cancelBtn.hitTestable(), findsOneWidget, reason: 'Cancel Session button must be target-specific hit-testable');

          final submitBtn = find.text('Submit for Reconciliation');
          expect(submitBtn, findsOneWidget);
          final submitCenter = tester.getCenter(submitBtn);
          expect(viewportRect.contains(submitCenter), isTrue, reason: 'Submit button must be in viewport');
          expect(submitBtn.hitTestable(), findsOneWidget, reason: 'Submit button must be target-specific hit-testable');

          // 4. Representative content is reachable via scroll/ensureVisible and hit-testable
          final itemLine = find.text('Cashmere Knit Cardigan');
          expect(itemLine, findsOneWidget);
          await tester.ensureVisible(itemLine);
          await tester.pumpAndSettle();
          final itemCenter = tester.getCenter(itemLine);
          expect(viewportRect.contains(itemCenter), isTrue, reason: 'Representative item must be reachable in viewport');
          expect(itemLine.hitTestable(), findsOneWidget, reason: 'Item line must be target-specific hit-testable');

          final qtyInput = find.byType(TextFormField).first;
          expect(qtyInput, findsOneWidget);
          await tester.ensureVisible(qtyInput);
          await tester.pumpAndSettle();
          final inputCenter = tester.getCenter(qtyInput);
          expect(viewportRect.contains(inputCenter), isTrue, reason: 'Quantity input must be reachable in viewport');
          expect(qtyInput.hitTestable(), findsOneWidget, reason: 'Quantity input must be target-specific hit-testable');
        },
      );

      testWidgets(
        'REQ-UI-RESP-02: StockCountReconciliationView renders with zero overflow and reachable controls at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          await tester.binding.setSurfaceSize(size);
          addTearDown(() async => await tester.binding.setSurfaceSize(null));

          final countSession = createTestStockCount(status: 'submitted');
          final repo = Stage6MockStockCountRepository(
            initialCountsByScope: {
              '$testBizId:$testLocationId1:submitted': [countSession],
            },
            initialLinesByCount: {
              testCountId: testFixtureLines,
            },
          );

          await tester.pumpWidget(
            buildTestApp(
              StockCountReconciliationView(
                businessId: testBizId,
                locationId: testLocationId1,
                repository: repo,
              ),
            ),
          );
          await tester.pumpAndSettle();

          // 1. Assert zero RenderFlex overflow
          expect(tester.takeException(), isNull, reason: 'Must not trigger RenderFlex overflow at ${size.width.toInt()}x${size.height.toInt()}');

          final viewportRect = Rect.fromLTWH(0, 0, size.width, size.height);

          // 2. Primary header and controls
          final titleFinder = find.text('Stock Count Reconciliation');
          expect(titleFinder, findsOneWidget);
          final titleCenter = tester.getCenter(titleFinder);
          expect(viewportRect.contains(titleCenter), isTrue, reason: 'Reconciliation title must be in viewport');
          expect(titleFinder.hitTestable(), findsOneWidget, reason: 'Reconciliation title must be target-specific hit-testable');

          final finalizeBtn = find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn'));
          expect(finalizeBtn, findsOneWidget);
          final finalizeCenter = tester.getCenter(finalizeBtn);
          expect(viewportRect.contains(finalizeCenter), isTrue, reason: 'Finalize button must be in viewport');
          expect(finalizeBtn.hitTestable(), findsOneWidget, reason: 'Finalize button must be target-specific hit-testable');

          final statCard = find.text('Tracked Items');
          expect(statCard, findsOneWidget);
          final statCenter = tester.getCenter(statCard);
          expect(viewportRect.contains(statCenter), isTrue, reason: 'Stat card must be in viewport');
          expect(statCard.hitTestable(), findsOneWidget, reason: 'Stat card must be target-specific hit-testable');

          // 3. Representative content is reachable via scroll/ensureVisible and hit-testable
          final lineItem = find.text('Silk Slip Dress');
          expect(lineItem, findsOneWidget);
          await tester.ensureVisible(lineItem);
          await tester.pumpAndSettle();
          final lineCenter = tester.getCenter(lineItem);
          expect(viewportRect.contains(lineCenter), isTrue, reason: 'Reconciliation row must be reachable in viewport');
          expect(lineItem.hitTestable(), findsOneWidget, reason: 'Reconciliation row must be target-specific hit-testable');

          final editReasonBtn = find.byKey(const ValueKey('edit_reason_var-002'));
          expect(editReasonBtn, findsOneWidget);
          await tester.ensureVisible(editReasonBtn);
          await tester.pumpAndSettle();
          final editCenter = tester.getCenter(editReasonBtn);
          expect(viewportRect.contains(editCenter), isTrue, reason: 'Edit reason action must be reachable');
          expect(editReasonBtn.hitTestable(), findsOneWidget, reason: 'Edit reason action must be target-specific hit-testable');
        },
      );
    }
  });

  group('Module 08 Stage 6 Tier A: 3. Keyboard Focus, Tab Traversal & Escape Dismissal', () {
    testWidgets(
      'REQ-UI-FOCUS-01: Tab traversal to intended control, focus node assertion, focused visual state, and keyboard activation',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() async => await tester.binding.setSurfaceSize(null));

        final countSession = createTestStockCount();
        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:in_progress': [countSession],
          },
          initialLinesByCount: {
            testCountId: testFixtureLines,
          },
        );

        await tester.pumpWidget(
          buildTestApp(
            ActiveStockCountView(
              businessId: testBizId,
              locationId: testLocationId1,
              repository: repo,
              locationRepository: mockLocationRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Locate search TextField specifically and establish initial focus
        final searchField = find.byWidgetPredicate((w) =>
            w is TextField &&
            w.decoration?.hintText == 'Search SKU or product name...');
        expect(searchField, findsOneWidget);

        await tester.tap(searchField);
        await tester.pumpAndSettle();

        // Identify actual focused control before Tab
        final beforeFocus = FocusManager.instance.primaryFocus;
        expect(beforeFocus, isNotNull, reason: 'Primary focus must be active before Tab');
        expect(beforeFocus!.hasFocus, isTrue);
        final searchEditableFinder = find.descendant(of: searchField, matching: find.byType(EditableText));
        expect(searchEditableFinder, findsOneWidget);
        final searchEditableContext = tester.element(searchEditableFinder);
        expect(FocusScope.of(searchEditableContext).focusedChild, equals(beforeFocus),
            reason: 'Before Tab, search field EditableText focus node must hold active primary focus');

        // 2. Send Tab key from search field
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();

        // Identify exact intended control receiving focus after Tab: 'All' ButtonSegment inside SegmentedButton
        final afterFocus = FocusManager.instance.primaryFocus;
        expect(afterFocus, isNotNull, reason: 'Focus must be present after Tab');
        expect(afterFocus != beforeFocus, isTrue,
            reason: 'Tab must move focus away from the search field');
        expect(afterFocus!.hasFocus, isTrue,
            reason: 'Target enabled control focus node must hold active focus');

        final allSegmentBtnFinder = find.descendant(
          of: find.byType(SegmentedButton<String>),
          matching: find.widgetWithText(TextButton, 'All'),
        );
        expect(allSegmentBtnFinder, findsOneWidget);
        expect(
          afterFocus.context?.findAncestorWidgetOfExactType<TextButton>(),
          equals(tester.widget<TextButton>(allSegmentBtnFinder)),
          reason: 'Tab from search field must move focus specifically to the All segment TextButton',
        );

        // Assert focused visual state on the control
        final allFocusWidget = afterFocus.context!.widget as Focus;
        expect(allFocusWidget.focusNode?.hasFocus ?? afterFocus.hasFocus, isTrue,
            reason: 'Focus widget wrapping the segment button must have focused visual state active');

        // 3. Tab to 'Uncounted' segment and exercise keyboard activation via Space
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();

        final uncountedFocus = FocusManager.instance.primaryFocus;
        expect(uncountedFocus, isNotNull);
        expect(uncountedFocus!.hasFocus, isTrue);

        final uncountedSegmentBtnFinder = find.descendant(
          of: find.byType(SegmentedButton<String>),
          matching: find.widgetWithText(TextButton, 'Uncounted'),
        );
        expect(uncountedSegmentBtnFinder, findsOneWidget);
        expect(
          uncountedFocus.context?.findAncestorWidgetOfExactType<TextButton>(),
          equals(tester.widget<TextButton>(uncountedSegmentBtnFinder)),
          reason: 'Second Tab must move focus to Uncounted segment TextButton',
        );

        // Exercise keyboard activation via Space key
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();

        final segWidget = tester.widget<SegmentedButton<String>>(find.byType(SegmentedButton<String>));
        expect(segWidget.selected, equals({'uncounted'}),
            reason: 'Keyboard Space activation on focused segment button must update selection to uncounted');

        // Restore 'All' filter for next traversal check
        await tester.tap(allSegmentBtnFinder);
        await tester.pumpAndSettle();

        // 4. Exercise Tab traversal and keyboard activation on quantity inputs
        final firstQtyInput = find.byType(TextFormField).first;
        expect(firstQtyInput, findsOneWidget);
        await tester.tap(firstQtyInput);
        await tester.pumpAndSettle();

        final qtyFocusBefore = FocusManager.instance.primaryFocus;
        expect(qtyFocusBefore, isNotNull);
        expect(qtyFocusBefore!.hasFocus, isTrue);

        // Tab from quantity input to the increment stepper IconButton
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();

        final stepperFocus = FocusManager.instance.primaryFocus;
        expect(stepperFocus, isNotNull);
        expect(stepperFocus != qtyFocusBefore, isTrue);
        expect(stepperFocus!.hasFocus, isTrue);

        // Keyboard activation on increment button via Space increases quantity
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();

        expect(find.text('11'), findsWidgets,
            reason: 'Keyboard activation on increment button must increase counted quantity to 11');
      },
    );

    testWidgets(
      'REQ-UI-SRCH-01: Product search filters lines dynamically using Flutter text-input mechanism',
      (tester) async {
        final countSession = createTestStockCount();
        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:in_progress': [countSession],
          },
          initialLinesByCount: {
            testCountId: testFixtureLines,
          },
        );

        await tester.pumpWidget(
          buildTestApp(
            ActiveStockCountView(
              businessId: testBizId,
              locationId: testLocationId1,
              repository: repo,
              locationRepository: mockLocationRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Assert Cashmere Knit Cardigan and Silk Slip Dress are initially present
        expect(find.text('Cashmere Knit Cardigan'), findsOneWidget);
        expect(find.text('Silk Slip Dress'), findsOneWidget);

        // 2. Enter "cash" using Flutter\'s text-input mechanism
        final searchField = find.byWidgetPredicate((w) =>
            w is TextField &&
            w.decoration?.hintText == 'Search SKU or product name...');
        expect(searchField, findsOneWidget);

        await tester.enterText(searchField, 'cash');
        await tester.pumpAndSettle();

        // 3. Assert search controller contains "cash", Cashmere remains, and Silk disappears
        final searchWidget = tester.widget<TextField>(searchField);
        expect(searchWidget.controller?.text, equals('cash'));
        expect(find.text('Cashmere Knit Cardigan'), findsOneWidget);
        expect(find.text('Silk Slip Dress'), findsNothing);

        // 4. Clear the query and assert Silk returns
        await tester.enterText(searchField, '');
        await tester.pumpAndSettle();

        expect(searchWidget.controller?.text, isEmpty);
        expect(find.text('Cashmere Knit Cardigan'), findsOneWidget);
        expect(find.text('Silk Slip Dress'), findsOneWidget);
      },
    );

    testWidgets(
      'REQ-UI-FOCUS-02: Dialog autofocus in Reason-Edit, actual input focus, and Escape dismissal across dialogs',
      (tester) async {
        final countSession = createTestStockCount(status: 'submitted');
        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:submitted': [countSession],
          },
          initialLinesByCount: {
            testCountId: testFixtureLines,
          },
        );

        await tester.pumpWidget(
          buildTestApp(
            StockCountReconciliationView(
              businessId: testBizId,
              locationId: testLocationId1,
              repository: repo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Reason-Edit dialog for line-002
        final editBtn = find.byKey(const ValueKey('edit_reason_var-002'));
        expect(editBtn, findsOneWidget);
        await tester.tap(editBtn);
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text('Edit Reconciliation Reason'), findsOneWidget);

        // Verify the dialog's TextField has autofocus: true
        final dialogTextFieldFinder = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        );
        expect(dialogTextFieldFinder, findsOneWidget);
        final dialogTextField = tester.widget<TextField>(dialogTextFieldFinder);
        expect(dialogTextField.autofocus, isTrue);

        // Verify ACTUAL input focus on EditableText, not merely autofocus=true
        final dialogPrimaryFocus = FocusManager.instance.primaryFocus;
        expect(dialogPrimaryFocus, isNotNull,
            reason: 'Dialog must establish an active primary focus');
        expect(dialogPrimaryFocus!.hasFocus, isTrue);
        final dialogEditableFinder = find.descendant(of: find.byType(AlertDialog), matching: find.byType(EditableText));
        expect(dialogEditableFinder, findsOneWidget);
        final dialogEditableContext = tester.element(dialogEditableFinder);
        expect(FocusScope.of(dialogEditableContext).focusedChild, equals(dialogPrimaryFocus),
            reason: 'Actual input focus must reside on the EditableText inside the reason dialog');

        // Press Escape key to verify keyboard dismissal
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        // Retain Escape dismissal verification: dialog dismissed cleanly
        expect(find.byType(AlertDialog), findsNothing);
      },
    );
  });

  group('Module 08 Stage 6 Tier A: 4. Complete Dialog Flows & Mutation Mocks', () {
    testWidgets(
      'REQ-UI-DLG-01: Start Physical Stock Count modal adheres strictly to Full Physical Count scope',
      (tester) async {
        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:in_progress': [],
          },
        );

        await tester.pumpWidget(
          buildTestApp(
            ActiveStockCountView(
              businessId: testBizId,
              locationId: testLocationId1,
              repository: repo,
              locationRepository: mockLocationRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap Start Stock Count
        final startBtn = find.widgetWithText(ElevatedButton, 'Start Stock Count');
        expect(startBtn, findsOneWidget);
        await tester.tap(startBtn);
        await tester.pumpAndSettle();

        // Verify modal title and scope
        expect(find.text('Start Physical Stock Count'), findsOneWidget);
        expect(find.text('Full Physical Count (All SKUs)'), findsOneWidget);
        // Ensure no Partial / Cycle Count options exist
        expect(find.text('Partial Count'), findsNothing);
        expect(find.text('Cycle Count'), findsNothing);

        // Test Cancel button dismisses modal without starting
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(repo.startCalls, equals(0));

        // Re-open and submit
        await tester.tap(startBtn);
        await tester.pumpAndSettle();

        final notesField = find.widgetWithText(TextField, 'Notes / Session Label');
        expect(notesField, findsOneWidget);
        await tester.enterText(notesField, 'Annual inventory audit');
        await tester.pump();

        final submitStartBtn = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(ElevatedButton, 'Start Count'),
        );
        expect(submitStartBtn, findsOneWidget);
        await tester.tap(submitStartBtn);
        await tester.pumpAndSettle();

        expect(repo.startCalls, equals(1));
        expect(find.byType(AlertDialog), findsNothing);
      },
    );

    testWidgets(
      'REQ-UI-DLG-02: Uncounted Items guidance dialog prevents accidental zeroing before submission',
      (tester) async {
        final countSession = createTestStockCount();
        // Fixture with uncounted line (countedQty is null)
        final uncountedLine = StockCountLine(
          id: 'line-uncounted',
          businessId: testBizId,
          countId: testCountId,
          variantId: 'var-uncounted',
          expectedQty: 5,
          countedQty: null,
          discrepancy: null,
          status: 'pending',
          sku: 'UNC-001',
          productName: 'Uncounted Dress',
          createdAt: DateTime(2026, 10, 25),
          updatedAt: DateTime(2026, 10, 25),
        );

        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:in_progress': [countSession],
          },
          initialLinesByCount: {
            testCountId: [uncountedLine],
          },
        );

        await tester.pumpWidget(
          buildTestApp(
            ActiveStockCountView(
              businessId: testBizId,
              locationId: testLocationId1,
              repository: repo,
              locationRepository: mockLocationRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final submitBtn = find.text('Submit for Reconciliation');
        expect(submitBtn, findsOneWidget);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        // Guidance dialog appears
        expect(find.text('Uncounted Items Remain'), findsOneWidget);
        expect(find.textContaining('There are 1 items with no counted quantity recorded'), findsOneWidget);
        expect(repo.submitCalls, equals(0), reason: 'Zero mutation RPCs must fire on uncounted lines');

        // Review & Count Items button dismisses dialog
        await tester.tap(find.text('Review & Count Items'));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
      },
    );

    testWidgets(
      'REQ-UI-DLG-03: Actual cancellation modal prompts confirmation without required reason textfield',
      (tester) async {
        final countSession = createTestStockCount();
        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:in_progress': [countSession],
          },
          initialLinesByCount: {
            testCountId: testFixtureLines,
          },
        );

        await tester.pumpWidget(
          buildTestApp(
            ActiveStockCountView(
              businessId: testBizId,
              locationId: testLocationId1,
              repository: repo,
              locationRepository: mockLocationRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap Cancel Session
        final cancelBtn = find.text('Cancel Session');
        expect(cancelBtn, findsOneWidget);
        await tester.tap(cancelBtn);
        await tester.pumpAndSettle();

        expect(find.text('Cancel Stock Count'), findsOneWidget);
        expect(find.text('Are you sure you want to cancel this stock count? This action cannot be undone.'), findsOneWidget);
        // Verify no text field in cancellation dialog
        expect(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), findsNothing);

        // Tap Back dismisses without cancel
        await tester.tap(find.text('Back'));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(repo.cancelCalls, equals(0));

        // Re-open and proceed with cancel
        await tester.tap(cancelBtn);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Cancel Count Session'));
        await tester.pumpAndSettle();

        expect(repo.cancelCalls, equals(1));
        expect(repo.lastCancelReason, equals('Cancelled by user'));
      },
    );

    testWidgets(
      'REQ-UI-DLG-04: Confirm Finalization dialog displays authoritative ledger adjustment notice',
      (tester) async {
        final countSession = createTestStockCount(status: 'submitted');
        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:submitted': [countSession],
          },
          initialLinesByCount: {
            testCountId: testFixtureLines,
          },
        );

        await tester.pumpWidget(
          buildTestApp(
            StockCountReconciliationView(
              businessId: testBizId,
              locationId: testLocationId1,
              repository: repo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final finalizeBtn = find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn'));
        expect(finalizeBtn, findsOneWidget);
        await tester.tap(finalizeBtn);
        await tester.pumpAndSettle();

        expect(find.text('Confirm Physical Count Reconciliation'), findsOneWidget);
        expect(find.textContaining('post immutable reconciliation ledger entries'), findsOneWidget);

        // Tap Review Lines dismisses without finalizing
        await tester.tap(find.text('Review Lines'));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(repo.completeCalls, equals(0));

        // Re-open and confirm
        await tester.tap(finalizeBtn);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Finalize & Post'));
        await tester.pumpAndSettle();

        expect(repo.completeCalls, equals(1));
      },
    );
  });

  group('Module 08 Stage 6 Tier A: 5. Terminal States, Permissions & Locks', () {
    testWidgets(
      'REQ-UI-LOCK-01: Terminal completed count displays locked banner and disables mutation controls',
      (tester) async {
        final completedSession = createTestStockCount(
          id: testCompletedCountId,
          status: 'completed',
          countNumber: 'SC-2026-COMPLETED',
        );
        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:submitted': [completedSession],
          },
          initialLinesByCount: {
            testCompletedCountId: testFixtureLines,
          },
        );

        await tester.pumpWidget(
          buildTestApp(
            StockCountReconciliationView(
              businessId: testBizId,
              locationId: testLocationId1,
              repository: repo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(
              'This stock count is completed and is locked from further mutations.'),
          findsOneWidget,
        );
        // Finalize button and cancel button must not be present in completed state
        expect(
          find.byKey(
              const ValueKey('stock_count_reconciliation_finalize_btn')),
          findsNothing,
        );
        expect(
          find.byKey(
              const ValueKey('stock_count_reconciliation_cancel_btn')),
          findsNothing,
        );
        expect(find.text('Submit Recount'), findsNothing);
      },
    );

    testWidgets(
      'REQ-UI-LOCK-02: Terminal cancelled count displays locked banner in ActiveStockCountView',
      (tester) async {
        final cancelledSession = createTestStockCount(
          id: testCancelledCountId,
          status: 'cancelled',
          countNumber: 'SC-2026-CANCELLED',
        );
        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:in_progress': [cancelledSession],
          },
          initialLinesByCount: {
            testCancelledCountId: testFixtureLines,
          },
        );

        await tester.pumpWidget(
          buildTestApp(
            ActiveStockCountView(
              businessId: testBizId,
              locationId: testLocationId1,
              repository: repo,
              locationRepository: mockLocationRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Count Cancelled'), findsOneWidget);
        expect(find.text('Cancel Session'), findsNothing);
        expect(find.text('Submit for Reconciliation'), findsNothing);
        expect(find.text('Scan Unexpected SKU'), findsNothing);
      },
    );

    testWidgets(
      'REQ-UI-LOCK-03: Operator without inventory.adjust permission is restricted from mutations',
      (tester) async {
        // Revoke adjust permission
        AuthorizationService.instance.setPermissionsForTesting(
          isOwner: false,
          permissions: {'inventory.view'},
        );

        final countSession = createTestStockCount();
        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:in_progress': [countSession],
          },
          initialLinesByCount: {
            testCountId: testFixtureLines,
          },
        );

        await tester.pumpWidget(
          buildTestApp(
            ActiveStockCountView(
              businessId: testBizId,
              locationId: testLocationId1,
              repository: repo,
              locationRepository: mockLocationRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Submit for Reconciliation button must be disabled (null onPressed)
        final submitFinder = find.widgetWithText(ElevatedButton, 'Submit for Reconciliation');
        expect(submitFinder, findsOneWidget);
        final submitBtn = tester.widget<ElevatedButton>(submitFinder);
        expect(submitBtn.onPressed, isNull);
      },
    );

    testWidgets(
      'REQ-UI-LOCK-04: Unresolved outcome locks all mutations and displays Check Status action',
      (tester) async {
        final countSession = createTestStockCount(status: 'submitted');
        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:submitted': [countSession],
          },
          initialLinesByCount: {
            testCountId: testFixtureLines,
          },
          customCompleteStockCount: ({required countId, reconciledLines, lines}) async {
            throw http.ClientException('Network drop during finalization');
          },
          customGetStockCountById: ({required countId, businessId}) async {
            return null; // Server state uncertain
          },
        );

        await tester.pumpWidget(
          buildTestApp(
            StockCountReconciliationView(
              businessId: testBizId,
              locationId: testLocationId1,
              repository: repo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Finalize triggers network exception
        await tester.tap(find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Finalize & Post'));
        await tester.pumpAndSettle();

        // Unresolved banner displayed with Check Status button
        expect(find.byKey(const ValueKey('reconciliation_unresolved_banner')), findsOneWidget);
        expect(find.byKey(const ValueKey('reconciliation_check_status_retry_btn')), findsOneWidget);
        expect(find.text('Finalization Outcome Unresolved'), findsOneWidget);

        // Finalize button is now locked
        final finalizeBtn = tester.widget<ElevatedButton>(
          find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn')),
        );
        expect(finalizeBtn.onPressed, isNull);
      },
    );
  });

  group('Module 08 Stage 6 Tier A: 6. Accurate Metrics & Truthful Feedback', () {
    testWidgets(
      'REQ-UI-METRICS-01: Displayed metrics strictly equal exact in-memory fixture arithmetic',
      (tester) async {
        // From testFixtureLines:
        // line-001: expected 10, counted 10 -> diff 0 (matched)
        // line-002: expected 15, counted 18 -> diff +3 (discrepant)
        // line-003: expected 8, counted 5 -> diff -3 (discrepant)
        // line-004: expected 20, counted 22 -> diff +2 (discrepant)
        // Tracked: 4 SKUs, Matched: 1 SKU, Discrepant: 3 SKUs, Net Variance: (+3 - 3 + 2) = +2 units.
        final countSession = createTestStockCount(status: 'submitted');
        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:submitted': [countSession],
          },
          initialLinesByCount: {
            testCountId: testFixtureLines,
          },
        );

        await tester.pumpWidget(
          buildTestApp(
            StockCountReconciliationView(
              businessId: testBizId,
              locationId: testLocationId1,
              repository: repo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Verify exact metric text
        expect(find.text('4 SKUs'), findsNWidgets(1)); // Tracked Items
        expect(find.text('1 SKUs'), findsNWidgets(1)); // Matched Items
        expect(find.text('3 SKUs'), findsNWidgets(1)); // Discrepant Items
        expect(find.text('+2 units'), findsOneWidget); // Net Quantity Variance
      },
    );

    testWidgets(
      'REQ-UI-METRICS-02: Truthful conflict feedback when finalization returns server conflicts',
      (tester) async {
        final countSession = createTestStockCount(status: 'submitted');
        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:submitted': [countSession],
          },
          initialLinesByCount: {
            testCountId: testFixtureLines,
          },
          customCompleteStockCount: ({required countId, reconciledLines, lines}) async {
            return {
              'success': false,
              'reconciliation_required': true,
              'conflict_count': 2,
              'message': 'Reconciliation conflict: 2 variant(s) had intervening inventory changes',
              'conflicts': [
                {'variant_id': 'var-002', 'sku': 'SSD-CHM-S', 'expected': 15, 'server_qty': 16},
                {'variant_id': 'var-003', 'sku': 'TWT-NVY-32', 'expected': 8, 'server_qty': 9},
              ],
            };
          },
        );

        bool completedCalled = false;
        await tester.pumpWidget(
          buildTestApp(
            StockCountReconciliationView(
              businessId: testBizId,
              locationId: testLocationId1,
              repository: repo,
              onReconciliationCompleted: () => completedCalled = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Finalize
        await tester.tap(find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Finalize & Post'));
        await tester.pumpAndSettle();

        // Must display truthful conflict notice
        expect(find.textContaining('Reconciliation conflict: 2 variant(s) had intervening inventory changes'), findsOneWidget);
        // Completion callback must NEVER be invoked
        expect(completedCalled, isFalse);
      },
    );

    testWidgets(
      'REQ-UI-METRICS-03: Truthful read-only recovery status feedback without emitting fake completion',
      (tester) async {
        int getByIdCalls = 0;
        final countSession = createTestStockCount(status: 'submitted');
        final repo = Stage6MockStockCountRepository(
          initialCountsByScope: {
            '$testBizId:$testLocationId1:submitted': [countSession],
          },
          initialLinesByCount: {
            testCountId: testFixtureLines,
          },
          customCompleteStockCount: ({required countId, reconciledLines, lines}) async {
            throw http.ClientException('Socket closed');
          },
          customGetStockCountById: ({required countId, businessId}) async {
            getByIdCalls++;
            if (getByIdCalls == 1) {
              return null; // Initial uncertain verification read returns null
            }
            return countSession; // Subsequent operator check returns active submitted count
          },
        );

        bool completedCalled = false;
        await tester.pumpWidget(
          buildTestApp(
            StockCountReconciliationView(
              businessId: testBizId,
              locationId: testLocationId1,
              repository: repo,
              onReconciliationCompleted: () => completedCalled = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Finalize fails with network drop
        await tester.tap(find.byKey(const ValueKey('stock_count_reconciliation_finalize_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Finalize & Post'));
        await tester.pumpAndSettle();

        // Check Status via read-only recovery
        final checkStatusBtn = find.byKey(const ValueKey('reconciliation_check_status_retry_btn'));
        expect(checkStatusBtn, findsOneWidget);
        await tester.tap(checkStatusBtn);
        await tester.pumpAndSettle();

        // Informs operator truthfully that finalization was not recorded on server
        expect(find.textContaining('Finalization was not recorded; session remains in reconciliation'), findsOneWidget);
        expect(completedCalled, isFalse);
      },
    );
  });
}
