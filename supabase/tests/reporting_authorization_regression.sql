-- ============================================================================
-- ThreadStock 5.0 â€” Reporting & Sales/Refund Authorization Regression Suite v3
-- ============================================================================
-- Rollback-only verification harness covering R1, R2, R3:
--   0. Null-safe assertion negative self-test (proves missing keys, JSON nulls,
--      wrong scalar types, null arrays, and SQL NULL docs all FAIL)
--   1. 063 refund reconciliation check constraint
--   2. Owner reporting, customer metrics, full customer PII and direct table reads
--   3. Cedar sales roles (R3 customer PII & location scope):
--      3A. Cedar sales.view ONLY (NO customers.view): Birch denied (42501),
--          all-locations = Cedar only, customer_name/customer_phone/customer_id
--          redacted to NULL, customer search oracle returns 0 rows, explicit
--          customer_id filter & get_customer_reporting_metrics denied (42501)
--      3B. Cedar sales.view + customers.view: sees Cedar customer_name/phone
--          and Cedar-only get_customer_reporting_metrics; Birch still 42501
--   4. Denied authenticated actors: inventory.view-only, customers.view-only,
--      foreign tenant, revoked membership, removed team member (42501 / 0 rows)
--   5. Anonymous & unauthenticated callers: ACL revoked + 42501 everywhere
--   6. Edge roles (R3 insights.view least privilege):
--      - insights.view-only (Cedar): ALLOWED on aggregate analytics RPCs
--        (summary, series, overview) strictly scoped to Cedar (Birch 42501);
--        DENIED (42501) on ALL 5 detailed/customer/integrity RPCs and 0 rows
--        on all 5 tables, with direct view access denied
--      - empty-selected sales fails closed
--      - refund-only (Cedar) lists Cedar returns with customer PII redacted
--        and is denied on sales summary
--   7. R1 Legitimate POS Write Compatibility (Owner & Cedar POS+Refund):
--      - quote_sale_tax_and_total (money)
--      - hold_sale -> list_held_sales -> resume_held_sale -> discard_held_sale
--      - hold_sale -> resume_held_sale -> complete_sale (held-to-complete with
--        split cash+card payments)
--      - money, stock (inventory_balances + inventory_ledger), document
--        (get_sale_details + list_sale_returns), and duplicate-handling
--        (idempotent replay for complete_sale & process_sale_return +
--        conflicting-payload idempotency rejection)
--      - Birch write denial (42501) for Cedar POS+Refund actor
-- ============================================================================
\set ON_ERROR_STOP on
BEGIN;

CREATE TEMP TABLE _reg_ctx (
    k text PRIMARY KEY,
    v uuid NOT NULL
);

-- ----------------------------------------------------------------------------
-- Null-safe, presence- and type-checked assertion helpers (pg_temp)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION pg_temp._assert_jsonb_bigint(
    p_doc jsonb, p_path text[], p_expected bigint, p_label text
) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    v_node jsonb;
    v_type text;
    v_val  bigint;
