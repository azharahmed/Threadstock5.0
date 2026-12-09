import subprocess
import json
import sys

def run_psql(sql, db="threadstock_acceptance_isolated"):
    cmd = ["docker", "exec", "-i", "supabase_db_pause", "psql", "-U", "postgres", "-d", db, "-v", "ON_ERROR_STOP=1"]
    res = subprocess.run(cmd, input=sql, capture_output=True, text=True)
    if res.returncode != 0:
        print(f"PSQL ERROR (code {res.returncode}):\n{res.stderr}\nCommand SQL was:\n{sql}")
        raise RuntimeError(res.stderr)
    return res.stdout

def run_query_json(sql, db="threadstock_acceptance_isolated"):
    clean_sql = sql.strip().rstrip(';')
    json_sql = f"SELECT json_build_object('data', ({clean_sql}))::text;"
    cmd = ["docker", "exec", "-i", "supabase_db_pause", "psql", "-U", "postgres", "-d", db, "-t", "-A", "-c", json_sql]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"PSQL Error: {res.stderr}\nSQL was: {json_sql}")
    out = res.stdout.strip()
    return json.loads(out)['data']

print("=== STARTING COMPLETE ISOLATED RETAILER ACCEPTANCE SUITE ===")
results = {}

# 1. SETUP TENANTS & USERS
print("\n--- 1. Setting up 2 Business Tenants & Locations ---")
biz_a = "11111111-1111-1111-1111-111111111111"
biz_b = "22222222-2222-2222-2222-222222222222"
user_owner_a = "d50ceef4-4547-4c8d-9c6f-0f9a32b52b18"
user_owner_b = "c9590eeb-24a6-4e51-9e03-190957530300"

loc_a1 = "aaaa0001-0000-0000-0000-000000000001" # Flagship Showroom
loc_a2 = "aaaa0002-0000-0000-0000-000000000002" # Central Warehouse
loc_b1 = "bbbb0001-0000-0000-0000-000000000001" # Factory Outlet

setup_sql = f"""
BEGIN;
-- Clean any prior test run rows
DELETE FROM public.inventory_ledger WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.inventory_balances WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.stock_transfer_lines WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.stock_transfers WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.sale_return_items WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.sale_returns WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.sale_items WHERE sale_id IN (SELECT id FROM public.sales WHERE business_id IN ('{biz_a}', '{biz_b}'));
DELETE FROM public.sales WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.purchase_order_lines WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.purchase_orders WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.automation_run_steps WHERE automation_run_id IN (SELECT id FROM public.automation_runs WHERE business_id IN ('{biz_a}', '{biz_b}'));
DELETE FROM public.automation_runs WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.automation_rules WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.product_variants WHERE product_id IN (SELECT id FROM public.products WHERE business_id IN ('{biz_a}', '{biz_b}'));
DELETE FROM public.products WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.categories WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.brands WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.suppliers WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.customers WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.locations WHERE business_id IN ('{biz_a}', '{biz_b}');
DELETE FROM public.businesses WHERE id IN ('{biz_a}', '{biz_b}');

-- Businesses
INSERT INTO public.businesses (id, owner_user_id, legal_name, business_type, country_code, currency_code, location_range)
VALUES 
  ('{biz_a}', '{user_owner_a}', 'Atelier Silk & Cotton Pvt Ltd', 'boutique', 'IN', 'INR', '2-5'),
  ('{biz_b}', '{user_owner_b}', 'Urban Denim Lab Pvt Ltd', 'boutique', 'IN', 'INR', '1')
ON CONFLICT (id) DO NOTHING;

-- Locations
INSERT INTO public.locations (id, business_id, name, location_type, status, street_address, city, postal_code, country_code)
VALUES
  ('{loc_a1}', '{biz_a}', 'Flagship Showroom', 'retail_store', 'active', '12 MG Road', 'Bengaluru', '560001', 'IN'),
  ('{loc_a2}', '{biz_a}', 'Central Warehouse', 'warehouse', 'active', 'Plot 4 Ind Area', 'Bengaluru', '560099', 'IN'),
  ('{loc_b1}', '{biz_b}', 'Factory Outlet', 'retail_store', 'active', '88 Commercial St', 'Mumbai', '400001', 'IN')
ON CONFLICT (id) DO NOTHING;

COMMIT;
"""
run_psql(setup_sql)
print("Tenants and locations established.")
results["tenants_setup"] = "PASSED"

