import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/authorization_service.dart';

import '../helpers/test_supabase_harness.dart';

void main() {
  setUpAll(() async {
    await TestSupabaseHarness.initialize();
  });

  setUp(() {
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      roleName: 'Owner',
      permissions: AuthorizationService.allCatalogPermissions.toSet(),
    );
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
  });

  group('AppShell.navIndexForRoute — Authoritative Route Matching', () {
    test('nested route /purchasing/create maps strictly to Purchasing (3)', () {
      expect(AppShell.navIndexForRoute('/purchasing/create'), 3);
      expect(AppShell.navIndexForRoute('/purchasing/po-123'), 3);
      expect(AppShell.navIndexForRoute('/purchasing'), 3);
    });

    test('nested route /transfers/TR-1042 maps strictly to Transfers (4)', () {
      expect(AppShell.navIndexForRoute('/transfers/TR-1042'), 4);
      expect(AppShell.navIndexForRoute('/transfers/new'), 4);
      expect(AppShell.navIndexForRoute('/transfers'), 4);
    });

    test('catalog sub-routes map with explicit prefix ownership', () {
      expect(AppShell.navIndexForRoute('/catalog/collections'), 12);
      expect(AppShell.navIndexForRoute('/catalog/collections/summer'), 12);
      expect(AppShell.navIndexForRoute('/catalog/brands'), 13);
      expect(AppShell.navIndexForRoute('/catalog/brands/nike'), 13);
      expect(AppShell.navIndexForRoute('/catalog/attributes'), 14);
      expect(AppShell.navIndexForRoute('/catalog/attributes/colors'), 14);
      expect(AppShell.navIndexForRoute('/catalog'), 11);
      expect(AppShell.navIndexForRoute('/catalog/items'), 11);
    });

    test('all core routes map to their unique expected parent indices', () {
      expect(AppShell.navIndexForRoute('/overview'), 0);
      expect(AppShell.navIndexForRoute('/'), 0);
      expect(AppShell.navIndexForRoute('/inventory'), 1);
      expect(AppShell.navIndexForRoute('/sales'), 2);
      expect(AppShell.navIndexForRoute('/sale/101'), 2);
      expect(AppShell.navIndexForRoute('/customers'), 15);
      expect(AppShell.navIndexForRoute('/purchasing'), 3);
      expect(AppShell.navIndexForRoute('/transfers'), 4);
      expect(AppShell.navIndexForRoute('/suppliers'), 5);
      expect(AppShell.navIndexForRoute('/insights'), 6);
      expect(AppShell.navIndexForRoute('/ai'), 7);
      expect(AppShell.navIndexForRoute('/automations'), 8);
      expect(AppShell.navIndexForRoute('/team'), 16);
      expect(AppShell.navIndexForRoute('/settings'), 9);
      expect(AppShell.navIndexForRoute('/profile'), 10);
    });

    test('unknown or empty routes return null safely without false match', () {
      expect(AppShell.navIndexForRoute(null), isNull);
      expect(AppShell.navIndexForRoute(''), isNull);
      expect(AppShell.navIndexForRoute('/unknown-route'), isNull);
    });
  });

  group('Shared Sidebar Navigation Component — Visual State Isolation', () {
    Future<void> pumpShell(WidgetTester tester, {int initialIndex = 3}) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());
      addTearDown(() => tester.view.resetDevicePixelRatio());

      final originalOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.toString().contains('overflowed by')) return;
        originalOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = originalOnError);

      await tester.pumpWidget(
        MaterialApp(home: AppShell(initialIndex: initialIndex)),
      );
      await tester.pumpAndSettle();
    }

    /// Helper to verify a nav item Container's background decoration color.
    Color getNavItemBackgroundColor(WidgetTester tester, int index) {
      final inkWellFinder = find.byKey(ValueKey('nav_item_$index'));
      final inkWellWidget = tester.widget<InkWell>(inkWellFinder);
      final container = inkWellWidget.child as Container;
      final decoration = container.decoration as BoxDecoration?;
      return decoration?.color ?? Colors.transparent;
    }

    /// Helper to verify a nav item Container's border decoration.
    Border? getNavItemBorder(WidgetTester tester, int index) {
      final inkWellFinder = find.byKey(ValueKey('nav_item_$index'));
      final inkWellWidget = tester.widget<InkWell>(inkWellFinder);
      final container = inkWellWidget.child as Container;
      final decoration = container.decoration as BoxDecoration?;
      return decoration?.border as Border?;
    }

    /// Helper to verify a nav item's text color.
    Color getNavItemTextColor(WidgetTester tester, int index) {
      final inkWellFinder = find.byKey(ValueKey('nav_item_$index'));
      final textFinder = find.descendant(
        of: inkWellFinder,
        matching: find.byType(Text),
      );
      final textWidget = tester.widget<Text>(textFinder.first);
      return textWidget.style?.color ?? Colors.transparent;
    }

    testWidgets(
      '1. Exactly ONE active item at initial state; previous is transparent',
      (tester) async {
        await pumpShell(tester, initialIndex: 3); // Purchasing active

        // Purchasing must have full active background
        expect(
          getNavItemBackgroundColor(tester, 3),
          AppShell.navActiveBackgroundColor,
          reason:
              'Purchasing (index 3) must have warm active surface AppShell.navActiveBackgroundColor',
        );

        // Transfers must have transparent background
        expect(
          getNavItemBackgroundColor(tester, 4),
          Colors.transparent,
          reason: 'Transfers (index 4) must NOT be active',
        );

        // Verify across other menu items that ONLY ONE item has active background
        final allIndices = [
          0,
          1,
          2,
          3,
          4,
          5,
          6,
          7,
          8,
          11,
          12,
          13,
          14,
          15,
          16,
          9,
        ];
        int activeCount = 0;
        for (final idx in allIndices) {
          if (getNavItemBackgroundColor(tester, idx) ==
              AppShell.navActiveBackgroundColor) {
            activeCount++;
          }
        }
        expect(
          activeCount,
          1,
          reason: 'At most ONE active navigation item at any moment',
        );
      },
    );

    testWidgets(
      '2. Hover does NOT activate item; hover color is distinct from active',
      (tester) async {
        await pumpShell(tester, initialIndex: 3); // Purchasing active

        final transfersFinder = find.byKey(const ValueKey('nav_item_4'));
        expect(transfersFinder, findsOneWidget);

        // Simulate pointer hover over Transfers
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);

        await gesture.moveTo(tester.getCenter(transfersFinder));
        await tester.pumpAndSettle();

        // Transfers should now have hover tint AppShell.navHoverBackgroundColor, NEVER active surface AppShell.navActiveBackgroundColor
        expect(
          getNavItemBackgroundColor(tester, 4),
          AppShell.navHoverBackgroundColor,
          reason:
              'Hover must have subtle neutral wash AppShell.navHoverBackgroundColor, NOT active AppShell.navActiveBackgroundColor',
        );

        // Hover must have transparent border (NO card border!)
        final hoverBorder = getNavItemBorder(tester, 4);
        expect(hoverBorder?.top.color, Colors.transparent);

        // Hover must NOT have gold text
        expect(
          getNavItemTextColor(tester, 4),
          isNot(AppShell.navActiveTextColor),
        );

        // Purchasing must STILL remain the unique active item with warm selected surface, border, and gold text
        expect(
          getNavItemBackgroundColor(tester, 3),
          AppShell.navActiveBackgroundColor,
          reason: 'Purchasing remains the active route during Transfers hover',
        );
        final activeBorder = getNavItemBorder(tester, 3);
        expect(activeBorder?.top.color, AppShell.navActiveBorderColor);
        expect(getNavItemTextColor(tester, 3), AppShell.navActiveTextColor);

        // Ensure active item count remains strictly 1
        final allIndices = [
          0,
          1,
          2,
          3,
          4,
          5,
          6,
          7,
          8,
          11,
          12,
          13,
          14,
          15,
          16,
          9,
        ];
        int activeCount = 0;
        for (final idx in allIndices) {
          if (getNavItemBackgroundColor(tester, idx) ==
              const Color(0xFFFAF3E8)) {
            activeCount++;
          }
        }
        expect(activeCount, 1);
      },
    );

    testWidgets(
      '3. On navigation click, previous item clears immediately and new becomes active',
      (tester) async {
        await pumpShell(tester, initialIndex: 3); // Purchasing active

        expect(getNavItemBackgroundColor(tester, 3), const Color(0xFFFAF3E8));
        expect(getNavItemBackgroundColor(tester, 4), Colors.transparent);

        // Tap Transfers
        await tester.tap(find.byKey(const ValueKey('nav_item_4')));
        await tester.pumpAndSettle();

        // Purchasing immediately loses active state
        expect(
          getNavItemBackgroundColor(tester, 3),
          Colors.transparent,
          reason:
              'Purchasing must immediately lose active styling when Transfers is clicked',
        );

        // Transfers becomes the active item
        expect(
          getNavItemBackgroundColor(tester, 4),
          const Color(0xFFFAF3E8),
          reason: 'Transfers must immediately become active',
        );

        // Exactly ONE item is active
        final allIndices = [
          0,
          1,
          2,
          3,
          4,
          5,
          6,
          7,
          8,
          11,
          12,
          13,
          14,
          15,
          16,
          9,
        ];
        int activeCount = 0;
        for (final idx in allIndices) {
          if (getNavItemBackgroundColor(tester, idx) ==
              const Color(0xFFFAF3E8)) {
            activeCount++;
          }
        }
        expect(activeCount, 1);
      },
    );

    testWidgets(
      '4. Rapid navigation between Purchasing and Transfers never produces dual active backgrounds',
      (tester) async {
        await pumpShell(tester, initialIndex: 3);

        for (int i = 0; i < 4; i++) {
          // Tap Transfers
          await tester.tap(find.byKey(const ValueKey('nav_item_4')));
          await tester.pump();
          expect(getNavItemBackgroundColor(tester, 4), const Color(0xFFFAF3E8));
          expect(getNavItemBackgroundColor(tester, 3), Colors.transparent);

          // Tap Purchasing
          await tester.tap(find.byKey(const ValueKey('nav_item_3')));
          await tester.pump();
          expect(getNavItemBackgroundColor(tester, 3), const Color(0xFFFAF3E8));
          expect(getNavItemBackgroundColor(tester, 4), Colors.transparent);
        }
      },
    );

    testWidgets(
      '5. Pointer boundary between adjacent items maintains at most one hover state',
      (tester) async {
        await pumpShell(tester, initialIndex: 0); // Overview active

        final purchasingFinder = find.byKey(const ValueKey('nav_item_3'));
        final transfersFinder = find.byKey(const ValueKey('nav_item_4'));

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);

        // Move into Purchasing
        await gesture.moveTo(tester.getCenter(purchasingFinder));
        await tester.pumpAndSettle();
        expect(
          getNavItemBackgroundColor(tester, 3),
          AppShell.navHoverBackgroundColor,
        );
        expect(getNavItemBackgroundColor(tester, 4), Colors.transparent);

        // Move to boundary between Purchasing and Transfers
        final purchasingBottom = tester.getBottomLeft(purchasingFinder);
        final transfersTop = tester.getTopLeft(transfersFinder);
        final boundaryPoint = Offset(
          (purchasingBottom.dx + transfersTop.dx) / 2,
          (purchasingBottom.dy + transfersTop.dy) / 2,
        );
        await gesture.moveTo(boundaryPoint);
        await tester.pumpAndSettle();

        // At boundary, neither or at most one may be hovered, never both
        final pColor = getNavItemBackgroundColor(tester, 3);
        final tColor = getNavItemBackgroundColor(tester, 4);
        final bothHovered =
            (pColor == AppShell.navHoverBackgroundColor) &&
            (tColor == AppShell.navHoverBackgroundColor);
        expect(
          bothHovered,
          isFalse,
          reason: 'Boundary must never create two hover states simultaneously',
        );

        // Move into Transfers
        await gesture.moveTo(tester.getCenter(transfersFinder));
        await tester.pumpAndSettle();
        expect(
          getNavItemBackgroundColor(tester, 4),
          AppShell.navHoverBackgroundColor,
        );
        expect(getNavItemBackgroundColor(tester, 3), Colors.transparent);
      },
    );

    testWidgets(
      '6. All sidebar sections maintain strictly ONE active item upon navigation',
      (tester) async {
        await pumpShell(tester, initialIndex: 0);

        final testSequence = [
          3, // Purchasing
          4, // Transfers
          5, // Suppliers
          1, // Inventory
          2, // Sales
          15, // Customers
          16, // Team
          9, // Settings
        ];

        for (final targetIndex in testSequence) {
          await tester.tap(find.byKey(ValueKey('nav_item_$targetIndex')));
          await tester.pumpAndSettle();

          expect(
            getNavItemBackgroundColor(tester, targetIndex),
            const Color(0xFFFAF3E8),
            reason: 'Item $targetIndex should be active after tap',
          );

          int activeCount = 0;
          final allIndices = [
            0,
            1,
            2,
            3,
            4,
            5,
            6,
            7,
            8,
            11,
            12,
            13,
            14,
            15,
            16,
            9,
          ];
          for (final idx in allIndices) {
            if (getNavItemBackgroundColor(tester, idx) ==
                const Color(0xFFFAF3E8)) {
              activeCount++;
            }
          }
          expect(
            activeCount,
            1,
            reason: 'Exactly one active item after navigating to $targetIndex',
          );
        }
      },
    );

    testWidgets(
      '7. Keyboard focus does not produce second active route state',
      (tester) async {
        await pumpShell(tester, initialIndex: 3); // Purchasing active

        // Request keyboard focus onto Transfers (index 4)
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();

        // Transfers must NOT have the active background 0xFFFAF3E8
        expect(
          getNavItemBackgroundColor(tester, 4),
          isNot(const Color(0xFFFAF3E8)),
        );

        // Purchasing remains the sole active route
        expect(getNavItemBackgroundColor(tester, 3), const Color(0xFFFAF3E8));

        // Active items count remains strictly 1
        final allIndices = [
          0,
          1,
          2,
          3,
          4,
          5,
          6,
          7,
          8,
          11,
          12,
          13,
          14,
          15,
          16,
          9,
        ];
        int activeCount = 0;
        for (final idx in allIndices) {
          if (getNavItemBackgroundColor(tester, idx) ==
              const Color(0xFFFAF3E8)) {
            activeCount++;
          }
        }
        expect(activeCount, 1);
      },
    );
  });

  group('Sidebar Route Sync — active item follows the Navigator route', () {
    const activeColor = Color(0xFFFAF3E8);
    const allIndices = [0, 1, 2, 3, 4, 5, 6, 7, 8, 11, 12, 13, 14, 15, 16, 9];

    /// Mirrors AppRouter's fallthrough: every named route renders AppShell()
    /// without an initialIndex, so the shell must derive its section purely
    /// from the route name.
    Route<dynamic> shellRoute(RouteSettings s) =>
        MaterialPageRoute(settings: s, builder: (_) => const AppShell());

    Future<GlobalKey<NavigatorState>> pumpRouted(
      WidgetTester tester,
      String initialRoute,
    ) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());
      addTearDown(() => tester.view.resetDevicePixelRatio());
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.toString().contains('overflowed by')) return;
        originalOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = originalOnError);

      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navKey,
          initialRoute: initialRoute,
          onGenerateRoute: shellRoute,
          // Single deep-linked route (no implicit '/' + parent stacking).
          onGenerateInitialRoutes: (name) => [
            shellRoute(RouteSettings(name: name)),
          ],
        ),
      );
      await tester.pumpAndSettle();
      return navKey;
    }

    Color bg(WidgetTester tester, int index) {
      final ink = tester.widget<InkWell>(
        find.byKey(ValueKey('nav_item_$index')),
      );
      return ((ink.child as Container).decoration as BoxDecoration?)?.color ??
          Colors.transparent;
    }

    void expectOnlyActive(WidgetTester tester, int expected) {
      final active = allIndices.where((i) => bg(tester, i) == activeColor);
      expect(active.toList(), [expected]);
    }

    testWidgets('Deep link /purchasing/create activates Purchasing only', (
      tester,
    ) async {
      await pumpRouted(tester, '/purchasing/create');
      expectOnlyActive(tester, 3);
    });

    testWidgets('Deep link /catalog/collections activates Collections only', (
      tester,
    ) async {
      await pumpRouted(tester, '/catalog/collections');
      expectOnlyActive(tester, 12);
    });

    testWidgets('Programmatic push, Back, and Forward (re-push) stay in sync', (
      tester,
    ) async {
      final nav = await pumpRouted(tester, '/customers');
      expectOnlyActive(tester, 15);

      // Programmatic navigation
      unawaited(nav.currentState!.pushNamed('/transfers/TR-1042'));
      await tester.pumpAndSettle();
      expectOnlyActive(tester, 4);

      // Back
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      expectOnlyActive(tester, 15);

      // Forward (Navigator 1.0 has no forward stack; re-navigation)
      unawaited(nav.currentState!.pushNamed('/transfers/TR-1042'));
      await tester.pumpAndSettle();
      expectOnlyActive(tester, 4);
    });

    testWidgets('Back restores the in-shell section the user left, not stale', (
      tester,
    ) async {
      final nav = await pumpRouted(tester, '/customers');
      await tester.tap(find.byKey(const ValueKey('nav_item_3')));
      await tester.pumpAndSettle();
      expectOnlyActive(tester, 3);

      unawaited(nav.currentState!.pushNamed('/inventory'));
      await tester.pumpAndSettle();
      expectOnlyActive(tester, 1);

      nav.currentState!.pop();
      await tester.pumpAndSettle();
      // Body and sidebar both still show Purchasing — no snap back to /customers.
      expectOnlyActive(tester, 3);
    });

    testWidgets('Opening/closing a dialog does not reset sidebar selection', (
      tester,
    ) async {
      final nav = await pumpRouted(tester, '/customers');
      await tester.tap(find.byKey(const ValueKey('nav_item_4')));
      await tester.pumpAndSettle();
      expectOnlyActive(tester, 4);

      unawaited(showDialog<void>(
        context: nav.currentContext!,
        builder: (_) => const AlertDialog(content: Text('x')),
      ));
      await tester.pumpAndSettle();
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      expectOnlyActive(tester, 4);
    });

    testWidgets('Redirect after an action (replace / remove-until) syncs', (
      tester,
    ) async {
      final nav = await pumpRouted(tester, '/purchasing/create');
      expectOnlyActive(tester, 3);

      unawaited(nav.currentState!.pushReplacementNamed('/purchasing'));
      await tester.pumpAndSettle();
      expectOnlyActive(tester, 3);

      unawaited(nav.currentState!.pushNamedAndRemoveUntil('/suppliers', (_) => false));
      await tester.pumpAndSettle();
      expectOnlyActive(tester, 5);

      unawaited(nav.currentState!.pushNamedAndRemoveUntil('/overview', (_) => false));
      await tester.pumpAndSettle();
      expectOnlyActive(tester, 0);
    });
  });
}
