-- Rollback for Migration 085: P2 Scale Aggregation RPCs, Composite Indexes & Realtime Sync
BEGIN;

DROP FUNCTION IF EXISTS public.get_insights_sales_period_summary(uuid, uuid, timestamptz, timestamptz);
DROP FUNCTION IF EXISTS public.get_demand_forecast_velocity(uuid, uuid, timestamptz, integer);
DROP FUNCTION IF EXISTS public.get_stock_ageing_ledger_anchors(uuid, uuid);
DROP FUNCTION IF EXISTS public.get_inventory_product_aggregates(uuid, uuid);
DROP FUNCTION IF EXISTS public.get_location_inventory_totals(uuid);

DROP INDEX IF EXISTS public.idx_product_variants_product_id_id;
DROP INDEX IF EXISTS public.idx_inventory_balances_biz_damaged;
DROP INDEX IF EXISTS public.idx_inventory_balances_biz_loc_avail;
DROP INDEX IF EXISTS public.idx_inventory_ledger_biz_loc_var_occurred;
DROP INDEX IF EXISTS public.idx_inventory_ledger_biz_var_occurred_desc;
DROP INDEX IF EXISTS public.idx_sale_returns_biz_loc_status_created;
DROP INDEX IF EXISTS public.idx_sales_biz_loc_status_created;

DO $$
DECLARE
    tbl text;
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        FOREACH tbl IN ARRAY ARRAY['inventory_balances', 'sales', 'stock_transfers'] LOOP
            IF EXISTS (
                SELECT 1
                FROM pg_publication_tables
                WHERE pubname = 'supabase_realtime'
                  AND schemaname = 'public'
                  AND tablename = tbl
            ) THEN
                EXECUTE format('ALTER PUBLICATION supabase_realtime DROP TABLE public.%I', tbl);
            END IF;
        END LOOP;
    END IF;
END $$;

COMMIT;