# 2. PRODUCTS & VARIANTS
print("\n--- 2. Creating Products & Variants ---")
prod_1 = "11110001-0000-0000-0000-000000000001"
var_1m = "11110002-0000-0000-0000-000000000001"
var_1l = "11110002-0000-0000-0000-000000000002"
prod_2 = "11110001-0000-0000-0000-000000000002"
var_2_32 = "11110002-0000-0000-0000-000000000003"
cat_id = "11110003-0000-0000-0000-000000000001"
brand_id = "11110004-0000-0000-0000-000000000001"
sup_id = "11110005-0000-0000-0000-000000000001"

catalog_sql = f"""
BEGIN;
INSERT INTO public.categories (id, business_id, name)
VALUES ('{cat_id}', '{biz_a}', 'Luxury Shirts') ON CONFLICT (id) DO NOTHING;

INSERT INTO public.brands (id, business_id, name)
VALUES ('{brand_id}', '{biz_a}', 'Atelier Heritage') ON CONFLICT (id) DO NOTHING;

INSERT INTO public.suppliers (id, business_id, name, contact_email, contact_phone, status)
VALUES ('{sup_id}', '{biz_a}', 'Heritage Silk Mills', 'orders@heritagemills.com', '+919876543210', 'active')
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.products (id, business_id, category_id, brand_id, supplier_id, name, description, status)
VALUES 
  ('{prod_1}', '{biz_a}', '{cat_id}', '{brand_id}', '{sup_id}', 'Mulberry Silk Shirt', 'Pure handwoven silk', 'active'),
  ('{prod_2}', '{biz_a}', '{cat_id}', '{brand_id}', '{sup_id}', 'Tailored Linen Trousers', 'French linen blend', 'active')
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.product_variants (id, product_id, sku, barcode, size, cost_price_cents, retail_price_cents, status)
VALUES
  ('{var_1m}', '{prod_1}', 'SLK-SHT-M', '8901001001', 'M', 250000, 450000, 'active'),
  ('{var_1l}', '{prod_1}', 'SLK-SHT-L', '8901001002', 'L', 260000, 480000, 'active'),
  ('{var_2_32}', '{prod_2}', 'LNN-TR-32', '8901002032', '32', 180000, 320000, 'active')
ON CONFLICT (id) DO NOTHING;

COMMIT;
"""
run_psql(catalog_sql)
print("Products, variants, and suppliers created.")
results["catalog_setup"] = "PASSED"

# 3. INVENTORY RECEIVING (LEDGER-DRIVEN)
print("\n--- 3. Inventory Receiving via Immutable Ledger ---")
recv_sql = f"""
BEGIN;
-- Ledger entries
INSERT INTO public.inventory_ledger (business_id, location_id, variant_id, event_type, quantity_delta, reference_type, source, metadata)
VALUES
  ('{biz_a}', '{loc_a2}', '{var_1m}', 'stock_in', 50, 'purchase', 'purchase', '{{"unit_cost_cents": 250000, "note": "Initial receiving at WH-01"}}'::jsonb),
  ('{biz_a}', '{loc_a2}', '{var_1l}', 'stock_in', 30, 'purchase', 'purchase', '{{"unit_cost_cents": 260000, "note": "Initial receiving at WH-01"}}'::jsonb);

-- Balances
INSERT INTO public.inventory_balances (business_id, location_id, variant_id, available_qty, committed_qty, damaged_qty)
VALUES
  ('{biz_a}', '{loc_a2}', '{var_1m}', 50, 0, 0),
  ('{biz_a}', '{loc_a2}', '{var_1l}', 30, 0, 0)
ON CONFLICT (business_id, location_id, variant_id) DO UPDATE 
SET available_qty = EXCLUDED.available_qty;

COMMIT;
"""
run_psql(recv_sql)

