-- =============================================================================
-- Migration 085: P2 Scale Aggregation RPCs, Composite Indexes & Realtime Sync
-- =============================================================================
-- 1. Adds public.inventory_balances, public.sales, and public.stock_transfers
--    to the supabase_realtime publication with REPLICA IDENTITY FULL so
--    tenant-scoped Realtime filters work cleanly for INSERT/UPDATE/DELETE.
-- 2. Adds composite indexes tuned for 10K-SKU / 100K-sales workloads.
-- 3. Adds SECURITY INVOKER server-side aggregation RPCs (immutable search_path,
--    strict business_id + authorized-location scoping, authenticated-only ACL)
--    to replace unbounded client-side table scans.
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. Supabase Realtime publication & replica identity
-- -----------------------------------------------------------------------------
ALTER TABLE public.inventory_balances REPLICA IDENTITY FULL;
ALTER TABLE public.sales REPLICA IDENTITY FULL;
ALTER TABLE public.stock_transfers REPLICA IDENTITY FULL;

DO $$
DECLARE
    tbl text;
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        FOREACH tbl IN ARRAY ARRAY['inventory_balances', 'sales', 'stock_transfers'] LOOP
            IF NOT EXISTS (
                SELECT 1
                FROM pg_publication_tables
                WHERE pubname = 'supabase_realtime'
                  AND schemaname = 'public'
                  AND tablename = tbl
            ) THEN
                EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', tbl);
            END IF;
        END LOOP;
    END IF;
END $$;

