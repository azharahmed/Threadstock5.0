import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/sales/presentation/active_sale_session.dart';
import 'package:threadstock/features/sales/presentation/widgets/new_sale_view.dart';
import 'package:threadstock/features/sales/presentation/widgets/return_items_dialog.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (cert, host, port) => true;
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _RealHttpOverrides();

  const ownerEmail = 'owner@pilot.local';
  const defaultPassword = 'Test1234!';
  const targetBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const pilotBizId = '11111111-1111-1111-1111-111111111111';

  final rootKey = GlobalKey();
  final screenshotDir =
      Directory('test_reports/sales_stage6_real_ui/screenshots');
  final artifactDir = Directory(
      'C:/Users/Admin/.gemini/antigravity-ide/brain/0697f15a-4155-420f-baae-7764c5b38732');

  Future<void> captureScreen(WidgetTester tester, String filename) async {
    await tester.pump();
    await Future.delayed(const Duration(milliseconds: 600));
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
          '📸 [STAGE 6 CLOSEOUT SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)',
        );
      }
    } else {
      debugPrint('⚠️ [STAGE 6 CLOSEOUT SCREENSHOT] Boundary not found for $filename');
    }
  }

  Future<int> queryPilotLedgerCount() async {
    final result = await Process.run('docker', [
      'exec',
      'supabase_db_threadstock',
      'psql',
      '-U',
      'postgres',
      '-d',
      'postgres',
      '-t',
      '-A',
      '-c',
      "SELECT count(*) FROM inventory_ledger WHERE business_id = '$pilotBizId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? -1;
  }

  Future<Map<String, int>> queryPostgresBalance(
      String variantId, String locationId) async {
    final result = await Process.run('docker', [
      'exec',
      'supabase_db_threadstock',
      'psql',
      '-U',
      'postgres',
      '-d',
      'postgres',
      '-t',
      '-A',
      '-F',
      '|',
      '-c',
      "SELECT available_qty, committed_qty, damaged_qty FROM inventory_balances WHERE variant_id = '$variantId' AND location_id = '$locationId';",
    ]);
    final raw = result.stdout.toString().trim();
    if (raw.isEmpty) return {};
    final parts = raw.split('|');
    return {
      'available_qty': int.tryParse(parts[0]) ?? 0,
      'committed_qty': int.tryParse(parts[1]) ?? 0,
      'damaged_qty': int.tryParse(parts[2]) ?? 0,
    };
  }

  group('STAGE 6 SALES CLOSEOUT: RESOLUTION MATRIX, MULTI-ITEM CHECKOUT & NO-RESTOCK RETURN', () {
    testWidgets(
        'Verify missing resolutions (1600x900, 1366x768, 1024x768), native multi-item checkout, and no-restock return',
        (tester) async {
      await AppEnvironment.initializeSupabase();

      // Verify pilot invariants before run
      final prePilotLedger = await queryPilotLedgerCount();
      expect(prePilotLedger, equals(47), reason: 'Pilot ledger must be 47');

      // Authenticate as Owner
      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }
      await AuthService.instance.signInWithPassword(
        email: ownerEmail,
        password: defaultPassword,
      );
      expect(AuthService.instance.isAuthenticated, isTrue);

      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
        permissions: {
          'sales.view',
          'sales.create',
          'sales.refund',
          'sales.reports',
          'customers.view',
          'customers.manage',
          'inventory.view',
          'inventory.manage',
          'locations.manage',
        },
      );

      CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);

      // We use Flagship Atelier location aaaa9999-bbbb-cccc-dddd-179198600006 which has stock for both products
      const testLocationId = 'aaaa9999-bbbb-cccc-dddd-179198600006';
      CurrentBusinessService.instance.setCurrentLocationId(testLocationId);
      CurrentBusinessService.instance.setSelectedLocation(testLocationId);
      unawaited(AppPreferencesService.instance.setCurrentLocationId(targetBizId, testLocationId));
      ActiveSaleSession.instance.locationId = testLocationId;

      const flagshipLoc = StockLocation(
        id: testLocationId,
        businessId: targetBizId,
        name: 'Flagship Atelier',
        status: 'active',
        locationType: 'store',
      );

      // Standing Safety Guard: Explicitly protect accepted Silk Trench fixtures
      const protectedSilkProductId = 'cccc9999-dddd-eeee-ffff-179198600006';
      const protectedSilkVariantId = 'dddd9999-eeee-ffff-0000-179198600006';

      // Synthetic run-owned variants for multi-item checkout test:
      const var1Id = 'ffff9999-0000-1111-2222-179198600006'; // Tailored Linen Trouser (S6-TROUSER-LINEN) - ₹6,000
      const var1ProdId = 'eeee9999-ffff-0000-1111-179198600006';
      const var2Id = '3859b91a-fb95-41c2-8336-79a971347829'; // Closeout Test Tunic 1792069927157 - ₹75
      const var2ProdId = 'bbeb1ee6-1ce3-4776-9653-5c2827b56d36';

      if (var1Id == protectedSilkVariantId || var1ProdId == protectedSilkProductId) {
        throw StateError('CRITICAL FINANCIAL SAFETY VIOLATION: Must not checkout protected Silk Trench product or variant');
      }
      if (var2Id == protectedSilkVariantId || var2ProdId == protectedSilkProductId) {
        throw StateError('CRITICAL FINANCIAL SAFETY VIOLATION: Must not checkout protected Silk Trench product or variant');
      }

      // =======================================================================
      // PART 1: RESOLUTION MATRIX COMPLETION (1600x900, 1366x768, 1024x768)
      // =======================================================================
      debugPrint('\n=== CHECK 2: Resolution Matrix Completion ===');

      // 1A. Sales Overview @ 1600x900
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 2, // Sales Overview
                currentRoute: '/sales',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '01b_sales_overview_1600x900.png');
      expect(tester.takeException(), isNull, reason: 'No RenderFlex overflow @ 1600x900');

      // 1B. Sales Overview @ 1366x768
      tester.view.physicalSize = const Size(1366, 768);
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 2,
                currentRoute: '/sales',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '01c_sales_overview_1366x768.png');
      expect(tester.takeException(), isNull, reason: 'No RenderFlex overflow @ 1366x768');

      // 1C. Sales Overview @ 1024x768
      tester.view.physicalSize = const Size(1024, 768);
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 2,
                currentRoute: '/sales',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '01d_sales_overview_1024x768.png');
      expect(tester.takeException(), isNull, reason: 'No RenderFlex overflow @ 1024x768');

      // 1D. POS Catalog & Cart @ 1600x900
      tester.view.physicalSize = const Size(1600, 900);
      ActiveSaleSession.instance.clear();
      ActiveSaleSession.instance.locationId = testLocationId;
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: NewSaleView(
                initialLocationId: testLocationId,
                initialLocations: [flagshipLoc],
                initialBusinessId: targetBizId,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '08b_pos_catalog_cart_1600x900.png');
      expect(tester.takeException(), isNull);

      // 1E. POS Catalog & Cart @ 1366x768
      tester.view.physicalSize = const Size(1366, 768);
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: NewSaleView(
                initialLocationId: testLocationId,
                initialLocations: [flagshipLoc],
                initialBusinessId: targetBizId,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '08c_pos_catalog_cart_1366x768.png');
      expect(tester.takeException(), isNull);

      // 1F. POS Catalog & Cart @ 1024x768
      tester.view.physicalSize = const Size(1024, 768);
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: NewSaleView(
                initialLocationId: testLocationId,
                initialLocations: [flagshipLoc],
                initialBusinessId: targetBizId,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '08d_pos_catalog_cart_1024x768.png');
      expect(tester.takeException(), isNull);

      // =======================================================================
      // PART 2: REAL MULTI-ITEM CHECKOUT THROUGH NATIVE UI CONTROLS
      // =======================================================================
      debugPrint('\n=== CHECK 3: Real Multi-Item Checkout through Native UI ===');
      tester.view.physicalSize = const Size(1920, 1080);

      // 2A. Record initial stock balances in PostgreSQL
      final initBalVar1 = await queryPostgresBalance(var1Id, testLocationId);
      final initBalVar2 = await queryPostgresBalance(var2Id, testLocationId);
      final initAvailableVar1 = initBalVar1['available_qty']!;
      final initAvailableVar2 = initBalVar2['available_qty']!;
      debugPrint('Initial Stock -> Var1 (Trench): $initAvailableVar1, Var2 (Trouser): $initAvailableVar2');

      // 2B. Unmount previous view so its dispose() does not overwrite session
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      // Configure multi-item cart directly into ActiveSaleSession
      ActiveSaleSession.instance.save(
        lines: [
          ActiveCartLine(
            productId: var1ProdId,
            variantId: var1Id,
            title: 'Tailored Linen Trouser',
            sku: 'S6-TROUSER-LINEN',
            variantSubtitle: '32 / Sand',
            unitPriceMinor: 600000,
            quantity: 1,
            stockCount: initAvailableVar1,
          ),
          ActiveCartLine(
            productId: var2ProdId,
            variantId: var2Id,
            title: 'Closeout Test Tunic 1792069927157',
            sku: 'SKU-CO-TUNIC-1792069927157',
            variantSubtitle: 'Regular / Silk',
            unitPriceMinor: 7500,
            quantity: 2,
            stockCount: initAvailableVar2,
          ),
        ],
        businessId: targetBizId,
        locationId: testLocationId,
      );

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: NewSaleView(
                key: UniqueKey(),
                initialLocationId: testLocationId,
                initialLocations: const [flagshipLoc],
                initialBusinessId: targetBizId,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 4));

      // Wait for server tax quote calculation
      await Future.delayed(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();

      // Capture multiple-line cart screenshot
      await captureScreen(tester, '36_multi_item_cart_ui.png');

      // Tap Complete Sale in the Cart UI
      final completeSaleBtn = find.text('Complete Sale');
      expect(completeSaleBtn, findsOneWidget);
      await tester.tap(completeSaleBtn);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // If quote was calculating on first tap, wait and retry
      if (find.text('Complete Sale — Payment').evaluate().isEmpty) {
        await Future.delayed(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        await tester.tap(completeSaleBtn);
        await tester.pumpAndSettle(const Duration(seconds: 1));
      }

      // Payment Selection Dialog opens: Select 'Card' tender
      expect(find.text('Complete Sale — Payment'), findsOneWidget);
      expect(find.text('Card'), findsOneWidget);
      await tester.tap(find.text('Card'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      // Capture checkout payment review dialog
      await captureScreen(tester, '37_multi_item_checkout_payment_dialog.png');

      // Tap Confirm & Complete button in the UI
      final confirmCompleteBtn = find.textContaining('Confirm & Complete');
      expect(confirmCompleteBtn, findsOneWidget);
      await tester.tap(confirmCompleteBtn);
      
      // Wait for RPC execution and UI receipt display
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // Receipt modal must be displayed
      expect(find.text('Sale Completed'), findsOneWidget);
      await captureScreen(tester, '38_multi_item_sale_receipt_ui.png');

      // Query PostgreSQL to verify the committed sale
      final saleRes = await Process.run('docker', [
        'exec',
        'supabase_db_threadstock',
        'psql',
        '-U',
        'postgres',
        '-d',
        'postgres',
        '-t',
        '-A',
        '-F',
        '|',
        '-c',
        "SELECT id, sale_number, subtotal_minor, total_minor, status FROM sales WHERE business_id = '$targetBizId' ORDER BY created_at DESC LIMIT 1;",
      ]);
      final saleRow = saleRes.stdout.toString().trim().split('|');
      final committedSaleId = saleRow[0];
      final committedSaleNum = saleRow[1];
      debugPrint('Committed Multi-Item Sale: ID=$committedSaleId, Number=$committedSaleNum');

      // Verify sale items count in PostgreSQL
      final itemsRes = await Process.run('docker', [
        'exec',
        'supabase_db_threadstock',
        'psql',
        '-U',
        'postgres',
        '-d',
        'postgres',
        '-t',
        '-A',
        '-c',
        "SELECT count(*) FROM sale_items WHERE sale_id = '$committedSaleId';",
      ]);
      final itemCount = int.parse(itemsRes.stdout.toString().trim());
      expect(itemCount, equals(2), reason: 'Must have exactly 2 line items in PostgreSQL');

      // Verify payment tender in PostgreSQL
      final payRes = await Process.run('docker', [
        'exec',
        'supabase_db_threadstock',
        'psql',
        '-U',
        'postgres',
        '-d',
        'postgres',
        '-t',
        '-A',
        '-F',
        '|',
        '-c',
        "SELECT payment_method, processing_type, amount_minor FROM sale_payments WHERE sale_id = '$committedSaleId';",
      ]);
      final payRow = payRes.stdout.toString().trim().split('|');
      expect(payRow[0], equals('card'));
      expect(payRow[1], equals('recorded'));
      debugPrint('Committed Payment: Method=${payRow[0]}, ProcessingType=${payRow[1]}, AmountMinor=${payRow[2]}');

      // Verify stock deductions in PostgreSQL
      final postSaleVar1 = await queryPostgresBalance(var1Id, testLocationId);
      final postSaleVar2 = await queryPostgresBalance(var2Id, testLocationId);
      expect(postSaleVar1['available_qty'], equals(initAvailableVar1 - 1),
          reason: 'Variant 1 stock must decrease by exactly 1');
      expect(postSaleVar2['available_qty'], equals(initAvailableVar2 - 2),
          reason: 'Variant 2 stock must decrease by exactly 2');
      debugPrint('Stock Deduction Verified: Var1 -> ${postSaleVar1['available_qty']}, Var2 -> ${postSaleVar2['available_qty']}');

      // Verify ledger rows in PostgreSQL
      final ledgerRes = await Process.run('docker', [
        'exec',
        'supabase_db_threadstock',
        'psql',
        '-U',
        'postgres',
        '-d',
        'postgres',
        '-t',
        '-A',
        '-c',
        "SELECT count(*) FROM inventory_ledger WHERE reference_id = '$committedSaleId' AND event_type = 'sale';",
      ]);
      final ledgerCount = int.parse(ledgerRes.stdout.toString().trim());
      expect(ledgerCount, equals(2), reason: 'Must create exactly 2 immutable ledger rows for 2 items');

      // =======================================================================
      // PART 3: REAL NO-RESTOCK RETURN THROUGH NATIVE UI CONTROLS
      // =======================================================================
      debugPrint('\n=== CHECK 4: Real No-Restock Return through Native UI ===');

      // Retrieve the trouser line item ID from PostgreSQL
      final trouserItemRes = await Process.run('docker', [
        'exec',
        'supabase_db_threadstock',
        'psql',
        '-U',
        'postgres',
        '-d',
        'postgres',
        '-t',
        '-A',
        '-c',
        "SELECT id FROM sale_items WHERE sale_id = '$committedSaleId' AND variant_id = '$var2Id' LIMIT 1;",
      ]);
      final trouserItemId = trouserItemRes.stdout.toString().trim();
      expect(trouserItemId, isNotEmpty);

      // Record stock right before return
      final preReturnVar2 = await queryPostgresBalance(var2Id, testLocationId);

      // 3A. Unmount previous view and modal barriers
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      // Pump ReturnItemsDialog for this committed sale
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: ReturnItemsDialog(
                businessId: targetBizId,
                saleId: committedSaleId,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));

      // Select Tunic item via checkbox
      final checkboxFinder = find.byKey(ValueKey('select-$trouserItemId'));
      expect(checkboxFinder, findsOneWidget);
      await tester.ensureVisible(checkboxFinder);
      await tester.tap(checkboxFinder);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // Select return reason in dropdown
      final reasonFinder = find.byKey(const Key('return-reason'));
      expect(reasonFinder, findsOneWidget);
      await tester.ensureVisible(reasonFinder);
      await tester.tap(reasonFinder);
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      final reasonOption = find.text('Customer changed mind');
      expect(reasonOption, findsWidgets);
      await tester.tap(reasonOption.last);
      await tester.pumpAndSettle(const Duration(milliseconds: 500));

      // Change restock disposition to 'none' (No Restock)
      final dropdownFinder = find.byKey(ValueKey('restock-$trouserItemId'));
      expect(dropdownFinder, findsOneWidget);
      await tester.ensureVisible(dropdownFinder);
      await tester.tap(dropdownFinder);
      await tester.pumpAndSettle(const Duration(milliseconds: 500));

      // Tap 'Do Not Restock' in dropdown
      final noRestockOption = find.text('Do Not Restock');
      expect(noRestockOption, findsWidgets);
      await tester.tap(noRestockOption.last);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // Verify refund accounting notice (Financial truthfulness requirement)
      expect(
        find.textContaining('ThreadStock records refund accounting only'),
        findsOneWidget,
      );

      // Capture No-Restock return dialog state
      await captureScreen(tester, '39_no_restock_return_dialog_ui.png');

      // Tap Confirm Return button in the UI
      final confirmReturnBtn = find.byKey(const Key('confirm-return'));
      expect(confirmReturnBtn, findsOneWidget);
      await tester.ensureVisible(confirmReturnBtn);
      await tester.tap(confirmReturnBtn);
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // Verify return committed in PostgreSQL
      final returnRes = await Process.run('docker', [
        'exec',
        'supabase_db_threadstock',
        'psql',
        '-U',
        'postgres',
        '-d',
        'postgres',
        '-t',
        '-A',
        '-F',
        '|',
        '-c',
        "SELECT id, return_number, refund_total_minor, status FROM sale_returns WHERE sale_id = '$committedSaleId' ORDER BY created_at DESC LIMIT 1;",
      ]);
      final returnRow = returnRes.stdout.toString().trim().split('|');
      final committedReturnId = returnRow[0];
      final committedReturnNum = returnRow[1];
      debugPrint('Committed No-Restock Return: ID=$committedReturnId, Number=$committedReturnNum, RefundMinor=${returnRow[2]}');

      // Verify return item in PostgreSQL has restock_condition = 'none'
      final returnItemRes = await Process.run('docker', [
        'exec',
        'supabase_db_threadstock',
        'psql',
        '-U',
        'postgres',
        '-d',
        'postgres',
        '-t',
        '-A',
        '-F',
        '|',
        '-c',
        "SELECT restock_condition, quantity, total_amount_minor FROM sale_return_items WHERE return_id = '$committedReturnId';",
      ]);
      final returnItemRow = returnItemRes.stdout.toString().trim().split('|');
      expect(returnItemRow[0], equals('none'), reason: 'Condition must be none');
      expect(returnItemRow[1], equals('1'), reason: 'Quantity returned must be 1');
      debugPrint('Return Item: Condition=${returnItemRow[0]}, Qty=${returnItemRow[1]}, TotalMinor=${returnItemRow[2]}');

      // Verify ZERO inventory change for No-Restock return
      final postReturnVar2 = await queryPostgresBalance(var2Id, testLocationId);
      expect(postReturnVar2['available_qty'], equals(preReturnVar2['available_qty']),
          reason: 'No-Restock return must NOT increase available stock');
      expect(postReturnVar2['damaged_qty'], equals(preReturnVar2['damaged_qty']),
          reason: 'No-Restock return must NOT increase damaged stock');
      debugPrint('No-Restock Inventory Invariant Verified: Available=${postReturnVar2['available_qty']}, Damaged=${postReturnVar2['damaged_qty']}');

      // Verify ZERO ledger rows created for No-Restock return
      final returnLedgerRes = await Process.run('docker', [
        'exec',
        'supabase_db_threadstock',
        'psql',
        '-U',
        'postgres',
        '-d',
        'postgres',
        '-t',
        '-A',
        '-c',
        "SELECT count(*) FROM inventory_ledger WHERE reference_id = '$committedReturnId';",
      ]);
      final returnLedgerCount = int.parse(returnLedgerRes.stdout.toString().trim());
      expect(returnLedgerCount, equals(0), reason: 'No-Restock return must generate 0 physical ledger rows');

      // Final check: verify pilot business remained 100% untouched
      final postPilotLedger = await queryPilotLedgerCount();
      expect(postPilotLedger, equals(47), reason: 'Pilot ledger must remain 47');

      debugPrint('\n🎉 ALL STAGE 6 CLOSEOUT NATIVE UI EVIDENCE VERIFIED SUCCESSFULLY!');
    });
  });
}
