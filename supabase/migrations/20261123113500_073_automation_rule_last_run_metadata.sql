-- =============================================================================
-- Module 10 (Automations & Rules) — Forward-Only Candidate Migration 073
-- File: candidate_sql/20261123113500_073_automation_rule_last_run_metadata.sql
-- Purpose:
--   1. Persist authoritative automation_rules.last_run_at and last_run_status
--      on all terminal execution branches (succeeded, failed, skipped), including
--      explicit retries.
--   2. Upgrade Lock 2 in execute_automation_rule from FOR SHARE to
--      FOR NO KEY UPDATE so concurrent executions with distinct idempotency keys
--      targeting the same rule serialize cleanly without FOR SHARE -> UPDATE
--      lock-upgrade deadlocks (40P01).
--   3. Guard rule updates monotonically (last_run_at IS NULL OR last_run_at <=
--      v_completed_at) using clock_timestamp() so older results cannot overwrite
--      newer last-run metadata.
--   4. Leave preview (p_dry_run=true), inactive rejection (rejected_inactive),
--      and duplicate replay (duplicate_delivery=true) non-advancing.
--
-- GOVERNANCE:
--   * CANDIDATE SQL ONLY — KEPT STRICTLY OUTSIDE supabase/migrations/
--   * MIGRATION 072 REMAINS UNTOUCHED AND IMMUTABLE
-- =============================================================================

BEGIN;

