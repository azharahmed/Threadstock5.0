-- Manual rollback to the reviewed 078/079 access contract. Run atomically.
-- Stops on a later dependent object or an unexpected private schema occupant.
BEGIN;
SET LOCAL search_path = pg_catalog;
DO $guard$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_proc WHERE oid = 'public.get_product_sales_30d(uuid,uuid)'::regprocedure
          AND NOT prosecdef AND md5(pg_get_function_sqlbody(oid)) = '023e8c481792455c522b8eb238c54aed'
    ) OR NOT EXISTS (
        SELECT 1 FROM pg_proc WHERE oid = to_regprocedure('threadstock_reporting_private.get_product_sales_30d(uuid,uuid)')
          AND md5(replace(prosrc, chr(13), '')) = '7d5e83b216a8a26b09aec33101d710ef'
    ) THEN
        RAISE EXCEPTION 'Unexpected product sales definition. Review drift before rolling back 081';
    END IF;
END
$guard$;
CREATE OR REPLACE FUNCTION public.get_product_sales_30d(
    p_business_id uuid,
    p_location_id uuid DEFAULT NULL::uuid
)
RETURNS TABLE(product_id uuid, units_sold bigint)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_allowed_locations uuid[];
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF p_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    -- Preserves legitimate Inventory UI usage (inventory.view) as well as
    -- sales.view / insights.view and Business Owners, strictly bounded to
    -- authorized locations (explicit unauthorized p_location_id raises 42501).
    v_allowed_locations := public.resolve_caller_reporting_locations(
        p_business_id,
        ARRAY['inventory.view', 'sales.view', 'insights.view'],
        p_location_id
    );

    IF COALESCE(array_length(v_allowed_locations, 1), 0) = 0 THEN
        RETURN;
    END IF;

    RETURN QUERY
    SELECT
        si.product_id,
        COALESCE(SUM(si.quantity), 0)::bigint AS units_sold
    FROM public.sale_items si
    JOIN public.sales s
      ON s.id = si.sale_id
    WHERE s.business_id = p_business_id
      AND s.status = 'completed'
      AND COALESCE(s.completed_at, s.created_at) >= (now() - INTERVAL '30 days')
      AND s.location_id = ANY(v_allowed_locations)
      AND si.product_id IS NOT NULL
    GROUP BY si.product_id;
END;
$$;

DROP FUNCTION threadstock_reporting_private.get_product_sales_30d(uuid, uuid) RESTRICT;
DROP SCHEMA threadstock_reporting_private RESTRICT;
GRANT SELECT ON public.sale_reporting_events, public.sale_reporting_transactions TO authenticated;
COMMIT;
