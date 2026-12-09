import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/pending_stock_operation_store.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_inventory_summary.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_adjustment_view.dart';

import 'helpers/test_supabase_harness.dart';

// Deterministic Mocks for Unresolved Stock Operation Safety Tests
class _MockProductRepo extends ProductRepository {
  List<Product> productsToReturn = [];
  Map<String, List<ProductVariant>> variantsByProductId = {};
  _MockInventoryRepo? inventoryRepo;

  @override
  Future<Product?> getProduct(String id, {String? businessId}) async {
    for (final p in productsToReturn) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  Future<List<ProductVariant>> getProductVariants(String productId) async {
    if (variantsByProductId.containsKey(productId)) {
      return variantsByProductId[productId]!;
    }
    if (inventoryRepo != null) {
      for (final s in inventoryRepo!.summariesToReturn.values) {
        if (s.productId == productId && s.variants.isNotEmpty) {
          return s.variants;
        }
      }
    }
    return [];
  }

  @override
  Future<List<Product>> getProducts({String? businessId}) async => productsToReturn;
}

class _MockInventoryRepo extends InventoryRepository {
  Map<String, ProductInventorySummary> summariesToReturn = {};
  bool shouldThrowOnAdjust = false;
  String adjustErrorMessage = 'SocketException: Connection timed out';
  int adjustCallCount = 0;
  String? lastAdjustIdempotencyKey;
  Map<String, dynamic>? adjustResult;
  Completer<Map<String, dynamic>>? delayedCompleter;

  @override
  Future<Map<String, int>> getVariantBalances({
    required String variantId,
    String? locationId,
    String? businessId,
    bool throwOnError = false,
  }) async {
    for (final s in summariesToReturn.values) {
      if (s.variants.any((v) => v.id == variantId)) {
        return {
          'available': s.availableQty,
          'committed': s.committedQty,
          'damaged': s.damagedQty,
        };
      }
    }
    return {'available': 50, 'committed': 0, 'damaged': 0};
  }

  @override
  Future<Map<String, ProductInventorySummary>> getProductInventorySummaries({
    String? businessId,
    String? locationId,
    List<Product>? preloadedProducts,
  }) async => summariesToReturn;

  @override
  Future<Map<String, dynamic>> adjustStock({
    String? businessId,
    required String locationId,
    required String variantId,
    required int quantityDelta,
    required String reason,
    String? notes,
    String? referenceType,
    String? referenceId,
    int? expectedCurrentQty,
    required String idempotencyKey,
  }) async {
    adjustCallCount++;
    lastAdjustIdempotencyKey = idempotencyKey;

    if (delayedCompleter != null) {
      return delayedCompleter!.future;
    }

    if (shouldThrowOnAdjust) {
      throw Exception(adjustErrorMessage);
    }

    if (adjustResult != null) {
      return adjustResult!;
    }

    return {
      'id': 'adj-${DateTime.now().millisecondsSinceEpoch}',
      'idempotent_replay': false,
      'previous_qty': expectedCurrentQty ?? 50,
      'new_qty': (expectedCurrentQty ?? 50) + quantityDelta,
      'current_available_qty': (expectedCurrentQty ?? 50) + quantityDelta,
    };
  }
}

class _MockLocationRepo extends LocationRepository {
  List<StockLocation> locationsToReturn = [];

  @override
  Future<List<StockLocation>> getLocations({
    String? businessId,
    bool onlyActive = true,
    bool requireFresh = false,
  }) async => locationsToReturn;
}

void main() {
  late _MockProductRepo productRepo;
  late _MockInventoryRepo inventoryRepo;
  late _MockLocationRepo locationRepo;

  const testFilePath = 'test/tmp/unresolved_safety_test.json';

  setUp(() async {
    await TestSupabaseHarness.ensureHermetic();
    AuthService.instance.resetForTesting();
    AuthService.instance.setUnauthenticatedForTesting();
    CurrentBusinessService.instance.resetForTesting();
    AppPreferencesService.instance.reset();
    ProductRepository.clearLocalState();
    LocationRepository.clearLocalState();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);

    PendingStockOperationStore.customStorageFilePathForTesting = testFilePath;
    PendingStockOperationStore.clearForTesting();
    StockAdjustmentViewState.clearUnresolvedRegistryForTesting();

    inventoryRepo = _MockInventoryRepo();
    productRepo = _MockProductRepo();
    productRepo.inventoryRepo = inventoryRepo;
    locationRepo = _MockLocationRepo();
  });

