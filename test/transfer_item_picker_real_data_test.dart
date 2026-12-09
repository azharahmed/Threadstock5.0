import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';
import 'package:threadstock/features/transfers/presentation/widgets/new_stock_transfer_view.dart';

void main() {
  const testBusinessId = '0a5bf60e-c2d9-4dda-a341-92609fdb3af0';
  const winstLocId = '1990e9a2-d311-4618-8f1d-1e8598a87308';
  const elegantLocId = 'bc25d128-a3ea-4f25-b782-7fa2300e2ffc';

  final List<StockLocation> liveLocations = [
    const StockLocation(
      id: winstLocId,
      businessId: testBusinessId,
      name: 'Winst sai kalyan',
      locationType: 'retail_store',
      status: 'active',
    ),
    const StockLocation(
      id: elegantLocId,
      businessId: testBusinessId,
      name: 'elegant',
      locationType: 'warehouse',
      status: 'active',
    ),
  ];

  final liveSourceVariants = [
    const TransferPickableVariant(
      variantId: 'var-p4-xs',
      productId: 'prod-4',
      productName: 'Product4',
      sku: 'BR-PRO-97589-BLK-XS',
      color: 'Black',
      size: 'XS',
      availableAtSource: 96,
      unitCost: 150.0,
    ),
    const TransferPickableVariant(
      variantId: 'var-p3-blk-xs',
      productId: 'prod-3',
      productName: 'Product3',
      sku: 'BR-QWD-17032-BLK-XS',
      color: 'Black',
      size: 'XS',
      availableAtSource: 149,
      unitCost: 100.0,
    ),
    const TransferPickableVariant(
      variantId: 'var-p3-blk-s',
      productId: 'prod-3',
      productName: 'Product3',
      sku: 'BR-QWD-17032-BLK-S',
      color: 'Black',
      size: 'S',
      availableAtSource: 50,
      unitCost: 100.0,
    ),
    const TransferPickableVariant(
      variantId: 'var-p1-blk-xs',
      productId: 'prod-1',
      productName: 'product1',
      sku: 'TS-PRO-BLK-XS',
      color: 'Black',
      size: 'XS',
      availableAtSource: 35,
      unitCost: 80.0,
    ),
    const TransferPickableVariant(
      variantId: 'var-p2-blk-xs',
      productId: 'prod-2',
      productName: 'Product 2',
      sku: 'TS-P2-BLK-XS',
      color: 'Black',
      size: 'XS',
      availableAtSource: 50,
      unitCost: 120.0,
    ),
  ];

  setUp(() {
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
    LocationRepository.setLocationsForTesting(testBusinessId, liveLocations);
    TransfersRepository.clearTestingTransferPickableVariants();
  });

  tearDown(() {
    CurrentBusinessService.instance.setCurrentBusinessId(null);
    LocationRepository.clearTestingLocations();
    TransfersRepository.clearTestingTransferPickableVariants();
  });

  Widget buildApp() {
    return const MaterialApp(home: Scaffold(body: NewStockTransferView()));
  }

  Future<void> openAddItemModal(WidgetTester tester) async {
    final btn = find.byKey(const Key('add_items_to_manifest_btn'));
    await tester.tap(btn);
    await tester.pumpAndSettle();
  }

  group(
    'Section 17 & 18: Live Exact Case (Winst sai kalyan -> elegant) & Zero Destination Balance',
    () {
      testWidgets(
        'Modal shows source variants and does NOT show false "No stock is available"',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1000);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() => tester.view.resetPhysicalSize());

          TransfersRepository.setTestingTransferPickableVariants(
            liveSourceVariants,
          );

          await tester.pumpWidget(buildApp());
          await tester.pumpAndSettle();

          // Verify source is "Winst sai kalyan" and destination is "elegant"
          expect(find.text('Winst sai kalyan'), findsWidgets);
          expect(find.text('elegant'), findsWidgets);

          await openAddItemModal(tester);

          // Must NOT display false empty state
          expect(
            find.text(
              'No stock is available to transfer from Winst sai kalyan.',
            ),
            findsNothing,
          );

          // Must display real source products
          expect(find.text('Product4'), findsOneWidget);
          expect(find.text('Product3'), findsWidgets);
          expect(find.text('product1'), findsOneWidget);
          expect(find.text('Product 2'), findsOneWidget);

          // Must display exact source quantities
          expect(find.text('96 available'), findsOneWidget);
          expect(find.text('149 available'), findsOneWidget);
          expect(find.text('35 available'), findsOneWidget);
        },
      );

      testWidgets(
        'Section 18: Destination having zero inventory balance does not hide source items',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 1000);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() => tester.view.resetPhysicalSize());

          // Source has 50 units, destination has no balance row at all
          TransfersRepository.setTestingTransferPickableVariants([
            const TransferPickableVariant(
              variantId: 'var-zero-dest-row',
              productId: 'prod-new-style',
              productName: 'Brand New Style',
              sku: 'BNS-50-WINST',
              availableAtSource: 50,
            ),
          ]);

          await tester.pumpWidget(buildApp());
          await tester.pumpAndSettle();

          await openAddItemModal(tester);

          expect(find.text('Brand New Style'), findsOneWidget);
          expect(find.text('50 available'), findsOneWidget);
          expect(
            find.text(
              'No stock is available to transfer from Winst sai kalyan.',
            ),
            findsNothing,
          );
        },
      );
    },
  );

  group('Section 19: True Empty Source', () {
    testWidgets(
      'Displays "No stock is available to transfer from <source>" when all available_qty = 0',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        // Source has 0 stock across all variants
        TransfersRepository.setTestingTransferPickableVariants([
          const TransferPickableVariant(
            variantId: 'var-empty-1',
            productId: 'prod-1',
            productName: 'Out Of Stock 1',
            sku: 'OOS-01',
            availableAtSource: 0,
          ),
          const TransferPickableVariant(
            variantId: 'var-empty-2',
            productId: 'prod-2',
            productName: 'Out Of Stock 2',
            sku: 'OOS-02',
            availableAtSource: 0,
          ),
        ]);

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        await openAddItemModal(tester);

        expect(
          find.text('No stock is available to transfer from Winst sai kalyan.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Displays "No stock is available..." when repository returns empty variant list',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        TransfersRepository.setTestingTransferPickableVariants([]);

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        await openAddItemModal(tester);

        expect(
          find.text('No stock is available to transfer from Winst sai kalyan.'),
          findsOneWidget,
        );
      },
    );
  });

  group('Section 20: Backend Query Failure & Retry Flow', () {
    testWidgets(
      'Backend query error shows error state with Retry button and NOT "No stock available"',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        // Set simulated query failure
        TransfersRepository.setTestingError(
          Exception('Postgrest schema error 42703'),
        );

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        await openAddItemModal(tester);

        // Must NOT display "No stock is available..."
        expect(
          find.text('No stock is available to transfer from Winst sai kalyan.'),
          findsNothing,
        );

        // Must display authoritative error message
        expect(
          find.text('Unable to load transferable inventory'),
          findsOneWidget,
        );
        expect(
          find.text('Please check your connection and try again.'),
          findsOneWidget,
        );

        // Retry button must be present
        final retryBtnFinder = find.byKey(
          const Key('transfer_picker_retry_btn'),
        );
        expect(retryBtnFinder, findsOneWidget);

        // Now resolve the failure and tap Retry
        TransfersRepository.setTestingTransferPickableVariants(
          liveSourceVariants,
        );
        await tester.tap(retryBtnFinder);
        await tester.pumpAndSettle();

        // After retry, items must be visible!
        expect(
          find.text('Unable to load transferable inventory'),
          findsNothing,
        );
        expect(find.text('Product4'), findsOneWidget);
        expect(find.text('96 available'), findsOneWidget);
      },
    );
  });

  group('Section 21: Source Location Switch', () {
    testWidgets(
      'Switching From Location A -> B refreshes picker with B inventory and no stale A data',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        // Location A (Winst sai kalyan) has Variant A (50 units)
        // Location B (elegant) has Variant B (20 units)
        TransfersRepository.setTestingVariantsByLocation({
          winstLocId: [
            const TransferPickableVariant(
              variantId: 'var-loc-a',
              productId: 'prod-a',
              productName: 'Variant A Cotton',
              sku: 'SKU-A-50',
              availableAtSource: 50,
            ),
          ],
          elegantLocId: [
            const TransferPickableVariant(
              variantId: 'var-loc-b',
              productId: 'prod-b',
              productName: 'Variant B Silk',
              sku: 'SKU-B-20',
              availableAtSource: 20,
            ),
          ],
        });

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        // 1. Initial From is Winst sai kalyan
        await openAddItemModal(tester);
        expect(find.text('Variant A Cotton'), findsOneWidget);
        expect(find.text('50 available'), findsOneWidget);
        expect(find.text('Variant B Silk'), findsNothing);

        // Close modal
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // 2. Switch From location to "elegant"
        await tester.tap(find.byKey(const Key('from_location_dropdown')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(DropdownMenuItem<String>, 'elegant').last,
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();

        // 3. Open Add Item modal again
        await openAddItemModal(tester);

        // Now must display Variant B Silk (20 available) and NO stale Variant A
        expect(find.text('Variant B Silk'), findsOneWidget);
        expect(find.text('20 available'), findsOneWidget);
        expect(find.text('Variant A Cotton'), findsNothing);
      },
    );
  });

  group('Section 14 & Over-Transfer Validation', () {
    testWidgets(
      'Enforces 1 <= qty <= availableAtSource with inline error and disables button',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        TransfersRepository.setTestingTransferPickableVariants(
          liveSourceVariants,
        );

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        await openAddItemModal(tester);

        // Tap Product4 (96 available)
        await tester.tap(find.text('Product4'));
        await tester.pumpAndSettle();

        final qtyField = find.byKey(const Key('transfer_item_qty_field'));

        // Enter 100 (exceeds 96)
        await tester.enterText(qtyField, '100');
        await tester.pumpAndSettle();

        // Inline error message
        expect(
          find.text('Only 96 units are available at Winst sai kalyan.'),
          findsOneWidget,
        );

        // "Add to Manifest" button must be disabled
        final addBtnFinder = find.widgetWithText(
          ElevatedButton,
          'Add to Manifest',
        );
        final ElevatedButton addBtn = tester.widget(addBtnFinder);
        expect(addBtn.onPressed, isNull);

        // Enter 0 (invalid)
        await tester.enterText(qtyField, '0');
        await tester.pumpAndSettle();
        expect(
          find.text('Quantity must be greater than zero.'),
          findsOneWidget,
        );
        final ElevatedButton addBtnZero = tester.widget(addBtnFinder);
        expect(addBtnZero.onPressed, isNull);

        // Enter 50 (valid: 1 <= 50 <= 96)
        await tester.enterText(qtyField, '50');
        await tester.pumpAndSettle();
        final ElevatedButton addBtnValid = tester.widget(addBtnFinder);
        expect(addBtnValid.onPressed, isNotNull);

        // Tap Add to Manifest
        await tester.tap(addBtnFinder);
        await tester.pumpAndSettle();

        // Manifest must show Product4 with 50 units
        expect(find.text('Product4'), findsOneWidget);
        expect(find.text('BR-PRO-97589-BLK-XS'), findsOneWidget);
      },
    );
  });
}
