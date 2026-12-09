-- ============================================================================
-- ThreadStock 5.0 — Security 079a Regression Suite (S1 & S2)
-- ============================================================================
-- Rollback-only null-safe verification harness covering:
--   S1. public.get_product_sales_30d(uuid, uuid):
--       - Preserves legitimate Inventory use (Cedar-only inventory.view actor
--         gets Cedar-only 30d units when p_location_id IS NULL or Cedar, and
--         42501 on Birch)
--       - Owner gets multi-location 30d units (Cedar + Birch) & Cedar-only when
--         filtered, and 42501 on foreign location
--       - Cedar-only sales.view & insights.view actors get Cedar-only 30d units
--         and 42501 on Birch
--       - customers.view-only, foreign tenant, revoked membership, removed team
--         member, and anonymous/unauthenticated callers DENIED (42501; anon ACL
--         revoked)
--       - Empty-selected inventory role returns 0 rows on NULL location and
--         42501 on explicit Cedar
--   S2. Legacy 4-arg public.refund_sale(uuid, uuid, bigint, text):
--       - Preserves backward-compatible signature & response keys ('success',
--         'sale_id', 'status') plus canonical 063-reconciled sale_returns,
--         sale_return_items, inventory_balances restock, and inventory_ledger
--       - Owner legitimate refund succeeds; SECOND repeated call is REJECTED
--         with ZERO extra stock restock, ZERO extra ledger rows, ZERO extra
--         sale_returns
--       - Cedar-only sales.refund actor legitimately refunds Cedar sale (and
--         second call is rejected with zero extra restock), while Birch sale
--         attempt is DENIED (42501) with Birch sale & inventory untouched
--       - Mismatched legacy p_refund_amount_cents is rejected (22023)
--       - sales.view-only, inventory.view-only, foreign tenant, revoked
--         membership, removed team member, and anon/unauthenticated DENIED (42501)
-- ============================================================================
\set ON_ERROR_STOP on
BEGIN;

CREATE TEMP TABLE _s79_ctx (
    k text PRIMARY KEY,
    v uuid NOT NULL
);

-- ----------------------------------------------------------------------------
-- Setup synthetic fixtures (fresh completed sales within last 30 days)
-- ----------------------------------------------------------------------------
DO $setup$
DECLARE
    v_biz_a uuid := gen_random_uuid();
    v_biz_b uuid := gen_random_uuid();
    v_cedar uuid := gen_random_uuid();
    v_birch uuid := gen_random_uuid();
    v_foreign_loc uuid := gen_random_uuid();

    v_owner_a uuid := gen_random_uuid();
    v_owner_b uuid := gen_random_uuid();
    v_cedar_inv uuid := gen_random_uuid();
    v_cedar_sales uuid := gen_random_uuid();
    v_cedar_insights uuid := gen_random_uuid();
    v_cedar_refund uuid := gen_random_uuid();
    v_cedar_cust_only uuid := gen_random_uuid();
    v_empty_inv uuid := gen_random_uuid();
    v_revoked_inv uuid := gen_random_uuid();
    v_removed_tm uuid := gen_random_uuid();

    v_role_inv uuid := gen_random_uuid();
    v_role_sales uuid := gen_random_uuid();
    v_role_insights uuid := gen_random_uuid();
    v_role_refund uuid := gen_random_uuid();
    v_role_cust uuid := gen_random_uuid();
    v_role_empty_inv uuid := gen_random_uuid();

    v_prod_shared uuid := gen_random_uuid();
    v_var_shared uuid := gen_random_uuid();
    v_prod_birch_only uuid := gen_random_uuid();
    v_var_birch_only uuid := gen_random_uuid();

    v_sale_cedar_owner_ref uuid := gen_random_uuid();
    v_sale_cedar_clerk_ref uuid := gen_random_uuid();
    v_sale_birch uuid := gen_random_uuid();
    v_item_cedar_1 uuid := gen_random_uuid();
    v_item_cedar_2 uuid := gen_random_uuid();
    v_item_birch_1 uuid := gen_random_uuid();
    v_item_birch_2 uuid := gen_random_uuid();