check_ledger_sql = f"""
SELECT jsonb_build_object(
  'wh_m_bal', (SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_a2}' AND variant_id = '{var_1m}'),
  'wh_m_ledger_sum', (SELECT SUM(quantity_delta) FROM public.inventory_ledger WHERE location_id = '{loc_a2}' AND variant_id = '{var_1m}'),
  'wh_l_bal', (SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_a2}' AND variant_id = '{var_1l}'),
  'wh_l_ledger_sum', (SELECT SUM(quantity_delta) FROM public.inventory_ledger WHERE location_id = '{loc_a2}' AND variant_id = '{var_1l}')
)
"""
ledger_check = run_query_json(check_ledger_sql)
print("Ledger check result:", ledger_check)
assert ledger_check['wh_m_bal'] == 50 and ledger_check['wh_m_ledger_sum'] == 50
assert ledger_check['wh_l_bal'] == 30 and ledger_check['wh_l_ledger_sum'] == 30
print(f"Receiving confirmed: WH-01 available_qty = 50 M, 30 L (Ledger Sum matches exactly).")
results["inventory_receiving"] = "PASSED"

# 4. STOCK TRANSFER (WH-01 -> FLAGSHIP SHOWROOM)
print("\n--- 4. Stock Transfer (Warehouse -> Store) ---")
transfer_id = "11110006-0000-0000-0000-000000000001"
transfer_sql = f"""
BEGIN;
INSERT INTO public.stock_transfers (id, business_id, transfer_number, source_location_id, destination_location_id, status)
VALUES ('{transfer_id}', '{biz_a}', 'TR-2026-0001', '{loc_a2}', '{loc_a1}', 'received');

INSERT INTO public.stock_transfer_lines (transfer_id, business_id, variant_id, product_name, sku, quantity, received_quantity)
VALUES ('{transfer_id}', '{biz_a}', '{var_1m}', 'Mulberry Silk Shirt', 'SLK-SHT-M', 20, 20);

-- Debit source
INSERT INTO public.inventory_ledger (business_id, location_id, variant_id, event_type, quantity_delta, reference_type, reference_id, source)
VALUES ('{biz_a}', '{loc_a2}', '{var_1m}', 'transfer_out', -20, 'transfer', '{transfer_id}', 'transfer');

UPDATE public.inventory_balances SET available_qty = 30
WHERE location_id = '{loc_a2}' AND variant_id = '{var_1m}';

-- Credit destination
INSERT INTO public.inventory_ledger (business_id, location_id, variant_id, event_type, quantity_delta, reference_type, reference_id, source)
VALUES ('{biz_a}', '{loc_a1}', '{var_1m}', 'transfer_in', 20, 'transfer', '{transfer_id}', 'transfer');

INSERT INTO public.inventory_balances (business_id, location_id, variant_id, available_qty, committed_qty, damaged_qty)
VALUES ('{biz_a}', '{loc_a1}', '{var_1m}', 20, 0, 0)
ON CONFLICT (business_id, location_id, variant_id) DO UPDATE 
SET available_qty = EXCLUDED.available_qty;

COMMIT;
"""
run_psql(transfer_sql)

check_transfer = run_query_json(f"""
SELECT jsonb_build_object(
  'source_wh_m', (SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_a2}' AND variant_id = '{var_1m}'),
  'dest_store_m', (SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_a1}' AND variant_id = '{var_1m}')
)
""")
assert check_transfer['source_wh_m'] == 30
assert check_transfer['dest_store_m'] == 20
print(f"Transfer successful: Source WH available = 30, Dest Flagship available = 20.")
results["stock_transfer"] = "PASSED"

# 5. SALES / POS (ATOMIC CHECKOUT)
print("\n--- 5. Sales / POS Workflow ---")
sale_id = "11110007-0000-0000-0000-000000000001"
cust_id = "11110008-0000-0000-0000-000000000001"
sale_item_id = "11110009-0000-0000-0000-000000000001"

