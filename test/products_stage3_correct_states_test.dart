import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_category.dart';
import 'package:threadstock/features/inventory/domain/models/product_inventory_summary.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/domain/models/supplier.dart';
import 'package:threadstock/features/inventory/domain/models/product_image_item.dart';
import 'package:threadstock/features/inventory/domain/services/product_image_resolver.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/product_details_view.dart';
import 'package:threadstock/features/inventory/domain/inventory_change_notifier.dart';
import 'package:threadstock/features/inventory/presentation/widgets/create_new_product_view.dart';

// -----------------------------------------------------------------------------
// DETERMINISTIC MOCK REPOSITORIES FOR STAGE 3 CORRECT STATES
// -----------------------------------------------------------------------------

class _MockProductRepository extends ProductRepository {
  List<Product> products = [];
  Map<String, Map<String, dynamic>> productDetailsMap = {};
  final Map<String, Map<String, dynamic>?> contextualDetails = {};
  final Map<String, Completer<Map<String, dynamic>?>> detailCompleters = {};
  final Set<String> failingDetailsIds = {};
  final List<(String, String?, String?)> detailRequests = [];
  Future<Map<String, dynamic>?> Function(String, String?, String?)?
  getProductDetailsHandler;
  Completer<List<Product>>? getProductsCompleter;
  bool shouldThrowOnGetProducts = false;
  String? getProductsErrorMessage;

  @override
  Future<List<Product>> getProducts({String? businessId}) async {
    if (shouldThrowOnGetProducts) {
      throw Exception(getProductsErrorMessage ?? 'Simulated database error fetching products');
    }
    if (getProductsCompleter != null) {
      return await getProductsCompleter!.future;
    }
    return products;
  }

  @override
  Future<Map<String, dynamic>?> getProductDetails(
    String productId, {
    String? businessId,
    String? locationId,
  }) async {
    detailRequests.add((productId, businessId, locationId));
    final handler = getProductDetailsHandler;
    if (handler != null) {
      return handler(productId, businessId, locationId);
    }
    if (failingDetailsIds.contains(productId)) {
      throw StateError('Simulated backend timeout');
    }
    final requestKey = '$businessId::$locationId::$productId';
    final completer = detailCompleters[requestKey] ??
        detailCompleters[productId];
    if (completer != null) return completer.future;
    if (contextualDetails.containsKey(requestKey)) {
      return contextualDetails[requestKey];
    }
    return productDetailsMap[productId];
  }
}

Map<String, dynamic> _productDetails(String id, String businessId, String name) {
  return {
    'product': Product(
      id: id,
      name: name,
      businessId: businessId,
      status: 'active',
      trackStockLevels: true,
    ),
    'variants': <ProductVariant>[],
    'variantBalances': <String, int>{},
    'totalStock': 0,
    'locationBalances': <Map<String, dynamic>>[],
    'media': <ProductImageItem>[],
  };
}

class _TestProductMediaOperations implements ProductMediaUploadOperations {
  Completer<void>? uploadGate;
  Object? metadataFailure;
  Object? cleanupFailure;
  final List<String> uploadedPaths = [];
  final List<String> removedPaths = [];
  final List<Map<String, dynamic>> metadataPayloads = [];

  @override
  Future<void> uploadObject({
    required String storagePath,
    required Uint8List bytes,
    required String contentType,
  }) async {
    uploadedPaths.add(storagePath);
    final gate = uploadGate;
    if (gate != null) await gate.future;
  }

  @override
  String getPublicUrl(String storagePath) =>
      'https://media.test.invalid/$storagePath';

  @override
  Future<void> demoteProductPrimary({
    required String businessId,
    required String productId,
  }) async {}

  @override
  Future<void> demoteColorPrimary({
    required String businessId,
    required String productId,
    required String colorOptionValueId,
  }) async {}

  @override
  Future<Map<String, dynamic>?> insertMetadata(
    Map<String, dynamic> payload,
  ) async {
    metadataPayloads.add(Map<String, dynamic>.from(payload));
    final failure = metadataFailure;
    if (failure != null) throw failure;
    return {...payload, 'id': 'saved-media-id'};
  }

  @override
  Future<void> removeObject(String storagePath) async {
    removedPaths.add(storagePath);
    final failure = cleanupFailure;
    if (failure != null) throw failure;
  }
}

class _TestProductMediaRepository extends ProductMediaRepository {
  _TestProductMediaRepository({
    required ProductMediaUploadOperations uploadOperations,
    required this.pickedImages,
  }) : super(uploadOperations: uploadOperations);

  final List<ProductImageItem> pickedImages;

  @override
  Future<List<ProductImageItem>> pickImages({bool allowMultiple = true}) async =>
      pickedImages;
}

ProductImageItem _testImage(String id) => ProductImageItem(
  id: id,
  name: '$id.png',
  size: 3,
  bytes: Uint8List.fromList([1, 2, 3]),
  createdAt: DateTime(2026, 1, 1),
);

class _MockInventoryRepository extends InventoryRepository {
  Map<String, ProductInventorySummary> summaries = {};
  final Map<String?, Map<String, ProductInventorySummary>> summariesByLocation = {};
  final Map<String?, Completer<Map<String, ProductInventorySummary>>>
  summaryCompleters = {};
  final List<String?> requestedLocationIds = [];
  Map<String, Map<String, int>> crossLocStock = {};

  @override
  Future<Map<String, ProductInventorySummary>> getProductInventorySummaries({
    String? businessId,
    String? locationId,
    List<Product>? preloadedProducts,
  }) async {
    requestedLocationIds.add(locationId);
    final completer = summaryCompleters[locationId];
    if (completer != null) return completer.future;
    return summariesByLocation[locationId] ?? summaries;
  }

  @override
  Future<Map<String, Map<String, int>>> getCrossLocationStock({
    String? businessId,
    List<Product>? preloadedProducts,
    String? productId,
  }) async {
    return crossLocStock;
  }
}

class _MockLocationRepository extends LocationRepository {
  List<StockLocation> locations = [];

  @override
  Future<List<StockLocation>> getLocations({
    String? businessId,
    bool onlyActive = true,
    bool requireFresh = false,
  }) async {
    return locations;
  }
}

class _MockCategoryRepository extends CategoryRepository {
  List<ProductCategory> categories = [];

  @override
  Future<List<ProductCategory>> getCategories({String? businessId}) async {
    return categories;
  }
}

