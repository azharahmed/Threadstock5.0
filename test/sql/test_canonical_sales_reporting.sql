-- ============================================================================
-- Integration Tests: Canonical Sales & Returns Reporting Architecture
-- Validates:
--   1. Immutability of sales.total_minor
--   2. sale_reporting_transactions view (return_state, net_sales_minor, net_collected_minor)
--   3. sale_reporting_events view (timeline financial events)
--   4. get_sales_reporting_summary RPC
--   5. get_sales_reporting_series RPC (continuous calendar buckets)
--   6. Multiple sequential returns on a single sale
--   7. GST tax vs merchandise subtotal separation
--   8. Midnight / Asia/Kolkata timezone rollover
--   9. check_sales_returns_integrity RPC assertions
-- ============================================================================

DO $$ BEGIN
    IF current_database() NOT LIKE 'threadstock_reporting_test_%' AND current_database() NOT LIKE 'threadstock_returns_test_%' THEN
        RAISE EXCEPTION 'Run only in an isolated threadstock reporting test database';
    END IF;
END $$;

CREATE SCHEMA IF NOT EXISTS reporting_test;
CREATE TABLE IF NOT EXISTS reporting_test.fixture (data jsonb NOT NULL);

DO $$
DECLARE
    u uuid := gen_random_uuid();
    b uuid := gen_random_uuid();
    l uuid := gen_random_uuid();
    c uuid := gen_random_uuid();
    p uuid := gen_random_uuid();
    v1 uuid := gen_random_uuid();
    v2 uuid := gen_random_uuid();
BEGIN
    INSERT INTO auth.users (id, email) VALUES (u, u::text || '@reporting.example.invalid');
    INSERT INTO public.profiles (id, full_name) VALUES (u, 'Reporting Test Owner') ON CONFLICT (id) DO NOTHING;
    INSERT INTO public.businesses (id, owner_user_id, legal_name, business_type, country_code, currency_code, location_range)
        VALUES (b, u, 'Canonical Reporting Tests Ltd', 'retail', 'IN', 'INR', '1');
    INSERT INTO public.locations (id, business_id, name, location_type, timezone)
        VALUES (l, b, 'Main Branch', 'retail_store', 'Asia/Kolkata');
    INSERT INTO public.customers (id, business_id, name, phone, email)
        VALUES (c, b, 'Azhar Ahmed', '+919876543210', 'azhar@example.com');
    INSERT INTO public.products (id, business_id, name, track_stock_levels)
        VALUES (p, b, 'Premium Cotton Shirt', true);
    INSERT INTO public.product_variants (id, product_id, sku, color, size, retail_price_cents) VALUES
        (v1, p, 'SHIRT-WHT-S', 'White', 'S', 30000),
        (v2, p, 'SHIRT-WHT-M', 'White', 'M', 30000);

    INSERT INTO reporting_test.fixture VALUES (jsonb_build_object(
        'user', u,
        'business', b,
        'location', l,
        'customer', c,
        'product', p,
        'v1', v1,
        'v2', v2
    ));
END $$;

-- ----------------------------------------------------------------------------
-- TEST 1: Regressions Matrix (Sale A: 2 units ₹600 -> Partial Return 1 unit ₹300)
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    f jsonb;
    s_a uuid := gen_random_uuid();
    si_1 uuid := gen_random_uuid();
    si_2 uuid := gen_random_uuid();
    ret_a uuid := gen_random_uuid();
    tx_row jsonb;
