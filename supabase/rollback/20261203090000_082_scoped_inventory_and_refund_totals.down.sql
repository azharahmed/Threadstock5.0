BEGIN;
DO $$ BEGIN
    IF md5(pg_get_viewdef('public.sale_reporting_transactions'::regclass,true))
       IS DISTINCT FROM 'd68f249f9876ca75824f00cc663de7c7' THEN
        RAISE EXCEPTION 'Reporting definition has changed after 082';
    END IF;
END $$;
DROP POLICY inventory_balances_assigned_locations ON public.inventory_balances;
DROP POLICY inventory_ledger_assigned_locations ON public.inventory_ledger;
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
        sr.sale_id,
        COALESCE(SUM(sr.refund_subtotal_minor), 0)::bigint AS returned_subtotal_minor,
        COALESCE(SUM(sr.refund_tax_minor), 0)::bigint AS returned_tax_minor,
        COALESCE(SUM(sr.refund_total_minor), 0)::bigint AS returned_total_minor,
        COALESCE(SUM(sri.quantity), 0)::integer AS returned_quantity
    FROM public.sale_returns sr
    LEFT JOIN public.sale_return_items sri ON sri.return_id = sr.id
    WHERE sr.status = 'completed'
    GROUP BY sr.sale_id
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
LEFT JOIN return_aggregates ra ON ra.sale_id = s.id;
COMMIT;