BEGIN
    INSERT INTO _s79_ctx (k, v) VALUES
        ('biz_a', v_biz_a), ('biz_b', v_biz_b),
        ('cedar', v_cedar), ('birch', v_birch), ('foreign_loc', v_foreign_loc),
        ('owner_a', v_owner_a), ('owner_b', v_owner_b),
        ('cedar_inv', v_cedar_inv), ('cedar_sales', v_cedar_sales),
        ('cedar_insights', v_cedar_insights), ('cedar_refund', v_cedar_refund),
        ('cedar_cust_only', v_cedar_cust_only), ('empty_inv', v_empty_inv),
        ('revoked_inv', v_revoked_inv), ('removed_tm', v_removed_tm),
        ('prod_shared', v_prod_shared), ('var_shared', v_var_shared),
        ('prod_birch_only', v_prod_birch_only), ('var_birch_only', v_var_birch_only),
        ('sale_cedar_owner_ref', v_sale_cedar_owner_ref),
        ('sale_cedar_clerk_ref', v_sale_cedar_clerk_ref),
        ('sale_birch', v_sale_birch);

    INSERT INTO auth.users (id, email, aud, role) VALUES
        (v_owner_a, 's79-owner-a@example.invalid', 'authenticated', 'authenticated'),
        (v_owner_b, 's79-owner-b@example.invalid', 'authenticated', 'authenticated'),
        (v_cedar_inv, 's79-cedar-inv@example.invalid', 'authenticated', 'authenticated'),
        (v_cedar_sales, 's79-cedar-sales@example.invalid', 'authenticated', 'authenticated'),
        (v_cedar_insights, 's79-cedar-ins@example.invalid', 'authenticated', 'authenticated'),
        (v_cedar_refund, 's79-cedar-ref@example.invalid', 'authenticated', 'authenticated'),
        (v_cedar_cust_only, 's79-cedar-cust@example.invalid', 'authenticated', 'authenticated'),
        (v_empty_inv, 's79-empty-inv@example.invalid', 'authenticated', 'authenticated'),
        (v_revoked_inv, 's79-revoked@example.invalid', 'authenticated', 'authenticated'),
        (v_removed_tm, 's79-removed@example.invalid', 'authenticated', 'authenticated');

    INSERT INTO public.businesses (id, owner_user_id, legal_name, business_type, country_code, currency_code, location_range) VALUES
        (v_biz_a, v_owner_a, 'S79 Alder', 'boutique', 'GB', 'GBP', '2-5'),
        (v_biz_b, v_owner_b, 'S79 Foreign', 'boutique', 'GB', 'GBP', '1');

    INSERT INTO public.locations (id, business_id, name, location_type, status, timezone) VALUES
        (v_cedar, v_biz_a, 'Cedar', 'retail_store', 'active', 'UTC'),
        (v_birch, v_biz_a, 'Birch', 'retail_store', 'active', 'UTC'),
        (v_foreign_loc, v_biz_b, 'Foreign Store', 'retail_store', 'active', 'UTC');

    INSERT INTO public.roles (id, business_id, name, location_scope) VALUES
        (v_role_inv, v_biz_a, 'S79 Cedar Inv', 'selected'),
        (v_role_sales, v_biz_a, 'S79 Cedar Sales', 'selected'),
        (v_role_insights, v_biz_a, 'S79 Cedar Insights', 'selected'),
        (v_role_refund, v_biz_a, 'S79 Cedar Refund', 'selected'),
        (v_role_cust, v_biz_a, 'S79 Cedar Customers', 'selected'),
        (v_role_empty_inv, v_biz_a, 'S79 Empty Inv', 'selected');

    INSERT INTO public.role_locations (role_id, location_id) VALUES
        (v_role_inv, v_cedar),
        (v_role_sales, v_cedar),
        (v_role_insights, v_cedar),
        (v_role_refund, v_cedar),
        (v_role_cust, v_cedar);

    INSERT INTO public.role_permissions (role_id, permission_id)
    SELECT v_role_inv, id FROM public.permissions WHERE code = 'inventory.view'
    UNION ALL
    SELECT v_role_sales, id FROM public.permissions WHERE code = 'sales.view'
    UNION ALL
    SELECT v_role_insights, id FROM public.permissions WHERE code = 'insights.view'
    UNION ALL
    SELECT v_role_refund, id FROM public.permissions WHERE code = 'sales.refund'
    UNION ALL
    SELECT v_role_cust, id FROM public.permissions WHERE code = 'customers.view'
    UNION ALL
    SELECT v_role_empty_inv, id FROM public.permissions WHERE code = 'inventory.view';

    INSERT INTO public.memberships (business_id, user_id, status, invited_by) VALUES
        (v_biz_a, v_cedar_inv, 'active', v_owner_a),
        (v_biz_a, v_cedar_sales, 'active', v_owner_a),
        (v_biz_a, v_cedar_insights, 'active', v_owner_a),
        (v_biz_a, v_cedar_refund, 'active', v_owner_a),
        (v_biz_a, v_cedar_cust_only, 'active', v_owner_a),
        (v_biz_a, v_empty_inv, 'active', v_owner_a),
        (v_biz_a, v_revoked_inv, 'revoked', v_owner_a),
        (v_biz_a, v_removed_tm, 'active', v_owner_a);

    INSERT INTO public.team_members (business_id, user_id, role_id, status, invited_by) VALUES
        (v_biz_a, v_cedar_inv, v_role_inv, 'active', v_owner_a),
        (v_biz_a, v_cedar_sales, v_role_sales, 'active', v_owner_a),
        (v_biz_a, v_cedar_insights, v_role_insights, 'active', v_owner_a),
        (v_biz_a, v_cedar_refund, v_role_refund, 'active', v_owner_a),
        (v_biz_a, v_cedar_cust_only, v_role_cust, 'active', v_owner_a),
        (v_biz_a, v_empty_inv, v_role_empty_inv, 'active', v_owner_a),
        (v_biz_a, v_revoked_inv, v_role_inv, 'active', v_owner_a),
        (v_biz_a, v_removed_tm, v_role_inv, 'removed', v_owner_a);

    INSERT INTO public.products (id, business_id, name, status, track_stock_levels) VALUES
        (v_prod_shared, v_biz_a, 'S79 Shared Jacket', 'active', true),
        (v_prod_birch_only, v_biz_a, 'S79 Birch Coat', 'active', true);

    INSERT INTO public.product_variants (id, product_id, sku, retail_price_cents, cost_price_cents, status) VALUES
        (v_var_shared, v_prod_shared, 'S79-SH-1', 10000, 4000, 'active'),
        (v_var_birch_only, v_prod_birch_only, 'S79-BR-1', 25000, 10000, 'active');

    INSERT INTO public.inventory_balances (business_id, location_id, variant_id, available_qty, committed_qty, damaged_qty) VALUES
        (v_biz_a, v_cedar, v_var_shared, 10, 0, 0),
        (v_biz_a, v_birch, v_var_shared, 10, 0, 0),
        (v_biz_a, v_birch, v_var_birch_only, 10, 0, 0);

    -- Recent completed sales (within last 30 days):
    -- Cedar: 3 units of prod_shared (2 on owner_ref sale + 1 on clerk_ref sale)
    -- Birch: 5 units of prod_shared + 4 units of prod_birch_only
    INSERT INTO public.sales (
        id, business_id, location_id, sale_number, subtotal_minor, tax_minor, total_minor,
        status, currency_code, completed_at, created_at
    ) VALUES
        (v_sale_cedar_owner_ref, v_biz_a, v_cedar, 'S79-CEDAR-1', 20000, 2000, 22000, 'completed', 'GBP', now() - INTERVAL '2 days', now() - INTERVAL '2 days'),
        (v_sale_cedar_clerk_ref, v_biz_a, v_cedar, 'S79-CEDAR-2', 10000, 1000, 11000, 'completed', 'GBP', now() - INTERVAL '1 day', now() - INTERVAL '1 day'),
        (v_sale_birch, v_biz_a, v_birch, 'S79-BIRCH-1', 150000, 0, 150000, 'completed', 'GBP', now() - INTERVAL '1 day', now() - INTERVAL '1 day');

    INSERT INTO public.sale_items (
        id, sale_id, product_id, variant_id, sku_snapshot, product_name_snapshot,
        quantity, unit_price_minor, unit_cost_minor, discount_minor,
        taxable_amount_minor, tax_minor, line_total_minor
    ) VALUES
        (v_item_cedar_1, v_sale_cedar_owner_ref, v_prod_shared, v_var_shared, 'S79-SH-1', 'S79 Shared Jacket', 2, 10000, 4000, 0, 20000, 2000, 22000),
        (v_item_cedar_2, v_sale_cedar_clerk_ref, v_prod_shared, v_var_shared, 'S79-SH-1', 'S79 Shared Jacket', 1, 10000, 4000, 0, 10000, 1000, 11000),
        (v_item_birch_1, v_sale_birch, v_prod_shared, v_var_shared, 'S79-SH-1', 'S79 Shared Jacket', 5, 10000, 4000, 0, 50000, 0, 50000),
        (v_item_birch_2, v_sale_birch, v_prod_birch_only, v_var_birch_only, 'S79-BR-1', 'S79 Birch Coat', 4, 25000, 10000, 0, 100000, 0, 100000);