BEGIN
    IF p_doc IS NULL THEN
        RAISE EXCEPTION '[%] JSON document is NULL', p_label;
    END IF;
    v_node := p_doc #> p_path;
    IF v_node IS NULL THEN
        RAISE EXCEPTION '[%] Missing JSON path % in %', p_label, p_path, p_doc;
    END IF;
    v_type := jsonb_typeof(v_node);
    IF v_type IS DISTINCT FROM 'number' THEN
        RAISE EXCEPTION '[%] Expected JSON number at %, got % (%)', p_label, p_path, v_type, v_node;
    END IF;
    v_val := (v_node #>> '{}')::bigint;
    IF v_val IS DISTINCT FROM p_expected THEN
        RAISE EXCEPTION '[%] Value mismatch at %: expected %, got % (doc=%)', p_label, p_path, p_expected, v_val, p_doc;
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp._assert_jsonb_int(
    p_doc jsonb, p_path text[], p_expected integer, p_label text
) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    PERFORM pg_temp._assert_jsonb_bigint(p_doc, p_path, p_expected::bigint, p_label);
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp._assert_jsonb_bool(
    p_doc jsonb, p_path text[], p_expected boolean, p_label text
) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    v_node jsonb;
    v_type text;
    v_val  boolean;
BEGIN
    IF p_doc IS NULL THEN
        RAISE EXCEPTION '[%] JSON document is NULL', p_label;
    END IF;
    v_node := p_doc #> p_path;
    IF v_node IS NULL THEN
        RAISE EXCEPTION '[%] Missing JSON path % in %', p_label, p_path, p_doc;
    END IF;
    v_type := jsonb_typeof(v_node);
    IF v_type IS DISTINCT FROM 'boolean' THEN
        RAISE EXCEPTION '[%] Expected JSON boolean at %, got % (%)', p_label, p_path, v_type, v_node;
    END IF;
    v_val := (v_node #>> '{}')::boolean;
    IF v_val IS DISTINCT FROM p_expected THEN
        RAISE EXCEPTION '[%] Boolean mismatch at %: expected %, got %', p_label, p_path, p_expected, v_val;
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp._assert_jsonb_text(
    p_doc jsonb, p_path text[], p_expected text, p_label text
) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    v_node jsonb;
    v_type text;
    v_val  text;
BEGIN
    IF p_doc IS NULL THEN
        RAISE EXCEPTION '[%] JSON document is NULL', p_label;
    END IF;
    v_node := p_doc #> p_path;
    IF v_node IS NULL THEN
        RAISE EXCEPTION '[%] Missing JSON path % in %', p_label, p_path, p_doc;
    END IF;
    v_type := jsonb_typeof(v_node);
    IF v_type IS DISTINCT FROM 'string' THEN
        RAISE EXCEPTION '[%] Expected JSON string at %, got % (%)', p_label, p_path, v_type, v_node;
    END IF;
    v_val := v_node #>> '{}';
    IF v_val IS DISTINCT FROM p_expected THEN
        RAISE EXCEPTION '[%] Text mismatch at %: expected %, got %', p_label, p_path, p_expected, v_val;
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp._assert_jsonb_null_field(
    p_doc jsonb, p_path text[], p_label text
) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    v_node jsonb;
BEGIN
    IF p_doc IS NULL THEN
        RAISE EXCEPTION '[%] JSON document is NULL', p_label;
    END IF;
    v_node := p_doc #> p_path;
    IF v_node IS NULL THEN
        RAISE EXCEPTION '[%] Key % absent (expected explicit JSON null for contract preservation) in %', p_label, p_path, p_doc;
    END IF;
    IF jsonb_typeof(v_node) IS DISTINCT FROM 'null' THEN
        RAISE EXCEPTION '[%] Expected redacted JSON null at %, got % (%)', p_label, p_path, jsonb_typeof(v_node), v_node;
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp._assert_jsonb_array_len(
    p_doc jsonb, p_path text[], p_expected integer, p_label text
) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    v_node jsonb;
    v_type text;
    v_len  integer;
BEGIN
    IF p_doc IS NULL THEN
        RAISE EXCEPTION '[%] JSON document is NULL', p_label;
    END IF;
    v_node := CASE WHEN array_length(p_path, 1) IS NULL THEN p_doc ELSE p_doc #> p_path END;
    IF v_node IS NULL THEN
        RAISE EXCEPTION '[%] Missing JSON array path % in %', p_label, p_path, p_doc;
    END IF;
    v_type := jsonb_typeof(v_node);
    IF v_type IS DISTINCT FROM 'array' THEN
        RAISE EXCEPTION '[%] Expected JSON array at %, got % (%)', p_label, p_path, v_type, v_node;
    END IF;
    v_len := jsonb_array_length(v_node);
    IF v_len IS DISTINCT FROM p_expected THEN
        RAISE EXCEPTION '[%] Array length mismatch at %: expected %, got %', p_label, p_path, p_expected, v_len;
    END IF;
END;
$$;

DO $grant_pg_temp$
DECLARE
    v_temp_schema text;
BEGIN
    SELECT nspname INTO v_temp_schema FROM pg_namespace WHERE oid = pg_my_temp_schema();
    EXECUTE format('GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA %I TO authenticated', v_temp_schema);
END;
$grant_pg_temp$;

-- ----------------------------------------------------------------------------
-- 0. Negative self-test: prove null/missing/malformed JSON assertions FAIL
-- ----------------------------------------------------------------------------
DO $assertion_selftest$
DECLARE
    v_failed boolean;
BEGIN
    v_failed := false;
    BEGIN
        PERFORM pg_temp._assert_jsonb_bigint('{}'::jsonb, ARRAY['gross_sales_minor'], 20000, 'selftest_missing_key');
    EXCEPTION WHEN raise_exception THEN v_failed := true;
    END;
    IF v_failed IS NOT TRUE THEN RAISE EXCEPTION 'Self-test failed: missing JSON key silently passed'; END IF;

    v_failed := false;
    BEGIN
        PERFORM pg_temp._assert_jsonb_bigint('{"gross_sales_minor": null}'::jsonb, ARRAY['gross_sales_minor'], 20000, 'selftest_json_null');
    EXCEPTION WHEN raise_exception THEN v_failed := true;
    END;
    IF v_failed IS NOT TRUE THEN RAISE EXCEPTION 'Self-test failed: JSON null silently passed'; END IF;

    v_failed := false;
    BEGIN
        PERFORM pg_temp._assert_jsonb_bigint('{"gross_sales_minor": "20000"}'::jsonb, ARRAY['gross_sales_minor'], 20000, 'selftest_wrong_type');
    EXCEPTION WHEN raise_exception THEN v_failed := true;
    END;
    IF v_failed IS NOT TRUE THEN RAISE EXCEPTION 'Self-test failed: malformed string type silently passed'; END IF;

    v_failed := false;
    BEGIN
        PERFORM pg_temp._assert_jsonb_array_len('{"returns": null}'::jsonb, ARRAY['returns'], 0, 'selftest_null_array');
    EXCEPTION WHEN raise_exception THEN v_failed := true;
    END;
    IF v_failed IS NOT TRUE THEN RAISE EXCEPTION 'Self-test failed: null array silently passed'; END IF;

    v_failed := false;
    BEGIN
        PERFORM pg_temp._assert_jsonb_text(NULL::jsonb, ARRAY['sale_number'], 'X', 'selftest_sql_null_doc');
    EXCEPTION WHEN raise_exception THEN v_failed := true;
    END;
    IF v_failed IS NOT TRUE THEN RAISE EXCEPTION 'Self-test failed: SQL NULL jsonb document silently passed'; END IF;

    v_failed := false;
    BEGIN
        PERFORM pg_temp._assert_jsonb_null_field('{"customer_name": "Leaked"}'::jsonb, ARRAY['customer_name'], 'selftest_non_null_pii');
    EXCEPTION WHEN raise_exception THEN v_failed := true;
    END;
    IF v_failed IS NOT TRUE THEN RAISE EXCEPTION 'Self-test failed: non-null redacted field silently passed'; END IF;

    RAISE NOTICE 'PASS: Null-safe assertion negative self-test rejected missing, null, and malformed JSON';
END;
$assertion_selftest$;

-- ----------------------------------------------------------------------------
-- 1. Setup: Synthetic Multi-Tenant / Multi-Branch Fixtures + 063 Constraint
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
    v_cedar_sales uuid := gen_random_uuid();
    v_cedar_sales_cust uuid := gen_random_uuid();
    v_cedar_cust_only uuid := gen_random_uuid();
    v_cedar_pos_refund uuid := gen_random_uuid();
    v_cedar_inventory uuid := gen_random_uuid();
    v_revoked_member uuid := gen_random_uuid();
    v_removed_tm uuid := gen_random_uuid();
    v_empty_selected uuid := gen_random_uuid();
    v_insights_cedar uuid := gen_random_uuid();
    v_refund_cedar uuid := gen_random_uuid();

    v_role_sales_cedar uuid := gen_random_uuid();
    v_role_sales_cust_cedar uuid := gen_random_uuid();
    v_role_cust_only_cedar uuid := gen_random_uuid();
    v_role_pos_cedar uuid := gen_random_uuid();
    v_role_inv_cedar uuid := gen_random_uuid();
    v_role_empty_selected uuid := gen_random_uuid();
    v_role_insights_cedar uuid := gen_random_uuid();
    v_role_refund_cedar uuid := gen_random_uuid();

    v_customer_shared uuid := gen_random_uuid();
    v_customer_birch_only uuid := gen_random_uuid();
    v_product_pos uuid := gen_random_uuid();
    v_variant_pos uuid := gen_random_uuid();
    v_sale_cedar uuid := gen_random_uuid();
    v_sale_birch uuid := gen_random_uuid();
    v_sale_birch_only uuid := gen_random_uuid();
    v_item_cedar uuid := gen_random_uuid();
    v_item_birch uuid := gen_random_uuid();
    v_item_birch_only uuid := gen_random_uuid();
    v_return_cedar uuid := gen_random_uuid();
    v_return_birch uuid := gen_random_uuid();

    v_constraint text;
BEGIN
    INSERT INTO _reg_ctx (k, v) VALUES
        ('biz_a', v_biz_a), ('biz_b', v_biz_b),
        ('cedar', v_cedar), ('birch', v_birch), ('foreign_loc', v_foreign_loc),
        ('owner_a', v_owner_a), ('owner_b', v_owner_b),
        ('cedar_sales', v_cedar_sales), ('cedar_sales_cust', v_cedar_sales_cust),
        ('cedar_cust_only', v_cedar_cust_only), ('cedar_pos_refund', v_cedar_pos_refund),
        ('cedar_inventory', v_cedar_inventory),
        ('revoked_member', v_revoked_member), ('removed_tm', v_removed_tm),
        ('empty_selected', v_empty_selected), ('insights_cedar', v_insights_cedar),
        ('refund_cedar', v_refund_cedar),
        ('customer_shared', v_customer_shared), ('customer_birch_only', v_customer_birch_only),
        ('product_pos', v_product_pos), ('variant_pos', v_variant_pos),
        ('sale_cedar', v_sale_cedar), ('sale_birch', v_sale_birch), ('sale_birch_only', v_sale_birch_only),
        ('item_birch', v_item_birch);

    INSERT INTO auth.users (id, email, aud, role) VALUES
        (v_owner_a, 'reg-owner-a@example.invalid', 'authenticated', 'authenticated'),
        (v_owner_b, 'reg-owner-b@example.invalid', 'authenticated', 'authenticated'),
        (v_cedar_sales, 'reg-cedar-sales@example.invalid', 'authenticated', 'authenticated'),
        (v_cedar_sales_cust, 'reg-cedar-sales-cust@example.invalid', 'authenticated', 'authenticated'),
        (v_cedar_cust_only, 'reg-cedar-cust-only@example.invalid', 'authenticated', 'authenticated'),
        (v_cedar_pos_refund, 'reg-cedar-pos@example.invalid', 'authenticated', 'authenticated'),
        (v_cedar_inventory, 'reg-cedar-inv@example.invalid', 'authenticated', 'authenticated'),
        (v_revoked_member, 'reg-revoked-mem@example.invalid', 'authenticated', 'authenticated'),
        (v_removed_tm, 'reg-removed-tm@example.invalid', 'authenticated', 'authenticated'),
        (v_empty_selected, 'reg-empty-sel@example.invalid', 'authenticated', 'authenticated'),
        (v_insights_cedar, 'reg-insights-cedar@example.invalid', 'authenticated', 'authenticated'),
        (v_refund_cedar, 'reg-refund-cedar@example.invalid', 'authenticated', 'authenticated');

    INSERT INTO public.businesses (id, owner_user_id, legal_name, business_type, country_code, currency_code, location_range) VALUES
        (v_biz_a, v_owner_a, 'Regression Alder', 'boutique', 'GB', 'GBP', '2-5'),
        (v_biz_b, v_owner_b, 'Regression Foreign', 'boutique', 'GB', 'GBP', '1');

    INSERT INTO public.locations (id, business_id, name, location_type, status, timezone) VALUES
        (v_cedar, v_biz_a, 'Cedar', 'retail_store', 'active', 'UTC'),
        (v_birch, v_biz_a, 'Birch', 'retail_store', 'active', 'UTC'),
        (v_foreign_loc, v_biz_b, 'Foreign Store', 'retail_store', 'active', 'UTC');

    INSERT INTO public.roles (id, business_id, name, location_scope) VALUES
        (v_role_sales_cedar, v_biz_a, 'Reg Cedar Sales Only', 'selected'),
        (v_role_sales_cust_cedar, v_biz_a, 'Reg Cedar Sales+Customers', 'selected'),
        (v_role_cust_only_cedar, v_biz_a, 'Reg Cedar Customers Only', 'selected'),
        (v_role_pos_cedar, v_biz_a, 'Reg Cedar POS+Refund', 'selected'),
        (v_role_inv_cedar, v_biz_a, 'Reg Cedar Inventory', 'selected'),
        (v_role_empty_selected, v_biz_a, 'Reg Empty Selected Sales', 'selected'),
        (v_role_insights_cedar, v_biz_a, 'Reg Cedar Insights', 'selected'),
        (v_role_refund_cedar, v_biz_a, 'Reg Cedar Refund', 'selected');

    INSERT INTO public.role_locations (role_id, location_id) VALUES
        (v_role_sales_cedar, v_cedar),
        (v_role_sales_cust_cedar, v_cedar),
        (v_role_cust_only_cedar, v_cedar),
        (v_role_pos_cedar, v_cedar),
        (v_role_inv_cedar, v_cedar),
        (v_role_insights_cedar, v_cedar),
        (v_role_refund_cedar, v_cedar);

    INSERT INTO public.role_permissions (role_id, permission_id)
    SELECT v_role_sales_cedar, id FROM public.permissions WHERE code = 'sales.view'
    UNION ALL
    SELECT v_role_sales_cust_cedar, id FROM public.permissions WHERE code IN ('sales.view', 'customers.view')
    UNION ALL
    SELECT v_role_cust_only_cedar, id FROM public.permissions WHERE code = 'customers.view'
    UNION ALL
    SELECT v_role_pos_cedar, id FROM public.permissions WHERE code IN ('sales.view', 'sales.create', 'sales.hold', 'sales.refund')
    UNION ALL
    SELECT v_role_inv_cedar, id FROM public.permissions WHERE code = 'inventory.view'
    UNION ALL
    SELECT v_role_empty_selected, id FROM public.permissions WHERE code = 'sales.view'
    UNION ALL
    SELECT v_role_insights_cedar, id FROM public.permissions WHERE code = 'insights.view'
    UNION ALL
    SELECT v_role_refund_cedar, id FROM public.permissions WHERE code = 'sales.refund';

    INSERT INTO public.memberships (business_id, user_id, status, invited_by) VALUES
        (v_biz_a, v_cedar_sales, 'active', v_owner_a),
        (v_biz_a, v_cedar_sales_cust, 'active', v_owner_a),
        (v_biz_a, v_cedar_cust_only, 'active', v_owner_a),
        (v_biz_a, v_cedar_pos_refund, 'active', v_owner_a),
        (v_biz_a, v_cedar_inventory, 'active', v_owner_a),
        (v_biz_a, v_revoked_member, 'revoked', v_owner_a),
        (v_biz_a, v_removed_tm, 'active', v_owner_a),
        (v_biz_a, v_empty_selected, 'active', v_owner_a),
        (v_biz_a, v_insights_cedar, 'active', v_owner_a),
        (v_biz_a, v_refund_cedar, 'active', v_owner_a);

    INSERT INTO public.team_members (business_id, user_id, role_id, status, invited_by) VALUES
        (v_biz_a, v_cedar_sales, v_role_sales_cedar, 'active', v_owner_a),
        (v_biz_a, v_cedar_sales_cust, v_role_sales_cust_cedar, 'active', v_owner_a),
        (v_biz_a, v_cedar_cust_only, v_role_cust_only_cedar, 'active', v_owner_a),
        (v_biz_a, v_cedar_pos_refund, v_role_pos_cedar, 'active', v_owner_a),
        (v_biz_a, v_cedar_inventory, v_role_inv_cedar, 'active', v_owner_a),
        (v_biz_a, v_revoked_member, v_role_sales_cedar, 'active', v_owner_a),
        (v_biz_a, v_removed_tm, v_role_sales_cedar, 'removed', v_owner_a),
        (v_biz_a, v_empty_selected, v_role_empty_selected, 'active', v_owner_a),
        (v_biz_a, v_insights_cedar, v_role_insights_cedar, 'active', v_owner_a),
        (v_biz_a, v_refund_cedar, v_role_refund_cedar, 'active', v_owner_a);

    INSERT INTO public.customers (id, business_id, name, phone) VALUES
        (v_customer_shared, v_biz_a, 'Shared Customer', '+4411111111'),
        (v_customer_birch_only, v_biz_a, 'Birch Only Customer', '+4422222222');

    INSERT INTO public.products (id, business_id, name, status, track_stock_levels) VALUES
        (v_product_pos, v_biz_a, 'Regression POS Tee', 'active', true);

    INSERT INTO public.product_variants (id, product_id, sku, retail_price_cents, cost_price_cents, status) VALUES
        (v_variant_pos, v_product_pos, 'REG-POS-TEE-M', 5000, 2000, 'active');

    INSERT INTO public.inventory_balances (business_id, location_id, variant_id, available_qty, committed_qty, damaged_qty) VALUES
        (v_biz_a, v_cedar, v_variant_pos, 10, 0, 0),
        (v_biz_a, v_birch, v_variant_pos, 10, 0, 0);

    INSERT INTO public.sales (
        id, business_id, location_id, customer_id, sale_number,
        subtotal_minor, tax_minor, total_minor, status, currency_code,
        completed_at, created_at
    ) VALUES
        (v_sale_cedar, v_biz_a, v_cedar, v_customer_shared, 'REG-CEDAR-1',
         20000, 2400, 22400, 'completed', 'GBP', '2026-10-07 10:00Z', '2026-10-07 10:00Z'),
        (v_sale_birch, v_biz_a, v_birch, v_customer_shared, 'REG-BIRCH-1',
         90000, 0, 90000, 'completed', 'GBP', '2026-10-07 12:00Z', '2026-10-07 12:00Z'),
        (v_sale_birch_only, v_biz_a, v_birch, v_customer_birch_only, 'REG-BIRCH-2',
         5000, 0, 5000, 'completed', 'GBP', '2026-10-07 13:00Z', '2026-10-07 13:00Z');

    INSERT INTO public.sale_items (
        id, sale_id, sku_snapshot, product_name_snapshot, quantity,
        unit_price_minor, unit_cost_minor, discount_minor, taxable_amount_minor,
        tax_minor, line_total_minor
    ) VALUES
        (v_item_cedar, v_sale_cedar, 'SKU-C1', 'Cedar Jacket', 2, 10000, 4000, 0, 20000, 2400, 22400),
        (v_item_birch, v_sale_birch, 'SKU-B1', 'Birch Coat', 1, 90000, 30000, 0, 90000, 0, 90000),
        (v_item_birch_only, v_sale_birch_only, 'SKU-B2', 'Birch Scarf', 1, 5000, 1500, 0, 5000, 0, 5000);

    INSERT INTO public.sale_payments (
        sale_id, business_id, payment_method, amount_minor, currency_code, status, processing_type
    ) VALUES
        (v_sale_cedar, v_biz_a, 'card', 22400, 'GBP', 'completed', 'recorded'),
        (v_sale_birch, v_biz_a, 'cash', 90000, 'GBP', 'completed', 'recorded'),
        (v_sale_birch_only, v_biz_a, 'cash', 5000, 'GBP', 'completed', 'recorded');

    INSERT INTO public.sale_returns (
        id, business_id, location_id, sale_id, return_number, reason,
        refund_subtotal_minor, refund_tax_minor, refund_total_minor, status, created_at
    ) VALUES
        (v_return_cedar, v_biz_a, v_cedar, v_sale_cedar, 'REG-RET-CEDAR', 'Size exchange',
         10000, 1200, 11200, 'completed', '2026-10-07 11:00Z'),
        (v_return_birch, v_biz_a, v_birch, v_sale_birch, 'REG-RET-BIRCH', 'Damaged',
         2000, 0, 2000, 'completed', '2026-10-07 14:00Z');

    INSERT INTO public.sale_return_items (
        return_id, business_id, sale_item_id, quantity,
        unit_price_minor, tax_amount_minor, total_amount_minor, restock_condition
    ) VALUES
        (v_return_cedar, v_biz_a, v_item_cedar, 1, 10000, 1200, 11200, 'available'),
        (v_return_birch, v_biz_a, v_item_birch, 1, 2000, 0, 2000, 'damaged');

    BEGIN
        INSERT INTO public.sale_returns (
            business_id, location_id, sale_id, return_number,
            refund_subtotal_minor, refund_tax_minor, refund_total_minor, status
        ) VALUES (
            v_biz_a, v_cedar, v_sale_cedar, 'REG-RET-BAD',
            10000, 1200, 11201, 'completed'
        );
        RAISE EXCEPTION 'Unbalanced refund unexpectedly succeeded';
    EXCEPTION WHEN check_violation THEN
        GET STACKED DIAGNOSTICS v_constraint = CONSTRAINT_NAME;
        IF v_constraint IS DISTINCT FROM 'sale_returns_refund_components_reconcile_check' THEN
            RAISE EXCEPTION 'Unexpected constraint name: %', v_constraint;
        END IF;
    END;
    RAISE NOTICE 'PASS: 063 refund reconciliation constraint enforced';
END;
$setup$;

-- ----------------------------------------------------------------------------
-- 2. Owner: full multi-location access, exact totals, customer PII & contracts
-- ----------------------------------------------------------------------------
DO $owner_check$
DECLARE
    v_biz_a uuid := (SELECT v FROM _reg_ctx WHERE k = 'biz_a');
    v_cedar uuid := (SELECT v FROM _reg_ctx WHERE k = 'cedar');
    v_foreign_loc uuid := (SELECT v FROM _reg_ctx WHERE k = 'foreign_loc');
    v_owner_a uuid := (SELECT v FROM _reg_ctx WHERE k = 'owner_a');
    v_customer_shared uuid := (SELECT v FROM _reg_ctx WHERE k = 'customer_shared');
    v_sale_cedar uuid := (SELECT v FROM _reg_ctx WHERE k = 'sale_cedar');
    v_sale_birch uuid := (SELECT v FROM _reg_ctx WHERE k = 'sale_birch');
    v_sale_birch_only uuid := (SELECT v FROM _reg_ctx WHERE k = 'sale_birch_only');
    v_res jsonb;
    v_cnt integer;
    v_expected_summary_keys text[] := ARRAY[
        'average_order_value_minor','business_id','date_from','date_to','discount_minor',
        'gross_collected_minor','gross_sales_minor','items_returned','items_sold',
        'location_id','net_collected_minor','net_sales_minor','net_tax_minor',
        'order_count','refund_total_minor','return_count','returns_subtotal_minor',
        'tax_collected_minor','tax_refunded_minor'
    ];
    v_actual_keys text[];
BEGIN
    PERFORM set_config('request.jwt.claim.sub', v_owner_a::text, true);
    PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_owner_a, 'role', 'authenticated')::text, true);
    SET LOCAL ROLE authenticated;

    v_res := public.get_sales_reporting_summary(jsonb_build_object(
        'business_id', v_biz_a, 'location_id', v_cedar, 'timezone', 'UTC',
        'date_from', '2026-10-07', 'date_to', '2026-10-07'
    ));
    SELECT array_agg(k ORDER BY k) INTO v_actual_keys FROM jsonb_object_keys(v_res) AS k;
    IF v_actual_keys IS DISTINCT FROM v_expected_summary_keys THEN
        RAISE EXCEPTION 'Owner summary keys drifted: %', v_actual_keys;
    END IF;
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['gross_sales_minor'], 20000, 'owner_cedar_gross');
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['refund_total_minor'], 11200, 'owner_cedar_refund');
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['net_collected_minor'], 11200, 'owner_cedar_net');

    v_res := public.get_sales_reporting_summary(jsonb_build_object(
        'business_id', v_biz_a, 'timezone', 'UTC', 'date_from', '2026-10-07', 'date_to', '2026-10-07'
    ));
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['gross_sales_minor'], 115000, 'owner_all_gross');
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['refund_total_minor'], 13200, 'owner_all_refund');
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['net_collected_minor'], 104200, 'owner_all_net');

    v_res := public.get_sales_reporting_series(jsonb_build_object(
        'business_id', v_biz_a, 'timezone', 'UTC', 'date_from', '2026-10-07', 'date_to', '2026-10-07'
    ));
    PERFORM pg_temp._assert_jsonb_array_len(v_res, ARRAY[]::text[], 1, 'owner_series_len');
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['0','gross_sales_minor'], 115000, 'owner_series_gross');

    v_res := public.get_sales_overview_metrics(jsonb_build_object(
        'business_id', v_biz_a, 'timezone', 'UTC', 'date_from', '2026-10-07', 'date_to', '2026-10-07'
    ));
    PERFORM pg_temp._assert_jsonb_bool(v_res, ARRAY['success'], true, 'owner_overview_success');
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['today','gross_sales_minor'], 115000, 'owner_overview_today_gross');

    v_res := public.get_sales_reporting_transactions(jsonb_build_object('business_id', v_biz_a, 'location_id', v_cedar));
    PERFORM pg_temp._assert_jsonb_array_len(v_res, ARRAY[]::text[], 1, 'owner_rep_tx_cedar_len');
    PERFORM pg_temp._assert_jsonb_text(v_res, ARRAY['0','customer_name'], 'Shared Customer', 'owner_rep_tx_cust_name');
    PERFORM pg_temp._assert_jsonb_text(v_res, ARRAY['0','customer_phone'], '+4411111111', 'owner_rep_tx_cust_phone');

    v_res := public.get_sales_transactions(jsonb_build_object(
        'business_id', v_biz_a, 'timezone', 'UTC', 'date_from', '2026-10-07', 'date_to', '2026-10-07'
    ));
    PERFORM pg_temp._assert_jsonb_bool(v_res, ARRAY['success'], true, 'owner_tx_success');
    PERFORM pg_temp._assert_jsonb_int(v_res, ARRAY['total_count'], 5, 'owner_tx_total_count');

    v_res := public.list_sale_returns(jsonb_build_object('business_id', v_biz_a));
    PERFORM pg_temp._assert_jsonb_bool(v_res, ARRAY['success'], true, 'owner_returns_success');
    PERFORM pg_temp._assert_jsonb_int(v_res, ARRAY['total_count'], 2, 'owner_returns_total_count');

    v_res := public.get_customer_reporting_metrics(jsonb_build_object(
        'business_id', v_biz_a, 'customer_id', v_customer_shared
    ));
    PERFORM pg_temp._assert_jsonb_array_len(v_res, ARRAY[]::text[], 1, 'owner_cust_len');
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['0','gross_purchases_minor'], 110000, 'owner_cust_gross');

    BEGIN
        PERFORM public.get_sales_reporting_summary(jsonb_build_object(
            'business_id', v_biz_a, 'location_id', v_foreign_loc, 'timezone', 'UTC',
            'date_from', '2026-10-07', 'date_to', '2026-10-07'
        ));
        RAISE EXCEPTION 'Owner foreign location request unexpectedly succeeded';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    SELECT count(*) INTO v_cnt FROM public.sales WHERE business_id = v_biz_a;
    IF v_cnt IS DISTINCT FROM 3 THEN RAISE EXCEPTION 'Owner sales direct count mismatch: %', v_cnt; END IF;
    SELECT count(*) INTO v_cnt FROM public.sale_items WHERE sale_id IN (v_sale_cedar, v_sale_birch, v_sale_birch_only);
    IF v_cnt IS DISTINCT FROM 3 THEN RAISE EXCEPTION 'Owner sale_items direct count mismatch: %', v_cnt; END IF;
    SELECT count(*) INTO v_cnt FROM public.sale_payments WHERE business_id = v_biz_a;
    IF v_cnt IS DISTINCT FROM 3 THEN RAISE EXCEPTION 'Owner sale_payments direct count mismatch: %', v_cnt; END IF;
    SELECT count(*) INTO v_cnt FROM public.sale_returns WHERE business_id = v_biz_a;
    IF v_cnt IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'Owner sale_returns direct count mismatch: %', v_cnt; END IF;
    SELECT count(*) INTO v_cnt FROM public.sale_return_items WHERE business_id = v_biz_a;
    IF v_cnt IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'Owner sale_return_items direct count mismatch: %', v_cnt; END IF;
    IF has_any_column_privilege(current_user, 'public.sale_reporting_events', 'SELECT')
       OR has_any_column_privilege(current_user, 'public.sale_reporting_transactions', 'SELECT') THEN
        RAISE EXCEPTION 'Authenticated client can read an internal reporting view';
    END IF;
    RESET ROLE;
    RAISE NOTICE 'PASS: Owner reporting and direct table reads preserved, raw reporting views denied';