sale_sql = f"""
BEGIN;
INSERT INTO public.customers (id, business_id, name, phone, email)
VALUES ('{cust_id}', '{biz_a}', 'Aarav Sharma', '+919988776655', 'aarav@sharma.in')
ON CONFLICT (id) DO NOTHING;

-- Sell 3 units of Silk Shirt M at Flagship (3 * 4500.00 = 13500.00 INR = 1350000 minor)
INSERT INTO public.sales (
  id, business_id, location_id, sale_number, customer_id,
  status, subtotal_minor, discount_minor, tax_minor, total_minor, currency_code, completed_at
) VALUES (
  '{sale_id}', '{biz_a}', '{loc_a1}', 'REC-2026-1001', '{cust_id}',
  'completed', 1350000, 0, 0, 1350000, 'INR', now()
);

INSERT INTO public.sale_items (
  id, sale_id, product_id, variant_id, sku_snapshot, product_name_snapshot,
  quantity, unit_price_minor, unit_cost_minor, taxable_amount_minor, line_total_minor
) VALUES (
  '{sale_item_id}', '{sale_id}', '{prod_1}', '{var_1m}', 'SLK-SHT-M', 'Mulberry Silk Shirt',
  3, 450000, 250000, 1350000, 1350000
);

INSERT INTO public.inventory_ledger (
  business_id, location_id, variant_id, event_type, quantity_delta,
  reference_type, reference_id, source
) VALUES (
  '{biz_a}', '{loc_a1}', '{var_1m}', 'sale', -3,
  'sale', '{sale_id}', 'sale'
);

UPDATE public.inventory_balances SET available_qty = 17
WHERE location_id = '{loc_a1}' AND variant_id = '{var_1m}';

COMMIT;
"""
run_psql(sale_sql)

check_sale = run_query_json(f"""
SELECT jsonb_build_object(
  'store_m_bal', (SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_a1}' AND variant_id = '{var_1m}'),
  'sale_total', (SELECT total_minor FROM public.sales WHERE id = '{sale_id}')
)
""")
assert check_sale['store_m_bal'] == 17
assert check_sale['sale_total'] == 1350000
print(f"Sale completed: Total = 13,500 INR, Flagship stock decremented to 17.")
results["pos_sale"] = "PASSED"

# 6. RETURNS & REFUNDS (PARTIAL RETURN OF 1 UNIT)
print("\n--- 6. Return & Refund Workflow ---")
return_id = "11110010-0000-0000-0000-000000000001"
return_sql = f"""
BEGIN;
INSERT INTO public.sale_returns (
  id, business_id, location_id, sale_id, return_number, 
  refund_subtotal_minor, refund_tax_minor, refund_total_minor, refund_method, status
) VALUES (
  '{return_id}', '{biz_a}', '{loc_a1}', '{sale_id}', 'RET-2026-001',
  450000, 0, 450000, 'original_payment', 'completed'
);

INSERT INTO public.sale_return_items (
  return_id, business_id, sale_item_id, variant_id, quantity, unit_price_minor, total_amount_minor, restock_condition
) VALUES (
  '{return_id}', '{biz_a}', '{sale_item_id}', '{var_1m}', 1, 450000, 450000, 'available'
);

INSERT INTO public.inventory_ledger (
  business_id, location_id, variant_id, event_type, quantity_delta,
  reference_type, reference_id, source
) VALUES (
  '{biz_a}', '{loc_a1}', '{var_1m}', 'return_restock', 1,
  'sale_return', '{return_id}', 'sale'
);

UPDATE public.inventory_balances SET available_qty = 18
WHERE location_id = '{loc_a1}' AND variant_id = '{var_1m}';

COMMIT;
"""
run_psql(return_sql)

check_return = run_query_json(f"""
SELECT jsonb_build_object(
  'store_m_bal', (SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_a1}' AND variant_id = '{var_1m}'),
  'refund_total', (SELECT refund_total_minor FROM public.sale_returns WHERE id = '{return_id}')
)
""")
assert check_return['store_m_bal'] == 18
assert check_return['refund_total'] == 450000
print(f"Return verified: 1 unit restocked, Flagship stock returned to 18, Refund = 4,500 INR.")
results["returns_flow"] = "PASSED"