END;
$setup$;

-- ----------------------------------------------------------------------------
-- 1. S1: get_product_sales_30d(uuid, uuid) authorization & location scope
-- ----------------------------------------------------------------------------
DO $s1_check$
DECLARE
    v_biz_a uuid := (SELECT v FROM _s79_ctx WHERE k = 'biz_a');
    v_cedar uuid := (SELECT v FROM _s79_ctx WHERE k = 'cedar');
    v_birch uuid := (SELECT v FROM _s79_ctx WHERE k = 'birch');
    v_foreign_loc uuid := (SELECT v FROM _s79_ctx WHERE k = 'foreign_loc');
    v_owner_a uuid := (SELECT v FROM _s79_ctx WHERE k = 'owner_a');
    v_prod_shared uuid := (SELECT v FROM _s79_ctx WHERE k = 'prod_shared');
    v_prod_birch_only uuid := (SELECT v FROM _s79_ctx WHERE k = 'prod_birch_only');
    v_empty_inv uuid := (SELECT v FROM _s79_ctx WHERE k = 'empty_inv');

    v_actor record;
    v_units_shared bigint;
    v_units_birch bigint;
    v_cnt integer;
    v_sqlstate text;
BEGIN
    -- 1A. ACL check: anon and PUBLIC must NOT hold EXECUTE
    IF has_function_privilege('anon', 'public.get_product_sales_30d(uuid,uuid)', 'EXECUTE') IS NOT FALSE THEN
        RAISE EXCEPTION 'S1 failed: anon retains EXECUTE on get_product_sales_30d';
    END IF;
    IF has_function_privilege('public', 'public.get_product_sales_30d(uuid,uuid)', 'EXECUTE') IS NOT FALSE THEN
        RAISE EXCEPTION 'S1 failed: PUBLIC retains EXECUTE on get_product_sales_30d';
    END IF;

    -- 1B. Owner: NULL location sees Cedar+Birch (8 shared + 4 birch_only); Cedar filter sees 3; foreign loc denied 42501
    PERFORM set_config('request.jwt.claim.sub', v_owner_a::text, true);
    PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_owner_a, 'role', 'authenticated')::text, true);
    SET LOCAL ROLE authenticated;

    SELECT units_sold INTO v_units_shared FROM public.get_product_sales_30d(v_biz_a, NULL) WHERE product_id = v_prod_shared;
    SELECT units_sold INTO v_units_birch FROM public.get_product_sales_30d(v_biz_a, NULL) WHERE product_id = v_prod_birch_only;
    IF v_units_shared IS DISTINCT FROM 8 OR v_units_birch IS DISTINCT FROM 4 THEN
        RAISE EXCEPTION 'S1 owner all-location mismatch: shared=%, birch_only=%', v_units_shared, v_units_birch;
    END IF;

    SELECT units_sold INTO v_units_shared FROM public.get_product_sales_30d(v_biz_a, v_cedar) WHERE product_id = v_prod_shared;
    SELECT count(*) INTO v_cnt FROM public.get_product_sales_30d(v_biz_a, v_cedar) WHERE product_id = v_prod_birch_only;
    IF v_units_shared IS DISTINCT FROM 3 OR v_cnt IS DISTINCT FROM 0 THEN
        RAISE EXCEPTION 'S1 owner Cedar filter mismatch: shared=%, birch_cnt=%', v_units_shared, v_cnt;
    END IF;
    RESET ROLE;

    v_sqlstate := NULL;
    BEGIN
        SET LOCAL ROLE authenticated;
        PERFORM * FROM public.get_product_sales_30d(v_biz_a, v_foreign_loc);
        RESET ROLE;
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
    END;
    IF v_sqlstate IS DISTINCT FROM '42501' THEN
        RAISE EXCEPTION 'S1 owner foreign location not denied 42501 (got %)', v_sqlstate;
    END IF;

    -- 1C. Legitimate Cedar-only inventory.view, sales.view, and insights.view actors:
    --     NULL location -> Cedar ONLY (3 shared, 0 birch_only); explicit Birch -> 42501
    FOR v_actor IN
        SELECT * FROM (VALUES
            ('cedar_inv', (SELECT v FROM _s79_ctx WHERE k = 'cedar_inv')),
            ('cedar_sales', (SELECT v FROM _s79_ctx WHERE k = 'cedar_sales')),
            ('cedar_insights', (SELECT v FROM _s79_ctx WHERE k = 'cedar_insights'))
        ) AS t(label, uid)
    LOOP
        PERFORM set_config('request.jwt.claim.sub', v_actor.uid::text, true);
        PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_actor.uid, 'role', 'authenticated')::text, true);
        SET LOCAL ROLE authenticated;

        SELECT units_sold INTO v_units_shared FROM public.get_product_sales_30d(v_biz_a, NULL) WHERE product_id = v_prod_shared;
        SELECT count(*) INTO v_cnt FROM public.get_product_sales_30d(v_biz_a, NULL) WHERE product_id = v_prod_birch_only;
        IF v_units_shared IS DISTINCT FROM 3 OR v_cnt IS DISTINCT FROM 0 THEN
            RAISE EXCEPTION 'S1 [%] leaked Birch on NULL location: shared=%, birch_cnt=%', v_actor.label, v_units_shared, v_cnt;
        END IF;

        SELECT units_sold INTO v_units_shared FROM public.get_product_sales_30d(v_biz_a, v_cedar) WHERE product_id = v_prod_shared;
        IF v_units_shared IS DISTINCT FROM 3 THEN
            RAISE EXCEPTION 'S1 [%] explicit Cedar mismatch: shared=%', v_actor.label, v_units_shared;
        END IF;
        RESET ROLE;

        v_sqlstate := NULL;
        BEGIN
            SET LOCAL ROLE authenticated;
            PERFORM * FROM public.get_product_sales_30d(v_biz_a, v_birch);
            RESET ROLE;
        EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
        END;
        IF v_sqlstate IS DISTINCT FROM '42501' THEN
            RAISE EXCEPTION 'S1 [%] not denied 42501 on explicit Birch (got %)', v_actor.label, v_sqlstate;
        END IF;
    END LOOP;

    -- 1D. Empty-selected inventory actor: 0 rows on NULL location, 42501 on Cedar
    PERFORM set_config('request.jwt.claim.sub', v_empty_inv::text, true);
    PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_empty_inv, 'role', 'authenticated')::text, true);
    SET LOCAL ROLE authenticated;
    SELECT count(*) INTO v_cnt FROM public.get_product_sales_30d(v_biz_a, NULL);
    RESET ROLE;
    IF v_cnt IS DISTINCT FROM 0 THEN
        RAISE EXCEPTION 'S1 empty-selected inventory saw % rows on NULL location', v_cnt;
    END IF;
    v_sqlstate := NULL;
    BEGIN
        SET LOCAL ROLE authenticated;
        PERFORM * FROM public.get_product_sales_30d(v_biz_a, v_cedar);
        RESET ROLE;
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
    END;
    IF v_sqlstate IS DISTINCT FROM '42501' THEN
        RAISE EXCEPTION 'S1 empty-selected inventory not denied 42501 on Cedar (got %)', v_sqlstate;
    END IF;

    -- 1E. Denied actors: customers.view-only, foreign owner, revoked membership, removed team member, NULL sub
    FOR v_actor IN
        SELECT * FROM (VALUES
            ('cedar_cust_only', (SELECT v FROM _s79_ctx WHERE k = 'cedar_cust_only')),
            ('foreign_owner', (SELECT v FROM _s79_ctx WHERE k = 'owner_b')),
            ('revoked_membership', (SELECT v FROM _s79_ctx WHERE k = 'revoked_inv')),
            ('removed_team_member', (SELECT v FROM _s79_ctx WHERE k = 'removed_tm')),
            ('unauthenticated_null_sub', NULL::uuid)
        ) AS t(label, uid)
    LOOP
        PERFORM set_config('request.jwt.claim.sub', COALESCE(v_actor.uid::text, ''), true);
        PERFORM set_config('request.jwt.claims', CASE WHEN v_actor.uid IS NULL THEN '{}' ELSE jsonb_build_object('sub', v_actor.uid, 'role', 'authenticated')::text END, true);

        v_sqlstate := NULL;
        BEGIN
            SET LOCAL ROLE authenticated;
            PERFORM * FROM public.get_product_sales_30d(v_biz_a, NULL);
            RESET ROLE;
        EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
        END;
        IF v_sqlstate IS DISTINCT FROM '42501' THEN
            RAISE EXCEPTION 'S1 denied actor [%] not blocked 42501 (got %)', v_actor.label, v_sqlstate;
        END IF;
    END LOOP;

    RAISE NOTICE 'PASS: S1 get_product_sales_30d secured (Inventory/Sales/Insights Cedar preserved; Birch/denied/anon blocked 42501)';
