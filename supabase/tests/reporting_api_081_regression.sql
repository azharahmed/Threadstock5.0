-- Catalog and role checks for the public reporting API. Run on the local test database.
\set ON_ERROR_STOP on
BEGIN READ ONLY;

DO $catalog$
DECLARE
    v_rel regclass;
    v_role name;
    v_fn regprocedure := 'public.get_product_sales_30d(uuid,uuid)'::regprocedure;
BEGIN
    FOREACH v_rel IN ARRAY ARRAY['public.sale_reporting_transactions'::regclass,
                                  'public.sale_reporting_events'::regclass] LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_class WHERE oid = v_rel
                        AND reloptions @> ARRAY['security_invoker=true','security_barrier=true']) THEN
            RAISE EXCEPTION 'Reporting view % lost its invoker options', v_rel;
        END IF;
        FOREACH v_role IN ARRAY ARRAY['anon','authenticated'] LOOP
            IF has_any_column_privilege(v_role, v_rel, 'SELECT') THEN
                RAISE EXCEPTION '% can read % directly', v_role, v_rel;
            END IF;
        END LOOP;
    END LOOP;
    IF (SELECT prosecdef FROM pg_proc WHERE oid = v_fn)
       OR has_function_privilege('anon', v_fn, 'EXECUTE')
       OR NOT has_function_privilege('authenticated', v_fn, 'EXECUTE')
       OR NOT has_function_privilege('service_role', v_fn, 'EXECUTE') THEN
        RAISE EXCEPTION 'Unexpected mode or ACL on the public product units RPC';
    END IF;
    FOREACH v_role IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
        IF has_schema_privilege(v_role, 'threadstock_reporting_private', 'USAGE')
           OR has_schema_privilege(v_role, 'threadstock_reporting_private', 'CREATE') THEN
            RAISE EXCEPTION '% can look up or create private reporting objects', v_role;
        END IF;
    END LOOP;
END
$catalog$;

SET LOCAL ROLE authenticated;
DO $client$
BEGIN
    BEGIN
        PERFORM customer_id FROM public.sale_reporting_transactions;
        RAISE EXCEPTION 'Direct transaction read succeeded';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM customer_id FROM public.sale_reporting_events;
        RAISE EXCEPTION 'Direct event read succeeded';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
END
$client$;
RESET ROLE;

SET LOCAL ROLE service_role;
DO $job$
BEGIN
    IF auth.uid() IS NOT NULL THEN RAISE EXCEPTION 'Run this fixture without a JWT'; END IF;
    BEGIN
        PERFORM * FROM public.get_product_sales_30d(gen_random_uuid());
        RAISE EXCEPTION 'Service job without an actor could read units';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
END
$job$;
ROLLBACK;
