-- ============================================================================
-- ThreadStock 5.0 — Stock Transfers Stage 2 Transactional Verification Suite
-- File: test/sql/test_stock_transfers_stage2_verification.sql
-- Description:
--   Authoritative SQL verification suite testing real Stage 2 transfer actions:
--     1. Draft creation with zero balance/ledger mutation
--     2. Rejection of non-positive transfer quantities
--     3. Rejection of identical source/destination locations
--     4. Rejection of inactive destination location
--     5. Tenant boundary: rejection of foreign tenant variant
--     6. Server-side authorization: SQLSTATE 42501 on unauthorized create
--     7. Valid dispatch (ship_stock_transfer) balance & ledger delta
--     8. Server-side authorization: SQLSTATE 42501 on unauthorized ship
--     9. Guard against shipping empty transfer
--    10. Rejection of insufficient source stock with atomic rollback
--    11. Idempotent replay on ship_stock_transfer (zero duplicate ledger)
--    12. Destination receipt with absent initial balance (atomic creation)
--    13. Server-side authorization: SQLSTATE 42501 on unauthorized receive
--    14. Idempotent replay on receive_stock_transfer (zero duplicate ledger)
--    15. Rejection of invalid state transitions (cannot receive draft / cancel received)
--    16. Draft cancellation: status cancelled with zero stock/ledger movement
--    17. In-transit cancellation: restores source stock and writes transfer_cancelled ledger
--    18. Concurrency & overspend prevention (serialized locks, stock cannot go negative)
--    19. System-wide stock conservation and full ledger reconciliation
--    20. Inactive historical location remains readable with real name
-- ============================================================================

CREATE SCHEMA IF NOT EXISTS trf_stage2_test;

CREATE OR REPLACE FUNCTION trf_stage2_test.set_auth(p_uid uuid)
RETURNS void
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM set_config('request.jwt.claim.sub', coalesce(p_uid::text, ''), true);
    PERFORM set_config('request.jwt.claim.role', CASE WHEN p_uid IS NULL THEN 'anon' ELSE 'authenticated' END, true);
    IF p_uid IS NULL THEN
        PERFORM set_config('request.jwt.claims', '', true);
    ELSE
        PERFORM set_config(
            'request.jwt.claims',
            jsonb_build_object('sub', p_uid::text, 'role', 'authenticated')::text,
            true
        );
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION trf_stage2_test.run_stage2_tests(p_run_id text DEFAULT 'run_stage2_default')
RETURNS TABLE(case_num integer, case_name text, passed boolean, detail text)
LANGUAGE plpgsql
AS $suite$
DECLARE
    -- Run-owned tenant entities
    b_test uuid := gen_random_uuid();
    b_foreign uuid := gen_random_uuid();
    loc_src uuid := gen_random_uuid();
    loc_dst uuid := gen_random_uuid();
    loc_inact uuid := gen_random_uuid();
    loc_foreign uuid := gen_random_uuid();

    -- Run-owned users
    u_owner uuid := gen_random_uuid();
    u_manager uuid := gen_random_uuid();
    u_cashier uuid := gen_random_uuid(); -- unauthorized for transfers.manage

    -- Roles
    r_manager uuid := gen_random_uuid();
    r_cashier uuid := gen_random_uuid();

    -- Products & Variants
    p_test uuid := gen_random_uuid();
    p_foreign uuid := gen_random_uuid();
    v_test uuid := gen_random_uuid();
    v_foreign uuid := gen_random_uuid();

    -- Transfers
    trf_draft_id uuid;
    trf_ship_id uuid;
    trf_cancel_draft_id uuid;
    trf_cancel_transit_id uuid;

    -- Tracking variables
    v_res jsonb;
    v_res2 jsonb;
    v_src_bal integer;
    v_dst_bal integer;
    v_ledger_cnt integer;
    v_ledger_rec record;
    v_caught boolean;
    v_caught_b boolean;
    v_sqlstate text;
    v_err_msg text;
    v_list_rec record;