END;
$s1_check$;

-- The sale and product each have a single-column FK. A mismatched legacy line
-- must not disclose a foreign product ID. The refund fixture below uses other sales.
DO $product_scope$
DECLARE
    v_a uuid := (SELECT v FROM _s79_ctx WHERE k = 'biz_a');
    v_b uuid := (SELECT v FROM _s79_ctx WHERE k = 'biz_b');
    v_loc uuid := (SELECT v FROM _s79_ctx WHERE k = 'cedar');
    v_owner uuid := (SELECT v FROM _s79_ctx WHERE k = 'owner_a');
    v_local uuid := (SELECT v FROM _s79_ctx WHERE k = 'prod_shared');
    v_foreign uuid := gen_random_uuid();
    v_sale uuid := gen_random_uuid();
    v_old uuid := gen_random_uuid();
    v_boundary uuid := gen_random_uuid();
    v_held uuid := gen_random_uuid();
    v_count integer;
    v_units bigint;
BEGIN
    INSERT INTO public.products(id,business_id,name,status)
    VALUES (v_foreign,v_b,'Other business product','active');
    INSERT INTO public.sales(id,business_id,location_id,sale_number,status,currency_code,
                             subtotal_minor,tax_minor,total_minor,completed_at,created_at)
    VALUES (v_sale,v_a,v_loc,'S81-RECENT','completed','GBP',100,0,100,now(),now()),
           (v_old,v_a,v_loc,'S81-OLD','completed','GBP',100,0,100,NULL,now()-interval '31 days'),
           (v_boundary,v_a,v_loc,'S81-BOUNDARY','completed','GBP',100,0,100,now()-interval '30 days',now()-interval '31 days'),
           (v_held,v_a,v_loc,'S81-HELD','held','GBP',100,0,100,NULL,now());
    INSERT INTO public.sale_items(sale_id,product_id,sku_snapshot,product_name_snapshot,quantity,
                                  unit_price_minor,taxable_amount_minor,line_total_minor)
    VALUES (v_sale,v_foreign,'S81-MISMATCH','Mismatch',1,100,100,100),
           (v_old,v_local,'S81-OLD','Old',1,100,100,100),
           (v_boundary,v_local,'S81-BOUNDARY','Boundary',2,100,200,200),
           (v_held,v_local,'S81-HELD','Held',1,100,100,100);
    PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
    PERFORM set_config('request.jwt.claims', jsonb_build_object('sub',v_owner,'role','authenticated')::text, true);
    SET LOCAL ROLE authenticated;
    SELECT count(*) FILTER (WHERE product_id = v_foreign), max(units_sold) FILTER (WHERE product_id = v_local)
      INTO v_count, v_units FROM public.get_product_sales_30d(v_a);
    IF v_count <> 0 OR v_units IS DISTINCT FROM 10 THEN
        RAISE EXCEPTION 'Product tenant or 30-day default-window regression';
    END IF;
    RESET ROLE;
