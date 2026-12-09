-- =============================================================================
-- ThreadStock 5.0 — Synthetic 10K-SKU / 100K-Sales EXPLAIN (ANALYZE, BUFFERS)
-- =============================================================================
-- Runs completely inside a single rolled-back transaction (BEGIN ... ROLLBACK)
-- so ZERO synthetic rows are ever committed to the target database.
--
-- Dataset seeded inside the rolled-back transaction:
--   - 1 synthetic business + 3 locations
--   - 1,667 products x 6 variants = 10,002 SKUs (product_variants)
--   - 10,002 inventory_balances rows
--   - 20,004 inventory_ledger rows (stock_in + sale events)
--   - 100,000 sales rows + 100,000 sale_items rows + 2,000 sale_returns rows
-- =============================================================================

BEGIN;

SET LOCAL statement_timeout = '180s';

DO $$
DECLARE
    v_user_id uuid := '00000000-0000-4000-8000-00000000b001';
    v_biz_id  uuid := '00000000-0000-4000-8000-00000000b002';
    v_loc1    uuid := '00000000-0000-4000-8000-00000000b101';
    v_loc2    uuid := '00000000-0000-4000-8000-00000000b102';
    v_loc3    uuid := '00000000-0000-4000-8000-00000000b103';
BEGIN
    INSERT INTO auth.users (
        id, instance_id, aud, role, email, encrypted_password,
        email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data
    ) VALUES (
        v_user_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
        'bench_10k_100k@threadstock.invalid', '$2a$10$placeholderhashforrollbackonly',
        now(), now(), now(), '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb
    ) ON CONFLICT (id) DO NOTHING;

    INSERT INTO public.businesses (
        id, owner_user_id, legal_name, business_type, country_code, currency_code, location_range
    ) VALUES (
        v_biz_id, v_user_id, 'Benchmark Atelier 10K-100K', 'boutique', 'IN', 'INR', '2-5'
    );

    INSERT INTO public.memberships (business_id, user_id, status)
    VALUES (v_biz_id, v_user_id, 'active')
    ON CONFLICT DO NOTHING;

    INSERT INTO public.locations (id, business_id, name, location_type, status) VALUES
        (v_loc1, v_biz_id, 'Bench Flagship', 'warehouse', 'active'),
        (v_loc2, v_biz_id, 'Bench Depot', 'warehouse', 'active'),
        (v_loc3, v_biz_id, 'Bench Studio', 'warehouse', 'active');

    -- 1,667 products
    INSERT INTO public.products (id, business_id, name, status, track_stock_levels, low_stock_threshold)
    SELECT
        gen_random_uuid(),
        v_biz_id,
        'Bench Garment #' || gs,
        'active',
        true,
        10
    FROM generate_series(1, 1667) AS gs;

    -- 1,667 * 6 = 10,002 SKUs (product_variants)
    INSERT INTO public.product_variants (
        id, product_id, sku, size, color, retail_price_cents, cost_price_cents, status
    )
    SELECT
        gen_random_uuid(),
        p.id,
        'BM-' || substr(p.id::text, 1, 8) || '-' || sz.size_code,
        sz.size_code,
        'Obsidian',
        12500,
        5500,
        'active'
    FROM public.products p
    CROSS JOIN (VALUES ('XS'), ('S'), ('M'), ('L'), ('XL'), ('XXL')) AS sz(size_code)
    WHERE p.business_id = v_biz_id;

    -- 10,002 inventory_balances rows distributed across 3 locations
    INSERT INTO public.inventory_balances (
        business_id, location_id, variant_id, available_qty, committed_qty, damaged_qty
    )
    SELECT
        v_biz_id,
        CASE (rn % 3) WHEN 0 THEN v_loc1 WHEN 1 THEN v_loc2 ELSE v_loc3 END,
        pv.id,
        (rn % 60),
        (rn % 4),
        CASE WHEN rn % 50 = 0 THEN 2 ELSE 0 END
    FROM (
        SELECT pv.id, row_number() OVER (ORDER BY pv.id) AS rn
        FROM public.product_variants pv
        JOIN public.products p ON p.id = pv.product_id
        WHERE p.business_id = v_biz_id
    ) pv;

    -- 20,004 inventory_ledger rows (10,002 stock_in + 10,002 sale events)
    INSERT INTO public.inventory_ledger (
        business_id, location_id, variant_id, event_type, quantity_delta,
        available_delta, committed_delta, damaged_delta, occurred_at
    )
    SELECT
        ib.business_id, ib.location_id, ib.variant_id,
        'stock_in', 50, 50, 0, 0,
        now() - ((row_number() OVER () % 180) || ' days')::interval
    FROM public.inventory_balances ib
    WHERE ib.business_id = v_biz_id
    UNION ALL
    SELECT
        ib.business_id, ib.location_id, ib.variant_id,
        'sale', -2, -2, 0, 0,
        now() - ((row_number() OVER () % 30) || ' days')::interval
    FROM public.inventory_balances ib
    WHERE ib.business_id = v_biz_id;

    -- 100,000 sales rows across 365 days and 3 locations
    INSERT INTO public.sales (
        id, business_id, location_id, sale_number, status,
        subtotal_minor, discount_minor, tax_minor, total_minor,
        currency_code, created_by, completed_at, created_at
    )
    SELECT
        gen_random_uuid(),
        v_biz_id,
        CASE (gs % 3) WHEN 0 THEN v_loc1 WHEN 1 THEN v_loc2 ELSE v_loc3 END,
        'BM-SALE-' || lpad(gs::text, 7, '0'),
        'completed',
        12500, 500, 2160, 14160,
        'INR',
        v_user_id,
        now() - ((gs % 365) || ' days')::interval - ((gs % 86400) || ' seconds')::interval,
        now() - ((gs % 365) || ' days')::interval - ((gs % 86400) || ' seconds')::interval
    FROM generate_series(1, 100000) AS gs;

    -- 100,000 sale_items rows (1 per sale) linked to real seeded variants
    WITH numbered_variants AS (
        SELECT pv.id AS variant_id, pv.product_id, pv.sku,
               row_number() OVER (ORDER BY pv.id) - 1 AS v_idx
        FROM public.product_variants pv
        JOIN public.products p ON p.id = pv.product_id
        WHERE p.business_id = v_biz_id
    ),
    numbered_sales AS (
        SELECT s.id AS sale_id, s.created_at,
               row_number() OVER (ORDER BY s.id) - 1 AS s_idx
        FROM public.sales s
        WHERE s.business_id = v_biz_id
    )
    INSERT INTO public.sale_items (
        sale_id, product_id, variant_id, sku_snapshot, product_name_snapshot,
        variant_title_snapshot, quantity, unit_price_minor, unit_cost_minor,
        discount_minor, taxable_amount_minor, tax_minor, line_total_minor, created_at
    )
    SELECT
        ns.sale_id, nv.product_id, nv.variant_id, nv.sku, 'Bench Garment',
        'Obsidian / M', 1, 12500, 5500, 500, 12000, 2160, 14160, ns.created_at
    FROM numbered_sales ns
    JOIN numbered_variants nv ON nv.v_idx = (ns.s_idx % 10002);

    -- 2,000 completed sale_returns rows
    INSERT INTO public.sale_returns (
        business_id, sale_id, return_number, location_id, reason,
        refund_subtotal_minor, refund_tax_minor, refund_total_minor,
        refund_method, status, created_by, created_at
    )
    SELECT
        s.business_id, s.id, 'BM-RET-' || lpad(row_number() OVER ()::text, 6, '0'),
        s.location_id, 'Size exchange', 12000, 2160, 14160,
        'cash', 'completed', v_user_id, s.created_at + interval '1 hour'
    FROM (
        SELECT id, business_id, location_id, created_at
        FROM public.sales
        WHERE business_id = v_biz_id
        ORDER BY created_at DESC
        LIMIT 2000
    ) s;
