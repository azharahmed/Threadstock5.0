BEGIN TRANSACTION READ ONLY;

-- ==============================================================================
-- PART 1: Standard Stage 6 Tier B Business Invariants (11 Scopes)
-- ==============================================================================

-- 1. Accepted Target Transfer Row (227c7b48-b607-45cc-85f2-bacd0aff6311)
SELECT id, business_id, source_location_id, destination_location_id, status, created_at, updated_at
FROM public.stock_transfers
WHERE id = '227c7b48-b607-45cc-85f2-bacd0aff6311';

-- 2. Accepted Target Transfer Lines (expected: quantity 5, received 4, recovered 1)
SELECT id, transfer_id, business_id, variant_id, product_name, sku, quantity, received_quantity, recovered_quantity
FROM public.stock_transfer_lines
WHERE transfer_id = '227c7b48-b607-45cc-85f2-bacd0aff6311'
ORDER BY id;

-- 3. Accepted Target Transfer Actual Inventory Ledger Rows (compare row identities and delta values)
SELECT id, business_id, location_id, variant_id, event_type, quantity_delta, reference_id, metadata, created_at
FROM public.inventory_ledger
WHERE reference_id = '227c7b48-b607-45cc-85f2-bacd0aff6311'
   OR metadata->>'transfer_id' = '227c7b48-b607-45cc-85f2-bacd0aff6311'
ORDER BY created_at ASC;

-- 4. Accepted Target Transfer Actual Recovery Record (compare row identities and recovery values)
SELECT id, request_id, business_id, transfer_id, line_id, quantity, recovery_notes, recovered_at
FROM public.stock_transfer_recoveries
WHERE transfer_id = '227c7b48-b607-45cc-85f2-bacd0aff6311'
ORDER BY id;

-- 5. Conserved Stock Balances for Cashmere Knit Cardigan (CKC-CRM-M)
SELECT location_id, available_qty, damaged_qty
FROM public.inventory_balances
WHERE business_id = '11111111-1111-1111-1111-111111111111'
  AND variant_id = '77777777-7777-7777-7777-777777777777'
ORDER BY location_id;

-- 6. Protected Silk Trench Coat Balances (Mayfair Flagship: 95 available, 15 damaged)
SELECT location_id, variant_id, available_qty, damaged_qty
FROM public.inventory_balances
WHERE variant_id = 'dddd9999-eeee-ffff-0000-179198600006'
  AND location_id = 'aaaa9999-bbbb-cccc-dddd-179198600006';

-- 7. Pilot Tenant Table Counts (20 transfers, 51 ledger rows)
SELECT 
  (SELECT count(*) FROM public.stock_transfers WHERE business_id = '11111111-1111-1111-1111-111111111111') as pilot_transfers_count,
  (SELECT count(*) FROM public.inventory_ledger WHERE business_id = '11111111-1111-1111-1111-111111111111') as pilot_ledger_count;

-- 8. Protected Non-Transfer Business Entity Counts (22 POs, 1 supplier, 1 sale, 1 customer, 1 return)
SELECT 
  (SELECT count(*) FROM public.purchase_orders WHERE business_id = '11111111-1111-1111-1111-111111111111') as purchase_orders_count,
  (SELECT count(*) FROM public.suppliers WHERE business_id = '11111111-1111-1111-1111-111111111111') as suppliers_count,
  (SELECT count(*) FROM public.sales WHERE business_id = '11111111-1111-1111-1111-111111111111') as sales_count,
  (SELECT count(*) FROM public.customers WHERE business_id = '11111111-1111-1111-1111-111111111111') as customers_count,
  (SELECT count(*) FROM public.sale_returns WHERE business_id = '11111111-1111-1111-1111-111111111111') as sale_returns_count;

-- 9. Retained Historical Fixture Counts (3/3/3/3 per accepted Stage 4 reconciliation)
SELECT 
  (SELECT count(*) FROM public.products WHERE name LIKE '%eded8c18%') as eded8c18_products,
  (SELECT count(*) FROM public.products WHERE name LIKE '%7781abac%') as r7781abac_products,
  (SELECT count(*) FROM public.product_variants pv JOIN public.products p ON p.id = pv.product_id WHERE p.name LIKE '%eded8c18%') as eded8c18_variants,
  (SELECT count(*) FROM public.product_variants pv JOIN public.products p ON p.id = pv.product_id WHERE p.name LIKE '%7781abac%') as r7781abac_variants;

-- 10. Retained Historical Fixture Detailed Identifiers & Tenant Ownership
SELECT p.id as product_id, p.business_id, p.name as product_name, pv.id as variant_id, pv.sku
FROM public.products p
JOIN public.product_variants pv ON pv.product_id = p.id
WHERE p.name LIKE '%eded8c18%' OR p.name LIKE '%7781abac%'
ORDER BY p.name, pv.sku;

-- 11. Ordinary Pilot Tenant Products (treated separately from retained historical fixtures)
SELECT id, business_id, name, created_at
FROM public.products
WHERE business_id = '11111111-1111-1111-1111-111111111111'
ORDER BY name;

-- ==============================================================================
-- PART 2: Permitted Onboarding Entities for Pilot Business
-- ==============================================================================

-- 12. Pilot Business Commerce Profile (Budget: exactly 1 row added post-session)
SELECT business_id, sales_channels, preferred_payment_terms, tax_system, gst_registered, gstin
FROM public.business_commerce_profiles
WHERE business_id = '11111111-1111-1111-1111-111111111111';

-- 13. Pilot Onboarding Session (Budget: exactly 1 row added post-session)
SELECT id, business_id, user_id, current_step, status, inventory_start_method, team_setup_status
FROM public.onboarding_sessions
WHERE business_id = '11111111-1111-1111-1111-111111111111';

-- ==============================================================================
-- PART 3: Exact Row Transaction Identifiers (xmin) and Timestamps on Protected Records
-- ==============================================================================

-- 14. Pilot Business Row Integrity
SELECT id, xmin, updated_at
FROM public.businesses
WHERE id = '11111111-1111-1111-1111-111111111111';

-- 15. Pilot Locations Row Integrity
SELECT id, xmin, updated_at
FROM public.locations
WHERE business_id = '11111111-1111-1111-1111-111111111111'
ORDER BY name;

-- 16. Pilot Products Row Integrity
SELECT id, xmin, created_at
FROM public.products
WHERE business_id = '11111111-1111-1111-1111-111111111111'
ORDER BY name;

-- 17. Pilot Membership Row Integrity
SELECT id, xmin, updated_at
FROM public.memberships
WHERE business_id = '11111111-1111-1111-1111-111111111111';

-- 18. Pilot Inventory Balances Row Integrity
SELECT location_id, variant_id, xmin, available_qty, damaged_qty
FROM public.inventory_balances
WHERE business_id = '11111111-1111-1111-1111-111111111111'
ORDER BY location_id;

COMMIT;