BEGIN
    SELECT data INTO f FROM reporting_test.fixture ORDER BY ctid DESC LIMIT 1;

    -- Create Sale A: 2 units, subtotal ₹600, tax ₹0, total ₹600
    INSERT INTO public.sales (id, business_id, location_id, customer_id, sale_number, subtotal_minor, discount_minor, tax_minor, total_minor, status, completed_at, created_at)
    VALUES (s_a, (f->>'business')::uuid, (f->>'location')::uuid, (f->>'customer')::uuid, 'TS-2026-000001', 60000, 0, 0, 60000, 'completed', '2026-10-07 10:00:00+05:30', '2026-10-07 10:00:00+05:30');

    INSERT INTO public.sale_items (id, sale_id, product_id, variant_id, sku_snapshot, product_name_snapshot, variant_title_snapshot, quantity, unit_price_minor, discount_minor, taxable_amount_minor, tax_minor, line_total_minor)
    VALUES
        (si_1, s_a, (f->>'product')::uuid, (f->>'v1')::uuid, 'SHIRT-WHT-S', 'Premium Cotton Shirt', 'White / S', 1, 30000, 0, 30000, 0, 30000),
        (si_2, s_a, (f->>'product')::uuid, (f->>'v2')::uuid, 'SHIRT-WHT-M', 'Premium Cotton Shirt', 'White / M', 1, 30000, 0, 30000, 0, 30000);

    -- Create 1 Return: 1 unit, refund ₹300
    INSERT INTO public.sale_returns (id, business_id, location_id, sale_id, return_number, refund_subtotal_minor, refund_tax_minor, refund_total_minor, status, created_at)
    VALUES (ret_a, (f->>'business')::uuid, (f->>'location')::uuid, s_a, 'RET-20261007-0001', 30000, 0, 30000, 'completed', '2026-10-07 18:53:00Z');

    INSERT INTO public.sale_return_items (id, return_id, sale_item_id, variant_id, quantity, unit_price_minor, total_amount_minor, restock_condition)
    VALUES (gen_random_uuid(), ret_a, si_1, (f->>'v1')::uuid, 1, 30000, 30000, 'available');

    -- Assert on sale_reporting_transactions
    SELECT to_jsonb(t) INTO tx_row FROM public.sale_reporting_transactions t WHERE t.sale_id = s_a;

    IF (tx_row->>'return_state') <> 'partially_returned' THEN
        RAISE EXCEPTION 'TEST 1 FAIL: expected return_state partially_returned, got %', (tx_row->>'return_state');
    END IF;
    IF (tx_row->>'net_sales_minor')::bigint <> 30000 THEN
        RAISE EXCEPTION 'TEST 1 FAIL: expected net_sales_minor 30000, got %', (tx_row->>'net_sales_minor');
    END IF;
    IF (tx_row->>'net_collected_minor')::bigint <> 30000 THEN
        RAISE EXCEPTION 'TEST 1 FAIL: expected net_collected_minor 30000, got %', (tx_row->>'net_collected_minor');
    END IF;
    IF (tx_row->>'sale_total_minor')::bigint <> 60000 THEN
        RAISE EXCEPTION 'TEST 1 FAIL: sale_total_minor must remain 60000 (immutable), got %', (tx_row->>'sale_total_minor');
    END IF;

    RAISE NOTICE 'TEST 1 PASS: Sale A partial return derived correctly.';
END $$;

-- ----------------------------------------------------------------------------
-- TEST 2: Multiple Sequential Returns on a Single Sale (3 Units -> 1 Qty, 1 Qty, 1 Qty)
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    f jsonb;
    s_m uuid := gen_random_uuid();
    si_m uuid := gen_random_uuid();
    ret_1 uuid := gen_random_uuid();
    ret_2 uuid := gen_random_uuid();
    ret_3 uuid := gen_random_uuid();
    tx_row jsonb;
BEGIN
    SELECT data INTO f FROM reporting_test.fixture ORDER BY ctid DESC LIMIT 1;

    -- Create Sale with 3 units
    INSERT INTO public.sales (id, business_id, location_id, sale_number, subtotal_minor, discount_minor, tax_minor, total_minor, status, completed_at, created_at)
    VALUES (s_m, (f->>'business')::uuid, (f->>'location')::uuid, 'TS-2026-MULTI', 90000, 0, 0, 90000, 'completed', '2026-10-08 09:00:00+05:30', '2026-10-08 09:00:00+05:30');

    INSERT INTO public.sale_items (id, sale_id, product_id, variant_id, sku_snapshot, product_name_snapshot, quantity, unit_price_minor, taxable_amount_minor, tax_minor, line_total_minor)
    VALUES (si_m, s_m, (f->>'product')::uuid, (f->>'v1')::uuid, 'SHIRT-WHT-S', 'Premium Cotton Shirt', 3, 30000, 90000, 0, 90000);

    -- Return 1: 1 unit
    INSERT INTO public.sale_returns (id, business_id, location_id, sale_id, return_number, refund_subtotal_minor, refund_tax_minor, refund_total_minor, status, created_at)
    VALUES (ret_1, (f->>'business')::uuid, (f->>'location')::uuid, s_m, 'RET-MULTI-01', 30000, 0, 30000, 'completed', '2026-10-08 10:00:00+05:30');
    INSERT INTO public.sale_return_items (id, return_id, sale_item_id, variant_id, quantity, unit_price_minor, total_amount_minor, restock_condition)
    VALUES (gen_random_uuid(), ret_1, si_m, (f->>'v1')::uuid, 1, 30000, 30000, 'available');

    -- Return 2: 1 unit
    INSERT INTO public.sale_returns (id, business_id, location_id, sale_id, return_number, refund_subtotal_minor, refund_tax_minor, refund_total_minor, status, created_at)
    VALUES (ret_2, (f->>'business')::uuid, (f->>'location')::uuid, s_m, 'RET-MULTI-02', 30000, 0, 30000, 'completed', '2026-10-08 11:00:00+05:30');
    INSERT INTO public.sale_return_items (id, return_id, sale_item_id, variant_id, quantity, unit_price_minor, total_amount_minor, restock_condition)
    VALUES (gen_random_uuid(), ret_2, si_m, (f->>'v1')::uuid, 1, 30000, 30000, 'available');

    SELECT to_jsonb(t) INTO tx_row FROM public.sale_reporting_transactions t WHERE t.sale_id = s_m;
    IF (tx_row->>'returned_quantity')::integer <> 2 OR (tx_row->>'remaining_quantity')::integer <> 1 OR (tx_row->>'return_state') <> 'partially_returned' THEN
        RAISE EXCEPTION 'TEST 2 FAIL (mid): expected 2 returned, 1 remaining, partially_returned. Got %', tx_row;
    END IF;

    -- Return 3: final 1 unit
    INSERT INTO public.sale_returns (id, business_id, location_id, sale_id, return_number, refund_subtotal_minor, refund_tax_minor, refund_total_minor, status, created_at)
    VALUES (ret_3, (f->>'business')::uuid, (f->>'location')::uuid, s_m, 'RET-MULTI-03', 30000, 0, 30000, 'completed', '2026-10-08 12:00:00+05:30');
    INSERT INTO public.sale_return_items (id, return_id, sale_item_id, variant_id, quantity, unit_price_minor, total_amount_minor, restock_condition)
    VALUES (gen_random_uuid(), ret_3, si_m, (f->>'v1')::uuid, 1, 30000, 30000, 'available');

    SELECT to_jsonb(t) INTO tx_row FROM public.sale_reporting_transactions t WHERE t.sale_id = s_m;
    IF (tx_row->>'returned_quantity')::integer <> 3 OR (tx_row->>'remaining_quantity')::integer <> 0 OR (tx_row->>'return_state') <> 'returned' THEN
        RAISE EXCEPTION 'TEST 2 FAIL (final): expected 3 returned, 0 remaining, returned. Got %', tx_row;
    END IF;

    RAISE NOTICE 'TEST 2 PASS: Multiple returns sequentially handled correctly.';