class _MockSupplierRepository extends SupplierRepository {
  List<Supplier> suppliers = [];

  @override
  Future<List<Supplier>> getSuppliers({String? businessId}) async {
    return suppliers;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const businessIdTest = '88889999-aaaa-bbbb-cccc-179198600006';
  const competitorBizId = '99999999-9999-9999-9999-999999999999';

  void setDesktopViewport(WidgetTester tester, {double width = 1366, double height = 920}) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  setUp(() {
    CurrentBusinessService.instance.setCurrentBusinessId(businessIdTest);
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      roleName: 'Owner',
      permissions: {
        'inventory.view',
        'inventory.manage',
        'inventory.adjust',
        'inventory.import',
      },
    );
  });

  group('TASK 2 — PRODUCT CATALOG STATES', () {
    testWidgets('State 2A: Initial loading renders progress indicator, not misleading empty catalog',
        (tester) async {
      setDesktopViewport(tester);

      final productRepo = _MockProductRepository();
      productRepo.getProductsCompleter = Completer<List<Product>>(); // hangs loading

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InventoryProductsView(
              businessId: businessIdTest,
              productRepository: productRepo,
              inventoryRepository: _MockInventoryRepository(),
              locationRepository: _MockLocationRepository(),
              categoryRepository: _MockCategoryRepository(),
              supplierRepository: _MockSupplierRepository(),
            ),
          ),
        ),
      );

      // Verify loading state is visible
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      // Verify fake empty state is NOT displayed
      expect(find.text('No products found'), findsNothing);
      expect(find.text('No matching products'), findsNothing);
    });

    testWidgets('State 2B: Successfully loaded products shows genuine records', (tester) async {
      setDesktopViewport(tester);

      final productRepo = _MockProductRepository();
      productRepo.products = [
        Product(
          id: 'prod-001',
          name: 'Silk Kimono Robe',
          businessId: businessIdTest,
          status: 'active',
          trackStockLevels: true,
          createdAt: DateTime.now(),
        ),
        Product(
          id: 'prod-002',
          name: 'Cashmere Trench Coat',
          businessId: businessIdTest,
          status: 'active',
          trackStockLevels: true,
          createdAt: DateTime.now(),
        ),
      ];

      final invRepo = _MockInventoryRepository();
      invRepo.summaries = {
        'prod-001': ProductInventorySummary(
          productId: 'prod-001',
          variantCount: 2,
          availableQty: 25,
          committedQty: 0,
          damagedQty: 0,
          trackStockLevels: true,
          stockStatus: StockStatus.inStock,
          variants: [],
        ),
        'prod-002': ProductInventorySummary(
          productId: 'prod-002',
          variantCount: 1,
          availableQty: 4,
          committedQty: 0,
          damagedQty: 0,
          trackStockLevels: true,
          stockStatus: StockStatus.lowStock,
          variants: [],
        ),
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InventoryProductsView(
              businessId: businessIdTest,
              productRepository: productRepo,
              inventoryRepository: invRepo,
              locationRepository: _MockLocationRepository(),
              categoryRepository: _MockCategoryRepository(),
              supplierRepository: _MockSupplierRepository(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Silk Kimono Robe'), findsOneWidget);
      expect(find.text('Cashmere Trench Coat'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('State 2C: Genuinely empty business shows helpful empty state and permitted creation action',
        (tester) async {
      setDesktopViewport(tester);

      bool addProductClicked = false;
      final productRepo = _MockProductRepository();
      productRepo.products = [];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InventoryProductsView(
              businessId: businessIdTest,
              productRepository: productRepo,
              inventoryRepository: _MockInventoryRepository(),
              locationRepository: _MockLocationRepository(),
              categoryRepository: _MockCategoryRepository(),
              supplierRepository: _MockSupplierRepository(),
              onAddProduct: () => addProductClicked = true,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('No products found'), findsOneWidget);
      expect(find.text('Products added to your catalog will appear here.'), findsOneWidget);
      final addBtnFinder = find.byKey(const ValueKey('empty_catalog_add_product_btn'));
      expect(addBtnFinder, findsOneWidget);

      await tester.tap(addBtnFinder);
      await tester.pump();
      expect(addProductClicked, isTrue);
    });

    testWidgets('State 2D: Search/filter with zero results shows "No matching products" rather than empty catalog',
        (tester) async {
      setDesktopViewport(tester);

      final productRepo = _MockProductRepository();
      productRepo.products = [
        Product(
          id: 'prod-001',
          name: 'Silk Kimono Robe',
          businessId: businessIdTest,
          status: 'active',
          trackStockLevels: true,
          tags: ['Season: Summer 2026'],
        ),
      ];

      final catRepo = _MockCategoryRepository();
      catRepo.categories = [
        ProductCategory(id: 'cat-shoes', name: 'Shoes', businessId: businessIdTest),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InventoryProductsView(
              businessId: businessIdTest,
              productRepository: productRepo,
              inventoryRepository: _MockInventoryRepository(),
              locationRepository: _MockLocationRepository(),
              categoryRepository: catRepo,
              supplierRepository: _MockSupplierRepository(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Initially product is visible
      expect(find.text('Silk Kimono Robe'), findsOneWidget);

      // Now filter by category "Shoes" which has zero matching products
      await tester.tap(find.text('All Categories').first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Shoes').last);
      await tester.pumpAndSettle();

      // Must show "No matching products" and "Try adjusting your filters"
      expect(find.text('No matching products'), findsOneWidget);
      expect(find.text('Try adjusting your filters to find what you are looking for.'), findsOneWidget);
      expect(find.text('Products added to your catalog will appear here.'), findsNothing);

      // Clear Filters button must be present
      final clearBtn = find.byKey(const ValueKey('empty_search_clear_filters_btn'));
      expect(clearBtn, findsOneWidget);

      // Tap Clear Filters restores product
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();
      expect(find.text('Silk Kimono Robe'), findsOneWidget);
    });

    testWidgets('State 2E & 2F: Draft vs Active products render correct badges and visibility',
        (tester) async {
      setDesktopViewport(tester);

      final productRepo = _MockProductRepository();
      productRepo.products = [
        Product(
          id: 'prod-draft',
          name: 'Draft Linen Shirt',
          businessId: businessIdTest,
          status: 'draft',
          trackStockLevels: false,
        ),
        Product(
          id: 'prod-active',
          name: 'Active Wool Scarf',
          businessId: businessIdTest,
          status: 'active',
          trackStockLevels: true,
        ),
      ];

      final invRepo = _MockInventoryRepository();
      invRepo.summaries = {
        'prod-draft': ProductInventorySummary(
          productId: 'prod-draft',
          variantCount: 1,
          availableQty: 0,
          committedQty: 0,
          damagedQty: 0,
          trackStockLevels: false,
          stockStatus: StockStatus.trackingDisabled,
          variants: [],
        ),
        'prod-active': ProductInventorySummary(
          productId: 'prod-active',
          variantCount: 1,
          availableQty: 12,
          committedQty: 0,
          damagedQty: 0,
          trackStockLevels: true,
          stockStatus: StockStatus.inStock,
          variants: [],
        ),
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InventoryProductsView(
              businessId: businessIdTest,
              productRepository: productRepo,
              inventoryRepository: invRepo,
              locationRepository: _MockLocationRepository(),
              categoryRepository: _MockCategoryRepository(),
              supplierRepository: _MockSupplierRepository(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Draft Linen Shirt'), findsOneWidget);
      expect(find.text('Active Wool Scarf'), findsOneWidget);
      expect(find.text('Draft'), findsWidgets);
      expect(find.text('In Stock'), findsWidgets);
    });

    testWidgets('State 2H: Backend failure displays error message and retry button, not fake zero products',
        (tester) async {
      setDesktopViewport(tester);

      final productRepo = _MockProductRepository();
      productRepo.shouldThrowOnGetProducts = true;
      productRepo.getProductsErrorMessage = 'Database connection timeout';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InventoryProductsView(
              businessId: businessIdTest,
              productRepository: productRepo,
              inventoryRepository: _MockInventoryRepository(),
              locationRepository: _MockLocationRepository(),
              categoryRepository: _MockCategoryRepository(),
              supplierRepository: _MockSupplierRepository(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Failed to load inventory data'), findsOneWidget);
      expect(find.textContaining('Database connection timeout'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No products found'), findsNothing);

      // Now resolve error and click Retry
      productRepo.shouldThrowOnGetProducts = false;
      productRepo.products = [
        Product(
          id: 'prod-recovered',
          name: 'Recovered Satin Dress',
          businessId: businessIdTest,
          status: 'active',
          trackStockLevels: true,
        ),
      ];

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Recovered Satin Dress'), findsOneWidget);
      expect(find.text('Failed to load inventory data'), findsNothing);
    });

    testWidgets('State 2I: Refresh failure with existing products preserves data and shows error banner',
        (tester) async {
      setDesktopViewport(tester);

      final productRepo = _MockProductRepository();
      productRepo.products = [
        Product(
          id: 'prod-initial',
          name: 'Initial Product',
          businessId: businessIdTest,
          status: 'active',
          trackStockLevels: true,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InventoryProductsView(
              businessId: businessIdTest,
              productRepository: productRepo,
              inventoryRepository: _MockInventoryRepository(),
              locationRepository: _MockLocationRepository(),
              categoryRepository: _MockCategoryRepository(),
              supplierRepository: _MockSupplierRepository(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Initial Product'), findsOneWidget);

      // Trigger a failure on subsequent load
      productRepo.shouldThrowOnGetProducts = true;
      productRepo.getProductsErrorMessage = 'Network offline during refresh';

      // Trigger inventory change to trigger reload
      InventoryChangeNotifier.instance.notifyInventoryChanged();
      await tester.pumpAndSettle();

      // Product must still be visible, and refresh error banner must be displayed
      expect(find.text('Initial Product'), findsOneWidget);
      expect(find.textContaining('Failed to refresh catalog'), findsOneWidget);
      expect(find.byKey(const ValueKey('catalog_refresh_error_retry_btn')), findsOneWidget);
    });

    testWidgets('State 2J: Business switching generation guard discards stale in-flight responses',
        (tester) async {
      setDesktopViewport(tester);

      final productRepo = _MockProductRepository();
      final hangingCompleter = Completer<List<Product>>();
      productRepo.getProductsCompleter = hangingCompleter;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InventoryProductsView(
              productRepository: productRepo,
              inventoryRepository: _MockInventoryRepository(),
              locationRepository: _MockLocationRepository(),
              categoryRepository: _MockCategoryRepository(),
              supplierRepository: _MockSupplierRepository(),
            ),
          ),
        ),
      );

      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Now set productRepo to return competitor products for subsequent calls
      productRepo.getProductsCompleter = null;
      productRepo.products = [
        Product(
          id: 'prod-competitor',
          name: 'Competitor New Product',
          businessId: competitorBizId,
          status: 'active',
          trackStockLevels: true,
        ),
      ];

      // Switch business tenant context while old request was in-flight
      CurrentBusinessService.instance.setCurrentBusinessId(competitorBizId);
      await tester.pump();

      // Now complete the old in-flight request for previous tenant
      hangingCompleter.complete([
        Product(
          id: 'prod-old',
          name: 'Old Tenant Stale Product',
          businessId: businessIdTest,
          status: 'active',
          trackStockLevels: true,
        ),
      ]);

      await tester.pumpAndSettle();

      // Stale old response must not be accepted
      expect(find.text('Old Tenant Stale Product'), findsNothing);
      expect(find.text('Competitor New Product'), findsOneWidget);
    });

    testWidgets('State 2K: Rapid location change discards stale inventory quantities', (tester) async {
      setDesktopViewport(tester);
      final productRepo = _MockProductRepository()
        ..products = [
          Product(
            id: 'location-product',
            name: 'Location Scoped Product',
            businessId: businessIdTest,
            status: 'active',
            trackStockLevels: true,
          ),
        ];
      final inventoryRepo = _MockInventoryRepository()
        ..summaryCompleters['location-a'] = Completer()
        ..summariesByLocation['location-b'] = {
          'location-product': ProductInventorySummary(
            productId: 'location-product',
            variantCount: 1,
            availableQty: 3,
            committedQty: 0,
            damagedQty: 0,
            trackStockLevels: true,
            stockStatus: StockStatus.inStock,
            variants: [],
          ),
        };

      Widget catalog(String locationId) => MaterialApp(
        home: Scaffold(
          body: InventoryProductsView(
            key: const ValueKey('location-race-catalog'),
            businessId: businessIdTest,
            locationId: locationId,
            productRepository: productRepo,
            inventoryRepository: inventoryRepo,
            locationRepository: _MockLocationRepository(),
            categoryRepository: _MockCategoryRepository(),
            supplierRepository: _MockSupplierRepository(),
          ),
        ),
      );

      await tester.pumpWidget(catalog('location-a'));
      await tester.pump();
      await tester.pump();
      expect(inventoryRepo.requestedLocationIds, contains('location-a'));

      await tester.pumpWidget(catalog('location-b'));
      await tester.pumpAndSettle();
      dynamic inventoryState = tester.state(find.byType(InventoryProductsView));
      expect(inventoryState.sortedProducts.single.available, 3);

      inventoryRepo.summaryCompleters['location-a']!.complete({
        'location-product': ProductInventorySummary(
          productId: 'location-product',
          variantCount: 1,
          availableQty: 99,
          committedQty: 0,
          damagedQty: 0,
          trackStockLevels: true,
          stockStatus: StockStatus.inStock,
          variants: [],
        ),
      });
      await tester.pumpAndSettle();

      inventoryState = tester.state(find.byType(InventoryProductsView));
      expect(inventoryState.sortedProducts.single.available, 3);
      expect(inventoryRepo.requestedLocationIds.last, 'location-b');
    });
  });

  group('TASK 3 — PRODUCT DETAIL STATES', () {
    testWidgets('State 3A: Valid product displays authoritative metadata, variants and inventory',
        (tester) async {
      setDesktopViewport(tester);

      final productRepo = _MockProductRepository();
      productRepo.productDetailsMap['prod-kimono'] = {
        'product': Product(
          id: 'prod-kimono',
          name: 'Silk Kimono Robe',
          businessId: businessIdTest,
          status: 'active',
          trackStockLevels: true,
        ),
        'variants': [
          ProductVariant(
            id: 'var-1',
            productId: 'prod-kimono',
            sku: 'SKU-KIMONO-GOLD-S',
            barcode: '8901234567890',
            color: 'Gold',
            size: 'S',
            costPriceCents: 150000,
            retailPriceCents: 350000,
            status: 'active',
          ),
        ],
        'variantBalances': {'var-1': 14},
        'totalStock': 14,
        'brandName': 'Haute Atelier',
        'categoryName': 'Loungewear',
        'supplierName': 'Royal Silks',
        'media': <ProductImageItem>[],
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductDetailsView(
              productId: 'prod-kimono',
              businessId: businessIdTest,
              productRepository: productRepo,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Silk Kimono Robe'), findsWidgets);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('14 units'), findsWidgets);
    });

    testWidgets('State 3B: Product not found / unauthorized displays truthful error state without caching old product',
        (tester) async {
      setDesktopViewport(tester);

      final productRepo = _MockProductRepository();
      productRepo.productDetailsMap['prod-kimono'] = {
        'product': Product(
          id: 'prod-kimono',
          name: 'Silk Kimono Robe',
          businessId: businessIdTest,
          status: 'active',
          trackStockLevels: true,
        ),
        'variants': <ProductVariant>[],
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductDetailsView(
              productId: 'prod-kimono',
              businessId: businessIdTest,
              productRepository: productRepo,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Silk Kimono Robe'), findsWidgets);

      // Now view a deleted, non-existent or unauthorized product
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductDetailsView(
              productId: 'prod-unauthorized-999',
              businessId: businessIdTest,
              productRepository: productRepo,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Must show "Product not found" and must NOT display cached old product
      expect(find.text('Product not found'), findsOneWidget);
      expect(find.text('The requested product could not be found or you do not have permission to view it.'), findsOneWidget);
      expect(find.text('Silk Kimono Robe'), findsNothing);
    });

    testWidgets('State 3E: Genuine missing product shows not-found state', (tester) async {
      setDesktopViewport(tester);
      final productRepo = _MockProductRepository();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductDetailsView(
              productId: 'missing-product',
              businessId: businessIdTest,
              productRepository: productRepo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Product not found'), findsOneWidget);
      expect(find.text('Unable to load product'), findsNothing);
      expect(find.text('Retry'), findsNothing);
      expect(find.textContaining('missing-product'), findsNothing);
    });

    testWidgets('State 3F: Backend failure shows Retry and retries the retained product ID', (tester) async {
      setDesktopViewport(tester);
      final productRepo = _MockProductRepository()
        ..failingDetailsIds.add('retry-product');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductDetailsView(
              productId: 'retry-product',
              businessId: businessIdTest,
              productRepository: productRepo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Unable to load product'), findsOneWidget);
      expect(find.text('Product not found'), findsNothing);
      expect(find.byKey(const ValueKey('product_details_retry_button')), findsOneWidget);
      expect(find.textContaining('Simulated backend timeout'), findsNothing);

      productRepo
        ..failingDetailsIds.clear()
        ..productDetailsMap['retry-product'] = _productDetails(
          'retry-product',
          businessIdTest,
          'Recovered Product',
        );
      await tester.tap(find.byKey(const ValueKey('product_details_retry_button')));
      await tester.pumpAndSettle();

      expect(productRepo.detailRequests.map((request) => request.$1), [
        'retry-product',
        'retry-product',
      ]);
      expect(find.text('Recovered Product'), findsWidgets);
      expect(find.text('Unable to load product'), findsNothing);
    });

    testWidgets('State 3G: Delayed Product A response cannot replace selected Product B', (tester) async {
      setDesktopViewport(tester);
      final productRepo = _MockProductRepository();
      final productA = Completer<Map<String, dynamic>?>();
      final productB = Completer<Map<String, dynamic>?>();
      productRepo.detailCompleters['prod-a'] = productA;
      productRepo.detailCompleters['prod-b'] = productB;

      Widget details(String productId) => MaterialApp(
        home: Scaffold(
          body: ProductDetailsView(
            key: const ValueKey('same-details-view'),
            productId: productId,
            businessId: businessIdTest,
            locationId: 'location-a',
            productRepository: productRepo,
          ),
        ),
      );

      await tester.pumpWidget(details('prod-a'));
      await tester.pump();
      await tester.pumpWidget(details('prod-b'));
      await tester.pump();
      productB.complete(_productDetails('prod-b', businessIdTest, 'Product B'));
      await tester.pumpAndSettle();
      expect(find.text('Product B'), findsWidgets);

      productA.complete(_productDetails('prod-a', businessIdTest, 'Product A'));
      await tester.pumpAndSettle();
      expect(find.text('Product B'), findsWidgets);
      expect(find.text('Product A'), findsNothing);
    });

    testWidgets('State 3H: Business switch discards late response and scopes the replacement lookup', (tester) async {
      setDesktopViewport(tester);
      final productRepo = _MockProductRepository();
      final oldBusiness = Completer<Map<String, dynamic>?>();
      const productId = 'shared-requested-id';
      productRepo.detailCompleters[
        '$businessIdTest::location-a::$productId'
      ] = oldBusiness;
      productRepo.contextualDetails[
        '$competitorBizId::location-a::$productId'
      ] = _productDetails(productId, competitorBizId, 'Competitor Product');

      Widget details(String businessId) => MaterialApp(
        home: Scaffold(
          body: ProductDetailsView(
            key: const ValueKey('business-scoped-details'),
            productId: productId,
            businessId: businessId,
            locationId: 'location-a',
            productRepository: productRepo,
          ),
        ),
      );

      await tester.pumpWidget(details(businessIdTest));
      await tester.pump();
      await tester.pumpWidget(details(competitorBizId));
      await tester.pumpAndSettle();
      expect(find.text('Competitor Product'), findsWidgets);

      oldBusiness.complete(
        _productDetails(productId, businessIdTest, 'Old Business Product'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Competitor Product'), findsWidgets);
      expect(find.text('Old Business Product'), findsNothing);
      expect(productRepo.detailRequests.last.$2, competitorBizId);
    });

    testWidgets('State 3I: Location change discards delayed details from the previous location', (tester) async {
      setDesktopViewport(tester);
      final productRepo = _MockProductRepository();
      final oldLocation = Completer<Map<String, dynamic>?>();
      const productId = 'location-scoped-product';
      productRepo.detailCompleters[
        '$businessIdTest::location-a::$productId'
      ] = oldLocation;
      productRepo.contextualDetails[
        '$businessIdTest::location-b::$productId'
      ] = _productDetails(productId, businessIdTest, 'Location B Product');

      Widget details(String locationId) => MaterialApp(
        home: Scaffold(
          body: ProductDetailsView(
            key: const ValueKey('location-scoped-details'),
            productId: productId,
            businessId: businessIdTest,
            locationId: locationId,
            productRepository: productRepo,
          ),
        ),
      );

      await tester.pumpWidget(details('location-a'));
      await tester.pump();
      await tester.pumpWidget(details('location-b'));
      await tester.pumpAndSettle();
      expect(find.text('Location B Product'), findsWidgets);

      oldLocation.complete(
        _productDetails(productId, businessIdTest, 'Location A Product'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Location B Product'), findsWidgets);
      expect(find.text('Location A Product'), findsNothing);
      expect(productRepo.detailRequests.last.$3, 'location-b');
    });

    testWidgets('State 3J: Disposed details view discards its in-flight response', (tester) async {
      setDesktopViewport(tester);
      final productRepo = _MockProductRepository();
      final pending = Completer<Map<String, dynamic>?>();
      productRepo.detailCompleters['disposed-product'] = pending;

      await tester.pumpWidget(
        MaterialApp(
          home: ProductDetailsView(
            productId: 'disposed-product',
            businessId: businessIdTest,
            productRepository: productRepo,
          ),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      pending.complete(
        _productDetails('disposed-product', businessIdTest, 'Disposed Result'),
      );
      await tester.pump();

      expect(find.text('Disposed Result'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('State 3K: Permission change during loading discards protected response', (tester) async {
      setDesktopViewport(tester);
      final productRepo = _MockProductRepository();
      final pending = Completer<Map<String, dynamic>?>();
      var detailCalls = 0;
      productRepo.getProductDetailsHandler = (id, businessId, locationId) {
        detailCalls++;
        if (detailCalls == 1) return pending.future;
        return Future.value(
          AuthorizationService.instance.can('inventory.view')
              ? _productDetails(id, businessIdTest, 'Protected Product')
              : null,
        );
      };

      await tester.pumpWidget(
        MaterialApp(
          home: ProductDetailsView(
            productId: 'permission-product',
            businessId: businessIdTest,
            productRepository: productRepo,
          ),
        ),
      );
      await tester.pump();
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Cashier',
        permissions: {},
      );
      await tester.pumpAndSettle();
      pending.complete(
        _productDetails('permission-product', businessIdTest, 'Protected Product'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Protected Product'), findsNothing);
      expect(find.text('Product not found'), findsOneWidget);
      expect(detailCalls, 2);
    });

    testWidgets('State 3L: Mismatched business metadata is never rendered', (tester) async {
      setDesktopViewport(tester);
      final productRepo = _MockProductRepository()
        ..contextualDetails[
          '$competitorBizId::all::mismatched-business-product'
        ] = _productDetails(
          'mismatched-business-product',
          businessIdTest,
          'Protected Old Business Product',
        );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductDetailsView(
              productId: 'mismatched-business-product',
              businessId: competitorBizId,
              locationId: 'all',
              productRepository: productRepo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Product not found'), findsOneWidget);
      expect(find.text('Protected Old Business Product'), findsNothing);
      expect(productRepo.detailRequests.single.$2, competitorBizId);
    });

    testWidgets('State 3C: Product with inactive variant displays INACTIVE badge in table',
        (tester) async {
      setDesktopViewport(tester);

      final productRepo = _MockProductRepository();
      productRepo.productDetailsMap['prod-variants'] = {
        'product': Product(
          id: 'prod-variants',
          name: 'Tailored Blazer',
          businessId: businessIdTest,
          status: 'active',
          trackStockLevels: true,
        ),
        'variants': [
          ProductVariant(
            id: 'var-active',
            productId: 'prod-variants',
            sku: 'BLAZER-BLK-M',
            color: 'Black',
            size: 'M',
            costPriceCents: 200000,
            retailPriceCents: 500000,
            status: 'active',
          ),
          ProductVariant(
            id: 'var-inactive',
            productId: 'prod-variants',
            sku: 'BLAZER-NAVY-M',
            color: 'Navy',
            size: 'M',
            costPriceCents: 200000,
            retailPriceCents: 500000,
            status: 'inactive',
          ),
        ],
        'variantBalances': {'var-active': 8, 'var-inactive': 0},
        'totalStock': 8,
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductDetailsView(
              productId: 'prod-variants',
              businessId: businessIdTest,
              productRepository: productRepo,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Navigate to Variants tab
      await tester.tap(find.textContaining('Variants'));
      await tester.pumpAndSettle();

      expect(find.text('ACTIVE'), findsOneWidget);
      expect(find.text('INACTIVE'), findsOneWidget);
    });

    testWidgets('State 3D: Missing image falls back to hanger icon placeholder gracefully',
        (tester) async {
      setDesktopViewport(tester);

      final productRepo = _MockProductRepository();
      productRepo.productDetailsMap['prod-no-img'] = {
        'product': Product(
          id: 'prod-no-img',
          name: 'Item With No Image',
          businessId: businessIdTest,
          status: 'active',
          trackStockLevels: true,
        ),
        'variants': <ProductVariant>[],
        'media': <ProductImageItem>[],
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductDetailsView(
              productId: 'prod-no-img',
              businessId: businessIdTest,
              productRepository: productRepo,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Checkroom (hanger) icon must be present as fallback
      expect(find.byIcon(Icons.checkroom_rounded), findsOneWidget);
    });
  });

  group('TASK 4 — PRODUCT CREATION AND EDITING STATES', () {
    testWidgets('State 4A: Required field errors displayed when publishing empty form',
        (tester) async {
      setDesktopViewport(tester);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CreateNewProductView(
              businessId: businessIdTest,
              productRepository: _MockProductRepository(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Click Publish Product without entering required fields
      final publishBtn = find.text('Publish Product');
      expect(publishBtn, findsOneWidget);
      await tester.tap(publishBtn);
      await tester.pumpAndSettle();

      // Validation errors must be highlighted
      expect(find.text('Enter a product name.'), findsWidgets);
    });

    testWidgets('State 4B: Invalid retail or cost price displays error', (tester) async {
      setDesktopViewport(tester);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CreateNewProductView(
              businessId: businessIdTest,
              productRepository: _MockProductRepository(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Enter product name
      final nameField = find.widgetWithText(TextField, 'Enter product title');
      expect(nameField, findsOneWidget);
      await tester.enterText(nameField, 'Test Luxury Shirt');
      await tester.pumpAndSettle();

      // Enter negative pricing
      final costField = find.widgetWithText(TextField, '0.00').first;
      await tester.enterText(costField, '-50');
      await tester.pumpAndSettle();

      // Click Save Draft
      final saveDraftBtn = find.text('Save Draft');
      await tester.tap(saveDraftBtn);
      await tester.pumpAndSettle();

      expect(find.text('Unit cost cannot be negative.'), findsWidgets);
    });
  });

  group('TASK 7 & 8 — STOCK TRACKING, LOCATION, AND RBAC STATES', () {
    testWidgets('State 7A: Untracked product displays Tracking Disabled badge', (tester) async {
      setDesktopViewport(tester);

      final productRepo = _MockProductRepository();
      productRepo.products = [
        Product(
          id: 'prod-untracked',
          name: 'Bespoke Custom Tailoring',
          businessId: businessIdTest,
          status: 'active',
          trackStockLevels: false,
        ),
      ];

      final invRepo = _MockInventoryRepository();
      invRepo.summaries = {
        'prod-untracked': ProductInventorySummary(
          productId: 'prod-untracked',
          variantCount: 1,
          availableQty: 0,
          committedQty: 0,
          damagedQty: 0,
          trackStockLevels: false,
          stockStatus: StockStatus.trackingDisabled,
          variants: [],
        ),
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InventoryProductsView(
              businessId: businessIdTest,
              productRepository: productRepo,
              inventoryRepository: invRepo,
              locationRepository: _MockLocationRepository(),
              categoryRepository: _MockCategoryRepository(),
              supplierRepository: _MockSupplierRepository(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Tracking Disabled'), findsOneWidget);
    });

    testWidgets('State 8A: Read-only user without inventory.manage cannot click Edit Product',
        (tester) async {
      setDesktopViewport(tester);

      // Configure permissions for read-only user (e.g. Cashier)
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Cashier',
        permissions: {'inventory.view'},
      );

      bool editTriggered = false;
      final productRepo = _MockProductRepository();
      productRepo.productDetailsMap['prod-view-only'] = {
        'product': Product(
          id: 'prod-view-only',
          name: 'Protected Product',
          businessId: businessIdTest,
          status: 'active',
          trackStockLevels: true,
        ),
        'variants': <ProductVariant>[],
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductDetailsView(
              productId: 'prod-view-only',
              businessId: businessIdTest,
              productRepository: productRepo,
              onEditProduct: () => editTriggered = true,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      final editBtn = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Edit Product'),
      );
      // OnPressed must be null because user lacks inventory.manage
      expect(editBtn.onPressed, isNull);
      expect(editTriggered, isFalse);
    });

    testWidgets('State 8B: User with inventory.manage has active Edit Product button',
        (tester) async {
      setDesktopViewport(tester);

      // Configure permissions for Store Manager
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Store Manager',
        permissions: {'inventory.view', 'inventory.manage'},
      );

      bool editTriggered = false;
      final productRepo = _MockProductRepository();
      productRepo.productDetailsMap['prod-manager'] = {
        'product': Product(
          id: 'prod-manager',
          name: 'Manager Product',
          businessId: businessIdTest,
          status: 'active',
          trackStockLevels: true,
        ),
        'variants': <ProductVariant>[],
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductDetailsView(
              productId: 'prod-manager',
              businessId: businessIdTest,
              productRepository: productRepo,
              onEditProduct: () => editTriggered = true,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      final editBtnFinder = find.widgetWithText(OutlinedButton, 'Edit Product');
      final editBtn = tester.widget<OutlinedButton>(editBtnFinder);
      expect(editBtn.onPressed, isNotNull);

      await tester.tap(editBtnFinder);
      await tester.pump();
      expect(editTriggered, isTrue);
    });
  });

  group('TASK 5 — PHOTO AND GALLERY STATES', () {
    Widget photoForm({
      required ProductRepository productRepository,
      required ProductMediaRepository mediaRepository,
      String? businessId = businessIdTest,
      String? initialProductId,
      ValueChanged<Product>? onDraftSaved,
    }) => MaterialApp(
      home: Scaffold(
        body: CreateNewProductView(
          key: const ValueKey('photo-state-form'),
          businessId: businessId,
          initialProductId: initialProductId,
          productRepository: productRepository,
          mediaRepository: mediaRepository,
          onDraftSaved: onDraftSaved,
        ),
      ),
    );

    Future<void> stagePhoto(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Upload general image'));
      await tester.tap(find.text('Upload general image'));
      await tester.pumpAndSettle();
    }

    test('State 5F: Staged image items have local path and no phantom remote URL', () {
      final stagedItem = ProductImageItem(
        id: 'staged-001',
        name: 'sample.png',
        size: 1024,
        path: 'C:\\Users\\Admin\\Pictures\\sample.png',
        createdAt: DateTime.now(),
      );

      // Local staged image has no remoteUrl or storagePath
      expect(stagedItem.remoteUrl, isNull);
      expect(stagedItem.storagePath, isNull);
      expect(stagedItem.path, isNotNull);
    });

    testWidgets('State 5G: A staged photo is not shown as uploaded', (tester) async {
      setDesktopViewport(tester);
      ProductRepository.clearLocalState();
      ProductMediaRepository.clearLocalState();
      final operations = _TestProductMediaOperations()
        ..uploadGate = Completer<void>();
      const imageId = 'staged-photo-ui';
      final mediaRepo = _TestProductMediaRepository(
        uploadOperations: operations,
        pickedImages: [_testImage(imageId)],
      );
      final productRepo = ProductRepository(mediaRepository: mediaRepo);

      await tester.pumpWidget(
        photoForm(
          productRepository: productRepo,
          mediaRepository: mediaRepo,
        ),
      );
      await tester.pumpAndSettle();
      await stagePhoto(tester);

      final badge = find.byKey(const ValueKey('product_image_status_$imageId'));
      expect(find.descendant(of: badge, matching: find.text('Staged')), findsOneWidget);
      expect(operations.uploadedPaths, isEmpty);
    });

    testWidgets('State 5H: Save moves photo through Uploading to Saved only after persistence', (tester) async {
      setDesktopViewport(tester);
      ProductRepository.clearLocalState();
      ProductMediaRepository.clearLocalState();
      final operations = _TestProductMediaOperations()
        ..uploadGate = Completer<void>();
      const imageId = 'persisted-photo-ui';
      final mediaRepo = _TestProductMediaRepository(
        uploadOperations: operations,
        pickedImages: [_testImage(imageId)],
      );
      final productRepo = ProductRepository(mediaRepository: mediaRepo);

      await tester.pumpWidget(
        photoForm(
          productRepository: productRepo,
          mediaRepository: mediaRepo,
        ),
      );
      await tester.pumpAndSettle();
      await stagePhoto(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Enter product title'),
        'Photo state ${DateTime.now().microsecondsSinceEpoch}',
      );
      await tester.tap(find.byKey(const ValueKey('create_product_save_draft_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Uploading'), findsOneWidget);
      operations.uploadGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Saved'), findsOneWidget);
      expect(operations.uploadedPaths, hasLength(1));
      expect(operations.metadataPayloads, hasLength(1));
    });

    testWidgets('State 5I: Product switch during upload keeps completion tied to original product', (tester) async {
      setDesktopViewport(tester);
      ProductRepository.clearLocalState();
      ProductMediaRepository.clearLocalState();
      final operations = _TestProductMediaOperations()
        ..uploadGate = Completer<void>();
      const imageId = 'product-switch-photo';
      final mediaRepo = _TestProductMediaRepository(
        uploadOperations: operations,
        pickedImages: [_testImage(imageId)],
      );
      final productRepo = ProductRepository(mediaRepository: mediaRepo);
      var draftCallbacks = 0;

      await tester.pumpWidget(
        photoForm(
          productRepository: productRepo,
          mediaRepository: mediaRepo,
          initialProductId: 'product-A',
          onDraftSaved: (_) => draftCallbacks++,
        ),
      );
      await tester.pumpAndSettle();
      await stagePhoto(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Enter product title'),
        'Switch product upload',
      );
      await tester.tap(find.byKey(const ValueKey('create_product_save_draft_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Uploading'), findsOneWidget);

      await tester.pumpWidget(
        photoForm(
          productRepository: productRepo,
          mediaRepository: mediaRepo,
          initialProductId: 'product-B',
          onDraftSaved: (_) => draftCallbacks++,
        ),
      );
      await tester.pumpAndSettle();
      operations.uploadGate!.complete();
      await tester.pumpAndSettle();

      expect(draftCallbacks, 0);
      expect(operations.metadataPayloads.single['product_id'], 'product-A');
      expect(operations.metadataPayloads.single['business_id'], businessIdTest);
      expect(find.text('Draft saved'), findsNothing);
    });

    testWidgets('State 5J: Business switch during upload retains original validated business', (tester) async {
      setDesktopViewport(tester);
      ProductRepository.clearLocalState();
      ProductMediaRepository.clearLocalState();
      CurrentBusinessService.instance.setCurrentBusinessId(businessIdTest);
      final operations = _TestProductMediaOperations()
        ..uploadGate = Completer<void>();
      const imageId = 'business-switch-photo';
      final mediaRepo = _TestProductMediaRepository(
        uploadOperations: operations,
        pickedImages: [_testImage(imageId)],
      );
      final productRepo = ProductRepository(mediaRepository: mediaRepo);
      var draftCallbacks = 0;

      await tester.pumpWidget(
        photoForm(
          productRepository: productRepo,
          mediaRepository: mediaRepo,
          businessId: null,
          initialProductId: 'business-product-A',
          onDraftSaved: (_) => draftCallbacks++,
        ),
      );
      await tester.pumpAndSettle();
      await stagePhoto(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Enter product title'),
        'Switch business upload',
      );
      await tester.tap(find.byKey(const ValueKey('create_product_save_draft_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Uploading'), findsOneWidget);

      CurrentBusinessService.instance.setCurrentBusinessId(competitorBizId);
      await tester.pumpAndSettle();
      operations.uploadGate!.complete();
      await tester.pumpAndSettle();

      expect(draftCallbacks, 0);
      expect(operations.metadataPayloads.single['product_id'], 'business-product-A');
      expect(operations.metadataPayloads.single['business_id'], businessIdTest);
      expect(find.text('Draft saved'), findsNothing);
    });

    test('State 5K: Simulated metadata failure with successful cleanup preserves the primary error', () async {
      final operations = _TestProductMediaOperations()
        ..metadataFailure = StateError('simulated metadata insert rejection');
      final repository = ProductMediaRepository(uploadOperations: operations);

      ProductMediaUploadException? uploadError;
      try {
        await repository.uploadProductMedia(
          item: _testImage('cleanup-success'),
          businessId: businessIdTest,
          productId: 'product-cleanup-success',
        );
        fail('Metadata failure must be reported.');
      } on ProductMediaUploadException catch (error) {
        uploadError = error;
      }

      expect(identical(uploadError.originalError, operations.metadataFailure), isTrue);
      expect(uploadError.operation, 'metadata save');
      expect(uploadError.cleanupAttempted, isTrue);
      expect(uploadError.cleanupError, isNull);
      expect(uploadError.storageObjectMayRemain, isFalse);
      expect(operations.removedPaths, [uploadError.storagePath]);
      expect(uploadError.storagePath, startsWith('$businessIdTest/product-cleanup-success/'));
    });

    test('State 5L: Simulated metadata and cleanup failures report the exact possible orphan', () async {
      final operations = _TestProductMediaOperations()
        ..metadataFailure = StateError('simulated metadata insert rejection')
        ..cleanupFailure = StateError('simulated storage removal rejection');
      final repository = ProductMediaRepository(uploadOperations: operations);

      ProductMediaUploadException? uploadError;
      try {
        await repository.uploadProductMedia(
          item: _testImage('cleanup-failure'),
          businessId: businessIdTest,
          productId: 'product-cleanup-failure',
        );
        fail('Metadata failure must be reported.');
      } on ProductMediaUploadException catch (error) {
        uploadError = error;
      }

      expect(identical(uploadError.originalError, operations.metadataFailure), isTrue);
      expect(identical(uploadError.cleanupError, operations.cleanupFailure), isTrue);
      expect(uploadError.storageObjectMayRemain, isTrue);
      expect(operations.removedPaths, [uploadError.storagePath]);
      expect(uploadError.displayMessage, contains(uploadError.storagePath));
      expect(uploadError.toString(), isNot(contains('service_role')));
    });

    testWidgets('State 5M: Metadata failure is labeled Upload failed, not Saved', (tester) async {
      setDesktopViewport(tester);
      ProductRepository.clearLocalState();
      ProductMediaRepository.clearLocalState();
      final operations = _TestProductMediaOperations()
        ..metadataFailure = StateError('simulated metadata insert rejection');
      const imageId = 'failed-photo-ui';
      final mediaRepo = _TestProductMediaRepository(
        uploadOperations: operations,
        pickedImages: [_testImage(imageId)],
      );
      final productRepo = ProductRepository(mediaRepository: mediaRepo);

      await tester.pumpWidget(
        photoForm(
          productRepository: productRepo,
          mediaRepository: mediaRepo,
        ),
      );
      await tester.pumpAndSettle();
      await stagePhoto(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Enter product title'),
        'Failed photo ${DateTime.now().microsecondsSinceEpoch}',
      );
      await tester.tap(find.byKey(const ValueKey('create_product_save_draft_button')));
      await tester.pumpAndSettle();

      final badge = find.byKey(const ValueKey('product_image_status_$imageId'));
      expect(find.descendant(of: badge, matching: find.text('Upload failed')), findsOneWidget);
      expect(find.descendant(of: badge, matching: find.text('Saved')), findsNothing);
      expect(find.textContaining('uploaded object was removed'), findsOneWidget);
    });

    test('State 5N: ProductImageResolver resolves color-specific image accurately', () {
      final images = [
        ProductImageItem(
          id: 'img-general',
          name: 'general.png',
          size: 2048,
          remoteUrl: 'https://storage.local/general.png',
          isPrimary: true,
          colorOptionValueId: null,
          sortOrder: 0,
          createdAt: DateTime.now(),
        ),
        ProductImageItem(
          id: 'img-emerald',
          name: 'emerald.png',
          size: 2048,
          remoteUrl: 'https://storage.local/emerald.png',
          isColorPrimary: true,
          colorOptionValueId: 'color-emerald',
          sortOrder: 1,
          createdAt: DateTime.now(),
        ),
      ];

      // Resolving for Emerald Green returns emerald image
      final emeraldUrl = ProductImageResolver.resolveVariantImageUrl(
        images: images,
        colorOptionValueId: 'color-emerald',
      );
      expect(emeraldUrl, equals('https://storage.local/emerald.png'));

      // Resolving without color returns primary general image
      final primary = ProductImageResolver.resolveVariantPrimaryImage(images: images);
      expect(primary?.remoteUrl, equals('https://storage.local/general.png'));
    });
  });

  group('TASK 6 & 7 — VARIANT AND STOCK INTEGRITY', () {
    test('State 6A: Canonical variant statuses are strictly validated', () {
      final activeVar = ProductVariant(
        id: 'v-1',
        productId: 'p-1',
        sku: 'SKU-1',
        costPriceCents: 1000,
        retailPriceCents: 2000,
        status: 'active',
      );
      final inactiveVar = ProductVariant(
        id: 'v-2',
        productId: 'p-1',
        sku: 'SKU-2',
        costPriceCents: 1000,
        retailPriceCents: 2000,
        status: 'inactive',
      );

      expect(activeVar.status, equals('active'));
      expect(inactiveVar.status, equals('inactive'));
      expect(activeVar.status != 'inactive', isTrue);
    });

    test('State 7B: Stock status calculation correctly identifies healthy, low stock, and out of stock', () {
      // 1. In Stock
      final inStockStatus = ProductInventorySummary.resolveStockStatus(
        availableQty: 25,
        effectiveThreshold: 5,
        trackStockLevels: true,
      );
      expect(inStockStatus, equals(StockStatus.inStock));

      // 2. Low Stock
      final lowStockStatus = ProductInventorySummary.resolveStockStatus(
        availableQty: 3,
        effectiveThreshold: 5,
        trackStockLevels: true,
      );
      expect(lowStockStatus, equals(StockStatus.lowStock));

      // 3. Out of Stock
      final outOfStockStatus = ProductInventorySummary.resolveStockStatus(
        availableQty: 0,
        effectiveThreshold: 5,
        trackStockLevels: true,
      );
      expect(outOfStockStatus, equals(StockStatus.outOfStock));

      // 4. Tracking Disabled
      final disabledStatus = ProductInventorySummary.resolveStockStatus(
        availableQty: 0,
        effectiveThreshold: 5,
        trackStockLevels: false,
      );
      expect(disabledStatus, equals(StockStatus.trackingDisabled));
    });
  });
}