END;
$owner_check$;

-- ----------------------------------------------------------------------------
-- 3. Cedar sales roles:
--    3A. sales.view ONLY (no customers.view) -> Cedar only + customer PII redacted
--        + customer metrics & customer_id filter denied (42501)
--    3B. sales.view + customers.view -> Cedar only + Cedar customer PII & metrics
-- ----------------------------------------------------------------------------
DO $cedar_sales_check$
DECLARE
    v_biz_a uuid := (SELECT v FROM _reg_ctx WHERE k = 'biz_a');
    v_birch uuid := (SELECT v FROM _reg_ctx WHERE k = 'birch');
    v_cedar_sales uuid := (SELECT v FROM _reg_ctx WHERE k = 'cedar_sales');
    v_cedar_sales_cust uuid := (SELECT v FROM _reg_ctx WHERE k = 'cedar_sales_cust');
    v_customer_shared uuid := (SELECT v FROM _reg_ctx WHERE k = 'customer_shared');
    v_sale_cedar uuid := (SELECT v FROM _reg_ctx WHERE k = 'sale_cedar');
    v_sale_birch uuid := (SELECT v FROM _reg_ctx WHERE k = 'sale_birch');
    v_sale_birch_only uuid := (SELECT v FROM _reg_ctx WHERE k = 'sale_birch_only');
    v_res jsonb;
    v_cnt integer;
    v_fn text;
    v_sqlstate text;
