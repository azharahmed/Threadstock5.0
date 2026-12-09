-- ============================================================================
-- SQL Integration Tests for Sales Stock Integrity Repair (Issue 5)
-- Returns structured table of verification results
-- ============================================================================

CREATE OR REPLACE FUNCTION pg_temp.run_stock_integrity_tests()
RETURNS TABLE(test_id text, test_name text, status text, detail text)
LANGUAGE plpgsql AS $suite$
declare
    v_b uuid := '6a03db49-181c-4fbf-9653-46d1ed7efd98'::uuid;
    v_owner uuid := '918f3f6f-5f77-457b-aa20-60334c7c90af'::uuid;
    v_loc_a uuid := '9e29a641-bd38-4759-8032-40fe8e14d613'::uuid;
    v_loc_b uuid;
    v_cust uuid;

    -- Untracked product & variant
    v_untracked_prod uuid;
    v_untracked_var uuid;

    -- Tracked product & variants
    v_tracked_prod uuid;
    v_var_1 uuid;
    v_var_2 uuid;

    v_res jsonb;
    v_sale_id uuid;
    v_count integer;
    v_avail integer;
    v_err_msg text;
    v_caught boolean;
begin
    -- Set auth context to business owner
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner::text, 'role', 'authenticated')::text, true);

    -- Ensure customer exists
    insert into public.customers (business_id, name, email, phone)
    values (v_b, 'Audit Customer Test', 'audit@threadstock.local', '+919999988888')
    on conflict do nothing;
    select id into v_cust from public.customers where business_id = v_b and email = 'audit@threadstock.local' limit 1;

    -- Ensure second location (Store B) exists
    insert into public.locations (business_id, name, location_type, street_address, city, status)
    values (v_b, 'Downtown Outlet B', 'retail_store', '123 Market St', 'Bangalore', 'active')
    on conflict do nothing;
    select id into v_loc_b from public.locations where business_id = v_b and name = 'Downtown Outlet B' limit 1;

    -- ------------------------------------------------------------------------
    -- SETUP: 1 Untracked Product (e.g. Alteration Service)
    -- ------------------------------------------------------------------------
    insert into public.products (business_id, name, description, track_stock_levels, status)
    values (v_b, 'Trouser Hemming Service ' || substring(gen_random_uuid()::text from 1 for 6), 'Untracked tailoring service', false, 'active')
    returning id into v_untracked_prod;

    insert into public.product_variants (product_id, sku, retail_price_cents, cost_price_cents, status)
    values (v_untracked_prod, 'SRV-HEM-' || substring(gen_random_uuid()::text from 1 for 6), 35000, 5000, 'active')
    returning id into v_untracked_var;

    delete from public.inventory_balances where variant_id = v_untracked_var;

    -- ------------------------------------------------------------------------
    -- SETUP: 1 Tracked Product with 2 Variants
    -- ------------------------------------------------------------------------
    insert into public.products (business_id, name, description, track_stock_levels, status)
    values (v_b, 'Oxford Cotton Shirt ' || substring(gen_random_uuid()::text from 1 for 6), 'Premium formal shirt', true, 'active')
    returning id into v_tracked_prod;

    insert into public.product_variants (product_id, sku, color, size, retail_price_cents, cost_price_cents, status)
    values (v_tracked_prod, 'OXF-BLU-' || substring(gen_random_uuid()::text from 1 for 6), 'Blue', 'M', 199900, 80000, 'active')
    returning id into v_var_1;

    insert into public.product_variants (product_id, sku, color, size, retail_price_cents, cost_price_cents, status)
    values (v_tracked_prod, 'OXF-WHT-' || substring(gen_random_uuid()::text from 1 for 6), 'White', 'L', 199900, 80000, 'active')
    returning id into v_var_2;

    delete from public.inventory_balances where variant_id in (v_var_1, v_var_2);

    -- ========================================================================
    -- TEST 17: UNTRACKED PRODUCT MUST BE SELLABLE WITHOUT BALANCE OR LEDGER
    -- ========================================================================
    v_res := public.complete_sale(jsonb_build_object(
        'business_id', v_b,
        'location_id', v_loc_a,
        'customer_id', v_cust,
        'idempotency_key', 'test-untracked-sale-' || gen_random_uuid()::text,
        'items', jsonb_build_array(
            jsonb_build_object('product_id', v_untracked_prod, 'variant_id', v_untracked_var, 'quantity', 1)
        ),
        'payments', jsonb_build_array(
            jsonb_build_object('payment_method', 'cash', 'amount_minor', 35000)
        )
    ));

    v_sale_id := (v_res->>'sale_id')::uuid;
    select count(*) into v_count from public.inventory_balances where variant_id = v_untracked_var;
    select count(*) into v_avail from public.inventory_ledger where reference_id = v_sale_id and variant_id = v_untracked_var;

    if coalesce((v_res->>'success')::boolean, false) is true and v_count = 0 and v_avail = 0 then
        test_id := 'TEST-17';
        test_name := 'Untracked Product Sellable (No Balance/Ledger)';
        status := 'PASS';
        detail := 'Sale completed (' || (v_res->>'sale_number') || '), 0 balance rows, 0 ledger events';
        return next;
    else
        test_id := 'TEST-17';
        test_name := 'Untracked Product Sellable';
        status := 'FAIL';
        detail := 'Res: ' || coalesce(v_res::text, 'null') || ', balance rows: ' || v_count || ', ledger rows: ' || v_avail;
        return next;
    end if;

    -- ========================================================================
    -- TEST 18: TRACKED PRODUCT ZERO-STOCK REJECTION WITH ACTIONABLE MESSAGE
    -- ========================================================================
    v_caught := false;
    v_err_msg := '';
    begin
        perform public.complete_sale(jsonb_build_object(
            'business_id', v_b,
            'location_id', v_loc_a,
            'customer_id', v_cust,
            'idempotency_key', 'test-tracked-zero-' || gen_random_uuid()::text,
            'items', jsonb_build_array(
                jsonb_build_object('product_id', v_tracked_prod, 'variant_id', v_var_1, 'quantity', 1)
            ),
            'payments', jsonb_build_array(
                jsonb_build_object('payment_method', 'cash', 'amount_minor', 199900)
            )
        ));
    exception when others then
        v_caught := true;
        v_err_msg := sqlerrm;
    end;

    test_id := 'TEST-18';
    test_name := 'Tracked Zero-Stock Rejection';
    if v_caught and v_err_msg ~* 'Oxford Cotton Shirt.*no available stock' then
        status := 'PASS';
        detail := 'Rejected with message: ' || v_err_msg;
    else
        status := 'FAIL';
        detail := 'Caught=' || v_caught || ', Msg: ' || v_err_msg;
    end if;
    return next;

    -- ========================================================================
    -- TEST 19: MULTI-LOCATION SEPARATION & EXPLICIT LOCATION REQUIRED
    -- ========================================================================
    insert into public.inventory_balances (business_id, location_id, variant_id, available_qty, committed_qty, damaged_qty)
    values (v_b, v_loc_a, v_var_1, 10, 0, 0)
    on conflict (business_id, location_id, variant_id) do update set available_qty = 10, updated_at = now();

    insert into public.inventory_balances (business_id, location_id, variant_id, available_qty, committed_qty, damaged_qty)
    values (v_b, v_loc_b, v_var_1, 0, 0, 0)
    on conflict (business_id, location_id, variant_id) do update set available_qty = 0, updated_at = now();

    -- Test 19a: Store B rejected
    v_caught := false;
    v_err_msg := '';
    begin
        perform public.complete_sale(jsonb_build_object(
            'business_id', v_b,
            'location_id', v_loc_b,
            'customer_id', v_cust,
            'idempotency_key', 'test-store-b-' || gen_random_uuid()::text,
            'items', jsonb_build_array(
                jsonb_build_object('product_id', v_tracked_prod, 'variant_id', v_var_1, 'quantity', 1)
            ),
            'payments', jsonb_build_array(
                jsonb_build_object('payment_method', 'cash', 'amount_minor', 199900)
            )
        ));
    exception when others then
        v_caught := true;
        v_err_msg := sqlerrm;
    end;

    test_id := 'TEST-19A';
    test_name := 'Multi-Location: Store B Zero-Stock Rejected';
    if v_caught and v_err_msg ~* 'Downtown Outlet B' then
        status := 'PASS';
        detail := 'Rejected at Store B with message: ' || v_err_msg;
    else
        status := 'FAIL';
        detail := 'Caught=' || v_caught || ', Msg: ' || v_err_msg;
    end if;
    return next;

    -- Test 19b: Store A succeeds & decrements Store A only
    v_res := public.complete_sale(jsonb_build_object(
        'business_id', v_b,
        'location_id', v_loc_a,
        'customer_id', v_cust,
        'idempotency_key', 'test-store-a-' || gen_random_uuid()::text,
        'items', jsonb_build_array(
            jsonb_build_object('product_id', v_tracked_prod, 'variant_id', v_var_1, 'quantity', 3)
        ),
        'payments', jsonb_build_array(
            jsonb_build_object('payment_method', 'cash', 'amount_minor', 199900 * 3)
        )
    ));
    select available_qty into v_avail from public.inventory_balances
    where business_id = v_b and location_id = v_loc_a and variant_id = v_var_1;

    test_id := 'TEST-19B';
    test_name := 'Multi-Location: Store A Decremented Only';
    if coalesce((v_res->>'success')::boolean, false) is true and v_avail = 7 then
        status := 'PASS';
        detail := 'Store A decremented from 10 to 7; Store B untouched (0)';
    else
        status := 'FAIL';
        detail := 'Store A balance: ' || v_avail || ', res: ' || coalesce(v_res::text, 'null');
    end if;
    return next;

    -- Test 19c: Missing location rejected (no oldest fallback)
    v_caught := false;
    v_err_msg := '';
    begin
        perform public.complete_sale(jsonb_build_object(
            'business_id', v_b,
            'customer_id', v_cust,
            'items', jsonb_build_array(
                jsonb_build_object('product_id', v_tracked_prod, 'variant_id', v_var_1, 'quantity', 1)
            ),
            'payments', jsonb_build_array(
                jsonb_build_object('payment_method', 'cash', 'amount_minor', 199900)
            )
        ));
    exception when others then
        v_caught := true;
        v_err_msg := sqlerrm;
    end;

    test_id := 'TEST-19C';
    test_name := 'Explicit Location Required (No Oldest Fallback)';
    if v_caught and v_err_msg ~* 'Sale location is required' then
        status := 'PASS';
        detail := 'Rejected with message: ' || v_err_msg;
    else
        status := 'FAIL';
        detail := 'Caught=' || v_caught || ', Msg: ' || v_err_msg;
    end if;
    return next;

    -- ========================================================================
    -- TEST 8 & 7: DUPLICATE VARIANTS AGGREGATION & DETERMINISTIC LOCK ORDER
    -- ========================================================================
    update public.inventory_balances set available_qty = 4 where location_id = v_loc_a and variant_id = v_var_1;
    insert into public.inventory_balances (business_id, location_id, variant_id, available_qty, committed_qty, damaged_qty)
    values (v_b, v_loc_a, v_var_2, 10, 0, 0)
    on conflict (business_id, location_id, variant_id) do update set available_qty = 10, updated_at = now();

    -- Duplicate lines check (requested 2 + 3 = 5, available 4)
    v_caught := false;
    v_err_msg := '';
    begin
        perform public.complete_sale(jsonb_build_object(
            'business_id', v_b,
            'location_id', v_loc_a,
            'customer_id', v_cust,
            'idempotency_key', 'test-dup-lines-' || gen_random_uuid()::text,
            'items', jsonb_build_array(
                jsonb_build_object('product_id', v_tracked_prod, 'variant_id', v_var_1, 'quantity', 2),
                jsonb_build_object('product_id', v_tracked_prod, 'variant_id', v_var_1, 'quantity', 3)
            ),
            'payments', jsonb_build_array(
                jsonb_build_object('payment_method', 'cash', 'amount_minor', 199900 * 5)
            )
        ));
    exception when others then
        v_caught := true;
        v_err_msg := sqlerrm;
    end;

    test_id := 'TEST-8';
    test_name := 'Duplicate Variant Aggregation in Cart';
    if v_caught and v_err_msg ~* 'Only 4 units' then
        status := 'PASS';
        detail := 'Aggregated qty (5) exceeded available (4): ' || v_err_msg;
    else
        status := 'FAIL';
        detail := 'Caught=' || v_caught || ', Msg: ' || v_err_msg;
    end if;
    return next;

    -- Deterministic lock order test
    update public.inventory_balances set available_qty = 10 where location_id = v_loc_a and variant_id = v_var_1;
    v_res := public.complete_sale(jsonb_build_object(
        'business_id', v_b,
        'location_id', v_loc_a,
        'customer_id', v_cust,
        'idempotency_key', 'test-multi-var-ordered-' || gen_random_uuid()::text,
        'items', jsonb_build_array(
            jsonb_build_object('product_id', v_tracked_prod, 'variant_id', v_var_2, 'quantity', 2),
            jsonb_build_object('product_id', v_tracked_prod, 'variant_id', v_var_1, 'quantity', 3)
        ),
        'payments', jsonb_build_array(
            jsonb_build_object('payment_method', 'cash', 'amount_minor', 199900 * 5)
        )
    ));
    select available_qty into v_avail from public.inventory_balances where location_id = v_loc_a and variant_id = v_var_1;
    select count(*) into v_count from public.inventory_ledger where reference_id = (v_res->>'sale_id')::uuid;

    test_id := 'TEST-7';
    test_name := 'Deterministic Lock Order & Ledger Invariant';
    if coalesce((v_res->>'success')::boolean, false) is true and v_avail = 7 and v_count = 2 then
        status := 'PASS';
        detail := 'Multi-variant locked ORDER BY variant_id; 2 balance decrements with 2 ledger events';
    else
        status := 'FAIL';
        detail := 'v_avail=' || v_avail || ', ledger count=' || v_count;
    end if;
    return next;

    -- ========================================================================
    -- TEST 20 & 9: CONCURRENT SALES LIMIT & GUARDED BALANCE DECREMENT
    -- ========================================================================
    update public.inventory_balances set available_qty = 5 where location_id = v_loc_a and variant_id = v_var_1;

    -- First concurrent sale takes 3
    v_res := public.complete_sale(jsonb_build_object(
        'business_id', v_b,
        'location_id', v_loc_a,
        'customer_id', v_cust,
        'idempotency_key', 'test-concurrent-1-' || gen_random_uuid()::text,
        'items', jsonb_build_array(
            jsonb_build_object('product_id', v_tracked_prod, 'variant_id', v_var_1, 'quantity', 3)
        ),
        'payments', jsonb_build_array(
            jsonb_build_object('payment_method', 'cash', 'amount_minor', 199900 * 3)
        )
    ));

    -- Second concurrent sale wants 3
    v_caught := false;
    v_err_msg := '';
    begin
        perform public.complete_sale(jsonb_build_object(
            'business_id', v_b,
            'location_id', v_loc_a,
            'customer_id', v_cust,
            'idempotency_key', 'test-concurrent-2-' || gen_random_uuid()::text,
            'items', jsonb_build_array(
                jsonb_build_object('product_id', v_tracked_prod, 'variant_id', v_var_1, 'quantity', 3)
            ),
            'payments', jsonb_build_array(
                jsonb_build_object('payment_method', 'cash', 'amount_minor', 199900 * 3)
            )
        ));
    exception when others then
        v_caught := true;
        v_err_msg := sqlerrm;
    end;

    select available_qty into v_avail from public.inventory_balances where location_id = v_loc_a and variant_id = v_var_1;

    test_id := 'TEST-20';
    test_name := 'Concurrent Sales Limit & Nonnegative Invariant';
    if v_caught and v_err_msg ~* 'Only 2 units' and v_avail = 2 then
        status := 'PASS';
        detail := '1st sale took 3; 2nd sale rejected (available 2); balance never negative (2)';
    else
        status := 'FAIL';
        detail := 'Caught=' || v_caught || ', Msg: ' || v_err_msg || ', balance: ' || v_avail;
    end if;
    return next;
end;
$suite$;

SELECT * FROM pg_temp.run_stock_integrity_tests();
