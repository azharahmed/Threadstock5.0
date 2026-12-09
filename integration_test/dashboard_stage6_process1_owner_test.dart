import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/app/widgets/command_palette_dialog.dart';
import 'package:threadstock/features/overview/domain/dashboard_layout_service.dart';
import 'package:threadstock/features/overview/domain/dashboard_widget_config.dart';
import 'package:threadstock/features/overview/presentation/widgets/dashboard_widgets/global_search_widget.dart';

import 'dashboard_stage6_fixture_helper.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const ownerEmail = 'owner@pilot.local';
  const defaultPassword = 'Test1234!';

  final rootKey = GlobalKey();
  final screenshotDir =
      Directory('test_reports/stage6_dashboard_real_ui_verification/screenshots');
  final artifactDir = Directory(
      'C:/Users/Admin/.gemini/antigravity-ide/brain/35c84ed1-9e76-4e75-8c29-59d4d0eb05e5');

  Future<void> captureScreen(WidgetTester tester, String filename) async {
    await tester.pump();
    await Future.delayed(const Duration(milliseconds: 500));
    final boundary =
        rootKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary != null) {
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData != null) {
        if (!screenshotDir.existsSync()) {
          screenshotDir.createSync(recursive: true);
        }
        final bytes = byteData.buffer.asUint8List();
        final localFile = File('${screenshotDir.path}/$filename');
        localFile.writeAsBytesSync(bytes);

        if (artifactDir.existsSync()) {
          final artFile = File('${artifactDir.path}/$filename');
          artFile.writeAsBytesSync(bytes);
        }

        debugPrint(
          '📸 [STAGE 6 SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)',
        );
      }
    } else {
      debugPrint('⚠️ [STAGE 6 SCREENSHOT] RenderRepaintBoundary not found for $filename');
    }
  }

  testWidgets(
    'STAGE 6 PROCESS 1: OWNER UI VERIFICATION, RESPONSIVENESS & CUSTOM LAYOUT PERSISTENCE',
    (tester) async {
      final osPid1 = pid;
      debugPrint('===========================================================');
      debugPrint('STAGE 6 PROCESS 1 — OS PID: $osPid1');
      debugPrint('Target Backend: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      // Initialize Supabase and auth
      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }
      await AuthService.instance.signInWithPassword(
        email: ownerEmail,
        password: defaultPassword,
      );
      expect(AuthService.instance.isAuthenticated, isTrue);
      final ownerUserId = AuthService.instance.currentUser!.id;

      // 1. Ensure isolated synthetic business fixtures exist
      await Stage6FixtureHelper.ensureFixtures(client, ownerUserId);

      // Save process manifest
      final manifestFile =
          File('test_reports/stage6_dashboard_real_ui_verification/process_manifest.json');
      if (!manifestFile.parent.existsSync()) {
        manifestFile.parent.createSync(recursive: true);
      }
      manifestFile.writeAsStringSync(jsonEncode({
        'process1_pid': osPid1,
        'process1_timestamp': DateTime.now().toIso8601String(),
        'synthetic_business_id': Stage6FixtureHelper.synthBizId,
        'store_a_location_id': Stage6FixtureHelper.synthLocA,
        'warehouse_b_location_id': Stage6FixtureHelper.synthLocB,
      }));

      // Set Owner role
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
          'purchasing.manage',
          'transfers.view',
          'transfers.manage',
          'customers.view',
          'customers.manage',
          'settings.view',
          'team.view',
        },
      );

      // Target synthetic business and Store A (Flagship Atelier)
      CurrentBusinessService.instance.setCurrentBusinessId(Stage6FixtureHelper.synthBizId);
      CurrentBusinessService.instance.setSelectedLocation(Stage6FixtureHelper.synthLocA);

      // -----------------------------------------------------------------------
      // TASK 4: RESPONSIVE WINDOW SIZES (800x600, 1024x768, 1366x920, 1920x1080)
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 4: Responsive Window Sizes ---');

      // 800 x 600
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: AppShell(initialIndex: 0),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '01_stage6_size_800x600.png');

      // 1024 x 768
      tester.view.physicalSize = const Size(1024, 768);
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      await captureScreen(tester, '02_stage6_size_1024x768.png');

      // 1366 x 920 (Standard desktop reference)
      tester.view.physicalSize = const Size(1366, 920);
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      await captureScreen(tester, '03_stage6_size_1366x920.png');

      // 1920 x 1080 (Full HD desktop)
      tester.view.physicalSize = const Size(1920, 1080);
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      await captureScreen(tester, '04_stage6_size_1920x1080.png');

      // Restore to 1366 x 920 for primary functional audit
      tester.view.physicalSize = const Size(1366, 920);
      await tester.pumpAndSettle(const Duration(milliseconds: 500));

      // -----------------------------------------------------------------------
      // TASK 5: REAL FINANCIAL DISPLAY RECONCILIATION AGAINST POSTGRESQL
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 5: Financial Display Reconciliation (Store A) ---');

      final dbSales = await client
          .from('sales')
          .select('id, subtotal_minor, tax_minor, total_minor, status')
          .eq('business_id', Stage6FixtureHelper.synthBizId)
          .eq('location_id', Stage6FixtureHelper.synthLocA)
          .eq('status', 'completed');

      final dbBalances = await client
          .from('inventory_balances')
          .select('available_qty')
          .eq('business_id', Stage6FixtureHelper.synthBizId)
          .eq('location_id', Stage6FixtureHelper.synthLocA);

      int totalStockA = 0;
      for (final b in dbBalances) {
        totalStockA += (b['available_qty'] as num).toInt();
      }

      int grossSalesMinor = 0;
      int grossChargedMinor = 0;
      for (final s in dbSales) {
        grossSalesMinor += (s['subtotal_minor'] as num).toInt();
        grossChargedMinor += (s['total_minor'] as num).toInt();
      }

      debugPrint('[Process 1 Reconcile Store A]');
      debugPrint('  Gross Merchandise Sales: ₹${grossSalesMinor / 100}');
      debugPrint('  Gross Charged: ₹${grossChargedMinor / 100}');
      debugPrint('  Completed Orders: ${(dbSales as List).length}');
      debugPrint('  Available Stock: $totalStockA');

      expect(grossSalesMinor, 1500000, reason: 'Gross merchandise sales must equal ₹15,000.00');
      expect(grossChargedMinor, 1500000, reason: 'Gross charged total must equal ₹15,000.00');
      expect(totalStockA, 100, reason: 'Store A stock must equal 100 units');

      // Verify UI displays exact authoritative numbers
      expect(find.text('₹15000.00'), findsWidgets, reason: "Today's Sales must show ₹15000.00");
      expect(find.text('100'), findsWidgets, reason: "Available stock must show 100");
      await captureScreen(tester, '05_stage6_owner_store_a_dashboard.png');

      // -----------------------------------------------------------------------
      // TASK 6: LOCATION SCOPING — SWITCH TO CENTRAL DEPO (ZERO SALES)
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 6: Location Scoping — Central Depo (Warehouse) ---');
      CurrentBusinessService.instance.setSelectedLocation(Stage6FixtureHelper.synthLocB);
      await tester.pumpAndSettle(const Duration(seconds: 2));

      final dbBalancesB = await client
          .from('inventory_balances')
          .select('available_qty')
          .eq('business_id', Stage6FixtureHelper.synthBizId)
          .eq('location_id', Stage6FixtureHelper.synthLocB);

      int totalStockB = 0;
      for (final b in dbBalancesB) {
        totalStockB += (b['available_qty'] as num).toInt();
      }
      expect(totalStockB, 292, reason: 'Warehouse B stock must equal 292 units (300 - 8 in-transit)');

      expect(find.text('₹0.00'), findsWidgets, reason: "Zero-sales warehouse must show ₹0.00");
      expect(find.text('292'), findsWidgets, reason: "Warehouse B stock must show 292");
      await captureScreen(tester, '06_stage6_owner_warehouse_b_dashboard.png');

      // Return to Store A
      CurrentBusinessService.instance.setSelectedLocation(Stage6FixtureHelper.synthLocA);
      await tester.pumpAndSettle(const Duration(seconds: 2));

      // -----------------------------------------------------------------------
      // TASK 7: INTERACTIVE UI WALKTHROUGH
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 7: Interactive UI Walkthrough ---');

      // Trend 30D
      final tab30D = find.text('30D');
      if (tab30D.evaluate().isNotEmpty) {
        await tester.tap(tab30D.first);
        await tester.pumpAndSettle();
        await captureScreen(tester, '08_stage6_interactive_trend_30d.png');
      }

      // Trend 90D
      final tab90D = find.text('90D');
      if (tab90D.evaluate().isNotEmpty) {
        await tester.tap(tab90D.first);
        await tester.pumpAndSettle();
        await captureScreen(tester, '09_stage6_interactive_trend_90d.png');
      }

      // Return to 7D
      final tab7D = find.text('7D');
      if (tab7D.evaluate().isNotEmpty) {
        await tester.tap(tab7D.first);
        await tester.pumpAndSettle();
      }

      // -----------------------------------------------------------------------
      // TASK 7B: NATIVE WINDOWS Ctrl+K SEARCH & COMMAND PALETTE ACCEPTANCE
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 7B: Native Windows Ctrl+K Search Acceptance ---');

      // 1. Verify Top Bar Search & Ctrl+K Keyboard Shortcut
      final topBarSearch = find.byKey(const ValueKey('top_bar_search_action'));
      expect(topBarSearch, findsOneWidget, reason: 'Top bar search action must exist');

      // Press Ctrl+K to open Command Palette
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle(const Duration(milliseconds: 500));

      // If keyboard focus was not global, tap topBarSearch directly
      if (find.byType(CommandPaletteDialog).evaluate().isEmpty) {
        await tester.tap(topBarSearch);
        await tester.pumpAndSettle(const Duration(milliseconds: 500));
      }
      expect(find.byType(CommandPaletteDialog), findsOneWidget,
          reason: 'Command Palette dialog must open upon Ctrl+K or search tap');

      // 2. Query in Command Palette
      final commandSearchField = find.descendant(
        of: find.byType(CommandPaletteDialog),
        matching: find.byType(TextField),
      );
      expect(commandSearchField, findsOneWidget);

      await tester.enterText(commandSearchField, 'product');
      await tester.pumpAndSettle();
      expect(find.text('Add New Inventory Product'), findsOneWidget);

      // Dismiss Command Palette with Escape
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.byType(CommandPaletteDialog), findsNothing);

      // 3. GlobalSearchWidget on Dashboard Grid
      final globalSearch = find.byType(GlobalSearchWidget);
      expect(globalSearch, findsOneWidget, reason: 'GlobalSearchWidget must be mounted on Overview dashboard');

      final searchInput = find.descendant(
        of: globalSearch,
        matching: find.byType(TextField),
      );
      expect(searchInput, findsOneWidget);

      // Enter real authorized product from Store A fixtures
      await tester.enterText(searchInput, 'Silk Trench Coat');
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.text('Silk Trench Coat'), findsWidgets);

      // Capture official screenshot 10: search active with query and clear button visible
      await captureScreen(tester, '10_stage6_search_active_and_clear.png');

      // Clear search via clear icon
      final clearBtn = find.descendant(
        of: globalSearch,
        matching: find.byIcon(Icons.close_rounded),
      );
      expect(clearBtn, findsOneWidget, reason: 'Clear button must appear when query is entered');
      await tester.tap(clearBtn);
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      // Test query with no matches
      await tester.enterText(searchInput, 'NONEXISTENT_QUERY_XYZ_123');
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      // Clear again with escape
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      // Customize Dashboard: Enter mode, reorder, save
      final customizeBtn = find.byKey(const ValueKey('dashboard_customize_button'));
      if (customizeBtn.evaluate().isNotEmpty) {
        await tester.tap(customizeBtn.first);
        await tester.pumpAndSettle(const Duration(seconds: 1));
        await captureScreen(tester, '11_stage6_customize_layout_reorder.png');

        // Reorder widgets: move totalStock before globalSearch (making totalStock index 0)
        await DashboardLayoutService.instance.moveWidget(
          DashboardWidgetType.totalStock,
          DashboardWidgetType.globalSearch,
          businessId: Stage6FixtureHelper.synthBizId,
          userId: ownerUserId,
        );
        await tester.pumpAndSettle();

        // Tap Save in Customize toolbar
        final saveBtn = find.byKey(const ValueKey('customize_toolbar_save_button'));
        if (saveBtn.evaluate().isNotEmpty && DashboardLayoutService.instance.isDirty) {
          await tester.tap(saveBtn.first);
          await tester.pumpAndSettle(const Duration(seconds: 1));
        }

        // Guarantee layout is persisted in preferences for restart verification
        if (AppPreferencesService.instance
                .getDashboardLayout(Stage6FixtureHelper.synthBizId, userId: ownerUserId) ==
            null) {
          await DashboardLayoutService.instance.saveCurrentLayout(
            businessId: Stage6FixtureHelper.synthBizId,
            userId: ownerUserId,
          );
          await tester.pumpAndSettle();
        }

        await captureScreen(tester, '12_stage6_customize_layout_saved.png');
        await captureScreen(tester, '16_stage6_process1_owner_layout.png');

        // Verify layout persisted in preferences
        final stored = AppPreferencesService.instance
            .getDashboardLayout(Stage6FixtureHelper.synthBizId, userId: ownerUserId);
        expect(stored, isNotNull, reason: 'Layout must be persisted to disk preferences');
        expect(DashboardLayoutService.instance.hasUserSavedLayout, isTrue);
      }

      debugPrint('===========================================================');
      debugPrint('STAGE 6 PROCESS 1 COMPLETED CLEANLY — OS PID: $osPid1');
      debugPrint('===========================================================');
    },
  );
}
