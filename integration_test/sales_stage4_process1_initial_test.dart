import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/sales/data/pending_sale_operation_store.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/presentation/pages/sales_page.dart';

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
      Directory('test_reports/sales_stage4_real_persistence/screenshots');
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
          '📸 [PROCESS #1 SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)',
        );
      }
    } else {
      debugPrint('⚠️ [PROCESS #1 SCREENSHOT] Boundary not found for $filename');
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
      "SELECT available_qty, committed_qty, damaged_qty, (available_qty + committed_qty + damaged_qty) FROM inventory_balances WHERE variant_id = '$variantId' AND location_id = '$locationId';",
    ]);
    final raw = result.stdout.toString().trim();
    if (raw.isEmpty) return {};
    final parts = raw.split('|');
    return {
      'available_qty': int.tryParse(parts[0]) ?? 0,
      'committed_qty': int.tryParse(parts[1]) ?? 0,
      'damaged_qty': int.tryParse(parts[2]) ?? 0,
      'on_hand_qty': int.tryParse(parts[3]) ?? 0,
    };
  }

  Future<int> queryPostgresLedgerCountForVariant(String variantId) async {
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
      "SELECT count(*) FROM inventory_ledger WHERE variant_id = '$variantId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? 0;
  }

  testWidgets(
    'STAGE 4 WINDOWS COLD RESTART — PROCESS #1 (SALES PERSISTENCE & UNCERTAIN STAGING)',
    (tester) async {
      final osPid1 = pid;
      final startTime = DateTime.now().toIso8601String();
      final exePath = Platform.resolvedExecutable;

      debugPrint('===========================================================');
      debugPrint('STAGE 4 SALES WINDOWS PROCESS #1 STARTING');
      debugPrint('OS PID: $osPid1');
      debugPrint('Timestamp: $startTime');
      debugPrint('Executable: $exePath');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Pre-flight check: pilot invariants must remain strictly preserved
      final initialPilotLedger = await queryPilotLedgerCount();
      expect(initialPilotLedger, equals(47),
          reason: 'Pilot ledger must be 47 rows');
      final initialPilotPo = await queryPilotPoCount();
      expect(initialPilotPo, equals(22), reason: 'Pilot POs must be 22 rows');
      final initialPilotSales = await queryPilotSalesCount();
      expect(initialPilotSales, equals(1), reason: 'Pilot sales must be 1 row');

      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }

      // Authenticate as Owner
      debugPrint('[Process #1] Authenticating as Owner...');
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
          'sales.returns',
          'customers.view',
          'customers.manage',
          'inventory.view',
          'inventory.manage',
          'locations.manage',
        },
      );

      CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);

      final salesRepo = SalesRepository.instance;
      final productRepo = ProductRepository();
      final locationRepo = LocationRepository();

      final runTimestamp = DateTime.now().millisecondsSinceEpoch;

      // 1. Setup run-owned synthetic Location
      final loc = await locationRepo.createLocation(
        name: 'Stage4 Retail Hub $runTimestamp',
        locationType: 'store',
        businessId: targetBizId,
      );
      final runLocationId = loc.id;
      final runLocationName = loc.name;

      CurrentBusinessService.instance.setSelectedLocation(runLocationId);

      // 2. Setup run-owned synthetic Customer
      final customer = await salesRepo.createCustomer(
        businessId: targetBizId,
        name: 'Stage4 Native Client $runTimestamp',
        phone: '98${runTimestamp.toString().substring(5)}',
        email: 'native.$runTimestamp@atelier.local',
      );
      expect(customer, isNotNull);
      final runCustomerId = customer!.id;
      final runCustomerName = customer.name;

      // 3. Setup run-owned synthetic Product (20 units opening stock)
      const brandId = '22229999-3333-4444-5555-179198600006';
      const categoryId = '11119999-2222-3333-4444-179198600006';
      const supplierId = '00009999-1111-2222-3333-179198600006';

      final product = await productRepo.publishProduct(
        businessId: targetBizId,
        name: 'Stage4 Native Poncho $runTimestamp',
        brandId: brandId,
        categoryId: categoryId,
        supplierId: supplierId,
        taxCategory: 'Standard (18%)',
        costPriceCents: 60000,
        retailPriceCents: 180000, // ₹1,800.00
        sku: 'SKU-S4-NAT-$runTimestamp',
        trackStockLevels: true,
        locationId: runLocationId,
        openingStock: 20,
      );
      final variants = await productRepo.getProductVariants(product.id);
      final runVariant = variants.first;
      final runVariantId = runVariant.id;

      final initialBalance =
          await queryPostgresBalance(runVariantId, runLocationId);
      final initialAvailable = initialBalance['available_qty'] ?? 0;
      expect(initialAvailable, equals(20));
      final initialLedgerCount =
          await queryPostgresLedgerCountForVariant(runVariantId);

      // 4. Mount UI and capture initial Sales page
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: rootKey,
            child: const Scaffold(
              body: SalesPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await captureScreen(tester, '01_sales_stage4_process1_initial_pos.png');

      // 5. STAGE LOST-RESPONSE UNCERTAIN SALE (3 units @ ₹1,800 = ₹5,400)
      final saleOpId = PendingSaleOperationStore.generateOperationId();

      final itemsPayload = [
        {
          'product_id': product.id,
          'variant_id': runVariantId,
          'sku_snapshot': runVariant.sku,
          'product_name_snapshot': product.name,
          'variant_title_snapshot': runVariant.title,
          'quantity': 3,
          'unit_price_minor': 180000,
          'unit_cost_minor': 60000,
          'discount_minor': 0,
          'taxable_amount_minor': 540000,
          'tax_minor': 0,
          'line_total_minor': 540000,
        }
      ];

      final paymentsPayload = [
        {
          'payment_method': 'cash',
          'amount_minor': 540000,
          'currency_code': 'INR',
          'status': 'completed',
          'processing_type': 'recorded',
        }
      ];

      // Durably record in store BEFORE network dispatch
      await PendingSaleOperationStore.instance.recordSaleInFlight(
        operationId: saleOpId,
        businessId: targetBizId,
        userId: AuthService.instance.currentUser?.id,
        locationId: runLocationId,
        customerId: runCustomerId,
        customerName: runCustomerName,
        subtotalMinor: 540000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 540000,
        items: itemsPayload,
        payments: paymentsPayload,
      );

      // Dispatch checkout mutation to PostgreSQL
      debugPrint('[Process #1] Dispatching completeSale mutation (3 units)...');
      final result = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: runLocationId,
        customerId: runCustomerId,
        customerName: runCustomerName,
        subtotal: 5400.0,
        discount: 0.0,
        discountType: 'percentage',
        discountRate: 0.0,
        tax: 0.0,
        total: 5400.0,
        currencyCode: 'INR',
        note: 'Stage 4 Native Windows Cold Restart Lost Response Sale',
        idempotencyKey: saleOpId,
        items: itemsPayload,
        payments: paymentsPayload,
      );
      expect(result.success, isTrue);
      expect(result.sale, isNotNull);
      final runSaleId = result.sale!.id;
      final runSaleNumber = result.sale!.saleNumber;

      // Simulate lost network response / unhandled process crash before acknowledgment:
      // Mark as uncertain in durable store
      await PendingSaleOperationStore.instance.markSaleUncertain(
        saleOpId,
        'Simulated network timeout / lost server ack before client completion',
      );

      // Re-render UI to capture state
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: rootKey,
            child: const Scaffold(
              body: SalesPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await captureScreen(
        tester,
        '02_sales_stage4_process1_uncertain_sale_staged.png',
      );

      // Verify PostgreSQL committed state: stock reduced by 3
      final afterSaleBalance =
          await queryPostgresBalance(runVariantId, runLocationId);
      expect(afterSaleBalance['available_qty'], equals(initialAvailable - 3));
      final afterSaleLedger =
          await queryPostgresLedgerCountForVariant(runVariantId);
      expect(afterSaleLedger, equals(initialLedgerCount + 1));

      // 6. STAGE LOST-RESPONSE UNCERTAIN CUSTOMER RETURN
      // First, complete Sale 2 (2 units) to have a settled sale for return
      debugPrint('[Process #1] Completing Sale 2 (2 units) for customer return test...');
      final sale2OpId = 'pos_op_settled_${DateTime.now().millisecondsSinceEpoch}';
      final sale2Items = [
        {
          'product_id': product.id,
          'variant_id': runVariantId,
          'sku_snapshot': runVariant.sku,
          'product_name_snapshot': product.name,
          'variant_title_snapshot': runVariant.title,
          'quantity': 2,
          'unit_price_minor': 180000,
          'unit_cost_minor': 60000,
          'discount_minor': 0,
          'taxable_amount_minor': 360000,
          'tax_minor': 0,
          'line_total_minor': 360000,
        }
      ];
      final sale2Payments = [
        {
          'payment_method': 'card',
          'amount_minor': 360000,
          'currency_code': 'INR',
          'status': 'completed',
          'processing_type': 'recorded',
        }
      ];
      final sale2Res = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: runLocationId,
        customerId: runCustomerId,
        customerName: runCustomerName,
        subtotal: 3600.0,
        discount: 0.0,
        discountType: 'percentage',
        discountRate: 0.0,
        tax: 0.0,
        total: 3600.0,
        currencyCode: 'INR',
        note: 'Settled Sale 2 for Return Staging',
        idempotencyKey: sale2OpId,
        items: sale2Items,
        payments: sale2Payments,
      );
      expect(sale2Res.success, isTrue);
      final sale2Id = sale2Res.sale!.id;
      final sale2Details = await salesRepo.getSaleWithDetails(
        saleId: sale2Id,
        businessId: targetBizId,
      );
      expect(sale2Details, isNotNull);
      final sale2LineId = sale2Details!.items.first.id;

      // Available stock is now 20 - 3 - 2 = 15
      final preReturnBal =
          await queryPostgresBalance(runVariantId, runLocationId);
      expect(preReturnBal['available_qty'], equals(15));

      // Now stage customer return for 1 unit with disposition 'available'
      final returnOpId = PendingSaleOperationStore.generateOperationId();
      final returnItemsPayload = [
        {
          'sale_item_id': sale2LineId,
          'variant_id': runVariantId,
          'quantity': 1,
          'restock_condition': 'available',
        }
      ];

      // Durably record return in store BEFORE network dispatch
      await PendingSaleOperationStore.instance.recordReturnInFlight(
        operationId: returnOpId,
        businessId: targetBizId,
        userId: AuthService.instance.currentUser?.id,
        saleId: sale2Id,
        items: returnItemsPayload,
        reason: 'Customer return across native restart boundary',
      );

      // Dispatch return to PostgreSQL
      debugPrint('[Process #1] Dispatching processSaleReturn mutation (1 unit)...');
      final retRes = await salesRepo.processSaleReturn(
        businessId: targetBizId,
        saleId: sale2Id,
        reason: 'Customer return across native restart boundary',
        idempotencyKey: returnOpId,
        items: returnItemsPayload,
      );
      expect(retRes['success'], isTrue);
      final runReturnId = retRes['return_id']?.toString();
      expect(runReturnId, isNotNull);

      // PostgreSQL committed return: stock 15 -> 16, ledger count increases by 1
      final postReturnBal =
          await queryPostgresBalance(runVariantId, runLocationId);
      expect(postReturnBal['available_qty'], equals(16));
      final postReturnLedger =
          await queryPostgresLedgerCountForVariant(runVariantId);
      expect(postReturnLedger, equals(initialLedgerCount + 3));

      // Simulate lost response on return: mark uncertain in durable store
      await PendingSaleOperationStore.instance.markReturnUncertain(
        returnOpId,
        'Simulated network timeout / lost response on return before client acknowledgment',
      );

      // 7. Write cold restart manifest
      final manifestDir =
          Directory('test_reports/sales_stage4_real_persistence');
      if (!manifestDir.existsSync()) {
        manifestDir.createSync(recursive: true);
      }
      final manifestFile = File('${manifestDir.path}/cold_restart_manifest.json');
      final manifestData = {
        'process1_pid': osPid1,
        'process1_timestamp': startTime,
        'executable_path': exePath,
        'business_id': targetBizId,
        'location_id': runLocationId,
        'location_name': runLocationName,
        'customer_id': runCustomerId,
        'customer_name': runCustomerName,
        'customer_phone': customer.phone,
        'product_id': product.id,
        'variant_id': runVariantId,
        'sale_id': runSaleId,
        'sale_number': runSaleNumber,
        'sale_op_id': saleOpId,
        'sale_total_minor': 540000,
        'return_sale_id': sale2Id,
        'return_sale_line_id': sale2LineId,
        'return_op_id': returnOpId,
        'return_id': runReturnId,
        'initial_available_qty': initialAvailable,
        'initial_ledger_count': initialLedgerCount,
        'post_p1_available_qty': 16,
        'post_p1_ledger_count': initialLedgerCount + 3,
      };
      manifestFile.writeAsStringSync(jsonEncode(manifestData));

      debugPrint('[Process #1] Successfully staged uncertain sale and uncertain return.');
      debugPrint('[Process #1] Manifest written: ${manifestFile.path}');
      debugPrint('===========================================================');
      debugPrint('STAGE 4 SALES WINDOWS PROCESS #1 COMPLETED — TERMINATING');
      debugPrint('===========================================================');
    },
  );
}
