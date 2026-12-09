import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/automations/data/automation_repository.dart';
import 'package:threadstock/features/automations/domain/models/automation_action.dart';
import 'package:threadstock/features/automations/domain/models/automation_condition.dart';
import 'package:threadstock/features/automations/domain/models/automation_rule.dart';
import 'package:threadstock/features/automations/domain/models/automation_run.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const businessId = '11111111-1111-1111-1111-111111111111';
  const warehouseLocId = '33333333-3333-3333-3333-333333333333';
  const flagshipLocId = '22222222-2222-2222-2222-222222222222';
  const variantId = '55555555-5555-5555-5555-555555555555'; // SEG-BLK-S

  testWidgets('WINDOWS PILOT NETWORK ACCEPTANCE TEST SUITE', (WidgetTester tester) async {
    debugPrint('===============================================================');
    debugPrint('STARTING WINDOWS PILOT NETWORK ACCEPTANCE TEST');
    debugPrint('Endpoint: ${AppEnvironment.supabaseUrl}');
    debugPrint('===============================================================');

    // STEP 0: Initialize Supabase Client
    await AppEnvironment.initializeSupabase();
    final client = Supabase.instance.client;
    expect(client, isNotNull);
    debugPrint('[TRACE] Step 0: AppEnvironment initialized with ${client.rest.url}');

    // STEP 1: Authenticate with isolated test user
    debugPrint('\n--- STEP 1: Authenticate with isolated test user (owner@pilot.local) ---');
    final authRes = await client.auth.signInWithPassword(
      email: 'owner@pilot.local',
      password: 'Test1234!',
    );
    expect(authRes.user, isNotNull);
    expect(authRes.session, isNotNull);
    final user = authRes.user!;
    debugPrint('[TRACE] Authenticated User: ${user.id} (${user.email})');
    debugPrint('[TRACE] Session Token acquired: Bearer ${authRes.session!.accessToken.substring(0, 20)}...');

    // STEP 2: Load assigned test business and location
    debugPrint('\n--- STEP 2: Load assigned test business and locations via PostgREST ---');
    final bizRes = await client
        .from('businesses')
        .select('*')
        .eq('id', businessId)
        .single();
    expect(bizRes['legal_name'], 'Pilot Boutique Ltd');
    debugPrint('[TRACE] Loaded Business: ${bizRes['id']} -> ${bizRes['legal_name']} (${bizRes['currency_code']})');

    final locRes = await client
        .from('locations')
        .select('*')
        .eq('business_id', businessId)
        .order('name');
    final locations = locRes as List;
    expect(locations.length, 2);
    debugPrint('[TRACE] Loaded ${locations.length} Locations:');
    for (final loc in locations) {
      debugPrint('  - ${loc['id']}: ${loc['name']} (${loc['location_type']})');
    }

    // Set current business in context
    CurrentBusinessService.instance.setCurrentBusinessId(businessId);

    // STEP 3: Load actual test products and inventory
    debugPrint('\n--- STEP 3: Load actual test products and inventory via PostgREST ---');
    final prodRes = await client
        .from('products')
        .select('*, product_variants(*)')
        .eq('business_id', businessId);
    final products = prodRes as List;
    expect(products.isNotEmpty, isTrue);
    debugPrint('[TRACE] Loaded ${products.length} Products:');
    for (final p in products) {
      final vars = (p['product_variants'] as List?) ?? [];
      debugPrint('  - ${p['id']}: ${p['name']} (${vars.length} variants)');
    }

    final balRes = await client
        .from('inventory_balances')
        .select('*')
        .eq('business_id', businessId)
        .eq('variant_id', variantId);
    final balances = balRes as List;
    debugPrint('[TRACE] Initial Inventory Balances for Variant $variantId:');
    for (final b in balances) {
      debugPrint('  - Location ${b['location_id']}: available = ${b['available_qty']}');
    }

    // STEP 4: Create and save an Automation rule
    debugPrint('\n--- STEP 4: Create and save Automation rule via PostgREST ---');
    final testRuleId = 'a1b2c3d4-0000-4000-8000-000000000001';
    final automationRule = AutomationRule(
      id: testRuleId,
      businessId: businessId,
      name: 'Pilot Reorder Rule: Low Silk Gown Stock',
      description: 'Automatically draft purchase order when available stock drops below threshold',
      triggerType: AutomationTriggerType.inventoryLowStock,
      triggerConfig: {'threshold': 20},
      conditions: [
        AutomationCondition(
          field: 'current_qty',
          operator: ConditionOperator.lessThanOrEqual,
          value: 20,
        )
      ],
      actions: [
        AutomationAction(
          type: AutomationActionType.createDraftPurchaseOrder,
          destinationLocationId: flagshipLocId,
          quantityUnits: 50,
        )
      ],
      status: AutomationRuleStatus.active,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final savedRule = await AutomationRepository.instance.saveRule(automationRule);
    expect(savedRule.id, testRuleId);
    debugPrint('[TRACE] Saved Automation Rule: ${savedRule.id} -> "${savedRule.name}"');

    // Confirm persisted in database
    final dbRule = await client
        .from('automation_rules')
        .select('*')
        .eq('id', testRuleId)
        .single();
    expect(dbRule['name'], automationRule.name);
    debugPrint('[TRACE] Database Verified: Automation rule successfully persisted in PostgreSQL.');

    // STEP 5: Execute genuine dry-run through PostgREST
    debugPrint('\n--- STEP 5: Execute genuine dry-run through PostgREST RPC ---');
    final dryRunContext = {
      'location_id': flagshipLocId,
      'variant_id': variantId,
      'current_qty': 15, // Below threshold 20 -> condition passes
    };

    final dryRunResult = await AutomationRepository.instance.testRunRuleOnServer(
      businessId: businessId,
      rule: savedRule,
      context: dryRunContext,
    );
    debugPrint('[TRACE] Dry-run RPC Result: $dryRunResult');
    expect(dryRunResult['is_dry_run'], isTrue);
    expect(dryRunResult['conditions_passed'], isTrue);
    expect(dryRunResult['would_trigger'], isTrue);
    debugPrint('[TRACE] Dry-run verified: condition evaluation logic executed authoritatively by PostgreSQL.');

    // STEP 6: Execute manual rule with a stable idempotency key
    debugPrint('\n--- STEP 6: Execute manual rule with stable idempotency key (pilot_po_key_1001) ---');
    final idempotencyKey = 'pilot_po_key_${DateTime.now().millisecondsSinceEpoch}';
    final execResult = await AutomationRepository.instance.executeRuleOnServer(
      businessId: businessId,
      ruleId: testRuleId,
      context: dryRunContext,
      idempotencyKey: idempotencyKey,
      isDryRun: false,
    );
    debugPrint('[TRACE] Execution Result: $execResult');
    expect(execResult['status'], 'succeeded');
    expect(execResult['idempotency_key'], idempotencyKey);
    final runId = execResult['run_id'] as String;
    expect(runId, isNotNull);

    // STEP 7: Verify a real draft PO was persisted in the isolated database
    debugPrint('\n--- STEP 7: Verify real draft PO persisted in database ---');
    final poList = await client
        .from('purchase_orders')
        .select('*, purchase_order_lines(*)')
        .eq('business_id', businessId)
        .order('created_at', ascending: false);
    final pos = poList as List;
    expect(pos.isNotEmpty, isTrue);
    final createdPo = pos.first;
    expect(createdPo['status'], 'draft');
    debugPrint('[TRACE] Draft PO Persisted: ID = ${createdPo['id']}, Number = ${createdPo['order_number']}, Status = ${createdPo['status']}');

    // STEP 8: Retry with the same operation key and verify no duplicate PO
    debugPrint('\n--- STEP 8: Retry with same operation key and verify idempotency ---');
    final poCountBefore = pos.length;
    final retryResult = await AutomationRepository.instance.executeRuleOnServer(
      businessId: businessId,
      ruleId: testRuleId,
      context: dryRunContext,
      idempotencyKey: idempotencyKey,
      isDryRun: false,
    );
    debugPrint('[TRACE] Retry Result: $retryResult');
    expect(retryResult['status'], 'skipped');
    expect(retryResult['run_id'], runId); // Returns the original cached run!

    final poListAfter = await client
        .from('purchase_orders')
        .select('id')
        .eq('business_id', businessId);
    final poCountAfter = (poListAfter as List).length;
    expect(poCountAfter, poCountBefore);
    debugPrint('[TRACE] Idempotency Verified: Re-execution returned existing run $runId without creating duplicate PO (count remains $poCountAfter).');

    // STEP 9: Refresh Run History in the UI/Client
    debugPrint('\n--- STEP 9: Refresh Run History and confirm server result ---');
    final runs = await AutomationRepository.instance.listRunsForBusiness(businessId);
    expect(runs.isNotEmpty, isTrue);
    final recordedRun = runs.firstWhere((r) => r.id == runId);
    expect(recordedRun.status, AutomationRunStatus.succeeded);
    expect(recordedRun.idempotencyKey, idempotencyKey);
    debugPrint('[TRACE] Run History Verified: Found Run $runId, Status = ${recordedRun.status}, IdempotencyKey = ${recordedRun.idempotencyKey}');

    // STEP 10: Attempt an unauthorized operation and confirm rejection
    debugPrint('\n--- STEP 10: Attempt unauthorized operation with restricted cashier account ---');
    // Login as cashier
    final cashierRes = await client.auth.signInWithPassword(
      email: 'cashier@pilot.local',
      password: 'Test1234!',
    );
    expect(cashierRes.user, isNotNull);
    debugPrint('[TRACE] Switched to Cashier user: ${cashierRes.user!.email}');

    // Cashier attempts to execute automation rule which requires purchasing.manage
    final unauthorizedExec = await AutomationRepository.instance.executeRuleOnServer(
      businessId: businessId,
      ruleId: testRuleId,
      context: dryRunContext,
      idempotencyKey: 'unauthorized_key_9999',
      isDryRun: false,
    );
    debugPrint('[TRACE] Cashier execution result: $unauthorizedExec');
    expect(unauthorizedExec['status'], 'failed');
    debugPrint('[TRACE] Rejection Verified: Cashier without purchasing permission was rejected by database authority: ${unauthorizedExec['error_message']}');

    // Switch back to owner
    await client.auth.signInWithPassword(
      email: 'owner@pilot.local',
      password: 'Test1234!',
    );
    debugPrint('[TRACE] Restored Owner authentication.');

    // STEP 11: Task 6 Stock Transfer Lifecycle (Draft -> In-Transit -> Received)
    debugPrint('\n--- STEP 11: TASK 6 Stock Transfer Lifecycle (Draft -> Ship -> Receive) ---');
    // Check initial stock
    final preBalances = await client
        .from('inventory_balances')
        .select('*')
        .eq('business_id', businessId)
        .eq('variant_id', variantId);
    int whPreQty = 0;
    int flagPreQty = 0;
    for (final b in (preBalances as List)) {
      if (b['location_id'] == warehouseLocId) whPreQty = (b['available_qty'] as num).toInt();
      if (b['location_id'] == flagshipLocId) flagPreQty = (b['available_qty'] as num).toInt();
    }
    debugPrint('[TRACE] Pre-transfer stock: Warehouse = $whPreQty, Flagship = $flagPreQty');

    // 1. Create stock transfer (10 units from Warehouse to Flagship)
    final transferRes = await TransfersRepository.instance.createTransfer(
      businessId: businessId,
      sourceLocationId: warehouseLocId,
      destinationLocationId: flagshipLocId,
      status: 'draft',
      notes: 'Pilot acceptance test transfer: 10 units Silk Gowns',
      lines: [
        {
          'variant_id': variantId,
          'product_name': 'Silk Evening Gown',
          'sku': 'SEG-BLK-S',
          'quantity': 10,
        }
      ],
    );
    final transferId = transferRes['id'] as String;
    expect(transferId, isNotNull);
    debugPrint('[TRACE] Created Transfer: ID = $transferId, Status = ${transferRes['status']}, TransferNumber = ${transferRes['transfer_number']}');

    // 2. Ship the stock transfer
    final shipRes = await TransfersRepository.instance.shipTransfer(transferId);
    expect(shipRes['status'], 'in_transit');
    debugPrint('[TRACE] Shipped Transfer: ID = $transferId, Status = ${shipRes['status']}');

    // 3. Receive the stock transfer
    final receiveRes = await TransfersRepository.instance.receiveTransfer(transferId);
    expect(receiveRes['status'], 'received');
    debugPrint('[TRACE] Received Transfer: ID = $transferId, Status = ${receiveRes['status']}');

    // 4. Verify stock balances and ledger in database
    final postBalances = await client
        .from('inventory_balances')
        .select('*')
        .eq('business_id', businessId)
        .eq('variant_id', variantId);
    int whPostQty = 0;
    int flagPostQty = 0;
    for (final b in (postBalances as List)) {
      if (b['location_id'] == warehouseLocId) whPostQty = (b['available_qty'] as num).toInt();
      if (b['location_id'] == flagshipLocId) flagPostQty = (b['available_qty'] as num).toInt();
    }
    debugPrint('[TRACE] Post-transfer stock: Warehouse = $whPostQty (expected ${whPreQty - 10}), Flagship = $flagPostQty (expected ${flagPreQty + 10})');
    expect(whPostQty, whPreQty - 10);
    expect(flagPostQty, flagPreQty + 10);

    final ledgerRows = await client
        .from('inventory_ledger')
        .select('*')
        .eq('business_id', businessId)
        .eq('variant_id', variantId)
        .eq('source', 'transfer')
        .order('occurred_at', ascending: false);
    final ledgers = ledgerRows as List;
    expect(ledgers.length >= 2, isTrue);
    debugPrint('[TRACE] Verified ${ledgers.length} ledger rows with source="transfer":');
    for (final l in ledgers) {
      debugPrint('  - Ledger ${l['id']}: event=${l['event_type']}, delta=${l['quantity_delta']}, loc=${l['location_id']}');
    }

    // STEP 12: Logout and clean restart
    debugPrint('\n--- STEP 12: Logout and clean session termination ---');
    await client.auth.signOut();
    expect(client.auth.currentUser, isNull);
    debugPrint('[TRACE] Successfully logged out. Session terminated.');

    debugPrint('\n===============================================================');
    debugPrint('WINDOWS PILOT NETWORK ACCEPTANCE TEST COMPLETED SUCCESSFULLY!');
    debugPrint('===============================================================');
  });
}