BEGIN
    -- === 3A. Cedar sales.view ONLY (no customers.view) ===
    PERFORM set_config('request.jwt.claim.sub', v_cedar_sales::text, true);
    PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_cedar_sales, 'role', 'authenticated')::text, true);

    FOREACH v_fn IN ARRAY ARRAY[
        'get_sales_reporting_summary', 'get_sales_reporting_series',
        'get_sales_reporting_transactions', 'get_customer_reporting_metrics',
        'get_sales_transactions', 'list_sale_returns',
        'get_sales_overview_metrics', 'check_sales_returns_integrity'
    ] LOOP
        v_sqlstate := NULL;
        BEGIN
            SET LOCAL ROLE authenticated;
            EXECUTE format('SELECT public.%I($1)', v_fn)
            USING jsonb_build_object(
                'business_id', v_biz_a, 'location_id', v_birch, 'timezone', 'UTC',
                'date_from', '2026-10-07', 'date_to', '2026-10-07'
            ) INTO v_res;
            RESET ROLE;
        EXCEPTION WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
        END;
        IF v_sqlstate IS DISTINCT FROM '42501' THEN
            RAISE EXCEPTION 'Cedar-only sales user not denied (42501) for Birch on % (got %)', v_fn, v_sqlstate;
        END IF;
    END LOOP;

    -- Must be denied (42501) on get_customer_reporting_metrics without customers.view
    v_sqlstate := NULL;
    BEGIN
        SET LOCAL ROLE authenticated;
        v_res := public.get_customer_reporting_metrics(jsonb_build_object('business_id', v_biz_a));
        RESET ROLE;
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
    END;
    IF v_sqlstate IS DISTINCT FROM '42501' THEN
        RAISE EXCEPTION 'Cedar sales-only user unexpectedly accessed get_customer_reporting_metrics without customers.view (got %)', v_sqlstate;
    END IF;

    -- Must be denied (42501) filtering get_sales_reporting_transactions by customer_id without customers.view
    v_sqlstate := NULL;
    BEGIN
        SET LOCAL ROLE authenticated;
        v_res := public.get_sales_reporting_transactions(jsonb_build_object('business_id', v_biz_a, 'customer_id', v_customer_shared));
        RESET ROLE;
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
    END;
    IF v_sqlstate IS DISTINCT FROM '42501' THEN
        RAISE EXCEPTION 'Cedar sales-only user unexpectedly filtered by customer_id without customers.view (got %)', v_sqlstate;
    END IF;

    SET LOCAL ROLE authenticated;

    v_res := public.get_sales_reporting_summary(jsonb_build_object(
        'business_id', v_biz_a, 'location_id', 'all', 'timezone', 'UTC',
        'date_from', '2026-10-07', 'date_to', '2026-10-07'
    ));
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['gross_sales_minor'], 20000, 'cedar_all_gross');
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['refund_total_minor'], 11200, 'cedar_all_refund');
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['net_collected_minor'], 11200, 'cedar_all_net');

    v_res := public.get_sales_reporting_series(jsonb_build_object(
        'business_id', v_biz_a, 'timezone', 'UTC', 'date_from', '2026-10-07', 'date_to', '2026-10-07'
    ));
    PERFORM pg_temp._assert_jsonb_array_len(v_res, ARRAY[]::text[], 1, 'cedar_series_len');
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['0','gross_sales_minor'], 20000, 'cedar_series_gross');

    -- Customer PII must be redacted to explicit JSON null on reporting transactions, sales transactions, and returns
    v_res := public.get_sales_reporting_transactions(jsonb_build_object('business_id', v_biz_a));
    PERFORM pg_temp._assert_jsonb_array_len(v_res, ARRAY[]::text[], 1, 'cedar_rep_tx_len');
    PERFORM pg_temp._assert_jsonb_text(v_res, ARRAY['0','sale_number'], 'REG-CEDAR-1', 'cedar_rep_tx_num');
    PERFORM pg_temp._assert_jsonb_null_field(v_res, ARRAY['0','customer_id'], 'cedar_rep_tx_redacted_cust_id');
    PERFORM pg_temp._assert_jsonb_null_field(v_res, ARRAY['0','customer_name'], 'cedar_rep_tx_redacted_cust_name');
    PERFORM pg_temp._assert_jsonb_null_field(v_res, ARRAY['0','customer_phone'], 'cedar_rep_tx_redacted_cust_phone');

    v_res := public.get_sales_transactions(jsonb_build_object(
        'business_id', v_biz_a, 'timezone', 'UTC', 'date_from', '2026-10-07', 'date_to', '2026-10-07'
    ));
    PERFORM pg_temp._assert_jsonb_int(v_res, ARRAY['total_count'], 2, 'cedar_tx_count');
    PERFORM pg_temp._assert_jsonb_array_len(v_res, ARRAY['transactions'], 2, 'cedar_tx_arr_len');
    PERFORM pg_temp._assert_jsonb_null_field(v_res, ARRAY['transactions','0','customer_name'], 'cedar_tx_redacted_cust_name');
    PERFORM pg_temp._assert_jsonb_null_field(v_res, ARRAY['transactions','0','customer_phone'], 'cedar_tx_redacted_cust_phone');
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_res->'transactions') r WHERE r->>'location_id' = v_birch::text) THEN
        RAISE EXCEPTION 'Cedar-only get_sales_transactions leaked Birch: %', v_res;
    END IF;

    -- Search oracle check: searching by customer name/phone without customers.view must return 0 rows
    v_res := public.get_sales_transactions(jsonb_build_object(
        'business_id', v_biz_a, 'timezone', 'UTC', 'date_from', '2026-10-07', 'date_to', '2026-10-07',
        'search', 'Shared Customer'
    ));
    PERFORM pg_temp._assert_jsonb_int(v_res, ARRAY['total_count'], 0, 'cedar_tx_no_cust_search_oracle');

    v_res := public.list_sale_returns(jsonb_build_object('business_id', v_biz_a));
    PERFORM pg_temp._assert_jsonb_int(v_res, ARRAY['total_count'], 1, 'cedar_ret_count');
    PERFORM pg_temp._assert_jsonb_text(v_res, ARRAY['returns','0','return_number'], 'REG-RET-CEDAR', 'cedar_ret_num');
    PERFORM pg_temp._assert_jsonb_null_field(v_res, ARRAY['returns','0','customer_name'], 'cedar_ret_redacted_cust_name');
    PERFORM pg_temp._assert_jsonb_null_field(v_res, ARRAY['returns','0','customer_phone'], 'cedar_ret_redacted_cust_phone');

    v_res := public.list_sale_returns(jsonb_build_object('business_id', v_biz_a, 'sale_id', v_sale_birch));
    PERFORM pg_temp._assert_jsonb_int(v_res, ARRAY['total_count'], 0, 'cedar_ret_birch_sale_count');
    PERFORM pg_temp._assert_jsonb_array_len(v_res, ARRAY['returns'], 0, 'cedar_ret_birch_sale_len');

    SELECT count(*) INTO v_cnt FROM public.sales WHERE business_id = v_biz_a;
    IF v_cnt IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Cedar-only sales RLS leaked Birch: %', v_cnt; END IF;
    SELECT count(*) INTO v_cnt FROM public.sales WHERE id IN (v_sale_birch, v_sale_birch_only);
    IF v_cnt IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'Cedar-only direct Birch sales visible: %', v_cnt; END IF;
    SELECT count(*) INTO v_cnt FROM public.sale_items WHERE sale_id IN (v_sale_cedar, v_sale_birch, v_sale_birch_only);
    IF v_cnt IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Cedar-only sale_items RLS leaked Birch: %', v_cnt; END IF;
    SELECT count(*) INTO v_cnt FROM public.sale_payments WHERE business_id = v_biz_a;
    IF v_cnt IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Cedar-only sale_payments RLS leaked Birch: %', v_cnt; END IF;
    SELECT count(*) INTO v_cnt FROM public.sale_returns WHERE business_id = v_biz_a;
    IF v_cnt IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Cedar-only sale_returns RLS leaked Birch: %', v_cnt; END IF;
    SELECT count(*) INTO v_cnt FROM public.sale_return_items WHERE business_id = v_biz_a;
    IF v_cnt IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Cedar-only sale_return_items RLS leaked Birch: %', v_cnt; END IF;
    IF has_any_column_privilege(current_user, 'public.sale_reporting_events', 'SELECT')
       OR has_any_column_privilege(current_user, 'public.sale_reporting_transactions', 'SELECT') THEN
        RAISE EXCEPTION 'Authenticated client can read an internal reporting view';
    END IF;
    RESET ROLE;

    -- === 3B. Cedar sales.view + customers.view ===
    PERFORM set_config('request.jwt.claim.sub', v_cedar_sales_cust::text, true);
    PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_cedar_sales_cust, 'role', 'authenticated')::text, true);
    SET LOCAL ROLE authenticated;

    v_res := public.get_sales_reporting_transactions(jsonb_build_object('business_id', v_biz_a));
    PERFORM pg_temp._assert_jsonb_array_len(v_res, ARRAY[]::text[], 1, 'cedar_sc_rep_tx_len');
    PERFORM pg_temp._assert_jsonb_text(v_res, ARRAY['0','customer_name'], 'Shared Customer', 'cedar_sc_cust_name');
    PERFORM pg_temp._assert_jsonb_text(v_res, ARRAY['0','customer_phone'], '+4411111111', 'cedar_sc_cust_phone');

    v_res := public.get_customer_reporting_metrics(jsonb_build_object('business_id', v_biz_a));
    PERFORM pg_temp._assert_jsonb_array_len(v_res, ARRAY[]::text[], 1, 'cedar_sc_cust_len');
    PERFORM pg_temp._assert_jsonb_text(v_res, ARRAY['0','customer_id'], v_customer_shared::text, 'cedar_sc_cust_id');
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['0','gross_purchases_minor'], 20000, 'cedar_sc_cust_gross');
    PERFORM pg_temp._assert_jsonb_int(v_res, ARRAY['0','order_count'], 1, 'cedar_sc_cust_orders');
    RESET ROLE;

    -- Still denied on Birch for get_customer_reporting_metrics
    v_sqlstate := NULL;
    BEGIN
        SET LOCAL ROLE authenticated;
        v_res := public.get_customer_reporting_metrics(jsonb_build_object('business_id', v_biz_a, 'location_id', v_birch));
        RESET ROLE;
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
    END;
    IF v_sqlstate IS DISTINCT FROM '42501' THEN
        RAISE EXCEPTION 'Cedar sales+customers user not denied (42501) on Birch customer metrics (got %)', v_sqlstate;
    END IF;

    RAISE NOTICE 'PASS: Cedar sales-only (customer PII redacted, customer metrics denied) and Cedar sales+customers strictly isolated to Cedar';
END;
$cedar_sales_check$;

-- ----------------------------------------------------------------------------
-- 4. Denied authenticated actors: inventory-only, customers-only, foreign
--    tenant, revoked membership, and removed team member
-- ----------------------------------------------------------------------------
DO $denied_auth_check$
DECLARE
    v_biz_a uuid := (SELECT v FROM _reg_ctx WHERE k = 'biz_a');
    v_cedar uuid := (SELECT v FROM _reg_ctx WHERE k = 'cedar');
    v_sale_cedar uuid := (SELECT v FROM _reg_ctx WHERE k = 'sale_cedar');
    v_sale_birch uuid := (SELECT v FROM _reg_ctx WHERE k = 'sale_birch');
    v_sale_birch_only uuid := (SELECT v FROM _reg_ctx WHERE k = 'sale_birch_only');
    v_payload jsonb;
    v_fn text;
    v_res jsonb;
    v_sqlstate text;
    v_cnt integer;
