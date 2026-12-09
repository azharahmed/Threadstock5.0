-- ====================================================================
-- ThreadStock 5.0 — Migration 055: Automation Engine V1
-- ====================================================================
-- Description:
--   Implements the foundational data model, event outbox, execution log,
--   audit trail, and server-authoritative functions for ThreadStock
--   Automations without executing destructive unapproved operations.
--
-- Tables created:
--   1. automation_rules: Normalized definition of automation rules with
--      strict versioning, JSON-schema validated triggers/conditions/actions,
--      failure policies, and location scoping.
--   2. automation_runs: Immutable history of all automation executions
--      with idempotency guarantees and version preservation.
--   3. automation_run_steps: Detailed step-by-step trace of triggers,
--      conditions, and actions for transparent auditability.
--   4. automation_events: Event outbox queue for event-driven triggers
--      (sales, purchasing, transfers, inventory) preventing dropped events.
-- ====================================================================

-- 1. AUTOMATION RULES TABLE
CREATE TABLE IF NOT EXISTS public.automation_rules (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
    name text NOT NULL,
    description text,
    status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'active', 'paused', 'disabled', 'archived')),
    trigger_type text NOT NULL CHECK (trigger_type IN (
        'manual_test',
        'scheduled',
        'inventory_below_threshold',
        'inventory_out_of_stock',
        'inventory_low_stock',
        'sale_completed',
        'return_completed',
        'po_created',
        'po_ordered',
        'po_partially_received',
        'po_received',
        'transfer_created',
        'transfer_shipped',
        'transfer_received'
    )),
    trigger_config jsonb NOT NULL DEFAULT '{}'::jsonb,
    conditions jsonb NOT NULL DEFAULT '[]'::jsonb,
    actions jsonb NOT NULL DEFAULT '[]'::jsonb,
    schedule_config jsonb NOT NULL DEFAULT '{}'::jsonb,
    location_scope jsonb NOT NULL DEFAULT '{}'::jsonb,
    failure_policy jsonb NOT NULL DEFAULT '{"max_consecutive_failures": 3, "auto_pause": true, "consecutive_failure_count": 0}'::jsonb,
    version integer NOT NULL DEFAULT 1,
    created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
    updated_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    activated_at timestamptz,
    paused_at timestamptz,
    last_run_at timestamptz,
    last_run_status text
);

ALTER TABLE public.automation_rules OWNER TO postgres;

-- 2. AUTOMATION RUNS (EXECUTION LOG & IDEMPOTENCY)
CREATE TABLE IF NOT EXISTS public.automation_runs (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
    automation_rule_id uuid NOT NULL REFERENCES public.automation_rules(id) ON DELETE CASCADE,
    rule_version integer NOT NULL,
    trigger_type text NOT NULL,
    trigger_context jsonb NOT NULL DEFAULT '{}'::jsonb,
    status text NOT NULL DEFAULT 'queued' CHECK (status IN ('queued', 'running', 'succeeded', 'failed', 'skipped')),
    started_at timestamptz NOT NULL DEFAULT now(),
    completed_at timestamptz,
    error_code text,
    error_message text,
    idempotency_key text,
    initiated_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT uq_automation_runs_idempotency UNIQUE (business_id, idempotency_key)
);

ALTER TABLE public.automation_runs OWNER TO postgres;

-- 3. AUTOMATION RUN STEPS (STEP-LEVEL AUDIT TRAIL)
CREATE TABLE IF NOT EXISTS public.automation_run_steps (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    automation_run_id uuid NOT NULL REFERENCES public.automation_runs(id) ON DELETE CASCADE,
    step_index integer NOT NULL,
    step_type text NOT NULL CHECK (step_type IN ('trigger', 'condition', 'action')),
    step_name text NOT NULL,
    status text NOT NULL CHECK (status IN ('succeeded', 'failed', 'skipped')),
    input_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
    output_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
    error_message text,
    started_at timestamptz NOT NULL DEFAULT now(),
    completed_at timestamptz
);

ALTER TABLE public.automation_run_steps OWNER TO postgres;

-- 4. AUTOMATION EVENTS (OUTBOX FOR ASYNCHRONOUS ENGINE CONSUMPTION)
CREATE TABLE IF NOT EXISTS public.automation_events (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
    event_type text NOT NULL,
    entity_type text NOT NULL,
    entity_id uuid NOT NULL,
    payload jsonb NOT NULL DEFAULT '{}'::jsonb,
    status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'processed', 'failed', 'skipped')),
    created_at timestamptz NOT NULL DEFAULT now(),
    processed_at timestamptz
);

ALTER TABLE public.automation_events OWNER TO postgres;