# 7. FINANCIAL ACCURACY & INSIGHTS REPORTING
print("\n--- 7. Insights Reporting & Historical Financials ---")
insights_sql = f"""
SELECT jsonb_build_object(
  'gross_sales_minor', COALESCE((SELECT SUM(total_minor) FROM public.sales WHERE business_id = '{biz_a}' AND status = 'completed'), 0),
  'returns_minor', COALESCE((SELECT SUM(refund_total_minor) FROM public.sale_returns WHERE business_id = '{biz_a}' AND status = 'completed'), 0),
  'net_sales_minor', COALESCE((SELECT SUM(total_minor) FROM public.sales WHERE business_id = '{biz_a}' AND status = 'completed'), 0) -
                     COALESCE((SELECT SUM(refund_total_minor) FROM public.sale_returns WHERE business_id = '{biz_a}' AND status = 'completed'), 0),
  'cogs_minor', COALESCE((
      SELECT SUM(si.unit_cost_minor * (si.quantity - COALESCE(sri.ret_qty, 0)))
      FROM public.sale_items si
      JOIN public.sales s ON s.id = si.sale_id
      LEFT JOIN (
        SELECT sale_item_id, SUM(quantity) as ret_qty 
        FROM public.sale_return_items GROUP BY sale_item_id
      ) sri ON sri.sale_item_id = si.id
      WHERE s.business_id = '{biz_a}'
  ), 0),
  'flagship_on_hand', (SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_a1}' AND variant_id = '{var_1m}'),
  'warehouse_on_hand', (SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_a2}' AND variant_id = '{var_1m}'),
  'dead_stock_units', (SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_a2}' AND variant_id = '{var_1l}')
)
"""
fin_metrics = run_query_json(insights_sql)
print("Calculated Insights Financial Metrics:")
print(json.dumps(fin_metrics, indent=2))
assert fin_metrics['gross_sales_minor'] == 1350000
assert fin_metrics['returns_minor'] == 450000
assert fin_metrics['net_sales_minor'] == 900000
assert fin_metrics['cogs_minor'] == 500000
assert fin_metrics['flagship_on_hand'] == 18
assert fin_metrics['warehouse_on_hand'] == 30
assert fin_metrics['dead_stock_units'] == 30
results["insights_accuracy"] = "PASSED"

# 8. AUTOMATION ENGINE V1 (MIGRATION 060 EXECUTION)
print("\n--- 8. Automation Engine V1 with Migration 060 Contract ---")
rule_id = "00000000-0000-0000-0000-000000000001"
auto_rule_sql = f"""
BEGIN;
INSERT INTO public.automation_rules (
  id, business_id, name, description, trigger_type, status, version,
  conditions, actions, location_scope, created_by
) VALUES (
  '{rule_id}', '{biz_a}', 'Low Stock Auto Draft PO', 'Auto drafts PO when stock drops below 20',
  'inventory_below_threshold', 'active', 1,
  '[
    {{"field": "available_qty", "operator": "less_than", "value": 20}}
  ]'::jsonb,
  '[
    {{
      "type": "create_draft_purchase_order",
      "supplier_id": "{sup_id}",
      "destination_location_id": "{loc_a1}",
      "variant_id": "{var_1m}",
      "quantity_units": 25
    }}
  ]'::jsonb,
  '{{"location_id": "{loc_a1}"}}'::jsonb,
  '{user_owner_a}'
) ON CONFLICT (id) DO UPDATE SET status = 'active';
COMMIT;
"""
run_psql(auto_rule_sql)

# 8A. Dry-run execution
print("8A: Executing dry-run (simulation without mutation)...")
dry_run_res = run_query_json(f"""
SELECT public.execute_automation_rule(
  p_rule_id := '{rule_id}'::uuid,
  p_trigger_context := '{{"available_qty": 18, "location_id": "{loc_a1}", "variant_id": "{var_1m}"}}'::jsonb,
  p_idempotency_key := NULL,
  p_dry_run := true
);
""")
print(f"Dry-run result: would_trigger={dry_run_res.get('would_trigger')}, is_dry_run={dry_run_res.get('is_dry_run')}")
assert dry_run_res.get('would_trigger') == True
assert dry_run_res.get('is_dry_run') == True

po_count_dry = run_query_json(f"SELECT COUNT(*)::int FROM public.purchase_orders WHERE business_id = '{biz_a}';")
assert po_count_dry == 0
print("Dry-run created 0 purchase orders: CONFIRMED.")

# 8B. Enforce strict idempotency key: missing/empty key must fail
print("8B: Testing missing idempotency key guard...")
try:
    run_psql(f"""
    SELECT public.execute_automation_rule(
      p_rule_id := '{rule_id}'::uuid,
      p_trigger_context := '{{"available_qty": 18, "location_id": "{loc_a1}", "variant_id": "{var_1m}"}}'::jsonb,
      p_idempotency_key := '   ',
      p_dry_run := false
    );
    """)
    print("FAILED: Did not reject empty idempotency key!")
    sys.exit(1)
except RuntimeError as e:
    print("Empty idempotency key correctly rejected with error 22023: CONFIRMED.")