BEGIN
    FOR v_payload IN
        SELECT jsonb_build_object('label', label, 'uid', uid)
        FROM (VALUES
            ('cedar_inventory', (SELECT v FROM _reg_ctx WHERE k = 'cedar_inventory')),
            ('cedar_customers_only', (SELECT v FROM _reg_ctx WHERE k = 'cedar_cust_only')),
            ('foreign_owner', (SELECT v FROM _reg_ctx WHERE k = 'owner_b')),
            ('revoked_membership', (SELECT v FROM _reg_ctx WHERE k = 'revoked_member')),
            ('removed_team_member', (SELECT v FROM _reg_ctx WHERE k = 'removed_tm'))
        ) AS denied(label, uid)
    LOOP
        PERFORM set_config('request.jwt.claim.sub', v_payload->>'uid', true);
        PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_payload->>'uid', 'role', 'authenticated')::text, true);

        FOREACH v_fn IN ARRAY ARRAY[
            'get_sales_reporting_summary', 'get_sales_reporting_series',
            'get_sales_reporting_transactions', 'get_customer_reporting_metrics',
            'get_sales_transactions', 'list_sale_returns',
            'get_sales_overview_metrics', 'check_sales_returns_integrity'
        ] LOOP
            v_sqlstate := NULL;
            BEGIN
                SET LOCAL ROLE authenticated;
                EXECUTE format('SELECT public.%I($1)', v_fn)
                USING jsonb_build_object(
                    'business_id', v_biz_a, 'location_id', v_cedar, 'timezone', 'UTC',
                    'date_from', '2026-10-07', 'date_to', '2026-10-07'
                ) INTO v_res;
                RESET ROLE;
            EXCEPTION WHEN OTHERS THEN
                GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
            END;
            IF v_sqlstate IS DISTINCT FROM '42501' THEN
                RAISE EXCEPTION 'Denied actor % not blocked (42501) on % explicit Cedar (got %)', v_payload->>'label', v_fn, v_sqlstate;
            END IF;

            v_sqlstate := NULL;
            BEGIN
                SET LOCAL ROLE authenticated;
                EXECUTE format('SELECT public.%I($1)', v_fn)
                USING jsonb_build_object(
                    'business_id', v_biz_a, 'timezone', 'UTC',
                    'date_from', '2026-10-07', 'date_to', '2026-10-07'
                ) INTO v_res;
                RESET ROLE;
            EXCEPTION WHEN OTHERS THEN
                GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
            END;
            IF v_sqlstate IS DISTINCT FROM '42501' THEN
                RAISE EXCEPTION 'Denied actor % not blocked (42501) on % all-locations (got %)', v_payload->>'label', v_fn, v_sqlstate;
            END IF;
        END LOOP;

        SET LOCAL ROLE authenticated;
        SELECT (SELECT count(*) FROM public.sales WHERE business_id = v_biz_a)
             + (SELECT count(*) FROM public.sale_items WHERE sale_id IN (v_sale_cedar, v_sale_birch, v_sale_birch_only))
             + (SELECT count(*) FROM public.sale_payments WHERE business_id = v_biz_a)
             + (SELECT count(*) FROM public.sale_returns WHERE business_id = v_biz_a)
             + (SELECT count(*) FROM public.sale_return_items WHERE business_id = v_biz_a)
          INTO v_cnt;
        RESET ROLE;
        IF v_cnt IS DISTINCT FROM 0 THEN
            RAISE EXCEPTION 'Denied actor % saw % rows via direct tables', v_payload->>'label', v_cnt;
        END IF;
    END LOOP;
    RAISE NOTICE 'PASS: Inventory-only, customers-only, foreign tenant, revoked membership, and removed team member blocked everywhere';
END;
$denied_auth_check$;

-- ----------------------------------------------------------------------------
-- 5. Anonymous & unauthenticated callers: ACL revoked + 42501 on all surfaces
-- ----------------------------------------------------------------------------
DO $anon_check$
DECLARE
    v_biz_a uuid := (SELECT v FROM _reg_ctx WHERE k = 'biz_a');
    v_fn text;
    v_rel text;
    v_res jsonb;
    v_cnt integer;
    v_sqlstate text;
BEGIN
    PERFORM set_config('request.jwt.claim.sub', '', true);
    PERFORM set_config('request.jwt.claims', '{}', true);

    FOREACH v_fn IN ARRAY ARRAY[
        'get_sales_reporting_summary', 'get_sales_reporting_series',
        'get_sales_reporting_transactions', 'get_customer_reporting_metrics',
        'get_sales_transactions', 'list_sale_returns',
        'get_sales_overview_metrics', 'check_sales_returns_integrity'
    ] LOOP
        IF has_function_privilege('anon', 'public.' || v_fn || '(jsonb)', 'EXECUTE') IS NOT FALSE THEN
            RAISE EXCEPTION 'Anonymous role unexpectedly retains EXECUTE on public.%(jsonb)', v_fn;
        END IF;

        v_sqlstate := NULL;
        BEGIN
            SET LOCAL ROLE authenticated;
            EXECUTE format('SELECT public.%I($1)', v_fn)
            USING jsonb_build_object('business_id', v_biz_a) INTO v_res;
            RESET ROLE;
        EXCEPTION WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
        END;
        IF v_sqlstate IS DISTINCT FROM '42501' THEN
            RAISE EXCEPTION 'Unauthenticated (NULL sub) caller not blocked (42501) on % (got %)', v_fn, v_sqlstate;
        END IF;
    END LOOP;

    FOREACH v_rel IN ARRAY ARRAY[
        'sales', 'sale_items', 'sale_payments', 'sale_returns',
        'sale_return_items', 'sale_reporting_events', 'sale_reporting_transactions'
    ] LOOP
        IF has_table_privilege('anon', 'public.' || v_rel, 'SELECT') IS NOT FALSE THEN
            RAISE EXCEPTION 'Anonymous role unexpectedly retains SELECT on public.%', v_rel;
        END IF;

        v_sqlstate := NULL;
        BEGIN
            SET LOCAL ROLE anon;
            EXECUTE format('SELECT count(*) FROM public.%I', v_rel) INTO v_cnt;
            RESET ROLE;
        EXCEPTION WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
        END;
        IF v_sqlstate IS DISTINCT FROM '42501' THEN
            RAISE EXCEPTION 'Anonymous caller not blocked (42501) on relation % (got %)', v_rel, v_sqlstate;
        END IF;
    END LOOP;
    RAISE NOTICE 'PASS: Anonymous and unauthenticated callers denied (42501) on all RPCs, views, and tables';
END;
$anon_check$;

-- ----------------------------------------------------------------------------
-- 6. Edge roles (R3 least privilege):
--    - insights.view-only (Cedar): ALLOWED on aggregate analytics RPCs
--      (summary, series, overview) strictly scoped to Cedar (Birch 42501);
--      DENIED (42501 / 0 rows) on ALL detailed/customer/return/integrity RPCs
--      and ALL 7 tables/views
--    - empty-selected fails closed
--    - refund-only (Cedar) lists Cedar returns with customer PII redacted
-- ----------------------------------------------------------------------------
DO $edge_roles_check$
DECLARE
    v_biz_a uuid := (SELECT v FROM _reg_ctx WHERE k = 'biz_a');
    v_cedar uuid := (SELECT v FROM _reg_ctx WHERE k = 'cedar');
    v_birch uuid := (SELECT v FROM _reg_ctx WHERE k = 'birch');
    v_sale_cedar uuid := (SELECT v FROM _reg_ctx WHERE k = 'sale_cedar');
    v_sale_birch uuid := (SELECT v FROM _reg_ctx WHERE k = 'sale_birch');
    v_sale_birch_only uuid := (SELECT v FROM _reg_ctx WHERE k = 'sale_birch_only');
    v_empty_selected uuid := (SELECT v FROM _reg_ctx WHERE k = 'empty_selected');
    v_insights_cedar uuid := (SELECT v FROM _reg_ctx WHERE k = 'insights_cedar');
    v_refund_cedar uuid := (SELECT v FROM _reg_ctx WHERE k = 'refund_cedar');
    v_res jsonb;
    v_fn text;
    v_sqlstate text;
    v_cnt integer;
BEGIN
    -- 6A. insights.view-only (Cedar)
    PERFORM set_config('request.jwt.claim.sub', v_insights_cedar::text, true);
    PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_insights_cedar, 'role', 'authenticated')::text, true);

    -- Allowed on aggregate-only RPCs for Cedar (omitted/'all' -> Cedar only)
    SET LOCAL ROLE authenticated;
    v_res := public.get_sales_reporting_summary(jsonb_build_object(
        'business_id', v_biz_a, 'timezone', 'UTC', 'date_from', '2026-10-07', 'date_to', '2026-10-07'
    ));
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['gross_sales_minor'], 20000, 'insights_cedar_summary_gross');
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['refund_total_minor'], 11200, 'insights_cedar_summary_refund');
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['net_collected_minor'], 11200, 'insights_cedar_summary_net');

    v_res := public.get_sales_reporting_series(jsonb_build_object(
        'business_id', v_biz_a, 'timezone', 'UTC', 'date_from', '2026-10-07', 'date_to', '2026-10-07'
    ));
    PERFORM pg_temp._assert_jsonb_array_len(v_res, ARRAY[]::text[], 1, 'insights_cedar_series_len');
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['0','gross_sales_minor'], 20000, 'insights_cedar_series_gross');

    v_res := public.get_sales_overview_metrics(jsonb_build_object(
        'business_id', v_biz_a, 'timezone', 'UTC', 'date_from', '2026-10-07', 'date_to', '2026-10-07'
    ));
    PERFORM pg_temp._assert_jsonb_bool(v_res, ARRAY['success'], true, 'insights_cedar_overview_ok');
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['today','gross_sales_minor'], 20000, 'insights_cedar_overview_gross');
    RESET ROLE;

    -- Denied (42501) on explicit Birch even for aggregate RPCs
    FOREACH v_fn IN ARRAY ARRAY[
        'get_sales_reporting_summary', 'get_sales_reporting_series', 'get_sales_overview_metrics'
    ] LOOP
        v_sqlstate := NULL;
        BEGIN
            SET LOCAL ROLE authenticated;
            EXECUTE format('SELECT public.%I($1)', v_fn)
            USING jsonb_build_object(
                'business_id', v_biz_a, 'location_id', v_birch, 'timezone', 'UTC',
                'date_from', '2026-10-07', 'date_to', '2026-10-07'
            ) INTO v_res;
            RESET ROLE;
        EXCEPTION WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
        END;
        IF v_sqlstate IS DISTINCT FROM '42501' THEN
            RAISE EXCEPTION 'Insights Cedar actor not denied (42501) on Birch % (got %)', v_fn, v_sqlstate;
        END IF;
    END LOOP;

    -- Denied (42501) on ALL 5 detailed / customer / return / integrity RPCs even for Cedar
    FOREACH v_fn IN ARRAY ARRAY[
        'get_sales_reporting_transactions', 'get_customer_reporting_metrics',
        'get_sales_transactions', 'list_sale_returns', 'check_sales_returns_integrity'
    ] LOOP
        v_sqlstate := NULL;
        BEGIN
            SET LOCAL ROLE authenticated;
            EXECUTE format('SELECT public.%I($1)', v_fn)
            USING jsonb_build_object(
                'business_id', v_biz_a, 'location_id', v_cedar, 'timezone', 'UTC',
                'date_from', '2026-10-07', 'date_to', '2026-10-07'
            ) INTO v_res;
            RESET ROLE;
        EXCEPTION WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
        END;
        IF v_sqlstate IS DISTINCT FROM '42501' THEN
            RAISE EXCEPTION 'Insights-only actor not denied (42501) on detailed RPC % (got %)', v_fn, v_sqlstate;
        END IF;
    END LOOP;

    -- 0 rows on all 5 direct tables
    SET LOCAL ROLE authenticated;
    SELECT (SELECT count(*) FROM public.sales WHERE business_id = v_biz_a)
         + (SELECT count(*) FROM public.sale_items WHERE sale_id IN (v_sale_cedar, v_sale_birch, v_sale_birch_only))
         + (SELECT count(*) FROM public.sale_payments WHERE business_id = v_biz_a)
         + (SELECT count(*) FROM public.sale_returns WHERE business_id = v_biz_a)
         + (SELECT count(*) FROM public.sale_return_items WHERE business_id = v_biz_a)
      INTO v_cnt;
    RESET ROLE;
    IF v_cnt IS DISTINCT FROM 0 THEN
        RAISE EXCEPTION 'Insights-only actor saw % rows via direct sales/refund tables or views', v_cnt;
    END IF;

    -- 6B. Empty-selected sales actor fails closed
    PERFORM set_config('request.jwt.claim.sub', v_empty_selected::text, true);
    PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_empty_selected, 'role', 'authenticated')::text, true);
    SET LOCAL ROLE authenticated;
    v_res := public.get_sales_reporting_summary(jsonb_build_object(
        'business_id', v_biz_a, 'timezone', 'UTC', 'date_from', '2026-10-07', 'date_to', '2026-10-07'
    ));
    PERFORM pg_temp._assert_jsonb_bigint(v_res, ARRAY['gross_sales_minor'], 0, 'empty_sel_gross');
    PERFORM pg_temp._assert_jsonb_int(v_res, ARRAY['order_count'], 0, 'empty_sel_orders');
    BEGIN
        PERFORM public.get_sales_reporting_summary(jsonb_build_object(
            'business_id', v_biz_a, 'location_id', v_cedar, 'timezone', 'UTC',
            'date_from', '2026-10-07', 'date_to', '2026-10-07'
        ));
        RAISE EXCEPTION 'Empty selected-location role unexpectedly accessed Cedar';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    RESET ROLE;

    -- 6C. Refund-only Cedar actor lists Cedar returns with customer PII redacted; denied on sales summary
    PERFORM set_config('request.jwt.claim.sub', v_refund_cedar::text, true);
    PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_refund_cedar, 'role', 'authenticated')::text, true);
    SET LOCAL ROLE authenticated;
    v_res := public.list_sale_returns(jsonb_build_object('business_id', v_biz_a));
    PERFORM pg_temp._assert_jsonb_int(v_res, ARRAY['total_count'], 1, 'refund_cedar_ret_count');
    PERFORM pg_temp._assert_jsonb_text(v_res, ARRAY['returns','0','return_number'], 'REG-RET-CEDAR', 'refund_cedar_ret_num');
    PERFORM pg_temp._assert_jsonb_null_field(v_res, ARRAY['returns','0','customer_name'], 'refund_cedar_redacted_cust_name');
    PERFORM pg_temp._assert_jsonb_null_field(v_res, ARRAY['returns','0','customer_phone'], 'refund_cedar_redacted_cust_phone');
    BEGIN
        PERFORM public.get_sales_reporting_summary(jsonb_build_object(
            'business_id', v_biz_a, 'location_id', v_cedar, 'timezone', 'UTC',
            'date_from', '2026-10-07', 'date_to', '2026-10-07'
        ));
        RAISE EXCEPTION 'Refund-only actor unexpectedly accessed sales summary';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    RESET ROLE;

    RAISE NOTICE 'PASS: R3 edge roles enforced (insights-only aggregate Cedar only & detailed denied; empty-selected; refund-only PII redacted)';