END
$product_scope$;

-- ----------------------------------------------------------------------------
-- 2. S2: Legacy 4-arg refund_sale(uuid, uuid, bigint, text) hardened in place
-- ----------------------------------------------------------------------------
DO $s2_check$
DECLARE
    v_biz_a uuid := (SELECT v FROM _s79_ctx WHERE k = 'biz_a');
    v_cedar uuid := (SELECT v FROM _s79_ctx WHERE k = 'cedar');
    v_birch uuid := (SELECT v FROM _s79_ctx WHERE k = 'birch');
    v_owner_a uuid := (SELECT v FROM _s79_ctx WHERE k = 'owner_a');
    v_cedar_refund uuid := (SELECT v FROM _s79_ctx WHERE k = 'cedar_refund');
    v_var_shared uuid := (SELECT v FROM _s79_ctx WHERE k = 'var_shared');
    v_sale_owner uuid := (SELECT v FROM _s79_ctx WHERE k = 'sale_cedar_owner_ref');
    v_sale_clerk uuid := (SELECT v FROM _s79_ctx WHERE k = 'sale_cedar_clerk_ref');
    v_sale_birch uuid := (SELECT v FROM _s79_ctx WHERE k = 'sale_birch');

    v_res jsonb;
    v_ret_id uuid;
    v_qty_before integer;
    v_qty_after integer;
    v_qty_birch_before integer;
    v_qty_birch_after integer;
    v_ret_cnt integer;
    v_ledger_delta integer;
    v_sqlstate text;
    v_actor record;
