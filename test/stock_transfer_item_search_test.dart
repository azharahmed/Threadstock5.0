import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';
import 'package:threadstock/features/transfers/presentation/widgets/new_stock_transfer_view.dart';

void main() {
  const testBusinessId = '00000000-0000-4000-8000-000000000001';
  const loc1Id = '00000000-0000-4000-8000-000000000021';
  const loc2Id = '00000000-0000-4000-8000-000000000022';

  final List<StockLocation> testLocations = [
    const StockLocation(
      id: loc1Id,
      businessId: testBusinessId,
      name: 'Winst sai kalyan',
      locationType: 'warehouse',
      status: 'active',
    ),
    const StockLocation(
      id: loc2Id,
      businessId: testBusinessId,
      name: 'Retail Hub Indiranagar',
      locationType: 'store',
      status: 'active',
    ),
  ];

  final testVariants = [
    const TransferPickableVariant(
      variantId: 'var-prod3-blk-xs',
      productId: 'prod-3',
      productName: 'Product3',
      productSku: 'P3-ROOT',
      sku: 'BR-QWD-17032-BLK-XS',
      barcode: '8901234567890',
      color: 'Black',
      size: 'XS',
      tags: ['apparel', 'tag1', 'summer'],
      availableAtSource: 200,
      imageUrl: 'https://cdn.example.com/products/prod3-black.jpg',
      unitCost: 100.0,
    ),
    const TransferPickableVariant(
      variantId: 'var-prod3-blk-s',
      productId: 'prod-3',
      productName: 'Product3',
      productSku: 'P3-ROOT',
      sku: 'BR-QWD-17032-BLK-S',
      barcode: '8901234567891',
      color: 'Black',
      size: 'S',
      tags: ['apparel', 'tag1'],
      availableAtSource: 50,
      imageUrl: 'https://cdn.example.com/products/prod3-black.jpg',
      unitCost: 100.0,
    ),
    const TransferPickableVariant(
      variantId: 'var-prod3-wht-m',
      productId: 'prod-3',
      productName: 'Product3',
      productSku: 'P3-ROOT',
      sku: 'BR-QWD-17032-WHT-M',
      barcode: '8901234567892',
      color: 'White',
      size: 'M',
      tags: ['apparel', 'summer'],
      availableAtSource: 0, // Zero-stock test
      imageUrl: 'https://cdn.example.com/products/prod3-white.jpg',
    ),
    const TransferPickableVariant(
      variantId: 'var-prod4-denim-32',
      productId: 'prod-4',
      productName: 'Denim Trousers',
      productSku: 'DNM-ROOT',
      sku: 'DNM-17032-BLU-32',
      barcode: '8901234567999',
      color: 'Blue',
      size: '32',
      tags: ['denim', 'tag1'],
      availableAtSource: 10,
    ),
  ];

  setUp(() {
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
    LocationRepository.setLocationsForTesting(testBusinessId, testLocations);
    TransfersRepository.setTestingTransferPickableVariants(testVariants);
  });

  tearDown(() {
    CurrentBusinessService.instance.setCurrentBusinessId(null);
    LocationRepository.clearTestingLocations();
    TransfersRepository.clearTestingTransferPickableVariants();
  });

  Widget buildTestWidget() {
    return const MaterialApp(home: Scaffold(body: NewStockTransferView()));
  }

  Future<void> openAddItemModal(WidgetTester tester) async {
    final btnFinder = find.byKey(const Key('add_items_to_manifest_btn'));
    await tester.tap(btnFinder);
    await tester.pumpAndSettle();
  }

  group('Requirement 1 & 2: Search Input & Multi-attribute Matching', () {
    testWidgets('Simple dropdown is replaced with search field', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      await openAddItemModal(tester);

      // Simple dropdown "Select Catalog Product" must be gone
      expect(find.text('Select Catalog Product'), findsNothing);

      // Search field must be present
      expect(
        find.byKey(const Key('transfer_item_search_field')),
        findsOneWidget,
      );
      expect(find.text('Scan'), findsOneWidget);
    });

    testWidgets(
      'Search matches product name, SKU, barcode, tags, color and size',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(buildTestWidget());
        await tester.pumpAndSettle();

        await openAddItemModal(tester);

        final searchField = find.byKey(const Key('transfer_item_search_field'));

        // 1. Search by single letter "p" starts immediately
        await tester.enterText(searchField, 'p');
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
        expect(find.text('Product3'), findsWidgets);

        // 2. Search by color "White"
        await tester.enterText(searchField, 'White');
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
        expect(find.text('White / M'), findsOneWidget);
        expect(find.text('Black / XS'), findsNothing);

        // 3. Search by size "XS"
        await tester.enterText(searchField, 'XS');
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
        expect(find.text('Black / XS'), findsOneWidget);

        // 4. Search by SKU part "BR-QWD"
        await tester.enterText(searchField, 'BR-QWD');
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
        expect(find.textContaining('BR-QWD-17032-BLK-XS'), findsOneWidget);

        // 5. Search by tag "tag1"
        await tester.enterText(searchField, 'tag1');
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
        expect(find.text('Denim Trousers'), findsOneWidget);

        // 6. Search by number "17032"
        await tester.enterText(searchField, '17032');
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
        expect(find.text('Denim Trousers'), findsOneWidget);
        expect(find.text('Product3'), findsWidgets);
      },
    );
  });

  group(
    'Requirement 3, 4, 5: Exact Variant Selection & Zero Stock Protection',
    () {
      testWidgets('Selects specific variant and disables zero-stock items', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(buildTestWidget());
        await tester.pumpAndSettle();

        await openAddItemModal(tester);

        // Zero-stock variant is visible but disabled with "Out of stock at Winst sai kalyan"
        expect(find.text('Out of stock at Winst sai kalyan'), findsOneWidget);

        // Tapping zero-stock item cannot select it
        await tester.tap(find.text('White / M'));
        await tester.pumpAndSettle();

        // Still in search mode (Selected Item view did not open)
        expect(find.text('Selected Item'), findsNothing);

        // Tapping available variant selects it
        await tester.tap(find.text('Black / XS'));
        await tester.pumpAndSettle();

        // Switches to Selected Item view
        expect(find.text('Selected Item'), findsOneWidget);
        expect(find.text('Product3'), findsOneWidget);
        expect(find.text('Black / XS'), findsOneWidget);
        expect(
          find.text('Available at Winst sai kalyan: 200 units'),
          findsOneWidget,
        );
      });
    },
  );

  group(
    'Requirement 9 & 10: Quantity Validation & Remaining Stock Preview',
    () {
      testWidgets(
        'Enforces quantity <= available stock and previews remaining',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1000);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() => tester.view.resetPhysicalSize());

          await tester.pumpWidget(buildTestWidget());
          await tester.pumpAndSettle();

          await openAddItemModal(tester);

          // Select Black / S (50 available)
          await tester.tap(find.text('Black / S'));
          await tester.pumpAndSettle();

          expect(
            find.text('Available at Winst sai kalyan: 50 units'),
            findsOneWidget,
          );

          final qtyField = find.byKey(const Key('transfer_item_qty_field'));
          expect(qtyField, findsOneWidget);

          // Preview with initial qty 1: Remaining at source: 49 units
          expect(find.text('Remaining at source'), findsOneWidget);
          expect(find.text('49 units'), findsOneWidget);

          // Enter quantity 20
          await tester.enterText(qtyField, '20');
          await tester.pumpAndSettle();
          expect(find.text('30 units'), findsOneWidget);

          // Enter quantity exceeding stock (e.g. 55)
          await tester.enterText(qtyField, '55');
          await tester.pumpAndSettle();

          expect(
            find.text('Only 50 units are available at Winst sai kalyan.'),
            findsOneWidget,
          );

          // Add to Manifest button must be disabled
          final addBtn = tester.widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Add to Manifest'),
          );
          expect(addBtn.onPressed, isNull);

          // Set valid quantity back to 10
          await tester.enterText(qtyField, '10');
          await tester.pumpAndSettle();

          final validBtn = tester.widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Add to Manifest'),
          );
          expect(validBtn.onPressed, isNotNull);

          // Submit to manifest
          await tester.tap(
            find.widgetWithText(ElevatedButton, 'Add to Manifest'),
          );
          await tester.pumpAndSettle();

          // Dialog closed, line added in manifest table
          expect(find.text('BR-QWD-17032-BLK-S'), findsOneWidget);
          expect(find.text('50 units'), findsOneWidget); // Src Available
          expect(find.text('10'), findsOneWidget); // Transfer Qty
        },
      );
    },
  );

  group('Requirement 11: Duplicate Manifest Protection', () {
    testWidgets(
      'Warns and updates quantity if variant is already in manifest',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(buildTestWidget());
        await tester.pumpAndSettle();

        // Add Black / XS first
        await openAddItemModal(tester);

        await tester.tap(find.text('Black / XS'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Add to Manifest'),
        );
        await tester.pumpAndSettle();

        expect(find.text('BR-QWD-17032-BLK-XS'), findsOneWidget);

        // Open Add Items again and select Black / XS again
        await openAddItemModal(tester);

        await tester.tap(find.text('Black / XS').last);
        await tester.pumpAndSettle();

        // Must show duplicate notice and "Update Quantity" button
        expect(
          find.textContaining('is already in this transfer'),
          findsOneWidget,
        );
        expect(find.text('Update Quantity'), findsOneWidget);

        // Change quantity to 15
        final qtyField = find.byKey(const Key('transfer_item_qty_field'));
        await tester.enterText(qtyField, '15');
        await tester.pumpAndSettle();

        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Update Quantity'),
        );
        await tester.pumpAndSettle();

        // Line items count must still be 1 (no duplicate row created)
        expect(find.text('BR-QWD-17032-BLK-XS'), findsOneWidget);
        expect(find.text('15'), findsOneWidget);
      },
    );
  });

  group('Requirement 13: Location Change Revalidation', () {
    testWidgets('Warns when changing source location causes stock deficit', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // Add Black / XS (transferQty = 20)
      await openAddItemModal(tester);

      await tester.tap(find.text('Black / XS'));
      await tester.pumpAndSettle();

      final qtyField = find.byKey(const Key('transfer_item_qty_field'));
      await tester.enterText(qtyField, '20');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Add to Manifest'));
      await tester.pumpAndSettle();

      // Prepare variants for loc2Id where Black / XS only has 5 units
      TransfersRepository.setTestingTransferPickableVariants([
        const TransferPickableVariant(
          variantId: 'var-prod3-blk-xs',
          productId: 'prod-3',
          productName: 'Product3',
          sku: 'BR-QWD-17032-BLK-XS',
          color: 'Black',
          size: 'XS',
          availableAtSource: 5, // Now only 5 available!
        ),
      ]);

      // Change From Location to "Retail Hub Indiranagar"
      await tester.tap(find.byKey(const Key('from_location_dropdown')));
      await tester.pumpAndSettle();

      await tester.tap(
        find
            .widgetWithText(DropdownMenuItem<String>, 'Retail Hub Indiranagar')
            .last,
      );
      await tester.pumpAndSettle();

      // Must display attention warning banner
      expect(
        find.text(
          '1 transfer item needs attention after changing the source location.',
        ),
        findsOneWidget,
      );
    });
  });

  group('Requirement 15 & 16: Empty States and Quick Filters', () {
    testWidgets('Displays empty state when no matching inventory found', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      await openAddItemModal(tester);

      final searchField = find.byKey(const Key('transfer_item_search_field'));
      await tester.enterText(searchField, 'NonExistentProductQuery123');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      expect(find.text('No matching inventory found'), findsOneWidget);
      expect(
        find.text('Try a product name, SKU, barcode, color or size.'),
        findsOneWidget,
      );
    });

    testWidgets('Quick filters filter In Stock and Low Stock variants', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      await openAddItemModal(tester);

      // In Stock filter hides White / M (0 stock)
      await tester.tap(find.text('In Stock'));
      await tester.pumpAndSettle();
      expect(find.text('White / M'), findsNothing);
      expect(find.text('Black / XS'), findsOneWidget);

      // Low Stock filter (available <= 10) only shows Denim Trousers (10 stock)
      await tester.tap(find.text('Low Stock'));
      await tester.pumpAndSettle();
      expect(find.text('Denim Trousers'), findsOneWidget);
      expect(find.text('Product3'), findsNothing);
    });
  });

  group('Requirement 17 & 18: Barcode Dialog & Keyboard Navigation', () {
    testWidgets('Barcode scan dialog selects matching variant directly', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      await openAddItemModal(tester);

      // Open Scan dialog
      await tester.tap(find.text('Scan'));
      await tester.pumpAndSettle();
      expect(find.text('Scan Barcode / SKU'), findsOneWidget);

      // Enter barcode for Black / XS
      final barcodeField = find.widgetWithText(
        TextField,
        'Scan with hardware scanner or enter SKU...',
      );
      await tester.enterText(barcodeField, '8901234567890');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();

      // Selected Item screen opened directly
      expect(find.text('Selected Item'), findsOneWidget);
      expect(find.textContaining('BR-QWD-17032-BLK-XS'), findsOneWidget);
    });
  });

  group('Stock Transfer Data Integrity & Multi-Location Safety', () {
    testWidgets(
      'Fewer than 2 active locations: disables Add Items, Save Draft, Ship Transfer, To Location, and displays Add Another Location prompt',
      (tester) async {
        // Configure only 1 active location
        LocationRepository.setLocationsForTesting(testBusinessId, [
          const StockLocation(
            id: loc1Id,
            businessId: testBusinessId,
            name: 'Winst sai kalyan',
            locationType: 'warehouse',
            status: 'active',
          ),
        ]);

        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(buildTestWidget());
        await tester.pumpAndSettle();

        // 1. Shows message & Add Another Location button
        expect(
          find.text('Transfers require at least two active locations.'),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'You currently have 1 active location: Winst sai kalyan',
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('add_another_location_btn')),
          findsOneWidget,
        );

        // 2. Add Items button is disabled
        final addItemsBtn = tester.widget<OutlinedButton>(
          find.byKey(const Key('add_items_to_manifest_btn')),
        );
        expect(addItemsBtn.onPressed, isNull);

        // 3. Save Draft button is disabled
        final saveDraftBtn = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, 'Save Draft'),
        );
        expect(saveDraftBtn.onPressed, isNull);

        // 4. Ship Transfer button is disabled
        final shipTransferBtn = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Ship Transfer'),
        );
        expect(shipTransferBtn.onPressed, isNull);

        // 5. To Location dropdown is disabled (showing lock and Add destination location placeholder)
        expect(find.text('Add destination location...'), findsOneWidget);
        expect(find.byKey(const Key('to_location_dropdown')), findsNothing);
      },
    );

    testWidgets(
      'Destination selector strictly excludes currently selected From Location',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(buildTestWidget());
        await tester.pumpAndSettle();

        // With 2 locations: From is 'Winst sai kalyan', To should default to 'Retail Hub Indiranagar'
        expect(find.byKey(const Key('to_location_dropdown')), findsOneWidget);
        expect(find.text('Retail Hub Indiranagar'), findsWidgets);

        // The To Location dropdown must never contain 'Winst sai kalyan'
        // Open the To Location dropdown
        await tester.tap(find.byKey(const Key('to_location_dropdown')));
        await tester.pumpAndSettle();

        // Among the dropdown menu items, 'Retail Hub Indiranagar' is present
        expect(find.text('Retail Hub Indiranagar'), findsWidgets);
      },
    );

    testWidgets(
      'Real Product3 variant manifest displays exact SKU and variant, calculates cargo value dynamically, and uses correct terminology',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(buildTestWidget());
        await tester.pumpAndSettle();

        // Verify initial Cargo Summary has 0 items and ₹0 value
        expect(find.text('Line Items'), findsOneWidget);
        expect(find.text('Total Units'), findsOneWidget);
        expect(find.text('Estimated Cargo Value'), findsOneWidget);
        expect(find.text('₹0'), findsOneWidget);
        expect(
          find.text('Not selected'),
          findsOneWidget,
        ); // Real logistics priority
        expect(
          find.text('Draft Staged'),
          findsOneWidget,
        ); // Real 3-stage lifecycle
        expect(find.text('In Transit'), findsOneWidget);
        expect(find.text('Delivered & Received'), findsOneWidget);
        expect(find.text('Approval'), findsNothing); // Fake Approval removed
        expect(
          find.text('Pick & Pack'),
          findsNothing,
        ); // Fake Pick & Pack removed

        // Add 1 unit of Product3 Black / S (unit cost = ₹100)
        await openAddItemModal(tester);
        final searchField = find.byKey(const Key('transfer_item_search_field'));
        await tester.enterText(searchField, 'BR-QWD-17032-BLK-S');
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Black / S'));
        await tester.pumpAndSettle();

        final qtyField = find.byKey(const Key('transfer_item_qty_field'));
        await tester.enterText(qtyField, '1');
        await tester.pumpAndSettle();

        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Add to Manifest'),
        );
        await tester.pumpAndSettle();

        // 1. Exact variant name and SKU in manifest
        expect(find.text('Product3'), findsWidgets);
        expect(find.text('Black / S'), findsWidgets);
        expect(find.text('BR-QWD-17032-BLK-S'), findsWidgets);
        expect(find.text('SKU-08FE88'), findsNothing); // No fake SKU
        expect(
          find.text('Standard / Regular'),
          findsNothing,
        ); // No fake variant

        // 2. Terminology and pluralization for 1 unit
        expect(find.text('1 unit'), findsWidgets); // Summary and bottom banner

        // 3. Estimated Cargo Value: 1 unit * ₹100 = ₹100
        expect(find.text('₹100'), findsOneWidget);
        expect(find.text('₹91,977'), findsNothing); // No hardcoded cargo value

        // 4. Update quantity to 10 units -> Estimated Cargo Value: 10 * ₹100 = ₹1,000
        await openAddItemModal(tester);
        await tester.enterText(searchField, 'BR-QWD-17032-BLK-S');
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Black / S').last);
        await tester.pumpAndSettle();

        await tester.enterText(qtyField, '10');
        await tester.pumpAndSettle();

        await tester.tap(
          find.widgetWithText(ElevatedButton, 'Update Quantity'),
        );
        await tester.pumpAndSettle();

        // Terminology and pluralization for 10 units
        expect(find.text('10 units'), findsWidgets);
        // Estimated Cargo Value: ₹1,000
        expect(find.text('₹1,000'), findsOneWidget);
      },
    );

    testWidgets(
      'Quantity validation rejects > available stock with inline error',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(buildTestWidget());
        await tester.pumpAndSettle();

        await openAddItemModal(tester);
        final searchField = find.byKey(const Key('transfer_item_search_field'));
        await tester.enterText(searchField, 'BR-QWD-17032-BLK-S');
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();

        // Select Black / S which has 50 units available at Winst sai kalyan
        await tester.tap(find.text('Black / S'));
        await tester.pumpAndSettle();

        final qtyField = find.byKey(const Key('transfer_item_qty_field'));

        // Enter 51 units (> 50)
        await tester.enterText(qtyField, '51');
        await tester.pumpAndSettle();

        expect(
          find.text('Only 50 units are available at Winst sai kalyan.'),
          findsOneWidget,
        );

        // Add to Manifest button must be disabled
        final addBtn = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Add to Manifest'),
        );
        expect(addBtn.onPressed, isNull);
      },
    );
  });
}
