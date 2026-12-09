import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/app/shell/providers/app_shell_controller.dart';
import 'package:threadstock/core/providers/app_providers.dart';
import 'package:threadstock/features/inventory/presentation/providers/inventory_catalog_controller.dart';
import 'package:threadstock/features/profile/data/user_session_service.dart';
import 'package:threadstock/features/profile/domain/models/user_session.dart';
import 'package:threadstock/features/profile/presentation/providers/active_sessions_provider.dart';
import 'package:threadstock/features/sales/presentation/providers/pos_cart_controller.dart';

void main() {
  group('Riverpod core & feature controllers', () {
    tearDown(UserSessionService.resetForTesting);

    test('ActiveSessionsController loads and revokes remote sessions', () async {
      final now = DateTime.now().toUtc();
      final sessions = <UserSession>[
        UserSession(
          sessionId: 'sess-current',
          userId: 'user-1',
          createdAt: now.subtract(const Duration(hours: 1)),
          notAfter: now.add(const Duration(days: 7)),
          userAgent: 'Chrome on Windows',
          isCurrentSession: true,
        ),
        UserSession(
          sessionId: 'sess-remote',
          userId: 'user-1',
          createdAt: now.subtract(const Duration(hours: 3)),
          notAfter: now.add(const Duration(days: 7)),
          userAgent: 'Safari on macOS',
          isCurrentSession: false,
        ),
      ];

      UserSessionService.testSessionLoader = () => List<UserSession>.from(sessions);
      UserSessionService.testSignOutSession = (id) async {
        sessions.removeWhere((s) => s.sessionId == id);
      };

      final container = ProviderContainer();
      addTearDown(container.dispose);

      final initial = await container.read(activeSessionsProvider.future);
      expect(initial.length, equals(2));

      await container
          .read(activeSessionsProvider.notifier)
          .revokeSession('sess-remote');
      final after = container.read(activeSessionsProvider).requireValue;
      expect(after.length, equals(1));
      expect(after.single.sessionId, equals('sess-current'));
    });

    test('InventoryCatalogController resets pagination on filter/sort changes', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(
        inventoryCatalogControllerProvider.notifier,
      );
      notifier.setPage(3);
      expect(container.read(inventoryCatalogControllerProvider).currentPage, 3);

      notifier.setSearchQuery('silk');
      final afterSearch = container.read(inventoryCatalogControllerProvider);
      expect(afterSearch.currentPage, equals(0));
      expect(afterSearch.hasActiveFilters, isTrue);

      notifier.toggleSelection('prod-1');
      notifier.toggleSelection('prod-2');
      expect(
        container.read(inventoryCatalogControllerProvider).selectedProductIds,
        equals({'prod-1', 'prod-2'}),
      );

      notifier.setSort(InventorySortField.price);
      expect(
        container.read(inventoryCatalogControllerProvider).sortAscending,
        isTrue,
      );
      notifier.setSort(InventorySortField.price);
      expect(
        container.read(inventoryCatalogControllerProvider).sortAscending,
        isFalse,
      );

      notifier.resetFilters();
      expect(
        container.read(inventoryCatalogControllerProvider).hasActiveFilters,
        isFalse,
      );
    });

    test('PosCartController calculates exact integer minor totals & split tenders', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(posCartControllerProvider.notifier);
      final firstKey = container.read(posCartControllerProvider).idempotencyKey;

      // 3 x ₹333.33 (33333 paise) + 12% GST (1200 bps)
      notifier.addLine(
        const PosCartLine(
          lineKey: 'v1',
          productId: 'p1',
          variantId: 'v1',
          title: 'Handloom Kurta',
          sku: 'HK-01',
          unitPriceMinor: 33333,
          quantity: 3,
          taxBasisPoints: 1200,
        ),
      );
      notifier.setOrderDiscountMinor(999); // ₹9.99 order discount

      var state = container.read(posCartControllerProvider);
      expect(state.subtotalMinor, equals(99999)); // 3 * 33333 exact
      expect(state.taxTotalMinor, equals(12000)); // 12% of 99999 = 11999.88 -> 12000
      expect(state.grandTotalMinor, equals(99999 - 999 + 12000)); // 111000
      expect(state.canCompleteCheckout, isFalse);

      // Split tender: ₹600.00 UPI + ₹550.00 Cash = ₹1,150.00 -> ₹40.00 change
      notifier.setTenders(const [
        PosTenderEntry(method: 'upi', amountMinor: 60000),
        PosTenderEntry(method: 'cash', amountMinor: 55000),
      ]);
      state = container.read(posCartControllerProvider);
      expect(state.balanceDueMinor, equals(0));
      expect(state.changeDueMinor, equals(4000));
      expect(state.canCompleteCheckout, isTrue);

      // Clear rotates idempotency key for next sale
      notifier.clearForNextSale();
      final next = container.read(posCartControllerProvider);
      expect(next.lines, isEmpty);
      expect(next.idempotencyKey, isNot(equals(firstKey)));
    });

    test('AppShellController and core provider overrides work cleanly', () {
      final container = ProviderContainer(
        overrides: [
          currentBusinessIdProvider.overrideWithValue('biz-override-1'),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(currentBusinessIdProvider), equals('biz-override-1'));

      final shell = container.read(appShellControllerProvider.notifier);
      shell.setGlobalSearchOpen(true);
      expect(container.read(appShellControllerProvider).isGlobalSearchOpen, isTrue);

      shell.setActiveRoute('inventory');
      final afterNav = container.read(appShellControllerProvider);
      expect(afterNav.activeRouteKey, equals('inventory'));
      expect(afterNav.isGlobalSearchOpen, isFalse);

      shell.setHeldSalesCount(4);
      expect(container.read(appShellControllerProvider).heldSalesCount, equals(4));
    });
  });
}
