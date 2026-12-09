BEGIN;
DO $$ BEGIN
    IF md5(pg_get_viewdef('public.sale_reporting_transactions'::regclass,true))
       IS DISTINCT FROM '80eec4cc18913b050a022fa1f042ca72' THEN
        RAISE EXCEPTION 'Reporting definition differs from the reviewed 042 baseline';
    END IF;
    IF to_regnamespace('threadstock_reporting_private') IS NULL THEN
        RAISE EXCEPTION 'Apply the reviewed reporting access migration 081 first';
    END IF;
    IF has_table_privilege('authenticated','public.sale_reporting_transactions','SELECT') THEN
        RAISE EXCEPTION 'Unexpected reporting view grants';
    END IF;
END $$;
CREATE OR REPLACE VIEW public.sale_reporting_transactions
WITH (security_invoker = true, security_barrier = true) AS
WITH item_quantities AS (
    SELECT
        sale_id,
        COALESCE(SUM(quantity), 0)::integer AS purchased_quantity
    FROM public.sale_items
    GROUP BY sale_id
),
return_aggregates AS (
    SELECT
        sr.sale_id, sr.business_id,
        COALESCE(SUM(sr.refund_subtotal_minor), 0)::bigint AS returned_subtotal_minor,
        COALESCE(SUM(sr.refund_tax_minor), 0)::bigint AS returned_tax_minor,
        COALESCE(SUM(sr.refund_total_minor), 0)::bigint AS returned_total_minor,
        COALESCE(SUM(sri.quantity), 0)::integer AS returned_quantity
    FROM public.sale_returns sr
    LEFT JOIN (
        SELECT return_id, business_id, SUM(quantity) AS quantity
        FROM public.sale_return_items
        GROUP BY return_id, business_id
    ) sri ON sri.return_id = sr.id AND sri.business_id = sr.business_id
    WHERE sr.status = 'completed'
    GROUP BY sr.sale_id, sr.business_id
)
SELECT
    s.id AS sale_id,
    s.sale_number,
    s.business_id,
    s.location_id,
    s.customer_id,
    s.created_by,
    s.status AS sale_status,
    s.completed_at,
    s.created_at,
    s.subtotal_minor AS gross_subtotal_minor,
    COALESCE(s.discount_minor, 0) AS discount_minor,
    COALESCE(s.tax_minor, 0) AS sale_tax_minor,
    s.total_minor AS sale_total_minor,
    COALESCE(ra.returned_subtotal_minor, 0) AS returned_subtotal_minor,
    COALESCE(ra.returned_tax_minor, 0) AS returned_tax_minor,
    COALESCE(ra.returned_total_minor, 0) AS returned_total_minor,
    COALESCE(ra.returned_quantity, 0) AS returned_quantity,
    COALESCE(iq.purchased_quantity, 0) AS purchased_quantity,
    GREATEST(0, COALESCE(iq.purchased_quantity, 0) - COALESCE(ra.returned_quantity, 0)) AS remaining_quantity,
    (s.subtotal_minor - COALESCE(ra.returned_subtotal_minor, 0)) AS net_sales_minor,
    (COALESCE(s.tax_minor, 0) - COALESCE(ra.returned_tax_minor, 0)) AS net_tax_minor,
    (s.total_minor - COALESCE(ra.returned_total_minor, 0)) AS net_collected_minor,
    CASE
        WHEN COALESCE(ra.returned_quantity, 0) <= 0 AND COALESCE(ra.returned_total_minor, 0) <= 0 THEN 'none'
        WHEN COALESCE(ra.returned_quantity, 0) >= COALESCE(iq.purchased_quantity, 0) AND COALESCE(iq.purchased_quantity, 0) > 0 THEN 'returned'
        ELSE 'partially_returned'
    END AS return_state
FROM public.sales s
LEFT JOIN item_quantities iq ON iq.sale_id = s.id
LEFT JOIN return_aggregates ra ON ra.sale_id = s.id AND ra.business_id = s.business_id;
-- This restrictive policy composes with existing action checks and any future permissive policies.
CREATE POLICY inventory_balances_assigned_locations ON public.inventory_balances
AS RESTRICTIVE FOR SELECT TO authenticated
USING ((business_id, location_id) IN (
    SELECT business_id, location_id FROM public.get_user_authorized_locations(ARRAY['inventory.view'])
));
CREATE POLICY inventory_ledger_assigned_locations ON public.inventory_ledger
AS RESTRICTIVE FOR SELECT TO authenticated
USING ((business_id, location_id) IN (
    SELECT business_id, location_id FROM public.get_user_authorized_locations(ARRAY['inventory.view'])
));
COMMIT;
