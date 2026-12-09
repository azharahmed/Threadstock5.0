@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';
import 'package:threadstock/features/sales/domain/models/sale_return.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  const pilotBusinessId = '11111111-1111-1111-1111-111111111111';
  const flagshipLocationId = '22222222-2222-2222-2222-222222222222';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppEnvironment.initializeSupabase();
    await AuthService.instance.signInWithPassword(
      email: 'owner@pilot.local',
      password: 'Test1234!',
    );
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    CurrentBusinessService.instance.setCurrentBusinessId(pilotBusinessId);
    CurrentBusinessService.instance.setSelectedLocation(null);
  });

  tearDown(() async {
    AuthorizationService.instance.clear();
  });

  group('CHECK 1 — NET SALES FINANCIAL RECONCILIATION REGRESSION TEST', () {
    test('Authoritative metrics adhere to ThreadStock KPI Dictionary with exact integer cents', () async {
      // Gross merchandise sales: ₹11,400.00 (1,140,000 minor)
      // Gross charged (subtotal + tax): ₹12,000.00 (1,200,000 minor)
      // Return merchandise subtotal: ₹1,900.00 (190,000 minor)
      // Refund total: ₹2,000.00 (200,000 minor)
      // Expected Net Sales (Merchandise): ₹9,500.00 (950,000 minor)
      // Expected Net Collected: ₹10,000.00 (1,000,000 minor)

      final pilotDate = DateTime(2026, 10, 14, 12, 0, 0);
      final salesOverview = await SalesRepository.instance.getSalesOverviewMetrics(
        businessId: pilotBusinessId,
        nowOverride: pilotDate,
      );

      // Reconciled math: Gross Merchandise - Returns Subtotal = Net Merchandise Sales
      expect(salesOverview.netSalesMinor, equals(salesOverview.grossSalesMinor - salesOverview.returnsSubtotalMinor),
          reason: 'Net Sales must equal Gross Merchandise - Return Merchandise Subtotal');
      expect(salesOverview.netSalesMinor, equals(950000), reason: 'Net Sales must equal ₹9,500.00');

      // Verify DashboardRepository binds Net Sales to netSalesMinor (₹9,500.00), not total_minor (₹12,000.00)
      final repo = DashboardRepository()..nowOverride = pilotDate;
      final dashboardData = await repo.fetchDashboardData(businessId: pilotBusinessId);

      expect(dashboardData.todaySalesCents, equals(950000), reason: "Dashboard today's sales must reflect Net Sales ₹9,500.00");
      expect(dashboardData.todaySalesCents, equals(salesOverview.netSalesMinor));
      expect(dashboardData.returnsTotalCents, equals(salesOverview.refundTotalMinor));
      expect(dashboardData.completedSalesCount, equals(salesOverview.ordersCount));
    });

    test('getSaleReturns direct fallback succeeds without throwing column mismatch exceptions', () async {
      final returns = await SalesRepository.instance.getSaleReturns(
        businessId: pilotBusinessId,
      );

      expect(returns, isNotEmpty);
      expect(returns.any((r) => r.number == 'RET-2026-STAGE1-001'), isTrue);
      final seedReturn = returns.firstWhere((r) => r.number == 'RET-2026-STAGE1-001');
      expect(seedReturn.totalMinor, equals(200000));
      expect(seedReturn.subtotalMinor, equals(190000));
      expect(seedReturn.hasAccountingAnomaly, isFalse, reason: 'Seed return has 190000 + 10000 == 200000');
    });
  });

  group('CHECK 2 — SAFE CANONICAL MERCHANDISE REFUND RESOLUTION MATRIX', () {
    SaleItem makeDummyItem({
      required String id,
      required int lineTotal,
      required int tax,
    }) {
      return SaleItem(
        id: id,
        saleId: 'sale-001',
        productNameSnapshot: 'Test Garment',
        skuSnapshot: 'TEST-SKU',
        quantity: 1,
        unitPriceMinor: lineTotal - tax,
        taxableAmountMinor: lineTotal - tax,
        taxMinor: tax,
        lineTotalMinor: lineTotal,
      );
    }

    test('Scenario 1: Return with complete child lines calculates sum of (line.total - line.tax)', () {
      final lineA = SaleReturnLine(
        saleItemId: 'item-1',
        quantity: 1,
        restockCondition: 'available',
        totalMinor: 150000, // ₹1,500
        taxMinor: 10000,    // ₹100 tax -> ₹1,400 merchandise
        originalItem: makeDummyItem(id: 'item-1', lineTotal: 150000, tax: 10000),
      );
      final lineB = SaleReturnLine(
        saleItemId: 'item-2',
        quantity: 1,
        restockCondition: 'available',
        totalMinor: 60000,  // ₹600
        taxMinor: 5000,     // ₹50 tax -> ₹550 merchandise
        originalItem: makeDummyItem(id: 'item-2', lineTotal: 60000, tax: 5000),
      );

      final saleReturn = SaleReturn(
        id: 'ret-001',
        saleId: 'sale-001',
        number: 'RET-001',
        saleNumber: 'SO-001',
        customer: 'Customer A',
        location: 'Flagship Store',
        createdAt: DateTime.now(),
        status: 'completed',
        reason: 'Exchange',
        currencyCode: 'INR',
        totalMinor: 210000,
        subtotalMinor: 195000,
        taxMinor: 15000,
        lines: [lineA, lineB],
      );

      expect(saleReturn.resolveMerchandiseRefundMinor(), equals(195000));
      expect(saleReturn.resolveRefundedTaxMinor(), equals(15000));
    });

    test('Scenario 2: Return without child lines but valid subtotal prefers authoritative subtotalMinor', () {
      final saleReturn = SaleReturn(
        id: 'ret-002',
        saleId: 'sale-001',
        number: 'RET-002',
        saleNumber: 'SO-001',
        customer: 'Customer B',
        location: 'Flagship Store',
        createdAt: DateTime.now(),
        status: 'completed',
        reason: 'Refund',
        currencyCode: 'INR',
        totalMinor: 200000,
        subtotalMinor: 190000, // authoritative ₹1,900
        taxMinor: 10000,       // ₹100 tax
        lines: const [],
      );

      expect(saleReturn.resolveMerchandiseRefundMinor(), equals(190000));
      expect(saleReturn.resolveRefundedTaxMinor(), equals(10000));
    });

    test('Scenario 3: Missing subtotal with valid total and tax computes (total - tax)', () {
      final saleReturn = SaleReturn(
        id: 'ret-003',
        saleId: 'sale-001',
        number: 'RET-003',
        saleNumber: 'SO-001',
        customer: 'Customer C',
        location: 'Flagship Store',
        createdAt: DateTime.now(),
        status: 'completed',
        reason: 'Refund',
        currencyCode: 'INR',
        totalMinor: 200000,   // ₹2,000
        subtotalMinor: null, // missing!
        taxMinor: 10000,     // ₹100
        lines: const [],
      );

      // Must compute (200000 - 10000) = 190000
      expect(saleReturn.resolveMerchandiseRefundMinor(), equals(190000));
      expect(saleReturn.resolveRefundedTaxMinor(), equals(10000));
    });

    test('Scenario 4: Missing subtotal AND missing tax throws StateError (never substitutes totalMinor or invents 0)', () {
      final saleReturn = SaleReturn(
        id: 'ret-004',
        saleId: 'sale-001',
        number: 'RET-004',
        saleNumber: 'SO-001',
        customer: 'Customer D',
        location: 'Flagship Store',
        createdAt: DateTime.now(),
        status: 'completed',
        reason: 'Refund',
        currencyCode: 'INR',
        totalMinor: 200000,   // ₹2,000 tax-inclusive
        subtotalMinor: null, // missing!
        taxMinor: null,      // missing!
        lines: const [],
      );

      expect(saleReturn.tryResolveMerchandiseRefundMinor(), isNull);
      expect(
        () => saleReturn.resolveMerchandiseRefundMinor(),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Child lines are empty, and both subtotalMinor and taxMinor are missing'),
        )),
      );
    });

    test('Scenario 4b: Inconsistent refund header detection flags accounting discrepancy', () {
      // Simulating anomalous record: subtotal 190000 + tax 100000 != total 200000
      final anomalousReturn = SaleReturn(
        id: 'ret-anomalous-001',
        saleId: 'sale-001',
        number: 'RET-ANOMALY-001',
        saleNumber: 'SO-001',
        customer: 'Customer E',
        location: 'Flagship Store',
        createdAt: DateTime.now(),
        status: 'completed',
        reason: 'Exchange',
        currencyCode: 'INR',
        totalMinor: 200000,    // ₹2,000.00
        subtotalMinor: 190000, // ₹1,900.00
        taxMinor: 100000,      // ₹1,000.00 (190000 + 100000 = 290000 != 200000)
        lines: const [],
      );

      expect(anomalousReturn.hasAccountingAnomaly, isTrue);
      expect(anomalousReturn.isReconciled, isFalse);
      expect(anomalousReturn.accountingStatus, equals(ReturnAccountingStatus.discrepancy));

      // Consistent return: subtotal 190000 + tax 10000 == total 200000
      final consistentReturn = SaleReturn(
        id: 'ret-consistent-001',
        saleId: 'sale-001',
        number: 'RET-CONSISTENT-001',
        saleNumber: 'SO-001',
        customer: 'Customer E',
        location: 'Flagship Store',
        createdAt: DateTime.now(),
        status: 'completed',
        reason: 'Exchange',
        currencyCode: 'INR',
        totalMinor: 200000,    // ₹2,000.00
        subtotalMinor: 190000, // ₹1,900.00
        taxMinor: 10000,       // ₹100.00
        lines: const [],
      );

      expect(consistentReturn.hasAccountingAnomaly, isFalse);
      expect(consistentReturn.isReconciled, isTrue);
      expect(consistentReturn.accountingStatus, equals(ReturnAccountingStatus.verified));
    });

    test('Scenario 5: Completed versus cancelled/pending return status filtering', () async {
      const inMemoryBizId = 'biz-scenario-5';
      SalesRepository.clearLocalRecordsForTesting();
      SalesRepository.seedLocalRecordsForTesting(
        sales: [
          Sale(
            id: 'sale-status-001',
            businessId: inMemoryBizId,
            locationId: flagshipLocationId,
            saleNumber: 'SO-STATUS-001',
            subtotalMinor: 500000, // ₹5,000
            taxMinor: 25000,       // ₹250
            discountMinor: 0,
            totalMinor: 525000,    // ₹5,250
            currencyCode: 'INR',
            status: 'completed',
            createdAt: DateTime.now(),
            completedAt: DateTime.now(),
            items: const [],
          ),
        ],
        saleReturns: [
          SaleReturn(
            id: 'ret-cancelled-001',
            saleId: 'sale-status-001',
            number: 'RET-CAN-001',
            saleNumber: 'SO-STATUS-001',
            customer: 'Walk-in',
            location: 'Store',
            createdAt: DateTime.now(),
            status: 'cancelled', // Cancelled!
            reason: 'Voided',
            currencyCode: 'INR',
            totalMinor: 100000,
            subtotalMinor: 95000,
            taxMinor: 5000,
            lines: const [],
          ),
        ],
      );

      final metricsWithCancelled = await SalesRepository.instance.getSalesOverviewMetrics(
        businessId: inMemoryBizId,
        locationId: flagshipLocationId,
      );

      // Cancelled return must be completely ignored
      expect(metricsWithCancelled.returnsSubtotalMinor, equals(0), reason: 'Cancelled returns must not decrement merchandise sales');
      expect(metricsWithCancelled.returnsTodayCount, equals(0), reason: 'Cancelled returns count must be 0');
      expect(metricsWithCancelled.netSalesMinor, equals(500000));

      // Now add a completed return for ₹1,000 (subtotal ₹950)
      SalesRepository.seedLocalRecordsForTesting(
        saleReturns: [
          SaleReturn(
            id: 'ret-completed-001',
            saleId: 'sale-status-001',
            number: 'RET-COM-001',
            saleNumber: 'SO-STATUS-001',
            customer: 'Walk-in',
            location: 'Store',
            createdAt: DateTime.now(),
            status: 'completed', // Completed!
            reason: 'Defective item',
            currencyCode: 'INR',
            totalMinor: 100000,
            subtotalMinor: 95000,
            taxMinor: 5000,
            lines: const [],
          ),
        ],
      );

      final metricsWithCompleted = await SalesRepository.instance.getSalesOverviewMetrics(
        businessId: inMemoryBizId,
        locationId: flagshipLocationId,
      );

      expect(metricsWithCompleted.returnsSubtotalMinor, equals(95000), reason: 'Completed return must decrement merchandise sales by subtotal ₹950');
      expect(metricsWithCompleted.returnsTodayCount, equals(1));
      expect(metricsWithCompleted.netSalesMinor, equals(500000 - 95000)); // ₹4,050.00
      expect(metricsWithCompleted.netCollectedMinor, equals(525000 - 100000)); // ₹4,250.00
    });

    test('Scenario 6: Location and Tenant Isolation', () async {
      const inMemoryBizId6 = 'biz-scenario-6';
      const otherLocationId = '99999999-9999-9999-9999-999999999999';
      SalesRepository.clearLocalRecordsForTesting();

      SalesRepository.seedLocalRecordsForTesting(
        sales: [
          Sale(
            id: 'sale-loc-a',
            businessId: inMemoryBizId6,
            locationId: flagshipLocationId,
            saleNumber: 'SO-LOC-A',
            subtotalMinor: 300000,
            taxMinor: 15000,
            discountMinor: 0,
            totalMinor: 315000,
            currencyCode: 'INR',
            status: 'completed',
            createdAt: DateTime.now(),
            completedAt: DateTime.now(),
            items: const [],
          ),
          Sale(
            id: 'sale-loc-b',
            businessId: inMemoryBizId6,
            locationId: otherLocationId,
            saleNumber: 'SO-LOC-B',
            subtotalMinor: 700000,
            taxMinor: 35000,
            discountMinor: 0,
            totalMinor: 735000,
            currencyCode: 'INR',
            status: 'completed',
            createdAt: DateTime.now(),
            completedAt: DateTime.now(),
            items: const [],
          ),
        ],
        saleReturns: [
          SaleReturn(
            id: 'ret-loc-b',
            saleId: 'sale-loc-b',
            number: 'RET-LOC-B',
            saleNumber: 'SO-LOC-B',
            customer: 'Walk-in',
            location: 'Location B',
            createdAt: DateTime.now(),
            status: 'completed',
            reason: 'Return',
            currencyCode: 'INR',
            totalMinor: 100000,
            subtotalMinor: 95000,
            taxMinor: 5000,
            lines: const [],
          ),
        ],
      );

      // Filter by Flagship Location A
      final metricsLocA = await SalesRepository.instance.getSalesOverviewMetrics(
        businessId: inMemoryBizId6,
        locationId: flagshipLocationId,
      );

      // Flagship Location A has no returns and 300,000 gross
      expect(metricsLocA.grossSalesMinor, equals(300000));
      expect(metricsLocA.returnsSubtotalMinor, equals(0));
      expect(metricsLocA.netSalesMinor, equals(300000));

      // Filter by Location B
      final metricsLocB = await SalesRepository.instance.getSalesOverviewMetrics(
        businessId: inMemoryBizId6,
        locationId: otherLocationId,
      );

      expect(metricsLocB.grossSalesMinor, equals(700000));
      expect(metricsLocB.returnsSubtotalMinor, equals(95000));
      expect(metricsLocB.netSalesMinor, equals(700000 - 95000));
    });
  });
}