BEGIN
    -- 2A. ACL check: anon and PUBLIC must NOT hold EXECUTE
    IF has_function_privilege('anon', 'public.refund_sale(uuid,uuid,bigint,text)', 'EXECUTE') IS NOT FALSE THEN
        RAISE EXCEPTION 'S2 failed: anon retains EXECUTE on legacy refund_sale';
    END IF;
    IF has_function_privilege('public', 'public.refund_sale(uuid,uuid,bigint,text)', 'EXECUTE') IS NOT FALSE THEN
        RAISE EXCEPTION 'S2 failed: PUBLIC retains EXECUTE on legacy refund_sale';
    END IF;

    -- 2B. Owner legitimate legacy refund on Cedar sale (2 units, total 22000)
    SELECT available_qty INTO v_qty_before
    FROM public.inventory_balances
    WHERE business_id = v_biz_a AND location_id = v_cedar AND variant_id = v_var_shared;

    PERFORM set_config('request.jwt.claim.sub', v_owner_a::text, true);
    PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_owner_a, 'role', 'authenticated')::text, true);

    -- Mismatched legacy amount must be rejected (22023) without mutating stock
    v_sqlstate := NULL;
    BEGIN
        SET LOCAL ROLE authenticated;
        v_res := public.refund_sale(v_biz_a, v_sale_owner, 99999, 'Bad amount');
        RESET ROLE;
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
    END;
    IF v_sqlstate IS DISTINCT FROM '22023' THEN
        RAISE EXCEPTION 'S2 mismatched refund amount not rejected 22023 (got %)', v_sqlstate;
    END IF;

    SET LOCAL ROLE authenticated;
    v_res := public.refund_sale(v_biz_a, v_sale_owner, 22000, 'Owner legacy return');
    RESET ROLE;

    IF v_res IS NULL
       OR (v_res->>'success')::boolean IS DISTINCT FROM true
       OR (v_res->>'sale_id') IS DISTINCT FROM v_sale_owner::text
       OR (v_res->>'status') IS DISTINCT FROM 'refunded'
       OR (v_res->>'refund_total_minor')::bigint IS DISTINCT FROM 22000
       OR (v_res->>'return_id') IS NULL THEN
        RAISE EXCEPTION 'S2 owner legacy refund contract mismatch: %', v_res;
    END IF;
    v_ret_id := (v_res->>'return_id')::uuid;

    -- Verify stock restocked by +2, ledger recorded, and 063-reconciled sale_returns row created
    SELECT available_qty INTO v_qty_after
    FROM public.inventory_balances
    WHERE business_id = v_biz_a AND location_id = v_cedar AND variant_id = v_var_shared;
    IF v_qty_after IS DISTINCT FROM (v_qty_before + 2) THEN
        RAISE EXCEPTION 'S2 owner restock mismatch: before=%, after=%', v_qty_before, v_qty_after;
    END IF;

    SELECT count(*) INTO v_ret_cnt FROM public.sale_returns
    WHERE id = v_ret_id AND sale_id = v_sale_owner AND refund_subtotal_minor = 20000 AND refund_tax_minor = 2000 AND refund_total_minor = 22000;
    IF v_ret_cnt IS DISTINCT FROM 1 THEN
        RAISE EXCEPTION 'S2 canonical 063 sale_returns row missing/mismatched';
    END IF;

    SELECT COALESCE(SUM(available_delta), 0)::integer INTO v_ledger_delta
    FROM public.inventory_ledger
    WHERE business_id = v_biz_a AND reference_id = v_ret_id AND event_type = 'return_restock';
    IF v_ledger_delta IS DISTINCT FROM 2 THEN
        RAISE EXCEPTION 'S2 owner ledger restock delta mismatch: %', v_ledger_delta;
    END IF;

    -- 2C. Repeated legacy refund call MUST FAIL (P0001) with ZERO extra restock/returns
    v_sqlstate := NULL;
    BEGIN
        SET LOCAL ROLE authenticated;
        PERFORM public.refund_sale(v_biz_a, v_sale_owner, 22000, 'Duplicate restock attempt');
        RESET ROLE;
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
    END;
    IF v_sqlstate IS DISTINCT FROM 'P0001' THEN
        RAISE EXCEPTION 'S2 duplicate legacy refund not rejected P0001 (got %)', v_sqlstate;
    END IF;

    SELECT available_qty INTO v_qty_after
    FROM public.inventory_balances
    WHERE business_id = v_biz_a AND location_id = v_cedar AND variant_id = v_var_shared;
    IF v_qty_after IS DISTINCT FROM (v_qty_before + 2) THEN
        RAISE EXCEPTION 'S2 duplicate call unexpectedly modified stock: %', v_qty_after;
    END IF;

    -- 2D. Cedar-only sales.refund clerk:
    --     (i) Unauthorized Birch sale MUST BE DENIED (42501) with Birch stock untouched
    SELECT available_qty INTO v_qty_birch_before
    FROM public.inventory_balances
    WHERE business_id = v_biz_a AND location_id = v_birch AND variant_id = v_var_shared;

    PERFORM set_config('request.jwt.claim.sub', v_cedar_refund::text, true);
    PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_cedar_refund, 'role', 'authenticated')::text, true);

    v_sqlstate := NULL;
    BEGIN
        SET LOCAL ROLE authenticated;
        PERFORM public.refund_sale(v_biz_a, v_sale_birch, NULL, 'Unauthorized Birch refund');
        RESET ROLE;
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
    END;
    IF v_sqlstate IS DISTINCT FROM '42501' THEN
        RAISE EXCEPTION 'S2 Cedar refund clerk not denied 42501 on Birch sale (got %)', v_sqlstate;
    END IF;

    SELECT available_qty INTO v_qty_birch_after
    FROM public.inventory_balances
    WHERE business_id = v_biz_a AND location_id = v_birch AND variant_id = v_var_shared;
    IF v_qty_birch_after IS DISTINCT FROM v_qty_birch_before THEN
        RAISE EXCEPTION 'S2 denied Birch attempt modified Birch stock';
    END IF;

    --     (ii) Legitimate Cedar sale succeeds (+1 stock, canonical return) and 2nd call fails (P0001)
    v_qty_before := v_qty_after;
    SET LOCAL ROLE authenticated;
    v_res := public.refund_sale(v_biz_a, v_sale_clerk, NULL, 'Cedar clerk legacy return');
    RESET ROLE;
    IF (v_res->>'success')::boolean IS DISTINCT FROM true OR (v_res->>'refund_total_minor')::bigint IS DISTINCT FROM 11000 THEN
        RAISE EXCEPTION 'S2 Cedar clerk legitimate refund failed: %', v_res;
    END IF;

    SELECT available_qty INTO v_qty_after
    FROM public.inventory_balances
    WHERE business_id = v_biz_a AND location_id = v_cedar AND variant_id = v_var_shared;
    IF v_qty_after IS DISTINCT FROM (v_qty_before + 1) THEN
        RAISE EXCEPTION 'S2 Cedar clerk restock mismatch: before=%, after=%', v_qty_before, v_qty_after;
    END IF;

    v_sqlstate := NULL;
    BEGIN
        SET LOCAL ROLE authenticated;
        PERFORM public.refund_sale(v_biz_a, v_sale_clerk, NULL, 'Cedar duplicate attempt');
        RESET ROLE;
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
    END;
    IF v_sqlstate IS DISTINCT FROM 'P0001' THEN
        RAISE EXCEPTION 'S2 Cedar clerk duplicate refund not rejected P0001 (got %)', v_sqlstate;
    END IF;

    -- 2E. Denied actors: sales.view-only, inventory.view-only, foreign owner, revoked, removed, NULL sub
    FOR v_actor IN
        SELECT * FROM (VALUES
            ('cedar_sales_no_refund', (SELECT v FROM _s79_ctx WHERE k = 'cedar_sales')),
            ('cedar_inv_no_refund', (SELECT v FROM _s79_ctx WHERE k = 'cedar_inv')),
            ('foreign_owner', (SELECT v FROM _s79_ctx WHERE k = 'owner_b')),
            ('revoked_membership', (SELECT v FROM _s79_ctx WHERE k = 'revoked_inv')),
            ('removed_team_member', (SELECT v FROM _s79_ctx WHERE k = 'removed_tm')),
            ('unauthenticated_null_sub', NULL::uuid)
        ) AS t(label, uid)
    LOOP
        PERFORM set_config('request.jwt.claim.sub', COALESCE(v_actor.uid::text, ''), true);
        PERFORM set_config('request.jwt.claims', CASE WHEN v_actor.uid IS NULL THEN '{}' ELSE jsonb_build_object('sub', v_actor.uid, 'role', 'authenticated')::text END, true);

        v_sqlstate := NULL;
        BEGIN
            SET LOCAL ROLE authenticated;
            PERFORM public.refund_sale(v_biz_a, v_sale_birch, NULL, 'Denied actor refund');
            RESET ROLE;
        EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
        END;
        IF v_sqlstate IS DISTINCT FROM '42501' THEN
            RAISE EXCEPTION 'S2 denied actor [%] not blocked 42501 (got %)', v_actor.label, v_sqlstate;
        END IF;
    END LOOP;

    RAISE NOTICE 'PASS: S2 legacy 4-arg refund_sale hardened (signature preserved, 063 reconciled, location-scoped, duplicate restock rejected, denied/anon blocked 42501)';
END;
$s2_check$;

ROLLBACK;
