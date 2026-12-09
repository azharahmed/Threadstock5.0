import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';

void main() {
  const businessId = '0a5bf60e-c2d9-4dda-a341-92609fdb3af0';
  const elegantLocationId = 'bc25d128-a3ea-4f25-b782-7fa2300e2ffc';
  const winstLocationId = '1990e9a2-d311-4618-8f1d-1e8598a87308';

  final locElegant = StockLocation(
    id: elegantLocationId,
    businessId: businessId,
    name: 'elegant',
    locationType: 'retail_store',
    status: 'active',
    city: 'Bengaluru',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final locWinst = StockLocation(
    id: winstLocationId,
    businessId: businessId,
    name: 'Winst sai kalyan',
    locationType: 'warehouse',
    status: 'active',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  const product4Id = 'prod-4444-4444-4444';
  const variant4Id = 'var-4444-4444-4444';

  final product4 = Product(
    id: product4Id,
    businessId: businessId,
    name: 'Product4',
    status: 'active',
    trackStockLevels: true,
    lowStockThreshold: 5,
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  const variant4 = ProductVariant(
    id: variant4Id,
    productId: product4Id,
    sku: 'BR-PRO-97589-BLK-XS',
    retailPriceCents: 249900,
    costPriceCents: 99900,
    status: 'active',
    color: 'Black',
    size: 'XS',
  );

  setUp(() {
    LocationRepository.clearLocalState();
    ProductRepository.clearLocalState();
    CurrentBusinessService.instance.clear();
    AppPreferencesService.resetForTesting();

    CurrentBusinessService.instance.setCurrentBusiness(
      Business(
        id: businessId,
        ownerUserId: 'owner-user-1',
        legalName: 'ThreadStock Fashion Pvt Ltd',
        businessType: 'retail',
        countryCode: 'IN',
        currencyCode: 'INR',
        locationRange: '2-5',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );

    LocationRepository.setMockLocations(businessId, [locElegant, locWinst]);

    ProductRepository.addFallbackProduct(product4);
    ProductRepository.addFallbackVariant(product4Id, variant4);

    // Live backend facts:
    // elegant has 0 inventory balances
    // Winst sai kalyan has 96 units for Product4
    ProductRepository.setFallbackInventory('${variant4Id}_$winstLocationId', 96);
  });

  tearDown(() {
    LocationRepository.clearLocalState();
    ProductRepository.clearLocalState();
    CurrentBusinessService.instance.clear();
  });

  Widget buildTestWidget({
    String? locationId,
    VoidCallback? onAdjustStock,
    void Function({
      required String productId,
      required String productName,
      String? sku,
      String? variantId,
      String? variantName,
      String? supplierId,
      String? supplierName,
      String? locationId,
      int? costPrice,
      int? available,
    })? onReplenish,
    void Function({
      required String productId,
      required String productName,
      String? sourceLocationName,
      String? destinationLocationName,
      String? sourceLocationId,
      String? destinationLocationId,
      String? variantId,
    })? onTransfer,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 1400,
          height: 900,
          child: InventoryProductsView(
            businessId: businessId,
            locationId: locationId,
            onAdjustStock: onAdjustStock,
            onReplenish: onReplenish,
            onTransfer: onTransfer,
          ),
        ),
      ),
    );
  }

  group('THREADSTOCK 5.0 — INVENTORY LOCATION EMPTY-STATE CLARITY TESTS', () {
    testWidgets(
      '1 & 7. Product4 panel at elegant shows "No stock at elegant" and NEVER says "across locations"',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));

        // Selected location: elegant
        CurrentBusinessService.instance.setCurrentLocationId(elegantLocationId);
        CurrentBusinessService.instance.setCurrentInventoryLocationId(elegantLocationId);

        await tester.pumpWidget(buildTestWidget(locationId: elegantLocationId));
        await tester.pumpAndSettle();

        // 1. Verify Product4 row shows 0 available and Out of Stock in the table
        expect(find.text('Product4'), findsWidgets);
        expect(find.text('0'), findsWidgets);
        expect(find.text('Out of Stock'), findsWidgets);

        // Open Product4 drawer by tapping on the row
        await tester.tap(find.text('Product4').first);
        await tester.pumpAndSettle();

        // 2. Selected product title: "No stock at elegant"
        expect(find.text('No stock at elegant'), findsOneWidget);

        // 3. Helper text must NOT say "across locations"
        expect(
          find.text(
            'Stock tracking is active, but this product has no inventory balance at the selected location.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('across locations'), findsNothing);

        // 4. Available stock stat row in the drawer remains 0 units (scoped to elegant)
        expect(find.text('0 units'), findsWidgets);
      },
    );

    testWidgets(
      '2. Location-scoped status: elegant is Out of Stock (0 units), Winst is In Stock (96 units)',
      (tester) async {
        final invRepo = InventoryRepository();

        // elegant summaries: 0 available, Out of Stock
        final elegantSummaries = await invRepo.getProductInventorySummaries(
          businessId: businessId,
          locationId: elegantLocationId,
        );
        expect(elegantSummaries[product4Id]?.availableQty, 0);
        expect(elegantSummaries[product4Id]?.stockStatusLabel, 'Out of Stock');

        // Winst summaries: 96 available, In Stock
        final winstSummaries = await invRepo.getProductInventorySummaries(
          businessId: businessId,
          locationId: winstLocationId,
        );
        expect(winstSummaries[product4Id]?.availableQty, 96);
        expect(winstSummaries[product4Id]?.stockStatusLabel, 'In Stock');
      },
    );

    testWidgets(
      '3. Optional cross-location context: shows "Stock available at other locations" with "Winst sai kalyan — 96 units"',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));

        CurrentBusinessService.instance.setCurrentLocationId(elegantLocationId);
        CurrentBusinessService.instance.setCurrentInventoryLocationId(elegantLocationId);

        await tester.pumpWidget(buildTestWidget(locationId: elegantLocationId));
        await tester.pumpAndSettle();

        // Open Product4 drawer
        await tester.tap(find.text('Product4').first);
        await tester.pumpAndSettle();

        // Informational hint container
        expect(find.byKey(const ValueKey('cross_location_stock_hint')), findsOneWidget);
        expect(find.text('Stock available at other locations'), findsOneWidget);
        expect(find.text('Winst sai kalyan — 96 units'), findsOneWidget);

        // Verify available stock does NOT aggregate other locations
        expect(find.text('Available Stock'), findsOneWidget);
        // Under Available Stock stat row, the value is "0 units", not 96
        expect(find.text('0 units'), findsWidgets);
      },
    );

    testWidgets(
      '4. Add Stock button opens approved stock-adjustment flow without cloning from other locations',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));

        bool adjustStockCalled = false;
        CurrentBusinessService.instance.setCurrentLocationId(elegantLocationId);
        CurrentBusinessService.instance.setCurrentInventoryLocationId(elegantLocationId);

        await tester.pumpWidget(
          buildTestWidget(
            locationId: elegantLocationId,
            onAdjustStock: () {
              adjustStockCalled = true;
            },
          ),
        );
        await tester.pumpAndSettle();

        // Open Product4 drawer
        await tester.tap(find.text('Product4').first);
        await tester.pumpAndSettle();

        // Tap Add Stock button in the empty stock card
        final addStockBtn = find.byKey(const ValueKey('add_stock_btn'));
        expect(addStockBtn, findsOneWidget);
        await tester.tap(addStockBtn);
        await tester.pumpAndSettle();

        expect(adjustStockCalled, isTrue);

        // Verify inventory at elegant was NOT automatically modified or cloned
        expect(ProductRepository.localFallbackInventory['${variant4Id}_$elegantLocationId'], isNull);
      },
    );

    testWidgets(
      '5. Replenish offers real transfer workflow (Source: Winst sai kalyan -> Destination: elegant) and PO option',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));

        String? transferSource;
        String? transferDest;
        String? transferProduct;

        CurrentBusinessService.instance.setCurrentLocationId(elegantLocationId);
        CurrentBusinessService.instance.setCurrentInventoryLocationId(elegantLocationId);

        await tester.pumpWidget(
          buildTestWidget(
            locationId: elegantLocationId,
            onTransfer: ({
              required String productId,
              required String productName,
              String? sourceLocationName,
              String? destinationLocationName,
              String? sourceLocationId,
              String? destinationLocationId,
              String? variantId,
            }) {
              transferProduct = productName;
              transferSource = sourceLocationName;
              transferDest = destinationLocationName;
            },
          ),
        );
        await tester.pumpAndSettle();

        // Open Product4 drawer
        await tester.tap(find.text('Product4').first);
        await tester.pumpAndSettle();

        // Tap Replenish button
        final replenishBtn = find.byKey(const ValueKey('replenish_stock_btn_empty'));
        expect(replenishBtn, findsOneWidget);
        await tester.tap(replenishBtn);
        await tester.pumpAndSettle();

        // Replenish dialog opens with both transfer and PO options
        expect(find.text('Replenish Product4'), findsOneWidget);
        expect(find.byKey(const ValueKey('replenish_option_transfer')), findsOneWidget);
        expect(find.byKey(const ValueKey('replenish_option_po')), findsOneWidget);
        expect(find.text('Transfer from Winst sai kalyan'), findsOneWidget);

        // Tap Transfer option
        await tester.tap(find.byKey(const ValueKey('replenish_option_transfer')));
        await tester.pumpAndSettle();

        // Verified: Transfer workflow received Source: Winst sai kalyan, Destination: elegant
        expect(transferProduct, 'Product4');
        expect(transferSource, 'Winst sai kalyan');
        expect(transferDest, 'elegant');
      },
    );

    testWidgets(
      '6. Location switch: switching from elegant to Winst sai kalyan immediately returns 96 available and In Stock',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));

        // Start at elegant
        CurrentBusinessService.instance.setCurrentLocationId(elegantLocationId);
        CurrentBusinessService.instance.setCurrentInventoryLocationId(elegantLocationId);

        await tester.pumpWidget(buildTestWidget(locationId: elegantLocationId));
        await tester.pumpAndSettle();

        // elegant: 0 available in table, Out of Stock
        expect(find.text('Product4'), findsWidgets);
        expect(find.text('0'), findsWidgets);
        expect(find.text('Out of Stock'), findsWidgets);

        // Switch to Winst sai kalyan
        CurrentBusinessService.instance.setCurrentLocationId(winstLocationId);
        CurrentBusinessService.instance.setCurrentInventoryLocationId(winstLocationId);

        await tester.pumpWidget(buildTestWidget(locationId: winstLocationId));
        await tester.pumpAndSettle();

        // Winst sai kalyan: 96 available in table, In Stock status badge displayed
        expect(find.text('Product4'), findsWidgets);
        expect(find.text('96'), findsWidgets);
        // "In Stock" appears in filter dropdown item + product status badge
        expect(find.text('In Stock'), findsNWidgets(2));
        // "Out of Stock" appears only in the filter dropdown menu option (not as a product badge)
        expect(find.text('Out of Stock'), findsOneWidget);
      },
    );
  });
}
