BEGIN;
-- All underlying reads run as the API caller. The 078 policies govern sales and their children.
CREATE FUNCTION public.read_sales_history_page(
    p_business_id uuid, p_location_id uuid, p_search text,
    p_returns_only boolean, p_limit integer, p_offset integer
) RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = pg_catalog
AS $$
WITH allowed AS MATERIALIZED (
    SELECT a.location_id FROM public.get_user_authorized_locations(ARRAY['sales.view']) a
    WHERE a.business_id = p_business_id
), customer_locations AS MATERIALIZED (
    SELECT a.location_id FROM public.get_user_authorized_locations(ARRAY['customers.view']) a
    WHERE a.business_id = p_business_id
), events AS (
    SELECT s.id AS event_id, s.id AS sale_id, s.location_id, s.created_at, false AS is_return,
           s.sale_number AS number, NULL::text AS reason, NULL::text AS refund_method
    FROM public.sales s JOIN allowed a ON a.location_id = s.location_id
    WHERE s.business_id = p_business_id AND (p_location_id IS NULL OR s.location_id = p_location_id)
      AND s.status IN ('completed','partially_refunded','refunded')
      AND NOT p_returns_only
    UNION ALL
    SELECT r.id, r.sale_id, r.location_id, r.created_at, true, r.return_number, r.reason, r.refund_method::text
    FROM public.sale_returns r JOIN allowed a ON a.location_id = r.location_id
    WHERE r.business_id = p_business_id AND (p_location_id IS NULL OR r.location_id = p_location_id)
      AND r.status = 'completed'
), matched AS MATERIALIZED (
    SELECT e.*, c.name AS customer_name, l.name AS location_name, s.sale_number, s.currency_code
    FROM events e
    JOIN public.sales s ON s.id = e.sale_id AND s.business_id = p_business_id
    JOIN allowed original ON original.location_id = s.location_id
    LEFT JOIN public.locations l ON l.id = e.location_id AND l.business_id = p_business_id
    LEFT JOIN public.customers c ON c.id = s.customer_id AND c.business_id = p_business_id
      AND e.location_id IN (SELECT location_id FROM customer_locations)
      AND s.location_id IN (SELECT location_id FROM customer_locations)
    WHERE coalesce(trim(p_search),'') = '' OR
      strpos(lower(concat_ws(' ',e.event_id,e.sale_id,e.number,s.sale_number,c.name,l.name,e.reason,e.refund_method)),lower(trim(p_search))) > 0 OR
      EXISTS (SELECT 1 FROM public.sale_items i WHERE i.sale_id=s.id AND (NOT e.is_return OR EXISTS (
          SELECT 1 FROM public.sale_return_items ri WHERE ri.return_id=e.event_id AND ri.sale_item_id=i.id AND ri.business_id=p_business_id))
        AND strpos(lower(concat_ws(' ',i.sku_snapshot,i.product_name_snapshot,i.variant_title_snapshot)),lower(trim(p_search))) > 0) OR
      EXISTS (SELECT 1 FROM public.sale_payments p WHERE NOT e.is_return AND p.sale_id=s.id AND p.business_id=p_business_id
        AND strpos(lower(p.payment_method::text),lower(trim(p_search))) > 0)
), page AS MATERIALIZED (
    SELECT * FROM matched ORDER BY created_at DESC,event_id DESC
    LIMIT least(greatest(coalesce(p_limit,10),1),100)
    OFFSET greatest(coalesce(p_offset,0),0)
), related_returns AS (
    SELECT r.id, r.sale_id, r.location_id, l.name AS location_name, s.sale_number,
           c.name AS customer_name, s.currency_code, r.return_number, r.status, r.reason, r.created_at,
           r.refund_method, r.refund_total_minor, r.refund_subtotal_minor, r.refund_tax_minor,
           (SELECT jsonb_agg(jsonb_build_object(
               'sale_item_id',i.id,'variant_id',i.variant_id,'quantity',ri.quantity,'restock_condition',ri.restock_condition,
               'unit_price_minor',ri.unit_price_minor,'tax_amount_minor',ri.tax_amount_minor,'total_amount_minor',ri.total_amount_minor,
               'sale_items',jsonb_build_object('id',i.id,'sale_id',s.id,'product_id',i.product_id,'variant_id',i.variant_id,
                    'sku_snapshot',i.sku_snapshot,'product_name_snapshot',i.product_name_snapshot,'variant_title_snapshot',i.variant_title_snapshot,
                    'quantity',i.quantity,'unit_price_minor',i.unit_price_minor,'line_total_minor',i.line_total_minor))
               ORDER BY ri.id)
            FROM public.sale_return_items ri JOIN public.sale_items i ON i.id=ri.sale_item_id
              AND i.sale_id=r.sale_id
            WHERE ri.return_id=r.id AND ri.business_id=r.business_id) AS sale_return_items
    FROM public.sale_returns r
    JOIN public.sales s ON s.id=r.sale_id AND s.business_id=p_business_id
    LEFT JOIN public.locations l ON l.id=r.location_id AND l.business_id=p_business_id
    LEFT JOIN public.customers c ON c.id=s.customer_id AND c.business_id=p_business_id
      AND r.location_id IN (SELECT location_id FROM customer_locations)
      AND s.location_id IN (SELECT location_id FROM customer_locations)
    WHERE r.business_id=p_business_id AND (p_location_id IS NULL OR r.location_id=p_location_id)
      AND r.location_id IN (SELECT location_id FROM allowed)
      AND r.status='completed'
      AND (r.id IN (SELECT event_id FROM page WHERE is_return) OR
           r.sale_id IN (SELECT sale_id FROM page WHERE NOT is_return))
)
SELECT jsonb_build_object('total', (SELECT count(*) FROM matched),
    'events',coalesce((SELECT jsonb_agg(jsonb_build_object('id',event_id,'is_return',is_return,'customer',customer_name)
                                      ORDER BY created_at DESC,event_id DESC) FROM page),'[]'),
    'returns',coalesce((SELECT jsonb_agg(to_jsonb(r) ORDER BY r.created_at DESC,r.id DESC) FROM related_returns r),'[]'))
$$;
REVOKE ALL ON FUNCTION public.read_sales_history_page(uuid,uuid,text,boolean,integer,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.read_sales_history_page(uuid,uuid,text,boolean,integer,integer) TO authenticated;
COMMIT;