END;
$edge_roles_check$;

-- ----------------------------------------------------------------------------
-- 7. R1 Legitimate POS Write Compatibility (Owner & Cedar POS+Refund):
--    Money, Stock (+ ledger), Document (get_sale_details + list_sale_returns +
--    held-to-complete conversion + discard), and Duplicate-Handling (idempotent
--    replay + conflicting-payload rejection) + Birch write denial (42501)
-- ----------------------------------------------------------------------------
DO $pos_write_compat$
DECLARE
    v_biz_a uuid := (SELECT v FROM _reg_ctx WHERE k = 'biz_a');
    v_cedar uuid := (SELECT v FROM _reg_ctx WHERE k = 'cedar');
    v_birch uuid := (SELECT v FROM _reg_ctx WHERE k = 'birch');
    v_owner_a uuid := (SELECT v FROM _reg_ctx WHERE k = 'owner_a');
    v_cedar_pos uuid := (SELECT v FROM _reg_ctx WHERE k = 'cedar_pos_refund');
    v_customer_shared uuid := (SELECT v FROM _reg_ctx WHERE k = 'customer_shared');
    v_product_pos uuid := (SELECT v FROM _reg_ctx WHERE k = 'product_pos');
    v_variant_pos uuid := (SELECT v FROM _reg_ctx WHERE k = 'variant_pos');
    v_sale_birch uuid := (SELECT v FROM _reg_ctx WHERE k = 'sale_birch');
    v_item_birch uuid := (SELECT v FROM _reg_ctx WHERE k = 'item_birch');

    v_actor record;
    v_items jsonb;
    v_quote jsonb;
    v_hold jsonb;
    v_held_id uuid;
    v_held_list jsonb;
    v_resumed jsonb;
    v_discarded jsonb;
    v_hold2 jsonb;
    v_held2_id uuid;
    v_sale_key text;
    v_completed jsonb;
    v_completed_replay jsonb;
    v_sale_id uuid;
    v_sale_doc jsonb;
    v_sale_item_id uuid;
    v_total_minor bigint;
    v_half_minor bigint;
    v_pay_sum bigint;
    v_pay_cnt integer;
    v_ret_quote jsonb;
    v_ret_key text;
    v_ret_res jsonb;
    v_ret_replay jsonb;
    v_ret_id uuid;
    v_ret_list jsonb;
    v_ret_conflict_rejected boolean;
    v_qty_before integer;
    v_qty_after_sale integer;
    v_qty_after_ret integer;
    v_ledger_sale_delta integer;
    v_ledger_ret_delta integer;
    v_sqlstate text;
