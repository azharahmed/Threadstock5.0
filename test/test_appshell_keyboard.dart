import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/app/widgets/command_palette_dialog.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';

class _MockTransfersRepo extends TransfersRepository {
  @override
  Future<List<Map<String, dynamic>>> getTransfers({String? businessId, String? destinationLocationId}) async => [];
  @override
  Future<Map<String, dynamic>?> getTransferDetails({required String transferId, String? businessId}) async => null;
}

void main() {
  testWidgets('AppShell keyboard accessibility: Tab traversal to Search, AI, Notifications, and Sales', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    addTearDown(() => AuthorizationService.instance.resetForTesting());

    TransfersRepository.setInstanceForTesting(_MockTransfersRepo());
    addTearDown(() => TransfersRepository.setInstanceForTesting(null));

    await tester.pumpWidget(
      const MaterialApp(
        home: AppShell(
          initialIndex: 4,
          currentRoute: '/transfers',
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Theme toggle is honestly disabled and cannot request focus
    final themeFinder = find.ancestor(
      of: find.byIcon(Icons.dark_mode_outlined),
      matching: find.byType(Focus),
    );
    expect(themeFinder, findsWidgets);
    final themeFocus = tester.widget<Focus>(themeFinder.first);
    expect(themeFocus.canRequestFocus, isFalse);

    // 2. Tab to Search
    // First Tab lands on Search
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();

    final searchContainerFinder = find.descendant(
      of: find.byKey(const ValueKey('top_bar_search_action')),
      matching: find.byType(Container),
    );
    expect(searchContainerFinder, findsWidgets);
    final searchContainer = tester.widget<Container>(searchContainerFinder.first);
    final searchBorder = (searchContainer.decoration as BoxDecoration).border as Border;
    expect(searchBorder.top.color, AppShell.navFocusBorderColor);
    expect(searchBorder.top.width, 1.5);

    // Press Enter on Search -> opens Command Palette
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(CommandPaletteDialog), findsOneWidget);

    // Dismiss dialog with Escape
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(CommandPaletteDialog), findsNothing);

    final aiFocusFinder = find.ancestor(
      of: find.byKey(const ValueKey('top_bar_ai_action')),
      matching: find.byType(Focus),
    );
    final Focus aiFocusWidget = tester.widget<Focus>(aiFocusFinder.first);

    while (true) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final focusedNode = FocusManager.instance.primaryFocus;
      final ctx = focusedNode?.context;
      if (ctx != null && ctx.widget == aiFocusWidget) {
        break;
      }
    }

    final aiContainerFinder = find.descendant(
      of: find.byKey(const ValueKey('top_bar_ai_action')),
      matching: find.byType(Container),
    );
    expect(aiContainerFinder, findsWidgets);
    final aiContainer = tester.widget<Container>(aiContainerFinder.first);
    final aiBorder = (aiContainer.decoration as BoxDecoration).border as Border;
    expect(aiBorder.top.color, AppShell.navFocusBorderColor);
    expect(aiBorder.top.width, 1.5);

    // 4. Tab to Notifications Action
    while (true) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final focusedNode = FocusManager.instance.primaryFocus;
      final ctx = focusedNode?.context;
      if (ctx != null && find.descendant(of: find.byElementPredicate((e) => e == ctx), matching: find.byKey(const ValueKey('top_bar_notifications_action'))).evaluate().isNotEmpty) {
        break;
      }
    }

    final notifContainerFinder = find.descendant(
      of: find.byKey(const ValueKey('top_bar_notifications_action')),
      matching: find.byType(Container),
    );
    expect(notifContainerFinder, findsWidgets);
    final notifContainer = tester.widget<Container>(notifContainerFinder.first);
    final notifBorder = (notifContainer.decoration as BoxDecoration).border as Border;
    expect(notifBorder.top.color, AppShell.navFocusBorderColor);
    expect(notifBorder.top.width, 1.5);

    // Press Enter on Notifications -> toggles Activity Drawer
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Activity'), findsWidgets);

    // 5. Tab to Sales Nav Item (nav_item_2)
    while (true) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final focusedNode = FocusManager.instance.primaryFocus;
      final ctx = focusedNode?.context;
      if (ctx != null && find.descendant(of: find.byElementPredicate((e) => e == ctx), matching: find.byKey(const ValueKey('nav_item_2'))).evaluate().isNotEmpty) {
        break;
      }
    }

    final salesContainerFinder = find.descendant(
      of: find.byKey(const ValueKey('nav_item_2')),
      matching: find.byType(Container),
    );
    expect(salesContainerFinder, findsWidgets);
    final salesContainer = tester.widget<Container>(salesContainerFinder.first);
    final salesBorder = (salesContainer.decoration as BoxDecoration).border as Border;
    expect(salesBorder.top.color, AppShell.navFocusBorderColor);
    expect(salesBorder.top.width, 1.0);

    // Press Enter on Sales -> navigates to Sales
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Sales'), findsWidgets);
  });
}
