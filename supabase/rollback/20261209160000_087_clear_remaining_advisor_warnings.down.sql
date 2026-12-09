-- =============================================================================
-- Rollback 087: Restore dropped service_role & duplicate SELECT policies
-- =============================================================================
BEGIN;

CREATE POLICY automation_events_service_policy
    ON public.automation_events FOR ALL TO service_role USING (true) WITH CHECK (true);

CREATE POLICY automation_run_steps_service_policy
    ON public.automation_run_steps FOR ALL TO service_role USING (true) WITH CHECK (true);

CREATE POLICY automation_runs_service_policy
    ON public.automation_runs FOR ALL TO service_role USING (true) WITH CHECK (true);

CREATE POLICY tax_rules_service_role_all
    ON public.tax_rules FOR ALL TO service_role USING (true) WITH CHECK (true);

CREATE POLICY locations_select_own_business
    ON public.locations FOR SELECT TO public
    USING (
        EXISTS (
            SELECT 1 FROM public.businesses b
            WHERE b.id = locations.business_id
              AND b.owner_user_id = (SELECT auth.uid())
        )
    );

CREATE POLICY stock_transfers_select_scoped
    ON public.stock_transfers FOR SELECT TO authenticated
    USING (
        public.has_business_permission(business_id, 'transfers.view')
        OR public.has_business_permission(business_id, 'transfers.manage')
    );

COMMIT;
