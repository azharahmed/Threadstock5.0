-- =============================================================================
-- Migration 087: Clear Remaining Security & Performance Advisor Warnings
-- =============================================================================
-- 1. Removes 4 redundant `FOR ALL TO service_role USING (true) WITH CHECK (true)`
--    policies (`service_role` natively bypasses RLS via BYPASSRLS; keeping
--    always-true write policies only triggers Supabase Security Advisor
--    `rls_policy_always_true` warnings).
-- 2. Removes 2 duplicate permissive SELECT policies (`locations_select_own_business`
--    subsumed by `locations_select_business_members`, and
--    `stock_transfers_select_scoped` subsumed by `stock_transfers_select`) to
--    clear `multiple_permissive_policies` warnings.
-- 3. Wraps every remaining uncached `auth.uid()`, `auth.role()`, and `auth.jwt()`
--    call in `public.*` RLS policies (SELECT, INSERT, UPDATE, DELETE) with
--    `(SELECT auth.*())` initplans so Postgres evaluates them once per query
--    instead of once per row.
-- =============================================================================

BEGIN;

-- 1. Drop redundant service_role always-true policies (service_role has BYPASSRLS)
DROP POLICY IF EXISTS automation_events_service_policy ON public.automation_events;
DROP POLICY IF EXISTS automation_run_steps_service_policy ON public.automation_run_steps;
DROP POLICY IF EXISTS automation_runs_service_policy ON public.automation_runs;
DROP POLICY IF EXISTS tax_rules_service_role_all ON public.tax_rules;

-- 2. Drop duplicate permissive SELECT policies subsumed by canonical policies
DROP POLICY IF EXISTS locations_select_own_business ON public.locations;
DROP POLICY IF EXISTS stock_transfers_select_scoped ON public.stock_transfers;

-- 3. Wrap all remaining bare auth.uid() / auth.role() / auth.jwt() calls in (SELECT ...)
DO $$
DECLARE
    pol record;
    v_qual text;
    v_check text;
    v_new_qual text;
    v_new_check text;
    v_sql text;
BEGIN
    FOR pol IN
        SELECT schemaname, tablename, policyname, cmd, qual, with_check
        FROM pg_policies
        WHERE schemaname = 'public'
    LOOP
        v_qual := pol.qual;
        v_check := pol.with_check;

        -- Temporarily protect already-wrapped `(SELECT auth.xxx() [AS ...])` patterns,
        -- wrap any bare `auth.uid()` / `auth.role()` / `auth.jwt()`, then restore.
        v_new_qual := v_qual;
        IF v_new_qual IS NOT NULL THEN
            v_new_qual := regexp_replace(v_new_qual, '\(\s*SELECT\s+auth\.uid\(\)(?:\s+AS\s+\w+)?\s*\)', '__CACHED_AUTH_UID__', 'gi');
            v_new_qual := regexp_replace(v_new_qual, '\(\s*SELECT\s+auth\.role\(\)(?:\s+AS\s+\w+)?\s*\)', '__CACHED_AUTH_ROLE__', 'gi');
            v_new_qual := regexp_replace(v_new_qual, '\(\s*SELECT\s+auth\.jwt\(\)(?:\s+AS\s+\w+)?\s*\)', '__CACHED_AUTH_JWT__', 'gi');

            v_new_qual := regexp_replace(v_new_qual, '\mauth\.uid\(\)', '(SELECT auth.uid())', 'gi');
            v_new_qual := regexp_replace(v_new_qual, '\mauth\.role\(\)', '(SELECT auth.role())', 'gi');
            v_new_qual := regexp_replace(v_new_qual, '\mauth\.jwt\(\)', '(SELECT auth.jwt())', 'gi');

            v_new_qual := replace(v_new_qual, '__CACHED_AUTH_UID__', '(SELECT auth.uid())');
            v_new_qual := replace(v_new_qual, '__CACHED_AUTH_ROLE__', '(SELECT auth.role())');
            v_new_qual := replace(v_new_qual, '__CACHED_AUTH_JWT__', '(SELECT auth.jwt())');
        END IF;

        v_new_check := v_check;
        IF v_new_check IS NOT NULL THEN
            v_new_check := regexp_replace(v_new_check, '\(\s*SELECT\s+auth\.uid\(\)(?:\s+AS\s+\w+)?\s*\)', '__CACHED_AUTH_UID__', 'gi');
            v_new_check := regexp_replace(v_new_check, '\(\s*SELECT\s+auth\.role\(\)(?:\s+AS\s+\w+)?\s*\)', '__CACHED_AUTH_ROLE__', 'gi');
            v_new_check := regexp_replace(v_new_check, '\(\s*SELECT\s+auth\.jwt\(\)(?:\s+AS\s+\w+)?\s*\)', '__CACHED_AUTH_JWT__', 'gi');

            v_new_check := regexp_replace(v_new_check, '\mauth\.uid\(\)', '(SELECT auth.uid())', 'gi');
            v_new_check := regexp_replace(v_new_check, '\mauth\.role\(\)', '(SELECT auth.role())', 'gi');
            v_new_check := regexp_replace(v_new_check, '\mauth\.jwt\(\)', '(SELECT auth.jwt())', 'gi');

            v_new_check := replace(v_new_check, '__CACHED_AUTH_UID__', '(SELECT auth.uid())');
            v_new_check := replace(v_new_check, '__CACHED_AUTH_ROLE__', '(SELECT auth.role())');
            v_new_check := replace(v_new_check, '__CACHED_AUTH_JWT__', '(SELECT auth.jwt())');
        END IF;

        IF (v_new_qual IS DISTINCT FROM v_qual) OR (v_new_check IS DISTINCT FROM v_check) THEN
            v_sql := format('ALTER POLICY %I ON %I.%I', pol.policyname, pol.schemaname, pol.tablename);
            IF v_new_qual IS NOT NULL THEN
                v_sql := v_sql || format(' USING (%s)', v_new_qual);
            END IF;
            IF v_new_check IS NOT NULL THEN
                v_sql := v_sql || format(' WITH CHECK (%s)', v_new_check);
            END IF;
            EXECUTE v_sql;
        END IF;
    END LOOP;
END;
$$;

COMMIT;