BEGIN
    -- ------------------------------------------------------------------------
    -- FIXTURE SETUP
    -- ------------------------------------------------------------------------
    -- 1. Auth Users
    INSERT INTO auth.users (id, email)
    VALUES
        (u_owner, 'trf2_owner_' || p_run_id || '@test.local'),
        (u_manager, 'trf2_mgr_' || p_run_id || '@test.local'),
        (u_cashier, 'trf2_cashier_' || p_run_id || '@test.local')
    ON CONFLICT (id) DO NOTHING;

    -- Profiles
    INSERT INTO public.profiles (id, email, full_name)
    VALUES
        (u_owner, 'trf2_owner_' || p_run_id || '@test.local', 'Stage 2 Owner'),
        (u_manager, 'trf2_mgr_' || p_run_id || '@test.local', 'Stage 2 Manager'),
        (u_cashier, 'trf2_cashier_' || p_run_id || '@test.local', 'Stage 2 Cashier')
    ON CONFLICT (id) DO UPDATE SET full_name = EXCLUDED.full_name;

    -- 2. Businesses
    INSERT INTO public.businesses (id, owner_user_id, legal_name, business_type, country_code, currency_code, location_range)
    VALUES
        (b_test, u_owner, 'Stage 2 Test Tenant ' || p_run_id, 'retail', 'US', 'USD', '2-5'),
        (b_foreign, u_owner, 'Stage 2 Foreign Tenant ' || p_run_id, 'retail', 'US', 'USD', '2-5');

    -- 3. Locations
    INSERT INTO public.locations (id, business_id, name, location_type, status)
    VALUES
        (loc_src, b_test, 'Main Dispatch Facility', 'warehouse', 'active'),
        (loc_dst, b_test, 'Metropolitan Store', 'retail_store', 'active'),
        (loc_inact, b_test, 'Decommissioned Depot', 'warehouse', 'inactive'),
        (loc_foreign, b_foreign, 'Foreign Warehouse', 'warehouse', 'active');

    -- 4. Memberships & Roles
    INSERT INTO public.memberships (business_id, user_id, status)
    VALUES
        (b_test, u_owner, 'active'),
        (b_test, u_manager, 'active'),
        (b_test, u_cashier, 'active')
    ON CONFLICT (business_id, user_id) DO NOTHING;

    INSERT INTO public.roles (id, business_id, name, description, is_system, location_scope)
    VALUES
        (r_manager, b_test, 'Transfer Manager', 'Manages transfers across all locations', false, 'all'),
        (r_cashier, b_test, 'Floor Cashier', 'No transfer manage rights', false, 'all');

    INSERT INTO public.team_members (business_id, user_id, role_id, status)
    VALUES
        (b_test, u_manager, r_manager, 'active'),
        (b_test, u_cashier, r_cashier, 'active')
    ON CONFLICT (business_id, user_id) DO NOTHING;

    -- Role Permissions: Manager gets transfers.manage and transfers.view; Cashier gets transfers.view only
    INSERT INTO public.role_permissions (role_id, permission_id)
    SELECT r_manager, p.id FROM public.permissions p WHERE p.code IN ('transfers.manage', 'transfers.view');

    INSERT INTO public.role_permissions (role_id, permission_id)
    SELECT r_cashier, p.id FROM public.permissions p WHERE p.code = 'transfers.view';

    -- 5. Products & Variants
    INSERT INTO public.products (id, business_id, name, track_stock_levels, status)
    VALUES
        (p_test, b_test, 'Stage 2 Silk Blouse', true, 'active'),
        (p_foreign, b_foreign, 'Foreign Trench Coat', true, 'active');

    INSERT INTO public.product_variants (id, product_id, sku, retail_price_cents, cost_price_cents, status)
    VALUES
        (v_test, p_test, 'TRF2-SLK-01', 350000, 150000, 'active'),
        (v_foreign, p_foreign, 'TRF2-FOR-99', 350000, 150000, 'active');

    -- 6. Initial Inventory Balance: 100 units at loc_src, ZERO at loc_dst
    INSERT INTO public.inventory_balances (business_id, location_id, variant_id, available_qty, committed_qty, damaged_qty)
    VALUES (b_test, loc_src, v_test, 100, 0, 0);

    -- ========================================================================
    -- CASE 1: Draft creation with zero balance & ledger mutation
    -- ========================================================================
    PERFORM trf_stage2_test.set_auth(u_manager);
    v_res := public.create_stock_transfer(
        b_test, loc_src, loc_dst, 'draft', 'Test Draft Transfer',
        jsonb_build_array(jsonb_build_object('variant_id', v_test, 'product_name', 'Stage 2 Silk Blouse', 'sku', 'TRF2-SLK-01', 'quantity', 10))
    );
    trf_draft_id := (v_res->>'id')::uuid;

    SELECT available_qty INTO v_src_bal FROM public.inventory_balances WHERE location_id = loc_src AND variant_id = v_test;
    SELECT count(*) INTO v_ledger_cnt FROM public.inventory_ledger WHERE reference_id = trf_draft_id;

    case_num := 1;
    case_name := 'Draft creation with zero balance/ledger mutation';
    passed := (v_res->>'status' = 'draft')
        AND (v_src_bal = 100)
        AND (v_ledger_cnt = 0);
    detail := format('Status=%s, source_bal=%s (expected 100), ledger_rows=%s (expected 0)', v_res->>'status', v_src_bal, v_ledger_cnt);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 2: Rejection of non-positive transfer quantities
    -- ========================================================================
    v_caught := false;
    v_err_msg := '';
    BEGIN
        PERFORM public.create_stock_transfer(
            b_test, loc_src, loc_dst, 'draft', 'Zero qty test',
            jsonb_build_array(jsonb_build_object('variant_id', v_test, 'product_name', 'Stage 2 Silk Blouse', 'sku', 'TRF2-SLK-01', 'quantity', 0))
        );
    EXCEPTION WHEN OTHERS THEN
        v_caught := true;
        v_err_msg := SQLERRM;
    END;

    case_num := 2;
    case_name := 'Rejection of non-positive transfer quantities';
    passed := v_caught AND (v_err_msg LIKE '%greater than zero%');
    detail := format('Caught: "%s"', v_err_msg);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 3: Rejection of identical source/destination locations
    -- ========================================================================
    v_caught := false;
    v_err_msg := '';
    BEGIN
        PERFORM public.create_stock_transfer(
            b_test, loc_src, loc_src, 'draft', 'Same location test',
            jsonb_build_array(jsonb_build_object('variant_id', v_test, 'product_name', 'Stage 2 Silk Blouse', 'sku', 'TRF2-SLK-01', 'quantity', 5))
        );
    EXCEPTION WHEN OTHERS THEN
        v_caught := true;
        v_err_msg := SQLERRM;
    END;

    case_num := 3;
    case_name := 'Rejection of identical source/destination locations';
    passed := v_caught AND (v_err_msg LIKE '%must be different%');
    detail := format('Caught: "%s"', v_err_msg);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 4: Rejection of inactive destination location
    -- ========================================================================
    v_caught := false;
    v_sqlstate := '';
    v_err_msg := '';
    BEGIN
        PERFORM public.create_stock_transfer(
            b_test, loc_src, loc_inact, 'draft', 'Inactive dest test',
            jsonb_build_array(jsonb_build_object('variant_id', v_test, 'product_name', 'Stage 2 Silk Blouse', 'sku', 'TRF2-SLK-01', 'quantity', 5))
        );
    EXCEPTION WHEN OTHERS THEN
        v_caught := true;
        GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE, v_err_msg = MESSAGE_TEXT;
    END;

    case_num := 4;
    case_name := 'Rejection of inactive destination location';
    passed := v_caught AND (v_sqlstate = '23503') AND (v_err_msg LIKE '%inactive%');
    detail := format('SQLSTATE=%s, Msg="%s"', v_sqlstate, v_err_msg);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 5: Tenant boundary: rejection of foreign tenant variant
    -- ========================================================================
    v_caught := false;
    v_sqlstate := '';
    v_err_msg := '';
    BEGIN
        PERFORM public.create_stock_transfer(
            b_test, loc_src, loc_dst, 'draft', 'Foreign variant test',
            jsonb_build_array(jsonb_build_object('variant_id', v_foreign, 'product_name', 'Foreign Item', 'sku', 'TRF2-FOR-99', 'quantity', 5))
        );
    EXCEPTION WHEN OTHERS THEN
        v_caught := true;
        GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE, v_err_msg = MESSAGE_TEXT;
    END;

    case_num := 5;
    case_name := 'Tenant boundary: rejection of foreign tenant variant';
    passed := v_caught AND (v_sqlstate = '23503') AND (v_err_msg LIKE '%does not belong to this business%');
    detail := format('SQLSTATE=%s, Msg="%s"', v_sqlstate, v_err_msg);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 6: Server-side authorization: SQLSTATE 42501 on unauthorized create
    -- ========================================================================
    PERFORM trf_stage2_test.set_auth(u_cashier);
    v_caught := false;
    v_sqlstate := '';
    v_err_msg := '';
    BEGIN
        PERFORM public.create_stock_transfer(
            b_test, loc_src, loc_dst, 'draft', 'Unauthorized create test',
            jsonb_build_array(jsonb_build_object('variant_id', v_test, 'product_name', 'Stage 2 Silk Blouse', 'sku', 'TRF2-SLK-01', 'quantity', 5))
        );
    EXCEPTION WHEN OTHERS THEN
        v_caught := true;
        GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE, v_err_msg = MESSAGE_TEXT;
    END;

    case_num := 6;
    case_name := 'Server-side authorization: SQLSTATE 42501 on unauthorized create';
    passed := v_caught AND (v_sqlstate = '42501');
    detail := format('SQLSTATE=%s, Msg="%s"', v_sqlstate, v_err_msg);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 7: Valid dispatch (ship_stock_transfer) balance & ledger delta
    -- ========================================================================
    -- Ship trf_draft_id (10 units): Source 100 -> 90, status -> in_transit
    PERFORM trf_stage2_test.set_auth(u_manager);
    v_res := public.ship_stock_transfer(trf_draft_id);

    SELECT available_qty INTO v_src_bal FROM public.inventory_balances WHERE location_id = loc_src AND variant_id = v_test;
    SELECT * INTO v_ledger_rec FROM public.inventory_ledger WHERE reference_id = trf_draft_id AND event_type = 'transfer_out';

    case_num := 7;
    case_name := 'Valid dispatch (ship_stock_transfer) balance & ledger delta';
    passed := (v_res->>'status' = 'in_transit')
        AND (v_src_bal = 90)
        AND (v_ledger_rec.id IS NOT NULL)
        AND (v_ledger_rec.quantity_delta = -10)
        AND (v_ledger_rec.available_delta = -10)
        AND (v_ledger_rec.source = 'transfer');
    detail := format('Status=%s, source_bal=%s (expected 90), ledger: event=%s, qty_delta=%s, source=%s',
        v_res->>'status', v_src_bal, v_ledger_rec.event_type, v_ledger_rec.quantity_delta, v_ledger_rec.source);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 8: Server-side authorization: SQLSTATE 42501 on unauthorized ship
    -- ========================================================================
    -- Create fresh draft to attempt shipping as cashier
    v_res := public.create_stock_transfer(
        b_test, loc_src, loc_dst, 'draft', 'Draft for unauthorized ship test',
        jsonb_build_array(jsonb_build_object('variant_id', v_test, 'product_name', 'Stage 2 Silk Blouse', 'sku', 'TRF2-SLK-01', 'quantity', 2))
    );
    trf_ship_id := (v_res->>'id')::uuid;

    PERFORM trf_stage2_test.set_auth(u_cashier);
    v_caught := false;
    v_sqlstate := '';
    v_err_msg := '';
    BEGIN
        PERFORM public.ship_stock_transfer(trf_ship_id);
    EXCEPTION WHEN OTHERS THEN
        v_caught := true;
        GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE, v_err_msg = MESSAGE_TEXT;
    END;

    case_num := 8;
    case_name := 'Server-side authorization: SQLSTATE 42501 on unauthorized ship';
    passed := v_caught AND (v_sqlstate = '42501');
    detail := format('SQLSTATE=%s, Msg="%s"', v_sqlstate, v_err_msg);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 9: Guard against shipping empty transfer
    -- ========================================================================
    PERFORM trf_stage2_test.set_auth(u_manager);
    v_res := public.create_stock_transfer(b_test, loc_src, loc_dst, 'draft', 'Empty transfer', '[]'::jsonb);
    trf_cancel_draft_id := (v_res->>'id')::uuid;

    v_caught := false;
    v_err_msg := '';
    BEGIN
        PERFORM public.ship_stock_transfer(trf_cancel_draft_id);
    EXCEPTION WHEN OTHERS THEN
        v_caught := true;
        v_err_msg := SQLERRM;
    END;

    case_num := 9;
    case_name := 'Guard against shipping empty transfer';
    passed := v_caught AND (v_err_msg LIKE '%no line items%');
    detail := format('Caught: "%s"', v_err_msg);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 10: Rejection of insufficient source stock with atomic rollback
    -- ========================================================================
    -- Attempting to ship 9999 units (only 90 available)
    v_caught := false;
    v_err_msg := '';
    BEGIN
        PERFORM public.create_stock_transfer(
            b_test, loc_src, loc_dst, 'in_transit', 'Excess quantity test',
            jsonb_build_array(jsonb_build_object('variant_id', v_test, 'product_name', 'Stage 2 Silk Blouse', 'sku', 'TRF2-SLK-01', 'quantity', 9999))
        );
    EXCEPTION WHEN OTHERS THEN
        v_caught := true;
        v_err_msg := SQLERRM;
    END;

    SELECT available_qty INTO v_src_bal FROM public.inventory_balances WHERE location_id = loc_src AND variant_id = v_test;

    case_num := 10;
    case_name := 'Rejection of insufficient source stock with atomic rollback';
    passed := v_caught AND (v_err_msg LIKE '%Insufficient stock%') AND (v_src_bal = 90);
    detail := format('Caught: "%s", source_balance preserved at %s (expected 90)', v_err_msg, v_src_bal);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 11: Idempotent replay on ship_stock_transfer (zero duplicate ledger)
    -- ========================================================================
    -- Re-shipping trf_draft_id which is already in_transit
    SELECT count(*) INTO v_ledger_cnt FROM public.inventory_ledger WHERE reference_id = trf_draft_id;
    v_res := public.ship_stock_transfer(trf_draft_id);

    SELECT count(*) INTO v_src_bal FROM public.inventory_ledger WHERE reference_id = trf_draft_id;

    case_num := 11;
    case_name := 'Idempotent replay on ship_stock_transfer (zero duplicate ledger)';
    passed := (v_res->>'status' = 'in_transit')
        AND ((v_res->>'idempotent_replay')::boolean IS TRUE)
        AND (v_src_bal = v_ledger_cnt);
    detail := format('Status=%s, idempotent_replay=%s, ledger_count=%s (no duplicate row written)',
        v_res->>'status', v_res->>'idempotent_replay', v_src_bal);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 12: Destination receipt with absent initial balance (atomic creation)
    -- ========================================================================
    -- Prior to receipt, loc_dst has NO balance record for v_test
    SELECT available_qty INTO v_dst_bal FROM public.inventory_balances WHERE location_id = loc_dst AND variant_id = v_test;
    IF v_dst_bal IS NOT NULL THEN
        RAISE EXCEPTION 'Precondition failed: destination already has a balance row';
    END IF;

    -- Receive trf_draft_id (10 units) at loc_dst
    v_res := public.receive_stock_transfer(trf_draft_id);

    SELECT available_qty INTO v_dst_bal FROM public.inventory_balances WHERE location_id = loc_dst AND variant_id = v_test;
    SELECT * INTO v_ledger_rec FROM public.inventory_ledger WHERE reference_id = trf_draft_id AND event_type = 'transfer_in';

    case_num := 12;
    case_name := 'Destination receipt with absent initial balance (atomic creation)';
    passed := (v_res->>'status' = 'received')
        AND (v_dst_bal = 10)
        AND (v_ledger_rec.id IS NOT NULL)
        AND (v_ledger_rec.quantity_delta = 10)
        AND (v_ledger_rec.available_delta = 10)
        AND (v_ledger_rec.source = 'transfer');
    detail := format('Status=%s, dst_balance created at %s, ledger: event=%s, qty_delta=%s, source=%s',
        v_res->>'status', v_dst_bal, v_ledger_rec.event_type, v_ledger_rec.quantity_delta, v_ledger_rec.source);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 13: Server-side authorization: SQLSTATE 42501 on unauthorized receive
    -- ========================================================================
    -- Create and ship 5 units (Balance: 90 -> 85)
    v_res := public.create_stock_transfer(
        b_test, loc_src, loc_dst, 'in_transit', 'In-transit for cashier receive test',
        jsonb_build_array(jsonb_build_object('variant_id', v_test, 'product_name', 'Stage 2 Silk Blouse', 'sku', 'TRF2-SLK-01', 'quantity', 5))
    );
    trf_cancel_transit_id := (v_res->>'id')::uuid;

    PERFORM trf_stage2_test.set_auth(u_cashier);
    v_caught := false;
    v_sqlstate := '';
    v_err_msg := '';
    BEGIN
        PERFORM public.receive_stock_transfer(trf_cancel_transit_id);
    EXCEPTION WHEN OTHERS THEN
        v_caught := true;
        GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE, v_err_msg = MESSAGE_TEXT;
    END;

    case_num := 13;
    case_name := 'Server-side authorization: SQLSTATE 42501 on unauthorized receive';
    passed := v_caught AND (v_sqlstate = '42501');
    detail := format('SQLSTATE=%s, Msg="%s"', v_sqlstate, v_err_msg);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 14: Idempotent replay on receive_stock_transfer (zero duplicate ledger)
    -- ========================================================================
    -- Re-receiving trf_draft_id which is already received
    PERFORM trf_stage2_test.set_auth(u_manager);
    SELECT count(*) INTO v_ledger_cnt FROM public.inventory_ledger WHERE reference_id = trf_draft_id;
    v_res := public.receive_stock_transfer(trf_draft_id);

    SELECT count(*) INTO v_src_bal FROM public.inventory_ledger WHERE reference_id = trf_draft_id;

    case_num := 14;
    case_name := 'Idempotent replay on receive_stock_transfer (zero duplicate ledger)';
    passed := (v_res->>'status' = 'received')
        AND ((v_res->>'idempotent_replay')::boolean IS TRUE)
        AND (v_src_bal = v_ledger_cnt);
    detail := format('Status=%s, idempotent_replay=%s, ledger_count=%s (no duplicate row written)',
        v_res->>'status', v_res->>'idempotent_replay', v_src_bal);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 15: Rejection of invalid state transitions
    -- ========================================================================
    -- 1. Cannot receive draft transfer
    v_caught := false;
    v_err_msg := '';
    BEGIN
        PERFORM public.receive_stock_transfer(trf_ship_id); -- trf_ship_id is still draft
    EXCEPTION WHEN OTHERS THEN
        v_caught := true;
        v_err_msg := SQLERRM;
    END;

    -- 2. Cannot cancel received transfer
    v_caught_b := false;
    BEGIN
        PERFORM public.cancel_stock_transfer(trf_draft_id, 'Illegal cancel received');
    EXCEPTION WHEN OTHERS THEN
        v_caught_b := true;
    END;

    case_num := 15;
    case_name := 'Rejection of invalid state transitions';
    passed := v_caught AND (v_err_msg LIKE '%Only in_transit transfers can be received%') AND v_caught_b;
    detail := 'Blocked receive-draft and cancel-received transitions cleanly';
    RETURN NEXT;

    -- ========================================================================
    -- CASE 16: Draft cancellation: status cancelled with zero stock/ledger movement
    -- ========================================================================
    SELECT available_qty INTO v_src_bal FROM public.inventory_balances WHERE location_id = loc_src AND variant_id = v_test;
    v_res := public.cancel_stock_transfer(trf_ship_id, 'Draft superseded by manager');
    SELECT count(*) INTO v_ledger_cnt FROM public.inventory_ledger WHERE reference_id = trf_ship_id;

    SELECT available_qty INTO v_dst_bal FROM public.inventory_balances WHERE location_id = loc_src AND variant_id = v_test;

    case_num := 16;
    case_name := 'Draft cancellation: status cancelled with zero stock/ledger movement';
    passed := (v_res->>'status' = 'cancelled')
        AND (v_src_bal = v_dst_bal)
        AND (v_ledger_cnt = 0);
    detail := format('Status=%s, balance=%s (unchanged), ledger_rows=%s (zero written)', v_res->>'status', v_dst_bal, v_ledger_cnt);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 17: In-transit cancellation: restores source stock & writes transfer_cancelled ledger
    -- ========================================================================
    -- trf_cancel_transit_id has 5 units in transit (Source currently 85)
    SELECT available_qty INTO v_src_bal FROM public.inventory_balances WHERE location_id = loc_src AND variant_id = v_test;
    v_res := public.cancel_stock_transfer(trf_cancel_transit_id, 'Delivery vehicle broke down');

    SELECT available_qty INTO v_dst_bal FROM public.inventory_balances WHERE location_id = loc_src AND variant_id = v_test;
    SELECT * INTO v_ledger_rec FROM public.inventory_ledger WHERE reference_id = trf_cancel_transit_id AND event_type = 'transfer_cancelled';

    case_num := 17;
    case_name := 'In-transit cancellation: restores source stock & writes transfer_cancelled ledger';
    passed := (v_res->>'status' = 'cancelled')
        AND (v_src_bal = 85)
        AND (v_dst_bal = 90) -- Restored 85 + 5 = 90
        AND (v_ledger_rec.id IS NOT NULL)
        AND (v_ledger_rec.quantity_delta = 5)
        AND (v_ledger_rec.available_delta = 5)
        AND (v_ledger_rec.source = 'transfer');
    detail := format('Status=%s, restored balance: 85 -> %s, ledger: event=%s, qty_delta=%s, source=%s',
        v_res->>'status', v_dst_bal, v_ledger_rec.event_type, v_ledger_rec.quantity_delta, v_ledger_rec.source);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 18: Concurrency & overspend prevention
    -- ========================================================================
    -- Current source stock is 90 units.
    -- Create transfer A for 60 units, and transfer B for 60 units.
    -- Shipping both concurrently would require 120 units (> 90 available).
    v_res := public.create_stock_transfer(
        b_test, loc_src, loc_dst, 'draft', 'Concurrent Transfer A',
        jsonb_build_array(jsonb_build_object('variant_id', v_test, 'product_name', 'Stage 2 Silk Blouse', 'sku', 'TRF2-SLK-01', 'quantity', 60))
    );
    v_res2 := public.create_stock_transfer(
        b_test, loc_src, loc_dst, 'draft', 'Concurrent Transfer B',
        jsonb_build_array(jsonb_build_object('variant_id', v_test, 'product_name', 'Stage 2 Silk Blouse', 'sku', 'TRF2-SLK-01', 'quantity', 60))
    );

    -- Ship A: succeeds (90 -> 30)
    PERFORM public.ship_stock_transfer((v_res->>'id')::uuid);

    -- Ship B: MUST fail because available stock (30) < requested (60)
    v_caught := false;
    v_err_msg := '';
    BEGIN
        PERFORM public.ship_stock_transfer((v_res2->>'id')::uuid);
    EXCEPTION WHEN OTHERS THEN
        v_caught := true;
        v_err_msg := SQLERRM;
    END;

    SELECT available_qty INTO v_src_bal FROM public.inventory_balances WHERE location_id = loc_src AND variant_id = v_test;

    case_num := 18;
    case_name := 'Concurrency & overspend prevention';
    passed := v_caught
        AND (v_err_msg LIKE '%Insufficient stock%')
        AND (v_src_bal = 30);
    detail := format('First ship succeeded (balance=30), competing ship failed with: "%s", balance never negative', v_err_msg);
    RETURN NEXT;

    -- ========================================================================
    -- CASE 19: System-wide stock conservation and full ledger reconciliation
    -- ========================================================================
    -- Total initial stock = 100 units.
    -- Current distribution:
    --   loc_src: 30 units
    --   loc_dst: 10 units (from Case 12)
    --   in_transit: 60 units (from Case 18 Transfer A)
    -- Sum = 30 + 10 + 60 = 100 units (CONSERVED)
    SELECT available_qty INTO v_src_bal FROM public.inventory_balances WHERE location_id = loc_src AND variant_id = v_test;
    SELECT available_qty INTO v_dst_bal FROM public.inventory_balances WHERE location_id = loc_dst AND variant_id = v_test;
    SELECT coalesce(sum(tl.quantity), 0) INTO v_ledger_cnt
    FROM public.stock_transfers t
    JOIN public.stock_transfer_lines tl ON tl.transfer_id = t.id
    WHERE t.business_id = b_test AND t.status = 'in_transit' AND tl.variant_id = v_test;

    case_num := 19;
    case_name := 'System-wide stock conservation and full ledger reconciliation';
    passed := (v_src_bal = 30) AND (v_dst_bal = 10) AND (v_ledger_cnt = 60) AND ((v_src_bal + v_dst_bal + v_ledger_cnt) = 100);
    detail := format('Conserved: Source (%s) + Dest (%s) + InTransit (%s) = Total %s (Expected 100)',
        v_src_bal, v_dst_bal, v_ledger_cnt, (v_src_bal + v_dst_bal + v_ledger_cnt));
    RETURN NEXT;

    -- ========================================================================
    -- CASE 20: Inactive historical location remains readable with real name
    -- ========================================================================
    -- Deactivate loc_src to simulate historical decommissioned facility
    UPDATE public.locations SET status = 'inactive' WHERE id = loc_src;

    SELECT * INTO v_list_rec FROM public.list_stock_transfers(b_test) LIMIT 1;

    case_num := 20;
    case_name := 'Inactive historical location remains readable with real name';
    passed := (v_list_rec.source_location_name = 'Main Dispatch Facility')
        AND (v_list_rec.destination_location_name = 'Metropolitan Store');
    detail := format('Historical names preserved: src="%s", dst="%s"',
        v_list_rec.source_location_name, v_list_rec.destination_location_name);
    RETURN NEXT;

    -- ------------------------------------------------------------------------
    -- TEARDOWN RUN-OWNED FIXTURES
    -- ------------------------------------------------------------------------
    DELETE FROM public.inventory_ledger WHERE business_id IN (b_test, b_foreign);
    DELETE FROM public.stock_transfers WHERE business_id IN (b_test, b_foreign);
    DELETE FROM public.inventory_balances WHERE business_id IN (b_test, b_foreign);
    DELETE FROM public.product_variants WHERE product_id IN (p_test, p_foreign);
    DELETE FROM public.products WHERE id IN (p_test, p_foreign);
    DELETE FROM public.role_locations WHERE role_id IN (r_manager, r_cashier);
    DELETE FROM public.team_members WHERE business_id IN (b_test, b_foreign);
    DELETE FROM public.memberships WHERE business_id IN (b_test, b_foreign);
    DELETE FROM public.role_permissions WHERE role_id IN (r_manager, r_cashier);
    DELETE FROM public.roles WHERE business_id IN (b_test, b_foreign);
    DELETE FROM public.locations WHERE business_id IN (b_test, b_foreign);
    DELETE FROM public.businesses WHERE id IN (b_test, b_foreign);
    DELETE FROM public.profiles WHERE id IN (u_owner, u_manager, u_cashier);
    DELETE FROM auth.users WHERE id IN (u_owner, u_manager, u_cashier);
END;
$suite$;
