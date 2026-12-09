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

  late SupabaseClient client;
  final salesRepo = SalesRepository.instance;
  final inventoryRepo = InventoryRepository();
  final productRepo = ProductRepository();

  final runTimestamp = DateTime.now().millisecondsSinceEpoch;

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
  });

  tearDownAll(() async {
    if (AuthService.instance.isAuthenticated) {
      await AuthService.instance.signOut();
    }
  });

  group('CHECK 1 — SIMULTANEOUS DUPLICATE CHECKOUT & FINANCIAL IDEMPOTENCY', () {
    late Product productA;
    late ProductVariant variantA;

    setUpAll(() async {
      productA = await productRepo.publishProduct(
        businessId: targetBizId,
        name: 'Stage2 Concurrency Coat $runTimestamp',
        brandId: brandId,
        categoryId: categoryId,
        supplierId: supplierId,
        taxCategory: 'Standard (18%)',
        costPriceCents: 100000,
        retailPriceCents: 200000, // ₹2,000.00
        sku: 'SKU-CONC-COAT-$runTimestamp',
        trackStockLevels: true,
        locationId: locAtelierId,
        openingStock: 20,
      );
      final vars = await productRepo.getProductVariants(productA.id);
      variantA = vars.first;
    });

    test('Scenario A: Two simultaneous identical checkout requests create exactly ONE sale and ONE stock deduction', () async {
      final sharedKey = 'sale_conc_dup_${runTimestamp}_001';

      // Verify opening stock = 20
      final balBefore = await inventoryRepo.getVariantBalances(
        variantId: variantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balBefore['available'], equals(20));

      final ledgerCountBefore = (await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', variantA.id)).length;

      // Launch 2 truly parallel checkout requests
      final results = await Future.wait([
        salesRepo.completeSale(
          businessId: targetBizId,
          locationId: locAtelierId,
          subtotal: 6000.0,
          discount: 0,
          tax: 0,
          total: 6000.0,
          currencyCode: 'INR',
          idempotencyKey: sharedKey,
          items: [
            {
              'product_id': productA.id,
              'variant_id': variantA.id,
              'quantity': 3,
              'unit_price_minor': 200000,
              'sku_snapshot': variantA.sku,
              'product_name_snapshot': productA.name,
              'tax_category_snapshot': 'Standard (18%)',
            }
          ],
          payments: [
            {
              'payment_method': 'cash',
              'amount_minor': 600000,
              'processing_type': 'recorded',
            }
          ],
        ),
        salesRepo.completeSale(
          businessId: targetBizId,
          locationId: locAtelierId,
          subtotal: 6000.0,
          discount: 0,
          tax: 0,
          total: 6000.0,
          currencyCode: 'INR',
          idempotencyKey: sharedKey,
          items: [
            {
              'product_id': productA.id,
              'variant_id': variantA.id,
              'quantity': 3,
              'unit_price_minor': 200000,
              'sku_snapshot': variantA.sku,
              'product_name_snapshot': productA.name,
              'tax_category_snapshot': 'Standard (18%)',
            }
          ],
          payments: [
            {
              'payment_method': 'cash',
              'amount_minor': 600000,
              'processing_type': 'recorded',
            }
          ],
        ),
      ]);

      // Both returned results must succeed and reference the EXACT SAME sale
      expect(results[0].success, isTrue);
      expect(results[1].success, isTrue);
      final saleIdA = results[0].sale!.id;
      final saleIdB = results[1].sale!.id;
      expect(saleIdA, equals(saleIdB), reason: 'Concurrent duplicate checkout must resolve to the identical sale ID');

      // Database verification: Exactly 1 sale header
      final saleRows = await client
          .from('sales')
          .select()
          .eq('business_id', targetBizId)
          .eq('idempotency_key', sharedKey);
      expect(saleRows.length, equals(1));

      // Exactly 1 set of items (1 line of 3 units)
      final itemRows = await client
          .from('sale_items')
          .select()
          .eq('sale_id', saleIdA);
      expect(itemRows.length, equals(1));
      expect(itemRows.first['quantity'], equals(3));

      // Exactly 1 payment row
      final paymentRows = await client
          .from('sale_payments')
          .select()
          .eq('sale_id', saleIdA);
      expect(paymentRows.length, equals(1));
      expect(paymentRows.first['amount_minor'], equals(600000));

      // Inventory decremented from 20 to 17 (NOT 14!)
      final balAfter = await inventoryRepo.getVariantBalances(
        variantId: variantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balAfter['available'], equals(17));

      // Exactly 1 ledger row emitted
      final ledgerRows = await client
          .from('inventory_ledger')
          .select()
          .eq('reference_id', saleIdA)
          .eq('reference_type', 'sale');
      expect(ledgerRows.length, equals(1));
      expect(ledgerRows.first['quantity_delta'], equals(-3));

      final ledgerCountAfter = (await client
          .from('inventory_ledger')
          .select('id')
          .eq('variant_id', variantA.id)).length;
      expect(ledgerCountAfter, equals(ledgerCountBefore + 1));
    });

    test('Scenario B: Conflicting material intent with reused idempotency key is rejected', () async {
      final sharedKey = 'sale_conc_dup_${runTimestamp}_001';

      // Re-use sharedKey from Scenario A, but with changed total (5 units @ ₹2,000 = ₹10,000)
      final conflictRes = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotal: 10000.0,
        discount: 0,
        tax: 0,
        total: 10000.0,
        currencyCode: 'INR',
        idempotencyKey: sharedKey,
        items: [
          {
            'product_id': productA.id,
            'variant_id': variantA.id,
            'quantity': 5,
            'unit_price_minor': 200000,
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 1000000,
          }
        ],
      );

      expect(conflictRes.success, isFalse);
      expect(conflictRes.errorMessage, contains('conflicting material intent'));

      // Stock must remain 17 (NO modification!)
      final bal = await inventoryRepo.getVariantBalances(
        variantId: variantA.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(bal['available'], equals(17));
    });

    test('Scenario C: Competing legitimate sales competing for limited stock serialize safely without overselling', () async {
      // Create a variant with only 3 units opening stock
      final limitedProduct = await productRepo.publishProduct(
        businessId: targetBizId,
        name: 'Stage2 Limited Scarf $runTimestamp',
        brandId: brandId,
        categoryId: categoryId,
        supplierId: supplierId,
        taxCategory: 'Standard (18%)',
        costPriceCents: 50000,
        retailPriceCents: 100000,
        sku: 'SKU-SCARF-LTD-$runTimestamp',
        trackStockLevels: true,
        locationId: locAtelierId,
        openingStock: 3,
      );
      final limitedVars = await productRepo.getProductVariants(limitedProduct.id);
      final limitedVariant = limitedVars.first;

      // Two distinct sales compete simultaneously for 2 units each (2 + 2 = 4 > 3 available)
      final keyX = 'sale_compete_${runTimestamp}_X';
      final keyY = 'sale_compete_${runTimestamp}_Y';

      final competingResults = await Future.wait([
        salesRepo.completeSale(
          businessId: targetBizId,
          locationId: locAtelierId,
          subtotal: 2000.0,
          discount: 0,
          tax: 0,
          total: 2000.0,
          currencyCode: 'INR',
          idempotencyKey: keyX,
          items: [
            {
              'product_id': limitedProduct.id,
              'variant_id': limitedVariant.id,
              'quantity': 2,
              'unit_price_minor': 100000,
              'sku_snapshot': limitedVariant.sku,
              'product_name_snapshot': limitedProduct.name,
              'tax_category_snapshot': 'Standard (18%)',
            }
          ],
          payments: [
            {
              'payment_method': 'cash',
              'amount_minor': 200000,
            }
          ],
        ),
        salesRepo.completeSale(
          businessId: targetBizId,
          locationId: locAtelierId,
          subtotal: 2000.0,
          discount: 0,
          tax: 0,
          total: 2000.0,
          currencyCode: 'INR',
          idempotencyKey: keyY,
          items: [
            {
              'product_id': limitedProduct.id,
              'variant_id': limitedVariant.id,
              'quantity': 2,
              'unit_price_minor': 100000,
              'sku_snapshot': limitedVariant.sku,
              'product_name_snapshot': limitedProduct.name,
              'tax_category_snapshot': 'Standard (18%)',
            }
          ],
          payments: [
            {
              'payment_method': 'cash',
              'amount_minor': 200000,
            }
          ],
        ),
      ]);

      // Exactly ONE sale must succeed, exactly ONE must fail
      final successes = competingResults.where((r) => r.success).toList();
      final failures = competingResults.where((r) => !r.success).toList();

      expect(successes.length, equals(1), reason: 'Only one competing sale can succeed when stock is insufficient for both');
      expect(failures.length, equals(1), reason: 'The competing sale exceeding remaining stock must be rejected');
      expect(failures.first.errorMessage, anyOf(contains('available'), contains('stock'), contains('Unable to process sale transaction')));

      // Final stock must be exactly 3 - 2 = 1 (NEVER negative!)
      final finalBal = await inventoryRepo.getVariantBalances(
        variantId: limitedVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(finalBal['available'], equals(1));

      // Verify the rejected sale has zero rows in PostgreSQL
      final winningKey = successes.first.sale!.idempotencyKey;
      final losingKey = winningKey == keyX ? keyY : keyX;

      final losingSaleRows = await client
          .from('sales')
          .select('id')
          .eq('business_id', targetBizId)
          .eq('idempotency_key', losingKey);
      expect(losingSaleRows.isEmpty, isTrue, reason: 'Failed sale request must leave ZERO database records');
    });
  });

  group('CHECK 2 — CONCURRENT CUSTOMER RETURNS & DUPLICATE-REFUND PREVENTION', () {
    late Product returnProduct;
    late ProductVariant returnVariant;
    late String sourceSaleId;
    late String sourceLineId;

    setUpAll(() async {
      returnProduct = await productRepo.publishProduct(
        businessId: targetBizId,
        name: 'Stage2 Concurrency Return Coat $runTimestamp',
        brandId: brandId,
        categoryId: categoryId,
        supplierId: supplierId,
        taxCategory: 'Standard (18%)',
        costPriceCents: 100000,
        retailPriceCents: 200000,
        sku: 'SKU-CONC-RET-$runTimestamp',
        trackStockLevels: true,
        locationId: locAtelierId,
        openingStock: 10,
      );
      final vars = await productRepo.getProductVariants(returnProduct.id);
      returnVariant = vars.first;

      // Sell 4 units -> Available becomes 6
      final saleRes = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotal: 8000.0,
        discount: 0,
        tax: 0,
        total: 8000.0,
        currencyCode: 'INR',
        idempotencyKey: 'sale_ret_source_closeout_$runTimestamp',
        items: [
          {
            'product_id': returnProduct.id,
            'variant_id': returnVariant.id,
            'quantity': 4,
            'unit_price_minor': 200000,
            'sku_snapshot': returnVariant.sku,
            'product_name_snapshot': returnProduct.name,
            'tax_category_snapshot': 'Standard (18%)',
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 800000,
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
        variantId: returnVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(bal['available'], equals(6));
    });

    test('Scenario A: Two simultaneous identical return requests create exactly ONE return and ONE restock', () async {
      final sharedReturnKey = 'ret_conc_dup_${runTimestamp}_001';

      // Launch 2 parallel identical return requests for 1 unit
      final returnResults = await Future.wait([
        salesRepo.processSaleReturn(
          businessId: targetBizId,
          saleId: sourceSaleId,
          reason: 'Customer return test',
          idempotencyKey: sharedReturnKey,
          items: [
            {
              'sale_item_id': sourceLineId,
              'variant_id': returnVariant.id,
              'quantity': 1,
              'restock_condition': 'available',
            }
          ],
        ),
        salesRepo.processSaleReturn(
          businessId: targetBizId,
          saleId: sourceSaleId,
          reason: 'Customer return test',
          idempotencyKey: sharedReturnKey,
          items: [
            {
              'sale_item_id': sourceLineId,
              'variant_id': returnVariant.id,
              'quantity': 1,
              'restock_condition': 'available',
            }
          ],
        ),
      ]);

      expect(returnResults[0]['success'], isTrue);
      expect(returnResults[1]['success'], isTrue);
      final returnIdA = returnResults[0]['return_id'] as String;
      final returnIdB = returnResults[1]['return_id'] as String;
      expect(returnIdA, equals(returnIdB), reason: 'Concurrent identical return requests must return the same return ID');

      // Database verification: Exactly 1 return row
      final returnRows = await client
          .from('sale_returns')
          .select()
          .eq('business_id', targetBizId)
          .eq('idempotency_key', sharedReturnKey);
      expect(returnRows.length, equals(1));

      // Available stock incremented from 6 to 7 (NOT 8!)
      final balAfter = await inventoryRepo.getVariantBalances(
        variantId: returnVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balAfter['available'], equals(7));

      // Exactly 1 return_restock ledger entry
      final ledgerRows = await client
          .from('inventory_ledger')
          .select()
          .eq('reference_id', returnIdA)
          .eq('event_type', 'return_restock');
      expect(ledgerRows.length, equals(1));
      expect(ledgerRows.first['available_delta'], equals(1));
    });

    test('Scenario B: Competing independent returns exceeding remaining returnable quantity are rejected safely', () async {
      // Original sold: 4 units. Returned so far: 1 unit. Remaining returnable: 3 units.
      // Two independent concurrent returns attempt to return 2 units each (2 + 2 = 4 > 3 remaining)
      final retKeyX = 'ret_compete_${runTimestamp}_X';
      final retKeyY = 'ret_compete_${runTimestamp}_Y';

      final futures = [
        salesRepo.processSaleReturn(
          businessId: targetBizId,
          saleId: sourceSaleId,
          reason: 'Competing return X',
          idempotencyKey: retKeyX,
          items: [
            {
              'sale_item_id': sourceLineId,
              'variant_id': returnVariant.id,
              'quantity': 2,
              'restock_condition': 'available',
            }
          ],
        ).then((r) => {'success': true, 'key': retKeyX, 'data': r}).catchError((e) => {'success': false, 'key': retKeyX, 'error': e.toString()}),
        salesRepo.processSaleReturn(
          businessId: targetBizId,
          saleId: sourceSaleId,
          reason: 'Competing return Y',
          idempotencyKey: retKeyY,
          items: [
            {
              'sale_item_id': sourceLineId,
              'variant_id': returnVariant.id,
              'quantity': 2,
              'restock_condition': 'available',
            }
          ],
        ).then((r) => {'success': true, 'key': retKeyY, 'data': r}).catchError((e) => {'success': false, 'key': retKeyY, 'error': e.toString()}),
      ];

      final outcomes = await Future.wait(futures);

      final successes = outcomes.where((o) => o['success'] == true).toList();
      final failures = outcomes.where((o) => o['success'] == false).toList();

      expect(successes.length, equals(1), reason: 'Only one return can succeed when requested quantity exceeds remaining returnable units');
      expect(failures.length, equals(1), reason: 'Excess return must be rejected');
      expect(failures.first['error'], contains('Return quantity exceeds remaining returnable quantity'));

      // Total returned units = 1 (from Scenario A) + 2 (from winning return) = 3 units.
      // Stock incremented from 7 to 9 (NOT 11!)
      final balAfter = await inventoryRepo.getVariantBalances(
        variantId: returnVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balAfter['available'], equals(9));
    });

    test('Scenario C: Reusing return idempotency key with changed intent raises deterministic conflict', () async {
      final sharedReturnKey = 'ret_conc_dup_${runTimestamp}_001';

      // Re-use sharedReturnKey from Scenario A, but with changed reason or quantity
      expect(
        () async => await salesRepo.processSaleReturn(
          businessId: targetBizId,
          saleId: sourceSaleId,
          reason: 'Changed reason with same key',
          idempotencyKey: sharedReturnKey,
          items: [
            {
              'sale_item_id': sourceLineId,
              'variant_id': returnVariant.id,
              'quantity': 2,
              'restock_condition': 'available',
            }
          ],
        ),
        throwsA(predicate((e) => e.toString().contains('Idempotency key was already used for a different return'))),
      );
    });
  });

  group('CHECK 3 — LOST-RESPONSE RECOVERY FOR COMMITTED SALES AND RETURNS', () {
    late Product lostTestProduct;
    late ProductVariant lostTestVariant;

    setUpAll(() async {
      lostTestProduct = await productRepo.publishProduct(
        businessId: targetBizId,
        name: 'Stage2 Lost Response Test $runTimestamp',
        brandId: brandId,
        categoryId: categoryId,
        supplierId: supplierId,
        taxCategory: 'Standard (18%)',
        costPriceCents: 50000,
        retailPriceCents: 100000,
        sku: 'SKU-LOST-RESP-$runTimestamp',
        trackStockLevels: true,
        locationId: locAtelierId,
        openingStock: 10,
      );
      final vars = await productRepo.getProductVariants(lostTestProduct.id);
      lostTestVariant = vars.first;
    });

    test('Sale recovery: Server commit followed by simulated lost client response safely recovers original sale', () async {
      final stableSaleKey = 'sale_lost_resp_$runTimestamp';

      // 1. Initial request commits in PostgreSQL
      final initialRes = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotal: 2000.0,
        discount: 0,
        tax: 0,
        total: 2000.0,
        currencyCode: 'INR',
        idempotencyKey: stableSaleKey,
        items: [
          {
            'product_id': lostTestProduct.id,
            'variant_id': lostTestVariant.id,
            'quantity': 2,
            'unit_price_minor': 100000,
            'sku_snapshot': lostTestVariant.sku,
            'product_name_snapshot': lostTestProduct.name,
            'tax_category_snapshot': 'Standard (18%)',
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 200000,
          }
        ],
      );
      expect(initialRes.success, isTrue);
      final originalSaleId = initialRes.sale!.id;
      final originalSaleNum = initialRes.sale!.saleNumber;

      // Available stock decremented from 10 to 8
      final bal1 = await inventoryRepo.getVariantBalances(
        variantId: lostTestVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(bal1['available'], equals(8));

      // 2. Client simulates lost response and re-submits exact same request
      final retryRes = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotal: 2000.0,
        discount: 0,
        tax: 0,
        total: 2000.0,
        currencyCode: 'INR',
        idempotencyKey: stableSaleKey,
        items: [
          {
            'product_id': lostTestProduct.id,
            'variant_id': lostTestVariant.id,
            'quantity': 2,
            'unit_price_minor': 100000,
            'sku_snapshot': lostTestVariant.sku,
            'product_name_snapshot': lostTestProduct.name,
            'tax_category_snapshot': 'Standard (18%)',
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 200000,
          }
        ],
      );

      // 3. Retry recovers original sale cleanly
      expect(retryRes.success, isTrue);
      expect(retryRes.sale!.id, equals(originalSaleId));
      expect(retryRes.sale!.saleNumber, equals(originalSaleNum));

      // 4. Stock MUST still be 8 (NO second deduction!)
      final bal2 = await inventoryRepo.getVariantBalances(
        variantId: lostTestVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(bal2['available'], equals(8));

      // 5. Zero extra payment rows created
      final payRows = await client
          .from('sale_payments')
          .select('id')
          .eq('sale_id', originalSaleId);
      expect(payRows.length, equals(1));
    });

    test('Return recovery: Server return commit followed by client retry safely recovers original return', () async {
      // 1. Create a 1-unit sale to use as source
      final saleRes = await salesRepo.completeSale(
        businessId: targetBizId,
        locationId: locAtelierId,
        subtotal: 1000.0,
        discount: 0,
        tax: 0,
        total: 1000.0,
        currencyCode: 'INR',
        idempotencyKey: 'sale_for_lost_return_$runTimestamp',
        items: [
          {
            'product_id': lostTestProduct.id,
            'variant_id': lostTestVariant.id,
            'quantity': 1,
            'unit_price_minor': 100000,
            'sku_snapshot': lostTestVariant.sku,
            'product_name_snapshot': lostTestProduct.name,
            'tax_category_snapshot': 'Standard (18%)',
          }
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': 100000,
          }
        ],
      );
      final saleId = saleRes.sale!.id;
      final saleItems = await client.from('sale_items').select('id').eq('sale_id', saleId);
      final lineId = saleItems.first['id'] as String;

      // Available stock is now 7
      final balBeforeReturn = await inventoryRepo.getVariantBalances(
        variantId: lostTestVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balBeforeReturn['available'], equals(7));

      // 2. Submit return with stable idempotency key
      final stableReturnKey = 'ret_lost_resp_$runTimestamp';
      final retRes1 = await salesRepo.processSaleReturn(
        businessId: targetBizId,
        saleId: saleId,
        reason: 'Lost response return test',
        idempotencyKey: stableReturnKey,
        items: [
          {
            'sale_item_id': lineId,
            'variant_id': lostTestVariant.id,
            'quantity': 1,
            'restock_condition': 'available',
          }
        ],
      );
      expect(retRes1['success'], isTrue);
      final returnId = retRes1['return_id'] as String;

      // Available stock increased to 8
      final balAfter1 = await inventoryRepo.getVariantBalances(
        variantId: lostTestVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balAfter1['available'], equals(8));

      // 3. Client simulates dropped response and re-submits exact same return request
      final retRes2 = await salesRepo.processSaleReturn(
        businessId: targetBizId,
        saleId: saleId,
        reason: 'Lost response return test',
        idempotencyKey: stableReturnKey,
        items: [
          {
            'sale_item_id': lineId,
            'variant_id': lostTestVariant.id,
            'quantity': 1,
            'restock_condition': 'available',
          }
        ],
      );

      // 4. Server recognizes idempotent replay
      expect(retRes2['success'], isTrue);
      expect(retRes2['return_id'], equals(returnId));
      expect(retRes2['is_idempotent_replay'], isTrue);

      // 5. Stock MUST still be 8 (NO double restock!)
      final balAfter2 = await inventoryRepo.getVariantBalances(
        variantId: lostTestVariant.id,
        locationId: locAtelierId,
        businessId: targetBizId,
      );
      expect(balAfter2['available'], equals(8));

      // 6. Exactly ONE return_restock ledger row exists
      final ledgerRows = await client
          .from('inventory_ledger')
          .select('id')
          .eq('reference_id', returnId)
          .eq('event_type', 'return_restock');
      expect(ledgerRows.length, equals(1));
    });
  });

  group('CHECK 4 — PILOT BUSINESS INVARIANTS PRESERVATION', () {
    test('Pilot business baseline records remain 100% UNCHANGED and pristine', () async {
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
