@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages, avoid_print, unused_local_variable
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/sales/data/pending_sale_operation_store.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.badCertificateCallback = (cert, host, port) => true;
    client.idleTimeout = Duration.zero;
    return client;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _RealHttpOverrides();

  const authorizedOwnerEmail = 'owner@pilot.local';
  const authorizedOwnerPassword = 'Test1234!';

  const targetBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const locAtelierId = 'aaaa9999-bbbb-cccc-dddd-179198600006';
  const brandId = '22229999-3333-4444-5555-179198600006';
  const categoryId = '11119999-2222-3333-4444-179198600006';
  const supplierId = '00009999-1111-2222-3333-179198600006';

  const pilotBizId = '11111111-1111-1111-1111-111111111111';
  const rivalBizId = '99999999-9999-9999-9999-999999999999';

  final salesRepo = SalesRepository.instance;
  final productRepo = ProductRepository();

  final runTimestamp = DateTime.now().millisecondsSinceEpoch;

  late Product singleItemProduct;
  late ProductVariant singleItemVariant;

  late Directory isolatedStorageDir;
  late String isolatedStoragePath;

  Future<int> queryPostgresPilotLedgerCount() async {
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

  Future<int> queryPostgresPilotPoCount() async {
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

  Future<int> queryPostgresPilotSupplierCount() async {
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

  Future<int> queryPostgresPilotSalesCount() async {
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

  Future<int> queryPostgresPilotCustomersCount() async {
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
      "SELECT count(*) FROM customers WHERE business_id = '$pilotBizId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? -1;
  }

  Future<int> queryPostgresPilotReturnsCount() async {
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
      "SELECT count(*) FROM sale_returns WHERE business_id = '$pilotBizId';",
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

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppEnvironment.initializeSupabase();
    final client = Supabase.instance.client;
    expect(client, isNotNull);

    if (AuthService.instance.isAuthenticated) {
      await AuthService.instance.signOut();
    }
    await AuthService.instance.signInWithPassword(
      email: authorizedOwnerEmail,
      password: authorizedOwnerPassword,
    );
    await Future.delayed(const Duration(seconds: 2));

    CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);
    CurrentBusinessService.instance.setSelectedLocation(locAtelierId);
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);

    isolatedStorageDir =
        Directory.systemTemp.createTempSync('ts_stage4_sales_');
    isolatedStoragePath =
        '${isolatedStorageDir.path}/pending_sale_operations.json';
    PendingSaleOperationStore.customStorageFilePathForTesting =
        isolatedStoragePath;
    PendingSaleOperationStore.clearForTesting();

    // Verify pilot invariants before any action
    expect(await queryPostgresPilotLedgerCount(), equals(47));
    expect(await queryPostgresPilotPoCount(), equals(22));
    expect(await queryPostgresPilotSupplierCount(), equals(1));
    expect(await queryPostgresPilotSalesCount(), equals(1));
    expect(await queryPostgresPilotCustomersCount(), equals(1));
    expect(await queryPostgresPilotReturnsCount(), equals(1));

    // Create run-owned single item product (20 units opening stock)
    singleItemProduct = await productRepo.publishProduct(
      businessId: targetBizId,
      name: 'Stage4 Silk Poncho $runTimestamp',
      brandId: brandId,
      categoryId: categoryId,
      supplierId: supplierId,
      taxCategory: 'Standard (18%)',
      costPriceCents: 50000,
      retailPriceCents: 150000, // ₹1,500.00
      sku: 'SKU-S4-PONCHO-$runTimestamp',
      trackStockLevels: true,
      locationId: locAtelierId,
      openingStock: 20,
    );
    final variants =
        await productRepo.getProductVariants(singleItemProduct.id);
    singleItemVariant = variants.first;
    expect(singleItemVariant.id, isNotEmpty);
  });

  tearDownAll(() async {
    PendingSaleOperationStore.clearForTesting();
    PendingSaleOperationStore.customStorageFilePathForTesting = null;
    if (isolatedStorageDir.existsSync()) {
      try {
        isolatedStorageDir.deleteSync(recursive: true);
      } catch (_) {}
    }
    // Final pilot invariants check
    expect(await queryPostgresPilotLedgerCount(), equals(47));
    expect(await queryPostgresPilotPoCount(), equals(22));
    expect(await queryPostgresPilotSupplierCount(), equals(1));
    expect(await queryPostgresPilotSalesCount(), equals(1));
    expect(await queryPostgresPilotCustomersCount(), equals(1));
    expect(await queryPostgresPilotReturnsCount(), equals(1));
  });

  group('CHECK 1 — CUSTOMER RESTAR-PERSISTENCE & BUSINESS ISOLATION', () {
    late String createdCustomerId;
    final testPhone = '98${runTimestamp.toString().substring(5)}';

    test(
        '1.1 Create customer via repository and verify authoritative PostgreSQL persistence',
        () async {
      final customer = await salesRepo.createCustomer(
        businessId: targetBizId,
        name: 'Stage4 Customer $runTimestamp',
        phone: testPhone,
        email: 'stage4_$runTimestamp@example.com',
      );

      expect(customer, isNotNull);
      createdCustomerId = customer!.id;
      expect(createdCustomerId, isNotEmpty);
      expect(customer.businessId, equals(targetBizId));
      expect(customer.name, equals('Stage4 Customer $runTimestamp'));

      // Direct independent PostgreSQL check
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
        "SELECT count(*) FROM customers WHERE id = '$createdCustomerId' AND business_id = '$targetBizId';",
      ]);
      expect(int.tryParse(result.stdout.toString().trim()), equals(1));
    });

    test(
        '1.2 Process restart: clear cache and re-fetch from PostgreSQL', () async {
      SalesRepository.clearLocalCustomersForTesting();

      final customers = await salesRepo.getCustomers(businessId: targetBizId);
      final found = customers.where((c) => c.id == createdCustomerId);
      expect(found, isNotEmpty);
      final c = found.first;
      expect(c.name, equals('Stage4 Customer $runTimestamp'));
      expect(c.phone, equals(testPhone));
      expect(c.email, equals('stage4_$runTimestamp@example.com'));
    });

    test(
        '1.3 Edit permitted customer field and verify persistence across restart',
        () async {
      final updated = await salesRepo.updateCustomer(
        businessId: targetBizId,
        customerId: createdCustomerId,
        name: 'Stage4 Customer Updated $runTimestamp',
        phone: testPhone,
      );
      expect(updated, isNotNull);
      expect(updated!.name, equals('Stage4 Customer Updated $runTimestamp'));

      // Cold reload
      SalesRepository.clearLocalCustomersForTesting();
      final customers = await salesRepo.getCustomers(businessId: targetBizId);
      final found = customers.where((c) => c.id == createdCustomerId).first;
      expect(found.name, equals('Stage4 Customer Updated $runTimestamp'));
    });

    test(
        '1.4 Strict tenant boundary: customer never appears under another business',
        () async {
      final rivalCustomers =
          await salesRepo.getCustomers(businessId: rivalBizId);
      final leaked = rivalCustomers.where((c) => c.id == createdCustomerId);
      expect(leaked, isEmpty);
    });
  });

  group('CHECK 2 — COMPLETED SALE PERSISTENCE & AUTHORITATIVE RELOAD', () {
    late String completedSaleId;
    late String completedSaleNumber;

    test('2.1 Execute legitimate sale: 20 units -> 17 units, 1 ledger event',
        () async {
      final initialBal =
          await queryPostgresBalance(singleItemVariant.id, locAtelierId);
      expect(initialBal['available_qty'], equals(20));
      final initialLedgerCount =
          await queryPostgresLedgerCountForVariant(singleItemVariant.id);

      final idempotencyKey = 's4_sale_commit_$runTimestamp';
      final result = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotal: 4500.0, // 3 units @ ₹1,500
        discount: 0.0,
        discountType: 'percentage',
        discountRate: 0.0,
        tax: 0.0,
        total: 4500.0,
        currencyCode: 'INR',
        note: 'Stage 4 Completed Sale Persistence Verification',
        idempotencyKey: idempotencyKey,
        items: [
          {
            'product_id': singleItemProduct.id,
            'variant_id': singleItemVariant.id,
            'sku_snapshot': singleItemVariant.sku,
            'product_name_snapshot': singleItemProduct.name,
            'variant_title_snapshot': singleItemVariant.title,
            'quantity': 3,
            'unit_price_minor': 150000,
            'unit_cost_minor': 50000,
            'discount_minor': 0,
            'taxable_amount_minor': 450000,
            'tax_minor': 0,
            'line_total_minor': 450000,
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 450000,
            'currency_code': 'INR',
            'status': 'completed',
            'processing_type': 'recorded',
          }
        ],
      );

      expect(result.success, isTrue);
      expect(result.sale, isNotNull);
      completedSaleId = result.sale!.id;
      completedSaleNumber = result.sale!.saleNumber;

      // PostgreSQL balance check: exactly 17 available
      final postBal =
          await queryPostgresBalance(singleItemVariant.id, locAtelierId);
      expect(postBal['available_qty'], equals(17));

      // Exactly 1 new ledger event (fulfillment)
      final postLedgerCount =
          await queryPostgresLedgerCountForVariant(singleItemVariant.id);
      expect(postLedgerCount, equals(initialLedgerCount + 1));
    });

    test('2.2 Cold restart: reload sale authoritatively from PostgreSQL', () async {
      final reloadedSale = await salesRepo.getSaleWithDetails(
        saleId: completedSaleId,
        businessId: targetBizId,
      );

      expect(reloadedSale, isNotNull);
      expect(reloadedSale!.id, equals(completedSaleId));
      expect(reloadedSale.saleNumber, equals(completedSaleNumber));
      expect(reloadedSale.businessId, equals(targetBizId));
      expect(reloadedSale.locationId, equals(locAtelierId));
      expect(reloadedSale.totalMinor, equals(450000));
      expect(reloadedSale.items.length, equals(1));
      expect(reloadedSale.items.first.quantity, equals(3));
      expect(reloadedSale.items.first.unitPriceMinor, equals(150000));
      expect(reloadedSale.payments.length, equals(1));
      expect(reloadedSale.payments.first.amountMinor, equals(450000));
      expect(reloadedSale.payments.first.paymentMethod, equals('cash'));

      // Sales overview includes transaction
      final overview = await salesRepo.getSales(businessId: targetBizId);
      expect(overview.any((s) => s.id == completedSaleId), isTrue);
    });

    test(
        '2.3 Restarted app idempotent replay does not repost or re-deduct stock',
        () async {
      final idempotencyKey = 's4_sale_commit_$runTimestamp';
      final replayResult = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotal: 4500.0,
        discount: 0.0,
        discountType: 'percentage',
        discountRate: 0.0,
        tax: 0.0,
        total: 4500.0,
        currencyCode: 'INR',
        note: 'Replay attempt',
        idempotencyKey: idempotencyKey,
        items: [
          {
            'product_id': singleItemProduct.id,
            'variant_id': singleItemVariant.id,
            'sku_snapshot': singleItemVariant.sku,
            'product_name_snapshot': singleItemProduct.name,
            'variant_title_snapshot': singleItemVariant.title,
            'quantity': 3,
            'unit_price_minor': 150000,
            'unit_cost_minor': 50000,
            'discount_minor': 0,
            'taxable_amount_minor': 450000,
            'tax_minor': 0,
            'line_total_minor': 450000,
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 450000,
            'currency_code': 'INR',
            'status': 'completed',
            'processing_type': 'recorded',
          }
        ],
      );

      expect(replayResult.success, isTrue);
      expect(replayResult.sale!.id, equals(completedSaleId));

      // Balance remains strictly 17
      final postBal =
          await queryPostgresBalance(singleItemVariant.id, locAtelierId);
      expect(postBal['available_qty'], equals(17));
    });
  });

  group('CHECK 3 — CUSTOMER RETURNS PERSISTENCE: THREE RESTOCK DISPOSITIONS', () {
    late String threeUnitSaleId;
    late String sourceLineId;

    setUpAll(() async {
      // Create a dedicated 3-unit sale for the 3 dispositions
      final res = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotal: 4500.0,
        discount: 0.0,
        discountType: 'flat',
        discountRate: 0.0,
        tax: 0.0,
        total: 4500.0,
        currencyCode: 'INR',
        note: 'Sale for 3 return paths test',
        idempotencyKey: 's4_sale_for_returns_$runTimestamp',
        items: [
          {
            'product_id': singleItemProduct.id,
            'variant_id': singleItemVariant.id,
            'sku_snapshot': singleItemVariant.sku,
            'product_name_snapshot': singleItemProduct.name,
            'variant_title_snapshot': singleItemVariant.title,
            'quantity': 3,
            'unit_price_minor': 150000,
            'unit_cost_minor': 50000,
            'discount_minor': 0,
            'taxable_amount_minor': 450000,
            'tax_minor': 0,
            'line_total_minor': 450000,
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 450000,
            'currency_code': 'INR',
            'status': 'completed',
            'processing_type': 'recorded',
          }
        ],
      );
      expect(res.success, isTrue);
      threeUnitSaleId = res.sale!.id;

      final saleDetails = await salesRepo.getSaleWithDetails(
        saleId: threeUnitSaleId,
        businessId: targetBizId,
      );
      expect(saleDetails, isNotNull);
      sourceLineId = saleDetails!.items.first.id;
      expect(sourceLineId, isNotEmpty);
    });

    test(
        '3.1 Path A: Return with disposition "available" increments available stock',
        () async {
      final initialBal =
          await queryPostgresBalance(singleItemVariant.id, locAtelierId);
      final initialLedgerCount =
          await queryPostgresLedgerCountForVariant(singleItemVariant.id);

      final retRes = await salesRepo.processSaleReturn(
        businessId: targetBizId,
        saleId: threeUnitSaleId,
        reason: 'Fit unsuitable - perfect condition',
        idempotencyKey: 's4_ret_available_$runTimestamp',
        items: [
          {
            'sale_item_id': sourceLineId,
            'variant_id': singleItemVariant.id,
            'quantity': 1,
            'restock_condition': 'available',
          }
        ],
      );

      expect(retRes['success'], isTrue);
      final returnId = retRes['return_id']?.toString();
      expect(returnId, isNotNull);

      // Verify PostgreSQL: available increases by 1
      final postBal =
          await queryPostgresBalance(singleItemVariant.id, locAtelierId);
      expect(postBal['available_qty'], equals(initialBal['available_qty']! + 1));

      // Exactly 1 new ledger entry
      final postLedgerCount =
          await queryPostgresLedgerCountForVariant(singleItemVariant.id);
      expect(postLedgerCount, equals(initialLedgerCount + 1));
    });

    test(
        '3.2 Path B: Return with disposition "damaged" increments damaged stock only',
        () async {
      final initialBal =
          await queryPostgresBalance(singleItemVariant.id, locAtelierId);
      final initialLedgerCount =
          await queryPostgresLedgerCountForVariant(singleItemVariant.id);

      final retRes = await salesRepo.processSaleReturn(
        businessId: targetBizId,
        saleId: threeUnitSaleId,
        reason: 'Torn seam on delivery',
        idempotencyKey: 's4_ret_damaged_$runTimestamp',
        items: [
          {
            'sale_item_id': sourceLineId,
            'variant_id': singleItemVariant.id,
            'quantity': 1,
            'restock_condition': 'damaged',
          }
        ],
      );

      expect(retRes['success'], isTrue);

      final postBal =
          await queryPostgresBalance(singleItemVariant.id, locAtelierId);
      expect(postBal['damaged_qty'], equals(initialBal['damaged_qty']! + 1));
      // Available stock MUST NOT increase
      expect(postBal['available_qty'], equals(initialBal['available_qty']));

      final postLedgerCount =
          await queryPostgresLedgerCountForVariant(singleItemVariant.id);
      expect(postLedgerCount, equals(initialLedgerCount + 1));
    });

    test(
        '3.3 Path C: Return with disposition "none" does not increment physical stock',
        () async {
      final initialBal =
          await queryPostgresBalance(singleItemVariant.id, locAtelierId);
      final initialLedgerCount =
          await queryPostgresLedgerCountForVariant(singleItemVariant.id);

      final retRes = await salesRepo.processSaleReturn(
        businessId: targetBizId,
        saleId: threeUnitSaleId,
        reason: 'Customer scrap / write-off',
        idempotencyKey: 's4_ret_none_$runTimestamp',
        items: [
          {
            'sale_item_id': sourceLineId,
            'variant_id': singleItemVariant.id,
            'quantity': 1,
            'restock_condition': 'none',
          }
        ],
      );

      expect(retRes['success'], isTrue);

      final postBal =
          await queryPostgresBalance(singleItemVariant.id, locAtelierId);
      // Zero change in available or damaged stock
      expect(postBal['available_qty'], equals(initialBal['available_qty']));
      expect(postBal['damaged_qty'], equals(initialBal['damaged_qty']));

      // Zero new inventory ledger movements
      final postLedgerCount =
          await queryPostgresLedgerCountForVariant(singleItemVariant.id);
      expect(postLedgerCount, equals(initialLedgerCount));
    });
  });

  group('CHECK 4 — PRE-COMMIT CRASH & SAFE RECONCILIATION', () {
    test(
        '4.1 In-flight operation persisted before RPC dispatch survives crash and reconciles safely',
        () async {
      final opId = 's4_pre_commit_op_$runTimestamp';

      // 1. Record operation in-flight
      await PendingSaleOperationStore.instance.recordSaleInFlight(
        operationId: opId,
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotalMinor: 150000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 150000,
        items: [
          {
            'product_id': singleItemProduct.id,
            'variant_id': singleItemVariant.id,
            'quantity': 1,
            'unit_price_minor': 150000,
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 150000,
          }
        ],
      );

      // 2. Simulate crash / power outage before complete_sale
      PendingSaleOperationStore.resetInMemoryCacheForTesting();

      // 3. Process restart: reload from disk -> automatically converted to outcome_uncertain
      final recoveredOp =
          PendingSaleOperationStore.instance.getSaleOperation(opId);
      expect(recoveredOp, isNotNull);
      expect(recoveredOp!.status, equals('outcome_uncertain'));
      expect(recoveredOp.totalMinor, equals(150000));

      // 4. Safely reconcile with PostgreSQL using the recovered operation ID
      final balBefore =
          await queryPostgresBalance(singleItemVariant.id, locAtelierId);
      final result = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotal: 1500.0,
        discount: 0.0,
        discountType: 'percentage',
        discountRate: 0.0,
        tax: 0.0,
        total: 1500.0,
        currencyCode: 'INR',
        note: 'Reconciled pre-commit interrupted checkout',
        idempotencyKey: opId,
        items: [
          {
            'product_id': singleItemProduct.id,
            'variant_id': singleItemVariant.id,
            'sku_snapshot': singleItemVariant.sku,
            'product_name_snapshot': singleItemProduct.name,
            'variant_title_snapshot': singleItemVariant.title,
            'quantity': 1,
            'unit_price_minor': 150000,
            'unit_cost_minor': 50000,
            'discount_minor': 0,
            'taxable_amount_minor': 150000,
            'tax_minor': 0,
            'line_total_minor': 150000,
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 150000,
            'currency_code': 'INR',
            'status': 'completed',
            'processing_type': 'recorded',
          }
        ],
      );

      expect(result.success, isTrue);
      final balAfter =
          await queryPostgresBalance(singleItemVariant.id, locAtelierId);
      expect(balAfter['available_qty'], equals(balBefore['available_qty']! - 1));

      // 5. Mark resolved
      await PendingSaleOperationStore.instance.markSaleResolved(
        opId,
        serverSaleId: result.sale!.id,
        serverSaleNumber: result.sale!.saleNumber,
      );
      final finalOp =
          PendingSaleOperationStore.instance.getSaleOperation(opId);
      expect(finalOp!.isConfirmed, isTrue);
    });
  });

  group('CHECK 5 — PENDING OPERATION STORE: ATOMICITY, DISK FAILURE BLOCKING & BACKUP RECOVERY', () {
    test('5.1 Failed disk write throws FileSystemException and blocks mutation',
        () async {
      PendingSaleOperationStore.simulateSaveFailureForTesting = true;

      expect(
        () async => await PendingSaleOperationStore.instance.recordSaleInFlight(
          operationId: 's4_fail_op_$runTimestamp',
          businessId: targetBizId,
          subtotalMinor: 10000,
          discountMinor: 0,
          taxMinor: 0,
          totalMinor: 10000,
          items: [],
          payments: [],
        ),
        throwsA(isA<FileSystemException>()),
      );

      PendingSaleOperationStore.simulateSaveFailureForTesting = false;
    });

    test('5.2 Primary file corruption recovers from .bak file', () async {
      // 1. Write valid operation
      final validOpId = 's4_bak_test_op_$runTimestamp';
      await PendingSaleOperationStore.instance.recordSaleInFlight(
        operationId: validOpId,
        businessId: targetBizId,
        subtotalMinor: 20000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 20000,
        items: [],
        payments: [],
      );

      // Verify file and bak exist
      final file = File(isolatedStoragePath);
      final bakFile = File('$isolatedStoragePath.bak');
      expect(file.existsSync(), isTrue);

      // Trigger second write so bak is created from first valid write
      await PendingSaleOperationStore.instance.recordReturnInFlight(
        operationId: 's4_bak_ret_op_$runTimestamp',
        businessId: targetBizId,
        saleId: 'sale-fake-123',
        items: [],
        reason: 'Test',
      );
      expect(bakFile.existsSync(), isTrue);

      // 2. Corrupt primary file
      file.writeAsStringSync('{ INVALID JSON CORRUPTED DATA !!!');

      // 3. Reset in-memory cache and reload
      PendingSaleOperationStore.resetInMemoryCacheForTesting();

      final reloadedOp =
          PendingSaleOperationStore.instance.getSaleOperation(validOpId);
      expect(reloadedOp, isNotNull);
      expect(PendingSaleOperationStore.instance.recoveredFromBackup, isTrue);
      expect(PendingSaleOperationStore.instance.hasCorruption, isTrue);
    });

    test('5.3 Corrupted primary and corrupted backup fail closed', () async {
      final file = File(isolatedStoragePath);
      final bakFile = File('$isolatedStoragePath.bak');
      file.writeAsStringSync('{ CORRUPT 1 }');
      bakFile.writeAsStringSync('{ CORRUPT 2 }');

      PendingSaleOperationStore.resetInMemoryCacheForTesting();

      // Trigger load
      PendingSaleOperationStore.instance.getAllSaleOperations();
      expect(
          PendingSaleOperationStore.instance.hasFatalStorageCorruption, isTrue);

      // Attempting to save now must fail closed to protect data
      expect(
        () async => await PendingSaleOperationStore.instance.recordSaleInFlight(
          operationId: 's4_fail_closed_op_$runTimestamp',
          businessId: targetBizId,
          subtotalMinor: 10000,
          discountMinor: 0,
          taxMinor: 0,
          totalMinor: 10000,
          items: [],
          payments: [],
        ),
        throwsA(isA<FileSystemException>()),
      );
    });
  });

  group('CHECK 6 — MULTIPLE PENDING OPERATIONS COEXISTENCE', () {
    test(
        '6.1 Sale A, Sale B, and Return C coexist simultaneously on disk without corruption',
        () async {
      // Clear isolated storage for clean test
      PendingSaleOperationStore.clearForTesting();

      final opSaleA = 's4_multi_sale_a_$runTimestamp';
      final opSaleB = 's4_multi_sale_b_$runTimestamp';
      final opReturnC = 's4_multi_ret_c_$runTimestamp';

      // 1. Record Sale A
      await PendingSaleOperationStore.instance.recordSaleInFlight(
        operationId: opSaleA,
        businessId: targetBizId,
        subtotalMinor: 100000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 100000,
        items: [
          {'sku': 'SKU-A', 'quantity': 1}
        ],
        payments: [
          {'method': 'cash', 'amount_minor': 100000}
        ],
      );

      // 2. Record Sale B
      await PendingSaleOperationStore.instance.recordSaleInFlight(
        operationId: opSaleB,
        businessId: targetBizId,
        subtotalMinor: 200000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 200000,
        items: [
          {'sku': 'SKU-B', 'quantity': 2}
        ],
        payments: [
          {'method': 'card', 'amount_minor': 200000}
        ],
      );

      // 3. Record Return C
      await PendingSaleOperationStore.instance.recordReturnInFlight(
        operationId: opReturnC,
        businessId: targetBizId,
        saleId: 'sale-multi-test',
        items: [
          {'variant_id': 'var-c', 'quantity': 1}
        ],
        reason: 'Defective item',
      );

      // Verify all 3 in memory
      expect(PendingSaleOperationStore.instance.getAllSaleOperations().length,
          equals(2));
      expect(PendingSaleOperationStore.instance.getAllReturnOperations().length,
          equals(1));

      // 4. Simulate process restart
      PendingSaleOperationStore.resetInMemoryCacheForTesting();

      // All 3 reloaded from disk with unique identities and payloads
      final reloadedSaleA =
          PendingSaleOperationStore.instance.getSaleOperation(opSaleA);
      final reloadedSaleB =
          PendingSaleOperationStore.instance.getSaleOperation(opSaleB);
      final reloadedReturnC =
          PendingSaleOperationStore.instance.getReturnOperation(opReturnC);

      expect(reloadedSaleA, isNotNull);
      expect(reloadedSaleA!.totalMinor, equals(100000));
      expect(reloadedSaleA.status, equals('outcome_uncertain'));

      expect(reloadedSaleB, isNotNull);
      expect(reloadedSaleB!.totalMinor, equals(200000));
      expect(reloadedSaleB.status, equals('outcome_uncertain'));

      expect(reloadedReturnC, isNotNull);
      expect(reloadedReturnC!.saleId, equals('sale-multi-test'));
      expect(reloadedReturnC.status, equals('outcome_uncertain'));

      // 5. Resolving Sale A does not erase Sale B or Return C
      await PendingSaleOperationStore.instance.markSaleResolved(
        opSaleA,
        serverSaleId: 'sale-a-confirmed',
      );

      expect(
          PendingSaleOperationStore.instance
              .getSaleOperation(opSaleA)!
              .isConfirmed,
          isTrue);
      expect(
          PendingSaleOperationStore.instance
              .getSaleOperation(opSaleB)!
              .isUnresolved,
          isTrue);
      expect(
          PendingSaleOperationStore.instance
              .getReturnOperation(opReturnC)!
              .isUnresolved,
          isTrue);

      // 6. Resolving Return C does not corrupt Sale B
      await PendingSaleOperationStore.instance.markReturnResolved(
        opReturnC,
        serverReturnId: 'return-c-confirmed',
      );

      expect(
          PendingSaleOperationStore.instance
              .getReturnOperation(opReturnC)!
              .isConfirmed,
          isTrue);
      expect(
          PendingSaleOperationStore.instance
              .getSaleOperation(opSaleB)!
              .isUnresolved,
          isTrue);
    });

    test(
        '6.2 Concurrent store updates via Future.wait cannot silently lose an entry',
        () async {
      PendingSaleOperationStore.clearForTesting();

      final futures = <Future<void>>[];
      for (int i = 0; i < 5; i++) {
        futures.add(
          PendingSaleOperationStore.instance.recordSaleInFlight(
            operationId: 's4_concurrent_sale_${i}_$runTimestamp',
            businessId: targetBizId,
            subtotalMinor: (i + 1) * 10000,
            discountMinor: 0,
            taxMinor: 0,
            totalMinor: (i + 1) * 10000,
            items: [
              {'sku': 'SKU-$i', 'quantity': 1}
            ],
            payments: [
              {'method': 'cash', 'amount_minor': (i + 1) * 10000}
            ],
          ),
        );
      }

      await Future.wait(futures);

      // Verify in memory
      expect(PendingSaleOperationStore.instance.getAllSaleOperations().length,
          equals(5));

      // Reload from disk to verify all 5 were written without corruption
      PendingSaleOperationStore.resetInMemoryCacheForTesting();
      final reloaded =
          PendingSaleOperationStore.instance.getAllSaleOperations();
      expect(reloaded.length, equals(5));
      for (int i = 0; i < 5; i++) {
        expect(
          reloaded.any(
            (s) => s.operationId == 's4_concurrent_sale_${i}_$runTimestamp',
          ),
          isTrue,
        );
      }
    });
  });

  group('CHECK 7 — TENANT, USER & LOCATION ISOLATION', () {
    test(
        '7.1 Unresolved operations strictly filter by business, user, and location',
        () async {
      PendingSaleOperationStore.clearForTesting();

      final bizALoc1 = 's4_iso_bizA_loc1_$runTimestamp';
      final bizALoc2 = 's4_iso_bizA_loc2_$runTimestamp';
      final bizBLoc1 = 's4_iso_bizB_loc1_$runTimestamp';

      await PendingSaleOperationStore.instance.recordSaleInFlight(
        operationId: bizALoc1,
        businessId: targetBizId,
        userId: 'user-1',
        locationId: 'loc-1',
        subtotalMinor: 1000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 1000,
        items: [],
        payments: [],
      );

      await PendingSaleOperationStore.instance.recordSaleInFlight(
        operationId: bizALoc2,
        businessId: targetBizId,
        userId: 'user-1',
        locationId: 'loc-2',
        subtotalMinor: 2000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 2000,
        items: [],
        payments: [],
      );

      await PendingSaleOperationStore.instance.recordSaleInFlight(
        operationId: bizBLoc1,
        businessId: rivalBizId,
        userId: 'user-1',
        locationId: 'loc-1',
        subtotalMinor: 3000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 3000,
        items: [],
        payments: [],
      );

      // Business isolation: Business B operations never appear for Business A
      final bizAOps = PendingSaleOperationStore.instance
          .getUnresolvedSales(businessId: targetBizId);
      expect(bizAOps.length, equals(2));
      expect(bizAOps.any((o) => o.operationId == bizBLoc1), isFalse);

      // Location isolation
      final bizALoc1Ops = PendingSaleOperationStore.instance
          .getUnresolvedSales(businessId: targetBizId, locationId: 'loc-1');
      expect(bizALoc1Ops.length, equals(1));
      expect(bizALoc1Ops.first.operationId, equals(bizALoc1));

      // User isolation
      final otherUserOps = PendingSaleOperationStore.instance
          .getUnresolvedSales(businessId: targetBizId, userId: 'user-2');
      expect(otherUserOps, isEmpty);
    });
  });

  group('CHECK 8 — PROTECTED PILOT BUSINESS INVARIANTS SAFETY', () {
    test(
        '8.1 Pilot business records remain 100% UNCHANGED after all stage 4 tests',
        () async {
      expect(await queryPostgresPilotLedgerCount(), equals(47));
      expect(await queryPostgresPilotPoCount(), equals(22));
      expect(await queryPostgresPilotSupplierCount(), equals(1));
      expect(await queryPostgresPilotSalesCount(), equals(1));
      expect(await queryPostgresPilotCustomersCount(), equals(1));
      expect(await queryPostgresPilotReturnsCount(), equals(1));
    });
  });
}