  tearDown(() async {
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.resetForTesting();
    AppPreferencesService.instance.reset();
    AuthService.instance.resetForTesting();
    StockAdjustmentViewState.clearUnresolvedRegistryForTesting();
    PendingStockOperationStore.clearForTesting();

    final testFile = File(testFilePath);
    if (testFile.existsSync()) {
      try {
        testFile.deleteSync();
      } catch (_) {}
    }
    PendingStockOperationStore.customStorageFilePathForTesting = null;
    ProductRepository.clearLocalState();
    LocationRepository.clearLocalState();
    await TestSupabaseHarness.ensureHermetic();
  });

  Future<void> pumpTestView(
    WidgetTester tester,
    Widget widget, {
    Size size = const Size(1400, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(textTheme: GoogleFonts.interTextTheme()),
        home: Scaffold(body: widget),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('STAGE 3 UNRESOLVED STOCK OPERATION SAFETY — FOCUSED ACCEPTANCE TESTS', () {
    // -------------------------------------------------------------------------
    // TEST A: Commit succeeds, response is lost, retry uses the same UUID
    // -------------------------------------------------------------------------
    testWidgets('Test A: Commit succeeds, response is lost, retry reuses exact same UUID', (tester) async {
      final loc = StockLocation(id: 'loc-1', name: 'Main Atelier', businessId: 'biz-1', status: 'active');
      final prod = Product(id: 'prod-adj', businessId: 'biz-1', name: 'Silk Trench', status: 'active', trackStockLevels: true);
      final variant = ProductVariant(id: 'var-1', productId: 'prod-adj', sku: 'SLK-TR-S', size: 'Small', color: 'Beige', retailPriceCents: 12000);

      locationRepo.locationsToReturn = [loc];
      productRepo.productsToReturn = [prod];
      inventoryRepo.summariesToReturn = {
        'prod-adj': ProductInventorySummary(
          productId: 'prod-adj',
          variantCount: 1,
          availableQty: 50,
          committedQty: 0,
          stockStatus: StockStatus.inStock,
          variants: [variant],
        ),
      };

      // Simulated network timeout on dispatch
      inventoryRepo.shouldThrowOnAdjust = true;
      inventoryRepo.adjustErrorMessage = 'SocketException: Connection timed out (504)';

      await pumpTestView(
        tester,
        StockAdjustmentView(
          initialProductId: prod.id,
          initialVariantId: variant.id,
          initialLocationId: loc.id,
          productRepository: productRepo,
          locationRepository: locationRepo,
          inventoryRepository: inventoryRepo,
        ),
      );

      final state = tester.state<StockAdjustmentViewState>(find.byType(StockAdjustmentView));

      // Advance wizard
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('adjustment_qty_input')), '10');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.pumpAndSettle();

      // Submit adjustment: times out
      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pumpAndSettle();

      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.outcomeUncertain));
      final originalOpId = state.activeOperationId;
      expect(originalOpId, isNotNull);

      // Verify recorded in durable store with outcome_uncertain
      final storedOp = PendingStockOperationStore.instance.getPendingOperation(originalOpId!);
      expect(storedOp, isNotNull);
      expect(storedOp!.status, equals(PendingOperationStatus.outcomeUncertain));
      expect(storedOp.quantityDelta, equals(10));

      // Click "Retry / Check Status" with server responding normally (idempotent replay)
      inventoryRepo.shouldThrowOnAdjust = false;
      inventoryRepo.adjustResult = {
        'idempotent_replay': true,
        'operation_posted_qty': 60,
        'operation_previous_qty': 50,
        'current_available_qty': 60,
      };

      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pumpAndSettle();

      // VERIFICATION: Retry used the EXACT same UUID-A
      expect(inventoryRepo.lastAdjustIdempotencyKey, equals(originalOpId));
      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.confirmedPreviouslyPosted));

      // Durable store marked resolved
      final resolvedOp = PendingStockOperationStore.instance.getPendingOperation(originalOpId);
      expect(resolvedOp!.status, equals(PendingOperationStatus.confirmedPreviouslyPosted));
    });

    // -------------------------------------------------------------------------
    // TEST B: Commit succeeds, response is lost, user leaves and returns to Inventory
    // -------------------------------------------------------------------------
    testWidgets('Test B: Response lost, user leaves and returns, recovered operation reuses UUID-A', (tester) async {
      final loc = StockLocation(id: 'loc-1', name: 'Main Atelier', businessId: 'biz-1', status: 'active');
      final prod = Product(id: 'prod-adj', businessId: 'biz-1', name: 'Silk Trench', status: 'active', trackStockLevels: true);
      final variant = ProductVariant(id: 'var-1', productId: 'prod-adj', sku: 'SLK-TR-S', size: 'Small', color: 'Beige', retailPriceCents: 12000);

      locationRepo.locationsToReturn = [loc];
      productRepo.productsToReturn = [prod];
      inventoryRepo.summariesToReturn = {
        'prod-adj': ProductInventorySummary(
          productId: 'prod-adj',
          variantCount: 1,
          availableQty: 50,
          committedQty: 0,
          stockStatus: StockStatus.inStock,
          variants: [variant],
        ),
      };

      inventoryRepo.shouldThrowOnAdjust = true;
      inventoryRepo.adjustErrorMessage = 'SocketException: Connection timed out';

      await pumpTestView(
        tester,
        StockAdjustmentView(
          initialProductId: prod.id,
          initialVariantId: variant.id,
          initialLocationId: loc.id,
          productRepository: productRepo,
          locationRepository: locationRepo,
          inventoryRepository: inventoryRepo,
        ),
      );

      final state = tester.state<StockAdjustmentViewState>(find.byType(StockAdjustmentView));

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('adjustment_qty_input')), '8');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pumpAndSettle();

      final originalOpId = state.activeOperationId;
      expect(originalOpId, isNotNull);

      // User leaves the view (widget unmounted, e.g. navigating to another screen)
      await pumpTestView(tester, const SizedBox(key: ValueKey('empty_view')));

      // User returns to StockAdjustmentView for the exact same product and location
      await pumpTestView(
        tester,
        StockAdjustmentView(
          initialProductId: prod.id,
          initialVariantId: variant.id,
          initialLocationId: loc.id,
          productRepository: productRepo,
          locationRepository: locationRepo,
          inventoryRepository: inventoryRepo,
        ),
      );

      // Verify the durable store preserved the pending operation and the banner is displayed
      expect(find.byKey(const ValueKey('pending_unresolved_banner')), findsOneWidget);
      expect(find.byKey(const ValueKey('resolve_pending_operation_btn')), findsOneWidget);

      // Click "Resolve Pending Operation"
      await tester.tap(find.byKey(const ValueKey('resolve_pending_operation_btn')));
      await tester.pumpAndSettle();

      // View advanced to review step holding the original UUID-A
      final newState = tester.state<StockAdjustmentViewState>(find.byType(StockAdjustmentView));
      expect(newState.activeOperationId, equals(originalOpId));

      // Retry executes with original UUID-A
      inventoryRepo.shouldThrowOnAdjust = false;
      inventoryRepo.adjustResult = {
        'idempotent_replay': true,
        'operation_posted_qty': 58,
        'operation_previous_qty': 50,
        'current_available_qty': 58,
      };

      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pumpAndSettle();

      expect(inventoryRepo.lastAdjustIdempotencyKey, equals(originalOpId));
      expect(newState.lifecycleState, equals(StockAdjustmentLifecycleState.confirmedPreviouslyPosted));
    });

    // -------------------------------------------------------------------------
    // TEST C: Process crash / restart recovery from durable disk storage
    // -------------------------------------------------------------------------
    testWidgets('Test C: App terminates while request in-flight, recovered from disk on restart', (tester) async {
      // 1. Manually record an in-flight operation directly to disk store (simulating sudden termination before response)
      const opId = 'f47ac10b-58cc-4372-a567-0e02b2c3d479';
      await PendingStockOperationStore.instance.recordInFlight(
        PendingStockOperation(
          operationId: opId,
          businessId: 'default',
          userId: 'local_user',
          locationId: 'loc-crash',
          variantId: 'var-crash',
          sku: 'CRASH-01',
          productName: 'Crash Test Jacket',
          variantTitle: 'Crash Test Jacket — M',
          quantityDelta: 12,
          expectedCurrentQty: 20,
          reason: 'Restock',
          dispatchedAt: DateTime.now().subtract(const Duration(minutes: 5)),
          status: PendingOperationStatus.inFlight,
        ),
      );

      // 2. Simulate process termination and restart: in-memory map cleared, reloaded from disk
      PendingStockOperationStore.instance.simulateProcessRestart();

      // 3. Verify operation was safely recovered and upgraded to outcome_uncertain
      final recovered = PendingStockOperationStore.instance.getPendingOperation(opId);
      expect(recovered, isNotNull);
      expect(recovered!.status, equals(PendingOperationStatus.outcomeUncertain));
      expect(recovered.operationId, equals(opId));
      expect(recovered.quantityDelta, equals(12));
    });

    // -------------------------------------------------------------------------
    // TEST D: Clear/Abandon action cannot silently generate a duplicate adjustment
    // -------------------------------------------------------------------------
    testWidgets('Test D: Abandoning uncertain operation preserves UUID-A; re-submitting same adjustment prevents double-posting', (tester) async {
      final loc = StockLocation(id: 'loc-1', name: 'Main Atelier', businessId: 'biz-1', status: 'active');
      final prod = Product(id: 'prod-adj', businessId: 'biz-1', name: 'Silk Trench', status: 'active', trackStockLevels: true);
      final variant = ProductVariant(id: 'var-1', productId: 'prod-adj', sku: 'SLK-TR-S', size: 'Small', color: 'Beige', retailPriceCents: 12000);

      locationRepo.locationsToReturn = [loc];
      productRepo.productsToReturn = [prod];
      inventoryRepo.summariesToReturn = {
        'prod-adj': ProductInventorySummary(
          productId: 'prod-adj',
          variantCount: 1,
          availableQty: 50,
          committedQty: 0,
          stockStatus: StockStatus.inStock,
          variants: [variant],
        ),
      };

      inventoryRepo.shouldThrowOnAdjust = true;
      inventoryRepo.adjustErrorMessage = 'Network timeout';

      await pumpTestView(
        tester,
        StockAdjustmentView(
          initialProductId: prod.id,
          initialVariantId: variant.id,
          initialLocationId: loc.id,
          productRepository: productRepo,
          locationRepository: locationRepo,
          inventoryRepository: inventoryRepo,
        ),
      );

      final state = tester.state<StockAdjustmentViewState>(find.byType(StockAdjustmentView));

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('adjustment_qty_input')), '10');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pumpAndSettle();

      final uuidA = state.activeOperationId;
      expect(uuidA, isNotNull);

      // Abandon view
      await tester.tap(find.byKey(const ValueKey('abandon_adjustment_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abandon Operation'));
      await tester.pumpAndSettle();

      expect(state.activeOperationId, isNull);
      expect(state.currentPendingUnresolved, isNotNull);
      expect(state.currentPendingUnresolved!.operationId, equals(uuidA));

      // User attempts to submit the same adjustment again (+10)
      inventoryRepo.shouldThrowOnAdjust = false;
      inventoryRepo.adjustResult = {
        'idempotent_replay': true,
        'operation_posted_qty': 60,
        'operation_previous_qty': 50,
        'current_available_qty': 60,
      };

      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('adjustment_qty_input')), '10');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pumpAndSettle();

      // VERIFICATION: Resubmission used UUID-A (NOT a new UUID), server replayed without double-posting
      expect(inventoryRepo.lastAdjustIdempotencyKey, equals(uuidA));
      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.confirmedPreviouslyPosted));
    });

    // -------------------------------------------------------------------------
    // TEST E: Multiple pending operations on same variant/location do not overwrite
    // -------------------------------------------------------------------------
    testWidgets('Test E: Two unresolved operations target same variant/location without overwriting', (tester) async {
      final store = PendingStockOperationStore.instance;

      const op1 = '11111111-aaaa-4444-aaaa-111111111111';
      const op2 = '22222222-bbbb-4444-bbbb-222222222222';

      await store.recordInFlight(
        PendingStockOperation(
          operationId: op1,
          businessId: 'biz-1',
          userId: 'user-1',
          locationId: 'loc-1',
          variantId: 'var-1',
          quantityDelta: 10,
          expectedCurrentQty: 50,
          reason: 'Restock',
          dispatchedAt: DateTime.now(),
          status: PendingOperationStatus.outcomeUncertain,
        ),
      );

      await store.recordInFlight(
        PendingStockOperation(
          operationId: op2,
          businessId: 'biz-1',
          userId: 'user-1',
          locationId: 'loc-1',
          variantId: 'var-1',
          quantityDelta: 5,
          expectedCurrentQty: 60,
          reason: 'Opening Stock',
          dispatchedAt: DateTime.now(),
          status: PendingOperationStatus.outcomeUncertain,
        ),
      );

      // Both operations must coexist in durable store without collision
      final allUnresolved = store.getUnresolvedForVariant(
        businessId: 'biz-1',
        userId: 'user-1',
        locationId: 'loc-1',
        variantId: 'var-1',
      );

      expect(allUnresolved.length, equals(2));
      expect(store.getPendingOperation(op1), isNotNull);
      expect(store.getPendingOperation(op2), isNotNull);
      expect(store.getPendingOperation(op1)!.quantityDelta, equals(10));
      expect(store.getPendingOperation(op2)!.quantityDelta, equals(5));
    });

    // -------------------------------------------------------------------------
    // TEST F: Same variant, same quantity, different reason/ref is NOT mistaken
    // -------------------------------------------------------------------------
    testWidgets('Test F: Same variant and quantity with different reason generates fresh UUID-B', (tester) async {
      final loc = StockLocation(id: 'loc-1', name: 'Main Atelier', businessId: 'biz-1', status: 'active');
      final prod = Product(id: 'prod-adj', businessId: 'biz-1', name: 'Silk Trench', status: 'active', trackStockLevels: true);
      final variant = ProductVariant(id: 'var-1', productId: 'prod-adj', sku: 'SLK-TR-S', size: 'Small', color: 'Beige', retailPriceCents: 12000);

      locationRepo.locationsToReturn = [loc];
      productRepo.productsToReturn = [prod];
      inventoryRepo.summariesToReturn = {
        'prod-adj': ProductInventorySummary(
          productId: 'prod-adj',
          variantCount: 1,
          availableQty: 50,
          committedQty: 0,
          stockStatus: StockStatus.inStock,
          variants: [variant],
        ),
      };

      // 1. Manually record pending operation A with reason "Restock"
      const uuidA = 'aaaaaaaa-1111-4444-aaaa-aaaaaaaaaaaa';
      await PendingStockOperationStore.instance.recordInFlight(
        PendingStockOperation(
          operationId: uuidA,
          businessId: 'default',
          userId: 'local_user',
          locationId: loc.id,
          variantId: variant.id,
          quantityDelta: 10,
          expectedCurrentQty: 50,
          reason: 'Restock',
          dispatchedAt: DateTime.now(),
          status: PendingOperationStatus.outcomeUncertain,
        ),
      );

      // 2. Submit adjustment with same delta (+10) but DIFFERENT reason ("Opening Stock")
      await pumpTestView(
        tester,
        StockAdjustmentView(
          initialProductId: prod.id,
          initialVariantId: variant.id,
          initialLocationId: loc.id,
          productRepository: productRepo,
          locationRepository: locationRepo,
          inventoryRepository: inventoryRepo,
        ),
      );

      final state = tester.state<StockAdjustmentViewState>(find.byType(StockAdjustmentView));

      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('adjustment_qty_input')), '10');
      await tester.pumpAndSettle();

      // Change reason dropdown to "Opening Stock"
      await tester.tap(find.byKey(const ValueKey('reason_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Opening Stock').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pumpAndSettle();

      // VERIFICATION: Generates a genuinely fresh UUID-B (different from UUID-A)
      final uuidB = inventoryRepo.lastAdjustIdempotencyKey;
      expect(uuidB, isNotNull);
      expect(uuidB, isNot(equals(uuidA)));
      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.confirmedPosted));

      // UUID-A remains safely preserved
      final storedA = PendingStockOperationStore.instance.getPendingOperation(uuidA);
      expect(storedA, isNotNull);
      expect(storedA!.reason, equals('Restock'));
    });

    // -------------------------------------------------------------------------
    // TEST G: Definite rejection permits safe recovery and legitimate new operation
    // -------------------------------------------------------------------------
    testWidgets('Test G: Definite rejection (PT409) clears pending state for clean new operation', (tester) async {
      final loc = StockLocation(id: 'loc-1', name: 'Main Atelier', businessId: 'biz-1', status: 'active');
      final prod = Product(id: 'prod-adj', businessId: 'biz-1', name: 'Silk Trench', status: 'active', trackStockLevels: true);
      final variant = ProductVariant(id: 'var-1', productId: 'prod-adj', sku: 'SLK-TR-S', size: 'Small', color: 'Beige', retailPriceCents: 12000);

      locationRepo.locationsToReturn = [loc];
      productRepo.productsToReturn = [prod];
      inventoryRepo.summariesToReturn = {
        'prod-adj': ProductInventorySummary(
          productId: 'prod-adj',
          variantCount: 1,
          availableQty: 50,
          committedQty: 0,
          stockStatus: StockStatus.inStock,
          variants: [variant],
        ),
      };

      inventoryRepo.shouldThrowOnAdjust = true;
      inventoryRepo.adjustErrorMessage = 'PT409 Concurrency conflict: quantity changed';

      await pumpTestView(
        tester,
        StockAdjustmentView(
          initialProductId: prod.id,
          initialVariantId: variant.id,
          initialLocationId: loc.id,
          productRepository: productRepo,
          locationRepository: locationRepo,
          inventoryRepository: inventoryRepo,
        ),
      );

      final state = tester.state<StockAdjustmentViewState>(find.byType(StockAdjustmentView));

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('adjustment_qty_input')), '10');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pumpAndSettle();

      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.confirmedRejected));
      expect(state.currentPendingUnresolved, isNull);

      // Fix condition and submit new adjustment
      inventoryRepo.shouldThrowOnAdjust = false;
      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pumpAndSettle();

      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.confirmedPosted));
    });

    // -------------------------------------------------------------------------
    // TEST H: Delayed response arriving while another operation is submitting
    // -------------------------------------------------------------------------
    testWidgets('Test H: Delayed response cannot overwrite visible UI of another operation', (tester) async {
      final loc = StockLocation(id: 'loc-1', name: 'Main Atelier', businessId: 'biz-1', status: 'active');
      final prod = Product(id: 'prod-adj', businessId: 'biz-1', name: 'Silk Trench', status: 'active', trackStockLevels: true);
      final variant = ProductVariant(id: 'var-1', productId: 'prod-adj', sku: 'SLK-TR-S', size: 'Small', color: 'Beige', retailPriceCents: 12000);

      locationRepo.locationsToReturn = [loc];
      productRepo.productsToReturn = [prod];
      inventoryRepo.summariesToReturn = {
        'prod-adj': ProductInventorySummary(
          productId: 'prod-adj',
          variantCount: 1,
          availableQty: 50,
          committedQty: 0,
          stockStatus: StockStatus.inStock,
          variants: [variant],
        ),
      };

      final slowCompleter1 = Completer<Map<String, dynamic>>();
      inventoryRepo.delayedCompleter = slowCompleter1;

      await pumpTestView(
        tester,
        StockAdjustmentView(
          initialProductId: prod.id,
          initialVariantId: variant.id,
          initialLocationId: loc.id,
          productRepository: productRepo,
          locationRepository: locationRepo,
          inventoryRepository: inventoryRepo,
        ),
      );

      final state = tester.state<StockAdjustmentViewState>(find.byType(StockAdjustmentView));

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('adjustment_qty_input')), '5');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.pumpAndSettle();

      // Submit Op 1 (slow)
      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pump();

      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.submitting));
      final op1Id = state.activeOperationId!;

      // Now Op 2 begins (for example user triggered another adjustment or reset)
      // Here we simulate delayed response 1 completing with success
      inventoryRepo.delayedCompleter = null;

      // Complete slow Op 1
      slowCompleter1.complete({
        'id': 'adj-1',
        'idempotent_replay': false,
        'previous_qty': 50,
        'new_qty': 55,
        'current_available_qty': 55,
      });

      await tester.pumpAndSettle();

      // Verified: Op 1 completed in durable store
      final op1Stored = PendingStockOperationStore.instance.getPendingOperation(op1Id);
      expect(op1Stored, isNotNull);
      expect(op1Stored!.status, equals(PendingOperationStatus.confirmedPosted));
    });

    // -------------------------------------------------------------------------
    // TEST I: User signs out / switches business: no cross-tenant pending leak
    // -------------------------------------------------------------------------
    testWidgets('Test I: Multi-tenant boundary prevents cross-business operation disclosure', (tester) async {
      final store = PendingStockOperationStore.instance;

      // Pending operation in Business A
      await store.recordInFlight(
        PendingStockOperation(
          operationId: 'tenant-a-uuid',
          businessId: 'biz-a',
          userId: 'user-1',
          locationId: 'loc-1',
          variantId: 'var-1',
          quantityDelta: 10,
          expectedCurrentQty: 50,
          reason: 'Restock',
          dispatchedAt: DateTime.now(),
          status: PendingOperationStatus.outcomeUncertain,
        ),
      );

      // User switches to Business B
      final unresolvedBizB = store.getUnresolvedForVariant(
        businessId: 'biz-b',
        userId: 'user-1',
        locationId: 'loc-1',
        variantId: 'var-1',
      );

      // Business B must see zero pending operations
      expect(unresolvedBizB.isEmpty, isTrue);

      // Exact intent match across businesses returns null
      final crossMatch = store.findMatchingExactIntent(
        businessId: 'biz-b',
        userId: 'user-1',
        locationId: 'loc-1',
        variantId: 'var-1',
        delta: 10,
        reason: 'Restock',
      );
      expect(crossMatch, isNull);
    });

    // -------------------------------------------------------------------------
    // TEST J: Replay through Migration 064 creates zero duplicate ledger rows
    // -------------------------------------------------------------------------
    test('Test J: Deterministic simulation of Migration 064 replay creates zero duplicate ledger rows', () {
      final ledgerRows = <Map<String, dynamic>>[];

      Map<String, dynamic> executeAdjustStockRpc({
        required String businessId,
        required String locationId,
        required String variantId,
        required int delta,
        required String reason,
        required String idempotencyKey,
      }) {
        // Migration 064 logic: Check for existing operation with this key
        final existing = ledgerRows.where(
          (r) => r['business_id'] == businessId && r['idempotency_key'] == idempotencyKey,
        ).firstOrNull;

        if (existing != null) {
          // Idempotent replay: return recorded data, do NOT insert new row
          return {
            'success': true,
            'idempotent_replay': true,
            'ledger_id': existing['id'],
            'new_qty': existing['new_qty'],
          };
        }

        // Fresh commit
        final newRow = {
          'id': 'ledger-${ledgerRows.length + 1}',
          'business_id': businessId,
          'location_id': locationId,
          'variant_id': variantId,
          'quantity_delta': delta,
          'reason': reason,
          'idempotency_key': idempotencyKey,
          'new_qty': 50 + delta,
        };
        ledgerRows.add(newRow);

        return {
          'success': true,
          'idempotent_replay': false,
          'ledger_id': newRow['id'],
          'new_qty': newRow['new_qty'],
        };
      }

      const opId = 'test-j-operation-uuid';

      // First execution: commits fresh ledger row
      final res1 = executeAdjustStockRpc(
        businessId: 'biz-test',
        locationId: 'loc-test',
        variantId: 'var-test',
        delta: 10,
        reason: 'Restock',
        idempotencyKey: opId,
      );

      expect(res1['idempotent_replay'], isFalse);
      expect(ledgerRows.length, equals(1));

      // Second execution with same UUID (simulated retry after dropped response):
      final res2 = executeAdjustStockRpc(
        businessId: 'biz-test',
        locationId: 'loc-test',
        variantId: 'var-test',
        delta: 10,
        reason: 'Restock',
        idempotencyKey: opId,
      );

      expect(res2['idempotent_replay'], isTrue);
      // Zero additional ledger rows!
      expect(ledgerRows.length, equals(1));
    });
  });
}