-- -----------------------------------------------------------------------------
-- 2. Composite scale indexes (10K SKUs / 100K sales)
-- -----------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_sales_biz_loc_status_created
    ON public.sales (business_id, location_id, status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_sale_returns_biz_loc_status_created
    ON public.sale_returns (business_id, location_id, status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_inventory_ledger_biz_var_occurred_desc
    ON public.inventory_ledger (business_id, variant_id, occurred_at DESC);

CREATE INDEX IF NOT EXISTS idx_inventory_ledger_biz_loc_var_occurred
    ON public.inventory_ledger (business_id, location_id, variant_id, occurred_at DESC);

CREATE INDEX IF NOT EXISTS idx_inventory_balances_biz_loc_avail
    ON public.inventory_balances (business_id, location_id)
    WHERE available_qty > 0;

CREATE INDEX IF NOT EXISTS idx_inventory_balances_biz_damaged
    ON public.inventory_balances (business_id, location_id)
    WHERE damaged_qty > 0;

CREATE INDEX IF NOT EXISTS idx_product_variants_product_id_id
    ON public.product_variants (product_id, id);

-- -----------------------------------------------------------------------------
-- 3. Server-side aggregation RPCs (SECURITY INVOKER, immutable search_path)
-- -----------------------------------------------------------------------------

-- 3A. Per-location inventory totals (replaces unbounded inventory_balances scan in LocationsView)
CREATE OR REPLACE FUNCTION public.get_location_inventory_totals(
    p_business_id uuid
)
RETURNS TABLE (
    location_id uuid,
    total_available bigint,
    total_committed bigint,
    total_damaged bigint,
    active_sku_count bigint
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = pg_catalog
AS $$
    WITH allowed AS MATERIALIZED (
        SELECT a.location_id
        FROM public.get_user_authorized_locations(ARRAY['inventory.view', 'inventory.manage', 'settings.view']) a
        WHERE a.business_id = p_business_id
    )
    SELECT
        ib.location_id,
        COALESCE(SUM(GREATEST(ib.available_qty, 0)), 0)::bigint AS total_available,
        COALESCE(SUM(GREATEST(ib.committed_qty, 0)), 0)::bigint AS total_committed,
        COALESCE(SUM(GREATEST(ib.damaged_qty, 0)), 0)::bigint AS total_damaged,
        COUNT(DISTINCT ib.variant_id) FILTER (WHERE ib.available_qty > 0)::bigint AS active_sku_count
    FROM public.inventory_balances ib
    JOIN allowed a ON a.location_id = ib.location_id
    WHERE ib.business_id = p_business_id
    GROUP BY ib.location_id;
$$;

REVOKE ALL ON FUNCTION public.get_location_inventory_totals(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_location_inventory_totals(uuid) TO authenticated;

-- 3B. Per-product inventory aggregates (replaces unbounded product_variants + inventory_balances scans)
CREATE OR REPLACE FUNCTION public.get_inventory_product_aggregates(
    p_business_id uuid,
    p_location_id uuid DEFAULT NULL
)
RETURNS TABLE (
    product_id uuid,
    variant_count bigint,
    available_qty bigint,
    committed_qty bigint,
    damaged_qty bigint
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = pg_catalog
AS $$
    WITH allowed AS MATERIALIZED (
        SELECT a.location_id
        FROM public.get_user_authorized_locations(ARRAY['inventory.view', 'inventory.manage', 'insights.view']) a
        WHERE a.business_id = p_business_id
          AND (p_location_id IS NULL OR a.location_id = p_location_id)
    ),
    variant_balances AS (
        SELECT
            ib.variant_id,
            SUM(ib.available_qty)::bigint AS available_qty,
            SUM(ib.committed_qty)::bigint AS committed_qty,
            SUM(ib.damaged_qty)::bigint AS damaged_qty
        FROM public.inventory_balances ib
        JOIN allowed a ON a.location_id = ib.location_id
        WHERE ib.business_id = p_business_id
        GROUP BY ib.variant_id
    )
    SELECT
        p.id AS product_id,
        COUNT(pv.id)::bigint AS variant_count,
        COALESCE(SUM(vb.available_qty), 0)::bigint AS available_qty,
        COALESCE(SUM(vb.committed_qty), 0)::bigint AS committed_qty,
        COALESCE(SUM(vb.damaged_qty), 0)::bigint AS damaged_qty
    FROM public.products p
    LEFT JOIN public.product_variants pv ON pv.product_id = p.id
    LEFT JOIN variant_balances vb ON vb.variant_id = pv.id
    WHERE p.business_id = p_business_id
    GROUP BY p.id;
$$;

REVOKE ALL ON FUNCTION public.get_inventory_product_aggregates(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_inventory_product_aggregates(uuid, uuid) TO authenticated;

-- 3C. Stock ageing ledger anchor timestamps per (variant_id, location_id)
--     Eliminates client-side full scan of inventory_ledger in StockAgeingRepository.
CREATE OR REPLACE FUNCTION public.get_stock_ageing_ledger_anchors(
    p_business_id uuid,
    p_location_id uuid DEFAULT NULL
)
RETURNS TABLE (
    variant_id uuid,
    location_id uuid,
    last_movement_at timestamptz,
    last_stock_in_at timestamptz,
    first_stock_in_at timestamptz
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = pg_catalog
AS $$
    WITH allowed AS MATERIALIZED (
        SELECT a.location_id
        FROM public.get_user_authorized_locations(ARRAY['inventory.view', 'insights.view']) a
        WHERE a.business_id = p_business_id
          AND (p_location_id IS NULL OR a.location_id = p_location_id)
    )
    SELECT
        il.variant_id,
        il.location_id,
        MAX(COALESCE(il.occurred_at, il.created_at)) AS last_movement_at,
        MAX(COALESCE(il.occurred_at, il.created_at)) FILTER (WHERE il.quantity_delta > 0) AS last_stock_in_at,
        MIN(COALESCE(il.occurred_at, il.created_at)) FILTER (WHERE il.quantity_delta > 0) AS first_stock_in_at
    FROM public.inventory_ledger il
    JOIN allowed a ON a.location_id = il.location_id
    WHERE il.business_id = p_business_id
      AND il.variant_id IS NOT NULL
    GROUP BY il.variant_id, il.location_id;
$$;

REVOKE ALL ON FUNCTION public.get_stock_ageing_ledger_anchors(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_stock_ageing_ledger_anchors(uuid, uuid) TO authenticated;

-- 3D. Demand forecast sales velocity aggregation per (variant_id, location_id)
--     Eliminates downloading the entire inventory_ledger table to DemandForecastRepository.
CREATE OR REPLACE FUNCTION public.get_demand_forecast_velocity(
    p_business_id uuid,
    p_location_id uuid DEFAULT NULL,
    p_as_of timestamptz DEFAULT pg_catalog.now(),
    p_lookback_days integer DEFAULT 30
)
RETURNS TABLE (
    variant_id uuid,
    location_id uuid,
    units_sold_period bigint,
    sale_event_count bigint,
    active_days integer,
    first_event_at timestamptz,
    last_event_at timestamptz
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = pg_catalog
AS $$
    WITH allowed AS MATERIALIZED (
        SELECT a.location_id
        FROM public.get_user_authorized_locations(ARRAY['inventory.view', 'insights.view']) a
        WHERE a.business_id = p_business_id
          AND (p_location_id IS NULL OR a.location_id = p_location_id)
    ),
    bounds AS (
        SELECT
            COALESCE(p_as_of, pg_catalog.now()) AS end_at,
            COALESCE(p_as_of, pg_catalog.now()) - make_interval(days => GREATEST(COALESCE(p_lookback_days, 30), 1)) AS start_at
    )
    SELECT
        il.variant_id,
        il.location_id,
        COALESCE(SUM(ABS(il.quantity_delta)) FILTER (
            WHERE il.event_type IN ('sale', 'stock_out')
              AND il.quantity_delta < 0
              AND il.occurred_at >= b.start_at
        ), 0)::bigint AS units_sold_period,
        COUNT(*) FILTER (
            WHERE il.event_type IN ('sale', 'stock_out')
              AND il.quantity_delta < 0
              AND il.occurred_at >= b.start_at
        )::bigint AS sale_event_count,
        COUNT(DISTINCT (il.occurred_at AT TIME ZONE 'UTC')::date) FILTER (
            WHERE il.event_type IN ('sale', 'stock_out')
              AND il.quantity_delta < 0
              AND il.occurred_at >= b.start_at
        )::integer AS active_days,
        MIN(il.occurred_at) AS first_event_at,
        MAX(il.occurred_at) AS last_event_at
    FROM public.inventory_ledger il
    JOIN allowed a ON a.location_id = il.location_id
    CROSS JOIN bounds b
    WHERE il.business_id = p_business_id
      AND il.variant_id IS NOT NULL
      AND il.occurred_at <= b.end_at
    GROUP BY il.variant_id, il.location_id;
$$;

REVOKE ALL ON FUNCTION public.get_demand_forecast_velocity(uuid, uuid, timestamptz, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_demand_forecast_velocity(uuid, uuid, timestamptz, integer) TO authenticated;

-- 3E. Server-aggregated insights sales + returns period summary
--     Prevents unbounded sales + sale_items + sale_returns scans in Insights & Dashboard.
CREATE OR REPLACE FUNCTION public.get_insights_sales_period_summary(
    p_business_id uuid,
    p_location_id uuid DEFAULT NULL,
    p_start_at timestamptz DEFAULT NULL,
    p_end_at timestamptz DEFAULT NULL
)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = pg_catalog
AS $$
    WITH allowed AS MATERIALIZED (
        SELECT a.location_id
        FROM public.get_user_authorized_locations(ARRAY['sales.view', 'insights.view']) a
        WHERE a.business_id = p_business_id
          AND (p_location_id IS NULL OR a.location_id = p_location_id)
    ),
    scoped_sales AS MATERIALIZED (
        SELECT
            s.id,
            s.location_id,
            s.subtotal_minor,
            s.discount_minor,
            s.tax_minor,
            s.total_minor
        FROM public.sales s
        JOIN allowed a ON a.location_id = s.location_id
        WHERE s.business_id = p_business_id
          AND s.status IN ('completed', 'partially_refunded', 'refunded')
          AND (p_start_at IS NULL OR s.created_at >= p_start_at)
          AND (p_end_at IS NULL OR s.created_at <= p_end_at)
    ),
    scoped_items AS (
        SELECT
            ss.location_id,
            COALESCE(SUM(si.quantity), 0)::bigint AS units_sold,
            COALESCE(SUM(si.quantity::bigint * COALESCE(si.unit_cost_minor, 0)), 0)::bigint AS cogs_minor,
            COUNT(*) FILTER (WHERE si.unit_cost_minor IS NOT NULL)::bigint AS costed_line_count,
            COUNT(*)::bigint AS total_line_count
        FROM scoped_sales ss
        JOIN public.sale_items si ON si.sale_id = ss.id
        GROUP BY ss.location_id
    ),
    scoped_returns AS (
        SELECT
            sr.location_id,
            COUNT(*)::bigint AS return_count,
            COALESCE(SUM(sr.refund_subtotal_minor), 0)::bigint AS refund_subtotal_minor,
            COALESCE(SUM(sr.refund_tax_minor), 0)::bigint AS refund_tax_minor,
            COALESCE(SUM(sr.refund_total_minor), 0)::bigint AS refund_total_minor
        FROM public.sale_returns sr
        JOIN allowed a ON a.location_id = sr.location_id
        WHERE sr.business_id = p_business_id
          AND sr.status = 'completed'
          AND (p_start_at IS NULL OR sr.created_at >= p_start_at)
          AND (p_end_at IS NULL OR sr.created_at <= p_end_at)
        GROUP BY sr.location_id
    ),
    sales_by_loc AS (
        SELECT
            ss.location_id,
            COUNT(*)::bigint AS sale_count,
            COALESCE(SUM(ss.subtotal_minor), 0)::bigint AS gross_subtotal_minor,
            COALESCE(SUM(ss.discount_minor), 0)::bigint AS discount_minor,
            COALESCE(SUM(ss.tax_minor), 0)::bigint AS tax_minor,
            COALESCE(SUM(ss.total_minor), 0)::bigint AS gross_total_minor
        FROM scoped_sales ss
        GROUP BY ss.location_id
    ),
    by_loc AS (
        SELECT
            a.location_id,
            COALESCE(sl.sale_count, 0) AS sale_count,
            COALESCE(sl.gross_subtotal_minor, 0) AS gross_subtotal_minor,
            COALESCE(sl.discount_minor, 0) AS discount_minor,
            COALESCE(sl.tax_minor, 0) AS tax_minor,
            COALESCE(sl.gross_total_minor, 0) AS gross_total_minor,
            COALESCE(si.units_sold, 0) AS units_sold,
            COALESCE(si.cogs_minor, 0) AS cogs_minor,
            COALESCE(si.costed_line_count, 0) AS costed_line_count,
            COALESCE(si.total_line_count, 0) AS total_line_count,
            COALESCE(sr.return_count, 0) AS return_count,
            COALESCE(sr.refund_subtotal_minor, 0) AS refund_subtotal_minor,
            COALESCE(sr.refund_tax_minor, 0) AS refund_tax_minor,
            COALESCE(sr.refund_total_minor, 0) AS refund_total_minor
        FROM allowed a
        LEFT JOIN sales_by_loc sl ON sl.location_id = a.location_id
        LEFT JOIN scoped_items si ON si.location_id = a.location_id
        LEFT JOIN scoped_returns sr ON sr.location_id = a.location_id
    )
    SELECT jsonb_build_object(
        'sale_count', COALESCE(SUM(sale_count), 0),
        'gross_subtotal_minor', COALESCE(SUM(gross_subtotal_minor), 0),
        'discount_minor', COALESCE(SUM(discount_minor), 0),
        'tax_minor', COALESCE(SUM(tax_minor), 0),
        'gross_total_minor', COALESCE(SUM(gross_total_minor), 0),
        'units_sold', COALESCE(SUM(units_sold), 0),
        'cogs_minor', COALESCE(SUM(cogs_minor), 0),
        'costed_line_count', COALESCE(SUM(costed_line_count), 0),
        'total_line_count', COALESCE(SUM(total_line_count), 0),
        'return_count', COALESCE(SUM(return_count), 0),
        'refund_subtotal_minor', COALESCE(SUM(refund_subtotal_minor), 0),
        'refund_tax_minor', COALESCE(SUM(refund_tax_minor), 0),
        'refund_total_minor', COALESCE(SUM(refund_total_minor), 0),
        'net_revenue_minor', COALESCE(SUM(gross_total_minor), 0) - COALESCE(SUM(refund_total_minor), 0),
        'by_location', COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'location_id', location_id,
                    'sale_count', sale_count,
                    'gross_total_minor', gross_total_minor,
                    'refund_total_minor', refund_total_minor,
                    'net_revenue_minor', gross_total_minor - refund_total_minor,
                    'units_sold', units_sold,
                    'cogs_minor', cogs_minor,
                    'return_count', return_count
                )
                ORDER BY location_id
            ),
            '[]'::jsonb
        )
    )
    FROM by_loc;
$$;

REVOKE ALL ON FUNCTION public.get_insights_sales_period_summary(uuid, uuid, timestamptz, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_insights_sales_period_summary(uuid, uuid, timestamptz, timestamptz) TO authenticated;

COMMIT;
