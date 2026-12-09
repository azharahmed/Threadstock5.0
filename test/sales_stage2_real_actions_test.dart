@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages, avoid_print
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/customer.dart';
import 'package:threadstock/features/sales/presentation/active_sale_session.dart';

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

  late SupabaseClient client;
  final salesRepo = SalesRepository.instance;
  final inventoryRepo = InventoryRepository();
  final productRepo = ProductRepository();

  final runTimestamp = DateTime.now().millisecondsSinceEpoch;

  late Product singleItemProduct;
  late ProductVariant singleItemVariant;

  late Product multiItemProductA;
  late ProductVariant multiItemVariantA;
  late Product multiItemProductB;
  late ProductVariant multiItemVariantB;

  late Product nonTrackedProduct;
  late ProductVariant nonTrackedVariant;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppEnvironment.initializeSupabase();
    client = Supabase.instance.client;

    if (AuthService.instance.isAuthenticated) {
      await AuthService.instance.signOut();
    }
    await AuthService.instance.signInWithPassword(
      email: authorizedOwnerEmail,
      password: authorizedOwnerPassword,
    );
    await Future.delayed(const Duration(seconds: 3));

    CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);
    CurrentBusinessService.instance.setSelectedLocation(locAtelierId);
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);

    // 1. Create run-owned single item product (20 units opening stock)
    singleItemProduct = await productRepo.publishProduct(
      businessId: targetBizId,
      name: 'Stage2 Wool Poncho $runTimestamp',
      brandId: brandId,
      categoryId: categoryId,
      supplierId: supplierId,
      taxCategory: 'Standard (18%)',
      costPriceCents: 50000,
      retailPriceCents: 150000, // ₹1,500.00
      sku: 'SKU-S2-PONCHO-$runTimestamp',
      trackStockLevels: true,
      locationId: locAtelierId,
      openingStock: 20,
    );
    final variants1 = await productRepo.getProductVariants(singleItemProduct.id);
    singleItemVariant = variants1.first;

    // 2. Create run-owned multi-item products:
    // Item A: 15 units opening stock @ ₹2,000.00
    multiItemProductA = await productRepo.publishProduct(
      businessId: targetBizId,
      name: 'Stage2 Silk Blouse $runTimestamp',
      brandId: brandId,
      categoryId: categoryId,
      supplierId: supplierId,
      taxCategory: 'Standard (18%)',
      costPriceCents: 80000,
      retailPriceCents: 200000,
      sku: 'SKU-S2-BLOUSE-$runTimestamp',
      trackStockLevels: true,
      locationId: locAtelierId,
      openingStock: 15,
    );
    final variantsA = await productRepo.getProductVariants(multiItemProductA.id);
    multiItemVariantA = variantsA.first;

    // Item B: 10 units opening stock @ ₹3,000.00
    multiItemProductB = await productRepo.publishProduct(
      businessId: targetBizId,
      name: 'Stage2 Velvet Skirt $runTimestamp',
      brandId: brandId,
      categoryId: categoryId,
      supplierId: supplierId,
      taxCategory: 'Standard (18%)',
      costPriceCents: 120000,
      retailPriceCents: 300000,
      sku: 'SKU-S2-SKIRT-$runTimestamp',
      trackStockLevels: true,
      locationId: locAtelierId,
      openingStock: 10,
    );
    final variantsB = await productRepo.getProductVariants(multiItemProductB.id);
    multiItemVariantB = variantsB.first;

    // 3. Create non-tracked product
    nonTrackedProduct = await productRepo.publishProduct(
      businessId: targetBizId,
      name: 'Stage2 Custom Alteration $runTimestamp',
      brandId: brandId,
      categoryId: categoryId,
      supplierId: supplierId,
      taxCategory: 'Standard (18%)',
      costPriceCents: 10000,
      retailPriceCents: 50000,
      sku: 'SKU-S2-ALTER-$runTimestamp',
      trackStockLevels: false,
      locationId: locAtelierId,
      openingStock: 0,
    );
    final variantsNT = await productRepo.getProductVariants(nonTrackedProduct.id);
    nonTrackedVariant = variantsNT.first;
  });

  tearDownAll(() async {
    ActiveSaleSession.instance.clear();
    if (AuthService.instance.isAuthenticated) {
      await AuthService.instance.signOut();
    }
  });

  group('CHECK 1 — PRE-FLIGHT PILOT INVARIANTS SAFETY', () {
    test('Protected pilot business records remain strictly pristine', () async {
      final ledgerRows = await client
          .from('inventory_ledger')
          .select('id')
          .eq('business_id', pilotBizId);
      expect(ledgerRows.length, equals(47), reason: 'Pilot ledger must remain exactly 47 rows');

      final poRows = await client
          .from('purchase_orders')
          .select('id')
          .eq('business_id', pilotBizId);
      expect(poRows.length, equals(22), reason: 'Pilot purchase orders must remain exactly 22 rows');

      final supRows = await client
          .from('suppliers')
          .select('id')
          .eq('business_id', pilotBizId);
      expect(supRows.length, equals(1), reason: 'Pilot suppliers must remain exactly 1 row');

      final saleRows = await client
          .from('sales')
          .select('id')
          .eq('business_id', pilotBizId);
      expect(saleRows.length, equals(1), reason: 'Pilot sales must remain exactly 1 row');

      final custRows = await client
          .from('customers')
          .select('id')
          .eq('business_id', pilotBizId);
      expect(custRows.length, equals(1), reason: 'Pilot customers must remain exactly 1 row');

      final retRows = await client
          .from('sale_returns')
          .select('id')
          .eq('business_id', pilotBizId);
      expect(retRows.length, equals(1), reason: 'Pilot returns must remain exactly 1 row');
    });
  });

  group('CHECK 2 — CUSTOMER CREATION, EDITING & SEARCH', () {
    late Customer createdCustomer;
    final uniqueEmail = 'elena_$runTimestamp@atelier.example';
    final uniquePhone = '+9198${runTimestamp.toString().substring(runTimestamp.toString().length - 8)}';
    final phoneSearchDigits = uniquePhone.replaceAll(RegExp(r'\D'), '');

    test('Create Customer persists trimmed data in PostgreSQL', () async {
      final cust = await salesRepo.createCustomer(
        businessId: targetBizId,
        name: '  Elena Rostova  ',
        phone: '  $uniquePhone  ',
        email: '  $uniqueEmail  ',
      );

      expect(cust, isNotNull);
      expect(cust!.name, equals('Elena Rostova'));
      expect(cust.phone, equals(uniquePhone));
      expect(cust.email, equals(uniqueEmail.toLowerCase()));
      expect(cust.businessId, equals(targetBizId));

      createdCustomer = cust;

      // Verify row exists in PostgreSQL
      final dbRow = await client
          .from('customers')
          .select()
          .eq('id', createdCustomer.id)
          .single();
      expect(dbRow['name'], equals('Elena Rostova'));
      expect(dbRow['email'], equals(uniqueEmail.toLowerCase()));
    });

    test('Duplicate-contact detection via findDuplicateCustomer', () async {
      final dup = await salesRepo.findDuplicateCustomer(
        businessId: targetBizId,
        email: uniqueEmail.toLowerCase(),
      );
      expect(dup, isNotNull);
      expect(dup!.id, equals(createdCustomer.id));
    });

    test('Customer Search by name and phone digits', () async {
      final resultsByName = await salesRepo.searchCustomers(
        businessId: targetBizId,
        query: 'Elena',
      );
      expect(resultsByName.any((c) => c.id == createdCustomer.id), isTrue);

      final resultsByPhone = await salesRepo.searchCustomers(
        businessId: targetBizId,
        query: phoneSearchDigits,
      );
      expect(resultsByPhone.any((c) => c.id == createdCustomer.id), isTrue);
    });

    test('Customer Required-field validation: empty name rejected', () async {
      final invalid = await salesRepo.createCustomer(
        businessId: targetBizId,
        name: '   ',
        phone: '+919999999999',
      );
      expect(invalid, isNull);
    });

    test('Customer Multi-Tenancy: rival business customer never leaked', () async {
      final rivalCusts = await salesRepo.getCustomers(businessId: targetBizId);
      expect(rivalCusts.any((c) => c.businessId != targetBizId), isFalse);
    });
  });

  group('CHECK 3 — POS CART ACTIONS DO NOT MUTATE INVENTORY', () {
    test('Adding and removing items from cart never alters inventory balances or ledger', () async {
      final balBefore = await inventoryRepo.getVariantBalances(
        variantId: singleItemVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final initialAvailable = balBefore['available'] as int;

      final ledgerCountBefore = (await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', singleItemVariant.id)).length;

      // Simulate POS active cart actions
      ActiveSaleSession.instance.clear();
      ActiveSaleSession.instance.save(
        lines: [
          ActiveCartLine(
            productId: singleItemProduct.id,
            variantId: singleItemVariant.id,
            sku: singleItemVariant.sku,
            title: singleItemProduct.name,
            variantSubtitle: 'M',
            unitPriceMinor: singleItemVariant.retailPriceCents,
            quantity: 5,
            stockCount: initialAvailable,
          ),
        ],
      );
      expect(ActiveSaleSession.instance.lines.length, equals(1));
      expect(ActiveSaleSession.instance.lines.first.quantity, equals(5));

      // Increment quantity
      ActiveSaleSession.instance.save(
        lines: [
          ActiveCartLine(
            productId: singleItemProduct.id,
            variantId: singleItemVariant.id,
            sku: singleItemVariant.sku,
            title: singleItemProduct.name,
            variantSubtitle: 'M',
            unitPriceMinor: singleItemVariant.retailPriceCents,
            quantity: 8,
            stockCount: initialAvailable,
          ),
        ],
      );
      expect(ActiveSaleSession.instance.lines.first.quantity, equals(8));

      // Decrement quantity
      ActiveSaleSession.instance.save(
        lines: [
          ActiveCartLine(
            productId: singleItemProduct.id,
            variantId: singleItemVariant.id,
            sku: singleItemVariant.sku,
            title: singleItemProduct.name,
            variantSubtitle: 'M',
            unitPriceMinor: singleItemVariant.retailPriceCents,
            quantity: 2,
            stockCount: initialAvailable,
          ),
        ],
      );
      expect(ActiveSaleSession.instance.lines.first.quantity, equals(2));

      // Clear cart
      ActiveSaleSession.instance.clear();
      expect(ActiveSaleSession.instance.lines.isEmpty, isTrue);

      // Verify PostgreSQL state is 100% UNCHANGED
      final balAfter = await inventoryRepo.getVariantBalances(
        variantId: singleItemVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balAfter['available'], equals(initialAvailable),
          reason: 'Cart interactions must NEVER mutate inventory balance');

      final ledgerCountAfter = (await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', singleItemVariant.id)).length;
      expect(ledgerCountAfter, equals(ledgerCountBefore),
          reason: 'Cart interactions must NEVER insert ledger entries');
    });
  });

  group('CHECK 4 — AUTHORITATIVE QUOTE CALCULATION (quote_sale_tax_and_total)', () {
    test('Quote single item with zero discount computes exact unregistered 0% GST contract', () async {
      final quoteRes = await salesRepo.quoteSaleTaxAndTotal(
        businessId: targetBizId,
        items: [
          {
            'product_id': singleItemProduct.id,
            'variant_id': singleItemVariant.id,
            'quantity': 2,
            'unit_price_minor': 150000,
            'tax_category_snapshot': 'Standard (18%)',
          }
        ],
        discountType: 'none',
        discountRate: 0,
      );

      expect(quoteRes.success, isTrue);
      final quote = quoteRes.quote!;
      expect(quote.subtotalMinor, equals(300000)); // 2 * 150,000 = 300,000
      expect(quote.discountMinor, equals(0));
      expect(quote.taxableAmountMinor, equals(300000));
      // Unregistered business contract (gst_registered = false -> 0% GST)
      expect(quote.taxMinor, equals(0));
      expect(quote.totalMinor, equals(300000));
    });

    test('Quote multiple items with 10% percentage discount computes exact pro-rata minor units', () async {
      final quoteRes = await salesRepo.quoteSaleTaxAndTotal(
        businessId: targetBizId,
        items: [
          {
            'product_id': multiItemProductA.id,
            'variant_id': multiItemVariantA.id,
            'quantity': 2,
            'unit_price_minor': 200000, // Subtotal A: 400,000
            'tax_category_snapshot': 'Standard (18%)',
          },
          {
            'product_id': multiItemProductB.id,
            'variant_id': multiItemVariantB.id,
            'quantity': 1,
            'unit_price_minor': 300000, // Subtotal B: 300,000
            'tax_category_snapshot': 'Standard (18%)',
          }
        ],
        discountType: 'percentage',
        discountRate: 10.0,
      );

      expect(quoteRes.success, isTrue);
      final quote = quoteRes.quote!;
      expect(quote.subtotalMinor, equals(700000)); // 400,000 + 300,000 = 700,000
      expect(quote.discountMinor, equals(70000));  // 10% of 700,000 = 70,000
      expect(quote.taxableAmountMinor, equals(630000)); // 700,000 - 70,000 = 630,000
      // Unregistered business contract (0% tax)
      expect(quote.taxMinor, equals(0));
      expect(quote.totalMinor, equals(630000));
    });
  });

  group('CHECK 5 — FIRST SUCCESSFUL SALE: LIVE POSTGRESQL MUTATION', () {
    late String saleId;
    late String saleNumber;
    final saleIdempotencyKey = 'sale_s2_${runTimestamp}_001';

    test('Execute valid single-item sale: 20 units -> 17 units, exactly 1 ledger event', () async {
      // 1. Check initial available balance = 20
      final balBefore = await inventoryRepo.getVariantBalances(
        variantId: singleItemVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balBefore['available'], equals(20));

      final ledgerCountBefore = (await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', singleItemVariant.id)).length;

      // 2. Obtain authoritative quote for 3 units
      final quoteRes = await salesRepo.quoteSaleTaxAndTotal(
        businessId: targetBizId,
        items: [
          {
            'product_id': singleItemProduct.id,
            'variant_id': singleItemVariant.id,
            'quantity': 3,
            'unit_price_minor': singleItemVariant.retailPriceCents,
            'tax_category_snapshot': 'Standard (18%)',
          }
        ],
      );
      expect(quoteRes.success, isTrue);
      final q = quoteRes.quote!;
      expect(q.subtotalMinor, equals(450000)); // 3 * 150000 = 450000
      expect(q.taxMinor, equals(0));            // Unregistered 0% tax
      expect(q.totalMinor, equals(450000));

      // 3. Complete sale with local Cash tender
      final result = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        customerName: 'Guest Checkout',
        subtotal: q.subtotalMinor / 100.0,
        discount: 0,
        tax: q.taxMinor / 100.0,
        total: q.totalMinor / 100.0,
        currencyCode: 'INR',
        idempotencyKey: saleIdempotencyKey,
        items: [
          {
            'product_id': singleItemProduct.id,
            'variant_id': singleItemVariant.id,
            'quantity': 3,
            'unit_price_minor': singleItemVariant.retailPriceCents,
            'sku_snapshot': singleItemVariant.sku,
            'product_name_snapshot': singleItemProduct.name,
            'tax_category_snapshot': 'Standard (18%)',
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': q.totalMinor,
            'processing_type': 'recorded',
          }
        ],
      );

      expect(result.success, isTrue);
      expect(result.sale, isNotNull);
      saleId = result.sale!.id;
      saleNumber = result.sale!.saleNumber;
      expect(saleNumber, startsWith('TS-'));
      expect(result.sale!.status, equals('completed'));
      expect(result.sale!.totalMinor, equals(450000));

      // 4. Verify PostgreSQL sales header
      final saleRow = await client
          .from('sales')
          .select()
          .eq('id', saleId)
          .single();
      expect(saleRow['status'], equals('completed'));
      expect(saleRow['total_minor'], equals(450000));
      expect(saleRow['business_id'], equals(targetBizId));
      expect(saleRow['location_id'], equals(locAtelierId));
      expect(saleRow['idempotency_key'], equals(saleIdempotencyKey));

      // 5. Verify PostgreSQL sale_items
      final itemRows = await client
          .from('sale_items')
          .select()
          .eq('sale_id', saleId);
      expect(itemRows.length, equals(1));
      expect(itemRows.first['quantity'], equals(3));
      expect(itemRows.first['variant_id'], equals(singleItemVariant.id));
      expect(itemRows.first['unit_price_minor'], equals(150000));

      // 6. Verify PostgreSQL sale_payments
      final payRows = await client
          .from('sale_payments')
          .select()
          .eq('sale_id', saleId);
      expect(payRows.length, equals(1));
      expect(payRows.first['payment_method'], equals('cash'));
      expect(payRows.first['amount_minor'], equals(450000));
      expect(payRows.first['status'], equals('completed'));

      // 7. Verify inventory balance decremented from 20 to 17
      final balAfter = await inventoryRepo.getVariantBalances(
        variantId: singleItemVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balAfter['available'], equals(17));

      final directBalRow = await client
          .from('inventory_balances')
          .select('available_qty, committed_qty, damaged_qty')
          .eq('variant_id', singleItemVariant.id)
          .eq('location_id', locAtelierId)
          .single();
      expect(directBalRow['available_qty'], equals(17));
      expect(directBalRow['committed_qty'], equals(0));
      expect(directBalRow['damaged_qty'], equals(0));

      // 8. Verify exactly ONE immutable ledger entry with event_type = 'sale'
      final ledgerRows = await client
          .from('inventory_ledger')
          .select()
          .eq('reference_id', saleId)
          .eq('reference_type', 'sale');
      expect(ledgerRows.length, equals(1));
      final l = ledgerRows.first;
      expect(l['event_type'], equals('sale'));
      expect(l['quantity_delta'], equals(-3));
      expect(l['available_delta'], equals(-3));
      expect(l['variant_id'], equals(singleItemVariant.id));
      expect(l['location_id'], equals(locAtelierId));

      final ledgerCountAfter = (await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', singleItemVariant.id)).length;
      expect(ledgerCountAfter, equals(ledgerCountBefore + 1));
    });

    test('Sale Idempotency Replay returns original completed sale without duplicate stock deduction', () async {
      // Re-submit exact same idempotency key
      final replayResult = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotal: 4500.0,
        discount: 0,
        tax: 0.0,
        total: 4500.0,
        currencyCode: 'INR',
        idempotencyKey: saleIdempotencyKey,
        items: [
          {
            'product_id': singleItemProduct.id,
            'variant_id': singleItemVariant.id,
            'quantity': 3,
            'unit_price_minor': singleItemVariant.retailPriceCents,
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 450000,
          }
        ],
      );

      expect(replayResult.success, isTrue);
      expect(replayResult.sale!.id, equals(saleId));
      expect(replayResult.sale!.saleNumber, equals(saleNumber));

      // Balance MUST still be 17 (NO duplicate deduction!)
      final bal = await inventoryRepo.getVariantBalances(
        variantId: singleItemVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(bal['available'], equals(17));
    });
  });

  group('CHECK 6 — MULTIPLE-ITEM SALE EXECUTION', () {
    test('Execute multi-item sale with proportional discounts and atomic multi-row stock deduction', () async {
      final balBeforeA = await inventoryRepo.getVariantBalances(
        variantId: multiItemVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balBeforeA['available'], equals(15));

      final balBeforeB = await inventoryRepo.getVariantBalances(
        variantId: multiItemVariantB.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balBeforeB['available'], equals(10));

      // Quote for 2 units A + 1 unit B with 10% discount
      final qRes = await salesRepo.quoteSaleTaxAndTotal(
        businessId: targetBizId,
        items: [
          {
            'product_id': multiItemProductA.id,
            'variant_id': multiItemVariantA.id,
            'quantity': 2,
            'unit_price_minor': 200000,
            'tax_category_snapshot': 'Standard (18%)',
          },
          {
            'product_id': multiItemProductB.id,
            'variant_id': multiItemVariantB.id,
            'quantity': 1,
            'unit_price_minor': 300000,
            'tax_category_snapshot': 'Standard (18%)',
          }
        ],
        discountType: 'percentage',
        discountRate: 10.0,
      );
      final q = qRes.quote!;

      final multiSaleKey = 'sale_s2_${runTimestamp}_multi';
      final res = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotal: q.subtotalMinor / 100.0,
        discount: q.discountMinor / 100.0,
        tax: q.taxMinor / 100.0,
        total: q.totalMinor / 100.0,
        currencyCode: 'INR',
        discountType: 'percentage',
        discountRate: 10.0,
        idempotencyKey: multiSaleKey,
        items: [
          {
            'product_id': multiItemProductA.id,
            'variant_id': multiItemVariantA.id,
            'quantity': 2,
            'unit_price_minor': 200000,
            'sku_snapshot': multiItemVariantA.sku,
            'product_name_snapshot': multiItemProductA.name,
            'tax_category_snapshot': 'Standard (18%)',
          },
          {
            'product_id': multiItemProductB.id,
            'variant_id': multiItemVariantB.id,
            'quantity': 1,
            'unit_price_minor': 300000,
            'sku_snapshot': multiItemVariantB.sku,
            'product_name_snapshot': multiItemProductB.name,
            'tax_category_snapshot': 'Standard (18%)',
          }
        ],
        payments: [
          {
            'payment_method': 'upi',
            'amount_minor': q.totalMinor,
            'processing_type': 'recorded',
          }
        ],
      );

      expect(res.success, isTrue);
      final saleId = res.sale!.id;

      // Check stock decrements: A: 15 -> 13, B: 10 -> 9
      final balAfterA = await inventoryRepo.getVariantBalances(
        variantId: multiItemVariantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balAfterA['available'], equals(13));

      final balAfterB = await inventoryRepo.getVariantBalances(
        variantId: multiItemVariantB.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balAfterB['available'], equals(9));

      // Verify exactly two distinct ledger events written for this sale
      final ledgerRows = await client
          .from('inventory_ledger')
          .select()
          .eq('reference_id', saleId)
          .eq('reference_type', 'sale');
      expect(ledgerRows.length, equals(2));
      expect(ledgerRows.any((l) => l['variant_id'] == multiItemVariantA.id && l['quantity_delta'] == -2), isTrue);
      expect(ledgerRows.any((l) => l['variant_id'] == multiItemVariantB.id && l['quantity_delta'] == -1), isTrue);
    });
  });

  group('CHECK 7 — INSUFFICIENT STOCK & ATOMIC ROLLBACK', () {
    test('Attempting to sell more stock than available fails with atomic rollback', () async {
      final balBefore = await inventoryRepo.getVariantBalances(
        variantId: singleItemVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      final currentAvailable = balBefore['available'] as int; // 17

      final ledgerCountBefore = (await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', singleItemVariant.id)).length;

      // Attempt to sell 99 units when only 17 available
      final overSaleKey = 'sale_s2_${runTimestamp}_oversell';
      final res = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotal: 99 * 1500.0,
        discount: 0,
        tax: 0,
        total: 99 * 1500.0,
        currencyCode: 'INR',
        idempotencyKey: overSaleKey,
        items: [
          {
            'product_id': singleItemProduct.id,
            'variant_id': singleItemVariant.id,
            'quantity': 99,
            'unit_price_minor': 150000,
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': (99 * 150000),
          }
        ],
      );

      expect(res.success, isFalse);
      expect(res.errorMessage, isNotEmpty);

      // Available stock must remain completely untouched (17)
      final balAfter = await inventoryRepo.getVariantBalances(
        variantId: singleItemVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balAfter['available'], equals(currentAvailable));

      // Zero ledger entries added
      final ledgerCountAfter = (await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', singleItemVariant.id)).length;
      expect(ledgerCountAfter, equals(ledgerCountBefore));
    });

    test('Non-tracked products complete sale without stock balance check', () async {
      final nonTrackedKey = 'sale_s2_${runTimestamp}_nontracked';
      final res = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotal: 500.0,
        discount: 0,
        tax: 0.0,
        total: 500.0,
        currencyCode: 'INR',
        idempotencyKey: nonTrackedKey,
        items: [
          {
            'product_id': nonTrackedProduct.id,
            'variant_id': nonTrackedVariant.id,
            'quantity': 1,
            'unit_price_minor': 50000,
            'sku_snapshot': nonTrackedVariant.sku,
            'product_name_snapshot': nonTrackedProduct.name,
            'tax_category_snapshot': 'Standard (18%)',
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 50000,
          }
        ],
      );

      expect(res.success, isTrue);
      expect(res.sale!.status, equals('completed'));

      // Non-tracked products do NOT emit stock ledger rows
      final ledgerRows = await client
          .from('inventory_ledger')
          .select()
          .eq('reference_id', res.sale!.id);
      expect(ledgerRows.isEmpty, isTrue);
    });
  });

  group('CHECK 8 — UNIFIED SPLIT PAYMENT VALIDATION', () {
    test('Split payment totaling exact amount succeeds with multiple sale_payments rows', () async {
      final splitKey = 'sale_s2_${runTimestamp}_split';
      final res = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotal: 3000.0,
        discount: 0,
        tax: 0.0,
        total: 3000.0,
        currencyCode: 'INR',
        idempotencyKey: splitKey,
        items: [
          {
            'product_id': singleItemProduct.id,
            'variant_id': singleItemVariant.id,
            'quantity': 2,
            'unit_price_minor': 150000,
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 200000, // ₹2,000.00
          },
          {
            'payment_method': 'upi',
            'amount_minor': 100000, // ₹1,000.00
          }
        ],
      );

      expect(res.success, isTrue);
      final saleId = res.sale!.id;

      final paymentRows = await client
          .from('sale_payments')
          .select()
          .eq('sale_id', saleId);
      expect(paymentRows.length, equals(2));
      expect(paymentRows.any((p) => p['payment_method'] == 'cash' && p['amount_minor'] == 200000), isTrue);
      expect(paymentRows.any((p) => p['payment_method'] == 'upi' && p['amount_minor'] == 100000), isTrue);
    });

    test('Payment mismatch (tender < total) rejected by complete_sale RPC', () async {
      final underKey = 'sale_s2_${runTimestamp}_underpaid';
      final res = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotal: 1500.0,
        discount: 0,
        tax: 0.0,
        total: 1500.0,
        currencyCode: 'INR',
        idempotencyKey: underKey,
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
            'amount_minor': 100000, // ₹1,000 tendered for ₹1,500 total -> Underpaid!
          }
        ],
      );

      expect(res.success, isFalse);
      expect(res.errorMessage, anyOf(contains('sale total changed'), contains('must equal the sale total'), contains('Payment')));
    });
  });

  group('CHECK 9 — CUSTOMER RETURNS: THREE-PATH RESTOCKING DISPOSITION', () {
    late String sourceSaleId;
    late String sourceLineId;
    late Product returnTestProduct;
    late ProductVariant returnTestVariant;

    setUpAll(() async {
      // Create a dedicated product with 10 units opening stock for returns testing
      returnTestProduct = await productRepo.publishProduct(
        businessId: targetBizId,
        name: 'Stage2 Return Test Coat $runTimestamp',
        brandId: brandId,
        categoryId: categoryId,
        supplierId: supplierId,
        taxCategory: 'Standard (18%)',
        costPriceCents: 100000,
        retailPriceCents: 250000, // ₹2,500.00
        sku: 'SKU-S2-RETURN-$runTimestamp',
        trackStockLevels: true,
        locationId: locAtelierId,
        openingStock: 10,
      );
      final vars = await productRepo.getProductVariants(returnTestProduct.id);
      returnTestVariant = vars.first;

      // Sell 3 units -> Available becomes 7
      final saleRes = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotal: 7500.0,
        discount: 0,
        tax: 0.0,
        total: 7500.0,
        currencyCode: 'INR',
        idempotencyKey: 'sale_return_source_$runTimestamp',
        items: [
          {
            'product_id': returnTestProduct.id,
            'variant_id': returnTestVariant.id,
            'quantity': 3,
            'unit_price_minor': 250000,
            'sku_snapshot': returnTestVariant.sku,
            'product_name_snapshot': returnTestProduct.name,
            'tax_category_snapshot': 'Standard (18%)',
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 750000,
          }
        ],
      );

      expect(saleRes.success, isTrue);
      sourceSaleId = saleRes.sale!.id;

      final items = await client
          .from('sale_items')
          .select('id')
          .eq('sale_id', sourceSaleId);
      sourceLineId = items.first['id'] as String;

      final bal = await inventoryRepo.getVariantBalances(
        variantId: returnTestVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(bal['available'], equals(7));
      expect(bal['damaged'], equals(0));
    });

    test('Path A: Return 1 unit with "available" disposition increments available_qty and emits return_restock ledger event', () async {
      final retKeyA = 'ret_s2_${runTimestamp}_pathA';
      final retRes = await salesRepo.processSaleReturn(
        businessId: targetBizId,
        saleId: sourceSaleId,
        reason: 'Customer requested size exchange',
        idempotencyKey: retKeyA,
        items: [
          {
            'sale_item_id': sourceLineId,
            'variant_id': returnTestVariant.id,
            'quantity': 1,
            'restock_condition': 'available',
          }
        ],
      );

      expect(retRes['success'], isTrue);
      final returnId = retRes['return_id'] as String;

      // Available stock increments from 7 to 8
      final balAfterA = await inventoryRepo.getVariantBalances(
        variantId: returnTestVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balAfterA['available'], equals(8));
      expect(balAfterA['damaged'], equals(0));

      // Verify ledger event 'return_restock'
      final ledgerRows = await client
          .from('inventory_ledger')
          .select()
          .eq('reference_id', returnId)
          .eq('event_type', 'return_restock');
      expect(ledgerRows.length, equals(1));
      expect(ledgerRows.first['available_delta'], equals(1));
      expect(ledgerRows.first['quantity_delta'], equals(1));
    });

    test('Path B: Return 1 unit with "damaged" disposition increments damaged_qty and emits return_damaged ledger event', () async {
      final retKeyB = 'ret_s2_${runTimestamp}_pathB';
      final retRes = await salesRepo.processSaleReturn(
        businessId: targetBizId,
        saleId: sourceSaleId,
        reason: 'Button missing on garment',
        idempotencyKey: retKeyB,
        items: [
          {
            'sale_item_id': sourceLineId,
            'variant_id': returnTestVariant.id,
            'quantity': 1,
            'restock_condition': 'damaged',
          }
        ],
      );

      expect(retRes['success'], isTrue);
      final returnId = retRes['return_id'] as String;

      // Available stock remains 8, damaged stock becomes 1
      final balAfterB = await inventoryRepo.getVariantBalances(
        variantId: returnTestVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balAfterB['available'], equals(8));
      expect(balAfterB['damaged'], equals(1));

      // Verify ledger event 'return_damaged'
      final ledgerRows = await client
          .from('inventory_ledger')
          .select()
          .eq('reference_id', returnId)
          .eq('event_type', 'return_damaged');
      expect(ledgerRows.length, equals(1));
      expect(ledgerRows.first['damaged_delta'], equals(1));
      expect(ledgerRows.first['available_delta'], equals(0));
    });

    test('Path C: Return 1 unit with "none" disposition records financial return without physical restock', () async {
      final retKeyC = 'ret_s2_${runTimestamp}_pathC';
      final retRes = await salesRepo.processSaleReturn(
        businessId: targetBizId,
        saleId: sourceSaleId,
        reason: 'Customer kept item with discount adjustment',
        idempotencyKey: retKeyC,
        items: [
          {
            'sale_item_id': sourceLineId,
            'variant_id': returnTestVariant.id,
            'quantity': 1,
            'restock_condition': 'none',
          }
        ],
      );

      expect(retRes['success'], isTrue);
      final returnId = retRes['return_id'] as String;

      // Available remains 8, damaged remains 1 (NO changes!)
      final balAfterC = await inventoryRepo.getVariantBalances(
        variantId: returnTestVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balAfterC['available'], equals(8));
      expect(balAfterC['damaged'], equals(1));

      // Zero inventory ledger rows written
      final ledgerRows = await client
          .from('inventory_ledger')
          .select()
          .eq('reference_id', returnId);
      expect(ledgerRows.isEmpty, isTrue);
    });

    test('Over-return protection: Attempting 4th return against 3-unit sale is strictly rejected', () async {
      // All 3 units have now been returned (1 via A, 1 via B, 1 via C).
      // Attempting to return even 1 more unit must be rejected!
      expect(
        () async => await salesRepo.processSaleReturn(
          businessId: targetBizId,
          saleId: sourceSaleId,
          reason: 'Excessive return attempt',
          items: [
            {
              'sale_item_id': sourceLineId,
              'variant_id': returnTestVariant.id,
              'quantity': 1,
              'restock_condition': 'available',
            }
          ],
        ),
        throwsA(anything),
      );
    });
  });

  group('CHECK 10 — MULTI-TENANCY & RBAC AUTHORIZATION BOUNDARIES', () {
    test('Attempting to complete sale on rival business is rejected with permission denied', () async {
      final res = await salesRepo.completeSale(
        businessId: rivalBizId,
        locationId: locAtelierId,
        subtotal: 1000.0,
        discount: 0,
        tax: 0.0,
        total: 1000.0,
        currencyCode: 'INR',
        items: [
          {
            'product_id': singleItemProduct.id,
            'variant_id': singleItemVariant.id,
            'quantity': 1,
            'unit_price_minor': 100000,
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 100000,
          }
        ],
      );

      expect(res.success, isFalse);
      expect(res.errorMessage, anyOf(contains('authorized'), contains('permission'), contains('Unable to process sale transaction')));
    });

    test('Attempting to complete sale without location is rejected immediately', () async {
      final res = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: null,
        subtotal: 1000.0,
        discount: 0,
        tax: 0,
        total: 1000.0,
        currencyCode: 'INR',
        items: [
          {
            'product_id': singleItemProduct.id,
            'variant_id': singleItemVariant.id,
            'quantity': 1,
            'unit_price_minor': 100000,
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 100000,
          }
        ],
      );

      expect(res.success, isFalse);
      expect(res.errorMessage, contains('Select a store location before completing this sale'));
    });
  });

  group('CHECK 11 — FINAL PILOT INVARIANTS SAFETY VERIFICATION', () {
    test('Protected pilot business baseline invariants remain 100% UNCHANGED after all stage 2 actions', () async {
      final ledgerRows = await client
          .from('inventory_ledger')
          .select('id')
          .eq('business_id', pilotBizId);
      expect(ledgerRows.length, equals(47), reason: 'Pilot ledger count must remain exactly 47');

      final poRows = await client
          .from('purchase_orders')
          .select('id')
          .eq('business_id', pilotBizId);
      expect(poRows.length, equals(22), reason: 'Pilot purchase orders must remain exactly 22');

      final supRows = await client
          .from('suppliers')
          .select('id')
          .eq('business_id', pilotBizId);
      expect(supRows.length, equals(1), reason: 'Pilot suppliers must remain exactly 1');

      final saleRows = await client
          .from('sales')
          .select('id')
          .eq('business_id', pilotBizId);
      expect(saleRows.length, equals(1), reason: 'Pilot sales must remain exactly 1');

      final custRows = await client
          .from('customers')
          .select('id')
          .eq('business_id', pilotBizId);
      expect(custRows.length, equals(1), reason: 'Pilot customers must remain exactly 1');

      final retRows = await client
          .from('sale_returns')
          .select('id')
          .eq('business_id', pilotBizId);
      expect(retRows.length, equals(1), reason: 'Pilot returns must remain exactly 1');
    });
  });
}
