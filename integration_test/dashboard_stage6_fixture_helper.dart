import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/purchasing/data/purchasing_repository.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';

class Stage6FixtureHelper {
  static const synthBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  static const synthLocA = 'aaaa9999-bbbb-cccc-dddd-179198600006'; // Flagship Atelier (Retail Store)
  static const synthLocB = 'bbbb9999-cccc-dddd-eeee-179198600006'; // Central Depo (Warehouse)
  static const synthProdTrench = 'cccc9999-dddd-eeee-ffff-179198600006';
  static const synthVarTrench = 'dddd9999-eeee-ffff-0000-179198600006';
  static const synthProdTrouser = 'eeee9999-ffff-0000-1111-179198600006';
  static const synthVarTrouser = 'ffff9999-0000-1111-2222-179198600006';
  static const synthSupplierId = '00009999-1111-2222-3333-179198600006';

  // Fresh zero-sales business for Task 8 Fresh Workspace onboarding demonstration
  static const freshWorkspaceBizId = '9999aaaa-bbbb-cccc-dddd-179198600006';
  static const freshWorkspaceLocA = 'bbbbcccc-dddd-eeee-ffff-179198600006';

  static Future<void> ensureFixtures(SupabaseClient client, String ownerUserId) async {
    // 1. Check if synthetic business already initialized
    final existing = await client
        .from('businesses')
        .select('id')
        .eq('id', synthBizId)
        .maybeSingle();

    if (existing == null) {
      debugPrint('[Stage6FixtureHelper] Initializing fresh isolated synthetic business: $synthBizId');

      // 2. Insert primary synthetic business
      await client.from('businesses').insert({
        'id': synthBizId,
        'owner_user_id': ownerUserId,
        'legal_name': 'ThreadStock Haute Couture Ltd',
        'business_type': 'Boutique',
        'country_code': 'IN',
        'currency_code': 'INR',
        'location_range': '2-5',
      });

      // 3. Locations
      await client.from('locations').insert([
        {
          'id': synthLocA,
          'business_id': synthBizId,
          'name': 'Flagship Atelier',
          'location_type': 'retail_store',
        },
        {
          'id': synthLocB,
          'business_id': synthBizId,
          'name': 'Central Depo',
          'location_type': 'warehouse',
        },
      ]);

      // 4. Supplier
      await client.from('suppliers').insert({
        'id': synthSupplierId,
        'business_id': synthBizId,
        'name': 'Milano Silk Mill',
        'status': 'active',
      });

      // 5. Products and Variants
      await client.from('products').insert([
        {
          'id': synthProdTrench,
          'business_id': synthBizId,
          'name': 'Silk Trench Coat',
          'status': 'active',
        },
        {
          'id': synthProdTrouser,
          'business_id': synthBizId,
          'name': 'Tailored Linen Trouser',
          'status': 'active',
        },
      ]);

      await client.from('product_variants').insert([
        {
          'id': synthVarTrench,
          'product_id': synthProdTrench,
          'sku': 'S6-TRENCH-SILK',
          'retail_price_cents': 1500000, // ₹15,000.00
          'cost_price_cents': 800000,   // ₹8,000.00
          'status': 'active',
        },
        {
          'id': synthVarTrouser,
          'product_id': synthProdTrouser,
          'sku': 'S6-TROUSER-LINEN',
          'retail_price_cents': 600000,  // ₹6,000.00
          'cost_price_cents': 300000,   // ₹3,000.00
          'status': 'active',
        },
      ]);

      // 6. Initial Stock setup via authorized domain ledger
      final invRepo = InventoryRepository();
      // Store A: 40 Trench, 60 Trouser (Total: 100 units)
      await invRepo.adjustStock(
        businessId: synthBizId,
        locationId: synthLocA,
        variantId: synthVarTrench,
        quantityDelta: 40,
        reason: 'Stage 6 Initial Opening Stock Flagship',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );
      await invRepo.adjustStock(
        businessId: synthBizId,
        locationId: synthLocA,
        variantId: synthVarTrouser,
        quantityDelta: 60,
        reason: 'Stage 6 Initial Opening Stock Flagship',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );

      // Warehouse B: 150 Trench, 150 Trouser (Total: 300 units)
      await invRepo.adjustStock(
        businessId: synthBizId,
        locationId: synthLocB,
        variantId: synthVarTrench,
        quantityDelta: 150,
        reason: 'Stage 6 Initial Opening Stock Warehouse',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );
      await invRepo.adjustStock(
        businessId: synthBizId,
        locationId: synthLocB,
        variantId: synthVarTrouser,
        quantityDelta: 150,
        reason: 'Stage 6 Initial Opening Stock Warehouse',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );
    }

    // 7. Customer
    final existingCustomer = await client
        .from('customers')
        .select('id')
        .eq('business_id', synthBizId)
        .maybeSingle();

    if (existingCustomer == null) {
      await SalesRepository.instance.createCustomer(
        businessId: synthBizId,
        name: 'Sophia Loren',
        email: 'sophia@stage6.local',
        phone: '+919123456789',
      );
    }

    // 8. Completed Sale in Store A (1 Silk Trench Coat: ₹15,000 subtotal, ₹0 tax = ₹15,000 total)
    final existingSale = await client
        .from('sales')
        .select('id')
        .eq('business_id', synthBizId)
        .eq('status', 'completed')
        .limit(1)
        .maybeSingle();

    if (existingSale == null) {
      const salePriceMinor = 1500000;
      final saleResult = await SalesRepository.instance.completeSale(
        businessId: synthBizId,
        locationId: synthLocA,
        customerId: null,
        subtotal: 15000.0,
        discount: 0.0,
        tax: 0.0,
        total: 15000.0,
        currencyCode: 'INR',
        items: [
          {
            'product_id': synthProdTrench,
            'variant_id': synthVarTrench,
            'sku_snapshot': 'S6-TRENCH-SILK',
            'product_name_snapshot': 'Silk Trench Coat',
            'quantity': 1,
            'unit_price_minor': salePriceMinor,
            'unit_cost_minor': 800000,
            'discount_minor': 0,
            'taxable_amount_minor': salePriceMinor,
            'tax_minor': 0,
            'line_total_minor': salePriceMinor,
          },
        ],
        payments: [
          {
            'payment_method': 'cash',
            'amount_minor': salePriceMinor,
            'processing_type': 'recorded',
          },
        ],
      );

      if (!saleResult.success) {
        debugPrint('[Stage6FixtureHelper] Warning: CompleteSale returned: ${saleResult.errorMessage}');
      } else {
        debugPrint('[Stage6FixtureHelper] CompleteSale succeeded! ID: ${saleResult.sale?.id}');
      }
    }

    // 9. Open Purchase Order in Store A (10 Linen Trousers)
    final existingPo = await client
        .from('purchase_orders')
        .select('id')
        .eq('business_id', synthBizId)
        .limit(1)
        .maybeSingle();

    if (existingPo == null) {
      await PurchasingRepository.instance.createPurchaseOrder(
        businessId: synthBizId,
        supplierId: synthSupplierId,
        destinationLocationId: synthLocA,
        status: 'ordered',
        notes: 'Stage 6 Primary Acceptance PO',
        lines: [
          {
            'product_id': synthProdTrouser,
            'variant_id': synthVarTrouser,
            'product_name': 'Tailored Linen Trouser',
            'sku': 'S6-TROUSER-LINEN',
            'quantity': 10,
            'unit_cost_cents': 300000,
          },
        ],
      );
    }

    // 10. Active Stock Transfer (8 Trench Coats from Warehouse B to Store A)
    final existingTransfer = await client
        .from('stock_transfers')
        .select('id')
        .eq('business_id', synthBizId)
        .limit(1)
        .maybeSingle();

    if (existingTransfer == null) {
      await TransfersRepository.instance.createTransfer(
        businessId: synthBizId,
        sourceLocationId: synthLocB,
        destinationLocationId: synthLocA,
        status: 'in_transit',
        notes: 'Stage 6 Active Stock Transfer',
        lines: [
          {
            'variant_id': synthVarTrench,
            'product_name': 'Silk Trench Coat',
            'sku': 'S6-TRENCH-SILK',
            'quantity': 8,
          },
        ],
      );
    }

    // 11. Fresh Workspace (Zero sales business for Task 8 onboarding demonstration)
    final existingFresh = await client
        .from('businesses')
        .select('id')
        .eq('id', freshWorkspaceBizId)
        .maybeSingle();

    if (existingFresh == null) {
      await client.from('businesses').insert({
        'id': freshWorkspaceBizId,
        'owner_user_id': ownerUserId,
        'legal_name': 'Stage 6 Fresh Startup Studio',
        'business_type': 'Boutique',
        'country_code': 'IN',
        'currency_code': 'INR',
        'location_range': '1',
      });
      await client.from('locations').insert({
        'id': freshWorkspaceLocA,
        'business_id': freshWorkspaceBizId,
        'name': 'Studio 1',
        'location_type': 'retail_store',
      });
    }

    // 12. Ensure Cashier is an active team member in synthetic business for Process 3 isolation test
    try {
      final cashierProfile = await client
          .from('profiles')
          .select('id')
          .eq('email', 'cashier@pilot.local')
          .limit(1)
          .maybeSingle();
      if (cashierProfile != null) {
        final cashierRole = await client
            .from('roles')
            .select('id')
            .eq('business_id', synthBizId)
            .eq('name', 'Cashier')
            .limit(1)
            .maybeSingle();
        if (cashierRole != null) {
          await client.from('memberships').upsert({
            'business_id': synthBizId,
            'user_id': cashierProfile['id'],
            'status': 'active',
          }, onConflict: 'business_id,user_id');
          await client.from('team_members').upsert({
            'business_id': synthBizId,
            'user_id': cashierProfile['id'],
            'role_id': cashierRole['id'],
            'location_id': synthLocA,
            'status': 'active',
          }, onConflict: 'business_id,user_id');
        }
      }
    } catch (e) {
      debugPrint('[Stage6FixtureHelper] Cashier team member link error (ignorable): $e');
    }

    debugPrint('[Stage6FixtureHelper] Stage 6 fixtures successfully created.');
  }
}
