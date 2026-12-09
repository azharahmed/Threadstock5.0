-- ===========================================================================
-- THREADSTOCK — MIGRATION 034: PERFORMANCE, RLS INITPLAN OPTIMIZATION & INDEXES
-- ===========================================================================
-- Description:
--   Resolves H-10 database CPU saturation and PGRST002/PGRST003 pool timeouts.
--   1. Introduces InitPlan-friendly helper get_user_business_ids(text).
--   2. Adds high-frequency missing indexes on inventory_balances, inventory_ledger,
--      sales, sale_items, team_members, memberships, and product_variants.
--   3. Replaces per-row evaluation of has_business_permission(...) in RLS policies
--      with InitPlan subqueries using get_user_business_ids(...) and (SELECT auth.uid()).
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 1. INITPLAN-FRIENDLY AUTHORIZATION HELPER
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_user_business_ids(p_permission_code text)
RETURNS SETOF uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    -- 1. Businesses owned by the authenticated user
    SELECT b.id
    FROM public.businesses b
    WHERE b.owner_user_id = (SELECT auth.uid())

    UNION

    -- 2. Businesses where user has an active membership and role with the permission
    SELECT m.business_id
    FROM public.memberships m
    JOIN public.team_members tm
      ON tm.business_id = m.business_id
     AND tm.user_id = m.user_id
    JOIN public.role_permissions rp
      ON rp.role_id = tm.role_id
    JOIN public.permissions p
      ON p.id = rp.permission_id
    WHERE m.user_id = (SELECT auth.uid())
      AND m.status = 'active'
      AND tm.status = 'active'
      AND p.code = trim(p_permission_code);
$$;

