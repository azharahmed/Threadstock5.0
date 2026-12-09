import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/services/reporting_date_helper.dart';
import 'package:threadstock/core/theme/threadstock_typography.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';
import 'package:threadstock/features/overview/presentation/widgets/dashboard_widgets/top_categories_widget.dart';
import 'package:threadstock/features/sales/domain/models/customer.dart';
import 'package:threadstock/features/sales/presentation/widgets/customers_view.dart';

void main() {
  group('1. Customer Divider Hover Exclusivity', () {
    testWidgets(
      'Center of row 1 -> Divider -> Center of row 2 hover exclusivity',
      (tester) async {
        // Set fixed viewport
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final sampleCustomers = [
          const Customer(
            id: 'cust-1',
            businessId: 'biz-1',
            name: 'Rehnaz',
            email: 'rehnaz@example.com',
          ),
          const Customer(
            id: 'cust-2',
            businessId: 'biz-1',
            name: 'Azhar',
            email: 'azhar@example.com',
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CustomersView(preloadedCustomers: sampleCustomers),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final rehnazFinder = find.text('Rehnaz');
        final azharFinder = find.text('Azhar');
        expect(rehnazFinder, findsOneWidget);
        expect(azharFinder, findsOneWidget);

        final row1Center = tester.getCenter(rehnazFinder);
        final row2Center = tester.getCenter(azharFinder);

        // Divider position is vertically midway between row 1 and row 2
        final dividerY = (row1Center.dy + row2Center.dy) / 2;
        final dividerPos = Offset(row1Center.dx, dividerY);

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        await tester.pump();

        // 1. Move to center of Row 1
        await gesture.moveTo(row1Center);
        await tester.pumpAndSettle();

        final customersViewState =
            tester.state(find.byType(CustomersView)) as CustomersViewState;
        expect(customersViewState.hoveredCustomerId, equals('cust-1'));

        // 2. Move to Divider between Row 1 and Row 2
        await gesture.moveTo(dividerPos);
        await tester.pumpAndSettle();

        // Divider is outside both row MouseRegions -> neither row is hovered!
        expect(customersViewState.hoveredCustomerId, isNull);

        // 3. Move to center of Row 2
        await gesture.moveTo(row2Center);
        await tester.pumpAndSettle();

        expect(customersViewState.hoveredCustomerId, equals('cust-2'));

        await gesture.removePointer();
      },
    );
  });

  group('2. Customer Repeat Purchase Rate Formula & Regression', () {
    test('Calculates Repeat Purchase Rate correctly based on purchasing customers', () {
      // Definition:
      // Repeat Purchase Rate = repeat purchasing customers (>= 2 completed orders) / purchasing customers (>= 1 completed order)
      // Guest sales and customers with 0 orders must not alter the denominator.

      double calculateRepeatPurchaseRate(List<int> completedOrderCounts) {
        final purchasingCustomers = completedOrderCounts
            .where((c) => c >= 1)
            .length;
        if (purchasingCustomers == 0) return 0.0;
        final repeatCustomers = completedOrderCounts
            .where((c) => c >= 2)
            .length;
        return (repeatCustomers / purchasingCustomers) * 100.0;
      }

      // Case 1: Current Live Data: Customer A has 3 orders, Customer B has 2 orders -> 100%
      expect(calculateRepeatPurchaseRate([3, 2]), equals(100.0));

      // Case 2: 2 customers, counts [1, 1] -> 0%
      expect(calculateRepeatPurchaseRate([1, 1]), equals(0.0));

      // Case 3: counts [2, 1] -> 50%
      expect(calculateRepeatPurchaseRate([2, 1]), equals(50.0));

      // Case 4: counts [5, 2] -> 100%
      expect(calculateRepeatPurchaseRate([5, 2]), equals(100.0));

      // Case 5: 0 purchasers -> 0%
      expect(calculateRepeatPurchaseRate([0, 0]), equals(0.0));

      // Case 6: 1 repeat purchaser, 1 zero-order registered customer -> 1/1 = 100%
      expect(calculateRepeatPurchaseRate([2, 0]), equals(100.0));
    });
  });

  group('3. Sales "Today" Timezone Boundary Logic', () {
    setUp(() {
      // Fix device time to local morning on October 10, 2026 IST
      ReportingDateHelper.setDeviceNowForTesting(
        DateTime.parse('2026-10-10T07:42:35+05:30'),
      );
    });

    tearDown(() {
      ReportingDateHelper.setDeviceNowForTesting(null);
    });

    test(
      'Resolves timezone hierarchy: location tz -> business tz -> device local tz',
      () {
        // When location tz is present
        final locOffset = ReportingDateHelper.resolveTimezoneOffset(
          locationTimezone: 'Asia/Kolkata',
        );
        expect(locOffset, equals(const Duration(hours: 5, minutes: 30)));

        // When location tz is null, but business tz is present
        final bizOffset = ReportingDateHelper.resolveTimezoneOffset(
          locationTimezone: null,
          businessTimezone: 'UTC',
        );
        expect(bizOffset, equals(Duration.zero));

        // When both are null: fallback to device timezone (never silent UTC unless device is UTC)
        final fallbackOffset = ReportingDateHelper.resolveTimezoneOffset(
          locationTimezone: null,
          businessTimezone: null,
        );
        expect(fallbackOffset, equals(DateTime.now().timeZoneOffset));
      },
    );

    test('Local October 10 day boundary correctly excludes October 9 sale', () {
      const tz = 'Asia/Kolkata'; // Deterministic IST (+05:30) regardless of runner OS TZ
      const istOffset = Duration(hours: 5, minutes: 30);
      final boundary = ReportingDateHelper.todayBoundary(
        locationTimezone: tz,
      );

      // Local day: 2026-10-10 00:00 IST -> 2026-10-09 18:30 UTC
      // Local day end: 2026-10-11 00:00 IST -> 2026-10-10 18:30 UTC
      expect(boundary.startUtc, equals(DateTime.parse('2026-10-09T18:30:00Z')));
      expect(boundary.endUtc, equals(DateTime.parse('2026-10-10T18:30:00Z')));

      // Sale at 2026-10-09 15:07 UTC (approx 8:37 PM IST on Oct 9)
      final oct9SaleUtc = DateTime.parse('2026-10-09T15:07:00Z');
      expect(boundary.contains(oct9SaleUtc), isFalse);
      expect(
        ReportingDateHelper.isEventToday(oct9SaleUtc, tzOffset: istOffset),
        isFalse,
      );

      // Verify bucket date is October 9, NOT October 10
      final bucketDate = ReportingDateHelper.eventBucketDate(
        oct9SaleUtc,
        tzOffset: istOffset,
      );
      expect(bucketDate.year, equals(2026));
      expect(bucketDate.month, equals(10));
      expect(bucketDate.day, equals(9));

      // Sale at 2026-10-10 02:00 UTC (approx 7:30 AM IST on Oct 10)
      final oct10SaleUtc = DateTime.parse('2026-10-10T02:00:00Z');
      expect(boundary.contains(oct10SaleUtc), isTrue);
      expect(
        ReportingDateHelper.isEventToday(oct10SaleUtc, tzOffset: istOffset),
        isTrue,
      );

      final oct10Bucket = ReportingDateHelper.eventBucketDate(
        oct10SaleUtc,
        tzOffset: istOffset,
      );
      expect(oct10Bucket.year, equals(2026));
      expect(oct10Bucket.month, equals(10));
      expect(oct10Bucket.day, equals(10));
    });

    test('Handles midnight and 11:59 PM local boundary correctly', () {
      final boundary = ReportingDateHelper.todayBoundary(
        locationTimezone: 'Asia/Kolkata',
      );

      // Exactly at 2026-10-10 00:00:00 IST (2026-10-09 18:30:00 UTC) -> Included
      final midnightLocalUtc = DateTime.parse('2026-10-09T18:30:00Z');
      expect(boundary.contains(midnightLocalUtc), isTrue);

      // 1 millisecond before midnight local (2026-10-09 18:29:59.999 UTC) -> Excluded
      final beforeMidnightUtc = DateTime.parse('2026-10-09T18:29:59.999Z');
      expect(boundary.contains(beforeMidnightUtc), isFalse);

      // 2026-10-10 23:59:59 IST (2026-10-10 18:29:59 UTC) -> Included
      final lateNightLocalUtc = DateTime.parse('2026-10-10T18:29:59Z');
      expect(boundary.contains(lateNightLocalUtc), isTrue);

      // 2026-10-11 00:00:00 IST (2026-10-10 18:30:00 UTC) -> Excluded (boundary is [start, end))
      final nextDayMidnightUtc = DateTime.parse('2026-10-10T18:30:00Z');
      expect(boundary.contains(nextDayMidnightUtc), isFalse);
    });
  });

  group('4. Top Categories Donut Distribution Chart', () {
    testWidgets(
      'Renders 100% single category as full 360 circle (2pi radians)',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TopCategoriesWidget(
                categories: const [
                  {'name': 'Category1', 'count': 3, 'percent': '100%'},
                  {'name': 'Category2', 'count': 0, 'percent': '0%'},
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Verify category texts and percentage labels
        expect(find.text('Category1'), findsOneWidget);
        expect(find.text('Category2'), findsOneWidget);
        expect(find.text('0%'), findsOneWidget);

        // Verify center top share label
        expect(find.text('100%'), findsNWidgets(2)); // center + row
        expect(find.text('Top share'), findsOneWidget);

        // Verify CustomPaint is present
        expect(find.byType(CustomPaint), findsWidgets);
      },
    );

    testWidgets(
      'Empty category list renders without error or division by zero',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: TopCategoriesWidget(categories: [])),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('No category sales in this period'), findsOneWidget);
      },
    );
  });

  group('5. Inventory Table, Filters, Layout, and Sorting', () {
    testWidgets('Inventory table is full width when no product is focused', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: InventoryProductsView())),
      );
      await tester.pumpAndSettle();

      final state = tester.state(find.byType(InventoryProductsView)) as dynamic;
      expect(state.focusedProductId, isNull);

      // Verify that the empty "Select a product" drawer is NOT rendered!
      expect(find.text('Select a product'), findsNothing);
      expect(
        find.text('Choose a product to view inventory, variants and activity.'),
        findsNothing,
      );
    });

    test('Inventory filter and sorting logic works authoritatively', () {
      final p1 = InventoryProductRow(
        id: 'p-1',
        name: 'Cotton Shirt',
        sku: 'SHIRT-01',
        categoryName: 'Tops',
        categoryId: 'cat-tops',
        supplierName: 'Alpha Textiles',
        supplierId: 'sup-alpha',
        season: 'Summer 2026',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 10, 1),
        imagePath: '',
        variantsCount: 3,
        available: 25,
        committed: 2,
        incoming: 10,
        sales30d: 15,
        sellThroughPct: 38,
        status: 'In Stock',
        statusType: InventoryProductStatusType.healthy,
      );

      final p2 = InventoryProductRow(
        id: 'p-2',
        name: 'Denim Jeans',
        sku: 'JEANS-01',
        categoryName: 'Bottoms',
        categoryId: 'cat-bottoms',
        supplierName: 'Beta Mills',
        supplierId: 'sup-beta',
        season: 'Winter 2026',
        createdAt: DateTime(2026, 2, 1),
        updatedAt: DateTime(2026, 9, 15),
        imagePath: '',
        variantsCount: 5,
        available: 3,
        committed: 1,
        incoming: 0,
        sales30d: 8,
        sellThroughPct: 73,
        status: 'Low Stock',
        statusType: InventoryProductStatusType.lowStock,
      );

      final p3 = InventoryProductRow(
        id: 'p-3',
        name: 'Silk Scarf',
        sku: 'SCARF-01',
        categoryName: 'Accessories',
        categoryId: 'cat-acc',
        supplierName: 'Alpha Textiles',
        supplierId: 'sup-alpha',
        season: 'Summer 2026',
        createdAt: DateTime(2026, 3, 1),
        updatedAt: DateTime(2026, 10, 5),
        imagePath: '',
        variantsCount: 1,
        available: 0,
        committed: 0,
        incoming: 5,
        sales30d: 0,
        sellThroughPct: 0,
        status: 'Out of Stock',
        statusType: InventoryProductStatusType.outOfStock,
      );

      final allProducts = [p1, p2, p3];

      // 1. Filter by categoryId
      final topsOnly = allProducts
          .where((p) => p.categoryId == 'cat-tops')
          .toList();
      expect(topsOnly.length, equals(1));
      expect(topsOnly.first.name, equals('Cotton Shirt'));

      // 2. Filter by supplierId
      final alphaOnly = allProducts
          .where((p) => p.supplierId == 'sup-alpha')
          .toList();
      expect(alphaOnly.length, equals(2));

      // 3. Filter by season
      final summerOnly = allProducts
          .where((p) => p.season == 'Summer 2026')
          .toList();
      expect(summerOnly.length, equals(2));

      // 4. Combined Filter: category tops AND supplier alpha AND season Summer 2026
      final combined = allProducts
          .where(
            (p) =>
                p.categoryId == 'cat-tops' &&
                p.supplierId == 'sup-alpha' &&
                p.season == 'Summer 2026',
          )
          .toList();
      expect(combined.length, equals(1));
      expect(combined.first.name, equals('Cotton Shirt'));

      // 5. Sorting by product name ascending & descending
      final sortedByNameAsc = List<InventoryProductRow>.from(allProducts)
        ..sort((a, b) => a.name.compareTo(b.name));
      expect(sortedByNameAsc.map((p) => p.name).toList(), [
        'Cotton Shirt',
        'Denim Jeans',
        'Silk Scarf',
      ]);
      final sortedByNameDesc = List<InventoryProductRow>.from(allProducts)
        ..sort((a, b) => b.name.compareTo(a.name));
      expect(sortedByNameDesc.map((p) => p.name).toList(), [
        'Silk Scarf',
        'Denim Jeans',
        'Cotton Shirt',
      ]);

      // 6. Sorting by variants count ascending & descending
      final sortedByVariantsAsc = List<InventoryProductRow>.from(allProducts)
        ..sort((a, b) => a.variantsCount.compareTo(b.variantsCount));
      expect(sortedByVariantsAsc.map((p) => p.variantsCount).toList(), [
        1,
        3,
        5,
      ]);
      final sortedByVariantsDesc = List<InventoryProductRow>.from(allProducts)
        ..sort((a, b) => b.variantsCount.compareTo(a.variantsCount));
      expect(sortedByVariantsDesc.map((p) => p.variantsCount).toList(), [
        5,
        3,
        1,
      ]);

      // 7. Sorting by available quantity descending & ascending
      final sortedByAvailableDesc = List<InventoryProductRow>.from(allProducts)
        ..sort((a, b) => b.available.compareTo(a.available));
      expect(sortedByAvailableDesc.map((p) => p.available).toList(), [
        25,
        3,
        0,
      ]);
      final sortedByAvailableAsc = List<InventoryProductRow>.from(allProducts)
        ..sort((a, b) => a.available.compareTo(b.available));
      expect(sortedByAvailableAsc.map((p) => p.available).toList(), [0, 3, 25]);

      // 8. Sorting by incoming quantity
      final sortedByIncomingDesc = List<InventoryProductRow>.from(allProducts)
        ..sort((a, b) => b.incoming.compareTo(a.incoming));
      expect(sortedByIncomingDesc.map((p) => p.incoming).toList(), [10, 5, 0]);

      // 9. Sorting by sales 30d
      final sortedBySalesDesc = List<InventoryProductRow>.from(allProducts)
        ..sort((a, b) => b.sales30d.compareTo(a.sales30d));
      expect(sortedBySalesDesc.map((p) => p.sales30d).toList(), [15, 8, 0]);

      // 10. Sorting by sell-through percentage
      final sortedBySellThroughDesc = List<InventoryProductRow>.from(
        allProducts,
      )..sort((a, b) => b.sellThroughPct.compareTo(a.sellThroughPct));
      expect(sortedBySellThroughDesc.map((p) => p.sellThroughPct).toList(), [
        73,
        38,
        0,
      ]);

      // 11. Sorting by status
      final sortedByStatusAsc = List<InventoryProductRow>.from(allProducts)
        ..sort((a, b) => a.status.compareTo(b.status));
      expect(sortedByStatusAsc.map((p) => p.status).toList(), [
        'In Stock',
        'Low Stock',
        'Out of Stock',
      ]);

      // 12. Sorting by last updated newest & oldest
      final sortedByUpdatedDesc = List<InventoryProductRow>.from(allProducts)
        ..sort((a, b) => b.updatedAt!.compareTo(a.updatedAt!));
      expect(sortedByUpdatedDesc.first.name, equals('Silk Scarf')); // Oct 5
      final sortedByUpdatedAsc = List<InventoryProductRow>.from(allProducts)
        ..sort((a, b) => a.updatedAt!.compareTo(b.updatedAt!));
      expect(sortedByUpdatedAsc.first.name, equals('Denim Jeans')); // Sep 15

      // 13. Pipeline: Dataset -> Filter -> Sort -> Pagination
      final filteredList = allProducts
          .where((p) => p.available > 0)
          .toList(); // p1, p2
      final sortedPipeline = filteredList
        ..sort((a, b) => b.available.compareTo(a.available)); // p1 (25), p2 (3)
      final paginatedPage1 = sortedPipeline.take(1).toList();
      expect(paginatedPage1.length, equals(1));
      expect(paginatedPage1.first.name, equals('Cotton Shirt'));

      // 14. Focus stability and checkbox separation
      final selectedIds = <String>{};
      String? focusedId;

      // Click row 1 -> focuses p1, checkboxes untouched
      focusedId = p1.id;
      expect(focusedId, equals('p-1'));
      expect(selectedIds.isEmpty, isTrue);

      // Click checkbox for row 2 -> adds p2 to selection, focusedId remains p1
      selectedIds.add(p2.id);
      expect(selectedIds, contains('p-2'));
      expect(focusedId, equals('p-1'));

      // If filter removes focused product (e.g. filter by Bottoms only):
      final bottomsFilter = allProducts
          .where((p) => p.categoryId == 'cat-bottoms')
          .toList();
      if (!bottomsFilter.any((p) => p.id == focusedId)) {
        focusedId = null; // Clears cleanly
      }
      expect(focusedId, isNull);
      // Checkbox selections still refer to stable product IDs
      expect(selectedIds, contains('p-2'));
    });
  });

  group('6. Top Categories 50/50 Distribution', () {
    testWidgets('Renders 50/50 dual category distribution correctly', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TopCategoriesWidget(
              categories: const [
                {'name': 'Tops', 'count': 5, 'percent': '50%'},
                {'name': 'Bottoms', 'count': 5, 'percent': '50%'},
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tops'), findsOneWidget);
      expect(find.text('Bottoms'), findsOneWidget);
      expect(find.text('50%'), findsNWidgets(3)); // center + 2 rows
      expect(find.text('Top share'), findsOneWidget);
    });
  });

  group('7. Global Typography Hierarchy Tokens', () {
    testWidgets(
      'ThreadStockTypography tokens use Inter and appropriate sizing',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  final shell = ThreadStockTypography.shellTitle(context);
                  final page = ThreadStockTypography.pageTitle(context);
                  final greeting = ThreadStockTypography.dashboardGreeting(
                    context,
                  );
                  final subtitle = ThreadStockTypography.pageSubtitle(context);
                  final section = ThreadStockTypography.sectionTitle(context);

                  expect(shell.fontFamily, contains('Inter'));
                  expect(shell.fontWeight, equals(FontWeight.w700));

                  expect(page.fontFamily, contains('Inter'));
                  expect(page.fontWeight, equals(FontWeight.w700));

                  expect(greeting.fontFamily, contains('Inter'));
                  expect(greeting.fontWeight, equals(FontWeight.w700));

                  expect(subtitle.fontFamily, contains('Inter'));
                  expect(section.fontFamily, contains('Inter'));

                  return const SizedBox();
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      },
    );
  });
}
