import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/inventory/data/product_activity_service.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/overview/domain/dashboard_layout_service.dart';
import 'package:threadstock/features/overview/domain/dashboard_widget_config.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';
import 'package:threadstock/features/overview/presentation/widgets/dashboard_widgets/sales_trend_widget.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';
import 'package:threadstock/features/sales/domain/models/sales_overview_metrics.dart';
import 'package:threadstock/features/sales/domain/models/customer_metrics.dart';
import 'package:threadstock/features/sales/presentation/widgets/customers_view.dart';
import 'package:threadstock/features/sales/presentation/widgets/sale_returns_table.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
  });

  group('A. Sales Trend — Dates + Returns + Tooltip', () {
    test('SalesDailyTrendPoint contains ordersCount and returnsCount', () {
      const point = SalesDailyTrendPoint(
        date: 'Oct 07',
        fullDate: '2026-10-07',
        netSalesMinor: 150000,
        grossSalesMinor: 200000,
        returnsSubtotalMinor: 50000,
        taxMinor: 10000,
        refundedTaxMinor: 2000,
        totalCollectedMinor: 210000,
        refundTotalMinor: 52000,
        netCollectedMinor: 158000,
        ordersCount: 3,
        returnsCount: 1,
        amountCents: 150000,
        amount: 1500.0,
      );

      expect(point.date, 'Oct 07');
      expect(point.grossSalesMinor, 200000);
      expect(point.returnsSubtotalMinor, 50000);
      expect(point.netSalesMinor, 150000);
      expect(point.ordersCount, 3);
      expect(point.returnsCount, 1);
    });

    testWidgets(
      'SalesTrendWidget renders tooltip on hover with Net Sales, Gross Sales, Returns, Orders',
      (tester) async {
        final points = [
          {
            'date': 'Oct 06',
            'amountCents': 100000,
            'gross_sales_minor': 100000,
            'returns_subtotal_minor': 0,
            'net_sales_minor': 100000,
            'orders_count': 2,
            'returns_count': 0,
          },
          {
            'date': 'Oct 07',
            'amountCents': 150000,
            'gross_sales_minor': 200000,
            'returns_subtotal_minor': 50000,
            'net_sales_minor': 150000,
            'orders_count': 4,
            'returns_count': 1,
          },
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 800,
                height: 400,
                child: SalesTrendWidget(
                  points: points,
                  selectedTab: '7D',
                  currencySymbol: '₹',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Sales Trend'), findsOneWidget);

        // Simulate mouse hover over the chart
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        await gesture.moveTo(tester.getCenter(find.byType(SalesTrendWidget)));
        await tester.pumpAndSettle();

        // Tooltip should be rendered
        expect(find.text('Gross Sales'), findsOneWidget);
        expect(find.text('Returns'), findsOneWidget);
        expect(find.text('Net Sales'), findsOneWidget);
        expect(find.text('Orders'), findsOneWidget);
      },
    );
  });

  group('B. Adaptive Default Dashboard', () {
    test('Default layout omits Low Stock and Pending Transfers when zero', () {
      final service = DashboardLayoutService.instance;
      service.resetToDefault();

      expect(service.hasUserSavedLayout, isFalse);

      const zeroData = DashboardData(
        totalStockCount: 50,
        lowStockCount: 0,
        pendingTransfersCount: 0,
        todaySalesCents: 1000,
      );

      final displayWidgets = service.getDisplayWidgets(data: zeroData);
      final widgetTypes = displayWidgets.map((w) => w.type).toSet();

      expect(widgetTypes.contains(DashboardWidgetType.lowStock), isFalse);
      expect(
        widgetTypes.contains(DashboardWidgetType.pendingTransfers),
        isFalse,
      );
      expect(widgetTypes.contains(DashboardWidgetType.totalStock), isTrue);
    });

    test(
      'User-saved layout preserves Low Stock and Pending Transfers even when zero',
      () async {
        final service = DashboardLayoutService.instance;
        service.setCustomizing(true);

        // Explicitly save layout containing low stock and pending transfers
        await service.saveCurrentLayout();
        expect(service.hasUserSavedLayout, isTrue);

        const zeroData = DashboardData(
          totalStockCount: 50,
          lowStockCount: 0,
          pendingTransfersCount: 0,
          todaySalesCents: 1000,
        );

        final displayWidgets = service.getDisplayWidgets(data: zeroData);
        final widgetTypes = displayWidgets.map((w) => w.type).toSet();

        expect(widgetTypes.contains(DashboardWidgetType.lowStock), isTrue);
        expect(
          widgetTypes.contains(DashboardWidgetType.pendingTransfers),
          isTrue,
        );

        // Cleanup
        await service.resetToDefault();
      },
    );
  });

  group('E. Product Activity Aggregation', () {
    test(
      'ProductActivityService aggregates sales and returns across all variants',
      () async {
        const bizId = 'biz_test_activity';
        const prodId = 'prod_3';
        const varId = 'var_3_black_xs';

        final variants = [
          const ProductVariant(
            id: varId,
            productId: prodId,
            sku: 'P3-BLK-XS',
            color: 'Black',
            size: 'XS',
          ),
        ];

        // Add a test sale in memory
        SalesRepository.clearLocalSalesForTesting();
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale_p3_001',
            businessId: bizId,
            locationId: 'loc_1',
            saleNumber: 'TS-2026-003',
            subtotalMinor: 16800,
            totalMinor: 16800,
            completedAt: DateTime(2026, 10, 7, 14, 30),
            items: const [
              SaleItem(
                id: 'si_p3_1',
                saleId: 'sale_p3_001',
                variantId: varId,
                productId: prodId,
                productNameSnapshot: 'Product3',
                variantTitleSnapshot: 'Black / XS',
                skuSnapshot: 'P3-BLK-XS',
                quantity: 1,
                unitPriceMinor: 16800,
                taxableAmountMinor: 16800,
                lineTotalMinor: 16800,
              ),
            ],
          ),
        );

        final events = await ProductActivityService.instance.getProductActivity(
          productId: prodId,
          productName: 'Product3',
          variants: variants,
          businessId: bizId,
        );

        expect(events.isNotEmpty, isTrue);
        expect(events.first.title, 'Sale completed');
        expect(events.first.variantDescription, 'Product3 • Black / XS');
        expect(events.first.detail, '1 unit sold');
        expect(events.first.referenceId, 'TS-2026-003');

        // Cleanup
        SalesRepository.clearLocalSalesForTesting();
      },
    );
  });

  group('G. Customer KPI Dashes', () {
    testWidgets(
      'Customers KPI strip does NOT render placeholder dashes underneath valid values',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SizedBox(width: 1000, height: 600, child: CustomersView()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Check that Total Customers, Repeat Purchase Rate, Avg. Lifetime Spend, Total Orders are rendered
        expect(find.text('Total Customers'), findsOneWidget);
        expect(find.text('Repeat Purchase Rate'), findsOneWidget);
        expect(find.text('Avg. Lifetime Spend'), findsOneWidget);
        expect(find.text('Total Orders'), findsOneWidget);

        // Verify that there are NO solitary placeholder "—" dashes underneath valid values
        // Find all Text widgets with text "—"
        final dashTexts = find.text('—');
        expect(dashTexts, findsNothing);
      },
    );
  });

  group('F. Returns Error Handling & Security Boundary', () {
    testWidgets(
      'SaleReturnsTable renders clean retry UI on error without raw PostgREST 42501 trace',
      (tester) async {
        bool retryCalled = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SaleReturnsTable(
                returns: const [],
                loading: false,
                error: 'permission denied for table sale_returns (code 42501)',
                onRetry: () {
                  retryCalled = true;
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text("We couldn't load returns."), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(find.textContaining('code 42501'), findsNothing);

        await tester.tap(find.text('Retry'));
        expect(retryCalled, isTrue);
      },
    );
  });

  group('H. Customer Purchase History Return-Aware Calculations', () {
    test(
      'CustomerPurchaseRecord tracks completed returns and net amounts correctly',
      () {
        final record = CustomerPurchaseRecord(
          saleId: 'sale_1',
          saleNumber: 'TS-001',
          date: DateTime(2026, 10, 5),
          locationName: 'Flagship Store',
          totalMinor: 60000,
          returnedTotalMinor: 30000,
          paymentMethod: 'UPI',
          returnStatus: 'Partially Returned',
          items: const [
            CustomerPurchaseItem(
              id: 'si_1',
              productName: 'Product3',
              variantTitle: 'Black / XS',
              sku: 'P3-BLK-XS',
              quantity: 2,
              unitPriceMinor: 30000,
              lineTotalMinor: 60000,
              returnedQuantity: 1,
              refundMinor: 30000,
            ),
          ],
        );

        expect(record.totalMinor, 60000);
        expect(record.returnedTotalMinor, 30000);
        expect(record.netTotalMinor, 30000);
        expect(record.total, 600.0);
        expect(record.returnedTotal, 300.0);
        expect(record.netTotal, 300.0);
        expect(record.hasReturns, isTrue);
        expect(record.items.first.isPartiallyReturned, isTrue);
        expect(record.items.first.returnedQuantity, 1);
        expect(record.items.first.remainingQuantity, 1);
        expect(record.items.first.refund, 300.0);
      },
    );
  });
}