-- Grant execution to authenticated role
GRANT EXECUTE ON FUNCTION public.get_user_business_ids(text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. HIGH-FREQUENCY PERFORMANCE INDEXES
-- ---------------------------------------------------------------------------

-- Inventory balances
CREATE INDEX IF NOT EXISTS idx_inventory_balances_business_id
    ON public.inventory_balances (business_id);
CREATE INDEX IF NOT EXISTS idx_inventory_balances_biz_loc
    ON public.inventory_balances (business_id, location_id);
CREATE INDEX IF NOT EXISTS idx_inventory_balances_biz_var
    ON public.inventory_balances (business_id, variant_id);

-- Inventory ledger
CREATE INDEX IF NOT EXISTS idx_inventory_ledger_business_id
    ON public.inventory_ledger (business_id);
CREATE INDEX IF NOT EXISTS idx_inventory_ledger_biz_created
    ON public.inventory_ledger (business_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_inventory_ledger_biz_occurred
    ON public.inventory_ledger (business_id, occurred_at DESC);
CREATE INDEX IF NOT EXISTS idx_inventory_ledger_biz_loc
    ON public.inventory_ledger (business_id, location_id);

-- Sales & Sale items
CREATE INDEX IF NOT EXISTS idx_sales_business_created
    ON public.sales (business_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_sale_items_sale_variant
    ON public.sale_items (sale_id, variant_id);

-- Customers
CREATE INDEX IF NOT EXISTS idx_customers_biz_created
    ON public.customers (business_id, created_at DESC);

-- Team members & memberships
CREATE INDEX IF NOT EXISTS idx_team_members_biz_user
    ON public.team_members (business_id, user_id);
CREATE INDEX IF NOT EXISTS idx_team_members_user_biz
    ON public.team_members (user_id, business_id);
CREATE INDEX IF NOT EXISTS idx_memberships_user_biz_status
    ON public.memberships (user_id, business_id, status);

-- Products & variants
CREATE INDEX IF NOT EXISTS idx_products_biz_status
    ON public.products (business_id, status);
CREATE INDEX IF NOT EXISTS idx_products_biz_created
    ON public.products (business_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_product_variants_prod_status
    ON public.product_variants (product_id, status);

-- ---------------------------------------------------------------------------
-- 3. REWRITE RLS POLICIES TO USE INITPLAN
-- ---------------------------------------------------------------------------

-- 3A. Products
DROP POLICY IF EXISTS "products_select_inventory_view" ON public.products;
CREATE POLICY "products_select_inventory_view" ON public.products
FOR SELECT TO authenticated
USING (business_id IN (SELECT public.get_user_business_ids('inventory.view')));

DROP POLICY IF EXISTS "products_modify_inventory_manage" ON public.products;
CREATE POLICY "products_modify_inventory_manage" ON public.products
FOR ALL TO authenticated
USING (business_id IN (SELECT public.get_user_business_ids('inventory.manage')))
WITH CHECK (business_id IN (SELECT public.get_user_business_ids('inventory.manage')));

-- 3B. Product Variants
DROP POLICY IF EXISTS "product_variants_select_inventory_view" ON public.product_variants;
CREATE POLICY "product_variants_select_inventory_view" ON public.product_variants
FOR SELECT TO authenticated
USING (EXISTS (
    SELECT 1 FROM public.products p
    WHERE p.id = product_variants.product_id
      AND p.business_id IN (SELECT public.get_user_business_ids('inventory.view'))
));

DROP POLICY IF EXISTS "product_variants_modify_inventory_manage" ON public.product_variants;
CREATE POLICY "product_variants_modify_inventory_manage" ON public.product_variants
FOR ALL TO authenticated
USING (EXISTS (
    SELECT 1 FROM public.products p
    WHERE p.id = product_variants.product_id
      AND p.business_id IN (SELECT public.get_user_business_ids('inventory.manage'))
))
WITH CHECK (EXISTS (
    SELECT 1 FROM public.products p
    WHERE p.id = product_variants.product_id
      AND p.business_id IN (SELECT public.get_user_business_ids('inventory.manage'))
));

-- 3C. Brands, Categories, Collections
DROP POLICY IF EXISTS "brands_select_inventory_view" ON public.brands;
CREATE POLICY "brands_select_inventory_view" ON public.brands
FOR SELECT TO authenticated
USING (business_id IN (SELECT public.get_user_business_ids('inventory.view')));

DROP POLICY IF EXISTS "categories_select_inventory_view" ON public.categories;
CREATE POLICY "categories_select_inventory_view" ON public.categories
FOR SELECT TO authenticated
USING (business_id IN (SELECT public.get_user_business_ids('inventory.view')));

DROP POLICY IF EXISTS "collections_select_inventory_view" ON public.collections;
CREATE POLICY "collections_select_inventory_view" ON public.collections
FOR SELECT TO authenticated
USING (business_id IN (SELECT public.get_user_business_ids('inventory.view')));

-- 3D. Inventory Balances & Ledger
DROP POLICY IF EXISTS "inventory_balances_select_inventory_view" ON public.inventory_balances;
CREATE POLICY "inventory_balances_select_inventory_view" ON public.inventory_balances
FOR SELECT TO authenticated
USING (business_id IN (SELECT public.get_user_business_ids('inventory.view')));

DROP POLICY IF EXISTS "inventory_ledger_select_inventory_view" ON public.inventory_ledger;
CREATE POLICY "inventory_ledger_select_inventory_view" ON public.inventory_ledger
FOR SELECT TO authenticated
USING (business_id IN (SELECT public.get_user_business_ids('inventory.view')));

-- 3E. Sales & Sale Items
DROP POLICY IF EXISTS "sales_select_sales_view" ON public.sales;
CREATE POLICY "sales_select_sales_view" ON public.sales
FOR SELECT TO authenticated
USING (business_id IN (SELECT public.get_user_business_ids('sales.view')));

DROP POLICY IF EXISTS "sale_items_select_sales_view" ON public.sale_items;
CREATE POLICY "sale_items_select_sales_view" ON public.sale_items
FOR SELECT TO authenticated
USING (EXISTS (
    SELECT 1 FROM public.sales s
    WHERE s.id = sale_items.sale_id
      AND s.business_id IN (SELECT public.get_user_business_ids('sales.view'))
));

DROP POLICY IF EXISTS "sale_payments_select_sales_view" ON public.sale_payments;
CREATE POLICY "sale_payments_select_sales_view" ON public.sale_payments
FOR SELECT TO authenticated
USING (business_id IN (SELECT public.get_user_business_ids('sales.view')));

-- 3F. Customers
DROP POLICY IF EXISTS "customers_select_customers_view" ON public.customers;
CREATE POLICY "customers_select_customers_view" ON public.customers
FOR SELECT TO authenticated
USING (business_id IN (SELECT public.get_user_business_ids('customers.view')));

DROP POLICY IF EXISTS "customers_modify_customers_manage" ON public.customers;
CREATE POLICY "customers_modify_customers_manage" ON public.customers
FOR ALL TO authenticated
USING (business_id IN (SELECT public.get_user_business_ids('customers.manage')))
WITH CHECK (business_id IN (SELECT public.get_user_business_ids('customers.manage')));

-- 3G. Suppliers
DROP POLICY IF EXISTS "suppliers_select_purchasing_view" ON public.suppliers;
CREATE POLICY "suppliers_select_purchasing_view" ON public.suppliers
FOR SELECT TO authenticated
USING (business_id IN (SELECT public.get_user_business_ids('purchasing.view')));

DROP POLICY IF EXISTS "suppliers_modify_purchasing_manage" ON public.suppliers;
CREATE POLICY "suppliers_modify_purchasing_manage" ON public.suppliers
FOR ALL TO authenticated
USING (business_id IN (SELECT public.get_user_business_ids('purchasing.manage')))
WITH CHECK (business_id IN (SELECT public.get_user_business_ids('purchasing.manage')));

-- 3H. Stock Transfers & Lines
DROP POLICY IF EXISTS "stock_transfers_select" ON public.stock_transfers;
CREATE POLICY "stock_transfers_select" ON public.stock_transfers
FOR SELECT TO authenticated
USING (
    business_id IN (SELECT public.get_user_business_ids('transfers.view'))
    OR business_id IN (SELECT public.get_user_business_ids('transfers.manage'))
);

DROP POLICY IF EXISTS "stock_transfer_lines_select" ON public.stock_transfer_lines;
CREATE POLICY "stock_transfer_lines_select" ON public.stock_transfer_lines
FOR SELECT TO authenticated
USING (EXISTS (
    SELECT 1 FROM public.stock_transfers st
    WHERE st.id = stock_transfer_lines.transfer_id
      AND (
          st.business_id IN (SELECT public.get_user_business_ids('transfers.view'))
          OR st.business_id IN (SELECT public.get_user_business_ids('transfers.manage'))
      )
));

-- 3I. Purchase Orders & Lines
DROP POLICY IF EXISTS "purchase_orders_select" ON public.purchase_orders;
CREATE POLICY "purchase_orders_select" ON public.purchase_orders
FOR SELECT TO authenticated
USING (
    business_id IN (SELECT public.get_user_business_ids('purchasing.view'))
    OR business_id IN (SELECT public.get_user_business_ids('purchasing.manage'))
);

DROP POLICY IF EXISTS "purchase_order_lines_select" ON public.purchase_order_lines;
CREATE POLICY "purchase_order_lines_select" ON public.purchase_order_lines
FOR SELECT TO authenticated
USING (EXISTS (
    SELECT 1 FROM public.purchase_orders po
    WHERE po.id = purchase_order_lines.purchase_order_id
      AND (
          po.business_id IN (SELECT public.get_user_business_ids('purchasing.view'))
          OR po.business_id IN (SELECT public.get_user_business_ids('purchasing.manage'))
      )
));

-- 3J. Team Members & Memberships
DROP POLICY IF EXISTS "team_members_select_team_view" ON public.team_members;
CREATE POLICY "team_members_select_team_view" ON public.team_members
FOR SELECT TO authenticated
USING (
    user_id = (SELECT auth.uid())
    OR business_id IN (SELECT public.get_user_business_ids('team.view'))
    OR business_id IN (SELECT public.get_user_business_ids('team.manage'))
);

DROP POLICY IF EXISTS "memberships_select_own_or_team_view" ON public.memberships;
CREATE POLICY "memberships_select_own_or_team_view" ON public.memberships
FOR SELECT TO authenticated
USING (
    user_id = (SELECT auth.uid())
    OR business_id IN (SELECT public.get_user_business_ids('team.view'))
    OR business_id IN (SELECT public.get_user_business_ids('team.manage'))
);

-- ---------------------------------------------------------------------------
-- 4. INVARIANT VERIFICATION BLOCK
-- ---------------------------------------------------------------------------
DO $$
BEGIN
    -- Verify helper function exists
    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p
        JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'get_user_business_ids'
    ) THEN
        RAISE EXCEPTION 'Invariant failure: public.get_user_business_ids(text) does not exist.';
    END IF;

    -- Verify indexes exist
    IF NOT EXISTS (
        SELECT 1 FROM pg_indexes
        WHERE schemaname = 'public' AND tablename = 'inventory_balances' AND indexname = 'idx_inventory_balances_business_id'
    ) THEN
        RAISE EXCEPTION 'Invariant failure: idx_inventory_balances_business_id does not exist.';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_indexes
        WHERE schemaname = 'public' AND tablename = 'inventory_ledger' AND indexname = 'idx_inventory_ledger_biz_created'
    ) THEN
        RAISE EXCEPTION 'Invariant failure: idx_inventory_ledger_biz_created does not exist.';
    END IF;

    RAISE NOTICE 'Migration 034 invariant check passed successfully.';
END;
$$;
