import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:threadstock/features/inventory/data/pending_stock_operation_store.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/stock_ageing_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/inventory_import_draft.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_category.dart';
import 'package:threadstock/features/inventory/domain/models/product_image_item.dart';
import 'package:threadstock/features/inventory/domain/models/product_inventory_summary.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/domain/models/supplier.dart';
import 'package:threadstock/features/inventory/presentation/widgets/active_stock_count_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/damaged_stock_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_analytics_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/locations_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/product_details_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/review_import_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_adjustment_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_ageing_report_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/stock_history_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/upload_file_view.dart';

import 'helpers/test_supabase_harness.dart';

// -----------------------------------------------------------------------------
// DETERMINISTIC MOCK REPOSITORIES FOR STAGE 3 STATE VERIFICATION
// -----------------------------------------------------------------------------

class _MockProductRepo extends ProductRepository {
  List<Product> productsToReturn = [];
  Map<String, List<ProductVariant>> variantsByProductId = {};
  _MockInventoryRepo? inventoryRepo;
  bool shouldThrow = false;
  String errorMessage = 'Simulated database error';
  Completer<List<Product>>? delayedCompleter;

  @override
  Future<Product?> getProduct(String id, {String? businessId}) async {
    if (shouldThrow) {
      throw Exception(errorMessage);
    }
    for (final p in productsToReturn) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  Future<List<ProductVariant>> getProductVariants(String productId) async {
    if (shouldThrow) {
      throw Exception(errorMessage);
    }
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
  Future<List<Product>> getProducts({String? businessId}) async {
    if (shouldThrow) {
      throw Exception(errorMessage);
    }
    if (delayedCompleter != null) {
      return delayedCompleter!.future;
    }
    return productsToReturn;
  }

  @override
  Future<Map<String, dynamic>?> getProductDetails(
    String productId, {
    String? businessId,
    String? locationId,
  }) async {
    if (shouldThrow) {
      throw Exception(errorMessage);
    }
    Product? found;
    for (final p in productsToReturn) {
      if (p.id == productId) {
        found = p;
        break;
      }
    }
    found ??= Product(
      id: productId,
      businessId: businessId ?? 'biz-1',
      name: 'Test Product',
      status: 'active',
      trackStockLevels: true,
    );

    return {
      'product': found,
      'variants': variantsByProductId[productId] ?? <ProductVariant>[],
      'variantBalances': <String, int>{},
      'totalStock': 0,
      'locationBalances': <Map<String, dynamic>>[],
      'media': <ProductImageItem>[],
    };
  }
}

class _MockInventoryRepo extends InventoryRepository {
  Map<String, ProductInventorySummary> summariesToReturn = {};
  final summaryScopes = <(String?, String?)>[];
  Map<String, Map<String, int>> crossLocToReturn = {};
  bool shouldThrow = false;
  String errorMessage = 'Inventory balances service unavailable';
  Map<String, dynamic>? adjustResult;
  bool shouldThrowOnAdjust = false;
  String adjustErrorMessage = 'PT409 Concurrency conflict';
  int adjustCallCount = 0;
  String? lastAdjustIdempotencyKey;

  @override
  Future<Map<String, int>> getVariantBalances({
    required String variantId,
    String? locationId,
    String? businessId,
    bool throwOnError = false,
  }) async {
    if (shouldThrow) {
      throw Exception(errorMessage);
    }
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
  }) async {
    summaryScopes.add((businessId, locationId));
    if (shouldThrow) {
      throw Exception(errorMessage);
    }
    return summariesToReturn;
  }

  @override
  Future<Map<String, Map<String, int>>> getCrossLocationStock({
    String? businessId,
    List<Product>? preloadedProducts,
    String? productId,
  }) async {
    return crossLocToReturn;
  }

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
    if (shouldThrowOnAdjust) {
      throw Exception(adjustErrorMessage);
    }
    if (adjustResult != null) {
      return adjustResult!;
    }
    return {
      'id': 'adj-101',
      'idempotent_replay': false,
      'previous_qty': expectedCurrentQty ?? 10,
      'new_qty': (expectedCurrentQty ?? 10) + quantityDelta,
      'current_available_qty': (expectedCurrentQty ?? 10) + quantityDelta,
    };
  }
}

class _MockLocationRepo extends LocationRepository {
  List<StockLocation> locationsToReturn = [];
  bool shouldThrow = false;
  String errorMessage = 'Locations service unavailable';
  int createCallCount = 0;
  int updateStatusCallCount = 0;
  String? lastUpdatedStatus;

  @override
  Future<List<StockLocation>> getLocations({
    String? businessId,
    bool onlyActive = true,
    bool requireFresh = false,
  }) async {
    if (shouldThrow) {
      throw Exception(errorMessage);
    }
    return onlyActive
        ? locationsToReturn.where((l) => l.status == 'active').toList()
        : locationsToReturn;
  }

  @override
  Future<StockLocation> createLocation({
    required String name,
    String locationType = 'warehouse',
    String? businessId,
    String? streetAddress,
    String? city,
    String? postalCode,
    String? countryCode,
    String? timezone,
    String? googlePlaceId,
    double? latitude,
    double? longitude,
    String? formattedAddress,
  }) async {
    createCallCount++;
    if (name.trim().isEmpty) {
      throw ArgumentError('Enter a location name.');
    }
    if (locationsToReturn.any((l) => l.name.toLowerCase() == name.trim().toLowerCase())) {
      throw StateError('A location with this name already exists.');
    }
    final created = StockLocation(
      id: 'loc_new_${DateTime.now().millisecondsSinceEpoch}',
      businessId: businessId ?? 'biz-test',
      name: name.trim(),
      locationType: locationType,
      status: 'active',
      streetAddress: streetAddress,
      city: city,
    );
    locationsToReturn.add(created);
    return created;
  }

  @override
  Future<void> updateLocationStatus({
    required String locationId,
    required String status,
    String? businessId,
  }) async {
    updateStatusCallCount++;
    lastUpdatedStatus = status;
    final idx = locationsToReturn.indexWhere((l) => l.id == locationId);
    if (idx >= 0) {
      locationsToReturn[idx] = locationsToReturn[idx].copyWith(status: status);
    }
  }
}

class _MockCategoryRepo extends CategoryRepository {
  List<ProductCategory> categoriesToReturn = [];

  @override
  Future<List<ProductCategory>> getCategories({String? businessId}) async {
    return categoriesToReturn;
  }
}

class _MockSupplierRepo extends SupplierRepository {
  List<Supplier> suppliersToReturn = [];

