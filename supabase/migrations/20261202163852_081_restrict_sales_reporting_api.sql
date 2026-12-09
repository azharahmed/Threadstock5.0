-- 081, after reviewed 078 and 079. Run as one transaction.
-- 078 supplies the location-scoped RLS and the authorization of definer RPC readers.
-- The 039 aggregate and the earlier business-only policies are unsafe prerequisites.
DO $preflight$
DECLARE
    v_view regclass;
BEGIN
    IF NOT EXISTS (
          SELECT 1 FROM pg_proc
           WHERE oid = to_regprocedure('public.resolve_caller_reporting_locations(uuid,text[],uuid)')
             AND prosecdef AND md5(replace(prosrc, chr(13), '')) = '1b0bc2bc4e0d5d384acecf74e4095f22'
       )
       OR NOT EXISTS (
          SELECT 1 FROM pg_proc WHERE oid = 'public.get_product_sales_30d(uuid,uuid)'::regprocedure
            AND prosecdef AND md5(replace(prosrc, chr(13), '')) = 'de70af98e3bb986dd447f0f29dad540d'
       ) THEN
        RAISE EXCEPTION '081 requires the reviewed 078 resolver and 079 product sales definition';
    END IF;
    FOREACH v_view IN ARRAY ARRAY['public.sale_reporting_events'::regclass,
                                  'public.sale_reporting_transactions'::regclass] LOOP
        IF NOT EXISTS (
            SELECT 1 FROM pg_class WHERE oid = v_view AND relkind = 'v'
              AND reloptions @> ARRAY['security_invoker=true', 'security_barrier=true']
        ) OR NOT has_table_privilege('authenticated', v_view, 'SELECT')
          OR has_table_privilege('anon', v_view, 'SELECT')
          OR EXISTS (
              SELECT 1 FROM pg_attribute WHERE attrelid = v_view AND attacl IS NOT NULL
          ) THEN
            RAISE EXCEPTION 'Unexpected 078 view settings or grants on %', v_view;
        END IF;
    END LOOP;
    IF has_function_privilege('anon', 'public.get_product_sales_30d(uuid,uuid)', 'EXECUTE')
       OR NOT has_function_privilege('authenticated', 'public.get_product_sales_30d(uuid,uuid)', 'EXECUTE')
       OR NOT has_function_privilege('service_role', 'public.get_product_sales_30d(uuid,uuid)', 'EXECUTE')
    THEN
        RAISE EXCEPTION 'Unexpected 079 product sales grants';
    END IF;
END
$preflight$;

-- Only the authorized reporting RPCs need these customer-bearing views in Flutter.
REVOKE SELECT ON public.sale_reporting_events, public.sale_reporting_transactions FROM authenticated;

-- A parsed SQL wrapper can call a bound function without exposing its schema for
-- name lookup. Inventory and insights readers need no SELECT on raw sale items.
CREATE SCHEMA threadstock_reporting_private AUTHORIZATION postgres;
REVOKE ALL ON SCHEMA threadstock_reporting_private FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION threadstock_reporting_private.get_product_sales_30d(
    p_business_id uuid, p_location_id uuid
)
RETURNS TABLE(product_id uuid, units_sold bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $units$
DECLARE
    v_locations uuid[];
BEGIN
    v_locations := public.resolve_caller_reporting_locations(
        p_business_id, ARRAY['inventory.view', 'sales.view', 'insights.view'], p_location_id
    );
    RETURN QUERY
    SELECT si.product_id, sum(si.quantity)::bigint
      FROM public.sales s
      JOIN public.sale_items si ON si.sale_id = s.id
      JOIN public.products p ON p.id = si.product_id AND p.business_id = s.business_id
     WHERE s.business_id = p_business_id
       AND s.location_id = ANY(v_locations)
       AND s.status = 'completed'
       AND coalesce(s.completed_at, s.created_at) >= now() - interval '30 days'
     GROUP BY si.product_id;
END
$units$;
ALTER FUNCTION threadstock_reporting_private.get_product_sales_30d(uuid, uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION threadstock_reporting_private.get_product_sales_30d(uuid, uuid)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION threadstock_reporting_private.get_product_sales_30d(uuid, uuid)
    TO authenticated, service_role;

-- Replacing in place keeps the public function OID, result columns, defaults and ACL.
CREATE OR REPLACE FUNCTION public.get_product_sales_30d(p_business_id uuid, p_location_id uuid DEFAULT NULL)
RETURNS TABLE(product_id uuid, units_sold bigint)
LANGUAGE sql STABLE SECURITY INVOKER
SET search_path = pg_catalog, pg_temp
BEGIN ATOMIC
    SELECT r.product_id, r.units_sold
      FROM threadstock_reporting_private.get_product_sales_30d(p_business_id, p_location_id) AS r;
END;

DO $verify$
BEGIN
    IF has_any_column_privilege('authenticated', 'public.sale_reporting_transactions', 'SELECT')
       OR has_any_column_privilege('authenticated', 'public.sale_reporting_events', 'SELECT')
       OR has_schema_privilege('authenticated', 'threadstock_reporting_private', 'USAGE')
       OR has_schema_privilege('anon', 'threadstock_reporting_private', 'USAGE')
       OR has_function_privilege('anon','threadstock_reporting_private.get_product_sales_30d(uuid,uuid)','EXECUTE')
    THEN
        RAISE EXCEPTION 'Unexpected effective client reporting privilege after 081';
    END IF;
END
$verify$;