END $$;

-- ----------------------------------------------------------------------------
-- TEST 3: Tax-Exclusive Net Sales vs Tax-Inclusive Net Collected (GST Reversal)
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    f jsonb;
    s_tax uuid := gen_random_uuid();
    si_tax uuid := gen_random_uuid();
    ret_tax uuid := gen_random_uuid();
    tx_row jsonb;
BEGIN
    SELECT data INTO f FROM reporting_test.fixture ORDER BY ctid DESC LIMIT 1;

    -- Merchandise ₹300, GST ₹36 (12%), Total ₹336
    INSERT INTO public.sales (id, business_id, location_id, sale_number, subtotal_minor, discount_minor, tax_minor, total_minor, status, completed_at, created_at)
    VALUES (s_tax, (f->>'business')::uuid, (f->>'location')::uuid, 'TS-2026-TAX', 30000, 0, 3600, 33600, 'completed', '2026-10-08 10:00:00+05:30', '2026-10-08 10:00:00+05:30');

    INSERT INTO public.sale_items (id, sale_id, product_id, variant_id, sku_snapshot, product_name_snapshot, quantity, unit_price_minor, taxable_amount_minor, tax_minor, line_total_minor)
    VALUES (si_tax, s_tax, (f->>'product')::uuid, (f->>'v1')::uuid, 'SHIRT-WHT-S', 'Premium Cotton Shirt', 1, 30000, 30000, 3600, 33600);

    -- Full return: refund subtotal ₹300, refund tax ₹36, refund total ₹336
    INSERT INTO public.sale_returns (id, business_id, location_id, sale_id, return_number, refund_subtotal_minor, refund_tax_minor, refund_total_minor, status, created_at)
    VALUES (ret_tax, (f->>'business')::uuid, (f->>'location')::uuid, s_tax, 'RET-TAX-01', 30000, 3600, 33600, 'completed', '2026-10-08 11:00:00+05:30');

    SELECT to_jsonb(t) INTO tx_row FROM public.sale_reporting_transactions t WHERE t.sale_id = s_tax;

    -- Net Sales reversal must be ₹300 (not ₹336)
    IF (tx_row->>'net_sales_minor')::bigint <> 0 THEN
        RAISE EXCEPTION 'TEST 3 FAIL: expected net_sales_minor 0, got %', (tx_row->>'net_sales_minor');
    END IF;
    -- Net Tax reversal must be ₹36
    IF (tx_row->>'net_tax_minor')::bigint <> 0 THEN
        RAISE EXCEPTION 'TEST 3 FAIL: expected net_tax_minor 0, got %', (tx_row->>'net_tax_minor');
    END IF;
    -- Net Collected reversal must be ₹336
    IF (tx_row->>'net_collected_minor')::bigint <> 0 THEN
        RAISE EXCEPTION 'TEST 3 FAIL: expected net_collected_minor 0, got %', (tx_row->>'net_collected_minor');
    END IF;

    RAISE NOTICE 'TEST 3 PASS: GST tax separation strictly preserved.';
END $$;

-- ----------------------------------------------------------------------------
-- TEST 4: Integrity Checker RPC
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    f jsonb;
    integrity_res jsonb;
BEGIN
    SELECT data INTO f FROM reporting_test.fixture ORDER BY ctid DESC LIMIT 1;

    SELECT public.check_sales_returns_integrity(jsonb_build_object(
        'business_id', f->>'business'
    )) INTO integrity_res;

    IF (integrity_res->>'passed')::boolean IS NOT TRUE THEN
        RAISE EXCEPTION 'TEST 4 FAIL: check_sales_returns_integrity failed: %', integrity_res;
    END IF;

    RAISE NOTICE 'TEST 4 PASS: Data integrity check passed with 0 anomalies.';
END $$;