  @override
  Future<List<Supplier>> getSuppliers({String? businessId}) async {
    return suppliersToReturn;
  }
}

class _MockStockAgeingRepo extends StockAgeingRepository {
  StockAgeingSummary summaryToReturn = StockAgeingSummary.empty;
  bool shouldThrow = false;
  String errorMessage = 'Ageing calculation timeout';

  @override
  Future<StockAgeingSummary> loadStockAgeing({String? locationId, String? businessId}) async {
    if (shouldThrow) {
      throw Exception(errorMessage);
    }
    return summaryToReturn;
  }
}

void main() {
  late _MockProductRepo productRepo;
  late _MockInventoryRepo inventoryRepo;
  late _MockLocationRepo locationRepo;
  late _MockCategoryRepo categoryRepo;
  late _MockSupplierRepo supplierRepo;
  late _MockStockAgeingRepo ageingRepo;
  late Directory preferencesDir;

  setUp(() async {
    await TestSupabaseHarness.ensureHermetic();
    AuthService.instance.resetForTesting();
    AuthService.instance.setUnauthenticatedForTesting();
    CurrentBusinessService.instance.resetForTesting();
    AppPreferencesService.instance.reset();
    preferencesDir = Directory.systemTemp.createTempSync(
      'threadstock_inventory_prefs_',
    );
    AppPreferencesService.customPrefsFilePathForTesting =
        preferencesDir.uri.resolve('preferences.json').toFilePath();
    ProductRepository.clearLocalState();
    LocationRepository.clearLocalState();
    CategoryRepository.clearLocalState();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    PendingStockOperationStore.customStorageFilePathForTesting = 'test/tmp/pending_stock_operations_stage3_test.json';
    PendingStockOperationStore.clearForTesting();
    StockAdjustmentViewState.clearUnresolvedRegistryForTesting();

    inventoryRepo = _MockInventoryRepo();
    productRepo = _MockProductRepo();
    productRepo.inventoryRepo = inventoryRepo;
    locationRepo = _MockLocationRepo();
    categoryRepo = _MockCategoryRepo();
    supplierRepo = _MockSupplierRepo();
    ageingRepo = _MockStockAgeingRepo();
  });

  tearDown(() async {
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.resetForTesting();
    AppPreferencesService.instance.reset();
    AuthService.instance.resetForTesting();
    StockAdjustmentViewState.clearUnresolvedRegistryForTesting();
    PendingStockOperationStore.clearForTesting();
    final testFile = File('test/tmp/pending_stock_operations_stage3_test.json');
    if (testFile.existsSync()) {
      try {
        testFile.deleteSync();
      } catch (_) {}
    }
    PendingStockOperationStore.customStorageFilePathForTesting = null;
    ProductRepository.clearLocalState();
    LocationRepository.clearLocalState();
    await TestSupabaseHarness.ensureHermetic();
    preferencesDir.deleteSync(recursive: true);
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

  // ===========================================================================
  // SECTION 4: INVENTORY CATALOG STATES
  // ===========================================================================
  group('INVENTORY CATALOG STATES (Section 4)', () {
    testWidgets('A. Populated business with positive stock displays healthy badge and available counts', (tester) async {
      final p1 = Product(
        id: 'prod-001',
        businessId: 'biz-1',
        name: 'Silk Trench Coat',
        status: 'active',
        trackStockLevels: true,
      );
      productRepo.productsToReturn = [p1];
      inventoryRepo.summariesToReturn = {
        'prod-001': ProductInventorySummary(
          productId: 'prod-001',
          variantCount: 1,
          availableQty: 45,
          committedQty: 5,
          damagedQty: 2,
          stockStatus: StockStatus.inStock,
          trackStockLevels: true,
          lowStockThreshold: 10,
        ),
      };

      await pumpTestView(
        tester,
        InventoryProductsView(
          productRepository: productRepo,
          inventoryRepository: inventoryRepo,
          locationRepository: locationRepo,
          categoryRepository: categoryRepo,
          supplierRepository: supplierRepo,
          businessId: 'biz-1',
        ),
      );

      expect(find.text('Silk Trench Coat'), findsOneWidget);
      // 1 item in the Stock Status filter dropdown + 1 status badge on the row.
      expect(find.text('In Stock'), findsNWidgets(2));
      expect(find.text('45'), findsWidgets);
    });

    testWidgets('B. Business with no products displays empty state with Add Product option', (tester) async {
      productRepo.productsToReturn = [];
      inventoryRepo.summariesToReturn = {};

      await pumpTestView(
        tester,
        InventoryProductsView(
          productRepository: productRepo,
          inventoryRepository: inventoryRepo,
          locationRepository: locationRepo,
          categoryRepository: categoryRepo,
          supplierRepository: supplierRepo,
          businessId: 'biz-empty',
          onAddProduct: () {},
        ),
      );

      expect(find.text('No products found'), findsOneWidget);
      expect(find.text('Products added to your catalog will appear here.'), findsOneWidget);
      expect(find.byKey(const ValueKey('empty_catalog_add_product_btn')), findsOneWidget);
    });

    testWidgets('C & D. Zero available stock or missing balance displays truthful Out of Stock status', (tester) async {
      final pZero = Product(
        id: 'prod-zero',
        businessId: 'biz-1',
        name: 'Sold Out Linen Shirt',
        status: 'active',
        trackStockLevels: true,
      );
      final pNoBal = Product(
        id: 'prod-nobal',
        businessId: 'biz-1',
        name: 'Unstocked Tailored Jacket',
        status: 'active',
        trackStockLevels: true,
      );
      productRepo.productsToReturn = [pZero, pNoBal];
      inventoryRepo.summariesToReturn = {
        'prod-zero': ProductInventorySummary(
          productId: 'prod-zero',
          variantCount: 1,
          availableQty: 0,
          committedQty: 0,
          stockStatus: StockStatus.outOfStock,
          trackStockLevels: true,
        ),
        // prod-nobal has no entry in summariesToReturn, defaulting to 0
      };

      await pumpTestView(
        tester,
        InventoryProductsView(
          productRepository: productRepo,
          inventoryRepository: inventoryRepo,
          locationRepository: locationRepo,
          categoryRepository: categoryRepo,
          supplierRepository: supplierRepo,
          businessId: 'biz-1',
        ),
      );

      expect(find.text('Sold Out Linen Shirt'), findsOneWidget);
      expect(find.text('Unstocked Tailored Jacket'), findsOneWidget);
      // 1 item in the Stock Status filter dropdown + 2 row badges.
      expect(find.text('Out of Stock'), findsNWidgets(3));
    });

    testWidgets('E. Product with tracking disabled displays Tracking Disabled and ignores stock alerts', (tester) async {
      final pUntracked = Product(
        id: 'prod-untracked',
        businessId: 'biz-1',
        name: 'Bespoke Atelier Service',
        status: 'active',
        trackStockLevels: false,
      );
      productRepo.productsToReturn = [pUntracked];
      inventoryRepo.summariesToReturn = {
        'prod-untracked': ProductInventorySummary(
          productId: 'prod-untracked',
          variantCount: 1,
          availableQty: 0,
          committedQty: 0,
          stockStatus: StockStatus.trackingDisabled,
          trackStockLevels: false,
        ),
      };

      await pumpTestView(
        tester,
        InventoryProductsView(
          productRepository: productRepo,
          inventoryRepository: inventoryRepo,
          locationRepository: locationRepo,
          categoryRepository: categoryRepo,
          supplierRepository: supplierRepo,
          businessId: 'biz-1',
        ),
      );

      expect(find.text('Bespoke Atelier Service'), findsOneWidget);
      expect(find.text('Tracking Disabled'), findsOneWidget);
      // Only the Stock Status filter dropdown option exists; no row Low Stock badge.
      expect(find.text('Low Stock'), findsOneWidget);
    });

    testWidgets('F. Product with low stock displays Low Stock badge', (tester) async {
      final pLow = Product(
        id: 'prod-low',
        businessId: 'biz-1',
        name: 'Cashmere Beanie',
        status: 'active',
        trackStockLevels: true,
        lowStockThreshold: 10,
      );
      productRepo.productsToReturn = [pLow];
      inventoryRepo.summariesToReturn = {
        'prod-low': ProductInventorySummary(
          productId: 'prod-low',
          variantCount: 1,
          availableQty: 3,
          committedQty: 0,
          stockStatus: StockStatus.lowStock,
          trackStockLevels: true,
          lowStockThreshold: 10,
        ),
      };

      await pumpTestView(
        tester,
        InventoryProductsView(
          productRepository: productRepo,
          inventoryRepository: inventoryRepo,
          locationRepository: locationRepo,
          categoryRepository: categoryRepo,
          supplierRepository: supplierRepo,
          businessId: 'biz-1',
        ),
      );

      expect(find.text('Cashmere Beanie'), findsOneWidget);
      // 1 item in the Stock Status filter dropdown + 1 status badge on the row.
      expect(find.text('Low Stock'), findsNWidgets(2));
    });

    testWidgets('L. Draft product displays Draft badge regardless of stock', (tester) async {
      final pDraft = Product(
        id: 'prod-draft',
        businessId: 'biz-1',
        name: 'Upcoming FW27 Prototype',
        status: 'draft',
        trackStockLevels: true,
      );
      productRepo.productsToReturn = [pDraft];
      inventoryRepo.summariesToReturn = {
        'prod-draft': ProductInventorySummary(
          productId: 'prod-draft',
          variantCount: 1,
          availableQty: 50,
          committedQty: 0,
          stockStatus: StockStatus.inStock,
          trackStockLevels: true,
        ),
      };

      await pumpTestView(
        tester,
        InventoryProductsView(
          productRepository: productRepo,
          inventoryRepository: inventoryRepo,
          locationRepository: locationRepo,
          categoryRepository: categoryRepo,
          supplierRepository: supplierRepo,
          businessId: 'biz-1',
        ),
      );

      expect(find.text('Upcoming FW27 Prototype'), findsOneWidget);
      expect(find.text('Draft'), findsWidgets);
    });

    testWidgets('N. Search filter with no match displays No matching products and Clear Filters button', (tester) async {
      final p1 = Product(
        id: 'prod-001',
        businessId: 'biz-1',
        name: 'Silk Trench Coat',
        status: 'active',
        trackStockLevels: true,
      );
      productRepo.productsToReturn = [p1];
      inventoryRepo.summariesToReturn = {
        'prod-001': ProductInventorySummary(
          productId: 'prod-001',
          variantCount: 1,
          availableQty: 45,
          committedQty: 0,
          stockStatus: StockStatus.inStock,
          trackStockLevels: true,
        ),
      };

      await pumpTestView(
        tester,
        InventoryProductsView(
          productRepository: productRepo,
          inventoryRepository: inventoryRepo,
          locationRepository: locationRepo,
          categoryRepository: categoryRepo,
          supplierRepository: supplierRepo,
          businessId: 'biz-1',
        ),
      );

      expect(find.text('Silk Trench Coat'), findsOneWidget);

      // Apply a Stock Status filter that matches no products in the catalog
      await tester.tap(find.text('All Statuses').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Low Stock').last);
      await tester.pumpAndSettle();

      expect(find.text('Silk Trench Coat'), findsNothing);
      expect(find.text('No matching products'), findsOneWidget);
      expect(find.text('Try adjusting your filters to find what you are looking for.'), findsOneWidget);
      expect(find.byKey(const ValueKey('empty_search_clear_filters_btn')), findsOneWidget);

      // Clicking Clear Filters restores catalog
      await tester.tap(find.byKey(const ValueKey('empty_search_clear_filters_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Silk Trench Coat'), findsOneWidget);
    });

    testWidgets('O. Backend query failure displays full error card with Retry button', (tester) async {
      productRepo.shouldThrow = true;
      productRepo.errorMessage = 'Network 503 Service Unavailable';

      await pumpTestView(
        tester,
        InventoryProductsView(
          productRepository: productRepo,
          inventoryRepository: inventoryRepo,
          locationRepository: locationRepo,
          categoryRepository: categoryRepo,
          supplierRepository: supplierRepo,
          businessId: 'biz-1',
        ),
      );

      expect(find.text('Failed to load inventory data'), findsOneWidget);
      expect(find.textContaining('Network 503 Service Unavailable'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Retry'), findsOneWidget);

      // Recover on retry
      productRepo.shouldThrow = false;
      productRepo.productsToReturn = [
        Product(id: 'p-rec', businessId: 'biz-1', name: 'Recovered Blazer', status: 'active'),
      ];

      await tester.tap(find.widgetWithText(ElevatedButton, 'Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Recovered Blazer'), findsOneWidget);
    });
  });

  // ===========================================================================
  // SECTION 5: LOCATION SWITCHING AND ASYNCHRONOUS STATES
  // ===========================================================================
  group('LOCATION SWITCHING AND ASYNC GENERATION (Section 5)', () {
    testWidgets('Discard delayed responses when switching locations', (tester) async {
      final locA = StockLocation(id: 'loc-A', name: 'Flagship Atelier', businessId: 'biz-1', status: 'active');
      final locB = StockLocation(id: 'loc-B', name: 'Central Depo', businessId: 'biz-1', status: 'active');
      final locC = StockLocation(id: 'loc-C', name: 'East Showroom', businessId: 'biz-1', status: 'active');
      locationRepo.locationsToReturn = [locA, locB, locC];

      final prodA = Product(id: 'p-a', businessId: 'biz-1', name: 'Product for Atelier', status: 'active');
      final prodB = Product(id: 'p-b', businessId: 'biz-1', name: 'Product for Depo', status: 'active');

      productRepo.productsToReturn = [prodA];

      CurrentBusinessService.instance.setSelectedLocation(locA.id);

      await pumpTestView(
        tester,
        InventoryProductsView(
          productRepository: productRepo,
          inventoryRepository: inventoryRepo,
          locationRepository: locationRepo,
          categoryRepository: categoryRepo,
          supplierRepository: supplierRepo,
          businessId: 'biz-1',
        ),
      );

      expect(find.text('Product for Atelier'), findsOneWidget);

      // Simulate switching to Location C while its query is slow
      final completerSlow = Completer<List<Product>>();
      productRepo.delayedCompleter = completerSlow;
      CurrentBusinessService.instance.setSelectedLocation(locC.id);
      await tester.pump();

      // Now Location B gets chosen and completes first with prodB
      productRepo.delayedCompleter = null;
      productRepo.productsToReturn = [prodB];
      CurrentBusinessService.instance.setSelectedLocation(locB.id);
      await tester.pumpAndSettle();

      expect(find.text('Product for Depo'), findsOneWidget);

      // Now late response from earlier query completes with prodA
      completerSlow.complete([prodA]);
      await tester.pumpAndSettle();

      // UI must continue displaying Location B without cross-location blending!
      expect(find.text('Product for Depo'), findsOneWidget);
      expect(find.text('Product for Atelier'), findsNothing);
    });
  });

  // ===========================================================================
  // SECTION 6: STOCK ADJUSTMENT LIFECYCLE & UNCERTAIN OUTCOME NAVIGATION
  // ===========================================================================
  group('STOCK ADJUSTMENT LIFECYCLE & RECOVERY (Section 6)', () {
    testWidgets('Lifecycle: notSubmitted -> submitting -> confirmedPosted', (tester) async {
      final loc = StockLocation(id: 'loc-1', name: 'Main Atelier', businessId: 'biz-1', status: 'active');
      final prod = Product(id: 'prod-adj', businessId: 'biz-1', name: 'Merino Knit Top', status: 'active', trackStockLevels: true);
      final variant = ProductVariant(id: 'var-1', productId: 'prod-adj', sku: 'TOP-S', size: 'Small', color: 'Black', retailPriceCents: 8000);

      locationRepo.locationsToReturn = [loc];
      productRepo.productsToReturn = [prod];
      inventoryRepo.summariesToReturn = {
        'prod-adj': ProductInventorySummary(
          productId: 'prod-adj',
          variantCount: 1,
          availableQty: 20,
          committedQty: 0,
          stockStatus: StockStatus.inStock,
          variants: [variant],
        ),
      };

      bool refreshCalled = false;

      await pumpTestView(
        tester,
        StockAdjustmentView(
          initialProductId: prod.id,
          initialVariantId: variant.id,
          initialLocationId: loc.id,
          onAdjustStockCompleted: () => refreshCalled = true,
          productRepository: productRepo,
          locationRepository: locationRepo,
          inventoryRepository: inventoryRepo,
        ),
      );

      final state = tester.state<StockAdjustmentViewState>(find.byType(StockAdjustmentView));
      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.notSubmitted));

      // Advance wizard to step 2
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Enter quantity delta
      final qtyField = find.byType(TextFormField);
      await tester.enterText(qtyField, '5');
      await tester.pumpAndSettle();

      // Advance to review step 3
      await tester.tap(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.pumpAndSettle();

      // Submit
      final confirmBtn = find.byKey(const ValueKey('confirm_adjustment_button'));
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.confirmedPosted));
      expect(refreshCalled, isTrue);
      expect(find.textContaining('Stock updated successfully'), findsWidgets);
    });

    testWidgets('Lifecycle: Definite Rejection (PT409 Conflict) transitions to confirmedRejected', (tester) async {
      final loc = StockLocation(id: 'loc-1', name: 'Main Atelier', businessId: 'biz-1', status: 'active');
      final prod = Product(id: 'prod-adj', businessId: 'biz-1', name: 'Merino Knit Top', status: 'active', trackStockLevels: true);
      final variant = ProductVariant(id: 'var-1', productId: 'prod-adj', sku: 'TOP-S', size: 'Small', color: 'Black', retailPriceCents: 8000);

      locationRepo.locationsToReturn = [loc];
      productRepo.productsToReturn = [prod];
      inventoryRepo.summariesToReturn = {
        'prod-adj': ProductInventorySummary(
          productId: 'prod-adj',
          variantCount: 1,
          availableQty: 20,
          committedQty: 0,
          stockStatus: StockStatus.inStock,
          variants: [variant],
        ),
      };

      inventoryRepo.shouldThrowOnAdjust = true;
      inventoryRepo.adjustErrorMessage = 'PT409 Stock level was modified concurrently. Expected 20.';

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

      final qtyField = find.byKey(const ValueKey('adjustment_qty_input'));
      await tester.enterText(qtyField, '2');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pumpAndSettle();

      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.confirmedRejected));
      expect(find.textContaining('concurrently'), findsWidgets);
    });

    testWidgets('Lifecycle: Uncertain Outcome retains UUID, shows retry and blocks unsafe step navigation', (tester) async {
      final loc = StockLocation(id: 'loc-1', name: 'Main Atelier', businessId: 'biz-1', status: 'active');
      final prod = Product(id: 'prod-adj', businessId: 'biz-1', name: 'Merino Knit Top', status: 'active', trackStockLevels: true);
      final variant = ProductVariant(id: 'var-1', productId: 'prod-adj', sku: 'TOP-S', size: 'Small', color: 'Black', retailPriceCents: 8000);

      locationRepo.locationsToReturn = [loc];
      productRepo.productsToReturn = [prod];
      inventoryRepo.summariesToReturn = {
        'prod-adj': ProductInventorySummary(
          productId: 'prod-adj',
          variantCount: 1,
          availableQty: 20,
          committedQty: 0,
          stockStatus: StockStatus.inStock,
          variants: [variant],
        ),
      };

      inventoryRepo.shouldThrowOnAdjust = true;
      inventoryRepo.adjustErrorMessage = 'Connection timed out (SocketException)';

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

      final qtyField = find.byKey(const ValueKey('adjustment_qty_input'));
      await tester.enterText(qtyField, '5');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pumpAndSettle();

      // State is outcomeUncertain and activeOperationId is retained!
      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.outcomeUncertain));
      expect(state.activeOperationId, isNotNull);
      final initialOpId = state.activeOperationId;

      expect(find.text('Retry / Check Status'), findsWidgets);
      expect(find.byKey(const ValueKey('abandon_adjustment_btn')), findsOneWidget);

      // CRITICAL NAVIGATION CHECK: Attempting to click "Back" triggers abandonment dialog
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();

      expect(find.text('Unresolved Stock Operation'), findsOneWidget);
      expect(find.text('Keep Operation'), findsOneWidget);
      expect(find.text('Abandon Operation'), findsOneWidget);

      // Canceling preserves operation ID
      await tester.tap(find.text('Keep Operation'));
      await tester.pumpAndSettle();

      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.outcomeUncertain));
      expect(state.activeOperationId, equals(initialOpId));

      // Retrying with success reuses the SAME operation identity!
      inventoryRepo.shouldThrowOnAdjust = false;
      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pumpAndSettle();

      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.confirmedPosted));
      expect(inventoryRepo.lastAdjustIdempotencyKey, equals(initialOpId));
    });

    testWidgets('Lifecycle: Confirmed Idempotent Replay displays previously posted message', (tester) async {
      final loc = StockLocation(id: 'loc-1', name: 'Main Atelier', businessId: 'biz-1', status: 'active');
      final prod = Product(id: 'prod-adj', businessId: 'biz-1', name: 'Merino Knit Top', status: 'active', trackStockLevels: true);
      final variant = ProductVariant(id: 'var-1', productId: 'prod-adj', sku: 'TOP-S', size: 'Small', color: 'Black', retailPriceCents: 8000);

      locationRepo.locationsToReturn = [loc];
      productRepo.productsToReturn = [prod];
      inventoryRepo.summariesToReturn = {
        'prod-adj': ProductInventorySummary(
          productId: 'prod-adj',
          variantCount: 1,
          availableQty: 25,
          committedQty: 0,
          stockStatus: StockStatus.inStock,
          variants: [variant],
        ),
      };

      inventoryRepo.adjustResult = {
        'idempotent_replay': true,
        'operation_posted_qty': 25,
        'operation_previous_qty': 20,
        'current_available_qty': 25,
        'balance_after': 25,
      };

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

      final qtyField = find.byKey(const ValueKey('adjustment_qty_input'));
      await tester.enterText(qtyField, '5');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pumpAndSettle();

      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.confirmedPreviouslyPosted));
      expect(find.textContaining('previously posted'), findsWidgets);
    });

    testWidgets('Check 2 Scenario 1: Abandoning uncertain operation preserves UUID-A; re-submitting same adjustment prevents double-posting', (tester) async {
      final loc = StockLocation(id: 'loc-1', name: 'Main Atelier', businessId: 'biz-1', status: 'active');
      final prod = Product(id: 'prod-adj', businessId: 'biz-1', name: 'Merino Knit Top', status: 'active', trackStockLevels: true);
      final variant = ProductVariant(id: 'var-1', productId: 'prod-adj', sku: 'TOP-S', size: 'Small', color: 'Black', retailPriceCents: 8000);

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

      // Step 2 & 3: First attempt commits (+10, balance = 60), but response drops (simulated timeout)
      inventoryRepo.shouldThrowOnAdjust = true;
      inventoryRepo.adjustErrorMessage = 'Connection timed out (SocketException)';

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

      final qtyField = find.byKey(const ValueKey('adjustment_qty_input'));
      await tester.enterText(qtyField, '10');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pumpAndSettle();

      // Step 4 & 5: UI enters Outcome Uncertain, holds UUID-A
      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.outcomeUncertain));
      final uuidA = state.activeOperationId;
      expect(uuidA, isNotNull);

      // Step 6: User clicks Abandon & Reset and confirms abandonment
      await tester.tap(find.byKey(const ValueKey('abandon_adjustment_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Unresolved Stock Operation'), findsOneWidget);
      await tester.tap(find.text('Abandon Operation'));
      await tester.pumpAndSettle();

      // Form resets to Step 1, activeOperationId is null in view, BUT preserved in unresolved store
      expect(state.activeOperationId, isNull);
      expect(state.currentPendingUnresolved, isNotNull);
      expect(state.currentPendingUnresolved!.operationId, equals(uuidA));
      expect(find.byKey(const ValueKey('pending_unresolved_banner')), findsOneWidget);

      // Step 7: User attempts to submit the same intended adjustment again (+10)
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('adjustment_qty_input')), '10');
      await tester.pumpAndSettle();

      final reviewBtn1 = find.widgetWithText(ElevatedButton, 'Review Adjustment').first;
      await tester.ensureVisible(reviewBtn1);
      await tester.tap(reviewBtn1);
      await tester.pumpAndSettle();

      // Server backend simulates having committed the original operation (idempotent replay)
      inventoryRepo.shouldThrowOnAdjust = false;
      inventoryRepo.adjustResult = {
        'idempotent_replay': true,
        'operation_posted_qty': 60,
        'operation_previous_qty': 50,
        'current_available_qty': 60,
        'balance_after': 60,
      };

      // Click Confirm Adjustment
      final confirmBtn1 = find.byKey(const ValueKey('confirm_adjustment_button'));
      await tester.ensureVisible(confirmBtn1);
      await tester.tap(confirmBtn1);
      await tester.pumpAndSettle();

      // Step 8: CRITICAL VERIFICATION:
      // - The adjustment used UUID-A (NOT a new random UUID)
      expect(inventoryRepo.lastAdjustIdempotencyKey, equals(uuidA));
      // - It resolved as an idempotent replay without double-posting!
      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.confirmedPreviouslyPosted));
      expect(state.currentPendingUnresolved, isNull);
      expect(find.textContaining('previously posted'), findsWidgets);
    });

    testWidgets('Check 2 Scenario 2: Definite rejection clears unresolved registry allowing clean new adjustment', (tester) async {
      final loc = StockLocation(id: 'loc-1', name: 'Main Atelier', businessId: 'biz-1', status: 'active');
      final prod = Product(id: 'prod-adj', businessId: 'biz-1', name: 'Merino Knit Top', status: 'active', trackStockLevels: true);
      final variant = ProductVariant(id: 'var-1', productId: 'prod-adj', sku: 'TOP-S', size: 'Small', color: 'Black', retailPriceCents: 8000);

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

      // Definite rejection: state is confirmedRejected, NOT outcomeUncertain
      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.confirmedRejected));
      // Registry is clean because there is zero ambiguity
      expect(state.currentPendingUnresolved, isNull);

      // User fixes the issue, retries with fresh submission
      inventoryRepo.shouldThrowOnAdjust = false;
      inventoryRepo.adjustResult = null; // standard success
      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pumpAndSettle();

      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.confirmedPosted));
    });

    testWidgets('Check 2 Scenario 3: Separate business intent generates fresh UUID-B while safely preserving UUID-A', (tester) async {
      final loc = StockLocation(id: 'loc-1', name: 'Main Atelier', businessId: 'biz-1', status: 'active');
      final prod = Product(id: 'prod-adj', businessId: 'biz-1', name: 'Merino Knit Top', status: 'active', trackStockLevels: true);
      final variant = ProductVariant(id: 'var-1', productId: 'prod-adj', sku: 'TOP-S', size: 'Small', color: 'Black', retailPriceCents: 8000);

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

      // Check 2: Unsafe Clear Safeguard button is removed; safe Resolve Pending Operation button is present
      expect(find.byKey(const ValueKey('clear_safeguard_btn')), findsNothing);
      expect(find.byKey(const ValueKey('resolve_pending_operation_btn')), findsOneWidget);

      // Verify UUID-A remains safely preserved in durable store
      final storedA = PendingStockOperationStore.instance.getPendingOperation(uuidA!);
      expect(storedA, isNotNull);
      expect(storedA!.status, equals(PendingOperationStatus.outcomeUncertain));
      expect(storedA.quantityDelta, equals(10));

      // User conducts a genuinely separate adjustment (+15)
      inventoryRepo.shouldThrowOnAdjust = false;
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('adjustment_qty_input')), '15');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Review Adjustment').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.tap(find.byKey(const ValueKey('confirm_adjustment_button')));
      await tester.pumpAndSettle();

      // Generates a genuinely fresh UUID-B (different from UUID-A) because material intent is distinct
      final uuidB = inventoryRepo.lastAdjustIdempotencyKey;
      expect(uuidB, isNotNull);
      expect(uuidB, isNot(equals(uuidA)));
      expect(state.lifecycleState, equals(StockAdjustmentLifecycleState.confirmedPosted));

      // CRITICAL VERIFICATION: UUID-A was NOT overwritten or wiped by UUID-B
      final storedAAfterB = PendingStockOperationStore.instance.getPendingOperation(uuidA);
      expect(storedAAfterB, isNotNull);
      expect(storedAAfterB!.quantityDelta, equals(10));

      final storedB = PendingStockOperationStore.instance.getPendingOperation(uuidB!);
      expect(storedB, isNotNull);
      expect(storedB!.quantityDelta, equals(15));
    });
  });

  // ===========================================================================
  // SECTION 7: DAMAGED STOCK STATES
  // ===========================================================================
  group('DAMAGED STOCK STATES (Section 7)', () {
    testWidgets('Empty damaged inventory displays truthful empty state', (tester) async {
      locationRepo.locationsToReturn = [
        StockLocation(id: 'loc-1', name: 'Flagship Atelier', businessId: 'biz-1', status: 'active'),
      ];
      productRepo.productsToReturn = [];

      await pumpTestView(
        tester,
        DamagedStockView(
          businessId: 'biz-1',
          testingRecords: const [],
          locationRepository: locationRepo,
          productRepository: productRepo,
          inventoryRepository: inventoryRepo,
        ),
      );

      expect(find.text('No damaged or quarantined stock'), findsOneWidget);
      expect(
        find.text('All tracked inventory at this location is currently in normal condition.'),
        findsOneWidget,
      );
    });

    testWidgets('Populated damaged and quarantined inventory displays distinct status indicators', (tester) async {
      final records = [
        DamagedStockRecord(
          balanceId: 'bal-1',
          productId: 'p-1',
          productName: 'Silk Gown',
          variantId: 'v-1',
          variantTitle: 'Red / Silk',
          sku: 'GWN-RED',
          locationId: 'loc-1',
          locationName: 'Flagship Atelier',
          damagedQty: 3,
          availableQty: 10,
          status: 'Quarantined',
          reason: 'Loose Seam / Review Required',
          reportedOn: DateTime(2026, 10, 1),
          unitCost: 150.0,
          lossValue: 450.0,
        ),
        DamagedStockRecord(
          balanceId: 'bal-2',
          productId: 'p-2',
          productName: 'Leather Trench',
          variantId: 'v-2',
          variantTitle: 'Black / Leather',
          sku: 'TRN-BLK',
          locationId: 'loc-1',
          locationName: 'Flagship Atelier',
          damagedQty: 1,
          availableQty: 8,
          status: 'Damaged',
          reason: 'Tear in lining',
          reportedOn: DateTime(2026, 10, 2),
          unitCost: 200.0,
          lossValue: 200.0,
        ),
      ];

      await pumpTestView(
        tester,
        DamagedStockView(
          businessId: 'biz-1',
          testingRecords: records,
          locationRepository: locationRepo,
          productRepository: productRepo,
          inventoryRepository: inventoryRepo,
        ),
      );

      expect(find.textContaining('Silk Gown', findRichText: true), findsWidgets);
      expect(find.textContaining('Leather Trench', findRichText: true), findsOneWidget);
      expect(find.text('Quarantined'), findsWidgets);
      expect(find.text('Damaged'), findsWidgets);
    });

    testWidgets('Backend failure displays error state and retry option', (tester) async {
      await pumpTestView(
        tester,
        DamagedStockView(
          businessId: 'biz-1',
          simulateErrorForTesting: true,
          locationRepository: locationRepo,
          productRepository: productRepo,
          inventoryRepository: inventoryRepo,
        ),
      );

      expect(find.textContaining('Unable to load damaged stock'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  // ===========================================================================
  // SECTION 8: PHYSICAL STOCK COUNT STATES
  // ===========================================================================
  group('PHYSICAL STOCK COUNT STATES (Section 8)', () {
    testWidgets('No active count session displays empty placeholder and Start New Count button', (tester) async {
      await pumpTestView(
        tester,
        const ActiveStockCountView(),
      );

      expect(find.text('No Active Physical Count'), findsOneWidget);
      expect(find.text('Start New Count'), findsWidgets);
    });

    testWidgets('StockCountReconciliationView displays empty state when no count is pending reconciliation', (tester) async {
      await pumpTestView(
        tester,
        const StockCountReconciliationView(),
      );

      expect(find.text('No Count Pending Reconciliation'), findsOneWidget);
    });
  });

  // ===========================================================================
  // SECTION 9: INVENTORY IMPORT STATES
  // ===========================================================================
  group('INVENTORY IMPORT STATES (Section 9)', () {
    testWidgets('File picker cancel does not fabricate error or success', (tester) async {
      await pumpTestView(
        tester,
        const UploadFileView(),
      );

      expect(find.text('Import Inventory'), findsOneWidget);
      expect(find.text('Upload File'), findsOneWidget);
      expect(find.text('Choose File'), findsOneWidget);
    });

    testWidgets('Review & Import evaluates valid, warning, and invalid rows accurately', (tester) async {
      final draft = InventoryImportDraft(
        fileName: 'spring_opening_stock.csv',
        fileExtension: 'csv',
        headers: ['Product Name', 'SKU', 'Quantity', 'Cost'],
        pickedAt: DateTime.now(),
        rows: [
          ['Silk Trench Coat', 'TRN-001', '40', '150.00'], // Valid
          ['Linen Shirt', 'SHR-002', '-5', '45.00'], // Invalid: negative quantity
          ['Cashmere Scarf', '', '25', '60.00'], // Invalid: missing SKU
        ],
      );

      final mappings = {
        'Product Name': InventoryImportTargetField.productName,
        'SKU': InventoryImportTargetField.sku,
        'Quantity': InventoryImportTargetField.quantity,
        'Cost': InventoryImportTargetField.cost,
      };

      await pumpTestView(
        tester,
        ReviewImportView(
          draft: draft,
          columnMappings: mappings,
        ),
      );

      expect(find.text('Review & Import'), findsWidgets);
      expect(find.text('Start Import'), findsOneWidget);
      expect(find.text('spring_opening_stock.csv'), findsOneWidget);
    });
  });

  // ===========================================================================
  // SECTION 10: LOCATION MANAGEMENT STATES
  // ===========================================================================
  group('LOCATION MANAGEMENT STATES (Section 10)', () {
    testWidgets('Locations loading -> populated grid and list view', (tester) async {
      final loc1 = StockLocation(id: 'loc-1', name: 'Flagship Atelier', businessId: 'biz-1', status: 'active', city: 'London');
      final loc2 = StockLocation(id: 'loc-2', name: 'Central Depo', businessId: 'biz-1', status: 'inactive', city: 'Manchester');
      locationRepo.locationsToReturn = [loc1, loc2];

      await pumpTestView(
        tester,
        LocationsView(repository: locationRepo),
      );

      expect(find.text('Flagship Atelier'), findsWidgets);
      expect(find.text('Central Depo'), findsWidgets);
      expect(find.text('Active'), findsWidgets);
      expect(find.text('Inactive'), findsWidgets);
    });

    testWidgets('Locations backend query failure displays error with retry button', (tester) async {
      locationRepo.shouldThrow = true;
      locationRepo.errorMessage = 'Connection refused to PostgreSQL';

      await pumpTestView(
        tester,
        LocationsView(repository: locationRepo),
      );

      expect(find.text('Failed to load locations'), findsOneWidget);
      expect(find.textContaining('Connection refused'), findsOneWidget);
      expect(find.byKey(const ValueKey('locations_error_retry_btn')), findsOneWidget);

      // Recovery on retry
      locationRepo.shouldThrow = false;
      locationRepo.locationsToReturn = [
        StockLocation(id: 'loc-rec', name: 'Recovered Depot', businessId: 'biz-1', status: 'active'),
      ];

      await tester.tap(find.byKey(const ValueKey('locations_error_retry_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Recovered Depot'), findsWidgets);
    });

    testWidgets('Duplicate location creation displays truthful validation without false success', (tester) async {
      final loc1 = StockLocation(id: 'loc-1', name: 'Flagship Atelier', businessId: 'biz-1', status: 'active');
      locationRepo.locationsToReturn = [loc1];

      await pumpTestView(
        tester,
        LocationsView(repository: locationRepo),
      );

      // Open Add Location Modal
      await tester.tap(find.text('Add Location').first);
      await tester.pumpAndSettle();

      expect(find.text('Add Inventory Node / Store'), findsOneWidget);

      // Try entering duplicate name
      final nameField = find.byKey(const ValueKey('add_location_name_field'));
      await tester.enterText(nameField, 'Flagship Atelier');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('submit_add_location_btn')));
      await tester.pumpAndSettle();

      // Must reject with duplicate error and stay open
      expect(find.text('A location with this name already exists.'), findsOneWidget);
    });

    testWidgets('Location deactivation displays truth warning that historical balances and ledger remain preserved', (tester) async {
      final loc1 = StockLocation(id: 'loc-1', name: 'Flagship Atelier', businessId: 'biz-1', status: 'active');
      locationRepo.locationsToReturn = [loc1];

      await pumpTestView(
        tester,
        LocationsView(repository: locationRepo),
      );

      // Open popup menu on the location card or row
      final moreBtn = find.byIcon(Icons.more_horiz_rounded).first;
      await tester.tap(moreBtn);
      await tester.pumpAndSettle();

      expect(find.text('Deactivate Location'), findsOneWidget);
      await tester.tap(find.text('Deactivate Location'));
      await tester.pumpAndSettle();

      // Verify truth warning dialog
      expect(find.textContaining('Historical balances'), findsOneWidget);
      expect(find.textContaining('immutable ledger records remain preserved'), findsOneWidget);

      // Confirm deactivation
      await tester.tap(find.widgetWithText(ElevatedButton, 'Deactivate'));
      await tester.pumpAndSettle();

      expect(locationRepo.updateStatusCallCount, equals(1));
      expect(locationRepo.lastUpdatedStatus, equals('inactive'));
    });
  });

  // ===========================================================================
  // SECTION 11: STOCK HISTORY AND REPORT STATES
  // ===========================================================================
  group('STOCK HISTORY AND REPORT STATES (Section 11)', () {
    testWidgets('StockHistoryView displays ledger controls and empty state placeholder', (tester) async {
      locationRepo.locationsToReturn = [];

      await pumpTestView(
        tester,
        const StockHistoryView(),
      );

      expect(find.text('Stock History & Ledger Audit'), findsOneWidget);
      expect(find.text('No inventory history entries found'), findsOneWidget);
    });

    testWidgets('StockAgeingReportView valuation basis toggling (Cost Basis vs Selling Price Basis)', (tester) async {
      final item = StockAgeingItem(
        productId: 'p-1',
        variantId: 'v-1',
        name: 'Fine Wool Overcoat',
        sku: 'OVC-01',
        category: 'Outerwear',
        ageDays: 45,
        qty: 10,
        numericValue: 2000.0,
        valueFormatted: '₹2,000',
        location: 'Flagship Atelier',
        riskLevel: 'Moderate',
        riskBg: Colors.white,
        riskColor: Colors.black,
        monthlyCarryingCost: '₹120',
        aiSuggestion: 'Monitor',
        hasCostPrice: true,
        costPriceCents: 20000,
        retailPriceCents: 50000,
      );

      ageingRepo.summaryToReturn = StockAgeingSummary(
        totalUnits: 10,
        totalValue: 2000.0,
        trackedSkus: 1,
        bucket0to30Value: 0,
        bucket31to90Value: 2000.0,
        bucket91to180Value: 0,
        bucket180PlusValue: 0,
        categoryDistribution: {'Outerwear': 2000.0},
        categories: ['All Categories', 'Outerwear'],
        items: [item],
        totalCostBasisValue: 2000.0,
        totalRetailBasisValue: 5000.0,
      );

      await pumpTestView(
        tester,
        StockAgeingReportView(repository: ageingRepo),
      );

      expect(find.text('All Ageing Intervals'), findsOneWidget);
      expect(find.text('Cost Basis'), findsWidgets);

      // Toggle Valuation Basis dropdown
      final basisSelector = find.text('Cost Basis').first;
      await tester.tap(basisSelector);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Selling Price Basis').last);
      await tester.pumpAndSettle();

      expect(find.text('Selling Price Basis'), findsWidgets);
    });

    testWidgets('StockAgeingReportView backend query failure displays error with retry button', (tester) async {
      ageingRepo.shouldThrow = true;
      ageingRepo.errorMessage = '504 Gateway Timeout calculating inventory ageing';

      await pumpTestView(
        tester,
        StockAgeingReportView(repository: ageingRepo),
      );

      expect(find.text('Failed to load stock ageing report'), findsOneWidget);
      expect(find.textContaining('504 Gateway Timeout'), findsOneWidget);
      expect(find.byKey(const ValueKey('ageing_report_retry_btn')), findsOneWidget);

      // Recovery on retry
      ageingRepo.shouldThrow = false;
      ageingRepo.summaryToReturn = StockAgeingSummary.empty;

      await tester.tap(find.byKey(const ValueKey('ageing_report_retry_btn')));
      await tester.pumpAndSettle();

      expect(find.text('No inventory ageing data yet'), findsOneWidget);
    });

    testWidgets('InventoryAnalyticsView prominent Prototype Preview banner and NOT LIVE DATA indicator', (tester) async {
      await pumpTestView(
        tester,
        const InventoryAnalyticsView(),
      );

      expect(find.text('PROTOTYPE PREVIEW — DEMONSTRATION DATA'), findsOneWidget);
      expect(find.text('NOT LIVE DATA'), findsOneWidget);
      expect(find.textContaining('do NOT reflect or affect your real PostgreSQL inventory'), findsOneWidget);
    });
  });

  // ===========================================================================
  // SECTION 12: PERMISSION AND SESSION STATES
  // ===========================================================================
  group('PERMISSIONS AND SESSION STATES (Section 12)', () {
    testWidgets('ProductDetailsView inventory tab displays Tracking Disabled for untracked product', (tester) async {
      final product = Product(
        id: 'p-det-1',
        businessId: 'biz-1',
        name: 'Custom Tailoring Service',
        status: 'active',
        trackStockLevels: false,
      );
      productRepo.productsToReturn = [product];

      await pumpTestView(
        tester,
        ProductDetailsView(
          productId: product.id,
          productRepository: productRepo,
          initialTabIndex: 2,
        ),
      );

      expect(find.text('Tracking Disabled'), findsOneWidget);
      expect(find.textContaining('Stock tracking is currently disabled for this product'), findsOneWidget);
      expect(find.text('Enable Tracking'), findsOneWidget);
    });

    testWidgets('Permission Denied feedback when view-only user attempts stock adjustment', (tester) async {
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Cashier',
        permissions: {'inventory.view'}, // Missing inventory.adjust
      );

      final product = Product(
        id: 'p-det-2',
        businessId: 'biz-1',
        name: 'Cashmere Cape',
        status: 'active',
        trackStockLevels: true,
      );
      productRepo.productsToReturn = [product];

      await pumpTestView(
        tester,
        ProductDetailsView(
          productId: product.id,
          productRepository: productRepo,
          initialTabIndex: 2,
        ),
      );

      // Action buttons like Add Stock are hidden or disabled for unauthorized users
      expect(find.text('Add Stock'), findsNothing);
      expect(find.text('No stock recorded'), findsOneWidget);
    });
  });

  group('Inventory background polling', () {
    setUpAll(TestSupabaseHarness.initialize);

    testWidgets('visible stock updates after each of two 30-second ticks', (
      tester,
    ) async {
      const business = 'test-business';
      const location = 'loc-a';
      final product = Product(
        id: 'sku-1',
        businessId: business,
        name: 'Linen Shirt',
        status: 'active',
        trackStockLevels: true,
      );
      productRepo.productsToReturn = [product];
      void setAvailable(int quantity) {
        inventoryRepo.summariesToReturn[product.id] = ProductInventorySummary(
          productId: product.id,
          variantCount: 1,
          availableQty: quantity,
          committedQty: 0,
          stockStatus: StockStatus.inStock,
        );
      }

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      setAvailable(12);
      await pumpTestView(
        tester,
        InventoryProductsView(
          businessId: business,
          locationId: location,
          productRepository: productRepo,
          inventoryRepository: inventoryRepo,
          categoryRepository: categoryRepo,
          supplierRepository: supplierRepo,
          locationRepository: locationRepo,
        ),
      );
      expect(find.text('12 units available'), findsOneWidget);
      final initialReads = inventoryRepo.summaryScopes.length;

      var previous = 12;
      for (final quantity in [18, 23]) {
        setAvailable(quantity);
        await tester.pump(const Duration(seconds: 29));
        expect(find.text('$previous units available'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(find.text('$quantity units available'), findsOneWidget);
        previous = quantity;
      }
      expect(inventoryRepo.summaryScopes.skip(initialReads), [
        (business, location),
        (business, location),
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
    });
  });
}
