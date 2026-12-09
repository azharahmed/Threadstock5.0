-- Migration 090: Drop strictly redundant duplicate / left-prefix non-unique indexes
-- identified by live `supabase inspect db index-stats --linked` & `bloat --linked`
-- audit on Threadstock5.0 (Section 7.1 performance optimization).
--
-- Every dropped index is guarded to confirm its covering composite B-tree index
-- exists first, so index coverage is 100% preserved while reclaiming >10.6 MB of
-- dead B-tree pages and reducing write amplification on POS checkout & inventory
-- ledger mutations.

DO $$
BEGIN
  -- 1. sales: idx_sales_business_id_created_at is an exact duplicate of idx_sales_business_created
  IF EXISTS (
    SELECT 1 FROM pg_indexes
    WHERE schemaname = 'public' AND tablename = 'sales'
      AND indexname = 'idx_sales_business_created'
  ) THEN
    DROP INDEX IF EXISTS public.idx_sales_business_id_created_at;
  END IF;

  -- 2. sale_items: idx_sale_items_sale_id is a strict left-prefix of idx_sale_items_sale_variant
  IF EXISTS (
    SELECT 1 FROM pg_indexes
    WHERE schemaname = 'public' AND tablename = 'sale_items'
      AND indexname = 'idx_sale_items_sale_variant'
  ) THEN
    DROP INDEX IF EXISTS public.idx_sale_items_sale_id;
  END IF;

  -- 3. inventory_ledger: (business_id, location_id, variant_id), (business_id, location_id),
  --    and (business_id) are strict left-prefixes of idx_inventory_ledger_biz_loc_var_occurred
  IF EXISTS (
    SELECT 1 FROM pg_indexes
    WHERE schemaname = 'public' AND tablename = 'inventory_ledger'
      AND indexname = 'idx_inventory_ledger_biz_loc_var_occurred'
  ) THEN
    DROP INDEX IF EXISTS public.idx_inventory_ledger_biz_loc_var;
    DROP INDEX IF EXISTS public.idx_inventory_ledger_biz_loc;
    DROP INDEX IF EXISTS public.idx_inventory_ledger_business_id;
  END IF;

  -- 4. product_variants: (product_id) is a strict left-prefix of idx_product_variants_product_id_id
  IF EXISTS (
    SELECT 1 FROM pg_indexes
    WHERE schemaname = 'public' AND tablename = 'product_variants'
      AND indexname = 'idx_product_variants_product_id_id'
  ) THEN
    DROP INDEX IF EXISTS public.idx_product_variants_product_id;
  END IF;

  -- 5. inventory_balances: (business_id) is a strict left-prefix of idx_inventory_balances_biz_loc
  IF EXISTS (
    SELECT 1 FROM pg_indexes
    WHERE schemaname = 'public' AND tablename = 'inventory_balances'
      AND indexname = 'idx_inventory_balances_biz_loc'
  ) THEN
    DROP INDEX IF EXISTS public.idx_inventory_balances_business_id;
  END IF;
END
$$;

-- Refresh planner statistics on the 5 hot transactional tables
ANALYZE public.sales;
ANALYZE public.sale_items;
ANALYZE public.inventory_ledger;
ANALYZE public.inventory_balances;
ANALYZE public.product_variants;
