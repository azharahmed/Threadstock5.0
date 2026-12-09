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
import 'package:threadstock/features/sales/presentation/active_sale_session.dart';

void main() {
  const bizId = '863b4f7b-7a8e-4ffa-a4aa-e4cd453613af';
  const bizId2 = '77777777-7777-7777-7777-777777777777';

  const locFcdId = 'fcd-loc-uuid-1111-111111111111';
  const locWinstId = 'winst-loc-uuid-2222-222222222222';
  const locInactiveId = 'inactive-loc-uuid-3333-333333333333';

  final locFcd = StockLocation(
    id: locFcdId,
    businessId: bizId,
    name: 'fcd',
    locationType: 'retail_store',
    status: 'active',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final locWinst = StockLocation(
    id: locWinstId,
    businessId: bizId,
    name: 'winst sai kalyan',
    locationType: 'warehouse',
    status: 'active',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  final locInactive = StockLocation(
    id: locInactiveId,
    businessId: bizId,
    name: 'closed store',
    locationType: 'retail_store',
    status: 'inactive',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );

  setUp(() {
    LocationRepository.clearLocalState();
    ProductRepository.clearLocalState();
    ActiveSaleSession.instance.clear();
    CurrentBusinessService.instance.clear();
    AppPreferencesService.resetForTesting();

    CurrentBusinessService.instance.setCurrentBusiness(
      Business(
        id: bizId,
        ownerUserId: 'owner-user-1',
        legalName: 'ThreadStock Demo Corp',
        businessType: 'retail',
        countryCode: 'IN',
        currencyCode: 'INR',
        locationRange: '2-5',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );

    LocationRepository.setMockLocations(bizId, [locFcd, locWinst, locInactive]);
  });

  tearDown(() {
    LocationRepository.clearLocalState();
    ProductRepository.clearLocalState();
    ActiveSaleSession.instance.clear();
    CurrentBusinessService.instance.clear();
  });

  group('THREADSTOCK INVENTORY LOCATION SWITCHER TESTS', () {
    test(
      '1. Active locations loaded dynamically: excludes inactive and other businesses',
      () async {
        final locRepo = LocationRepository();
        final activeLocs = await locRepo.getLocations(
          businessId: bizId,
          onlyActive: true,
        );

        // Only active locations for this business are returned
        expect(activeLocs.length, 2);
        expect(
          activeLocs.map((l) => l.name).toSet(),
          containsAll(['fcd', 'winst sai kalyan']),
        );
        expect(activeLocs.any((l) => l.status == 'inactive'), isFalse);

        // Different business with no locations returns empty
        final otherLocs = await locRepo.getLocations(
          businessId: bizId2,
          onlyActive: true,
        );
        expect(otherLocs, isEmpty);
      },
    );

    test('2. All Locations aggregation vs Single-location filtering', () async {
      final invRepo = InventoryRepository();

      final product1 = Product(
        id: 'prod-001',
        businessId: bizId,
        name: 'Product 1',
        trackStockLevels: true,
        lowStockThreshold: 10,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      final variantA = ProductVariant(
        id: 'var-001',
        productId: 'prod-001',
        sku: 'TS-P1-VAR-A',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      ProductRepository.addFallbackProduct(product1);
      ProductRepository.addFallbackVariant('prod-001', variantA);

      // 100 at Store A (fcd), 0 at Store B (winst sai kalyan)
      ProductRepository.setFallbackInventory('var-001_$locFcdId', 100);

      // 1. All Locations query (locationId: null or 'all')
      final allSummaries = await invRepo.getProductInventorySummaries(
        businessId: bizId,
        locationId: 'all',
      );
      expect(allSummaries['prod-001']?.availableQty, 100);

      // 2. Single location query for fcd
      final fcdSummaries = await invRepo.getProductInventorySummaries(
        businessId: bizId,
        locationId: locFcdId,
      );
      expect(fcdSummaries['prod-001']?.availableQty, 100);

      // 3. Single location query for winst sai kalyan (missing balance shows 0, not borrowing from fcd)
      final winstSummaries = await invRepo.getProductInventorySummaries(
        businessId: bizId,
        locationId: locWinstId,
      );
      expect(winstSummaries['prod-001']?.availableQty, 0);
    });

    test(
      '3. Shared currentLocation state and persistence across business scopes',
      () async {
        // Set location to winst sai kalyan
        CurrentBusinessService.instance.setCurrentLocationId(locWinstId);
        expect(CurrentBusinessService.instance.currentLocationId, locWinstId);
        expect(CurrentBusinessService.instance.isAllLocations, isFalse);

        // Persisted selection was saved
        final persisted = AppPreferencesService.instance.getCurrentLocationId(
          bizId,
        );
        expect(persisted, locWinstId);

        // Switch to another business (bizId2)
        CurrentBusinessService.instance.setCurrentBusinessId(bizId2);
        // New business has no saved location -> location is null / not leaked from previous business
        expect(CurrentBusinessService.instance.currentLocationId, isNull);
        expect(CurrentBusinessService.instance.isAllLocations, isTrue);

        // Switch back to bizId -> restored
        CurrentBusinessService.instance.setCurrentBusinessId(bizId);
        expect(CurrentBusinessService.instance.currentLocationId, locWinstId);
      },
    );

    test(
      '4. Sales location unaffected: All Locations cannot be used as concrete POS sale location',
      () async {
        // Set current location to 'all'
        CurrentBusinessService.instance.setCurrentLocationId('all');
        expect(CurrentBusinessService.instance.isAllLocations, isTrue);

        // ActiveSaleSession refuses non-concrete / 'all' location
        expect(ActiveSaleSession.instance.locationId, isNull);
      },
    );

    testWidgets('5. Inventory filter row has NO duplicate location filter', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: InventoryProductsView(locationId: locFcdId)),
        ),
      );
      await tester.pumpAndSettle();

      // Verified remaining filters in the filter row
      expect(find.text('Category'), findsOneWidget);
      expect(find.text('Season'), findsOneWidget);
      expect(find.text('Stock Status'), findsOneWidget);
      expect(find.text('Supplier'), findsOneWidget);

      // Duplicate 'Location' filter label MUST NOT be in the filter row
      expect(find.text('Location'), findsNothing);
    });

    testWidgets(
      '6. Live refresh: changing CurrentBusinessService location notifies InventoryProductsView',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        CurrentBusinessService.instance.setCurrentLocationId('all');

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: InventoryProductsView())),
        );
        await tester.pumpAndSettle();

        // Initially shows scope as across all active locations
        expect(
          find.textContaining('across all active locations'),
          findsOneWidget,
        );

        // Switch location live
        CurrentBusinessService.instance.setCurrentLocationId(locFcdId);
        await tester.pumpAndSettle();

        // Header dynamically updates to reflect single location scope
        expect(find.textContaining('at fcd'), findsOneWidget);
      },
    );
  });
}