BEGIN
    v_items := jsonb_build_array(jsonb_build_object(
        'product_id', v_product_pos,
        'variant_id', v_variant_pos,
        'quantity', 2
    ));

    FOR v_actor IN
        SELECT * FROM (VALUES
            ('owner', v_owner_a),
            ('cedar_pos_refund', v_cedar_pos)
        ) AS t(label, uid)
    LOOP
        SELECT available_qty INTO v_qty_before
        FROM public.inventory_balances
        WHERE business_id = v_biz_a AND location_id = v_cedar AND variant_id = v_variant_pos;

        PERFORM set_config('request.jwt.claim.sub', v_actor.uid::text, true);
        PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_actor.uid, 'role', 'authenticated')::text, true);
        SET LOCAL ROLE authenticated;

        -- 7A. Quote (money)
        v_quote := public.quote_sale_tax_and_total(v_biz_a, v_items, 'none', 0, 0);
        PERFORM pg_temp._assert_jsonb_bigint(v_quote, ARRAY['subtotal_minor'], 10000, v_actor.label || '_quote_subtotal');
        v_total_minor := (v_quote->>'total_minor')::bigint;
        IF v_total_minor IS NULL OR v_total_minor < 10000 THEN
            RAISE EXCEPTION '[%] Unexpected quote total_minor: %', v_actor.label, v_quote;
        END IF;

        -- 7B. Hold -> List -> Resume -> Discard
        v_hold := public.hold_sale(jsonb_build_object(
            'business_id', v_biz_a, 'location_id', v_cedar, 'customer_id', v_customer_shared,
            'items', v_items, 'note', 'Reg discard hold ' || v_actor.label
        ));
        PERFORM pg_temp._assert_jsonb_bool(v_hold, ARRAY['success'], true, v_actor.label || '_hold_success');
        v_held_id := (v_hold->>'sale_id')::uuid;
        IF v_held_id IS NULL THEN RAISE EXCEPTION '[%] hold_sale null sale_id', v_actor.label; END IF;

        v_held_list := public.list_held_sales(v_biz_a);
        IF v_held_list IS NULL OR jsonb_typeof(v_held_list) IS DISTINCT FROM 'array'
           OR NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_held_list) h WHERE h->>'id' = v_held_id::text OR h->>'sale_id' = v_held_id::text) THEN
            RAISE EXCEPTION '[%] list_held_sales missing held sale %', v_actor.label, v_held_id;
        END IF;

        v_resumed := public.resume_held_sale(jsonb_build_object('business_id', v_biz_a, 'sale_id', v_held_id));
        PERFORM pg_temp._assert_jsonb_bool(v_resumed, ARRAY['success'], true, v_actor.label || '_resume_success');

        v_discarded := public.discard_held_sale(jsonb_build_object('business_id', v_biz_a, 'sale_id', v_held_id));
        PERFORM pg_temp._assert_jsonb_bool(v_discarded, ARRAY['success'], true, v_actor.label || '_discard_success');

        -- 7C. Hold -> Resume -> Complete Sale (held-to-complete conversion + split payments)
        v_hold2 := public.hold_sale(jsonb_build_object(
            'business_id', v_biz_a, 'location_id', v_cedar, 'customer_id', v_customer_shared,
            'items', v_items, 'note', 'Reg convert hold ' || v_actor.label
        ));
        PERFORM pg_temp._assert_jsonb_bool(v_hold2, ARRAY['success'], true, v_actor.label || '_hold2_success');
        v_held2_id := (v_hold2->>'sale_id')::uuid;

        v_resumed := public.resume_held_sale(jsonb_build_object('business_id', v_biz_a, 'sale_id', v_held2_id));
        PERFORM pg_temp._assert_jsonb_bool(v_resumed, ARRAY['success'], true, v_actor.label || '_resume2_success');

        v_half_minor := v_total_minor / 2;
        v_sale_key := 'reg-pos-' || v_actor.label || '-' || gen_random_uuid()::text;
        v_completed := public.complete_sale(jsonb_build_object(
            'business_id', v_biz_a,
            'location_id', v_cedar,
            'sale_id', v_held2_id,
            'customer_id', v_customer_shared,
            'items', v_items,
            'payments', jsonb_build_array(
                jsonb_build_object('payment_method', 'cash', 'amount_minor', v_half_minor, 'processing_type', 'recorded'),
                jsonb_build_object('payment_method', 'card', 'amount_minor', v_total_minor - v_half_minor, 'processing_type', 'recorded')
            ),
            'idempotency_key', v_sale_key
        ));
        PERFORM pg_temp._assert_jsonb_bool(v_completed, ARRAY['success'], true, v_actor.label || '_complete_success');
        PERFORM pg_temp._assert_jsonb_bigint(v_completed, ARRAY['total_minor'], v_total_minor, v_actor.label || '_complete_total');
        v_sale_id := (v_completed->>'sale_id')::uuid;
        IF v_sale_id IS DISTINCT FROM v_held2_id THEN
            RAISE EXCEPTION '[%] Held sale % was not converted in place (got %)', v_actor.label, v_held2_id, v_sale_id;
        END IF;

        -- 7D. Duplicate-handling: idempotent replay of complete_sale must return same sale_id & zero extra side effects
        v_completed_replay := public.complete_sale(jsonb_build_object(
            'business_id', v_biz_a,
            'location_id', v_cedar,
            'customer_id', v_customer_shared,
            'items', v_items,
            'payments', jsonb_build_array(
                jsonb_build_object('payment_method', 'cash', 'amount_minor', v_half_minor, 'processing_type', 'recorded'),
                jsonb_build_object('payment_method', 'card', 'amount_minor', v_total_minor - v_half_minor, 'processing_type', 'recorded')
            ),
            'idempotency_key', v_sale_key
        ));
        PERFORM pg_temp._assert_jsonb_bool(v_completed_replay, ARRAY['success'], true, v_actor.label || '_replay_sale_ok');
        PERFORM pg_temp._assert_jsonb_bool(v_completed_replay, ARRAY['is_idempotent_replay'], true, v_actor.label || '_replay_sale_flag');
        PERFORM pg_temp._assert_jsonb_text(v_completed_replay, ARRAY['sale_id'], v_sale_id::text, v_actor.label || '_replay_sale_id');

        -- Money & Document check via tightened RLS and get_sale_details RPC
        SELECT count(*), COALESCE(SUM(amount_minor), 0) INTO v_pay_cnt, v_pay_sum
        FROM public.sale_payments WHERE sale_id = v_sale_id;
        IF v_pay_cnt IS DISTINCT FROM 2 OR v_pay_sum IS DISTINCT FROM v_total_minor THEN
            RAISE EXCEPTION '[%] Split payments mismatch (cnt=%, sum=%, expected=%)', v_actor.label, v_pay_cnt, v_pay_sum, v_total_minor;
        END IF;

        v_sale_doc := public.get_sale_details(v_biz_a, v_sale_id);
        PERFORM pg_temp._assert_jsonb_bool(v_sale_doc, ARRAY['success'], true, v_actor.label || '_sale_doc_ok');
        PERFORM pg_temp._assert_jsonb_text(v_sale_doc, ARRAY['sale','status'], 'completed', v_actor.label || '_sale_doc_status');
        PERFORM pg_temp._assert_jsonb_array_len(v_sale_doc, ARRAY['items'], 1, v_actor.label || '_sale_doc_items');
        PERFORM pg_temp._assert_jsonb_array_len(v_sale_doc, ARRAY['payments'], 2, v_actor.label || '_sale_doc_payments');

        SELECT id INTO v_sale_item_id FROM public.sale_items WHERE sale_id = v_sale_id LIMIT 1;
        IF v_sale_item_id IS NULL THEN RAISE EXCEPTION '[%] Completed sale_item unreadable via RLS', v_actor.label; END IF;

        -- Stock + inventory_ledger verification after sale + idempotent replay (must be -2 total, NOT -4)
        RESET ROLE;
        SELECT available_qty INTO v_qty_after_sale
        FROM public.inventory_balances
        WHERE business_id = v_biz_a AND location_id = v_cedar AND variant_id = v_variant_pos;
        IF v_qty_after_sale IS DISTINCT FROM (v_qty_before - 2) THEN
            RAISE EXCEPTION '[%] Inventory mismatch after sale+replay (before=%, after=%)', v_actor.label, v_qty_before, v_qty_after_sale;
        END IF;
        SELECT COALESCE(SUM(available_delta), 0)::integer INTO v_ledger_sale_delta
        FROM public.inventory_ledger
        WHERE business_id = v_biz_a AND reference_id = v_sale_id AND event_type = 'sale';
        IF v_ledger_sale_delta IS DISTINCT FROM -2 THEN
            RAISE EXCEPTION '[%] Inventory ledger sale delta mismatch (got %)', v_actor.label, v_ledger_sale_delta;
        END IF;

        -- 7E. Quote & process partial sale return + idempotent replay + conflicting-payload rejection
        SET LOCAL ROLE authenticated;
        v_ret_quote := public.quote_sale_return(jsonb_build_object(
            'business_id', v_biz_a, 'sale_id', v_sale_id,
            'items', jsonb_build_array(jsonb_build_object(
                'sale_item_id', v_sale_item_id, 'variant_id', v_variant_pos,
                'quantity', 1, 'restock_condition', 'available'
            ))
        ));
        IF v_ret_quote IS NULL OR (v_ret_quote->>'quote_token') IS NULL THEN
            RAISE EXCEPTION '[%] quote_sale_return missing quote_token', v_actor.label;
        END IF;

        v_ret_key := 'reg-ret-' || v_actor.label || '-' || gen_random_uuid()::text;
        v_ret_res := public.process_sale_return(jsonb_build_object(
            'business_id', v_biz_a, 'sale_id', v_sale_id,
            'reason', 'Reg partial return ' || v_actor.label,
            'refund_method', 'original_payment',
            'quote_token', v_ret_quote->>'quote_token',
            'idempotency_key', v_ret_key,
            'items', jsonb_build_array(jsonb_build_object(
                'sale_item_id', v_sale_item_id, 'variant_id', v_variant_pos,
                'quantity', 1, 'restock_condition', 'available'
            ))
        ));
        PERFORM pg_temp._assert_jsonb_bool(v_ret_res, ARRAY['success'], true, v_actor.label || '_return_success');
        v_ret_id := (v_ret_res->>'return_id')::uuid;
        IF v_ret_id IS NULL THEN RAISE EXCEPTION '[%] process_sale_return null return_id', v_actor.label; END IF;

        -- Idempotent replay of exact same return must return same return_id & zero extra restock
        v_ret_replay := public.process_sale_return(jsonb_build_object(
            'business_id', v_biz_a, 'sale_id', v_sale_id,
            'reason', 'Reg partial return ' || v_actor.label,
            'refund_method', 'original_payment',
            'quote_token', v_ret_quote->>'quote_token',
            'idempotency_key', v_ret_key,
            'items', jsonb_build_array(jsonb_build_object(
                'sale_item_id', v_sale_item_id, 'variant_id', v_variant_pos,
                'quantity', 1, 'restock_condition', 'available'
            ))
        ));
        PERFORM pg_temp._assert_jsonb_bool(v_ret_replay, ARRAY['success'], true, v_actor.label || '_replay_ret_ok');
        PERFORM pg_temp._assert_jsonb_bool(v_ret_replay, ARRAY['is_idempotent_replay'], true, v_actor.label || '_replay_ret_flag');
        PERFORM pg_temp._assert_jsonb_text(v_ret_replay, ARRAY['return_id'], v_ret_id::text, v_actor.label || '_replay_ret_id');

        -- Conflicting payload with same idempotency_key must be rejected
        v_ret_conflict_rejected := false;
        BEGIN
            PERFORM public.process_sale_return(jsonb_build_object(
                'business_id', v_biz_a, 'sale_id', v_sale_id,
                'reason', 'CONFLICTING REASON',
                'refund_method', 'original_payment',
                'idempotency_key', v_ret_key,
                'items', jsonb_build_array(jsonb_build_object(
                    'sale_item_id', v_sale_item_id, 'variant_id', v_variant_pos,
                    'quantity', 1, 'restock_condition', 'available'
                ))
            ));
        EXCEPTION WHEN raise_exception THEN
            v_ret_conflict_rejected := true;
        END;
        IF v_ret_conflict_rejected IS NOT TRUE THEN
            RAISE EXCEPTION '[%] Conflicting return idempotency replay unexpectedly succeeded', v_actor.label;
        END IF;

        -- Document readback via list_sale_returns & direct RLS
        v_ret_list := public.list_sale_returns(jsonb_build_object('business_id', v_biz_a, 'sale_id', v_sale_id));
        PERFORM pg_temp._assert_jsonb_int(v_ret_list, ARRAY['total_count'], 1, v_actor.label || '_ret_list_count');
        IF NOT EXISTS (SELECT 1 FROM public.sale_returns WHERE id = v_ret_id) THEN
            RAISE EXCEPTION '[%] Created sale_return % unreadable via RLS', v_actor.label, v_ret_id;
        END IF;

        -- Stock + inventory_ledger verification after return + idempotent replay (+1 total, NOT +2)
        RESET ROLE;
        SELECT available_qty INTO v_qty_after_ret
        FROM public.inventory_balances
        WHERE business_id = v_biz_a AND location_id = v_cedar AND variant_id = v_variant_pos;
        IF v_qty_after_ret IS DISTINCT FROM (v_qty_after_sale + 1) THEN
            RAISE EXCEPTION '[%] Inventory mismatch after return+replay (after_sale=%, after_ret=%)', v_actor.label, v_qty_after_sale, v_qty_after_ret;
        END IF;
        SELECT COALESCE(SUM(available_delta), 0)::integer INTO v_ledger_ret_delta
        FROM public.inventory_ledger
        WHERE business_id = v_biz_a AND reference_id = v_ret_id AND event_type = 'return_restock';
        IF v_ledger_ret_delta IS DISTINCT FROM 1 THEN
            RAISE EXCEPTION '[%] Inventory ledger return delta mismatch (got %)', v_actor.label, v_ledger_ret_delta;
        END IF;
    END LOOP;

    -- 7F. Verify Cedar-only POS+Refund actor is DENIED (42501) writing to Birch
    PERFORM set_config('request.jwt.claim.sub', v_cedar_pos::text, true);
    PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', v_cedar_pos, 'role', 'authenticated')::text, true);

    v_sqlstate := NULL;
    BEGIN
        SET LOCAL ROLE authenticated;
        PERFORM public.hold_sale(jsonb_build_object('business_id', v_biz_a, 'location_id', v_birch, 'items', v_items));
        RESET ROLE;
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
    END;
    IF v_sqlstate IS DISTINCT FROM '42501' THEN
        RAISE EXCEPTION 'Cedar POS actor not denied (42501) on Birch hold_sale (got %)', v_sqlstate;
    END IF;

    v_sqlstate := NULL;
    BEGIN
        SET LOCAL ROLE authenticated;
        PERFORM public.complete_sale(jsonb_build_object(
            'business_id', v_biz_a, 'location_id', v_birch, 'items', v_items,
            'payments', jsonb_build_array(jsonb_build_object('payment_method', 'cash', 'amount_minor', 10000))
        ));
        RESET ROLE;
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
    END;
    IF v_sqlstate IS DISTINCT FROM '42501' THEN
        RAISE EXCEPTION 'Cedar POS actor not denied (42501) on Birch complete_sale (got %)', v_sqlstate;
    END IF;

    v_sqlstate := NULL;
    BEGIN
        SET LOCAL ROLE authenticated;
        PERFORM public.process_sale_return(jsonb_build_object(
            'business_id', v_biz_a, 'sale_id', v_sale_birch, 'reason', 'Unauthorized Birch return',
            'refund_method', 'original_payment',
            'items', jsonb_build_array(jsonb_build_object('sale_item_id', v_item_birch, 'quantity', 1, 'restock_condition', 'available'))
        ));
        RESET ROLE;
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
    END;
    IF v_sqlstate IS DISTINCT FROM '42501' THEN
        RAISE EXCEPTION 'Cedar POS actor not denied (42501) on Birch process_sale_return (got %)', v_sqlstate;
    END IF;

    RAISE NOTICE 'PASS: R1 POS write compatibility verified (money, stock+ledger, documents, hold-to-complete+discard, idempotent replays & conflict rejection, Birch 42501)';
END;
$pos_write_compat$;

\if :{?verify_app_repairs}
-- 082/083. The tests use the same isolated tenants and roll back with the POS checks.
DO $app_repairs$
DECLARE
  tenant uuid := (SELECT v FROM _reg_ctx WHERE k='biz_a');
  store uuid := (SELECT v FROM _reg_ctx WHERE k='cedar');
  other_store uuid := (SELECT v FROM _reg_ctx WHERE k='birch');
  sale uuid := (SELECT v FROM _reg_ctx WHERE k='sale_cedar');
  actor uuid := (SELECT v FROM _reg_ctx WHERE k='owner_a');
  inventory_actor uuid := (SELECT v FROM _reg_ctx WHERE k='cedar_inventory');
  sales_actor uuid := (SELECT v FROM _reg_ctx WHERE k='cedar_sales');
  new_line uuid := gen_random_uuid();
  role_to_delete uuid := gen_random_uuid();
  result jsonb;
  page_one jsonb;
  page_two jsonb;
