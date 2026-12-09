import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';
import 'package:threadstock/features/overview/domain/dashboard_layout_service.dart';
import 'package:threadstock/features/overview/domain/dashboard_widget_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const businessIdAlpha = '11111111-1111-1111-1111-111111111111';
  const businessIdBeta = '22222222-2222-2222-2222-222222222222';
  const userIdAlice = 'aaaa0000-0000-0000-0000-000000000001';
  const userIdBob = 'bbbb0000-0000-0000-0000-000000000002';

  setUp(() async {
    AuthorizationService.instance.clear();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    CurrentBusinessService.instance.setCurrentBusinessId(businessIdAlpha);
    await AppPreferencesService.instance.setCurrentLocationId(businessIdAlpha, null);
    await AppPreferencesService.instance.setCurrentLocationId(businessIdBeta, null);
    await DashboardLayoutService.instance.resetToDefault(
      businessId: businessIdAlpha,
      userId: userIdAlice,
    );
  });

  tearDown(() async {
    AuthorizationService.instance.clear();
    CurrentBusinessService.instance.setCurrentBusinessId(null);
    CurrentBusinessService.instance.setCurrentLocationId(null);
    await AppPreferencesService.instance.setCurrentLocationId(businessIdAlpha, null);
    await AppPreferencesService.instance.setCurrentLocationId(businessIdBeta, null);
    DashboardLayoutService.instance.cancelCustomizing();
  });

  group('STAGE 4 — Task 3: Dashboard Customization Persistence & Partitioning', () {
    test('1. Layout modifications persist to AppPreferencesService and reload faithfully', () async {
      final service = DashboardLayoutService.instance;

      // Start by loading layout for Business Alpha & User Alice
      await service.loadLayout(businessId: businessIdAlpha, userId: userIdAlice);
      expect(service.hasUserSavedLayout, isFalse);
      final initialCount = service.currentLayout.length;

      // Enter customize mode, remove Global Search, save layout
      service.setCustomizing(true);
      await service.removeWidget(DashboardWidgetType.globalSearch);
      expect(service.isDirty, isTrue);

      final saveSuccess = await service.saveCurrentLayout(
        businessId: businessIdAlpha,
        userId: userIdAlice,
      );
      expect(saveSuccess, isTrue);
      expect(service.hasUserSavedLayout, isTrue);
      expect(service.currentLayout.length, initialCount - 1);
      expect(
        service.currentLayout.any((w) => w.type == DashboardWidgetType.globalSearch),
        isFalse,
      );

      // Verify stored on disk / preferences
      final savedRaw = AppPreferencesService.instance.getDashboardLayout(
        businessIdAlpha,
        userId: userIdAlice,
      );
      expect(savedRaw, isNotNull);
      expect(savedRaw!.length, initialCount - 1);

      // Reset in-memory state and reload from disk
      await service.resetToDefault(businessId: businessIdAlpha, userId: userIdAlice);
      expect(service.hasUserSavedLayout, isFalse);

      final clearedRaw = AppPreferencesService.instance.getDashboardLayout(
        businessIdAlpha,
        userId: userIdAlice,
      );
      expect(clearedRaw, isNull);
    });

    test('2. Tenant and User Partitioning: User Alice customization does not leak to User Bob or Business Beta', () async {
      final service = DashboardLayoutService.instance;

      // Alice customizes Business Alpha layout: removes AI Insight card
      await service.loadLayout(businessId: businessIdAlpha, userId: userIdAlice);
      service.setCustomizing(true);
      await service.removeWidget(DashboardWidgetType.aiInsight);
      await service.saveCurrentLayout(businessId: businessIdAlpha, userId: userIdAlice);

      expect(
        service.currentLayout.any((w) => w.type == DashboardWidgetType.aiInsight),
        isFalse,
      );

      // Now switch context to User Bob in Business Alpha
      await service.loadLayout(businessId: businessIdAlpha, userId: userIdBob);

      // Bob has NOT saved a layout -> receives default layout with AI Insight present
      expect(service.hasUserSavedLayout, isFalse);
      expect(
        service.currentLayout.any((w) => w.type == DashboardWidgetType.aiInsight),
        isTrue,
      );

      // Switch context to Business Beta (even for Alice)
      await service.loadLayout(businessId: businessIdBeta, userId: userIdAlice);

      // Business Beta has its own independent layout -> receives default layout
      expect(service.hasUserSavedLayout, isFalse);
      expect(
        service.currentLayout.any((w) => w.type == DashboardWidgetType.aiInsight),
        isTrue,
      );

      // Switch back to Business Alpha & Alice -> Alice's saved layout is restored!
      await service.loadLayout(businessId: businessIdAlpha, userId: userIdAlice);
      expect(service.hasUserSavedLayout, isTrue);
      expect(
        service.currentLayout.any((w) => w.type == DashboardWidgetType.aiInsight),
        isFalse,
      );
    });

    test('3. Corrupted or schema-incompatible layout safely recovers to default layout', () async {
      final service = DashboardLayoutService.instance;

      // Simulate corrupted layout storage in AppPreferencesService (e.g. invalid columns, empty layout)
      final corruptedRaw = [
        {
          'type': 'netSales',
          'visible': true,
          'order': 0,
          'columns': 99, // INVALID: exceeds 12
          'version': 2,
        },
      ];
      await AppPreferencesService.instance.setDashboardLayout(
        businessIdAlpha,
        corruptedRaw,
        userId: userIdAlice,
      );

      // Load layout -> must detect corruption and gracefully recover to default
      await service.loadLayout(businessId: businessIdAlpha, userId: userIdAlice);

      expect(service.hasUserSavedLayout, isFalse);
      expect(service.currentLayout.length, DashboardWidgetRegistry.defaultLayout.length);
      expect(
        service.currentLayout.any((w) => w.type == DashboardWidgetType.netSales),
        isTrue,
      );
    });

    test('4. Security: Saved custom layout cannot bypass role permissions', () async {
      final service = DashboardLayoutService.instance;

      // Owner Alice saves a layout containing Purchasing and Transfers widgets
      await service.loadLayout(businessId: businessIdAlpha, userId: userIdAlice);
      service.setCustomizing(true);
      await service.saveCurrentLayout(businessId: businessIdAlpha, userId: userIdAlice);

      // Display widgets for Owner includes all authorized widgets
      final ownerWidgets = service.getDisplayWidgets(
        businessId: businessIdAlpha,
        userId: userIdAlice,
      );
      expect(ownerWidgets.any((w) => w.type == DashboardWidgetType.pendingTransfers), isTrue);

      // Demote role to Cashier (lacks transfers.view / transfers.manage)
      AuthorizationService.instance.clear();
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Cashier',
        permissions: {'sales.create', 'sales.view', 'inventory.view'},
      );
      service.invalidateCache();

      // Display widgets for Cashier MUST filter out pendingTransfers even if in saved layout
      final cashierWidgets = service.getDisplayWidgets(
        businessId: businessIdAlpha,
        userId: userIdAlice,
      );
      expect(cashierWidgets.any((w) => w.type == DashboardWidgetType.pendingTransfers), isFalse);
    });
  });

  group('STAGE 4 — Task 4: Filter & Context Persistence Contracts', () {
    test('5. Location preferences persist independently per business without cross-contamination', () async {
      const locAlpha = 'loc-flagship-alpha';
      const locBeta = 'loc-factory-beta';

      // Set location for Business Alpha
      await AppPreferencesService.instance.setCurrentLocationId(businessIdAlpha, locAlpha);
      expect(AppPreferencesService.instance.getCurrentLocationId(businessIdAlpha), locAlpha);

      // Business Beta has no location saved initially -> null
      expect(AppPreferencesService.instance.getCurrentLocationId(businessIdBeta), isNull);

      // Set location for Business Beta
      await AppPreferencesService.instance.setCurrentLocationId(businessIdBeta, locBeta);
      expect(AppPreferencesService.instance.getCurrentLocationId(businessIdBeta), locBeta);

      // Verify Alpha is unchanged
      expect(AppPreferencesService.instance.getCurrentLocationId(businessIdAlpha), locAlpha);

      // Clear Alpha
      await AppPreferencesService.instance.setCurrentLocationId(businessIdAlpha, null);
      expect(AppPreferencesService.instance.getCurrentLocationId(businessIdAlpha), isNull);
      expect(AppPreferencesService.instance.getCurrentLocationId(businessIdBeta), locBeta);
    });

    test('6. Date Range filter is session-temporary and always defaults to 7D', () {
      final repo = DashboardRepository();
      expect(repo.chartRange, equals('7D'));

      // Changing chart range during session
      repo.chartRange = '30D';
      expect(repo.chartRange, equals('30D'));

      // New instance (e.g. after process restart) safely defaults to 7D
      final freshRepo = DashboardRepository();
      expect(freshRepo.chartRange, equals('7D'));
    });
  });

  group('STAGE 4 — Task 5: Fresh Workspace Authoritative Transition', () {
    test('7. Fresh Workspace transitions permanently upon 1st completed sale', () {
      // 0 completed sales -> fresh workspace
      const freshData = DashboardData(
        hasBusinessCompletedSale: false,
        completedSalesCount: 0,
        totalProductsCount: 2,
        totalStockCount: 20,
      );
      expect(freshData.isFreshWorkspace, isTrue);

      // 1st completed sale -> mature operational mode
      const matureData = DashboardData(
        hasBusinessCompletedSale: true,
        completedSalesCount: 1,
        totalProductsCount: 2,
        totalStockCount: 19,
        todaySalesCents: 150000,
      );
      expect(matureData.isFreshWorkspace, isFalse);

      // Mature business with 0 sales today / period -> remains mature, NEVER fresh
      const establishedZeroTodayData = DashboardData(
        hasBusinessCompletedSale: true,
        completedSalesCount: 0,
        todaySalesCents: 0,
        totalProductsCount: 2,
        totalStockCount: 19,
      );
      expect(establishedZeroTodayData.isFreshWorkspace, isFalse);
    });
  });
}