-- Fail-closed preflight: require 072 canonical execute_automation_rule + columns
DO $$
BEGIN
    IF pg_catalog.to_regprocedure(
        'public.execute_automation_rule(uuid, uuid, jsonb, text, boolean, text, boolean, uuid)'
    ) IS NULL THEN
        RAISE EXCEPTION 'Fail-closed 073 guard: canonical 072 execute_automation_rule signature missing'
            USING ERRCODE = '42883';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'automation_rules'
          AND column_name = 'last_run_at' AND udt_name = 'timestamptz'
    ) OR NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'automation_rules'
          AND column_name = 'last_run_status' AND udt_name = 'text'
    ) THEN
        RAISE EXCEPTION 'Fail-closed 073 guard: automation_rules.last_run_at / last_run_status missing or wrong type'
            USING ERRCODE = '42P01';
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.execute_automation_rule(
    p_business_id     uuid,
    p_rule_id         uuid,
    p_trigger_context jsonb   DEFAULT '{}'::jsonb,
    p_idempotency_key text    DEFAULT NULL,
    p_dry_run         boolean DEFAULT false,
    p_trigger_type    text    DEFAULT NULL,
    p_is_retry        boolean DEFAULT false,
    p_retry_of_run_id uuid    DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_rule                public.automation_rules%ROWTYPE;
    v_key                 text;
    v_canonical_payload   text;
    v_fingerprint         text;
    v_conflict_exists     boolean;
    v_parent              public.automation_runs%ROWTYPE;
    v_child               public.automation_runs%ROWTYPE;
    v_existing            public.automation_runs%ROWTYPE;
    v_next_attempt        integer;
    v_run_id              uuid;
    v_loc_scope           jsonb;
    v_is_all_locations    boolean;
    v_loc_elem_json       jsonb;
    v_loc_uuid            uuid;
    v_ctx_loc_id          uuid;
    v_loc_allowed         boolean := true;
    v_trigger_config      jsonb;
    v_trigger_matched     boolean := true;
    v_trigger_reason      text := NULL;
    v_threshold           numeric;
    v_available_qty       numeric;
    v_cfg_variant_id      uuid;
    v_cfg_product_id      uuid;
    v_conditions          jsonb;
    v_cond                jsonb;
    v_eval                jsonb;
    v_cond_passed         boolean := true;
    v_actions_arr         jsonb;
    v_action_count        integer := 0;
    v_idx                 integer;
    v_step_idx            integer := 0;
    v_action              jsonb;
    v_action_type         text;
    v_created_by_profile  uuid;
    v_source_loc          uuid;
    v_dest_loc            uuid;
    v_supplier_id         uuid;
    v_variant_id          uuid;
    v_qty                 integer;
    v_var_product_id      uuid;
    v_var_product_name    text;
    v_var_sku             text;
    v_var_cost_cents      bigint;
    v_po_number           text;
    v_po_id               uuid;
    v_transfer_number     text;
    v_transfer_id         uuid;
    v_staged_steps        jsonb := '[]'::jsonb;
    v_failed_idx          integer := NULL;
    v_err_code            text;
    v_err_msg             text;
    v_step_rec            jsonb;
    v_completed_at        timestamptz;
BEGIN
    IF p_business_id IS NULL OR p_rule_id IS NULL THEN
        RAISE EXCEPTION 'p_business_id and p_rule_id are required' USING ERRCODE = '22023';
    END IF;
    IF p_trigger_context IS NULL OR pg_catalog.jsonb_typeof(p_trigger_context) <> 'object' THEN
        RAISE EXCEPTION 'p_trigger_context must be a non-null JSON object' USING ERRCODE = '22023';
    END IF;
    IF NOT COALESCE(p_dry_run, false) THEN
        IF p_idempotency_key IS NULL OR pg_catalog.btrim(p_idempotency_key) = '' THEN
            RAISE EXCEPTION 'p_idempotency_key is required for non-dry-run execution' USING ERRCODE = '22023';
        END IF;
        v_key := pg_catalog.btrim(p_idempotency_key);
    END IF;
    IF COALESCE(p_is_retry, false) AND p_retry_of_run_id IS NULL THEN
        RAISE EXCEPTION 'RETRY_PARENT_REQUIRED: p_retry_of_run_id must be non-null when p_is_retry = true' USING ERRCODE = '22023';
    END IF;
    IF NOT COALESCE(p_is_retry, false) AND p_retry_of_run_id IS NOT NULL THEN
        RAISE EXCEPTION 'p_retry_of_run_id must be NULL when p_is_retry = false' USING ERRCODE = '22023';
    END IF;

    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        IF auth.uid() IS NULL
           OR NOT public.check_user_business_access(p_business_id)
           OR NOT (public.is_business_owner(p_business_id) OR public.has_business_permission(p_business_id, 'settings.manage')) THEN
            RAISE EXCEPTION 'Unauthorized automation execution request' USING ERRCODE = '42501';
        END IF;
    END IF;

    IF COALESCE(p_dry_run, false) THEN
        SELECT * INTO v_rule FROM public.automation_rules WHERE id = p_rule_id AND business_id = p_business_id;
        IF NOT FOUND THEN RAISE EXCEPTION 'Automation rule not found' USING ERRCODE = 'P0002'; END IF;
        IF p_trigger_type IS NOT NULL
           AND pg_catalog.lower(pg_catalog.btrim(p_trigger_type)) <> pg_catalog.lower(pg_catalog.btrim(v_rule.trigger_type)) THEN
            RAISE EXCEPTION 'p_trigger_type does not match rule trigger_type' USING ERRCODE = '22023';
        END IF;
        RETURN public.test_run_automation_rule(p_business_id, pg_catalog.to_jsonb(v_rule), p_trigger_context);
    END IF;

    -- Consistent acyclic lock order:
    --   Lock 1: event advisory lock (business_id + idempotency_key)
    --   Lock 2: rule row lock FOR NO KEY UPDATE (eliminates FOR SHARE -> FOR NO KEY UPDATE
    --           lock-upgrade deadlock when distinct idempotency keys execute the same rule)
    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended(p_business_id::text || ':' || v_key, 0)
    );

    SELECT * INTO v_rule
    FROM public.automation_rules
    WHERE id = p_rule_id AND business_id = p_business_id
    FOR NO KEY UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Automation rule not found' USING ERRCODE = 'P0002';
    END IF;

    -- Post-lock authorization revalidation
    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        IF auth.uid() IS NULL
           OR NOT public.check_user_business_access(p_business_id)
           OR NOT (public.is_business_owner(p_business_id) OR public.has_business_permission(p_business_id, 'settings.manage')) THEN
            RAISE EXCEPTION 'Unauthorized automation execution request' USING ERRCODE = '42501';
        END IF;
    END IF;

    IF p_trigger_type IS NOT NULL
       AND pg_catalog.lower(pg_catalog.btrim(p_trigger_type)) <> pg_catalog.lower(pg_catalog.btrim(v_rule.trigger_type)) THEN
        RAISE EXCEPTION 'p_trigger_type does not match rule trigger_type' USING ERRCODE = '22023';
    END IF;

    v_canonical_payload :=
        p_business_id::text || '|' || p_rule_id::text || '|'
        || pg_catalog.lower(pg_catalog.btrim(v_rule.trigger_type)) || '|' || p_trigger_context::text;
    v_fingerprint := pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(v_canonical_payload, 'UTF8')), 'hex');

    SELECT EXISTS (
        SELECT 1 FROM public.automation_runs r
        WHERE r.business_id = p_business_id AND r.idempotency_key = v_key
          AND (r.automation_rule_id <> p_rule_id OR r.request_fingerprint IS NULL OR r.request_fingerprint <> v_fingerprint)
    ) INTO v_conflict_exists;
    IF v_conflict_exists THEN
        RAISE EXCEPTION 'IDEMPOTENCY_KEY_CONFLICT: idempotency key bound to different request or unverified legacy provenance' USING ERRCODE = '22023';
    END IF;

    IF COALESCE(p_is_retry, false) THEN
        SELECT * INTO v_parent FROM public.automation_runs WHERE id = p_retry_of_run_id AND business_id = p_business_id;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'RETRY_PARENT_NOT_FOUND: retry parent run not found in tenant' USING ERRCODE = '42501';
        END IF;
        IF v_parent.idempotency_key IS DISTINCT FROM v_key
           OR v_parent.automation_rule_id <> p_rule_id
           OR v_parent.request_fingerprint IS DISTINCT FROM v_fingerprint
           OR v_parent.status <> 'failed' THEN
            RAISE EXCEPTION 'RETRY_PARENT_INVALID: parent run does not match key/rule/fingerprint or is not failed' USING ERRCODE = '22023';
        END IF;
        SELECT * INTO v_child FROM public.automation_runs WHERE retry_of_run_id = p_retry_of_run_id AND business_id = p_business_id;
        IF FOUND THEN
            RETURN pg_catalog.jsonb_build_object(
                'run_id', v_child.id, 'status', v_child.status, 'attempt_number', v_child.attempt_number,
                'retry_of_run_id', v_child.retry_of_run_id, 'idempotency_key', v_key,
                'duplicate_delivery', true, 'persisted', true
            );
        END IF;
    END IF;

    SELECT * INTO v_existing FROM public.automation_runs
    WHERE business_id = p_business_id AND idempotency_key = v_key AND status IN ('queued', 'running', 'succeeded', 'skipped')
    ORDER BY attempt_number DESC LIMIT 1;
    IF FOUND THEN
        RETURN pg_catalog.jsonb_build_object(
            'run_id', v_existing.id, 'status', v_existing.status, 'attempt_number', v_existing.attempt_number,
            'retry_of_run_id', v_existing.retry_of_run_id, 'idempotency_key', v_key,
            'duplicate_delivery', true, 'persisted', true
        );
    END IF;

    IF NOT COALESCE(p_is_retry, false) THEN
        SELECT * INTO v_existing FROM public.automation_runs
        WHERE business_id = p_business_id AND idempotency_key = v_key AND status = 'failed'
        ORDER BY attempt_number DESC LIMIT 1;
        IF FOUND THEN
            RETURN pg_catalog.jsonb_build_object(
                'run_id', v_existing.id, 'status', v_existing.status, 'attempt_number', v_existing.attempt_number,
                'retry_of_run_id', v_existing.retry_of_run_id, 'idempotency_key', v_key,
                'duplicate_delivery', true, 'persisted', true, 'reason', 'Prior attempt failed; explicit retry required'
            );
        END IF;
    END IF;

    IF v_rule.status <> 'active' THEN
        RETURN pg_catalog.jsonb_build_object(
            'status', 'rejected_inactive', 'persisted', false,
            'rule_id', v_rule.id, 'rule_status', v_rule.status, 'idempotency_key', v_key
        );
    END IF;

    -- Fail-closed rule structure validation (identical to preview)
    v_loc_scope := v_rule.location_scope;
    IF v_loc_scope IS NULL OR pg_catalog.jsonb_typeof(v_loc_scope) <> 'object' THEN
        RAISE EXCEPTION 'Malformed rule location_scope: must be a non-null JSON object' USING ERRCODE = '22023';
    END IF;
    IF NOT (v_loc_scope ? 'is_all_locations') OR pg_catalog.jsonb_typeof(v_loc_scope->'is_all_locations') <> 'boolean' THEN
        RAISE EXCEPTION 'Malformed rule location_scope: explicit boolean is_all_locations is required' USING ERRCODE = '22023';
    END IF;
    v_is_all_locations := (v_loc_scope->>'is_all_locations')::boolean;

    IF v_loc_scope ? 'location_ids' THEN
        IF pg_catalog.jsonb_typeof(v_loc_scope->'location_ids') <> 'array' THEN
            RAISE EXCEPTION 'Malformed rule location_scope.location_ids: must be a JSON array' USING ERRCODE = '22023';
        END IF;
        FOR v_loc_elem_json IN SELECT * FROM pg_catalog.jsonb_array_elements(v_loc_scope->'location_ids')
        LOOP
            IF pg_catalog.jsonb_typeof(v_loc_elem_json) <> 'string' THEN
                RAISE EXCEPTION 'Malformed rule location_scope.location_ids: null or non-string element' USING ERRCODE = '22023';
            END IF;
            BEGIN v_loc_uuid := (pg_catalog.btrim(v_loc_elem_json::text, '"'))::uuid;
            EXCEPTION WHEN invalid_text_representation THEN
                RAISE EXCEPTION 'Malformed rule location_scope.location_ids: non-UUID element' USING ERRCODE = '22023';
            END;
        END LOOP;
    END IF;

    IF NOT v_is_all_locations AND (
        NOT (v_loc_scope ? 'location_ids') OR pg_catalog.jsonb_array_length(v_loc_scope->'location_ids') = 0
    ) THEN
        RAISE EXCEPTION 'Malformed rule location_scope: is_all_locations=false requires non-empty location_ids' USING ERRCODE = '22023';
    END IF;

    v_trigger_config := COALESCE(v_rule.trigger_config, '{}'::jsonb);
    IF pg_catalog.jsonb_typeof(v_trigger_config) <> 'object' THEN
        RAISE EXCEPTION 'Malformed rule trigger_config: must be a JSON object' USING ERRCODE = '22023';
    END IF;

    IF v_trigger_config ? 'variant_id' THEN
        IF pg_catalog.jsonb_typeof(v_trigger_config->'variant_id') <> 'string' THEN
            RAISE EXCEPTION 'Malformed rule trigger_config.variant_id: must be a non-null UUID string' USING ERRCODE = '22023';
        END IF;
        BEGIN v_cfg_variant_id := (v_trigger_config->>'variant_id')::uuid;
        EXCEPTION WHEN invalid_text_representation THEN
            RAISE EXCEPTION 'Malformed rule trigger_config.variant_id: must be a valid UUID' USING ERRCODE = '22023';
        END;
    END IF;

    IF v_trigger_config ? 'product_id' THEN
        IF pg_catalog.jsonb_typeof(v_trigger_config->'product_id') <> 'string' THEN
            RAISE EXCEPTION 'Malformed rule trigger_config.product_id: must be a non-null UUID string' USING ERRCODE = '22023';
        END IF;
        BEGIN v_cfg_product_id := (v_trigger_config->>'product_id')::uuid;
        EXCEPTION WHEN invalid_text_representation THEN
            RAISE EXCEPTION 'Malformed rule trigger_config.product_id: must be a valid UUID' USING ERRCODE = '22023';
        END;
    END IF;

    IF pg_catalog.lower(v_rule.trigger_type) IN ('inventory_below_threshold', 'inventory_low_stock') THEN
        IF NOT (v_trigger_config ? 'threshold')
           OR pg_catalog.jsonb_typeof(v_trigger_config->'threshold') <> 'number'
           OR (v_trigger_config->>'threshold')::numeric <= 0 THEN
            RAISE EXCEPTION 'Malformed rule trigger_config: numeric threshold > 0 is required for %', v_rule.trigger_type USING ERRCODE = '22023';
        END IF;
        v_threshold := (v_trigger_config->>'threshold')::numeric;
    END IF;

    v_actions_arr := v_rule.actions;
    IF v_actions_arr IS NULL OR pg_catalog.jsonb_typeof(v_actions_arr) <> 'array' OR pg_catalog.jsonb_array_length(v_actions_arr) = 0 THEN
        RAISE EXCEPTION 'Automation rule has empty or malformed actions array' USING ERRCODE = '22023';
    END IF;
    v_action_count := pg_catalog.jsonb_array_length(v_actions_arr);

    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        FOR v_idx IN 0 .. (v_action_count - 1) LOOP
            v_action := v_actions_arr->v_idx;
            IF pg_catalog.jsonb_typeof(v_action) <> 'object' THEN
                RAISE EXCEPTION 'Malformed action element at index %', v_idx USING ERRCODE = '22023';
            END IF;
            v_action_type := pg_catalog.lower(COALESCE(v_action->>'type', ''));
            IF v_action_type IN ('create_draft_purchase_order', 'create_draft_po') THEN
                IF NOT (public.is_business_owner(p_business_id) OR public.has_business_permission(p_business_id, 'purchasing.manage')) THEN
                    RAISE EXCEPTION 'Missing purchasing.manage permission for draft PO action' USING ERRCODE = '42501';
                END IF;
            ELSIF v_action_type = 'create_draft_transfer' THEN
                IF NOT (public.is_business_owner(p_business_id) OR public.has_business_permission(p_business_id, 'transfers.manage')) THEN
                    RAISE EXCEPTION 'Missing transfers.manage permission for draft transfer action' USING ERRCODE = '42501';
                END IF;
            END IF;
        END LOOP;
    END IF;

    SELECT COALESCE(pg_catalog.max(attempt_number), 0) + 1 INTO v_next_attempt
    FROM public.automation_runs WHERE business_id = p_business_id AND idempotency_key = v_key;

    INSERT INTO public.automation_runs (
        business_id, automation_rule_id, rule_version, trigger_type, trigger_context,
        status, started_at, idempotency_key, request_fingerprint, attempt_number,
        retry_of_run_id, initiated_by
    ) VALUES (
        p_business_id, v_rule.id, v_rule.version, v_rule.trigger_type, p_trigger_context,
        'running', pg_catalog.now(), v_key, v_fingerprint, v_next_attempt,
        CASE WHEN COALESCE(p_is_retry, false) THEN p_retry_of_run_id ELSE NULL END, auth.uid()
    )
    ON CONFLICT (business_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL AND status IN ('queued', 'running', 'succeeded', 'skipped')
    DO NOTHING
    RETURNING id INTO v_run_id;

    IF v_run_id IS NULL THEN
        SELECT * INTO v_existing FROM public.automation_runs
        WHERE business_id = p_business_id AND idempotency_key = v_key ORDER BY attempt_number DESC LIMIT 1;
        RETURN pg_catalog.jsonb_build_object(
            'run_id', v_existing.id, 'status', v_existing.status, 'attempt_number', v_existing.attempt_number,
            'retry_of_run_id', v_existing.retry_of_run_id, 'idempotency_key', v_key,
            'duplicate_delivery', true, 'persisted', true
        );
    END IF;

    -- Evaluate scope, trigger_config, conditions
    IF NOT v_is_all_locations THEN
        IF NULLIF(pg_catalog.btrim(p_trigger_context->>'location_id'), '') IS NULL THEN
            v_loc_allowed := false;
        ELSE
            BEGIN v_ctx_loc_id := (p_trigger_context->>'location_id')::uuid;
            EXCEPTION WHEN invalid_text_representation THEN v_loc_allowed := false; END;
            IF v_loc_allowed THEN
                SELECT EXISTS (
                    SELECT 1 FROM pg_catalog.jsonb_array_elements_text(v_loc_scope->'location_ids') AS elem(val)
                    WHERE elem.val::uuid = v_ctx_loc_id
                ) INTO v_loc_allowed;
            END IF;
        END IF;
    END IF;

    IF v_cfg_variant_id IS NOT NULL THEN
        IF NULLIF(pg_catalog.btrim(p_trigger_context->>'variant_id'), '') IS NULL
           OR (p_trigger_context->>'variant_id') <> v_cfg_variant_id::text THEN
            v_trigger_matched := false;
            v_trigger_reason  := 'Trigger context variant_id does not match trigger_config.variant_id';
        END IF;
    END IF;

    IF v_trigger_matched AND v_cfg_product_id IS NOT NULL THEN
        IF NULLIF(pg_catalog.btrim(p_trigger_context->>'product_id'), '') IS NULL
           OR (p_trigger_context->>'product_id') <> v_cfg_product_id::text THEN
            v_trigger_matched := false;
            v_trigger_reason  := 'Trigger context product_id does not match trigger_config.product_id';
        END IF;
    END IF;

    IF v_trigger_matched AND pg_catalog.lower(v_rule.trigger_type) IN ('inventory_below_threshold', 'inventory_low_stock') THEN
        IF NOT (p_trigger_context ? 'available_qty') OR pg_catalog.jsonb_typeof(p_trigger_context->'available_qty') <> 'number' THEN
            v_trigger_matched := false;
            v_trigger_reason  := 'Trigger context missing numeric available_qty';
        ELSE
            v_available_qty := (p_trigger_context->>'available_qty')::numeric;
            IF NOT (v_available_qty < v_threshold) THEN
                v_trigger_matched := false;
                v_trigger_reason  := 'available_qty is not below trigger_config.threshold';
            END IF;
        END IF;
    ELSIF v_trigger_matched AND pg_catalog.lower(v_rule.trigger_type) = 'inventory_out_of_stock' THEN
        IF NOT (p_trigger_context ? 'available_qty') OR pg_catalog.jsonb_typeof(p_trigger_context->'available_qty') <> 'number' THEN
            v_trigger_matched := false;
            v_trigger_reason  := 'Trigger context missing numeric available_qty';
        ELSE
            v_available_qty := (p_trigger_context->>'available_qty')::numeric;
            IF v_available_qty > 0 THEN
                v_trigger_matched := false;
                v_trigger_reason  := 'available_qty > 0; out-of-stock trigger not met';
            END IF;
        END IF;
    END IF;

    v_step_idx := v_step_idx + 1;
    INSERT INTO public.automation_run_steps (
        automation_run_id, step_index, step_type, step_name, status,
        input_snapshot, output_snapshot, started_at, completed_at
    ) VALUES (
        v_run_id, v_step_idx, 'trigger', v_rule.trigger_type,
        CASE WHEN v_loc_allowed AND v_trigger_matched THEN 'succeeded' ELSE 'skipped' END,
        v_trigger_config,
        pg_catalog.jsonb_build_object(
            'location_allowed', v_loc_allowed, 'trigger_matched', v_trigger_matched,
            'reason', COALESCE(v_trigger_reason, CASE WHEN NOT v_loc_allowed THEN 'Trigger location outside location_scope' ELSE NULL END)
        ),
        pg_catalog.now(), pg_catalog.now()
    );

    IF NOT v_loc_allowed OR NOT v_trigger_matched THEN
        v_completed_at := pg_catalog.clock_timestamp();
        UPDATE public.automation_runs
        SET status = 'skipped', error_message = COALESCE(v_trigger_reason, 'Trigger location outside location_scope'), completed_at = v_completed_at
        WHERE id = v_run_id;
        UPDATE public.automation_rules
        SET last_run_at = v_completed_at, last_run_status = 'skipped'
        WHERE id = v_rule.id AND business_id = p_business_id
          AND (last_run_at IS NULL OR last_run_at <= v_completed_at);
        RETURN pg_catalog.jsonb_build_object(
            'run_id', v_run_id, 'status', 'skipped', 'attempt_number', v_next_attempt,
            'retry_of_run_id', CASE WHEN COALESCE(p_is_retry, false) THEN p_retry_of_run_id ELSE NULL END,
            'idempotency_key', v_key, 'duplicate_delivery', false, 'persisted', true,
            'reason', COALESCE(v_trigger_reason, 'Trigger location outside location_scope')
        );
    END IF;

    v_conditions := COALESCE(v_rule.conditions, '[]'::jsonb);
    IF pg_catalog.jsonb_typeof(v_conditions) <> 'array' THEN
        RAISE EXCEPTION 'Malformed rule conditions: must be a JSON array' USING ERRCODE = '22023';
    END IF;

    FOR v_cond IN SELECT * FROM pg_catalog.jsonb_array_elements(v_conditions)
    LOOP
        v_eval := public.evaluate_automation_condition(v_cond, p_trigger_context);
        v_step_idx := v_step_idx + 1;
        INSERT INTO public.automation_run_steps (
            automation_run_id, step_index, step_type, step_name, status,
            input_snapshot, output_snapshot, error_message, started_at, completed_at
        ) VALUES (
            v_run_id, v_step_idx, 'condition', COALESCE(v_cond->>'label', v_cond->>'field', 'condition'),
            CASE WHEN COALESCE((v_eval->>'passed')::boolean, false) AND COALESCE((v_eval->>'is_supported')::boolean, false)
                 THEN 'succeeded' ELSE 'skipped' END,
            v_cond, v_eval, v_eval->>'reason', pg_catalog.now(), pg_catalog.now()
        );
        IF NOT COALESCE((v_eval->>'is_supported')::boolean, false) OR NOT COALESCE((v_eval->>'passed')::boolean, false) THEN
            v_cond_passed := false;
            EXIT;
        END IF;
    END LOOP;

    IF NOT v_cond_passed THEN
        v_completed_at := pg_catalog.clock_timestamp();
        UPDATE public.automation_runs SET status = 'skipped', error_message = 'Conditions not met', completed_at = v_completed_at WHERE id = v_run_id;
        UPDATE public.automation_rules
        SET last_run_at = v_completed_at, last_run_status = 'skipped'
        WHERE id = v_rule.id AND business_id = p_business_id
          AND (last_run_at IS NULL OR last_run_at <= v_completed_at);
        RETURN pg_catalog.jsonb_build_object(
            'run_id', v_run_id, 'status', 'skipped', 'attempt_number', v_next_attempt,
            'retry_of_run_id', CASE WHEN COALESCE(p_is_retry, false) THEN p_retry_of_run_id ELSE NULL END,
            'idempotency_key', v_key, 'duplicate_delivery', false, 'persisted', true, 'reason', 'Conditions not met'
        );
    END IF;

    -- Whole-action subtransaction: profile check is DOCUMENT-SPECIFIC (PO & Transfer only!)
    BEGIN
        FOR v_idx IN 0 .. (v_action_count - 1) LOOP
            v_failed_idx  := v_idx;
            v_action      := v_actions_arr->v_idx;
            v_action_type := pg_catalog.lower(COALESCE(v_action->>'type', ''));

            IF v_action_type IN ('create_draft_purchase_order', 'create_draft_po') THEN
                -- Document-specific created_by profile FK preflight
                IF auth.uid() IS NOT NULL THEN
                    SELECT p.id INTO v_created_by_profile FROM public.profiles p WHERE p.id = auth.uid();
                    IF v_created_by_profile IS NULL THEN
                        RAISE EXCEPTION 'Authenticated user lacks public.profiles row required for purchase_orders.created_by FK' USING ERRCODE = '23503';
                    END IF;
                ELSE
                    v_created_by_profile := NULL;
                END IF;

                v_dest_loc    := NULLIF(pg_catalog.btrim(v_action->>'destination_location_id'), '')::uuid;
                v_supplier_id := NULLIF(pg_catalog.btrim(v_action->>'supplier_id'), '')::uuid;
                v_variant_id  := NULLIF(pg_catalog.btrim(v_action->>'variant_id'), '')::uuid;
                v_qty         := (v_action->>'quantity_units')::integer;

                IF v_dest_loc IS NULL OR v_supplier_id IS NULL OR v_variant_id IS NULL OR v_qty IS NULL OR v_qty <= 0 THEN
                    RAISE EXCEPTION 'Draft PO action requires explicit destination_location_id, supplier_id, variant_id, and quantity_units > 0' USING ERRCODE = '22023';
                END IF;
                IF NOT EXISTS (SELECT 1 FROM public.locations l WHERE l.id = v_dest_loc AND l.business_id = p_business_id AND l.status = 'active') THEN
                    RAISE EXCEPTION 'Destination location is unavailable in tenant' USING ERRCODE = '23503';
                END IF;
                IF auth.role() IS DISTINCT FROM 'service_role' THEN
                    PERFORM public.require_location_access(p_business_id, v_dest_loc);
                END IF;
                IF NOT EXISTS (SELECT 1 FROM public.suppliers s WHERE s.id = v_supplier_id AND s.business_id = p_business_id AND s.status = 'active') THEN
                    RAISE EXCEPTION 'Supplier is unavailable in tenant' USING ERRCODE = '23503';
                END IF;

                SELECT pv.product_id, p.name, pv.sku, COALESCE(pv.cost_price_cents, 0)
                INTO v_var_product_id, v_var_product_name, v_var_sku, v_var_cost_cents
                FROM public.product_variants pv JOIN public.products p ON p.id = pv.product_id
                WHERE pv.id = v_variant_id AND p.business_id = p_business_id AND pv.status = 'active' AND p.status = 'active';
                IF NOT FOUND THEN
                    RAISE EXCEPTION 'Variant is unavailable in tenant' USING ERRCODE = '23503';
                END IF;

                v_po_number := 'PO-AUTO-' || pg_catalog.upper(pg_catalog.substr(
                    pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(v_run_id::text || ':' || v_idx::text || ':' || pg_catalog.clock_timestamp()::text, 'UTF8')), 'hex'),
                    1, 12
                ));

                INSERT INTO public.purchase_orders (
                    business_id, po_number, supplier_id, destination_location_id,
                    status, total_amount_cents, notes, created_by
                ) VALUES (
                    p_business_id, v_po_number, v_supplier_id, v_dest_loc,
                    'draft', (v_qty::bigint * v_var_cost_cents),
                    pg_catalog.format('Draft PO created by automation rule %s (run %s; requires human approval)', v_rule.id, v_run_id),
                    v_created_by_profile
                ) RETURNING id INTO v_po_id;

                INSERT INTO public.purchase_order_lines (
                    purchase_order_id, business_id, product_id, variant_id,
                    product_name, sku, quantity, received_quantity, unit_cost_cents, total_cost_cents
                ) VALUES (
                    v_po_id, p_business_id, v_var_product_id, v_variant_id,
                    v_var_product_name, v_var_sku, v_qty, 0, v_var_cost_cents, (v_qty::bigint * v_var_cost_cents)
                );

                v_staged_steps := v_staged_steps || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
                    'action_index', v_idx, 'step_name', v_action_type, 'input_snapshot', v_action,
                    'output_snapshot', pg_catalog.jsonb_build_object(
                        'purchase_order_id', v_po_id, 'po_number', v_po_number, 'supplier_id', v_supplier_id,
                        'destination_location_id', v_dest_loc, 'variant_id', v_variant_id, 'quantity', v_qty,
                        'total_amount_cents', (v_qty::bigint * v_var_cost_cents), 'status', 'draft', 'requires_approval', true
                    )
                ));

            ELSIF v_action_type = 'create_draft_transfer' THEN
                -- Document-specific created_by profile FK preflight
                IF auth.uid() IS NOT NULL THEN
                    SELECT p.id INTO v_created_by_profile FROM public.profiles p WHERE p.id = auth.uid();
                    IF v_created_by_profile IS NULL THEN
                        RAISE EXCEPTION 'Authenticated user lacks public.profiles row required for stock_transfers.created_by FK' USING ERRCODE = '23503';
                    END IF;
                ELSE
                    v_created_by_profile := NULL;
                END IF;

                v_source_loc := NULLIF(pg_catalog.btrim(v_action->>'source_location_id'), '')::uuid;
                v_dest_loc   := NULLIF(pg_catalog.btrim(v_action->>'destination_location_id'), '')::uuid;
                v_variant_id := NULLIF(pg_catalog.btrim(v_action->>'variant_id'), '')::uuid;
                v_qty        := (v_action->>'quantity_units')::integer;

                IF v_source_loc IS NULL OR v_dest_loc IS NULL OR v_source_loc = v_dest_loc OR v_variant_id IS NULL OR v_qty IS NULL OR v_qty <= 0 THEN
                    RAISE EXCEPTION 'Draft transfer requires distinct source_location_id and destination_location_id, variant_id, and quantity_units > 0' USING ERRCODE = '22023';
                END IF;
                IF (SELECT pg_catalog.count(*) FROM public.locations l
                    WHERE l.business_id = p_business_id AND l.id IN (v_source_loc, v_dest_loc) AND l.status = 'active') <> 2 THEN
                    RAISE EXCEPTION 'Both transfer locations must be active within the authorized tenant' USING ERRCODE = '23503';
                END IF;
                IF auth.role() IS DISTINCT FROM 'service_role' THEN
                    PERFORM public.require_location_access(p_business_id, v_source_loc);
                    PERFORM public.require_location_access(p_business_id, v_dest_loc);
                END IF;

                SELECT pv.product_id, p.name, pv.sku INTO v_var_product_id, v_var_product_name, v_var_sku
                FROM public.product_variants pv JOIN public.products p ON p.id = pv.product_id
                WHERE pv.id = v_variant_id AND p.business_id = p_business_id AND pv.status = 'active' AND p.status = 'active';
                IF NOT FOUND THEN RAISE EXCEPTION 'Variant is unavailable in tenant' USING ERRCODE = '23503'; END IF;

                v_transfer_number := 'TRF-AUTO-' || pg_catalog.upper(pg_catalog.substr(
                    pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(v_run_id::text || ':' || v_idx::text || ':' || pg_catalog.clock_timestamp()::text, 'UTF8')), 'hex'),
                    1, 12
                ));

                INSERT INTO public.stock_transfers (
                    business_id, transfer_number, source_location_id, destination_location_id, status, notes, created_by
                ) VALUES (
                    p_business_id, v_transfer_number, v_source_loc, v_dest_loc, 'draft',
                    pg_catalog.format('Draft transfer created by automation rule %s (run %s; requires human approval)', v_rule.id, v_run_id),
                    v_created_by_profile
                ) RETURNING id INTO v_transfer_id;

                INSERT INTO public.stock_transfer_lines (
                    transfer_id, business_id, variant_id, product_name, sku, quantity, received_quantity
                ) VALUES (
                    v_transfer_id, p_business_id, v_variant_id, v_var_product_name, v_var_sku, v_qty, 0
                );

                v_staged_steps := v_staged_steps || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
                    'action_index', v_idx, 'step_name', v_action_type, 'input_snapshot', v_action,
                    'output_snapshot', pg_catalog.jsonb_build_object(
                        'stock_transfer_id', v_transfer_id, 'transfer_number', v_transfer_number,
                        'source_location_id', v_source_loc, 'destination_location_id', v_dest_loc,
                        'variant_id', v_variant_id, 'quantity', v_qty, 'status', 'draft', 'requires_approval', true
                    )
                ));

            ELSIF v_action_type = 'log_audit_event' THEN
                -- Audit-only action does NOT require a public.profiles row
                v_staged_steps := v_staged_steps || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
                    'action_index', v_idx, 'step_name', v_action_type, 'input_snapshot', v_action,
                    'output_snapshot', pg_catalog.jsonb_build_object(
                        'audit_event', 'automation_executed', 'rule_id', v_rule.id, 'run_id', v_run_id,
                        'message', v_action->>'message', 'logged_at', pg_catalog.now()
                    )
                ));
            ELSE
                RAISE EXCEPTION 'Unsupported automation action type in V1: %', v_action_type USING ERRCODE = '0A000';
            END IF;
        END LOOP;

        FOR v_step_rec IN SELECT * FROM pg_catalog.jsonb_array_elements(v_staged_steps)
        LOOP
            v_step_idx := v_step_idx + 1;
            INSERT INTO public.automation_run_steps (
                automation_run_id, step_index, step_type, step_name, status,
                input_snapshot, output_snapshot, started_at, completed_at
            ) VALUES (
                v_run_id, v_step_idx, 'action', v_step_rec->>'step_name', 'succeeded',
                v_step_rec->'input_snapshot', v_step_rec->'output_snapshot', pg_catalog.now(), pg_catalog.now()
            );
        END LOOP;

        v_completed_at := pg_catalog.clock_timestamp();
        UPDATE public.automation_runs SET status = 'succeeded', completed_at = v_completed_at WHERE id = v_run_id;
        UPDATE public.automation_rules
        SET last_run_at = v_completed_at, last_run_status = 'succeeded'
        WHERE id = v_rule.id AND business_id = p_business_id
          AND (last_run_at IS NULL OR last_run_at <= v_completed_at);

        RETURN pg_catalog.jsonb_build_object(
            'run_id', v_run_id, 'status', 'succeeded', 'attempt_number', v_next_attempt,
            'retry_of_run_id', CASE WHEN COALESCE(p_is_retry, false) THEN p_retry_of_run_id ELSE NULL END,
            'idempotency_key', v_key, 'action_results', v_staged_steps,
            'duplicate_delivery', false, 'persisted', true
        );

    EXCEPTION WHEN OTHERS THEN
        v_err_code := SQLSTATE;
        v_err_msg  := SQLERRM;

        FOR v_idx IN 0 .. (v_action_count - 1) LOOP
            v_step_idx    := v_step_idx + 1;
            v_action      := v_actions_arr->v_idx;
            v_action_type := COALESCE(v_action->>'type', 'unknown_action');

            IF v_failed_idx IS NOT NULL AND v_idx < v_failed_idx THEN
                INSERT INTO public.automation_run_steps (
                    automation_run_id, step_index, step_type, step_name, status,
                    input_snapshot, output_snapshot, error_message, started_at, completed_at
                ) VALUES (
                    v_run_id, v_step_idx, 'action', v_action_type, 'failed', v_action,
                    pg_catalog.jsonb_build_object('rolled_back', true, 'rollback_reason', 'Subsequent action failed; whole-action subtransaction rolled back'),
                    'Rolled back due to failure in subsequent action step', pg_catalog.now(), pg_catalog.now()
                );
            ELSIF v_failed_idx IS NULL OR v_idx = v_failed_idx THEN
                INSERT INTO public.automation_run_steps (
                    automation_run_id, step_index, step_type, step_name, status,
                    input_snapshot, output_snapshot, error_message, started_at, completed_at
                ) VALUES (
                    v_run_id, v_step_idx, 'action', v_action_type, 'failed', v_action,
                    pg_catalog.jsonb_build_object('rolled_back', true, 'error_code', v_err_code),
                    v_err_msg, pg_catalog.now(), pg_catalog.now()
                );
            ELSE
                INSERT INTO public.automation_run_steps (
                    automation_run_id, step_index, step_type, step_name, status,
                    input_snapshot, output_snapshot, started_at, completed_at
                ) VALUES (
                    v_run_id, v_step_idx, 'action', v_action_type, 'skipped', v_action,
                    pg_catalog.jsonb_build_object('rolled_back', true, 'reason', 'Skipped after prior action failure'),
                    pg_catalog.now(), pg_catalog.now()
                );
            END IF;
        END LOOP;

        v_completed_at := pg_catalog.clock_timestamp();
        UPDATE public.automation_runs
        SET status = 'failed', error_code = v_err_code, error_message = v_err_msg, completed_at = v_completed_at
        WHERE id = v_run_id;
        UPDATE public.automation_rules
        SET last_run_at = v_completed_at, last_run_status = 'failed'
        WHERE id = v_rule.id AND business_id = p_business_id
          AND (last_run_at IS NULL OR last_run_at <= v_completed_at);

        RETURN pg_catalog.jsonb_build_object(
            'run_id', v_run_id, 'status', 'failed', 'attempt_number', v_next_attempt,
            'retry_of_run_id', CASE WHEN COALESCE(p_is_retry, false) THEN p_retry_of_run_id ELSE NULL END,
            'idempotency_key', v_key, 'error_code', v_err_code, 'error_message', v_err_msg,
            'rolled_back', true, 'duplicate_delivery', false, 'persisted', true
        );
    END;
END;
$$;

REVOKE ALL ON FUNCTION public.execute_automation_rule(uuid, uuid, jsonb, text, boolean, text, boolean, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.execute_automation_rule(uuid, uuid, jsonb, text, boolean, text, boolean, uuid) TO authenticated, service_role;

COMMIT;
