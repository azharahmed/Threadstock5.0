// test/stock_counts_compact_visibility_offline_test.dart
//
// Focused offline widget tests for:
// 1. Stock Count button visibility at 800x600 viewport with AppShell sidebar present (~512px available width).
// 2. Unclipped geometry and hit-testable click navigation to ActiveStockCountView.
// 3. Wide desktop layout (1280x800) responsiveness.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:threadstock/app/router/app_router.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/stock_count_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/stock_count.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/inventory/presentation/widgets/active_stock_count_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';

const String testBizId = '00000000-0000-0000-0000-000000000001';
const String testLocationId = '11111111-1111-1111-1111-111111111111';

final StockLocation testLocation = StockLocation(
  id: testLocationId,
  businessId: testBizId,
  name: 'Stage2 QA Vault',
  city: 'London',
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
);

class CompactMockProductRepo extends ProductRepository {
  @override
  Future<List<Product>> getProducts({
    String? businessId,
    bool onlyActive = true,
  }) async => [];
}

class CompactMockStockCountRepo extends StockCountRepository {
  int getStockCountsCalls = 0;

  @override
  Future<List<StockCount>> getStockCounts({
    String? businessId,
    String? status,
    String? locationId,
    int limit = 20,
  }) async {
    getStockCountsCalls++;
    return [];
  }
}