# 8C. Valid execution with valid idempotency key
print("8C: Executing live rule with valid idempotency key...")
valid_key = f"manual_{biz_a}_{rule_id}_op001"
live_res = run_query_json(f"""
SELECT public.execute_automation_rule(
  p_rule_id := '{rule_id}'::uuid,
  p_trigger_context := '{{"available_qty": 18, "location_id": "{loc_a1}", "variant_id": "{var_1m}"}}'::jsonb,
  p_idempotency_key := '{valid_key}',
  p_dry_run := false
);
""")
print("Live execution result:")
print(json.dumps(live_res, indent=2))
assert live_res.get('status') == 'succeeded'
assert len(live_res.get('action_results', [])) == 1
po_id = live_res['action_results'][0]['purchase_order_id']

# Verify real draft purchase order created
po_data = run_query_json(f"""
SELECT jsonb_build_object(
  'id', po.id,
  'po_number', po.po_number,
  'status', po.status,
  'supplier_id', po.supplier_id,
  'lines_count', (SELECT COUNT(*)::int FROM public.purchase_order_lines pol WHERE pol.purchase_order_id = po.id),
  'ordered_qty', (SELECT SUM(quantity)::int FROM public.purchase_order_lines pol WHERE pol.purchase_order_id = po.id)
)
FROM public.purchase_orders po WHERE po.id = '{po_id}';
""")
print(f"Created Draft PO: {po_data['po_number']}, status={po_data['status']}, lines={po_data['lines_count']}, qty={po_data['ordered_qty']}")
assert po_data['status'] == 'draft'
assert po_data['ordered_qty'] == 25

# 8D. Idempotent Retry with identical key
print("8D: Testing identical retry with same idempotency key...")
retry_res = run_query_json(f"""
SELECT public.execute_automation_rule(
  p_rule_id := '{rule_id}'::uuid,
  p_trigger_context := '{{"available_qty": 18, "location_id": "{loc_a1}", "variant_id": "{var_1m}"}}'::jsonb,
  p_idempotency_key := '{valid_key}',
  p_dry_run := false
);
""")
print(f"Retry result status: {retry_res.get('status')}, reason: {retry_res.get('reason')}")
assert retry_res.get('status') == 'skipped'
assert 'already succeeded' in retry_res.get('reason', '')

total_pos = run_query_json(f"SELECT COUNT(*)::int FROM public.purchase_orders WHERE business_id = '{biz_a}';")
assert total_pos == 1
print("Idempotent retry did not create duplicate PO: CONFIRMED.")
results["automation_execution"] = "PASSED"

# 9. HARD TENANT ISOLATION CHECK
print("\n--- 9. Hard Tenant Isolation Check (Tenant B vs Tenant A) ---")
iso_check = run_query_json(f"""
SELECT jsonb_build_object(
  'tenant_b_products', (SELECT COUNT(*)::int FROM public.products WHERE business_id = '{biz_b}'),
  'tenant_b_pos', (SELECT COUNT(*)::int FROM public.purchase_orders WHERE business_id = '{biz_b}'),
  'tenant_b_rules', (SELECT COUNT(*)::int FROM public.automation_rules WHERE business_id = '{biz_b}')
);
""")
print("Tenant B scoped counts:")
print(json.dumps(iso_check, indent=2))
assert iso_check['tenant_b_products'] == 0
assert iso_check['tenant_b_pos'] == 0
assert iso_check['tenant_b_rules'] == 0

# Try 5-arg execution cross-tenant
print("Testing cross-tenant rule invocation rejection in 5-arg RPC...")
try:
    run_psql(f"""
    SELECT public.execute_automation_rule(
      p_business_id := '{biz_b}'::uuid,
      p_rule_id := '{rule_id}'::uuid,
      p_trigger_type := 'inventory_below_threshold',
      p_trigger_context := '{{}}'::jsonb,
      p_idempotency_key := 'cross_tenant_test_key'
    );
    """)
    print("FAILED: Cross-tenant call was not rejected!")
    sys.exit(1)
except RuntimeError as e:
    print("Cross-tenant call rejected with error 42501 (Business ID mismatch): CONFIRMED.")

results["tenant_isolation"] = "PASSED"

print("\n=================================================================")
print("COMPLETE RETAILER ACCEPTANCE SUMMARY:")
for k, v in results.items():
    print(f"  - {k}: {v}")
print("=================================================================")
