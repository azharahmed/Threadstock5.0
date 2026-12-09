-- ============================================================================
-- ThreadStock 5.0 — Migration 084: Search Path Pinning & RLS InitPlan Hardening
-- ============================================================================
-- 1. Pins search_path = pg_catalog, public on the last 2 live functions lacking
--    a fixed search_path (trg_inventory_balances_version_increment and
--    check_user_business_access).
-- 2. Optimizes the remaining 6 RLS policies using bare auth.uid() to use
--    (select auth.uid()) so PostgreSQL evaluates the auth context once per
--    statement (auth_rls_initplan Advisor remediation) with identical semantics.
-- ============================================================================

BEGIN;

ALTER FUNCTION public.trg_inventory_balances_version_increment()
  SET search_path = pg_catalog, public;

DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM pg_proc
        WHERE pronamespace = 'public'::regnamespace
          AND proname = 'check_user_business_access'
          AND (proconfig IS NULL OR NOT array_to_string(proconfig, ',') LIKE '%search_path%')
    ) THEN
        EXECUTE 'ALTER FUNCTION public.check_user_business_access(uuid) SET search_path = pg_catalog, public';
    END IF;
END;
$$;

ALTER POLICY automation_rules_update_policy ON public.automation_rules
  USING (((select auth.uid()) IS NOT NULL) AND check_user_business_access(business_id) AND (is_business_owner(business_id) OR has_business_permission(business_id, 'settings.manage'::text)))
  WITH CHECK (((select auth.uid()) IS NOT NULL) AND check_user_business_access(business_id) AND (is_business_owner(business_id) OR has_business_permission(business_id, 'settings.manage'::text)));

ALTER POLICY businesses_update_own ON public.businesses
  USING (owner_user_id = (select auth.uid()))
  WITH CHECK (owner_user_id = (select auth.uid()));

ALTER POLICY integration_connections_update_business_members ON public.integration_connections
  USING (is_business_member(business_id, (select auth.uid())) OR is_business_owner(business_id))
  WITH CHECK (is_business_member(business_id, (select auth.uid())) OR is_business_owner(business_id));

ALTER POLICY integration_sync_checkpoints_modify_business_members ON public.integration_sync_checkpoints
  USING (is_business_member(business_id, (select auth.uid())) OR is_business_owner(business_id))
  WITH CHECK (is_business_member(business_id, (select auth.uid())) OR is_business_owner(business_id));

ALTER POLICY onboarding_sessions_update_business_members ON public.onboarding_sessions
  USING ((user_id = (select auth.uid())) OR is_business_owner(business_id))
  WITH CHECK ((user_id = (select auth.uid())) OR is_business_owner(business_id));

ALTER POLICY profiles_update_own ON public.profiles
  USING (id = (select auth.uid()))
  WITH CHECK (id = (select auth.uid()));

COMMIT;