BEGIN
  INSERT INTO public.sale_items(id,sale_id,sku_snapshot,product_name_snapshot,quantity,
    unit_price_minor,unit_cost_minor,discount_minor,taxable_amount_minor,tax_minor,line_total_minor)
    VALUES(new_line,sale,'TEST-SECOND','Second line',1,100,0,0,100,0,100);
  -- Split the same refund header across two real item lines.
  UPDATE public.sale_return_items SET total_amount_minor=total_amount_minor-100,unit_price_minor=unit_price_minor-100
    WHERE return_id=(SELECT id FROM public.sale_returns WHERE sale_id=sale AND return_number='REG-RET-CEDAR');
  INSERT INTO public.sale_return_items(return_id,business_id,sale_item_id,quantity,
      unit_price_minor,tax_amount_minor,total_amount_minor,restock_condition)
    SELECT id,tenant,new_line,1,100,0,100,'available' FROM public.sale_returns
    WHERE sale_id=sale AND return_number='REG-RET-CEDAR';
  IF (SELECT (returned_total_minor,net_collected_minor,returned_quantity) IS DISTINCT FROM (11200::bigint,11200::bigint,2)
      FROM public.sale_reporting_transactions WHERE sale_id=sale) IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Multi-line refund amounts or units did not reconcile';
  END IF;
  INSERT INTO public.sales(business_id,location_id,sale_number,subtotal_minor,tax_minor,total_minor,status,currency_code,created_at)
    SELECT tenant,store,'HISTORY-'||n,100,0,100,'completed','GBP','2026-11-01'::timestamptz
    FROM generate_series(1,110) n;
  INSERT INTO public.roles(id,business_id,name,is_system) VALUES(role_to_delete,tenant,'Unused test role',false);
  PERFORM set_config('request.jwt.claim.sub',actor::text,true);
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
  SET LOCAL ROLE authenticated;
  page_one := public.read_sales_history_page(tenant,store,'HISTORY-',false,100,0);
  page_two := public.read_sales_history_page(tenant,store,'HISTORY-',false,100,100);
  IF (page_one->>'total')::int IS DISTINCT FROM 110 OR jsonb_array_length(page_one->'events') IS DISTINCT FROM 100 OR
     jsonb_array_length(page_two->'events') IS DISTINCT FROM 10 OR EXISTS (
         SELECT * FROM jsonb_array_elements(page_one->'events') INTERSECT
         SELECT * FROM jsonb_array_elements(page_two->'events')) THEN
     RAISE EXCEPTION 'History pagination lost or duplicated records';
  END IF;
  result := public.read_sales_history_page(tenant,store,'TEST-SECOND',false,10,0);
  IF NOT (result->'events' @> jsonb_build_array(jsonb_build_object('id',sale))) THEN RAISE EXCEPTION 'Older SKU lookup failed'; END IF;
  result := public.read_sales_history_page(tenant,store,'REG-RET-CEDAR',true,10,0);
  IF jsonb_array_length(result->'returns'->0->'sale_return_items') IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'Return detail missing'; END IF;
  IF (public.read_sales_history_page(tenant,other_store,'TEST-SECOND',false,10,0)->>'total')::int IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'Selected store leaked another store''s SKU into history';
  END IF;
  result := public.save_business_profile(tenant,jsonb_build_object(
    'display_name','Repair fixture','business_type','retail','registered_country','GB','primary_currency','GBP',
    'default_language','en','timezone','UTC','email','','phone','','website','','street_address','','city','','postal_code',''));
  IF (result#>>'{profile,display_name}') IS DISTINCT FROM 'Repair fixture' THEN RAISE EXCEPTION 'Profile save failed'; END IF;
  result := public.delete_custom_role_confirmed(tenant,role_to_delete);
  IF (result->>'deleted') IS DISTINCT FROM 'true' OR (result->>'audit_event_id') IS NULL THEN RAISE EXCEPTION 'Role delete failed'; END IF;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub',inventory_actor::text,true);
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',inventory_actor,'role','authenticated')::text,true);
  SET LOCAL ROLE authenticated;
  IF NOT EXISTS(SELECT 1 FROM public.inventory_balances WHERE business_id=tenant AND location_id=store) OR
     EXISTS(SELECT 1 FROM public.inventory_balances WHERE business_id=tenant AND location_id=other_store) THEN
     RAISE EXCEPTION 'Inventory assignment filter incorrect';
  END IF;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub',sales_actor::text,true);
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',sales_actor,'role','authenticated')::text,true);
  SET LOCAL ROLE authenticated;
  result := public.read_sales_history_page(tenant,NULL,'REG-',false,20,0);
  IF NOT (result->'events' @> jsonb_build_array(jsonb_build_object('id',sale))) OR
     (public.read_sales_history_page(tenant,other_store,'',false,10,0)->>'total')::int IS DISTINCT FROM 0 OR EXISTS (
    SELECT 1 FROM jsonb_array_elements(result->'events') e WHERE e->>'customer' IS NOT NULL) THEN
    RAISE EXCEPTION 'Assigned-store history or customer redaction incorrect';
  END IF;
  RESET ROLE;
END
$app_repairs$;

-- Exercise the app's refund writer with two distinct SKUs in one request.
DO $two_line_refund$
DECLARE
  tenant uuid := (SELECT v FROM _reg_ctx WHERE k = 'biz_a');
  store uuid := (SELECT v FROM _reg_ctx WHERE k = 'cedar');
  owner_id uuid := (SELECT v FROM _reg_ctx WHERE k = 'owner_a');
  pos_actor uuid := (SELECT v FROM _reg_ctx WHERE k = 'cedar_pos_refund');
  product uuid := (SELECT v FROM _reg_ctx WHERE k = 'product_pos');
  first_sku uuid := (SELECT v FROM _reg_ctx WHERE k = 'variant_pos');
  second_sku uuid := gen_random_uuid();
  first_opening integer;
  cart jsonb;
  quote jsonb;
  result jsonb;
  request jsonb;
  sale uuid;
  refund uuid;
  sale_total bigint;
  expected_refund bigint;
BEGIN
  INSERT INTO public.product_variants (id, product_id, sku, retail_price_cents, cost_price_cents, status)
  VALUES (second_sku, product, 'REG-POS-TEE-L', 3000, 1000, 'active');
  SELECT available_qty INTO STRICT first_opening FROM public.inventory_balances
  WHERE business_id = tenant AND location_id = store AND variant_id = first_sku;

  PERFORM set_config('request.jwt.claim.sub', owner_id::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', owner_id, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  PERFORM public.adjust_stock(jsonb_build_object('business_id', tenant, 'location_id', store,
    'variant_id', second_sku, 'quantity_delta', 2, 'reason', 'QA opening stock', 'idempotency_key', gen_random_uuid()));

  PERFORM set_config('request.jwt.claim.sub', pos_actor::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', pos_actor, 'role', 'authenticated')::text, true);
  cart := jsonb_build_array(
    jsonb_build_object('product_id', product, 'variant_id', first_sku, 'quantity', 2),
    jsonb_build_object('product_id', product, 'variant_id', second_sku, 'quantity', 2));
  quote := public.quote_sale_tax_and_total(tenant, cart, 'none', 0, 0);
  sale_total := (quote->>'total_minor')::bigint;
  result := public.complete_sale(jsonb_build_object('business_id', tenant, 'location_id', store,
    'items', cart, 'payments', jsonb_build_array(jsonb_build_object(
      'payment_method', 'cash', 'processing_type', 'recorded', 'amount_minor', sale_total)),
    'idempotency_key', gen_random_uuid()));
  PERFORM pg_temp._assert_jsonb_bool(result, ARRAY['success'], true, 'two_line_checkout');
  sale := (result->>'sale_id')::uuid;

  SELECT jsonb_build_object('business_id', tenant, 'sale_id', sale,
    'items', jsonb_agg(jsonb_build_object('sale_item_id', id, 'variant_id', variant_id,
      'quantity', 1, 'restock_condition', 'available') ORDER BY variant_id)),
    sum(line_total_minor / 2)
    INTO request, expected_refund FROM public.sale_items WHERE sale_id = sale;
  IF jsonb_array_length(request->'items') IS DISTINCT FROM 2 OR expected_refund * 2 IS DISTINCT FROM sale_total THEN
    RAISE EXCEPTION 'Expected two equally divisible sale lines';
  END IF;
  quote := public.quote_sale_return(request);
  PERFORM pg_temp._assert_jsonb_bigint(quote, ARRAY['refund_total_minor'], expected_refund, 'two_line_quote');
  IF nullif(quote->>'quote_token', '') IS NULL THEN RAISE EXCEPTION 'Missing refund quote token'; END IF;
  request := request || jsonb_build_object('reason', 'QA two-line return', 'refund_method', 'original_payment',
    'quote_token', quote->>'quote_token', 'idempotency_key', gen_random_uuid());
  result := public.process_sale_return(request);
  PERFORM pg_temp._assert_jsonb_bool(result, ARRAY['success'], true, 'two_line_return');
  PERFORM pg_temp._assert_jsonb_bigint(result, ARRAY['refund_total_minor'], expected_refund, 'two_line_total');
  refund := (result->>'return_id')::uuid;
  result := public.process_sale_return(request);
  PERFORM pg_temp._assert_jsonb_bool(result, ARRAY['is_idempotent_replay'], true, 'two_line_replay');
  PERFORM pg_temp._assert_jsonb_text(result, ARRAY['return_id'], refund::text, 'two_line_replay_id');
  RESET ROLE;

  IF (SELECT count(*) FROM public.sale_returns WHERE sale_id = sale) <> 1
     OR (SELECT count(*) FROM public.sale_return_items WHERE return_id = refund) <> 2
     OR (SELECT count(DISTINCT sold.variant_id)
         FROM public.sale_return_items returned JOIN public.sale_items sold ON sold.id = returned.sale_item_id
         WHERE returned.return_id = refund AND returned.business_id = tenant AND sold.sale_id = sale
           AND sold.variant_id IN (first_sku, second_sku) AND returned.variant_id = sold.variant_id
           AND returned.quantity = 1 AND returned.total_amount_minor = sold.line_total_minor / 2
           AND returned.tax_amount_minor = sold.tax_minor / 2) <> 2 THEN
    RAISE EXCEPTION 'Refund header or return lines duplicated, missing, or mispriced';
  END IF;
  IF (SELECT count(*) FROM public.inventory_ledger WHERE reference_id = refund) <> 2
     OR (SELECT count(DISTINCT variant_id) FROM public.inventory_ledger WHERE reference_id = refund
         AND event_type = 'return_restock' AND business_id = tenant AND location_id = store
         AND variant_id IN (first_sku, second_sku) AND available_delta = 1) <> 2
     OR (SELECT available_qty FROM public.inventory_balances WHERE business_id = tenant
         AND location_id = store AND variant_id = first_sku) IS DISTINCT FROM first_opening - 1
     OR (SELECT available_qty FROM public.inventory_balances WHERE business_id = tenant
         AND location_id = store AND variant_id = second_sku) IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'Expected one unit restored to each SKU at the original store after replay';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.sale_reporting_transactions
      WHERE sale_id = sale AND business_id = tenant AND location_id = store
        AND purchased_quantity = 4 AND returned_quantity = 2 AND remaining_quantity = 2
        AND returned_total_minor = expected_refund AND net_collected_minor = sale_total - expected_refund
        AND return_state = 'partially_returned') THEN
    RAISE EXCEPTION 'Two-line posted refund disagrees with sales reporting';
  END IF;
  RAISE NOTICE 'PASS: two-SKU sale %, refund %, net % (minor units); one header, two restocks, one idempotent replay',
    sale_total, expected_refund, sale_total - expected_refund;
END;
$two_line_refund$;
\endif
ROLLBACK;
