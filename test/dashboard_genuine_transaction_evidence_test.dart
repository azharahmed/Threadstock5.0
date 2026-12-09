@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/inventory_repository.dart';
import 'package:threadstock/features/overview/data/dashboard_repository.dart';
import 'package:threadstock/features/purchasing/data/purchasing_repository.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  const pilotBusinessId = '11111111-1111-1111-1111-111111111111';
  const flagshipLocationId = '22222222-2222-2222-2222-222222222222';
  const variantId = '55555555-5555-5555-5555-555555555555';
  const productId = '44444444-4444-4444-4444-444444444444';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppEnvironment.initializeSupabase();
    await AuthService.instance.signInWithPassword(
      email: 'owner@pilot.local',
      password: 'Test1234!',
    );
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
      },
    );
    CurrentBusinessService.instance.setCurrentBusinessId(pilotBusinessId);
    CurrentBusinessService.instance.setSelectedLocation(null);
  });

  tearDown(() async {
    AuthorizationService.instance.clear();
  });

  group('CHECK 3 — GENUINE DOMAIN TRANSACTION WORKFLOW VERIFICATION', () {
    test('Verify all 6 domain operations with genuine new records and immutable ledger tracking', () async {
      final client = Supabase.instance.client;
      final dashboardRepo = DashboardRepository();

      // ----------------------------------------------------------------------
      // 1. CUSTOMER CREATION WORKFLOW
      // ----------------------------------------------------------------------
      final ts = DateTime.now().millisecondsSinceEpoch;
      final beforeDashboard = await dashboardRepo.fetchDashboardData(businessId: pilotBusinessId);
      final initialCustomers = beforeDashboard.totalCustomersCount;

      final newCustomer = await SalesRepository.instance.createCustomer(
        businessId: pilotBusinessId,
        name: 'Genuine Customer $ts',
        email: 'genuine$ts@domain.local',
        phone: '+919876${ts.toString().substring(7)}',
      );
      expect(newCustomer, isNotNull);
      final customerId = newCustomer!.id;

      // Independent read-back
      final dbCustomer = await client
          .from('customers')
          .select('id, name, business_id')
          .eq('id', customerId)
          .single();
      expect(dbCustomer['business_id'], equals(pilotBusinessId));
      expect(dbCustomer['name'], equals('Genuine Customer $ts'));

      final afterCustDashboard = await dashboardRepo.fetchDashboardData(businessId: pilotBusinessId);
      expect(afterCustDashboard.totalCustomersCount, equals(initialCustomers + 1));

      // ----------------------------------------------------------------------
      // 2. INVENTORY ADJUSTMENT WORKFLOW (IMMUTABLE LEDGER)
      // ----------------------------------------------------------------------
      // Get stock before adjustment
      final beforeStockRow = await client
          .from('inventory_balances')
          .select('available_qty')
          .eq('business_id', pilotBusinessId)
          .eq('location_id', flagshipLocationId)
          .eq('variant_id', variantId)
          .maybeSingle();
      final beforeAvailable = (beforeStockRow?['available_qty'] as num?)?.toInt() ?? 0;

      await InventoryRepository().adjustStock(
        businessId: pilotBusinessId,
        locationId: flagshipLocationId,
        variantId: variantId,
        quantityDelta: 5,
        reason: 'Genuine Check 3 Stock Reception',
        idempotencyKey: InventoryRepository.generateOperationId(),
      );

      final afterStockRow = await client
          .from('inventory_balances')
          .select('available_qty')
          .eq('business_id', pilotBusinessId)
          .eq('location_id', flagshipLocationId)
          .eq('variant_id', variantId)
          .single();
      final afterAvailable = (afterStockRow['available_qty'] as num).toInt();
      expect(afterAvailable, equals(beforeAvailable + 5));

      // Verify immutable inventory_ledger entry
      final ledgerAdj = await client
          .from('inventory_ledger')
          .select('id, event_type, quantity_delta, variant_id, location_id')
          .eq('business_id', pilotBusinessId)
          .eq('location_id', flagshipLocationId)
          .eq('variant_id', variantId)
          .eq('event_type', 'adjustment')
          .order('created_at', ascending: false)
          .limit(1)
          .single();
      expect(ledgerAdj['quantity_delta'], equals(5));

      // ----------------------------------------------------------------------
      // 3. PURCHASE ORDER WORKFLOW
      // ----------------------------------------------------------------------
      final beforePOs = (await dashboardRepo.fetchDashboardData(businessId: pilotBusinessId)).openPurchaseOrdersCount;
      final supRows = await client
          .from('suppliers')
          .select('id')
          .eq('business_id', pilotBusinessId)
          .limit(1);
      final supplierId = supRows.first['id'] as String;

      final poRes = await PurchasingRepository.instance.createPurchaseOrder(
        businessId: pilotBusinessId,
        supplierId: supplierId,
        destinationLocationId: flagshipLocationId,
        status: 'ordered',
        notes: 'Genuine PO $ts',
        lines: [
          {
            'product_id': productId,
            'variant_id': variantId,
            'quantity_ordered': 3,
            'unit_cost_minor': 250000,
          },
        ],
      );
      expect(poRes['success'], isTrue);
      final poId = poRes['id'] as String;

      final dbPO = await client
          .from('purchase_orders')
          .select('id, status, business_id')
          .eq('id', poId)
          .single();
      expect(dbPO['status'], equals('ordered'));
      final afterPODashboard = await dashboardRepo.fetchDashboardData(businessId: pilotBusinessId);
      expect(afterPODashboard.openPurchaseOrdersCount, greaterThanOrEqualTo(beforePOs + 1));

      // ----------------------------------------------------------------------
      // 4. STOCK TRANSFER WORKFLOW (VALID STATUS TRANSITION)
      // ----------------------------------------------------------------------
      final locRows = await client
          .from('locations')
          .select('id')
          .eq('business_id', pilotBusinessId);
      final locA = locRows[0]['id'] as String;
      final locB = locRows[1]['id'] as String;

      final transferRes = await TransfersRepository.instance.createTransfer(
        businessId: pilotBusinessId,
        sourceLocationId: locA,
        destinationLocationId: locB,
        status: 'draft',
        notes: 'Genuine Transfer $ts',
        lines: [
          {
            'variant_id': variantId,
            'product_name': 'Silk Evening Gown',
            'sku': 'SEG-BLK-S',
            'quantity': 1,
          },
        ],
      );
      expect(transferRes['id'], isNotNull);
      final transferId = transferRes['id'] as String;

      // Verify draft state in DB
      final dbDraft = await client
          .from('stock_transfers')
          .select('id, status, transfer_number')
          .eq('id', transferId)
          .single();
      expect(dbDraft['status'], equals('draft'));

      // Transition draft -> in_transit via canonical domain shipTransfer
      await TransfersRepository.instance.shipTransfer(transferId);

      final dbTransfer = await client
          .from('stock_transfers')
          .select('id, status, transfer_number')
          .eq('id', transferId)
          .single();
      expect(dbTransfer['status'], equals('in_transit'));

      // ----------------------------------------------------------------------
      // 5. COMPLETED SALE WORKFLOW
      // ----------------------------------------------------------------------
      const salePriceMinor = 450000; // ₹4,500.00
      final saleRes = await SalesRepository.instance.completeSale(
        businessId: pilotBusinessId,
        locationId: flagshipLocationId,
        customerId: customerId,
        subtotal: 4500.0,
        discount: 0.0,
        tax: 0.0,
        total: 4500.0,
        currencyCode: 'INR',
        items: [
          {
            'product_id': productId,
            'variant_id': variantId,
            'sku_snapshot': 'SEG-BLK-S',
            'product_name_snapshot': 'Silk Evening Gown',
            'quantity': 1,
            'unit_price_minor': salePriceMinor,
            'unit_cost_minor': 250000,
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
      expect(saleRes.success, isTrue);
      final newSaleId = saleRes.sale!.id;

      // Read back sale and sale_items
      final dbSale = await client
          .from('sales')
          .select('id, status, total_minor, sale_number')
          .eq('id', newSaleId)
          .single();
      expect(dbSale['status'], equals('completed'));
      expect(dbSale['total_minor'], equals(salePriceMinor));

      final dbSaleItems = await client
          .from('sale_items')
          .select('id, sale_id, variant_id, quantity')
          .eq('sale_id', newSaleId);
      expect((dbSaleItems as List), isNotEmpty);
      final saleItemId = dbSaleItems.first['id'] as String;

      // ----------------------------------------------------------------------
      // 6. SALE RETURN WORKFLOW VIA PROCESS_SALE_RETURN RPC
      // ----------------------------------------------------------------------
      // Get quote first via quoteSaleReturn
      final quote = await SalesRepository.instance.quoteSaleReturn(
        businessId: pilotBusinessId,
        saleId: newSaleId,
        items: [
          {
            'sale_item_id': saleItemId,
            'variant_id': variantId,
            'quantity': 1,
            'restock_condition': 'available',
          },
        ],
      );
      expect(quote.totalMinor, equals(salePriceMinor));

      // Execute canonical processSaleReturn
      final returnRes = await SalesRepository.instance.processSaleReturn(
        businessId: pilotBusinessId,
        saleId: newSaleId,
        reason: 'Customer requested size exchange',
        refundMethod: 'original_payment',
        quoteToken: quote.token,
        items: [
          {
            'sale_item_id': saleItemId,
            'variant_id': variantId,
            'quantity': 1,
            'restock_condition': 'available',
          },
        ],
      );
      expect(returnRes['success'], isTrue);
      final returnId = returnRes['return_id'] as String;

      // Independent read-back of return header
      final dbReturn = await client
          .from('sale_returns')
          .select('id, sale_id, status, refund_subtotal_minor, refund_tax_minor, refund_total_minor, return_number')
          .eq('id', returnId)
          .single();
      expect(dbReturn['status'], equals('completed'));
      expect(dbReturn['refund_total_minor'], equals(salePriceMinor));

      // Independent read-back of return items
      final dbReturnItems = await client
          .from('sale_return_items')
          .select('id, return_id, sale_item_id, variant_id, quantity, restock_condition')
          .eq('return_id', returnId);
      expect((dbReturnItems as List), isNotEmpty);
      expect(dbReturnItems.first['quantity'], equals(1));
      expect(dbReturnItems.first['restock_condition'], equals('available'));

      // Verify immutable inventory_ledger entry for restocked return
      final ledgerReturn = await client
          .from('inventory_ledger')
          .select('id, event_type, quantity_delta, variant_id')
          .eq('business_id', pilotBusinessId)
          .eq('location_id', flagshipLocationId)
          .eq('variant_id', variantId)
          .inFilter('event_type', ['return', 'return_restock'])
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      expect(ledgerReturn, isNotNull);
      expect(ledgerReturn!['quantity_delta'], equals(1));
    });
  });
}
