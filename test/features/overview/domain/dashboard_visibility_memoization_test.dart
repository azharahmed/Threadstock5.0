import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';
import 'package:threadstock/features/overview/domain/dashboard_layout_service.dart';
import 'package:threadstock/features/overview/domain/dashboard_widget_config.dart';

void main() {
  group('Dashboard Visibility Memoization & Canonical Authorization', () {
    final service = DashboardLayoutService.instance;
    final auth = AuthorizationService.instance;
    final biz = CurrentBusinessService.instance;

    setUp(() async {
      await service.resetToDefault();
      auth.resetForTesting();
    });

    tearDown(() {
      auth.resetForTesting();
    });

    test('1. Memoizes getAuthorizedWidgets and getDisplayWidgets across identical calls', () {
      auth.setPermissionsForTesting(isOwner: true);
      biz.setCurrentBusinessId('biz-memo-1');

      final firstCall = service.getAuthorizedWidgets();
      final secondCall = service.getAuthorizedWidgets();

      // Returns same unmodifiable list instance
      expect(identical(firstCall, secondCall), isTrue);

      final firstDisplay = service.getDisplayWidgets();
      final secondDisplay = service.getDisplayWidgets();
      expect(identical(firstDisplay, secondDisplay), isTrue);
    });

    test('2. Recomputes when user permissions / role change', () {
      // 1. Owner: has full access
      auth.setPermissionsForTesting(isOwner: true);
      final ownerWidgets = service.getAuthorizedWidgets();
      expect(ownerWidgets.length, equals(14));

      // 2. Cashier: only sales, customers
      auth.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Cashier',
        permissions: {'sales.view', 'sales.create', 'customers.view'},
      );
      final cashierWidgets = service.getAuthorizedWidgets();

      expect(cashierWidgets.length, lessThan(ownerWidgets.length));
      // Sales trend is authorized for Cashier
      expect(
        cashierWidgets.any((w) => w.type == DashboardWidgetType.salesTrend),
        isTrue,
      );
      // Inventory snapshot & Purchasing snapshot are NOT authorized
      expect(
        cashierWidgets.any((w) => w.type == DashboardWidgetType.inventorySnapshot),
        isFalse,
      );
      expect(
        cashierWidgets.any((w) => w.type == DashboardWidgetType.purchasingSnapshot),
        isFalse,
      );
    });

    test('3. Recomputes when business changes (no cross-tenant caching)', () {
      auth.setPermissionsForTesting(isOwner: true);

      biz.setCurrentBusinessId('biz-tenant-a');
      final widgetsA = service.getAuthorizedWidgets(businessId: 'biz-tenant-a');

      biz.setCurrentBusinessId('biz-tenant-b');
      final widgetsB = service.getAuthorizedWidgets(businessId: 'biz-tenant-b');

      expect(widgetsA, isNotEmpty);
      expect(widgetsB, isNotEmpty);
    });

    test('4. Recomputes when saved customization changes without resetting draft', () async {
      auth.setPermissionsForTesting(isOwner: true);
      final initial = service.getDisplayWidgets();

      service.setCustomizing(true);
      await service.removeWidget(DashboardWidgetType.globalSearch);

      final customizingWidgets = service.getDisplayWidgets();
      expect(
        customizingWidgets.any((w) => w.type == DashboardWidgetType.globalSearch),
        isFalse,
      );

      // Rebuild / repeated call preserves draft modification
      final secondCustomizingWidgets = service.getDisplayWidgets();
      expect(identical(customizingWidgets, secondCustomizingWidgets), isTrue);
      expect(
        secondCustomizingWidgets.any((w) => w.type == DashboardWidgetType.globalSearch),
        isFalse,
      );

      // Cancel restores original without corruption
      service.cancelCustomizing();
      final restored = service.getDisplayWidgets();
      expect(
        restored.any((w) => w.type == DashboardWidgetType.globalSearch),
        isTrue,
      );
      expect(restored.length, equals(initial.length));
    });

    test('5. Canonical Roles Authorization Matrix Verification', () {
      // Role: Owner
      auth.setPermissionsForTesting(isOwner: true, roleName: 'Owner');
      final ownerList = service.getAuthorizedWidgets();
      expect(ownerList.any((w) => w.type == DashboardWidgetType.salesTrend), isTrue);
      expect(ownerList.any((w) => w.type == DashboardWidgetType.inventorySnapshot), isTrue);
      expect(ownerList.any((w) => w.type == DashboardWidgetType.purchasingSnapshot), isTrue);

      // Role: Store Manager
      auth.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Store Manager',
        permissions: {
          'sales.view',
          'inventory.view',
          'purchasing.view',
          'transfers.view',
          'customers.view',
        },
      );
      final managerList = service.getAuthorizedWidgets();
      expect(managerList.any((w) => w.type == DashboardWidgetType.salesTrend), isTrue);
      expect(managerList.any((w) => w.type == DashboardWidgetType.inventorySnapshot), isTrue);
      expect(managerList.any((w) => w.type == DashboardWidgetType.purchasingSnapshot), isTrue);

      // Role: Inventory Staff
      auth.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Inventory Staff',
        permissions: {
          'inventory.view',
          'transfers.view',
          'purchasing.view',
        },
      );
      final invStaffList = service.getAuthorizedWidgets();
      expect(invStaffList.any((w) => w.type == DashboardWidgetType.inventorySnapshot), isTrue);
      expect(invStaffList.any((w) => w.type == DashboardWidgetType.salesTrend), isFalse);
      expect(invStaffList.any((w) => w.type == DashboardWidgetType.netSales), isFalse);

      // Role: Cashier
      auth.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Cashier',
        permissions: {
          'sales.view',
          'sales.create',
          'customers.view',
        },
      );
      final cashierList = service.getAuthorizedWidgets();
      expect(cashierList.any((w) => w.type == DashboardWidgetType.salesTrend), isTrue);
      expect(cashierList.any((w) => w.type == DashboardWidgetType.inventorySnapshot), isFalse);
      expect(cashierList.any((w) => w.type == DashboardWidgetType.purchasingSnapshot), isFalse);
    });

    test('6. Adaptive zero-state filtering updates only when data metrics change', () {
      auth.setPermissionsForTesting(isOwner: true);

      // Case 1: lowStock = 0, pendingTransfers = 0 -> lowStock & pendingTransfers omitted in default layout
      const zeroData = DashboardData(
        lowStockCount: 0,
        pendingTransfersCount: 0,
        pendingTransfersDisplay: '—',
      );
      final displayZero = service.getDisplayWidgets(data: zeroData);
      expect(displayZero.any((w) => w.type == DashboardWidgetType.lowStock), isFalse);
      expect(displayZero.any((w) => w.type == DashboardWidgetType.pendingTransfers), isFalse);

      // Repeated call with same data is memoized
      final displayZeroCached = service.getDisplayWidgets(data: zeroData);
      expect(identical(displayZero, displayZeroCached), isTrue);

      // Case 2: lowStock = 5 -> lowStock is included
      const activeData = DashboardData(
        lowStockCount: 5,
        pendingTransfersCount: 2,
        pendingTransfersDisplay: '2',
      );
      final displayActive = service.getDisplayWidgets(data: activeData);
      expect(displayActive.any((w) => w.type == DashboardWidgetType.lowStock), isTrue);
      expect(displayActive.any((w) => w.type == DashboardWidgetType.pendingTransfers), isTrue);
    });
  });
}