END $$;

-- Update planner statistics inside the transaction so EXPLAIN ANALYZE reflects 10K/100K scale
ANALYZE public.products;
ANALYZE public.product_variants;
ANALYZE public.inventory_balances;
ANALYZE public.inventory_ledger;
ANALYZE public.sales;
ANALYZE public.sale_items;
ANALYZE public.sale_returns;

-- Collect EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) metrics for all 7 critical 10K/100K queries
CREATE TEMP TABLE _bench_results (
    query_name text,
    exec_ms numeric,
    plan_ms numeric,
    shared_hit bigint,
    shared_read bigint,
    actual_rows bigint,
    plan_summary text
) ON COMMIT DROP;
GRANT ALL ON TABLE _bench_results TO authenticated;

-- Switch session to authenticated tenant owner to exercise real RLS + SECURITY INVOKER RPCs
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000b001","role":"authenticated"}', true);

DO $$
DECLARE
    v_plan jsonb;
    v_biz uuid := '00000000-0000-4000-8000-00000000b002';
    v_loc1 uuid := '00000000-0000-4000-8000-00000000b101';
BEGIN
    -- Q1: Location inventory totals RPC (10K balances -> 3 aggregated rows)
    EXECUTE format('EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) SELECT * FROM public.get_location_inventory_totals(%L)', v_biz) INTO v_plan;
    INSERT INTO _bench_results VALUES (
        '1. get_location_inventory_totals (10K balances)',
        (v_plan->0->>'Execution Time')::numeric,
        (v_plan->0->>'Planning Time')::numeric,
        COALESCE((v_plan->0->'Plan'->>'Shared Hit Blocks')::bigint, 0),
        COALESCE((v_plan->0->'Plan'->>'Shared Read Blocks')::bigint, 0),
        COALESCE((v_plan->0->'Plan'->>'Actual Rows')::bigint, 0),
        v_plan->0->'Plan'->>'Node Type'
    );

    -- Q2: Product inventory aggregates RPC (10K variants + 10K balances -> 1,667 product rows)
    EXECUTE format('EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) SELECT * FROM public.get_inventory_product_aggregates(%L, %L)', v_biz, v_loc1) INTO v_plan;
    INSERT INTO _bench_results VALUES (
        '2. get_inventory_product_aggregates (10K SKUs, 1 loc)',
        (v_plan->0->>'Execution Time')::numeric,
        (v_plan->0->>'Planning Time')::numeric,
        COALESCE((v_plan->0->'Plan'->>'Shared Hit Blocks')::bigint, 0),
        COALESCE((v_plan->0->'Plan'->>'Shared Read Blocks')::bigint, 0),
        COALESCE((v_plan->0->'Plan'->>'Actual Rows')::bigint, 0),
        v_plan->0->'Plan'->>'Node Type'
    );

    -- Q3: Stock ageing ledger anchors RPC (20K ledger rows -> 10K anchors)
    EXECUTE format('EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) SELECT * FROM public.get_stock_ageing_ledger_anchors(%L, %L)', v_biz, v_loc1) INTO v_plan;
    INSERT INTO _bench_results VALUES (
        '3. get_stock_ageing_ledger_anchors (20K ledger, 1 loc)',
        (v_plan->0->>'Execution Time')::numeric,
        (v_plan->0->>'Planning Time')::numeric,
        COALESCE((v_plan->0->'Plan'->>'Shared Hit Blocks')::bigint, 0),
        COALESCE((v_plan->0->'Plan'->>'Shared Read Blocks')::bigint, 0),
        COALESCE((v_plan->0->'Plan'->>'Actual Rows')::bigint, 0),
        v_plan->0->'Plan'->>'Node Type'
    );

    -- Q4: Demand forecast 30d velocity RPC (20K ledger rows)
    EXECUTE format('EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) SELECT * FROM public.get_demand_forecast_velocity(%L, %L, now(), 30)', v_biz, v_loc1) INTO v_plan;
    INSERT INTO _bench_results VALUES (
        '4. get_demand_forecast_velocity (20K ledger, 30d)',
        (v_plan->0->>'Execution Time')::numeric,
        (v_plan->0->>'Planning Time')::numeric,
        COALESCE((v_plan->0->'Plan'->>'Shared Hit Blocks')::bigint, 0),
        COALESCE((v_plan->0->'Plan'->>'Shared Read Blocks')::bigint, 0),
        COALESCE((v_plan->0->'Plan'->>'Actual Rows')::bigint, 0),
        v_plan->0->'Plan'->>'Node Type'
    );

    -- Q5: Insights 30-day sales + returns period summary RPC (100K sales + 100K items + 2K returns)
    EXECUTE format('EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) SELECT public.get_insights_sales_period_summary(%L, %L, now() - interval ''30 days'', now())', v_biz, v_loc1) INTO v_plan;
    INSERT INTO _bench_results VALUES (
        '5. get_insights_sales_period_summary (100K sales, 30d)',
        (v_plan->0->>'Execution Time')::numeric,
        (v_plan->0->>'Planning Time')::numeric,
        COALESCE((v_plan->0->'Plan'->>'Shared Hit Blocks')::bigint, 0),
        COALESCE((v_plan->0->'Plan'->>'Shared Read Blocks')::bigint, 0),
        COALESCE((v_plan->0->'Plan'->>'Actual Rows')::bigint, 0),
        v_plan->0->'Plan'->>'Node Type'
    );

    -- Q6: Paged sales history RPC (100K sales, page 1 limit 50)
    EXECUTE format('EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) SELECT public.read_sales_history_page(%L, %L, NULL, false, 50, 0)', v_biz, v_loc1) INTO v_plan;
    INSERT INTO _bench_results VALUES (
        '6. read_sales_history_page (100K sales, page 1 x 50)',
        (v_plan->0->>'Execution Time')::numeric,
        (v_plan->0->>'Planning Time')::numeric,
        COALESCE((v_plan->0->'Plan'->>'Shared Hit Blocks')::bigint, 0),
        COALESCE((v_plan->0->'Plan'->>'Shared Read Blocks')::bigint, 0),
        COALESCE((v_plan->0->'Plan'->>'Actual Rows')::bigint, 0),
        v_plan->0->'Plan'->>'Node Type'
    );

    -- Q7: Paged 30d sales range query using idx_sales_biz_loc_status_created (100K sales, range 500)
    EXECUTE format(
        'EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) SELECT id, sale_number, total_minor, created_at FROM public.sales WHERE business_id = %L AND location_id = %L AND status = ''completed'' ORDER BY created_at DESC LIMIT 500 OFFSET 0',
        v_biz, v_loc1
    ) INTO v_plan;
    INSERT INTO _bench_results VALUES (
        '7. Indexed sales page (100K sales, 1 loc, LIMIT 500)',
        (v_plan->0->>'Execution Time')::numeric,
        (v_plan->0->>'Planning Time')::numeric,
        COALESCE((v_plan->0->'Plan'->>'Shared Hit Blocks')::bigint, 0),
        COALESCE((v_plan->0->'Plan'->>'Shared Read Blocks')::bigint, 0),
        COALESCE((v_plan->0->'Plan'->>'Actual Rows')::bigint, 0),
        v_plan->0->'Plan'->>'Node Type'
    );
