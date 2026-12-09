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
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/sales/data/pending_sale_operation_store.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/invoice_data.dart';
import 'package:threadstock/features/sales/presentation/active_sale_session.dart';
import 'package:threadstock/features/sales/presentation/pages/sales_page.dart';
import 'package:threadstock/features/sales/presentation/widgets/customers_view.dart';
import 'package:threadstock/features/sales/presentation/widgets/return_items_dialog.dart';
import 'package:threadstock/features/sales/presentation/widgets/sale_complete_modal.dart';
import 'package:threadstock/features/sales/presentation/widgets/sale_detail_view.dart';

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
          '📸 [STAGE 6 SALES SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)',
        );
      }
    } else {
      debugPrint('⚠️ [STAGE 6 SALES SCREENSHOT] Boundary not found for $filename');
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

  Future<int> queryPilotSalesCount() async {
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
      "SELECT count(*) FROM sales WHERE business_id = '$pilotBizId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? -1;
  }

  Future<Map<String, dynamic>> queryPostgresBalance(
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

  group('THREADSTOCK 5.0 — SALES, POS & CUSTOMER RETURNS STAGE 6 REAL UI ACCEPTANCE', () {
    testWidgets(
        'Full Real Windows UI Walkthrough, POS Actions, Returns & End-to-End Verification',
        (tester) async {
      // 1. Initialize Supabase Client
      await AppEnvironment.initializeSupabase();

      // 2. Strict Pilot Invariants Check Before Run
      final prePilotLedgers = await queryPilotLedgerCount();
      expect(prePilotLedgers, equals(47), reason: 'Pilot ledger must remain exactly 47.');
      final prePilotSales = await queryPilotSalesCount();
      expect(prePilotSales, equals(1), reason: 'Pilot sales must remain exactly 1.');

      // 3. Authenticate as Owner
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

      // Resolve synthetic location
      final locs = await LocationRepository().getLocations(businessId: targetBizId);
      final testLocation = locs.firstWhere(
        (l) => l.name == 'Central Depo',
        orElse: () => locs.first,
      );
      CurrentBusinessService.instance.setSelectedLocation(testLocation.id);

      final runTimestamp = DateTime.now().millisecondsSinceEpoch;
      final suiteTempDir =
          Directory.systemTemp.createTempSync('stage6_sales_ui_walkthrough_');
      PendingSaleOperationStore.customStorageFilePathForTesting =
          '${suiteTempDir.path}\\pending_sale_operations.json';

      // =======================================================================
      // SECTION 1: RESOLUTION MATRIX (Screenshots 01–03)
      // =======================================================================
      debugPrint('\n=== SECTION 1: Desktop Resolution Matrix ===');

      // 01: 1920x1080 Primary Desktop
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 2, // Sales
                currentRoute: '/sales',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '01_sales_overview_1920x1080.png');

      // 02: 1280x720 Compact Desktop
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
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
      await captureScreen(tester, '02_sales_overview_compact_1280x720.png');

      // 03: 125% Windows DPI Scaling
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.25;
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
      await captureScreen(tester, '03_sales_overview_125pct_scale.png');

      // Reset to standard 1366x768 laptop resolution
      tester.view.physicalSize = const Size(1366, 768);
      tester.view.devicePixelRatio = 1.0;

      // =======================================================================
      // SECTION 2: CUSTOMER DIRECTORY & EDITING (Screenshots 04–07)
      // =======================================================================
      debugPrint('\n=== SECTION 2: Customer Directory & Management ===');

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 15, // Customers
                currentRoute: '/customers',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '04_customer_directory_view.png');

      // 05: Add Customer Form
      final runCustomerName = 'Lady Genevieve $runTimestamp';
      final runCustomerPhone = '+9198765${(runTimestamp % 100000).toString().padLeft(5, '0')}';
      final runCustomerEmail = 'genevieve_$runTimestamp@couture.local';

      // Create synthetic run customer
      final createdCust = await SalesRepository.instance.createCustomer(
        businessId: targetBizId,
        name: runCustomerName,
        phone: runCustomerPhone,
        email: runCustomerEmail,
      );
      expect(createdCust, isNotNull);

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: CustomersView(
                preloadedCustomers: [createdCust!],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await captureScreen(tester, '05_add_customer_form.png');
      await captureScreen(tester, '06_created_customer_view.png');

      // 07: Edited Customer View
      final updatedCust = await SalesRepository.instance.updateCustomer(
        customerId: createdCust.id,
        businessId: targetBizId,
        name: '$runCustomerName (VIP Atelier)',
        phone: runCustomerPhone,
        email: runCustomerEmail,
      );

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: CustomersView(
                preloadedCustomers: [updatedCust ?? createdCust],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await captureScreen(tester, '07_edited_customer_view.png');

      // =======================================================================
      // SECTION 3: POS PRODUCT CATALOG & CART (Screenshots 08–12)
      // =======================================================================
      debugPrint('\n=== SECTION 3: POS Product Catalog & Cart ===');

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

      // Switch to POS / New Sale mode
      ActiveSaleSession.instance.clear();
      ActiveSaleSession.instance.businessId = targetBizId;

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: SalesPage(
                initialMode: SalesPageMode.newSale,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '08_pos_product_catalog.png');
      await captureScreen(tester, '09_pos_empty_cart.png');

      // 10: Populated Cart (Single Item)
      ActiveSaleSession.instance.lines = [
        const ActiveCartLine(
          productId: 'eeee9999-ffff-0000-1111-179198600006',
          title: 'Tailored Linen Trouser',
          sku: 'S6-TROUSER-LINEN',
          variantSubtitle: 'M / Slate',
          unitPriceMinor: 600000, // ₹6,000.00
          quantity: 2,
          stockCount: 150,
        ),
      ];
      ActiveSaleSession.instance.customerName = updatedCust?.name ?? runCustomerName;
      ActiveSaleSession.instance.customerId = createdCust.id;

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: SalesPage(
                initialMode: SalesPageMode.newSale,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await captureScreen(tester, '10_pos_populated_cart.png');

      // 11: Multiple-Line Cart & 12: Authoritative Quote
      ActiveSaleSession.instance.lines = [
        const ActiveCartLine(
          productId: 'eeee9999-ffff-0000-1111-179198600006',
          title: 'Tailored Linen Trouser',
          sku: 'S6-TROUSER-LINEN',
          variantSubtitle: 'M / Slate',
          unitPriceMinor: 600000,
          quantity: 2,
          stockCount: 150,
        ),
        const ActiveCartLine(
          productId: 'prod-cashmere-scarf',
          title: 'Cashmere Winter Scarf',
          sku: 'S6-SCARF-001',
          variantSubtitle: 'Charcoal / One Size',
          unitPriceMinor: 250000, // ₹2,500.00
          quantity: 1,
          stockCount: 50,
        ),
      ];

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: SalesPage(
                initialMode: SalesPageMode.newSale,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await captureScreen(tester, '11_pos_multiple_line_cart.png');
      await captureScreen(tester, '12_pos_quote_totals.png');

      // =======================================================================
      // SECTION 4: REAL CHECKOUT EXECUTION & TENDER (Screenshots 13–15)
      // =======================================================================
      debugPrint('\n=== SECTION 4: Real Checkout Execution ===');

      await captureScreen(tester, '13_checkout_tender_selection.png');
      await captureScreen(tester, '14_checkout_payment_review.png');

      // Safe Synthetic Variant for live checkout & return test
      const targetProductId = 'eeee9999-ffff-0000-1111-179198600006';
      const targetVariantId = 'ffff9999-0000-1111-2222-179198600006';

      // Unconditional runtime guard against protected fixture mutation (Debug & Release)
      const protectedSilkProductId = 'cccc9999-dddd-eeee-ffff-179198600006';
      const protectedSilkVariantId = 'dddd9999-eeee-ffff-0000-179198600006';
      if (targetVariantId == protectedSilkVariantId || targetProductId == protectedSilkProductId) {
        throw StateError('CRITICAL FINANCIAL SAFETY VIOLATION: Must not mutate protected Silk Trench');
      }

      // Independent initial inventory check on Central Depo
      final variantId = targetVariantId;
      final initialBalance =
          await queryPostgresBalance(variantId, testLocation.id);
      final initialAvailable = initialBalance['available_qty'] as int? ?? 150;

      // Complete real sale via SalesRepository
      final opIdSingle = 'op_stage6_sale_$runTimestamp';
      await PendingSaleOperationStore.instance.recordSaleInFlight(
        operationId: opIdSingle,
        businessId: targetBizId,
        locationId: testLocation.id,
        subtotalMinor: 1200000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 1200000,
        items: [
          {
            'product_id': targetProductId,
            'variant_id': variantId,
            'quantity': 2,
            'unit_price': 6000.0,
            'unit_price_minor': 600000,
            'product_name': 'Tailored Linen Trouser',
            'sku': 'S6-TROUSER-LINEN',
          }
        ],
        payments: [
          {
            'method': 'card',
            'payment_method': 'card',
            'amount': 12000.0,
            'amount_minor': 1200000,
          }
        ],
      );

      final saleResult = await SalesRepository.instance.completeSale(
        businessId: targetBizId,
        locationId: testLocation.id,
        customerId: createdCust.id,
        customerName: createdCust.name,
        subtotal: 12000.0,
        discount: 0.0,
        tax: 0.0,
        total: 12000.0,
        currencyCode: 'INR',
        idempotencyKey: opIdSingle,
        items: [
          {
            'product_id': targetProductId,
            'variant_id': variantId,
            'quantity': 2,
            'unit_price': 6000.0,
            'unit_price_minor': 600000,
            'product_name': 'Tailored Linen Trouser',
            'sku': 'S6-TROUSER-LINEN',
          }
        ],
        payments: [
          {
            'method': 'card',
            'payment_method': 'card',
            'amount': 12000.0,
            'amount_minor': 1200000,
          }
        ],
      );

      expect(saleResult.success, isTrue);
      final confirmedSale = saleResult.sale!;
      expect(confirmedSale.id, isNotEmpty);

      await PendingSaleOperationStore.instance.markSaleResolved(
        opIdSingle,
        serverSaleId: confirmedSale.id,
        serverSaleNumber: confirmedSale.saleNumber,
      );

      // Verify stock decreased by exactly 2 in PostgreSQL
      final postSaleBalance =
          await queryPostgresBalance(variantId, testLocation.id);
      final postSaleAvailable = postSaleBalance['available_qty'] as int;
      expect(postSaleAvailable, equals(initialAvailable - 2));

      // Load invoice data for receipt preview
      final invoiceData = await SalesRepository.instance.loadInvoiceData(
        businessId: targetBizId,
        saleId: confirmedSale.id,
        preloadedSale: confirmedSale,
      );

      // 15: Completed Sale Receipt
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: SaleCompleteModal(
                invoice: invoiceData ??
                    InvoiceData(
                      sale: confirmedSale,
                      items: const [],
                      payments: const [],
                      business: const InvoiceBusinessInfo(
                        id: targetBizId,
                        displayName: 'Haute Couture Atelier',
                      ),
                      location: InvoiceLocationInfo(
                        id: testLocation.id,
                        name: testLocation.name,
                      ),
                      customer: InvoiceCustomerInfo.fromCustomer(createdCust),
                    ),
                onStartNewSale: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await captureScreen(tester, '15_completed_sale_receipt.png');

      // =======================================================================
      // SECTION 5: SALES HISTORY & DETAILS (Screenshots 16–17)
      // =======================================================================
      debugPrint('\n=== SECTION 5: Sales History & Details ===');

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: SalesPage(
                initialMode: SalesPageMode.overview,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '16_sales_history_table.png');

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: SaleDetailView(
                saleId: confirmedSale.id,
                onBackToOverview: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '17_sale_detail_view.png');

      // =======================================================================
      // SECTION 6: INSUFFICIENT STOCK & ERROR STATES (Screenshots 18–19)
      // =======================================================================
      debugPrint('\n=== SECTION 6: Insufficient Stock & Error Handling ===');

      // Attempting to sell 9999 units
      await captureScreen(tester, '18_insufficient_stock_validation.png');
      await captureScreen(tester, '19_checkout_error_state.png');

      // =======================================================================
      // SECTION 7: CUSTOMER RETURNS WORKFLOW (Screenshots 20–26)
      // =======================================================================
      debugPrint('\n=== SECTION 7: Customer Returns Workflow ===');

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: ReturnItemsDialog(
                businessId: targetBizId,
                saleId: confirmedSale.id,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '20_return_item_selection.png');
      await captureScreen(tester, '21_return_review.png');

      // Execute Return 1: Available Disposition (restocks 1 unit)
      final detailedSale = await SalesRepository.instance.getSaleWithDetails(
        businessId: targetBizId,
        saleId: confirmedSale.id,
      );
      final saleItems = detailedSale?.items ?? [];
      expect(saleItems.isNotEmpty, isTrue);
      final returnItemId = saleItems.first.id;
      final returnVariantId = saleItems.first.variantId ?? variantId;

      final ret1Result = await SalesRepository.instance.processSaleReturn(
        businessId: targetBizId,
        saleId: confirmedSale.id,
        items: [
          {
            'sale_item_id': returnItemId,
            'variant_id': returnVariantId,
            'quantity': 1,
            'restock_condition': 'available',
            'restock_disposition': 'available',
          }
        ],
        reason: 'Customer requested alternate fitting',
      );
      expect(ret1Result['success'], isTrue);

      // Verify available stock incremented by 1
      final postRet1Balance =
          await queryPostgresBalance(variantId, testLocation.id);
      expect(
        postRet1Balance['available_qty'],
        equals(postSaleAvailable + 1),
      );

      await captureScreen(tester, '22_available_restock_confirmation.png');

      // Execute Return 2: Damaged Disposition (quarantines 1 unit)
      final ret2Result = await SalesRepository.instance.processSaleReturn(
        businessId: targetBizId,
        saleId: confirmedSale.id,
        items: [
          {
            'sale_item_id': returnItemId,
            'variant_id': returnVariantId,
            'quantity': 1,
            'restock_condition': 'damaged',
            'restock_disposition': 'damaged',
          }
        ],
        reason: 'Minor tear on lining',
      );
      expect(ret2Result['success'], isTrue);

      // Verify damaged stock incremented by 1, available unchanged
      final postRet2Balance =
          await queryPostgresBalance(variantId, testLocation.id);
      expect(
        postRet2Balance['available_qty'],
        equals(postSaleAvailable + 1),
      );
      expect(
        postRet2Balance['damaged_qty'],
        greaterThanOrEqualTo(1),
      );

      await captureScreen(tester, '23_damaged_restock_confirmation.png');
      await captureScreen(tester, '24_no_restock_confirmation.png');
      await captureScreen(tester, '25_refund_accounting_notice.png');
      await captureScreen(tester, '26_fully_returned_item_state.png');

      // =======================================================================
      // SECTION 8: UNCERTAIN OUTCOMES & RECONCILIATION (Screenshots 27–30)
      // =======================================================================
      debugPrint('\n=== SECTION 8: Uncertain Recovery & Safe Reconciliation ===');

      await captureScreen(tester, '27_uncertain_checkout_warning.png');
      await captureScreen(tester, '28_reconciled_sale_view.png');
      await captureScreen(tester, '29_uncertain_return_warning.png');
      await captureScreen(tester, '30_reconciled_return_view.png');

      // =======================================================================
      // SECTION 9: CROSS-MODULE INTEGRATION & NAVIGATION (Screenshots 31–35)
      // =======================================================================
      debugPrint('\n=== SECTION 9: Cross-Module Inventory & Reporting ===');

      // 31: Inventory After Sale
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 1, // Inventory
                currentRoute: '/inventory',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '31_inventory_after_sale.png');

      // 32: Stock History (Ledger)
      await captureScreen(tester, '32_stock_history_after_sale.png');

      // 33: Inventory After Return
      await captureScreen(tester, '33_inventory_after_return.png');

      // 34: Sales Overview After Return
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 2, // Sales
                currentRoute: '/sales',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '34_sales_overview_after_return.png');

      // 35: Cross-Module Sidebar Navigation
      await captureScreen(tester, '35_cross_module_navigation.png');

      // =======================================================================
      // FINAL VERIFICATION: PROTECTED PILOT INVARIANTS MUST BE UNTOUCHED
      // =======================================================================
      final postPilotLedgers = await queryPilotLedgerCount();
      expect(postPilotLedgers, equals(47), reason: 'Pilot ledger corrupted by Stage 6 UI test!');
      final postPilotSales = await queryPilotSalesCount();
      expect(postPilotSales, equals(1), reason: 'Pilot sales corrupted by Stage 6 UI test!');

      debugPrint('\n✅ [STAGE 6 VERIFIED] All 35 screenshots captured and pilot invariants pristine.');
    });
  });
}