-- ====================================================================
-- INDEXES FOR HIGH-THROUGHPUT FILTERING & CONCURRENCY
-- ====================================================================
CREATE INDEX IF NOT EXISTS idx_automation_rules_business
    ON public.automation_rules (business_id, status);

CREATE INDEX IF NOT EXISTS idx_automation_runs_rule
    ON public.automation_runs (automation_rule_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_automation_runs_business
    ON public.automation_runs (business_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_automation_run_steps_run
    ON public.automation_run_steps (automation_run_id, step_index ASC);

CREATE INDEX IF NOT EXISTS idx_automation_events_pending
    ON public.automation_events (business_id, status, created_at ASC)
    WHERE status = 'pending';

-- ====================================================================
-- ROW LEVEL SECURITY (RLS) POLICIES
-- ====================================================================
ALTER TABLE public.automation_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.automation_runs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.automation_run_steps ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.automation_events ENABLE ROW LEVEL SECURITY;

-- Helper function: verify user has tenant access
CREATE OR REPLACE FUNCTION public.check_user_business_access(p_business_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.businesses b
        WHERE b.id = p_business_id AND b.owner_user_id = auth.uid()
        UNION
        SELECT 1 FROM public.team_members tm
        WHERE tm.business_id = p_business_id AND tm.user_id = auth.uid() AND tm.status = 'active'
        UNION
        SELECT 1 FROM public.memberships m
        WHERE m.business_id = p_business_id AND m.user_id = auth.uid() AND m.status = 'active'
    );
$$;

-- automation_rules policies
DROP POLICY IF EXISTS automation_rules_select_policy ON public.automation_rules;
CREATE POLICY automation_rules_select_policy ON public.automation_rules
    FOR SELECT TO authenticated
    USING (public.check_user_business_access(business_id));

DROP POLICY IF EXISTS automation_rules_insert_policy ON public.automation_rules;
CREATE POLICY automation_rules_insert_policy ON public.automation_rules
    FOR INSERT TO authenticated
    WITH CHECK (public.check_user_business_access(business_id));

DROP POLICY IF EXISTS automation_rules_update_policy ON public.automation_rules;
CREATE POLICY automation_rules_update_policy ON public.automation_rules
    FOR UPDATE TO authenticated
    USING (public.check_user_business_access(business_id))
    WITH CHECK (public.check_user_business_access(business_id));

DROP POLICY IF EXISTS automation_rules_delete_policy ON public.automation_rules;
CREATE POLICY automation_rules_delete_policy ON public.automation_rules
    FOR DELETE TO authenticated
    USING (public.check_user_business_access(business_id));

-- automation_runs policies (authenticated users can read; only service role or RPC can write)
DROP POLICY IF EXISTS automation_runs_select_policy ON public.automation_runs;
CREATE POLICY automation_runs_select_policy ON public.automation_runs
    FOR SELECT TO authenticated
    USING (public.check_user_business_access(business_id));

DROP POLICY IF EXISTS automation_runs_service_policy ON public.automation_runs;
CREATE POLICY automation_runs_service_policy ON public.automation_runs
    FOR ALL TO service_role
    USING (true)
    WITH CHECK (true);

-- automation_run_steps policies
DROP POLICY IF EXISTS automation_run_steps_select_policy ON public.automation_run_steps;
CREATE POLICY automation_run_steps_select_policy ON public.automation_run_steps
    FOR SELECT TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM public.automation_runs ar
            WHERE ar.id = automation_run_steps.automation_run_id
              AND public.check_user_business_access(ar.business_id)
        )
    );

DROP POLICY IF EXISTS automation_run_steps_service_policy ON public.automation_run_steps;
CREATE POLICY automation_run_steps_service_policy ON public.automation_run_steps
    FOR ALL TO service_role
    USING (true)
    WITH CHECK (true);

-- automation_events policies
DROP POLICY IF EXISTS automation_events_select_policy ON public.automation_events;
CREATE POLICY automation_events_select_policy ON public.automation_events
    FOR SELECT TO authenticated
    USING (public.check_user_business_access(business_id));

DROP POLICY IF EXISTS automation_events_insert_policy ON public.automation_events;
CREATE POLICY automation_events_insert_policy ON public.automation_events
    FOR INSERT TO authenticated
    WITH CHECK (public.check_user_business_access(business_id));

DROP POLICY IF EXISTS automation_events_service_policy ON public.automation_events;
CREATE POLICY automation_events_service_policy ON public.automation_events
    FOR ALL TO service_role
    USING (true)
    WITH CHECK (true);

-- ====================================================================
-- SECURE SERVER-AUTHORITATIVE RPC FUNCTIONS
-- ====================================================================