END $$;

SELECT query_name, round(plan_ms, 2) AS plan_ms, round(exec_ms, 2) AS exec_ms,
       shared_hit, shared_read, actual_rows, plan_summary
FROM _bench_results
ORDER BY query_name;

-- Automated CI regression gate: ensure all 7 scale queries returned real rows
-- and indexed paginated sales queries stay well below latency ceilings.
DO $$
DECLARE
    v_total integer;
    v_empty integer;
    v_indexed_page_ms numeric;
BEGIN
    SELECT count(*), count(*) FILTER (WHERE actual_rows <= 0)
      INTO v_total, v_empty
      FROM _bench_results;

    IF v_total <> 7 THEN
        RAISE EXCEPTION 'Expected 7 benchmark query results, found %', v_total;
    END IF;
    IF v_empty > 0 THEN
        RAISE EXCEPTION 'Found % benchmark queries returning 0 rows (possible RLS/seed regression)', v_empty;
    END IF;

    SELECT exec_ms INTO v_indexed_page_ms
      FROM _bench_results
     WHERE query_name LIKE '7. Indexed sales page%';

    IF v_indexed_page_ms > 2500 THEN
        RAISE EXCEPTION 'Indexed sales page regressed above 2500ms budget: % ms', v_indexed_page_ms;
    END IF;
END $$;

ROLLBACK;
