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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  const pilotBusinessId = '11111111-1111-1111-1111-111111111111';
  const flagshipLocationId = '22222222-2222-2222-2222-222222222222';
  const centralWarehouseLocationId = '33333333-3333-3333-3333-333333333333';

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppEnvironment.initializeSupabase();
    await AuthService.instance.signInWithPassword(
      email: 'owner@pilot.local',
      password: 'Test1234!',
    );
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      roleName: 'Owner',
      permissions: {
        'inventory.view',
        'inventory.adjust',
        'inventory.manage',
        'sales.view',
        'sales.create',
        'sales.refund',
        'purchasing.view',
        'transfers.view',
        'customers.view',
        'settings.view',
        'team.view',
      },
    );
    CurrentBusinessService.instance.setCurrentBusinessId(pilotBusinessId);
  });

  tearDownAll(() async {
    AuthorizationService.instance.clear();
  });

  group('DASHBOARD STAGE 5 — LOCATION SCOPING RECONCILIATION', () {
    test('1. Flagship Store (22222222-2222-2222-2222-222222222222) returns pilot sale metrics', () async {
      final metrics = await SalesRepository.instance.getSalesOverviewMetrics(
        businessId: pilotBusinessId,
        locationId: flagshipLocationId,
      );

      expect(metrics.grossSalesMinor, 1140000, reason: 'Gross merchandise sales = ₹11,400.00');
      expect(metrics.grossChargedMinor, 1200000, reason: 'Gross charged total = ₹12,000.00');
      expect(metrics.returnsSubtotalMinor, 190000, reason: 'Refund merchandise subtotal = ₹1,900.00');
      expect(metrics.refundTotalMinor, 200000, reason: 'Refund total = ₹2,000.00');
      expect(metrics.netSalesMinor, 950000, reason: 'Net merchandise sales = ₹9,500.00');
      expect(metrics.netCollectedMinor, 1000000, reason: 'Net collected total = ₹10,000.00');
      expect(metrics.ordersCount, 1, reason: 'Completed orders = 1');
      expect(metrics.aovMinor, 1200000, reason: 'AOV = ₹12,000.00');
    });

    test('2. Central Warehouse (33333333-3333-3333-3333-333333333333) has 0 sales and 0 returns', () async {
      final metrics = await SalesRepository.instance.getSalesOverviewMetrics(
        businessId: pilotBusinessId,
        locationId: centralWarehouseLocationId,
      );

      expect(metrics.grossSalesMinor, 0, reason: 'Gross merchandise sales = 0');
      expect(metrics.grossChargedMinor, 0, reason: 'Gross charged total = 0');
      expect(metrics.returnsSubtotalMinor, 0, reason: 'Refund merchandise subtotal = 0');
      expect(metrics.refundTotalMinor, 0, reason: 'Refund total = 0');
      expect(metrics.netSalesMinor, 0, reason: 'Net merchandise sales = 0');
      expect(metrics.netCollectedMinor, 0, reason: 'Net collected total = 0');
      expect(metrics.ordersCount, 0, reason: 'Completed orders = 0');
      expect(metrics.aovMinor, 0, reason: 'AOV = 0');
    });

    test('3. All Locations (null / all) aggregates entire business accurately', () async {
      final metrics = await SalesRepository.instance.getSalesOverviewMetrics(
        businessId: pilotBusinessId,
        locationId: null,
      );

      expect(metrics.grossSalesMinor, 1140000);
      expect(metrics.grossChargedMinor, 1200000);
      expect(metrics.returnsSubtotalMinor, 190000);
      expect(metrics.refundTotalMinor, 200000);
      expect(metrics.netSalesMinor, 950000);
      expect(metrics.netCollectedMinor, 1000000);
      expect(metrics.ordersCount, 1);
      expect(metrics.aovMinor, 1200000);
    });

    test('4. DashboardRepository scopes DashboardData truthfully for each location', () async {
      final repo = DashboardRepository();

      // Flagship Store
      repo.locationId = flagshipLocationId;
      final flagshipData = await repo.fetchDashboardData(businessId: pilotBusinessId);
      expect(flagshipData.locationName, 'Flagship Store');
      expect(flagshipData.grossSalesCents, 1140000);
      expect(flagshipData.grossChargedCents, 1200000);
      expect(flagshipData.todaySalesCents, 950000);
      expect(flagshipData.returnsTotalCents, 200000);
      expect(flagshipData.netCollectedCents, 1000000);
      expect(flagshipData.completedSalesCount, 1);
      expect(flagshipData.aovCents, 1200000);
      expect(flagshipData.hasCompletedSale, isTrue);

      // Central Warehouse
      repo.locationId = centralWarehouseLocationId;
      final warehouseData = await repo.fetchDashboardData(businessId: pilotBusinessId);
      expect(warehouseData.locationName, 'Central Warehouse');
      expect(warehouseData.grossSalesCents, 0);
      expect(warehouseData.grossChargedCents, 0);
      expect(warehouseData.todaySalesCents, 0);
      expect(warehouseData.returnsTotalCents, 0);
      expect(warehouseData.netCollectedCents, 0);
      expect(warehouseData.completedSalesCount, 0);
      expect(warehouseData.aovCents, 0);
      // Invariant: established business viewing warehouse with 0 sales does NOT show onboarding
      expect(warehouseData.hasCompletedSale, isTrue, reason: 'Business-wide lifetime completed sales exist');
      expect(warehouseData.isFreshWorkspace, isFalse);

      // All Locations
      CurrentBusinessService.instance.setSelectedLocation('all');
      repo.locationId = 'all';
      final allData = await repo.fetchDashboardData(businessId: pilotBusinessId);
      expect(allData.locationName, 'All Locations');
      expect(allData.grossSalesCents, 1140000);
      expect(allData.grossChargedCents, 1200000);
      expect(allData.todaySalesCents, 950000);
      expect(allData.returnsTotalCents, 200000);
      expect(allData.netCollectedCents, 1000000);
      expect(allData.completedSalesCount, 1);
      expect(allData.aovCents, 1200000);
    });
  });
}