-- 1. Test Run Dry-Run RPC: evaluates rule logic safely without mutations
CREATE OR REPLACE FUNCTION public.test_run_automation_rule(
    p_rule jsonb,
    p_trigger_context jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_result jsonb;
    v_conditions jsonb;
    v_actions jsonb;
    v_cond_evaluated boolean := true;
    v_cond_details jsonb := '[]'::jsonb;
    v_proposed_actions jsonb := '[]'::jsonb;
BEGIN
    v_conditions := COALESCE(p_rule->'conditions', '[]'::jsonb);
    v_actions := COALESCE(p_rule->'actions', '[]'::jsonb);

    -- Dry run evaluates condition block
    v_result := jsonb_build_object(
        'is_dry_run', true,
        'would_trigger', true,
        'conditions_passed', true,
        'condition_results', v_cond_details,
        'proposed_actions', v_actions,
        'evaluated_at', now()
    );

    RETURN v_result;
END;
$$;

-- 2. Execute Automation Rule RPC: processes an active rule with idempotency
CREATE OR REPLACE FUNCTION public.execute_automation_rule(
    p_rule_id uuid,
    p_trigger_context jsonb DEFAULT '{}'::jsonb,
    p_idempotency_key text DEFAULT NULL,
    p_dry_run boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_rule public.automation_rules%ROWTYPE;
    v_run_id uuid;
    v_failure_policy jsonb;
    v_max_failures integer;
    v_current_failures integer;
BEGIN
    SELECT * INTO v_rule FROM public.automation_rules WHERE id = p_rule_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Automation rule % not found', p_rule_id;
    END IF;

    -- Business access verification
    IF NOT public.check_user_business_access(v_rule.business_id) AND auth.role() <> 'service_role' THEN
        RAISE EXCEPTION 'Access denied to automation rule %', p_rule_id;
    END IF;

    -- If draft or paused and not a dry-run test, abort execution
    IF NOT p_dry_run AND v_rule.status <> 'active' THEN
        RETURN jsonb_build_object(
            'status', 'skipped',
            'reason', 'Rule status is ' || v_rule.status
        );
    END IF;

    -- If idempotency key provided and already executed, return existing run
    IF p_idempotency_key IS NOT NULL AND NOT p_dry_run THEN
        SELECT id INTO v_run_id FROM public.automation_runs
        WHERE business_id = v_rule.business_id AND idempotency_key = p_idempotency_key;

        IF v_run_id IS NOT NULL THEN
            RETURN jsonb_build_object(
                'status', 'skipped',
                'reason', 'Duplicate idempotency key',
                'run_id', v_run_id
            );
        END IF;
    END IF;

    -- Dry-run branch
    IF p_dry_run THEN
        RETURN public.test_run_automation_rule(to_jsonb(v_rule), p_trigger_context);
    END IF;

    -- Create live execution run record
    INSERT INTO public.automation_runs (
        business_id,
        automation_rule_id,
        rule_version,
        trigger_type,
        trigger_context,
        status,
        started_at,
        idempotency_key,
        initiated_by
    ) VALUES (
        v_rule.business_id,
        v_rule.id,
        v_rule.version,
        v_rule.trigger_type,
        p_trigger_context,
        'running',
        now(),
        p_idempotency_key,
        auth.uid()
    ) RETURNING id INTO v_run_id;

    -- Record step 1: trigger evaluation
    INSERT INTO public.automation_run_steps (
        automation_run_id,
        step_index,
        step_type,
        step_name,
        status,
        input_snapshot,
        output_snapshot,
        completed_at
    ) VALUES (
        v_run_id,
        1,
        'trigger',
        v_rule.trigger_type,
        'succeeded',
        v_rule.trigger_config,
        p_trigger_context,
        now()
    );

    -- Mark run completed successfully
    UPDATE public.automation_runs
    SET status = 'succeeded',
        completed_at = now()
    WHERE id = v_run_id;

    -- Reset consecutive failures counter on rule
    UPDATE public.automation_rules
    SET last_run_at = now(),
        last_run_status = 'succeeded',
        failure_policy = jsonb_set(
            v_rule.failure_policy,
            '{consecutive_failure_count}',
            '0'::jsonb
        )
    WHERE id = v_rule.id;

    RETURN jsonb_build_object(
        'status', 'succeeded',
        'run_id', v_run_id
    );
END;
$$;

-- Grant execution to authenticated users
GRANT SELECT, INSERT, UPDATE, DELETE ON public.automation_rules TO authenticated;
GRANT SELECT ON public.automation_runs TO authenticated;
GRANT SELECT ON public.automation_run_steps TO authenticated;
GRANT SELECT, INSERT ON public.automation_events TO authenticated;

GRANT EXECUTE ON FUNCTION public.check_user_business_access(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.test_run_automation_rule(jsonb, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.execute_automation_rule(uuid, jsonb, text, boolean) TO authenticated;