void main() {
  setUp(() {
    CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
    LocationRepository.setLocationsForTesting(testBizId, [testLocation]);

    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      locationScope: 'all',
      permissions: {
        'inventory.view',
        'inventory.adjust',
        'inventory.manage',
      },
    );
  });

  tearDown(() {
    LocationRepository.clearTestingLocations();
    AuthorizationService.instance.resetForTesting();
  });

  group('Inventory Header Compact Viewport with Real AppShell', () {
    testWidgets('Stock Count button is completely unclipped, fully within screen bounds, and tap-navigable at 800x600', (WidgetTester tester) async {
      // 1. Establish 800x600 logical client viewport
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // 2. Mount REAL AppShell starting on Inventory (index 1)
      await tester.pumpWidget(
        const MaterialApp(
          debugShowCheckedModeBanner: false,
          home: AppShell(
            initialIndex: 1,
            currentRoute: AppRoutes.inventory,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 3. Verify real AppShell and InventoryProductsView are mounted
      final inventoryViewFinder = find.byType(InventoryProductsView);
      expect(find.byType(AppShell), findsOneWidget);
      expect(inventoryViewFinder, findsOneWidget);

      // Measure the actual visible content area of InventoryProductsView inside AppShell
      final contentRenderBox = tester.renderObject(inventoryViewFinder) as RenderBox;
      final contentOrigin = contentRenderBox.localToGlobal(Offset.zero);
      final contentSize = contentRenderBox.size;
      final contentRect = contentOrigin & contentSize;

      // In an 800x600 viewport, the visible content area sits adjacent to the AppShell sidebar
      expect(contentRect.left, greaterThanOrEqualTo(200.0),
          reason: 'Visible content area must sit to the right of the sidebar');
      expect(contentRect.right, lessThanOrEqualTo(800.0),
          reason: 'Visible content area must not exceed viewport width');
      expect(contentRect.top, greaterThanOrEqualTo(0.0),
          reason: 'Visible content area top must be non-negative');
      expect(contentRect.bottom, lessThanOrEqualTo(600.0),
          reason: 'Visible content area bottom must not exceed viewport height');

      // 4. Locate Stock Count button by key and text
      final stockCountFinder = find.byKey(const ValueKey('inventory_stock_count_action_button'));
      expect(stockCountFinder, findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Stock Count'), findsOneWidget);

      // 5. Verify all four edges of Stock Count button against the actual visible content area
      final stockRenderBox = tester.renderObject(stockCountFinder) as RenderBox;
      final stockPos = stockRenderBox.localToGlobal(Offset.zero);
      final stockSize = stockRenderBox.size;
      final stockRect = stockPos & stockSize;

      expect(stockRect.left, greaterThanOrEqualTo(contentRect.left),
          reason: 'Stock Count button left edge must be within visible content area');
      expect(stockRect.right, lessThanOrEqualTo(contentRect.right),
          reason: 'Stock Count button right edge must be within visible content area (not clipped)');
      expect(stockRect.top, greaterThanOrEqualTo(contentRect.top),
          reason: 'Stock Count button top edge must be within visible content area');
      expect(stockRect.bottom, lessThanOrEqualTo(contentRect.bottom),
          reason: 'Stock Count button bottom edge must be within visible content area');
      expect(stockSize.width, greaterThanOrEqualTo(100.0),
          reason: 'Stock Count button must have full unclipped width and show full label');
      expect(stockSize.height, greaterThanOrEqualTo(32.0),
          reason: 'Stock Count button must have readable touch target height');

      // 6. Verify all four edges of Add Product button against the actual visible content area
      final addProductFinder = find.byKey(const ValueKey('inventory_add_product_action_button'));
      expect(addProductFinder, findsOneWidget);
      final addRenderBox = tester.renderObject(addProductFinder) as RenderBox;
      final addPos = addRenderBox.localToGlobal(Offset.zero);
      final addSize = addRenderBox.size;
      final addRect = addPos & addSize;

      expect(addRect.left, greaterThanOrEqualTo(contentRect.left),
          reason: 'Add Product button left edge must be within visible content area');
      expect(addRect.right, lessThanOrEqualTo(contentRect.right),
          reason: 'Add Product button right edge must be within visible content area (not clipped)');
      expect(addRect.top, greaterThanOrEqualTo(contentRect.top),
          reason: 'Add Product button top edge must be within visible content area');
      expect(addRect.bottom, lessThanOrEqualTo(contentRect.bottom),
          reason: 'Add Product button bottom edge must be within visible content area');
      expect(addSize.width, greaterThanOrEqualTo(100.0),
          reason: 'Add Product button must have full unclipped width');
      expect(addSize.height, greaterThanOrEqualTo(32.0),
          reason: 'Add Product button must have readable touch target height');

      // 7. Verify Stock Count is hit-testable before tapping
      expect(stockCountFinder.hitTestable(), findsOneWidget,
          reason: 'Stock Count button must be hit-testable in compact viewport');
      final stockCenter = tester.getCenter(stockCountFinder);
      final hitResult = tester.hitTestOnBinding(stockCenter);
      expect(hitResult.path.any((entry) => entry.target == stockRenderBox), isTrue,
          reason: 'Hit test at Stock Count button center must resolve directly to its RenderBox');

      // 8. Tap Stock Count button and verify seamless navigation into ActiveStockCountView inside AppShell
      await tester.tap(stockCountFinder);
      await tester.pumpAndSettle();

      expect(find.byType(ActiveStockCountView), findsOneWidget);
    });

    testWidgets('Header adapts cleanly at wide desktop viewport (1280x800) inside real AppShell', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const MaterialApp(
          debugShowCheckedModeBanner: false,
          home: AppShell(
            initialIndex: 1,
            currentRoute: AppRoutes.inventory,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final inventoryViewFinder = find.byType(InventoryProductsView);
      expect(find.byType(AppShell), findsOneWidget);
      expect(inventoryViewFinder, findsOneWidget);

      final contentRenderBox = tester.renderObject(inventoryViewFinder) as RenderBox;
      final contentRect = contentRenderBox.localToGlobal(Offset.zero) & contentRenderBox.size;

      final stockCountFinder = find.byKey(const ValueKey('inventory_stock_count_action_button'));
      expect(stockCountFinder, findsOneWidget);

      final stockRenderBox = tester.renderObject(stockCountFinder) as RenderBox;
      final stockRect = stockRenderBox.localToGlobal(Offset.zero) & stockRenderBox.size;

      expect(stockRect.left, greaterThanOrEqualTo(contentRect.left));
      expect(stockRect.right, lessThanOrEqualTo(contentRect.right));
      expect(stockRect.top, greaterThanOrEqualTo(contentRect.top));
      expect(stockRect.bottom, lessThanOrEqualTo(contentRect.bottom));

      expect(stockCountFinder.hitTestable(), findsOneWidget);

      await tester.tap(stockCountFinder);
      await tester.pumpAndSettle();
      expect(find.byType(ActiveStockCountView), findsOneWidget);
    });
  });
}
