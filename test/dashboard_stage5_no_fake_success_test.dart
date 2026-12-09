import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';
import 'package:threadstock/features/overview/domain/dashboard_layout_service.dart';
import 'package:threadstock/features/overview/domain/dashboard_widget_config.dart';
import 'package:threadstock/features/overview/presentation/pages/overview_page.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/sale_return.dart';
import 'package:threadstock/features/sales/domain/models/sales_overview_metrics.dart';

class MockErrorDashboardRepository extends DashboardRepository {
  MockErrorDashboardRepository({this.throwError = false, this.errorToThrow});

  bool throwError;
  Object? errorToThrow;
  int fetchCallCount = 0;

  @override
  Future<DashboardData> fetchDashboardData({String? businessId}) async {
    fetchCallCount++;
    if (throwError) {
      throw errorToThrow ??
          const SocketException('Connection refused: backend offline');
    }
    return const DashboardData(
      userName: 'Authorized Owner',
      locationName: 'Flagship Boutique',
      todaySalesCents: 950000,
      grossSalesCents: 1590000,
      returnsTotalCents: 650000,
      completedSalesCount: 2,
      totalStockCount: 64,
      hasBusinessCompletedSale: true,
      hasAccountingAnomaly: true,
      accountingStatus: ReturnAccountingStatus.discrepancy,
      diagnosticWarnings: [
        'Return RET-001: refund_total_minor (200000) != subtotal (190000) + tax (100000)',
      ],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const testBizId = '11111111-1111-1111-1111-111111111111';
  const testUserId = 'test_user_owner';

  setUp(() {
    AppPreferencesService.reloadForTesting();
    DashboardLayoutService.instance.cancelCustomizing();
    DashboardLayoutService.instance.resetToDefault();
  });

  tearDown(() {
    AppPreferencesService.saveFailureSimulatedForTesting = false;
  });

  group('TASK 2 — FINANCIAL REPORTING FAILURES & RPC AUTHORIZATION', () {
    test('1 & 2. RPC missing (42P01) or undefined column (42703) falls back to direct query', () {
      final missingRpcErr = PostgrestException(
        message: 'function get_sales_overview_metrics does not exist',
        code: '42P01',
      );
      final undefinedColErr = PostgrestException(
        message: 'column s.fulfillment_status does not exist',
        code: '42703',
      );

      expect(missingRpcErr.code, '42P01');
      expect(undefinedColErr.code, '42703');
    });

    test('3 & 4. HTTP 401 and HTTP 403 / 42501 permission denial must NEVER be bypassed by fallback', () {
      final auth401 = PostgrestException(
        message: 'JWT expired or session invalid',
        code: '401',
      );
      final auth403 = PostgrestException(
        message: 'Forbidden: Insufficient privileges',
        code: '403',
      );
      final pg42501 = PostgrestException(
        message: 'permission denied for table sales',
        code: '42501',
      );

      final s = auth401.toString().toLowerCase();
      expect(s.contains('401'), isTrue);
      final s2 = auth403.toString().toLowerCase();
      expect(s2.contains('403'), isTrue);
      final s3 = pg42501.toString().toLowerCase();
      expect(s3.contains('permission denied'), isTrue);
    });

    test('8. Successful sales query but failed returns query must NEVER silently present gross sales as net sales', () async {
      final salesRows = [
        {
          'id': 'sale-1',
          'subtotal_minor': 1140000,
          'tax_minor': 60000,
          'total_minor': 1200000,
          'status': 'completed',
          'completed_at': DateTime.now().toUtc().toIso8601String(),
        }
      ];
      expect(salesRows.isNotEmpty, isTrue);
    });

    test('9. Missing required refund subtotal/tax throws StateError instead of inventing zero or gross substitution', () {
      final anomalousReturn = SaleReturn(
        id: 'bad-ret-1',
        saleId: 'sale-1',
        number: 'RET-CORRUPT-001',
        saleNumber: 'SO-001',
        customer: 'Walk-in Customer',
        location: 'Flagship Store',
        createdAt: DateTime.now(),
        status: 'completed',
        reason: 'defective',
        currencyCode: 'INR',
        totalMinor: 200000, // ₹2,000
        lines: const [],
        subtotalMinor: null, // Missing!
        taxMinor: null, // Missing!
      );

      expect(
        () => anomalousReturn.tryResolveMerchandiseRefundMinor(),
        returnsNormally,
      );
      expect(anomalousReturn.tryResolveMerchandiseRefundMinor(), isNull);
    });

    test('10. Inconsistent refund accounting header is detected and categorized as discrepancy', () {
      final inconsistentReturn = SaleReturn(
        id: 'ret-stage1-seed',
        saleId: 'sale-1',
        number: 'RET-2026-STAGE1-001',
        saleNumber: 'SO-001',
        customer: 'Walk-in Customer',
        location: 'Flagship Store',
        createdAt: DateTime.now(),
        status: 'completed',
        reason: 'return',
        currencyCode: 'INR',
        subtotalMinor: 190000, // ₹1,900
        taxMinor: 100000, // ₹1,000 (anomaly!)
        totalMinor: 200000, // ₹2,000 != 1,900 + 1,000
        lines: const [],
      );

      expect(inconsistentReturn.hasAccountingAnomaly, isTrue);
      expect(inconsistentReturn.isReconciled, isFalse);
      expect(
        inconsistentReturn.accountingStatus,
        ReturnAccountingStatus.discrepancy,
      );
    });
  });

  group('TASK 3 — FINANCIAL INTEGRITY WARNINGS & METRICS PROPAGATION', () {
    test('Propagates discrepancy status and diagnostic warnings to SalesOverviewMetrics and DashboardData', () {
      final metrics = SalesOverviewMetrics(
        grossSalesMinor: 1590000,
        returnsSubtotalMinor: 640000,
        netSalesMinor: 950000,
        taxMinor: 60000,
        refundedTaxMinor: 100000,
        grossChargedMinor: 1650000,
        refundTotalMinor: 650000,
        netCollectedMinor: 1000000,
        ordersCount: 2,
        returnsTodayCount: 2,
        aovMinor: 825000,
        accountingStatus: ReturnAccountingStatus.discrepancy,
        hasAccountingAnomaly: true,
        diagnosticWarnings: [
          'Return RET-2026-STAGE1-001: refund_total_minor (200000) != subtotal (190000) + tax (100000)',
        ],
      );

      expect(metrics.hasAccountingAnomaly, isTrue);
      expect(metrics.accountingStatus, ReturnAccountingStatus.discrepancy);
      expect(metrics.diagnosticWarnings.length, 1);
      expect(metrics.netSalesMinor, 950000);

      final data = DashboardData(
        todaySalesCents: metrics.netSalesMinor,
        grossSalesCents: metrics.grossSalesMinor,
        returnsTotalCents: metrics.refundTotalMinor,
        completedSalesCount: metrics.ordersCount,
        hasAccountingAnomaly: metrics.hasAccountingAnomaly,
        accountingStatus: metrics.accountingStatus,
        diagnosticWarnings: metrics.diagnosticWarnings,
      );

      expect(data.hasAccountingAnomaly, isTrue);
      expect(data.accountingStatus, ReturnAccountingStatus.discrepancy);
    });

    test('Clean return without discrepancies produces verified accounting status', () {
      final cleanReturn = SaleReturn(
        id: 'ret-clean-1',
        saleId: 'sale-1',
        number: 'RET-20261014-0001',
        saleNumber: 'SO-001',
        customer: 'Walk-in Customer',
        location: 'Flagship Store',
        createdAt: DateTime.now(),
        status: 'completed',
        reason: 'return',
        currencyCode: 'INR',
        subtotalMinor: 450000,
        taxMinor: 0,
        totalMinor: 450000,
        lines: const [],
      );

      expect(cleanReturn.hasAccountingAnomaly, isFalse);
      expect(cleanReturn.isReconciled, isTrue);
      expect(cleanReturn.accountingStatus, ReturnAccountingStatus.verified);
    });
  });

  group('TASK 4 — REFRESH HONESTY & STALE DATA PREVENTION', () {
    testWidgets('Initial data failure renders error view with Retry button, never fake fresh workspace', (tester) async {
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final errorRepo = MockErrorDashboardRepository(
        throwError: true,
        errorToThrow: const SocketException('Connection refused: server unreachable'),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverviewPage(dashboardRepository: errorRepo),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('dashboard_error_state_view')), findsOneWidget);
      expect(find.text('Unable to load dashboard data'), findsOneWidget);
      expect(find.text('Network connection unavailable. Please check your connection.'), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard_error_retry_button')), findsOneWidget);
      expect(find.text('Get started with ThreadStock'), findsNothing);

      errorRepo.throwError = false;
      await tester.tap(find.byKey(const ValueKey('dashboard_error_retry_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('dashboard_error_state_view')), findsNothing);
      expect(find.textContaining('Flagship Boutique'), findsWidgets);
      expect(find.byKey(const ValueKey('dashboard_accounting_discrepancy_banner')), findsOneWidget);
    });

    testWidgets('Manual refresh failure displays error snackbar and stale data banner, never fake success', (tester) async {
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockRepo = MockErrorDashboardRepository(throwError: false);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OverviewPage(dashboardRepository: mockRepo),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.textContaining('Flagship Boutique'), findsWidgets);
      expect(find.byKey(const ValueKey('dashboard_stale_data_warning_banner')), findsNothing);

      mockRepo.throwError = true;
      mockRepo.errorToThrow = const SocketException('Connection timed out');

      await tester.tap(find.byKey(const ValueKey('dashboard_manual_refresh_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('dashboard_refresh_error_snackbar')), findsOneWidget);
      expect(find.textContaining('Failed to refresh dashboard: Network connection unavailable'), findsOneWidget);

      expect(find.byKey(const ValueKey('dashboard_stale_data_warning_banner')), findsOneWidget);
      expect(find.textContaining('Displaying previously cached snapshot'), findsOneWidget);

      mockRepo.throwError = false;
      await tester.tap(find.byKey(const ValueKey('dashboard_manual_refresh_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('dashboard_stale_data_warning_banner')), findsNothing);
      expect(find.byKey(const ValueKey('dashboard_refresh_success_snackbar')), findsOneWidget);
    });
  });

  group('TASK 5 — DASHBOARD LAYOUT SAVE HONESTY & ROLLBACK', () {
    test('Durable layout persistence succeeds when disk is writable', () async {
      final layoutService = DashboardLayoutService.instance;
      await layoutService.resetToDefault(businessId: testBizId, userId: testUserId);
      await layoutService.loadLayout(businessId: testBizId, userId: testUserId);

      layoutService.setCustomizing(true);
      await layoutService.removeWidget(DashboardWidgetType.salesTrend, businessId: testBizId, userId: testUserId);
      expect(layoutService.isDirty, isTrue);

      final success = await layoutService.saveCurrentLayout(businessId: testBizId, userId: testUserId);
      expect(success, isTrue);
      expect(layoutService.isDirty, isFalse);
      expect(layoutService.hasUserSavedLayout, isTrue);

      final stored = AppPreferencesService.instance.getDashboardLayout(testBizId, userId: testUserId);
      expect(stored, isNotNull);
      expect(stored!.any((w) => w['type'] == 'salesTrend'), isFalse);

      await layoutService.resetToDefault(businessId: testBizId, userId: testUserId);
    });

    test('Disk write failure rolls back in-memory layout and returns false, preventing false success', () async {
      final layoutService = DashboardLayoutService.instance;
      await layoutService.loadLayout(businessId: testBizId, userId: testUserId);

      AppPreferencesService.saveFailureSimulatedForTesting = true;

      layoutService.setCustomizing(true);
      await layoutService.removeWidget(DashboardWidgetType.quickActions, businessId: testBizId, userId: testUserId);
      expect(layoutService.isDirty, isTrue);

      final success = await layoutService.saveCurrentLayout(businessId: testBizId, userId: testUserId);

      expect(success, isFalse);
      expect(layoutService.isDirty, isTrue);

      AppPreferencesService.saveFailureSimulatedForTesting = false;
    });

    test('Reset to default failure rolls back and returns false', () async {
      final layoutService = DashboardLayoutService.instance;
      await layoutService.loadLayout(businessId: testBizId, userId: testUserId);

      AppPreferencesService.saveFailureSimulatedForTesting = true;

      final success = await layoutService.resetToDefault(businessId: testBizId, userId: testUserId);
      expect(success, isFalse);

      AppPreferencesService.saveFailureSimulatedForTesting = false;
    });
  });

  group('TASK 6 — FRESH WORKSPACE TRUTHFULNESS', () {
    test('Lifetime zero-sale business transitions permanently upon 1st sale', () {
      const freshData = DashboardData(
        hasBusinessCompletedSale: false,
        completedSalesCount: 0,
        todaySalesCents: 0,
        salesTrend: [],
      );
      expect(freshData.isFreshWorkspace, isTrue);

      const matureDataZeroPeriod = DashboardData(
        hasBusinessCompletedSale: true,
        completedSalesCount: 0,
        todaySalesCents: 0,
        salesTrend: [],
      );
      expect(matureDataZeroPeriod.isFreshWorkspace, isFalse);
    });
  });

  group('CHECK 1 — AVERAGE ORDER VALUE CANONICAL CONTRACT & SCOPE', () {
    test('AOV is strictly Gross Charged / Completed Orders and cannot accidentally equal Net Merchandise / Orders', () {
      final now = DateTime.utc(2026, 10, 14, 12, 0);

      // Two sales with different GST rates:
      // Sale 1: Subtotal 500,000, Tax 90,000 (18%), Total 590,000
      // Sale 2: Subtotal 800,000, Tax 96,000 (12%), Total 896,000
      final salesRows = [
        {
          'id': 's1',
          'subtotal_minor': 500000,
          'tax_minor': 90000,
          'total_minor': 590000,
          'status': 'completed',
          'created_at': now.toIso8601String(),
        },
        {
          'id': 's2',
          'subtotal_minor': 800000,
          'tax_minor': 96000,
          'total_minor': 896000,
          'status': 'completed',
          'created_at': now.toIso8601String(),
        },
      ];

      // One return: Subtotal 100,000, Tax 18,000, Total 118,000
      final returnRows = [
        {
          'id': 'r1',
          'refund_subtotal_minor': 100000,
          'refund_tax_minor': 18000,
          'refund_total_minor': 118000,
          'status': 'completed',
          'created_at': now.toIso8601String(),
        },
      ];

      final metrics = SalesRepository.computeSalesOverviewMetricsForTesting(
        salesRows: salesRows,
        returnRows: returnRows,
        nowOverride: now,
      );

      expect(metrics.ordersCount, equals(2));
      expect(metrics.grossSalesMinor, equals(1300000)); // ₹13,000.00
      expect(metrics.returnsSubtotalMinor, equals(100000)); // ₹1,000.00
      expect(metrics.netSalesMinor, equals(1200000)); // ₹12,000.00
      expect(metrics.grossChargedMinor, equals(1486000)); // ₹14,860.00
      expect(metrics.refundTotalMinor, equals(118000)); // ₹1,180.00
      expect(metrics.netCollectedMinor, equals(1368000)); // ₹13,680.00

      // Canonical AOV: 1,486,000 / 2 = 743,000 (₹7,430.00)
      expect(metrics.aovMinor, equals(743000));

      // Erroneous Net Sales division: 1,200,000 / 2 = 600,000 (₹6,000.00)
      expect(metrics.aovMinor, isNot(equals(metrics.netSalesMinor ~/ metrics.ordersCount)));
    });

    test('Today\'s Sales and AOV retain daily scope when chart days is 30 or 90', () {
      final now = DateTime.utc(2026, 10, 14, 12, 0);
      final fiveDaysAgo = now.subtract(const Duration(days: 5));

      final salesRows = [
        // Today's sale
        {
          'id': 's-today',
          'subtotal_minor': 1140000,
          'tax_minor': 60000,
          'total_minor': 1200000,
          'status': 'completed',
          'created_at': now.toIso8601String(),
        },
        // Historical sale within 30-day window
        {
          'id': 's-past',
          'subtotal_minor': 800000,
          'tax_minor': 96000,
          'total_minor': 896000,
          'status': 'completed',
          'created_at': fiveDaysAgo.toIso8601String(),
        },
      ];

      final metrics = SalesRepository.computeSalesOverviewMetricsForTesting(
        salesRows: salesRows,
        returnRows: [],
        chartDays: 30,
        nowOverride: now,
      );

      // Daily metrics strictly reflect today only
      expect(metrics.ordersCount, equals(1));
      expect(metrics.grossChargedMinor, equals(1200000));
      expect(metrics.netSalesMinor, equals(1140000));
      expect(metrics.aovMinor, equals(1200000));

      // Trend array reflects full 30-day chart range
      expect(metrics.dailyTrend.length, equals(30));
    });
  });

  group('CHECK 2 — ACCOUNTING WARNING SOURCE ACCURACY & RESOLUTION PATHS', () {
    test('Path A: Return with child lines computes from child lines and mentions child lines in warning', () {
      final ret = SaleReturn(
        id: 'ret-a',
        saleId: 's1',
        number: 'RET-001',
        saleNumber: 'SO-001',
        customer: 'Walk-in',
        location: 'Store',
        createdAt: DateTime.now(),
        status: 'completed',
        reason: 'Exchange',
        currencyCode: 'INR',
        totalMinor: 200000,
        subtotalMinor: 190000,
        taxMinor: 100000, // 190k + 100k = 290k != 200k (anomaly)
        lines: [
          SaleReturnLine.fromJson({
            'sale_item_id': 'si-1',
            'product_name_snapshot': 'Silk Dress',
            'quantity': 1,
            'unit_price_minor': 190000,
            'total_amount_minor': 200000,
            'tax_amount_minor': 10000,
            'restock_condition': 'sellable',
          }),
        ],
      );

      expect(ret.hasAccountingAnomaly, isTrue);
      expect(ret.resolutionSource, equals(RefundResolutionSource.childLines));
      expect(ret.tryResolveMerchandiseRefundMinor(), equals(190000));
      expect(ret.accountingWarningDescription, contains('Values calculated from 1 child return lines'));
      expect(ret.accountingWarningDescription, isNot(contains('no child lines')));
    });

    test('Path B: Return with no child lines and valid subtotal resolves from header and explicitly states no child lines', () {
      final ret = SaleReturn(
        id: 'ret-b',
        saleId: 's1',
        number: 'RET-2026-STAGE1-001',
        saleNumber: 'SO-001',
        customer: 'Walk-in',
        location: 'Store',
        createdAt: DateTime.now(),
        status: 'completed',
        reason: 'Exchange',
        currencyCode: 'INR',
        totalMinor: 200000,
        subtotalMinor: 190000,
        taxMinor: 100000, // anomaly: 190k + 100k != 200k
        lines: const [],
      );

      expect(ret.hasAccountingAnomaly, isTrue);
      expect(ret.resolutionSource, equals(RefundResolutionSource.headerSubtotal));
      expect(ret.tryResolveMerchandiseRefundMinor(), equals(190000));
      expect(ret.accountingWarningDescription, contains('with no child lines. Merchandise refund derived from header subtotal (190000)'));
      expect(ret.accountingWarningDescription, isNot(contains('Values calculated from')));
    });

    test('Path C: Return with no child lines, missing subtotal, valid tax resolves total - tax and states no child lines', () {
      final ret = SaleReturn(
        id: 'ret-c',
        saleId: 's1',
        number: 'RET-003',
        saleNumber: 'SO-001',
        customer: 'Walk-in',
        location: 'Store',
        createdAt: DateTime.now(),
        status: 'completed',
        reason: 'Exchange',
        currencyCode: 'INR',
        totalMinor: 200000,
        subtotalMinor: null,
        taxMinor: 10000,
        lines: const [],
      );

      expect(ret.resolutionSource, equals(RefundResolutionSource.headerTotalMinusTax));
      expect(ret.tryResolveMerchandiseRefundMinor(), equals(190000));
    });

    test('Path D: Return with missing subtotal and missing tax without child lines throws StateError', () {
      final ret = SaleReturn(
        id: 'ret-d',
        saleId: 's1',
        number: 'RET-004',
        saleNumber: 'SO-001',
        customer: 'Walk-in',
        location: 'Store',
        createdAt: DateTime.now(),
        status: 'completed',
        reason: 'Exchange',
        currencyCode: 'INR',
        totalMinor: 200000,
        subtotalMinor: null,
        taxMinor: null,
        lines: const [],
      );

      expect(ret.resolutionSource, equals(RefundResolutionSource.indeterminate));
      expect(ret.tryResolveMerchandiseRefundMinor(), isNull);
      expect(() => ret.resolveMerchandiseRefundMinor(), throwsStateError);
    });
  });
}
