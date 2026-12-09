-- ====================================================================
-- ThreadStock 5.0 — Migration 060: Automation Engine V1 Contract Correction
-- ====================================================================
-- Description:
--   Authoritative server-side automation execution engine repair addressing
--   all verified contract findings:
--     1. Replaces 4-arg execute_automation_rule from Migration 055 directly,
--        and provides 5-arg delegation wrapper to eliminate any unhandled
--        overload or old stub execution.
--     2. Removes false-success paths and guarantees persistence integrity.
--     3. Honestly marks notify_user and notify_owner as unsupported in V1
--        since no dedicated notification table exists in public schema.
--     4. Enforces real RBAC via public.has_business_permission (purchasing.manage,
--        transfers.manage) and location boundary via public.require_location_access.
--     5. Enforces valid draft business records (headers + line items, valid
--        variants, locations, and suppliers) without stock movement or payouts.
--     6. Atomic subtransaction rollback prevents partial business record leakage
--        on failure while persisting durable failed audit history.
--        True concurrency protection via ON CONFLICT (business_id, idempotency_key).
--     7. Dry-run evaluates authoritative condition semantics without mutation.
-- ====================================================================

-- 1. Helper Function: Evaluate a single automation condition
CREATE OR REPLACE FUNCTION public.evaluate_automation_condition(
    p_condition jsonb,
    p_context jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE
    v_field text;
    v_op text;
    v_expected jsonb;
    v_actual_val jsonb;
    v_passed boolean := false;
    v_is_supported boolean := true;
    v_reason text := NULL;
    v_actual_num numeric;
    v_expected_num numeric;
    v_actual_txt text;
    v_expected_txt text;
    v_reserve_buffer numeric;
    v_source_available numeric;
    v_avg_daily_sales numeric;
    v_available_qty numeric;
    v_coverage_days numeric;
BEGIN
    v_field := p_condition->>'field';
    v_op := LOWER(COALESCE(p_condition->>'operator', '='));
    v_expected := p_condition->'value';

    IF v_field IS NULL OR TRIM(v_field) = '' THEN
        RETURN jsonb_build_object(
            'passed', false,
            'is_supported', false,
            'reason', 'Condition field is missing or empty'
        );
    END IF;

    -- Special Condition: Regional warehouse surplus check
    IF v_field = 'regional_surplus' THEN
        v_source_available := COALESCE((p_context->>'source_available')::numeric, 0);
        v_reserve_buffer := COALESCE((p_condition->>'reserve_buffer')::numeric, 0);
        v_expected_num := COALESCE(v_expected::text::numeric, 0);

        IF v_op IN ('>', 'greater_than') THEN
            v_passed := (v_source_available - v_reserve_buffer) > v_expected_num;
        ELSIF v_op IN ('>=', 'greater_than_or_equal') THEN
            v_passed := (v_source_available - v_reserve_buffer) >= v_expected_num;
        ELSE
            v_is_supported := false;
            v_reason := 'Unsupported operator for regional_surplus: ' || v_op;
        END IF;

        RETURN jsonb_build_object(
            'passed', v_passed,
            'is_supported', v_is_supported,
            'field', v_field,
            'operator', v_op,
            'actual_surplus', (v_source_available - v_reserve_buffer),
            'threshold', v_expected_num,
            'reason', v_reason
        );
    END IF;

    -- Special Condition: Projected stock coverage in days
    IF v_field = 'projected_stock_coverage_days' THEN
        v_available_qty := COALESCE((p_context->>'available_qty')::numeric, 0);
        v_avg_daily_sales := COALESCE((p_context->>'average_daily_sales')::numeric, 0);
        v_expected_num := COALESCE(v_expected::text::numeric, 0);

        IF v_avg_daily_sales <= 0.0001 THEN
            -- No sales velocity; infinite coverage, threshold not breached
            v_passed := false;
            v_coverage_days := 999999;
        ELSE
            v_coverage_days := v_available_qty / v_avg_daily_sales;
            IF v_op IN ('<', 'less_than') THEN
                v_passed := v_coverage_days < v_expected_num;
            ELSIF v_op IN ('<=', 'less_than_or_equal') THEN
                v_passed := v_coverage_days <= v_expected_num;
            ELSE
                v_is_supported := false;
                v_reason := 'Unsupported operator for stock coverage: ' || v_op;
            END IF;
        END IF;

        RETURN jsonb_build_object(
            'passed', v_passed,
            'is_supported', v_is_supported,
            'field', v_field,
            'operator', v_op,
            'coverage_days', v_coverage_days,
            'threshold', v_expected_num,
            'reason', v_reason
        );
    END IF;

    -- General context field evaluation
    v_actual_val := p_context->v_field;
    IF v_actual_val IS NULL THEN
        RETURN jsonb_build_object(
            'passed', false,
            'is_supported', true,
            'field', v_field,
            'operator', v_op,
            'actual_value', null,
            'expected_value', v_expected,
            'reason', 'Field not present in trigger context'
        );
    END IF;

    -- Numeric evaluation if both are numbers
    IF jsonb_typeof(v_actual_val) = 'number' AND jsonb_typeof(v_expected) = 'number' THEN
        v_actual_num := (v_actual_val::text)::numeric;
        v_expected_num := (v_expected::text)::numeric;

        CASE v_op
            WHEN '=', '==', 'equals' THEN v_passed := (v_actual_num = v_expected_num);
            WHEN '!=', '<>', 'not_equals' THEN v_passed := (v_actual_num <> v_expected_num);
            WHEN '>', 'greater_than' THEN v_passed := (v_actual_num > v_expected_num);
            WHEN '<', 'less_than' THEN v_passed := (v_actual_num < v_expected_num);
            WHEN '>=', 'greater_than_or_equal' THEN v_passed := (v_actual_num >= v_expected_num);
            WHEN '<=', 'less_than_or_equal' THEN v_passed := (v_actual_num <= v_expected_num);
            ELSE
                v_is_supported := false;
                v_reason := 'Unsupported numeric operator: ' || v_op;
        END CASE;
    ELSE
        -- String / generic evaluation
        v_actual_txt := TRIM(BOTH '"' FROM v_actual_val::text);
        v_expected_txt := TRIM(BOTH '"' FROM v_expected::text);

        CASE v_op
            WHEN '=', '==', 'equals' THEN v_passed := (v_actual_txt = v_expected_txt);
            WHEN '!=', '<>', 'not_equals' THEN v_passed := (v_actual_txt <> v_expected_txt);
            WHEN 'contains' THEN v_passed := (POSITION(LOWER(v_expected_txt) IN LOWER(v_actual_txt)) > 0);
            WHEN 'in', 'in_list' THEN
                IF jsonb_typeof(v_expected) = 'array' THEN
                    v_passed := v_expected @> to_jsonb(v_actual_txt);
                ELSE
                    v_passed := (v_actual_txt = v_expected_txt);
                END IF;
            ELSE
                v_is_supported := false;
                v_reason := 'Unsupported text operator: ' || v_op;
        END CASE;
    END IF;

    RETURN jsonb_build_object(
        'passed', v_passed,
        'is_supported', v_is_supported,
        'field', v_field,
        'operator', v_op,
        'actual_value', v_actual_val,
        'expected_value', v_expected,
        'reason', v_reason
    );
END;
$$;


-- 2. Truthful Test Run (Dry-Run) RPC
CREATE OR REPLACE FUNCTION public.test_run_automation_rule(
    p_rule jsonb,
    p_trigger_context jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE
    v_conditions jsonb;
    v_actions jsonb;
    v_cond jsonb;
    v_eval jsonb;
    v_cond_details jsonb := '[]'::jsonb;
    v_conditions_passed boolean := true;
    v_has_unsupported boolean := false;
    v_action jsonb;
    v_proposed_actions jsonb := '[]'::jsonb;
    v_action_type text;
    v_is_action_supported boolean;
BEGIN
    v_conditions := COALESCE(p_rule->'conditions', '[]'::jsonb);
    v_actions := COALESCE(p_rule->'actions', '[]'::jsonb);

    -- Genuine condition evaluation
    IF jsonb_array_length(v_conditions) > 0 THEN
        FOR v_cond IN SELECT * FROM jsonb_array_elements(v_conditions)
        LOOP
            v_eval := public.evaluate_automation_condition(v_cond, p_trigger_context);
            v_cond_details := v_cond_details || jsonb_build_array(v_eval);

            IF NOT COALESCE((v_eval->>'is_supported')::boolean, false) THEN
                v_has_unsupported := true;
                v_conditions_passed := false;
            ELSIF NOT COALESCE((v_eval->>'passed')::boolean, false) THEN
                v_conditions_passed := false;
            END IF;
        END LOOP;
    ELSE
        -- No conditions configured -> conditions pass trivially
        v_conditions_passed := true;
    END IF;

    -- Analyze proposed actions without executing any mutations
    -- Supported in V1: create_draft_purchase_order, create_draft_transfer, log_audit_event
    -- Unsupported in V1: notify_user, notify_owner (no table), email_* (no provider)
    FOR v_action IN SELECT * FROM jsonb_array_elements(v_actions)
    LOOP
        v_action_type := LOWER(COALESCE(v_action->>'type', ''));
        v_is_action_supported := v_action_type IN (
            'create_draft_purchase_order',
            'create_draft_po',
            'create_draft_transfer',
            'log_audit_event'
        );

        v_proposed_actions := v_proposed_actions || jsonb_build_array(
            v_action || jsonb_build_object(
                'is_supported', v_is_action_supported,
                'execution_mode', CASE
                    WHEN v_is_action_supported THEN 'draft_or_audit'
                    ELSE 'unsupported_connector'
                END
            )
        );
    END LOOP;

    RETURN jsonb_build_object(
        'is_dry_run', true,
        'would_trigger', v_conditions_passed AND NOT v_has_unsupported,
        'conditions_passed', v_conditions_passed,
        'has_unsupported_conditions', v_has_unsupported,
        'condition_results', v_cond_details,
        'proposed_actions', v_proposed_actions,
        'evaluated_at', now()
    );
END;
$$;


-- 3. Authoritative Server Execution RPC (4-argument Canonical Signature)
-- Directly replaces execute_automation_rule(uuid, jsonb, text, boolean) from Migration 055.
CREATE OR REPLACE FUNCTION public.execute_automation_rule(
    p_rule_id uuid,
    p_trigger_context jsonb DEFAULT '{}'::jsonb,
    p_idempotency_key text DEFAULT NULL,
    p_dry_run boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE
    v_rule public.automation_rules%ROWTYPE;
    v_existing_run public.automation_runs%ROWTYPE;
    v_run_id uuid;
    v_step_id uuid;
    v_step_index integer := 1;
    v_key text;
    v_conditions jsonb;
    v_cond jsonb;
    v_eval jsonb;
    v_cond_passed boolean := true;
    v_actions jsonb;
    v_action jsonb;
    v_action_type text;
    v_step_outputs jsonb := '[]'::jsonb;
    v_actions_failed boolean := false;
    v_action_error text := NULL;
    v_po_id uuid;
    v_po_number text;
    v_transfer_id uuid;
    v_transfer_number text;
    v_source_loc uuid;
    v_dest_loc uuid;
    v_variant_id uuid;
    v_qty integer;
    v_supplier_id uuid;
    v_loc_scope jsonb;
    v_loc_id text;
    v_loc_allowed boolean := true;
    v_variant_rec record;
BEGIN
    -- 1. Fetch Rule
    SELECT * INTO v_rule FROM public.automation_rules WHERE id = p_rule_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Automation rule % not found', p_rule_id USING ERRCODE = 'P0002';
    END IF;

    -- 2. Security Check: Authenticated caller must belong to business
    IF auth.role() <> 'service_role' AND NOT public.check_user_business_access(v_rule.business_id) THEN
        RAISE EXCEPTION 'Access denied to automation rule %', p_rule_id USING ERRCODE = '42501';
    END IF;

    -- 3. Status Guard: Non-active rules do not execute in production
    IF NOT p_dry_run AND v_rule.status <> 'active' THEN
        RETURN jsonb_build_object(
            'status', 'skipped',
            'reason', 'Rule status is ' || v_rule.status,
            'rule_id', v_rule.id
        );
    END IF;

    -- 4. Location Scope Validation
    v_loc_scope := v_rule.location_scope;
    IF v_loc_scope IS NOT NULL AND jsonb_typeof(v_loc_scope) = 'object' AND v_loc_scope ? 'location_id' THEN
        v_loc_id := p_trigger_context->>'location_id';
        IF v_loc_id IS NOT NULL AND v_loc_id <> (v_loc_scope->>'location_id') THEN
            v_loc_allowed := false;
        END IF;
    END IF;

    IF NOT v_loc_allowed THEN
        RETURN jsonb_build_object(
            'status', 'skipped',
            'reason', 'Trigger location outside rule location scope',
            'rule_id', v_rule.id
        );
    END IF;

    -- 5. Dry-Run Routing (Strictly Non-Mutating)
    IF p_dry_run THEN
        RETURN public.test_run_automation_rule(to_jsonb(v_rule), p_trigger_context);
    END IF;

    -- 6. Idempotency Key Guard & Validation (Mandatory for non-dry-run execution)
    IF p_idempotency_key IS NULL OR TRIM(p_idempotency_key) = '' THEN
        RAISE EXCEPTION 'Idempotency key is required for automation execution' USING ERRCODE = '22023';
    END IF;

    v_key := TRIM(p_idempotency_key);

    -- Pre-insert check for existing completed or concurrent runs
    SELECT * INTO v_existing_run FROM public.automation_runs
    WHERE business_id = v_rule.business_id AND idempotency_key = v_key;

    IF v_existing_run.id IS NOT NULL THEN
        IF v_existing_run.status = 'succeeded' THEN
            RETURN jsonb_build_object(
                'status', 'skipped',
                'reason', 'Duplicate idempotency key — run already succeeded',
                'run_id', v_existing_run.id,
                'idempotency_key', v_key
            );
        ELSIF v_existing_run.status = 'running' AND v_existing_run.started_at > now() - interval '60 seconds' THEN
            RETURN jsonb_build_object(
                'status', 'running',
                'reason', 'Concurrent execution in progress',
                'run_id', v_existing_run.id,
                'idempotency_key', v_key
            );
        END IF;
    END IF;

    -- 7. Atomic Insert of Run Record with ON CONFLICT Concurrency Guard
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
        v_key,
        auth.uid()
    )
    ON CONFLICT (business_id, idempotency_key) DO NOTHING
    RETURNING id INTO v_run_id;

    -- If another concurrent transaction beat us to the insert
    IF v_run_id IS NULL THEN
        SELECT * INTO v_existing_run FROM public.automation_runs
        WHERE business_id = v_rule.business_id AND idempotency_key = v_key;

        RETURN jsonb_build_object(
            'status', COALESCE(v_existing_run.status, 'skipped'),
            'reason', 'Duplicate idempotency key — concurrent or prior execution detected',
            'run_id', v_existing_run.id,
            'idempotency_key', v_key
        );
    END IF;

    -- Step 1: Record Trigger Step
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
        v_step_index,
        'trigger',
        v_rule.trigger_type,
        'succeeded',
        v_rule.trigger_config,
        p_trigger_context,
        now()
    );
    v_step_index := v_step_index + 1;

    -- 8. Real Condition Evaluation
    v_conditions := COALESCE(v_rule.conditions, '[]'::jsonb);
    IF jsonb_array_length(v_conditions) > 0 THEN
        FOR v_cond IN SELECT * FROM jsonb_array_elements(v_conditions)
        LOOP
            v_eval := public.evaluate_automation_condition(v_cond, p_trigger_context);
            v_cond_passed := COALESCE((v_eval->>'passed')::boolean, false);

            INSERT INTO public.automation_run_steps (
                automation_run_id,
                step_index,
                step_type,
                step_name,
                status,
                input_snapshot,
                output_snapshot,
                error_message,
                completed_at
            ) VALUES (
                v_run_id,
                v_step_index,
                'condition',
                COALESCE(v_cond->>'label', v_cond->>'field', 'Condition Evaluation'),
                CASE WHEN v_cond_passed THEN 'succeeded' ELSE 'failed' END,
                v_cond,
                v_eval,
                v_eval->>'reason',
                now()
            );
            v_step_index := v_step_index + 1;

            IF NOT v_cond_passed THEN
                EXIT;
            END IF;
        END LOOP;
    END IF;

    -- If conditions failed: update run to skipped and halt safely
    IF NOT v_cond_passed THEN
        UPDATE public.automation_runs
        SET status = 'skipped',
            error_message = 'Conditions not met',
            completed_at = now()
        WHERE id = v_run_id;

        RETURN jsonb_build_object(
            'status', 'skipped',
            'reason', 'Conditions not met',
            'run_id', v_run_id,
            'idempotency_key', v_key
        );
    END IF;

    -- 9. Authoritative Action Execution inside Subtransaction Block
    -- Subtransaction rolls back any created draft POs/transfers on failure
    -- while preserving outer function execution to write durable failure audit trail.
    v_actions := COALESCE(v_rule.actions, '[]'::jsonb);

    BEGIN
        FOR v_action IN SELECT * FROM jsonb_array_elements(v_actions)
        LOOP
            v_action_type := LOWER(COALESCE(v_action->>'type', ''));

            -- --------------------------------------------------------
            -- Action: Create Draft Purchase Order (Requires Human Approval)
            -- --------------------------------------------------------
            IF v_action_type IN ('create_draft_purchase_order', 'create_draft_po') THEN
                -- 1. Enforce RBAC: purchasing.manage required
                IF auth.role() <> 'service_role' AND NOT (
                    public.is_business_owner(v_rule.business_id)
                    OR public.has_business_permission(v_rule.business_id, 'purchasing.manage')
                ) THEN
                    RAISE EXCEPTION 'Permission denied: draft purchase order creation requires purchasing.manage permission'
                        USING ERRCODE = '42501';
                END IF;

                -- 2. Resolve destination location
                IF v_action ? 'destination_location_id' AND v_action->>'destination_location_id' IS NOT NULL AND v_action->>'destination_location_id' <> '' THEN
                    v_dest_loc := (v_action->>'destination_location_id')::uuid;
                ELSIF p_trigger_context ? 'location_id' AND p_trigger_context->>'location_id' IS NOT NULL AND p_trigger_context->>'location_id' <> '' THEN
                    v_dest_loc := (p_trigger_context->>'location_id')::uuid;
                ELSE
                    SELECT id INTO v_dest_loc FROM public.locations
                    WHERE business_id = v_rule.business_id AND status = 'active'
                    ORDER BY created_at ASC LIMIT 1;
                END IF;

                IF v_dest_loc IS NULL THEN
                    RAISE EXCEPTION 'Cannot draft purchase order: business has no active destination location'
                        USING ERRCODE = '22023';
                END IF;

                -- Enforce destination location access
                IF auth.role() <> 'service_role' THEN
                    PERFORM public.require_location_access(v_rule.business_id, v_dest_loc);
                END IF;

                -- 3. Resolve supplier if provided; must belong to tenant business
                v_supplier_id := NULL;
                IF v_action ? 'supplier_id' AND v_action->>'supplier_id' IS NOT NULL AND v_action->>'supplier_id' <> '' THEN
                    v_supplier_id := (v_action->>'supplier_id')::uuid;
                    IF NOT EXISTS (SELECT 1 FROM public.suppliers WHERE id = v_supplier_id AND business_id = v_rule.business_id) THEN
                        RAISE EXCEPTION 'Invalid supplier: supplier % does not belong to business', v_supplier_id
                            USING ERRCODE = '23503';
                    END IF;
                END IF;

                -- 4. Line item validation (Required: draft document must contain valid variant line)
                v_variant_id := NULL;
                IF v_action ? 'variant_id' AND v_action->>'variant_id' IS NOT NULL AND v_action->>'variant_id' <> '' THEN
                    v_variant_id := (v_action->>'variant_id')::uuid;
                ELSIF p_trigger_context ? 'variant_id' AND p_trigger_context->>'variant_id' IS NOT NULL AND p_trigger_context->>'variant_id' <> '' THEN
                    v_variant_id := (p_trigger_context->>'variant_id')::uuid;
                END IF;

                IF v_variant_id IS NULL THEN
                    RAISE EXCEPTION 'Cannot create draft purchase order without valid variant line item'
                        USING ERRCODE = '22023';
                END IF;

                SELECT pv.id, pv.product_id, pv.sku, p.name, COALESCE(pv.cost_price_cents, 0) as cost_price_cents
                INTO v_variant_rec
                FROM public.product_variants pv
                JOIN public.products p ON p.id = pv.product_id
                WHERE pv.id = v_variant_id AND p.business_id = v_rule.business_id;

                IF NOT FOUND THEN
                    RAISE EXCEPTION 'Variant % does not exist or does not belong to business', v_variant_id
                        USING ERRCODE = '23503';
                END IF;

                v_qty := COALESCE((v_action->>'quantity_units')::integer, (p_trigger_context->>'quantity')::integer, 50);
                IF v_qty <= 0 THEN
                    RAISE EXCEPTION 'Purchase order quantity must be greater than zero, got %', v_qty
                        USING ERRCODE = '22023';
                END IF;

                v_po_number := 'PO-AUTO-' || UPPER(SUBSTRING(gen_random_uuid()::text, 1, 8));

                -- Insert PO Header (Strictly draft: no stock decrement, no funds committed)
                INSERT INTO public.purchase_orders (
                    business_id,
                    po_number,
                    supplier_id,
                    destination_location_id,
                    status,
                    total_amount_cents,
                    notes,
                    created_by
                ) VALUES (
                    v_rule.business_id,
                    v_po_number,
                    v_supplier_id,
                    v_dest_loc,
                    'draft',
                    (v_qty * v_variant_rec.cost_price_cents)::bigint,
                    'Draft PO generated automatically by automation rule: ' || v_rule.name,
                    auth.uid()
                ) RETURNING id INTO v_po_id;

                -- Insert PO Line Item
                INSERT INTO public.purchase_order_lines (
                    purchase_order_id,
                    business_id,
                    product_id,
                    variant_id,
                    product_name,
                    sku,
                    quantity,
                    unit_cost_cents,
                    total_cost_cents
                ) VALUES (
                    v_po_id,
                    v_rule.business_id,
                    v_variant_rec.product_id,
                    v_variant_rec.id,
                    v_variant_rec.name,
                    v_variant_rec.sku,
                    v_qty,
                    v_variant_rec.cost_price_cents::bigint,
                    (v_qty * v_variant_rec.cost_price_cents)::bigint
                );

                v_step_outputs := v_step_outputs || jsonb_build_array(jsonb_build_object(
                    'type', v_action_type,
                    'purchase_order_id', v_po_id,
                    'po_number', v_po_number,
                    'status', 'draft',
                    'requires_approval', true
                ));

            -- --------------------------------------------------------
            -- Action: Create Draft Stock Transfer (Requires Human Approval)
            -- --------------------------------------------------------
            ELSIF v_action_type = 'create_draft_transfer' THEN
                -- 1. Enforce RBAC: transfers.manage required
                IF auth.role() <> 'service_role' AND NOT (
                    public.is_business_owner(v_rule.business_id)
                    OR public.has_business_permission(v_rule.business_id, 'transfers.manage')
                ) THEN
                    RAISE EXCEPTION 'Permission denied: draft transfer creation requires transfers.manage permission'
                        USING ERRCODE = '42501';
                END IF;

                -- 2. Resolve source and destination locations
                v_source_loc := (v_action->>'source_location_id')::uuid;
                v_dest_loc := (v_action->>'destination_location_id')::uuid;

                IF v_source_loc IS NULL OR v_dest_loc IS NULL OR v_source_loc = v_dest_loc THEN
                    IF p_trigger_context ? 'source_location_id' AND p_trigger_context ? 'destination_location_id' THEN
                        v_source_loc := (p_trigger_context->>'source_location_id')::uuid;
                        v_dest_loc := (p_trigger_context->>'destination_location_id')::uuid;
                    END IF;
                END IF;

                IF v_source_loc IS NULL OR v_dest_loc IS NULL OR v_source_loc = v_dest_loc THEN
                    RAISE EXCEPTION 'Cannot draft stock transfer: distinct source and destination locations required'
                        USING ERRCODE = '22023';
                END IF;

                -- Verify both locations belong to business and are active
                IF NOT EXISTS (SELECT 1 FROM public.locations WHERE id = v_source_loc AND business_id = v_rule.business_id AND status = 'active') THEN
                    RAISE EXCEPTION 'Source location % is inactive or does not belong to business', v_source_loc
                        USING ERRCODE = '23503';
                END IF;
                IF NOT EXISTS (SELECT 1 FROM public.locations WHERE id = v_dest_loc AND business_id = v_rule.business_id AND status = 'active') THEN
                    RAISE EXCEPTION 'Destination location % is inactive or does not belong to business', v_dest_loc
                        USING ERRCODE = '23503';
                END IF;

                -- Enforce location authorization at source location
                IF auth.role() <> 'service_role' THEN
                    PERFORM public.require_location_access(v_rule.business_id, v_source_loc);
                END IF;

                -- 3. Line item validation (Required: draft document must contain valid variant line)
                v_variant_id := NULL;
                IF v_action ? 'variant_id' AND v_action->>'variant_id' IS NOT NULL AND v_action->>'variant_id' <> '' THEN
                    v_variant_id := (v_action->>'variant_id')::uuid;
                ELSIF p_trigger_context ? 'variant_id' AND p_trigger_context->>'variant_id' IS NOT NULL AND p_trigger_context->>'variant_id' <> '' THEN
                    v_variant_id := (p_trigger_context->>'variant_id')::uuid;
                END IF;

                IF v_variant_id IS NULL THEN
                    RAISE EXCEPTION 'Cannot create draft stock transfer without valid variant line item'
                        USING ERRCODE = '22023';
                END IF;

                SELECT pv.id, pv.product_id, pv.sku, p.name
                INTO v_variant_rec
                FROM public.product_variants pv
                JOIN public.products p ON p.id = pv.product_id
                WHERE pv.id = v_variant_id AND p.business_id = v_rule.business_id;

                IF NOT FOUND THEN
                    RAISE EXCEPTION 'Variant % does not exist or does not belong to business', v_variant_id
                        USING ERRCODE = '23503';
                END IF;

                v_qty := COALESCE((v_action->>'quantity_units')::integer, (p_trigger_context->>'quantity')::integer, 10);
                IF v_qty <= 0 THEN
                    RAISE EXCEPTION 'Transfer quantity must be greater than zero, got %', v_qty
                        USING ERRCODE = '22023';
                END IF;

                v_transfer_number := 'TR-AUTO-' || UPPER(SUBSTRING(gen_random_uuid()::text, 1, 8));

                -- Insert Transfer Header (Strictly draft: no dispatch, zero stock movement)
                INSERT INTO public.stock_transfers (
                    business_id,
                    transfer_number,
                    source_location_id,
                    destination_location_id,
                    status,
                    notes,
                    created_by
                ) VALUES (
                    v_rule.business_id,
                    v_transfer_number,
                    v_source_loc,
                    v_dest_loc,
                    'draft',
                    'Draft Transfer created automatically by automation rule: ' || v_rule.name,
                    auth.uid()
                ) RETURNING id INTO v_transfer_id;

                -- Insert Transfer Line
                INSERT INTO public.stock_transfer_lines (
                    transfer_id,
                    business_id,
                    variant_id,
                    product_name,
                    sku,
                    quantity
                ) VALUES (
                    v_transfer_id,
                    v_rule.business_id,
                    v_variant_rec.id,
                    v_variant_rec.name,
                    v_variant_rec.sku,
                    v_qty
                );

                v_step_outputs := v_step_outputs || jsonb_build_array(jsonb_build_object(
                    'type', v_action_type,
                    'stock_transfer_id', v_transfer_id,
                    'transfer_number', v_transfer_number,
                    'status', 'draft',
                    'requires_approval', true
                ));

            -- --------------------------------------------------------
            -- Action: Log Audit Event
            -- --------------------------------------------------------
            ELSIF v_action_type = 'log_audit_event' THEN
                v_step_outputs := v_step_outputs || jsonb_build_array(jsonb_build_object(
                    'type', v_action_type,
                    'audit_event', 'automation_executed',
                    'rule_id', v_rule.id,
                    'logged_at', now()
                ));

            -- --------------------------------------------------------
            -- Action: Unsupported in V1 (No notification table in public schema)
            -- --------------------------------------------------------
            ELSIF v_action_type IN ('notify_user', 'notify_owner') THEN
                RAISE EXCEPTION 'Action % is unsupported in V1: no notification delivery channel or table exists in public schema', v_action_type
                    USING ERRCODE = '0A000';

            -- --------------------------------------------------------
            -- Action: Other Unsupported Actions
            -- --------------------------------------------------------
            ELSE
                RAISE EXCEPTION 'Unsupported action type: %', v_action_type
                    USING ERRCODE = '0A000';
            END IF;

        END LOOP;
    EXCEPTION WHEN OTHERS THEN
        v_action_error := SQLERRM;
        v_actions_failed := true;
    END;

    -- Record Action Step Trace
    INSERT INTO public.automation_run_steps (
        automation_run_id,
        step_index,
        step_type,
        step_name,
        status,
        input_snapshot,
        output_snapshot,
        error_message,
        completed_at
    ) VALUES (
        v_run_id,
        v_step_index,
        'action',
        'execute_actions',
        CASE WHEN NOT v_actions_failed THEN 'succeeded' ELSE 'failed' END,
        v_actions,
        CASE WHEN NOT v_actions_failed THEN v_step_outputs ELSE '{}'::jsonb END,
        v_action_error,
        now()
    );

    -- 10. Update Final Status on Run and Rule
    IF NOT v_actions_failed THEN
        UPDATE public.automation_runs
        SET status = 'succeeded',
            completed_at = now()
        WHERE id = v_run_id;

        -- Reset consecutive failures counter on rule
        UPDATE public.automation_rules
        SET last_run_at = now(),
            last_run_status = 'succeeded',
            failure_policy = jsonb_set(
                COALESCE(failure_policy, '{}'::jsonb),
                '{consecutive_failure_count}',
                '0'::jsonb
            )
        WHERE id = v_rule.id;

        RETURN jsonb_build_object(
            'status', 'succeeded',
            'run_id', v_run_id,
            'idempotency_key', v_key,
            'action_results', v_step_outputs
        );
    ELSE
        UPDATE public.automation_runs
        SET status = 'failed',
            error_message = v_action_error,
            completed_at = now()
        WHERE id = v_run_id;

        -- Increment failure count and auto-pause if limit reached
        UPDATE public.automation_rules
        SET last_run_at = now(),
            last_run_status = 'failed',
            status = CASE
                WHEN COALESCE((failure_policy->>'auto_pause')::boolean, true)
                 AND (COALESCE((failure_policy->>'consecutive_failure_count')::integer, 0) + 1)
                     >= COALESCE((failure_policy->>'max_consecutive_failures')::integer, 3)
                THEN 'paused'
                ELSE status
            END,
            failure_policy = jsonb_set(
                COALESCE(failure_policy, '{}'::jsonb),
                '{consecutive_failure_count}',
                to_jsonb(COALESCE((failure_policy->>'consecutive_failure_count')::integer, 0) + 1)
            )
        WHERE id = v_rule.id;

        RETURN jsonb_build_object(
            'status', 'failed',
            'run_id', v_run_id,
            'error_message', v_action_error,
            'idempotency_key', v_key
        );
    END IF;
END;
$$;


-- 4. 5-argument Overload Delegation Wrapper
-- Ensures compatibility with callers passing business_id and trigger_type,
-- delegating directly to the canonical 4-argument implementation.
CREATE OR REPLACE FUNCTION public.execute_automation_rule(
    p_business_id uuid,
    p_rule_id uuid,
    p_trigger_type text,
    p_trigger_context jsonb DEFAULT '{}'::jsonb,
    p_idempotency_key text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE
    v_rule public.automation_rules%ROWTYPE;
BEGIN
    -- 1. Parameter nullity & idempotency validation
    IF p_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    IF p_rule_id IS NULL THEN
        RAISE EXCEPTION 'rule_id is required' USING ERRCODE = '22023';
    END IF;

    IF p_idempotency_key IS NULL OR TRIM(p_idempotency_key) = '' THEN
        RAISE EXCEPTION 'Idempotency key is required for automation execution' USING ERRCODE = '22023';
    END IF;

    -- 2. Fetch rule and verify business ownership & caller access
    SELECT * INTO v_rule FROM public.automation_rules WHERE id = p_rule_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Automation rule % not found', p_rule_id USING ERRCODE = 'P0002';
    END IF;

    IF v_rule.business_id <> p_business_id THEN
        RAISE EXCEPTION 'Business ID mismatch: rule % belongs to business %, not %',
            p_rule_id, v_rule.business_id, p_business_id USING ERRCODE = '42501';
    END IF;

    -- 3. Verify trigger type consistency if specified
    IF p_trigger_type IS NOT NULL AND TRIM(p_trigger_type) <> '' THEN
        IF LOWER(TRIM(p_trigger_type)) <> LOWER(TRIM(v_rule.trigger_type)) THEN
            RAISE EXCEPTION 'Trigger type mismatch: rule % expects %, got %',
                p_rule_id, v_rule.trigger_type, p_trigger_type USING ERRCODE = '22023';
        END IF;
    END IF;

    -- 4. Delegate to canonical 4-argument implementation
    RETURN public.execute_automation_rule(
        p_rule_id := p_rule_id,
        p_trigger_context := p_trigger_context,
        p_idempotency_key := TRIM(p_idempotency_key),
        p_dry_run := false
    );
END;
$$;

-- 5. Grant Execution Permissions to Authenticated Role
GRANT EXECUTE ON FUNCTION public.evaluate_automation_condition(jsonb, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.test_run_automation_rule(jsonb, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.execute_automation_rule(uuid, jsonb, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.execute_automation_rule(uuid, uuid, text, jsonb, text) TO authenticated;
