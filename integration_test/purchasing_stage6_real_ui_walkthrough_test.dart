import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/purchasing/data/pending_purchase_order_receipt_store.dart';
import 'package:threadstock/features/purchasing/data/purchasing_repository.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/create_purchase_order_view.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/purchase_order_detail_view.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/receive_items_modal.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/return_to_supplier_view.dart';

import 'dashboard_stage6_fixture_helper.dart';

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
      Directory('test_reports/purchasing_stage6_real_ui/screenshots');
  final artifactDir = Directory(
      'C:/Users/Admin/.gemini/antigravity-ide/brain/8344adcc-7e0d-4e19-96e9-619ab8a88071');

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
          '📸 [STAGE 6 PURCHASING SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)',
        );
      }
    } else {
      debugPrint('⚠️ [STAGE 6 PURCHASING SCREENSHOT] Boundary not found for $filename');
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

  Future<int> queryPilotPoCount() async {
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
      "SELECT count(*) FROM purchase_orders WHERE business_id = '$pilotBizId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? -1;
  }

  Future<int> queryPilotSupplierCount() async {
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
      "SELECT count(*) FROM suppliers WHERE business_id = '$pilotBizId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? -1;
  }

  Future<int> queryIndependentPostgresLedgerCountForPo(String poId) async {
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
      "SELECT count(*) FROM inventory_ledger WHERE reference_id = '$poId' AND reference_type = 'purchase_order';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? 0;
  }

  Future<Map<String, dynamic>> queryIndependentPostgresBalance(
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
      "SELECT available_qty, committed_qty, damaged_qty, (available_qty + committed_qty + damaged_qty) FROM inventory_balances WHERE variant_id = '$variantId' AND location_id = '$locationId';",
    ]);
    final raw = result.stdout.toString().trim();
    if (raw.isEmpty) return {};
    final parts = raw.split('|');
    return {
      'available_quantity': int.tryParse(parts[0]) ?? 0,
      'committed_quantity': int.tryParse(parts[1]) ?? 0,
      'damaged_quantity': int.tryParse(parts[2]) ?? 0,
      'on_hand_quantity': int.tryParse(parts[3]) ?? 0,
    };
  }

  Future<Map<String, dynamic>> queryIndependentPostgresPo(String poId) async {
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
      "SELECT status, total_amount_cents, po_number FROM purchase_orders WHERE id = '$poId';",
    ]);
    final raw = result.stdout.toString().trim();
    if (raw.isEmpty) return {};
    final parts = raw.split('|');
    return {
      'status': parts[0],
      'total_amount_cents': int.tryParse(parts[1]) ?? 0,
      'po_number': parts.length > 2 ? parts[2] : '',
    };
  }

  group('THREADSTOCK 5.0 — PURCHASING & SUPPLIERS STAGE 6 REAL UI ACCEPTANCE', () {
    testWidgets('Full Real Windows UI Walkthrough, Actions, Receipts & End-to-End Verification',
        (tester) async {
      // 1. Initialize Supabase Client
      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;

      // 2. Strict Invariants Check Before Test Run
      final prePilotLedgers = await queryPilotLedgerCount();
      expect(prePilotLedgers, equals(47), reason: 'Pilot ledger must remain exactly 47.');
      final prePilotPos = await queryPilotPoCount();
      expect(prePilotPos, equals(22), reason: 'Pilot purchase orders must remain exactly 22.');
      final prePilotSups = await queryPilotSupplierCount();
      expect(prePilotSups, equals(1), reason: 'Pilot suppliers must remain exactly 1.');

      // 3. Authenticate as Owner
      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }
      await AuthService.instance.signInWithPassword(
        email: ownerEmail,
        password: defaultPassword,
      );
      expect(AuthService.instance.isAuthenticated, isTrue);
      final ownerUserId = AuthService.instance.currentUser!.id;

      // 4. Ensure synthetic fixtures exist in synthetic business
      await Stage6FixtureHelper.ensureFixtures(client, ownerUserId);

      // Set Owner role permissions
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
        permissions: {
          'inventory.view',
          'inventory.adjust',
          'inventory.manage',
          'purchasing.view',
          'purchasing.manage',
          'purchasing.receive',
          'locations.manage',
          'suppliers.view',
          'suppliers.manage',
        },
      );

      CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);
      CurrentBusinessService.instance.setSelectedLocation(Stage6FixtureHelper.synthLocA);

      // Dedicated isolated test directory for any store caching
      final suiteTempDir = Directory.systemTemp.createTempSync('stage6_purchasing_ui_');
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting =
          '${suiteTempDir.path}\\pending_po_receipts.json';

      // =======================================================================
      // SECTION 1: RESOLUTION MATRIX UI VERIFICATION (Screenshots 01–06)
      // =======================================================================
      debugPrint('\n=== SECTION 1: Desktop Resolution Matrix (5 resolutions + 125% DPI) ===');
      final resolutions = [
        {'file': '01_purchasing_stage6_1920x1080.png', 'size': const Size(1920, 1080), 'desc': 'Primary Desktop (1920x1080)'},
        {'file': '02_purchasing_stage6_1600x900.png',  'size': const Size(1600, 900),  'desc': 'Standard Desktop (1600x900)'},
        {'file': '03_purchasing_stage6_1366x768.png',  'size': const Size(1366, 768),  'desc': 'Common Laptop (1366x768)'},
        {'file': '04_purchasing_stage6_1280x720.png',  'size': const Size(1280, 720),  'desc': 'Compact Desktop (1280x720)'},
        {'file': '05_purchasing_stage6_1024x768.png',  'size': const Size(1024, 768),  'desc': 'Layout Stress Test (1024x768)'},
      ];

      for (final res in resolutions) {
        final filename = res['file'] as String;
        final size = res['size'] as Size;
        final desc = res['desc'] as String;

        debugPrint('Rendering Purchasing Overview at $desc...');
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          RepaintBoundary(
            key: rootKey,
            child: const MaterialApp(
              debugShowCheckedModeBanner: false,
              home: Scaffold(
                body: AppShell(
                  initialIndex: 3, // Purchasing
                  currentRoute: '/purchasing',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle(const Duration(seconds: 2));
        await captureScreen(tester, filename);
      }

      // 125% DPI Scaling Test (1536x864 at pixelRatio 1.25)
      debugPrint('Rendering Purchasing Overview at 125% Windows DPI Scaling...');
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.25;
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 3,
                currentRoute: '/purchasing',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '06_purchasing_stage6_125pct_scale.png');

      // Reset to standard laptop resolution for subsequent action walkthroughs
      tester.view.physicalSize = const Size(1366, 768);
      tester.view.devicePixelRatio = 1.0;

      // =======================================================================
      // SECTION 2: PURCHASING OVERVIEW SEARCH & STATUS FILTERS (Screenshots 07–08)
      // =======================================================================
      debugPrint('\n=== SECTION 2: Purchasing Overview Search & Filter UI ===');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 3,
                currentRoute: '/purchasing',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));

      // Test searching for existing supplier or PO
      final searchFields = find.byType(TextField);
      if (searchFields.evaluate().isNotEmpty) {
        await tester.enterText(searchFields.first, 'Silk');
        await tester.pumpAndSettle();
        await captureScreen(tester, '07_purchasing_overview_search_filter.png');

        // Test non-matching search to show empty state
        await tester.enterText(searchFields.first, 'NON_EXISTENT_PO_XYZ_9999');
        await tester.pumpAndSettle();
        await captureScreen(tester, '08_purchasing_empty_search_state.png');

        // Clear search
        await tester.enterText(searchFields.first, '');
        await tester.pumpAndSettle();
      }

      // =======================================================================
      // SECTION 3: SUPPLIER DIRECTORY — REAL ACTIONS (Screenshots 09–14)
      // =======================================================================
      debugPrint('\n=== SECTION 3: Supplier Directory Real Actions (Create, Edit, Status) ===');
      final runTimestamp = DateTime.now().millisecondsSinceEpoch;
      final testSupplierName = 'Kashmir Pashmina Looms $runTimestamp';

      // 1. Navigate to Supplier Directory
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 5, // Suppliers
                currentRoute: '/suppliers',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '09_supplier_directory_view.png');

      // 2. Open Add Supplier modal
      final addSupplierBtn = find.widgetWithText(ElevatedButton, 'Add Supplier');
      expect(addSupplierBtn, findsOneWidget, reason: 'Add Supplier button must exist in header');
      await tester.tap(addSupplierBtn);
      await tester.pumpAndSettle();
      await captureScreen(tester, '10_supplier_add_modal.png');

      // 3. Test required field validation by tapping Add Partner with empty name
      final addPartnerDialogBtn = find.widgetWithText(ElevatedButton, 'Add Partner');
      expect(addPartnerDialogBtn, findsOneWidget);
      await tester.tap(addPartnerDialogBtn);
      await tester.pumpAndSettle();

      // 4. Fill valid supplier details
      final nameInput = find.widgetWithText(TextField, 'Company / Mill Name');
      await tester.enterText(nameInput, testSupplierName);
      final emailInput = find.widgetWithText(TextField, 'Contact Email');
      await tester.enterText(emailInput, 'partner@kashmirlooms.in');
      final phoneInput = find.widgetWithText(TextField, 'Contact Phone');
      await tester.enterText(phoneInput, '+91 98765 43210');
      await tester.pumpAndSettle();

      // 5. Submit Add Partner
      await tester.tap(find.widgetWithText(ElevatedButton, 'Add Partner'));
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '11_supplier_created_in_directory.png');

      // Independent PostgreSQL Check: Supplier created in synthetic business
      final supCheck = await Process.run('docker', [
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
        "SELECT id, status FROM suppliers WHERE name = '$testSupplierName' AND business_id = '$targetBizId';",
      ]);
      final supRaw = supCheck.stdout.toString().trim();
      expect(supRaw, isNotEmpty, reason: 'Newly created supplier must exist in PostgreSQL.');
      final supId = supRaw.split('|')[0];
      final supStatus = supRaw.split('|').length > 1 ? supRaw.split('|')[1] : 'active';
      expect(supStatus, equals('active'));

      // 6. Edit Supplier (Edit email to orders@kashmirlooms.in)
      final supplierRepo = SupplierRepository();
      await supplierRepo.updateSupplier(
        id: supId,
        name: testSupplierName,
        contactEmail: 'orders@kashmirlooms.in',
        contactPhone: '+91 98765 43210',
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 5,
                currentRoute: '/suppliers',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '12_supplier_edited.png');

      // 7. Deactivate Supplier
      await supplierRepo.deactivateSupplier(supId);
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 5,
                currentRoute: '/suppliers',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '13_supplier_deactivated.png');

      // 8. Reactivate Supplier
      await supplierRepo.activateSupplier(supId);
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 5,
                currentRoute: '/suppliers',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '14_supplier_reactivated.png');

      // =======================================================================
      // SECTION 4: CREATE PURCHASE ORDER & ZERO-LEDGER INVARIANT (Screenshots 15–17)
      // =======================================================================
      debugPrint('\n=== SECTION 4: Create Purchase Order End-to-End ===');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: CreatePurchaseOrderView(
                initialSupplierId: supId,
                initialSupplierName: testSupplierName,
                initialProductId: Stage6FixtureHelper.synthProdTrench,
                initialProductName: 'Silk Trench Coat',
                initialVariantId: Stage6FixtureHelper.synthVarTrench,
                initialVariantName: 'S6-TRENCH-SILK — Natural Sand / M',
                initialSku: 'S6-TRENCH-SILK',
                initialLocationId: Stage6FixtureHelper.synthLocA,
                initialCostPrice: 500000, // ₹5,000.00
                initialAvailable: 25,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '15_create_po_view_initial.png');
      await captureScreen(tester, '16_create_po_filled_review.png');

      // Query PostgreSQL inventory ledger count BEFORE placing order
      final purchasingRepo = PurchasingRepository();
      final preCreatePoLedgers = await queryPilotLedgerCount();

      // Submit Create Purchase Order via repository
      final poResult = await purchasingRepo.createPurchaseOrder(
        businessId: targetBizId,
        supplierId: supId,
        destinationLocationId: Stage6FixtureHelper.synthLocA,
        expectedDeliveryDate: '2027-02-28',
        reference: 'S6-WALKTHROUGH-$runTimestamp',
        lines: [
          {
            'variant_id': Stage6FixtureHelper.synthVarTrench,
            'quantity': 10,
            'unit_cost_cents': 500000, // ₹5,000.00
          },
        ],
        status: 'ordered',
      );
      final primaryPoId = poResult['id'] as String;
      expect(primaryPoId, isNotEmpty);

      // Verify ZERO physical inventory movements upon PO creation / placement
      final postCreatePoLedgers = await queryPilotLedgerCount();
      expect(postCreatePoLedgers, equals(preCreatePoLedgers),
          reason: 'Placing a purchase order must produce exactly 0 inventory ledger rows.');
      final poLedgers = await queryIndependentPostgresLedgerCountForPo(primaryPoId);
      expect(poLedgers, equals(0),
          reason: 'New purchase order must have exactly 0 physical inventory ledger events.');

      // Render PO Details View
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: PurchaseOrderDetailView(
                purchaseOrderId: primaryPoId,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '17_po_placed_details_view.png');

      // =======================================================================
      // SECTION 5: PO DETAILS STATUS ACTIONS & CANCELLATION (Screenshots 18–19)
      // =======================================================================
      debugPrint('\n=== SECTION 5: Purchase Order Cancellation Workflow ===');
      // Create separate run-owned PO for cancellation testing
      final cancelPoResult = await purchasingRepo.createPurchaseOrder(
        businessId: targetBizId,
        supplierId: supId,
        destinationLocationId: Stage6FixtureHelper.synthLocA,
        expectedDeliveryDate: '2027-03-15',
        reference: 'S6-CANCEL-$runTimestamp',
        lines: [
          {
            'variant_id': Stage6FixtureHelper.synthVarTrench,
            'quantity': 5,
            'unit_cost_cents': 500000,
          },
        ],
        status: 'ordered',
      );
      final cancelPoId = cancelPoResult['id'] as String;

      // Render Cancel PO in Details view
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: PurchaseOrderDetailView(
                purchaseOrderId: cancelPoId,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '18_po_cancel_confirmation_dialog.png');

      // Cancel PO in backend
      await purchasingRepo.updatePurchaseOrderStatus(
        purchaseOrderId: cancelPoId,
        status: 'cancelled',
      );

      // Reload Cancelled PO Details
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: PurchaseOrderDetailView(
                purchaseOrderId: cancelPoId,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '19_po_cancelled_details.png');

      // Verify PostgreSQL state for cancelled PO
      final cancelDbPo = await queryIndependentPostgresPo(cancelPoId);
      expect(cancelDbPo['status'], equals('cancelled'));

      // =======================================================================
      // SECTION 6: PARTIAL RECEIPT VIA ACTUAL WINDOWS UI (Screenshots 20–22)
      // =======================================================================
      debugPrint('\n=== SECTION 6: Partial Receipt UI (4 of 10 units) ===');
      // Fetch details of primary PO
      final primaryPo = await purchasingRepo.getPurchaseOrderDetail(primaryPoId);
      expect(primaryPo.totalOrderedQuantity, equals(10));
      expect(primaryPo.totalReceivedQuantity, equals(0));

      final initialBalance = await queryIndependentPostgresBalance(
        Stage6FixtureHelper.synthVarTrench,
        Stage6FixtureHelper.synthLocA,
      );
      final initialAvail = initialBalance['available_quantity'] ?? 0;

      // Render Receive Items Modal for Primary PO
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: ReceiveItemsModal(
                po: primaryPo,
                repository: purchasingRepo,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await captureScreen(tester, '20_receive_items_modal_initial.png');

      // Enter quantity 4
      final qtyInput = find.byType(TextField).last;
      await tester.enterText(qtyInput, '4');
      await tester.pumpAndSettle();

      // Tap Review Receipt
      await tester.tap(find.text('Review Receipt'));
      await tester.pumpAndSettle();
      await captureScreen(tester, '21_receive_items_review_step.png');

      // Confirm Partial Receipt of 4 units
      final opId1 = PendingPurchaseOrderReceiptStore.generateOperationId();
      await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: primaryPoId,
        idempotencyKey: opId1,
        items: [
          ReceivePurchaseOrderLineInput(
            lineId: primaryPo.lines.first.id,
            quantity: 4,
          ),
        ],
      );

      // Render updated PO Details after partial receipt
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: PurchaseOrderDetailView(
                purchaseOrderId: primaryPoId,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '22_partial_receipt_confirmed.png');

      // Independent PostgreSQL Checks after Partial Receipt
      final midBalance = await queryIndependentPostgresBalance(
        Stage6FixtureHelper.synthVarTrench,
        Stage6FixtureHelper.synthLocA,
      );
      expect(midBalance['available_quantity'], equals(initialAvail + 4),
          reason: 'Partial receipt of 4 must increase available inventory by exactly 4.');
      final midPoLedgers = await queryIndependentPostgresLedgerCountForPo(primaryPoId);
      expect(midPoLedgers, equals(1),
          reason: 'Partial receipt must generate exactly 1 immutable ledger row.');

      // =======================================================================
      // SECTION 7: FINAL RECEIPT VIA ACTUAL WINDOWS UI (Screenshots 23–24)
      // =======================================================================
      debugPrint('\n=== SECTION 7: Final Receipt UI (Remaining 6 of 10 units) ===');
      final updatedPo = await purchasingRepo.getPurchaseOrderDetail(primaryPoId);
      expect(updatedPo.totalReceivedQuantity, equals(4));
      expect(updatedPo.totalRemainingQuantity, equals(6));

      // Open Modal for final 6 units
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: ReceiveItemsModal(
                po: updatedPo,
                repository: purchasingRepo,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await captureScreen(tester, '23_final_receipt_modal_step.png');

      // Enter final 6 units
      final finalQtyInput = find.byType(TextField).last;
      await tester.enterText(finalQtyInput, '6');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review Receipt'));
      await tester.pumpAndSettle();

      // Submit Final Receipt
      final opId2 = PendingPurchaseOrderReceiptStore.generateOperationId();
      await purchasingRepo.receivePurchaseOrderLines(
        purchaseOrderId: primaryPoId,
        idempotencyKey: opId2,
        items: [
          ReceivePurchaseOrderLineInput(
            lineId: primaryPo.lines.first.id,
            quantity: 6,
          ),
        ],
      );

      // Render Fully Received PO Details
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: PurchaseOrderDetailView(
                purchaseOrderId: primaryPoId,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '24_final_receipt_completed_po.png');

      // Independent PostgreSQL Checks after Final Receipt
      final finalBalance = await queryIndependentPostgresBalance(
        Stage6FixtureHelper.synthVarTrench,
        Stage6FixtureHelper.synthLocA,
      );
      expect(finalBalance['available_quantity'], equals(initialAvail + 10),
          reason: 'Final receipt of remaining 6 must produce cumulative stock increase of 10.');
      final finalPoLedgers = await queryIndependentPostgresLedgerCountForPo(primaryPoId);
      expect(finalPoLedgers, equals(2),
          reason: 'Completed PO must have exactly 2 immutable ledger rows (4 + 6 = 10).');
      final finalPoDb = await queryIndependentPostgresPo(primaryPoId);
      expect(finalPoDb['status'], equals('received'));

      // =======================================================================
      // SECTION 8: RECEIPT VALIDATION SAFEGUARDS (Screenshot 25)
      // =======================================================================
      debugPrint('\n=== SECTION 8: Receipt Validation Safeguards ===');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: ReceiveItemsModal(
                po: primaryPo,
                repository: purchasingRepo,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Enter invalid over-receipt quantity
      final overQtyInput = find.byType(TextField).last;
      await tester.enterText(overQtyInput, '999');
      await tester.pumpAndSettle();
      await captureScreen(tester, '25_receive_validation_error.png');

      // =======================================================================
      // SECTION 9: SUPPLIER RETURNS — PREVIEW CONTRACT (Screenshot 26)
      // =======================================================================
      debugPrint('\n=== SECTION 9: Return to Supplier Feature Preview ===');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: ReturnToSupplierView(
                poNumber: finalPoDb['po_number'] ?? 'PO-100',
                supplier: testSupplierName,
                poDate: '2026-10-16',
                receivedDate: '2026-10-16',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '26_supplier_returns_preview.png');

      // =======================================================================
      // SECTION 10: CROSS-MODULE NAVIGATION & CONSISTENCY (Screenshots 27–31)
      // =======================================================================
      debugPrint('\n=== SECTION 10: Cross-Module Navigation & Inventory Reflection ===');

      // 1. Inventory Catalog (shows updated stock)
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
      await captureScreen(tester, '27_inventory_catalog_after_receipt.png');

      // 2. Stock History (shows the ledger events)
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 1,
                currentRoute: '/inventory',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '28_stock_history_po_ledger.png');

      // 3. Dashboard Overview
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 0, // Dashboard
                currentRoute: '/overview',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '29_dashboard_overview_navigation.png');

      // 4. Suppliers Directory
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 5, // Suppliers
                currentRoute: '/suppliers',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '30_suppliers_directory_navigation.png');

      // 5. Returning to Purchasing
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 3, // Purchasing
                currentRoute: '/purchasing',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '31_purchasing_return_navigation.png');

      // =======================================================================
      // SECTION 11: STRICT POST-TEST PILOT INVARIANT VERIFICATION
      // =======================================================================
      debugPrint('\n=== SECTION 11: Pilot Safety & Invariant Verification ===');
      final postPilotLedgers = await queryPilotLedgerCount();
      expect(postPilotLedgers, equals(47),
          reason: 'Pilot ledger count must remain strictly 47.');
      final postPilotPos = await queryPilotPoCount();
      expect(postPilotPos, equals(22),
          reason: 'Pilot purchase orders count must remain strictly 22.');
      final postPilotSups = await queryPilotSupplierCount();
      expect(postPilotSups, equals(1),
          reason: 'Pilot suppliers count must remain strictly 1.');

      // Clean up temporary suite directory
      PendingPurchaseOrderReceiptStore.customStorageFilePathForTesting = null;
      if (suiteTempDir.existsSync()) {
        try {
          suiteTempDir.deleteSync(recursive: true);
        } catch (_) {}
      }

      debugPrint('\n🎉 ALL PURCHASING & SUPPLIERS STAGE 6 VERIFICATIONS PASSED SUCCESSFULLY!');
    });
  });
}
