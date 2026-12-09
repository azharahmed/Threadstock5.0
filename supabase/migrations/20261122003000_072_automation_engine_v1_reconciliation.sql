-- =============================================================================
-- Module 10 (Automations & Rules) — Stage 1, Slice 4 (Repaired Candidate v4)
-- File: candidate_sql/02_candidate_automation_reconciliation.sql
-- Purpose: Reviewable, fail-closed, data-preserving backend security and
--          contract reconciliation candidate aligned with:
--            docs/SLICE4_SOURCE_BACKED_CONTRACT_MATRIX.md
--            docs/SLICE4_BACKEND_SECURITY_RECONCILIATION_SPEC.md
--
-- GOVERNANCE & EXECUTION STATUS:
--   * CANDIDATE SQL ONLY — KEPT STRICTLY OUTSIDE supabase/migrations/
--   * STATUS: NOT RUN — DO NOT APPLY WITHOUT PREFLIGHT & SIGN-OFF
--   * MIGRATION 060 REMAINS UNTOUCHED AND DO NOT MERGE
--   * PRESERVES EXISTING DATA: legacy automation_runs rows keep
--     request_fingerprint = NULL, attempt_number = 1, retry_of_run_id = NULL
--     without fabricating provenance.
-- =============================================================================

BEGIN;

-- =============================================================================
-- 1. STRUCTURAL FAIL-CLOSED BASELINE GUARD IMPLEMENTATION
--    Defined as an internal SECURITY DEFINER verifier (revoked from PUBLIC/anon/
--    authenticated) and executed immediately BEFORE any schema modification.
--    Because 05_negative_baseline_guard_tests.sql invokes this EXACT function,
--    removing any guard check causes the corresponding negative test to fail.
-- =============================================================================
CREATE OR REPLACE FUNCTION public._assert_automation_reconciliation_baseline()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_ver                integer;
    v_bad_col            text;
    v_bad_fn             text;
    v_eval_oid           regprocedure;
    v_eval_ret           text;
    v_unexpected_ovl     text;
    v_unexpected_pol     text;
    v_dup_count          bigint;
    v_rule_fk_count      integer;
    v_idx_rec            record;
    v_idx_cols           text[];
    v_idx_pred           text;
    v_con_def            text;
    v_col_nullable       text;
    v_col_default        text;
BEGIN
    -- 1a. PostgreSQL >= 11 required for core pg_catalog.sha256(bytea) & pg_index.indnkeyatts
    v_ver := pg_catalog.current_setting('server_version_num')::integer;
    IF v_ver < 110000 THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: PostgreSQL >= 11 (110000) required; found %', v_ver
            USING ERRCODE = '0A000';
    END IF;

    -- 1b. Untrusted roles MUST NOT hold CREATE privilege on schema public
    IF pg_catalog.has_schema_privilege('public', 'public', 'CREATE')
       OR (EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'anon')
           AND pg_catalog.has_schema_privilege('anon', 'public', 'CREATE'))
       OR (EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'authenticated')
           AND pg_catalog.has_schema_privilege('authenticated', 'public', 'CREATE')) THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: untrusted role holds CREATE privilege on schema public'
            USING ERRCODE = '42501';
    END IF;

    -- 1c. Exact required columns AND udt_name types across all contract tables
    SELECT expected.tbl || '.' || expected.col || ' (expected ' || expected.udt || ', found ' || COALESCE(actual.udt_name, 'MISSING') || ')'
    INTO v_bad_col
    FROM (VALUES
        ('automation_rules', 'id', 'uuid'),
        ('automation_rules', 'business_id', 'uuid'),
        ('automation_rules', 'name', 'text'),
        ('automation_rules', 'status', 'text'),
        ('automation_rules', 'trigger_type', 'text'),
        ('automation_rules', 'trigger_config', 'jsonb'),
        ('automation_rules', 'conditions', 'jsonb'),
        ('automation_rules', 'actions', 'jsonb'),
        ('automation_rules', 'location_scope', 'jsonb'),
        ('automation_rules', 'failure_policy', 'jsonb'),
        ('automation_rules', 'version', 'int4'),
        ('automation_runs', 'id', 'uuid'),
        ('automation_runs', 'business_id', 'uuid'),
        ('automation_runs', 'automation_rule_id', 'uuid'),
        ('automation_runs', 'rule_version', 'int4'),
        ('automation_runs', 'trigger_type', 'text'),
        ('automation_runs', 'trigger_context', 'jsonb'),
        ('automation_runs', 'status', 'text'),
        ('automation_runs', 'idempotency_key', 'text'),
        ('automation_runs', 'initiated_by', 'uuid'),
        ('automation_run_steps', 'id', 'uuid'),
        ('automation_run_steps', 'automation_run_id', 'uuid'),
        ('automation_run_steps', 'step_index', 'int4'),
        ('automation_run_steps', 'step_type', 'text'),
        ('automation_run_steps', 'step_name', 'text'),
        ('automation_run_steps', 'status', 'text'),
        ('automation_run_steps', 'input_snapshot', 'jsonb'),
        ('automation_run_steps', 'output_snapshot', 'jsonb'),
        ('purchase_orders', 'id', 'uuid'),
        ('purchase_orders', 'business_id', 'uuid'),
        ('purchase_orders', 'supplier_id', 'uuid'),
        ('purchase_orders', 'destination_location_id', 'uuid'),
        ('purchase_orders', 'po_number', 'text'),
        ('purchase_orders', 'status', 'text'),
        ('purchase_orders', 'total_amount_cents', 'int8'),
        ('purchase_orders', 'notes', 'text'),
        ('purchase_orders', 'created_by', 'uuid'),
        ('purchase_order_lines', 'purchase_order_id', 'uuid'),
        ('purchase_order_lines', 'business_id', 'uuid'),
        ('purchase_order_lines', 'product_id', 'uuid'),
        ('purchase_order_lines', 'variant_id', 'uuid'),
        ('purchase_order_lines', 'product_name', 'text'),
        ('purchase_order_lines', 'sku', 'text'),
        ('purchase_order_lines', 'quantity', 'int4'),
        ('purchase_order_lines', 'received_quantity', 'int4'),
        ('purchase_order_lines', 'unit_cost_cents', 'int8'),
        ('purchase_order_lines', 'total_cost_cents', 'int8'),
        ('stock_transfers', 'id', 'uuid'),
        ('stock_transfers', 'business_id', 'uuid'),
        ('stock_transfers', 'transfer_number', 'text'),
        ('stock_transfers', 'source_location_id', 'uuid'),
        ('stock_transfers', 'destination_location_id', 'uuid'),
        ('stock_transfers', 'status', 'text'),
        ('stock_transfers', 'notes', 'text'),
        ('stock_transfers', 'created_by', 'uuid'),
        ('stock_transfer_lines', 'transfer_id', 'uuid'),
        ('stock_transfer_lines', 'business_id', 'uuid'),
        ('stock_transfer_lines', 'variant_id', 'uuid'),
        ('stock_transfer_lines', 'product_name', 'text'),
        ('stock_transfer_lines', 'sku', 'text'),
        ('stock_transfer_lines', 'quantity', 'int4'),
        ('stock_transfer_lines', 'received_quantity', 'int4'),
        ('locations', 'id', 'uuid'),
        ('locations', 'business_id', 'uuid'),
        ('locations', 'status', 'text'),
        ('suppliers', 'id', 'uuid'),
        ('suppliers', 'business_id', 'uuid'),
        ('suppliers', 'status', 'text'),
        ('products', 'id', 'uuid'),
        ('products', 'business_id', 'uuid'),
        ('products', 'name', 'text'),
        ('products', 'status', 'text'),
        ('product_variants', 'id', 'uuid'),
        ('product_variants', 'product_id', 'uuid'),
        ('product_variants', 'sku', 'text'),
        ('product_variants', 'cost_price_cents', 'int8'),
        ('product_variants', 'status', 'text'),
        ('profiles', 'id', 'uuid'),
        ('businesses', 'id', 'uuid'),
        ('businesses', 'owner_user_id', 'uuid'),
        ('team_members', 'business_id', 'uuid'),
        ('team_members', 'user_id', 'uuid'),
        ('team_members', 'status', 'text'),
        ('memberships', 'business_id', 'uuid'),
        ('memberships', 'user_id', 'uuid'),
        ('memberships', 'status', 'text')
    ) AS expected(tbl, col, udt)
    LEFT JOIN information_schema.columns actual
      ON actual.table_schema = 'public'
     AND actual.table_name   = expected.tbl
     AND actual.column_name  = expected.col
    WHERE actual.udt_name IS DISTINCT FROM expected.udt
    LIMIT 1;

    IF v_bad_col IS NOT NULL THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: schema mismatch on %', v_bad_col USING ERRCODE = '42P01';
    END IF;

    -- 1d. Validate pre-existing candidate columns (exact type, nullability, default, constraints)
    SELECT actual.table_name || '.' || actual.column_name || ' (expected ' || opt.udt || ', found ' || actual.udt_name || ')'
    INTO v_bad_col
    FROM (VALUES
        ('automation_rules', 'archived_at', 'timestamptz'),
        ('automation_rules', 'archived_by', 'uuid'),
        ('automation_runs', 'request_fingerprint', 'text'),
        ('automation_runs', 'attempt_number', 'int4'),
        ('automation_runs', 'retry_of_run_id', 'uuid')
    ) AS opt(tbl, col, udt)
    JOIN information_schema.columns actual
      ON actual.table_schema = 'public'
     AND actual.table_name   = opt.tbl
     AND actual.column_name  = opt.col
    WHERE actual.udt_name IS DISTINCT FROM opt.udt
    LIMIT 1;

    IF v_bad_col IS NOT NULL THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: pre-existing column has incompatible type: %', v_bad_col USING ERRCODE = '42804';
    END IF;

    SELECT is_nullable INTO v_col_nullable
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'automation_runs' AND column_name = 'request_fingerprint';
    IF FOUND AND v_col_nullable <> 'YES' THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: pre-existing automation_runs.request_fingerprint must be nullable' USING ERRCODE = '42804';
    END IF;

    SELECT is_nullable, column_default INTO v_col_nullable, v_col_default
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'automation_runs' AND column_name = 'attempt_number';
    IF FOUND AND (v_col_nullable <> 'NO' OR COALESCE(pg_catalog.btrim(v_col_default), '') NOT IN ('1', '1::integer')) THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: pre-existing automation_runs.attempt_number has incompatible nullability/default (nullable=%, default=%)', v_col_nullable, v_col_default
            USING ERRCODE = '42804';
    END IF;

    SELECT is_nullable INTO v_col_nullable
    FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'automation_runs' AND column_name = 'retry_of_run_id';
    IF FOUND THEN
        IF v_col_nullable <> 'YES' THEN
            RAISE EXCEPTION 'Fail-closed baseline guard: pre-existing automation_runs.retry_of_run_id must be nullable' USING ERRCODE = '42804';
        END IF;
        IF NOT EXISTS (
            SELECT 1
            FROM pg_catalog.pg_constraint c
            JOIN pg_catalog.pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = ANY(c.conkey)
            WHERE c.contype = 'f'
              AND c.conrelid = 'public.automation_runs'::regclass
              AND c.confrelid = 'public.automation_runs'::regclass
              AND a.attname = 'retry_of_run_id'
              AND c.confdeltype = 'r'
        ) THEN
            RAISE EXCEPTION 'Fail-closed baseline guard: pre-existing automation_runs.retry_of_run_id lacks ON DELETE RESTRICT self-FK' USING ERRCODE = '42704';
        END IF;
    END IF;

    SELECT pg_catalog.pg_get_constraintdef(oid) INTO v_con_def
    FROM pg_catalog.pg_constraint
    WHERE conrelid = 'public.automation_runs'::regclass AND conname = 'chk_automation_runs_attempt_positive';
    IF FOUND AND v_con_def <> 'CHECK ((attempt_number >= 1))' THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: incompatible chk_automation_runs_attempt_positive: %', v_con_def USING ERRCODE = '42704';
    END IF;

    SELECT pg_catalog.pg_get_constraintdef(oid) INTO v_con_def
    FROM pg_catalog.pg_constraint
    WHERE conrelid = 'public.automation_runs'::regclass AND conname = 'chk_automation_runs_no_self_retry';
    IF FOUND AND v_con_def NOT IN ('CHECK (((retry_of_run_id IS NULL) OR (retry_of_run_id <> id)))', 'CHECK ((retry_of_run_id IS NULL) OR (retry_of_run_id <> id))') THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: incompatible chk_automation_runs_no_self_retry: %', v_con_def USING ERRCODE = '42704';
    END IF;

    -- 1e. Exact helper function signatures AND return types
    SELECT f.sig || ' (expected return ' || f.ret || ', found ' || COALESCE(pg_catalog.pg_get_function_result(pg_catalog.to_regprocedure(f.sig)), 'MISSING') || ')'
    INTO v_bad_fn
    FROM (VALUES
        ('public.is_business_owner(uuid)', 'boolean'),
        ('public.has_business_permission(uuid, text)', 'boolean'),
        ('public.require_location_access(uuid, uuid)', 'void')
    ) AS f(sig, ret)
    WHERE pg_catalog.to_regprocedure(f.sig) IS NULL
       OR pg_catalog.pg_get_function_result(pg_catalog.to_regprocedure(f.sig)) <> f.ret
    LIMIT 1;

    IF v_bad_fn IS NOT NULL THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: helper function mismatch on %', v_bad_fn USING ERRCODE = '42883';
    END IF;

    -- 1f. Evaluator compatibility: if evaluate_automation_condition(jsonb, jsonb) exists, return type MUST be jsonb
    v_eval_oid := pg_catalog.to_regprocedure('public.evaluate_automation_condition(jsonb, jsonb)');
    IF v_eval_oid IS NOT NULL THEN
        v_eval_ret := pg_catalog.pg_get_function_result(v_eval_oid);
        IF v_eval_ret <> 'jsonb' THEN
            RAISE EXCEPTION 'Fail-closed baseline guard: evaluate_automation_condition(jsonb, jsonb) has unexpected return type % (expected jsonb)', v_eval_ret
                USING ERRCODE = '42804';
        END IF;
    END IF;

    -- 1g. Reject unexpected overloads of automation RPCs
    SELECT p.proname || '(' || pg_catalog.pg_get_function_identity_arguments(p.oid) || ')'
    INTO v_unexpected_ovl
    FROM pg_catalog.pg_proc p
    JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname IN ('check_user_business_access', 'evaluate_automation_condition', 'test_run_automation_rule', 'execute_automation_rule')
      AND (p.proname || '(' || pg_catalog.pg_get_function_identity_arguments(p.oid) || ')') NOT IN (
          'check_user_business_access(p_business_id uuid)',
          'evaluate_automation_condition(p_condition jsonb, p_context jsonb)',
          'test_run_automation_rule(p_rule jsonb, p_trigger_context jsonb)',
          'test_run_automation_rule(p_business_id uuid, p_rule jsonb, p_trigger_context jsonb)',
          'execute_automation_rule(p_rule_id uuid, p_trigger_context jsonb, p_idempotency_key text, p_dry_run boolean)',
          'execute_automation_rule(p_business_id uuid, p_rule_id uuid, p_trigger_type text, p_trigger_context jsonb, p_idempotency_key text)',
          'execute_automation_rule(p_business_id uuid, p_rule_id uuid, p_trigger_context jsonb, p_idempotency_key text, p_dry_run boolean, p_trigger_type text, p_is_retry boolean, p_retry_of_run_id uuid)'
      )
    LIMIT 1;

    IF v_unexpected_ovl IS NOT NULL THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: unexpected automation RPC overload present: public.%', v_unexpected_ovl USING ERRCODE = '42725';
    END IF;

    -- 1h. Reject unexpected RLS policies on automation tables
    SELECT p.tablename || '.' || p.policyname
    INTO v_unexpected_pol
    FROM pg_catalog.pg_policies p
    WHERE p.schemaname = 'public'
      AND p.tablename IN ('automation_rules', 'automation_runs', 'automation_run_steps')
      AND (p.tablename || '.' || p.policyname) NOT IN (
          'automation_rules.automation_rules_select_policy',
          'automation_rules.automation_rules_insert_policy',
          'automation_rules.automation_rules_update_policy',
          'automation_rules.automation_rules_delete_policy',
          'automation_runs.automation_runs_select_policy',
          'automation_runs.automation_runs_service_policy',
          'automation_run_steps.automation_run_steps_select_policy',
          'automation_run_steps.automation_run_steps_service_policy'
      )
    LIMIT 1;

    IF v_unexpected_pol IS NOT NULL THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: unexpected RLS policy present on public.%', v_unexpected_pol USING ERRCODE = '42501';
    END IF;

    -- 1i. Verify numbering unique constraints AND created_by -> public.profiles(id) FK targets
    IF NOT EXISTS (
        SELECT 1 FROM pg_catalog.pg_constraint
        WHERE conrelid = 'public.purchase_orders'::regclass
          AND contype = 'u'
          AND pg_catalog.pg_get_constraintdef(oid) = 'UNIQUE (business_id, po_number)'
    ) THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: missing UNIQUE (business_id, po_number) on public.purchase_orders' USING ERRCODE = '42704';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_catalog.pg_constraint
        WHERE conrelid = 'public.stock_transfers'::regclass
          AND contype = 'u'
          AND pg_catalog.pg_get_constraintdef(oid) = 'UNIQUE (business_id, transfer_number)'
    ) THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: missing UNIQUE (business_id, transfer_number) on public.stock_transfers' USING ERRCODE = '42704';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_catalog.pg_constraint c
        JOIN pg_catalog.pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = ANY(c.conkey)
        WHERE c.contype = 'f' AND c.conrelid = 'public.purchase_orders'::regclass
          AND c.confrelid = 'public.profiles'::regclass AND a.attname = 'created_by'
    ) THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: public.purchase_orders.created_by lacks FK referencing public.profiles(id)' USING ERRCODE = '42704';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_catalog.pg_constraint c
        JOIN pg_catalog.pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = ANY(c.conkey)
        WHERE c.contype = 'f' AND c.conrelid = 'public.stock_transfers'::regclass
          AND c.confrelid = 'public.profiles'::regclass AND a.attname = 'created_by'
    ) THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: public.stock_transfers.created_by lacks FK referencing public.profiles(id)' USING ERRCODE = '42704';
    END IF;

    -- 1j. Structural catalog validation of pre-existing candidate indexes:
    --     Checks table, uniqueness, validity, indnatts = indnkeyatts (rejects INCLUDE),
    --     indexprs IS NULL AND NOT (0 = ANY(indkey)) (rejects expression indexes!),
    --     exact key count (indnkeyatts), exact ordered key column names, and exact predicate.
    FOR v_idx_rec IN
        SELECT
            ic.relname AS idx_name,
            i.indrelid,
            i.indisunique,
            i.indisvalid,
            i.indisready,
            i.indnatts,
            i.indnkeyatts,
            i.indexprs,
            i.indkey::int2[] AS indkey_arr,
            pg_catalog.pg_get_expr(i.indpred, i.indrelid) AS pred_expr
        FROM pg_catalog.pg_class ic
        JOIN pg_catalog.pg_namespace n ON n.oid = ic.relnamespace
        JOIN pg_catalog.pg_index i ON i.indexrelid = ic.oid
        WHERE n.nspname = 'public'
          AND ic.relkind = 'i'
          AND ic.relname IN (
              'uq_automation_runs_attempt',
              'uq_automation_runs_nonfailed_idempotency',
              'uq_automation_runs_single_retry_per_parent'
          )
    LOOP
        IF v_idx_rec.indrelid <> 'public.automation_runs'::regclass
           OR NOT v_idx_rec.indisunique
           OR NOT v_idx_rec.indisvalid
           OR NOT v_idx_rec.indisready THEN
            RAISE EXCEPTION 'Fail-closed baseline guard: existing index public.% is not a valid unique index on public.automation_runs', v_idx_rec.idx_name
                USING ERRCODE = '42P07';
        END IF;

        -- Reject expression indexes (indexprs IS NOT NULL or attnum = 0 in indkey)
        IF v_idx_rec.indexprs IS NOT NULL OR (0 = ANY(v_idx_rec.indkey_arr)) THEN
            RAISE EXCEPTION 'Fail-closed baseline guard: existing index public.% contains unexpected expression key(s)', v_idx_rec.idx_name
                USING ERRCODE = '42P07';
        END IF;

        -- Distinguish key columns from INCLUDE columns (reject unexpected INCLUDE columns)
        IF v_idx_rec.indnatts <> v_idx_rec.indnkeyatts THEN
            RAISE EXCEPTION 'Fail-closed baseline guard: existing index public.% has unexpected INCLUDE columns (indnatts=%, indnkeyatts=%)',
                v_idx_rec.idx_name, v_idx_rec.indnatts, v_idx_rec.indnkeyatts
                USING ERRCODE = '42P07';
        END IF;

        -- Aggregate ONLY key columns by unnesting the complete int2[] (which preserves
        -- int2vector's 0-based lower bound) WITH ORDINALITY and filtering ord <= indnkeyatts.
        SELECT pg_catalog.array_agg(COALESCE(a.attname::text, '__EXPRESSION_OR_MISSING__') ORDER BY k.ord)
        INTO v_idx_cols
        FROM pg_catalog.unnest(v_idx_rec.indkey_arr) WITH ORDINALITY AS k(attnum, ord)
        LEFT JOIN pg_catalog.pg_attribute a ON a.attrelid = v_idx_rec.indrelid AND a.attnum = k.attnum
        WHERE k.ord <= v_idx_rec.indnkeyatts;

        v_idx_pred := COALESCE(pg_catalog.btrim(v_idx_rec.pred_expr), '');

        IF v_idx_rec.idx_name = 'uq_automation_runs_attempt' THEN
            IF v_idx_rec.indnkeyatts <> 3
               OR v_idx_cols IS DISTINCT FROM ARRAY['business_id', 'idempotency_key', 'attempt_number']
               OR v_idx_pred NOT IN ('(idempotency_key IS NOT NULL)', 'idempotency_key IS NOT NULL') THEN
                RAISE EXCEPTION 'Fail-closed baseline guard: incompatible structural definition for uq_automation_runs_attempt (nkeys=%, cols=%, pred=%)',
                    v_idx_rec.indnkeyatts, v_idx_cols, v_idx_pred USING ERRCODE = '42P07';
            END IF;
        ELSIF v_idx_rec.idx_name = 'uq_automation_runs_nonfailed_idempotency' THEN
            IF v_idx_rec.indnkeyatts <> 2
               OR v_idx_cols IS DISTINCT FROM ARRAY['business_id', 'idempotency_key']
               OR v_idx_pred NOT IN (
                   '((idempotency_key IS NOT NULL) AND (status = ANY (ARRAY[''queued''::text, ''running''::text, ''succeeded''::text, ''skipped''::text])))',
                   '(idempotency_key IS NOT NULL) AND (status = ANY (ARRAY[''queued''::text, ''running''::text, ''succeeded''::text, ''skipped''::text]))'
               ) THEN
                RAISE EXCEPTION 'Fail-closed baseline guard: incompatible structural definition for uq_automation_runs_nonfailed_idempotency (nkeys=%, cols=%, pred=%)',
                    v_idx_rec.indnkeyatts, v_idx_cols, v_idx_pred USING ERRCODE = '42P07';
            END IF;
        ELSIF v_idx_rec.idx_name = 'uq_automation_runs_single_retry_per_parent' THEN
            IF v_idx_rec.indnkeyatts <> 1
               OR v_idx_cols IS DISTINCT FROM ARRAY['retry_of_run_id']
               OR v_idx_pred NOT IN ('(retry_of_run_id IS NOT NULL)', 'retry_of_run_id IS NOT NULL') THEN
                RAISE EXCEPTION 'Fail-closed baseline guard: incompatible structural definition for uq_automation_runs_single_retry_per_parent (nkeys=%, cols=%, pred=%)',
                    v_idx_rec.indnkeyatts, v_idx_cols, v_idx_pred USING ERRCODE = '42P07';
            END IF;
        END IF;
    END LOOP;

    -- 1k. Reject incompatible pre-existing non-failed duplicate (business_id, idempotency_key)
    SELECT pg_catalog.count(*) INTO v_dup_count
    FROM (
        SELECT business_id, idempotency_key
        FROM public.automation_runs
        WHERE idempotency_key IS NOT NULL
          AND status IN ('queued', 'running', 'succeeded', 'skipped')
        GROUP BY business_id, idempotency_key
        HAVING pg_catalog.count(*) > 1
    ) d;

    IF v_dup_count > 0 THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: found % duplicate non-failed (business_id, idempotency_key) groups', v_dup_count USING ERRCODE = '23505';
    END IF;

    -- 1l. Verify single expected FK on automation_runs(automation_rule_id) -> automation_rules(id)
    SELECT pg_catalog.count(*) INTO v_rule_fk_count
    FROM pg_catalog.pg_constraint c
    JOIN pg_catalog.pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = ANY(c.conkey)
    WHERE c.contype = 'f'
      AND c.conrelid = 'public.automation_runs'::regclass
      AND c.confrelid = 'public.automation_rules'::regclass
      AND a.attname = 'automation_rule_id';

    IF v_rule_fk_count <> 1 THEN
        RAISE EXCEPTION 'Fail-closed baseline guard: expected exactly 1 FK on automation_runs(automation_rule_id), found %', v_rule_fk_count USING ERRCODE = '42704';
    END IF;
END;
$$;

REVOKE ALL ON FUNCTION public._assert_automation_reconciliation_baseline() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._assert_automation_reconciliation_baseline() TO service_role;

-- Execute the exact baseline guard BEFORE any schema modification
DO $$
DECLARE
    v_rule_fk_name text;
BEGIN
    PERFORM public._assert_automation_reconciliation_baseline();

    -- Replace ONLY the verified FK on automation_runs(automation_rule_id) if not yet ON DELETE RESTRICT
    SELECT c.conname INTO v_rule_fk_name
    FROM pg_catalog.pg_constraint c
    JOIN pg_catalog.pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = ANY(c.conkey)
    WHERE c.contype = 'f'
      AND c.conrelid = 'public.automation_runs'::regclass
      AND c.confrelid = 'public.automation_rules'::regclass
      AND a.attname = 'automation_rule_id'
      AND c.confdeltype <> 'r';

    IF FOUND THEN
        EXECUTE pg_catalog.format('ALTER TABLE public.automation_runs DROP CONSTRAINT %I', v_rule_fk_name);
        ALTER TABLE public.automation_runs
            ADD CONSTRAINT fk_automation_runs_rule_restrict
            FOREIGN KEY (automation_rule_id) REFERENCES public.automation_rules(id) ON DELETE RESTRICT;
    END IF;
END;
$$;

-- =============================================================================
-- 2. NON-DESTRUCTIVE SCHEMA UPDATES (PRESERVING LEGACY ROWS)
-- =============================================================================
ALTER TABLE public.automation_rules
    ADD COLUMN IF NOT EXISTS archived_at timestamptz,
    ADD COLUMN IF NOT EXISTS archived_by uuid REFERENCES auth.users(id) ON DELETE SET NULL;

ALTER TABLE public.automation_runs
    ADD COLUMN IF NOT EXISTS request_fingerprint text,
    ADD COLUMN IF NOT EXISTS attempt_number integer NOT NULL DEFAULT 1,
    ADD COLUMN IF NOT EXISTS retry_of_run_id uuid REFERENCES public.automation_runs(id) ON DELETE RESTRICT;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_catalog.pg_constraint
        WHERE conrelid = 'public.automation_runs'::regclass AND conname = 'chk_automation_runs_attempt_positive'
    ) THEN
        ALTER TABLE public.automation_runs
            ADD CONSTRAINT chk_automation_runs_attempt_positive CHECK (attempt_number >= 1);
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_catalog.pg_constraint
        WHERE conrelid = 'public.automation_runs'::regclass AND conname = 'chk_automation_runs_no_self_retry'
    ) THEN
        ALTER TABLE public.automation_runs
            ADD CONSTRAINT chk_automation_runs_no_self_retry CHECK (retry_of_run_id IS NULL OR retry_of_run_id <> id);
    END IF;
END;
$$;

ALTER TABLE public.automation_runs DROP CONSTRAINT IF EXISTS uq_automation_runs_idempotency;

CREATE UNIQUE INDEX IF NOT EXISTS uq_automation_runs_attempt
    ON public.automation_runs (business_id, idempotency_key, attempt_number)
    WHERE idempotency_key IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_automation_runs_nonfailed_idempotency
    ON public.automation_runs (business_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL
      AND status IN ('queued', 'running', 'succeeded', 'skipped');

CREATE UNIQUE INDEX IF NOT EXISTS uq_automation_runs_single_retry_per_parent
    ON public.automation_runs (retry_of_run_id)
    WHERE retry_of_run_id IS NOT NULL;

-- =============================================================================
-- 3. RETIRE LEGACY UNSAFE RPC OVERLOADS
-- =============================================================================
DO $$
BEGIN
    IF pg_catalog.to_regprocedure('public.test_run_automation_rule(jsonb, jsonb)') IS NOT NULL THEN
        REVOKE ALL ON FUNCTION public.test_run_automation_rule(jsonb, jsonb) FROM PUBLIC;
        DROP FUNCTION public.test_run_automation_rule(jsonb, jsonb);
    END IF;
    IF pg_catalog.to_regprocedure('public.execute_automation_rule(uuid, jsonb, text, boolean)') IS NOT NULL THEN
        REVOKE ALL ON FUNCTION public.execute_automation_rule(uuid, jsonb, text, boolean) FROM PUBLIC;
        DROP FUNCTION public.execute_automation_rule(uuid, jsonb, text, boolean);
    END IF;
    IF pg_catalog.to_regprocedure('public.execute_automation_rule(uuid, uuid, text, jsonb, text)') IS NOT NULL THEN
        REVOKE ALL ON FUNCTION public.execute_automation_rule(uuid, uuid, text, jsonb, text) FROM PUBLIC;
        DROP FUNCTION public.execute_automation_rule(uuid, uuid, text, jsonb, text);
    END IF;
END;
$$;

-- =============================================================================
-- 4. HARDENED SECURITY DEFINER FUNCTIONS (SET search_path = '')
-- =============================================================================

-- 4a. Tenant membership helper
CREATE OR REPLACE FUNCTION public.check_user_business_access(p_business_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT auth.uid() IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.businesses b
        WHERE b.id = p_business_id AND b.owner_user_id = auth.uid()
        UNION ALL
        SELECT 1 FROM public.team_members tm
        WHERE tm.business_id = p_business_id AND tm.user_id = auth.uid() AND tm.status = 'active'
        UNION ALL
        SELECT 1 FROM public.memberships m
        WHERE m.business_id = p_business_id AND m.user_id = auth.uid() AND m.status = 'active'
    );
$$;

-- 4b. PRESERVED Evaluator Contract: public.evaluate_automation_condition(p_condition jsonb, p_context jsonb) RETURNS jsonb
CREATE OR REPLACE FUNCTION public.evaluate_automation_condition(
    p_condition jsonb,
    p_context   jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_field            text;
    v_op               text;
    v_expected         jsonb;
    v_actual_val       jsonb;
    v_passed           boolean := false;
    v_is_supported     boolean := true;
    v_reason           text := NULL;
    v_actual_num       numeric;
    v_expected_num     numeric;
    v_actual_txt       text;
    v_expected_txt     text;
    v_reserve_buffer   numeric;
    v_source_available numeric;
    v_avg_daily_sales  numeric;
    v_available_qty    numeric;
    v_coverage_days    numeric;
BEGIN
    IF p_condition IS NULL OR pg_catalog.jsonb_typeof(p_condition) <> 'object' THEN
        RETURN pg_catalog.jsonb_build_object('passed', false, 'is_supported', false, 'reason', 'Condition must be a JSON object');
    END IF;

    v_field    := p_condition->>'field';
    v_op       := pg_catalog.lower(COALESCE(p_condition->>'operator', '='));
    v_expected := p_condition->'value';

    IF v_field IS NULL OR pg_catalog.btrim(v_field) = '' THEN
        RETURN pg_catalog.jsonb_build_object('passed', false, 'is_supported', false, 'reason', 'Condition field is missing or empty');
    END IF;

    IF v_field = 'regional_surplus' THEN
        v_source_available := COALESCE((p_context->>'source_available')::numeric, 0);
        v_reserve_buffer   := COALESCE((p_condition->>'reserve_buffer')::numeric, 0);
        v_expected_num     := COALESCE((v_expected::text)::numeric, 0);

        IF v_op IN ('>', 'greater_than') THEN
            v_passed := (v_source_available - v_reserve_buffer) > v_expected_num;
        ELSIF v_op IN ('>=', 'greater_than_or_equal') THEN
            v_passed := (v_source_available - v_reserve_buffer) >= v_expected_num;
        ELSE
            v_is_supported := false;
            v_reason       := 'Unsupported operator for regional_surplus: ' || v_op;
        END IF;

        RETURN pg_catalog.jsonb_build_object(
            'passed', v_passed, 'is_supported', v_is_supported, 'field', v_field, 'operator', v_op,
            'actual_surplus', (v_source_available - v_reserve_buffer), 'threshold', v_expected_num, 'reason', v_reason
        );
    END IF;

    IF v_field = 'projected_stock_coverage_days' THEN
        v_available_qty   := COALESCE((p_context->>'available_qty')::numeric, 0);
        v_avg_daily_sales := COALESCE((p_context->>'average_daily_sales')::numeric, 0);
        v_expected_num    := COALESCE((v_expected::text)::numeric, 0);

        IF v_avg_daily_sales <= 0.0001 THEN
            v_passed        := false;
            v_coverage_days := 999999;
        ELSE
            v_coverage_days := v_available_qty / v_avg_daily_sales;
            IF v_op IN ('<', 'less_than') THEN
                v_passed := v_coverage_days < v_expected_num;
            ELSIF v_op IN ('<=', 'less_than_or_equal') THEN
                v_passed := v_coverage_days <= v_expected_num;
            ELSE
                v_is_supported := false;
                v_reason       := 'Unsupported operator for stock coverage: ' || v_op;
            END IF;
        END IF;

        RETURN pg_catalog.jsonb_build_object(
            'passed', v_passed, 'is_supported', v_is_supported, 'field', v_field, 'operator', v_op,
            'coverage_days', v_coverage_days, 'threshold', v_expected_num, 'reason', v_reason
        );
    END IF;

    v_actual_val := p_context->v_field;
    IF v_actual_val IS NULL OR pg_catalog.jsonb_typeof(v_actual_val) = 'null' THEN
        RETURN pg_catalog.jsonb_build_object(
            'passed', false, 'is_supported', true, 'field', v_field, 'operator', v_op,
            'actual_value', NULL, 'expected_value', v_expected, 'reason', 'Field not present in trigger context'
        );
    END IF;

    IF pg_catalog.jsonb_typeof(v_actual_val) = 'number'
       AND v_expected IS NOT NULL
       AND pg_catalog.jsonb_typeof(v_expected) = 'number' THEN
        v_actual_num   := (v_actual_val::text)::numeric;
        v_expected_num := (v_expected::text)::numeric;

        CASE v_op
            WHEN '=', '==', 'equals'               THEN v_passed := (v_actual_num = v_expected_num);
            WHEN '!=', '<>', 'not_equals'          THEN v_passed := (v_actual_num <> v_expected_num);
            WHEN '>', 'greater_than'               THEN v_passed := (v_actual_num > v_expected_num);
            WHEN '<', 'less_than'                  THEN v_passed := (v_actual_num < v_expected_num);
            WHEN '>=', 'greater_than_or_equal'     THEN v_passed := (v_actual_num >= v_expected_num);
            WHEN '<=', 'less_than_or_equal'        THEN v_passed := (v_actual_num <= v_expected_num);
            ELSE
                v_is_supported := false;
                v_reason       := 'Unsupported numeric operator: ' || v_op;
        END CASE;
    ELSE
        v_actual_txt   := pg_catalog.btrim(v_actual_val::text, '"');
        v_expected_txt := CASE WHEN v_expected IS NULL THEN '' ELSE pg_catalog.btrim(v_expected::text, '"') END;

        CASE v_op
            WHEN '=', '==', 'equals'      THEN v_passed := (v_actual_txt = v_expected_txt);
            WHEN '!=', '<>', 'not_equals' THEN v_passed := (v_actual_txt <> v_expected_txt);
            WHEN 'contains'               THEN v_passed := (pg_catalog.strpos(pg_catalog.lower(v_actual_txt), pg_catalog.lower(v_expected_txt)) > 0);
            WHEN 'in', 'in_list' THEN
                IF v_expected IS NOT NULL AND pg_catalog.jsonb_typeof(v_expected) = 'array' THEN
                    v_passed := (v_expected @> pg_catalog.to_jsonb(v_actual_txt)) OR (v_expected @> v_actual_val);
                ELSE
                    v_passed := (v_actual_txt = v_expected_txt);
                END IF;
            ELSE
                v_is_supported := false;
                v_reason       := 'Unsupported text operator: ' || v_op;
        END CASE;
    END IF;

    RETURN pg_catalog.jsonb_build_object(
        'passed', v_passed, 'is_supported', v_is_supported, 'field', v_field, 'operator', v_op,
        'actual_value', v_actual_val, 'expected_value', v_expected, 'reason', v_reason
    );
END;
$$;

-- 4c. Canonical tenant-scoped non-mutating preview RPC
--     Includes document-specific public.profiles check (PO/transfer only; NOT log_audit_event).
CREATE OR REPLACE FUNCTION public.test_run_automation_rule(
    p_business_id     uuid,
    p_rule            jsonb,
    p_trigger_context jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_rule_business_id   uuid;
    v_loc_scope          jsonb;
    v_is_all_locations   boolean;
    v_loc_elem_json      jsonb;
    v_loc_uuid           uuid;
    v_ctx_loc_id         uuid;
    v_loc_allowed        boolean := true;
    v_trigger_type       text;
    v_trigger_config     jsonb;
    v_trigger_matched    boolean := true;
    v_trigger_reason     text := NULL;
    v_threshold          numeric;
    v_available_qty      numeric;
    v_cfg_variant_id     uuid;
    v_cfg_product_id     uuid;
    v_conditions         jsonb;
    v_cond               jsonb;
    v_eval               jsonb;
    v_cond_results       jsonb := '[]'::jsonb;
    v_conditions_passed  boolean := true;
    v_has_unsupported_c  boolean := false;
    v_actions            jsonb;
    v_action             jsonb;
    v_action_type        text;
    v_proposed_actions   jsonb := '[]'::jsonb;
    v_unsupported_acts   jsonb := '[]'::jsonb;
    v_incomplete_acts    jsonb := '[]'::jsonb;
    v_blocked_acts       jsonb := '[]'::jsonb;
    v_has_invalid_acts   boolean := false;
    v_missing_fields     text[];
    v_block_reasons      text[];
    v_caller_has_profile boolean := true;
    v_qty                integer;
    v_src_loc            uuid;
    v_dst_loc            uuid;
    v_sup_id             uuid;
    v_var_id             uuid;
    v_would_execute      boolean;
    v_status             text;
BEGIN
    IF p_business_id IS NULL THEN
        RAISE EXCEPTION 'p_business_id is required' USING ERRCODE = '22023';
    END IF;
    IF p_rule IS NULL OR pg_catalog.jsonb_typeof(p_rule) <> 'object' THEN
        RAISE EXCEPTION 'p_rule must be a non-null JSON object' USING ERRCODE = '22023';
    END IF;
    IF p_trigger_context IS NULL OR pg_catalog.jsonb_typeof(p_trigger_context) <> 'object' THEN
        RAISE EXCEPTION 'p_trigger_context must be a non-null JSON object' USING ERRCODE = '22023';
    END IF;

    IF auth.role() IS DISTINCT FROM 'service_role' THEN
        IF auth.uid() IS NULL
           OR NOT public.check_user_business_access(p_business_id)
           OR NOT (
               public.is_business_owner(p_business_id)
               OR public.has_business_permission(p_business_id, 'settings.manage')
           ) THEN
            RAISE EXCEPTION 'Unauthorized automation preview request' USING ERRCODE = '42501';
        END IF;

        SELECT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = auth.uid())
        INTO v_caller_has_profile;
    END IF;

    IF p_rule ? 'business_id' AND NULLIF(pg_catalog.btrim(p_rule->>'business_id'), '') IS NOT NULL THEN
        BEGIN
            v_rule_business_id := (p_rule->>'business_id')::uuid;
        EXCEPTION WHEN invalid_text_representation THEN
            RAISE EXCEPTION 'Invalid business_id in p_rule' USING ERRCODE = '22023';
        END;
        IF v_rule_business_id <> p_business_id THEN
            RAISE EXCEPTION 'Rule business_id does not match authorized tenant' USING ERRCODE = '42501';
        END IF;
    END IF;

    -- 1. Fail-closed canonical location_scope
    v_loc_scope := p_rule->'location_scope';
    IF v_loc_scope IS NULL OR pg_catalog.jsonb_typeof(v_loc_scope) <> 'object' THEN
        RAISE EXCEPTION 'Malformed location_scope: must be a non-null JSON object' USING ERRCODE = '22023';
    END IF;
    IF NOT (v_loc_scope ? 'is_all_locations') OR pg_catalog.jsonb_typeof(v_loc_scope->'is_all_locations') <> 'boolean' THEN
        RAISE EXCEPTION 'Malformed location_scope: explicit boolean is_all_locations is required' USING ERRCODE = '22023';
    END IF;
    v_is_all_locations := (v_loc_scope->>'is_all_locations')::boolean;

    IF v_loc_scope ? 'location_ids' THEN
        IF pg_catalog.jsonb_typeof(v_loc_scope->'location_ids') <> 'array' THEN
            RAISE EXCEPTION 'Malformed location_scope: location_ids must be a JSON array' USING ERRCODE = '22023';
        END IF;
        FOR v_loc_elem_json IN SELECT * FROM pg_catalog.jsonb_array_elements(v_loc_scope->'location_ids')
        LOOP
            IF pg_catalog.jsonb_typeof(v_loc_elem_json) <> 'string' THEN
                RAISE EXCEPTION 'Malformed location_scope: location_ids contains null or non-string element' USING ERRCODE = '22023';
            END IF;
            BEGIN
                v_loc_uuid := (pg_catalog.btrim(v_loc_elem_json::text, '"'))::uuid;
            EXCEPTION WHEN invalid_text_representation THEN
                RAISE EXCEPTION 'Malformed location_scope: location_ids contains non-UUID element' USING ERRCODE = '22023';
            END;
        END LOOP;
    END IF;

    IF NOT v_is_all_locations THEN
        IF NOT (v_loc_scope ? 'location_ids') OR pg_catalog.jsonb_array_length(v_loc_scope->'location_ids') = 0 THEN
            RAISE EXCEPTION 'Malformed location_scope: is_all_locations=false requires non-empty location_ids' USING ERRCODE = '22023';
        END IF;

        IF NULLIF(pg_catalog.btrim(p_trigger_context->>'location_id'), '') IS NULL THEN
            v_loc_allowed := false;
        ELSE
            BEGIN
                v_ctx_loc_id := (p_trigger_context->>'location_id')::uuid;
            EXCEPTION WHEN invalid_text_representation THEN
                v_loc_allowed := false;
            END;
            IF v_loc_allowed THEN
                SELECT EXISTS (
                    SELECT 1 FROM pg_catalog.jsonb_array_elements_text(v_loc_scope->'location_ids') AS elem(val)
                    WHERE elem.val::uuid = v_ctx_loc_id
                ) INTO v_loc_allowed;
            END IF;
        END IF;
    END IF;

    -- 2. Fail-closed trigger_config
    v_trigger_type   := pg_catalog.lower(COALESCE(p_rule->>'trigger_type', ''));
    v_trigger_config := COALESCE(p_rule->'trigger_config', '{}'::jsonb);
    IF pg_catalog.jsonb_typeof(v_trigger_config) <> 'object' THEN
        RAISE EXCEPTION 'Malformed trigger_config: must be a JSON object' USING ERRCODE = '22023';
    END IF;

    IF v_trigger_config ? 'variant_id' THEN
        IF pg_catalog.jsonb_typeof(v_trigger_config->'variant_id') <> 'string' THEN
            RAISE EXCEPTION 'Malformed trigger_config.variant_id: must be a non-null UUID string' USING ERRCODE = '22023';
        END IF;
        BEGIN v_cfg_variant_id := (v_trigger_config->>'variant_id')::uuid;
        EXCEPTION WHEN invalid_text_representation THEN
            RAISE EXCEPTION 'Malformed trigger_config.variant_id: must be a valid UUID' USING ERRCODE = '22023';
        END;
        IF NULLIF(pg_catalog.btrim(p_trigger_context->>'variant_id'), '') IS NULL
           OR (p_trigger_context->>'variant_id') <> v_cfg_variant_id::text THEN
            v_trigger_matched := false;
            v_trigger_reason  := 'Trigger context variant_id does not match trigger_config.variant_id';
        END IF;
    END IF;

    IF v_trigger_config ? 'product_id' THEN
        IF pg_catalog.jsonb_typeof(v_trigger_config->'product_id') <> 'string' THEN
            RAISE EXCEPTION 'Malformed trigger_config.product_id: must be a non-null UUID string' USING ERRCODE = '22023';
        END IF;
        BEGIN v_cfg_product_id := (v_trigger_config->>'product_id')::uuid;
        EXCEPTION WHEN invalid_text_representation THEN
            RAISE EXCEPTION 'Malformed trigger_config.product_id: must be a valid UUID' USING ERRCODE = '22023';
        END;
        IF v_trigger_matched AND (
            NULLIF(pg_catalog.btrim(p_trigger_context->>'product_id'), '') IS NULL
            OR (p_trigger_context->>'product_id') <> v_cfg_product_id::text
        ) THEN
            v_trigger_matched := false;
            v_trigger_reason  := 'Trigger context product_id does not match trigger_config.product_id';
        END IF;
    END IF;

    IF v_trigger_type IN ('inventory_below_threshold', 'inventory_low_stock') THEN
        IF NOT (v_trigger_config ? 'threshold')
           OR pg_catalog.jsonb_typeof(v_trigger_config->'threshold') <> 'number'
           OR (v_trigger_config->>'threshold')::numeric <= 0 THEN
            RAISE EXCEPTION 'Malformed trigger_config: numeric threshold > 0 is required for %', v_trigger_type USING ERRCODE = '22023';
        END IF;
        v_threshold := (v_trigger_config->>'threshold')::numeric;
        IF v_trigger_matched THEN
            IF NOT (p_trigger_context ? 'available_qty') OR pg_catalog.jsonb_typeof(p_trigger_context->'available_qty') <> 'number' THEN
                v_trigger_matched := false;
                v_trigger_reason  := 'Trigger context missing numeric available_qty for threshold comparison';
            ELSE
                v_available_qty := (p_trigger_context->>'available_qty')::numeric;
                IF NOT (v_available_qty < v_threshold) THEN
                    v_trigger_matched := false;
                    v_trigger_reason  := 'available_qty is not below trigger_config.threshold';
                END IF;
            END IF;
        END IF;
    ELSIF v_trigger_type = 'inventory_out_of_stock' THEN
        IF v_trigger_matched THEN
            IF NOT (p_trigger_context ? 'available_qty') OR pg_catalog.jsonb_typeof(p_trigger_context->'available_qty') <> 'number' THEN
                v_trigger_matched := false;
                v_trigger_reason  := 'Trigger context missing numeric available_qty for out-of-stock check';
            ELSE
                v_available_qty := (p_trigger_context->>'available_qty')::numeric;
                IF v_available_qty > 0 THEN
                    v_trigger_matched := false;
                    v_trigger_reason  := 'available_qty > 0; out-of-stock trigger not met';
                END IF;
            END IF;
        END IF;
    END IF;

    -- 3. Conditions
    v_conditions := COALESCE(p_rule->'conditions', '[]'::jsonb);
    IF pg_catalog.jsonb_typeof(v_conditions) <> 'array' THEN
        RAISE EXCEPTION 'Malformed conditions: must be a JSON array' USING ERRCODE = '22023';
    END IF;

    FOR v_cond IN SELECT * FROM pg_catalog.jsonb_array_elements(v_conditions)
    LOOP
        v_eval := public.evaluate_automation_condition(v_cond, p_trigger_context);
        v_cond_results := v_cond_results || pg_catalog.jsonb_build_array(v_eval);
        IF NOT COALESCE((v_eval->>'is_supported')::boolean, false) THEN
            v_has_unsupported_c := true;
            v_conditions_passed := false;
        ELSIF NOT COALESCE((v_eval->>'passed')::boolean, false) THEN
            v_conditions_passed := false;
        END IF;
    END LOOP;

    -- 4. Actions (with document-specific profile check for PO/transfer; audit-only needs no profile)
    v_actions := p_rule->'actions';
    IF v_actions IS NULL OR pg_catalog.jsonb_typeof(v_actions) <> 'array' OR pg_catalog.jsonb_array_length(v_actions) = 0 THEN
        v_has_invalid_acts := true;
    ELSE
        FOR v_action IN SELECT * FROM pg_catalog.jsonb_array_elements(v_actions)
        LOOP
            IF pg_catalog.jsonb_typeof(v_action) <> 'object' THEN
                v_has_invalid_acts := true;
                v_incomplete_acts  := v_incomplete_acts || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object('error', 'Action element is not a JSON object'));
                CONTINUE;
            END IF;

            v_action_type    := pg_catalog.lower(COALESCE(v_action->>'type', ''));
            v_missing_fields := ARRAY[]::text[];
            v_block_reasons  := ARRAY[]::text[];

            IF v_action_type IN ('create_draft_purchase_order', 'create_draft_po') THEN
                BEGIN v_sup_id := NULLIF(pg_catalog.btrim(v_action->>'supplier_id'), '')::uuid;
                EXCEPTION WHEN invalid_text_representation THEN v_sup_id := NULL; END;
                BEGIN v_dst_loc := NULLIF(pg_catalog.btrim(v_action->>'destination_location_id'), '')::uuid;
                EXCEPTION WHEN invalid_text_representation THEN v_dst_loc := NULL; END;
                BEGIN v_var_id := NULLIF(pg_catalog.btrim(v_action->>'variant_id'), '')::uuid;
                EXCEPTION WHEN invalid_text_representation THEN v_var_id := NULL; END;
                BEGIN v_qty := (v_action->>'quantity_units')::integer;
                EXCEPTION WHEN OTHERS THEN v_qty := NULL; END;

                IF v_sup_id IS NULL  THEN v_missing_fields := pg_catalog.array_append(v_missing_fields, 'supplier_id'); END IF;
                IF v_dst_loc IS NULL THEN v_missing_fields := pg_catalog.array_append(v_missing_fields, 'destination_location_id'); END IF;
                IF v_var_id IS NULL  THEN v_missing_fields := pg_catalog.array_append(v_missing_fields, 'variant_id'); END IF;
                IF v_qty IS NULL OR v_qty <= 0 THEN v_missing_fields := pg_catalog.array_append(v_missing_fields, 'quantity_units'); END IF;

                IF pg_catalog.array_length(v_missing_fields, 1) IS NOT NULL THEN
                    v_incomplete_acts := v_incomplete_acts || pg_catalog.jsonb_build_array(
                        pg_catalog.jsonb_build_object('type', v_action_type, 'missing_or_invalid_fields', pg_catalog.to_jsonb(v_missing_fields))
                    );
                ELSE
                    IF auth.role() IS DISTINCT FROM 'service_role' THEN
                        IF NOT (public.is_business_owner(p_business_id) OR public.has_business_permission(p_business_id, 'purchasing.manage')) THEN
                            v_block_reasons := pg_catalog.array_append(v_block_reasons, 'permission_denied:purchasing.manage');
                        END IF;
                        IF NOT v_caller_has_profile THEN
                            v_block_reasons := pg_catalog.array_append(v_block_reasons, 'caller_profile_missing');
                        END IF;
                    END IF;

                    IF NOT EXISTS (SELECT 1 FROM public.locations l WHERE l.id = v_dst_loc AND l.business_id = p_business_id AND l.status = 'active') THEN
                        v_block_reasons := pg_catalog.array_append(v_block_reasons, 'destination_location_unavailable');
                    ELSIF auth.role() IS DISTINCT FROM 'service_role' THEN
                        BEGIN PERFORM public.require_location_access(p_business_id, v_dst_loc);
                        EXCEPTION WHEN OTHERS THEN v_block_reasons := pg_catalog.array_append(v_block_reasons, 'destination_location_access_denied'); END;
                    END IF;

                    IF NOT EXISTS (SELECT 1 FROM public.suppliers s WHERE s.id = v_sup_id AND s.business_id = p_business_id AND s.status = 'active') THEN
                        v_block_reasons := pg_catalog.array_append(v_block_reasons, 'supplier_unavailable');
                    END IF;

                    IF NOT EXISTS (
                        SELECT 1 FROM public.product_variants pv JOIN public.products p ON p.id = pv.product_id
                        WHERE pv.id = v_var_id AND p.business_id = p_business_id AND pv.status = 'active' AND p.status = 'active'
                    ) THEN
                        v_block_reasons := pg_catalog.array_append(v_block_reasons, 'variant_unavailable');
                    END IF;

                    IF pg_catalog.array_length(v_block_reasons, 1) IS NOT NULL THEN
                        v_blocked_acts := v_blocked_acts || pg_catalog.jsonb_build_array(
                            pg_catalog.jsonb_build_object('type', v_action_type, 'blocked_reasons', pg_catalog.to_jsonb(v_block_reasons))
                        );
                    END IF;
                END IF;

                v_proposed_actions := v_proposed_actions || pg_catalog.jsonb_build_array(
                    v_action || pg_catalog.jsonb_build_object(
                        'is_supported', true,
                        'is_complete', (pg_catalog.array_length(v_missing_fields, 1) IS NULL),
                        'is_executable', (pg_catalog.array_length(v_missing_fields, 1) IS NULL AND pg_catalog.array_length(v_block_reasons, 1) IS NULL),
                        'missing_or_invalid_fields', pg_catalog.to_jsonb(v_missing_fields),
                        'blocked_reasons', pg_catalog.to_jsonb(v_block_reasons)
                    )
                );

            ELSIF v_action_type = 'create_draft_transfer' THEN
                BEGIN v_src_loc := NULLIF(pg_catalog.btrim(v_action->>'source_location_id'), '')::uuid;
                EXCEPTION WHEN invalid_text_representation THEN v_src_loc := NULL; END;
                BEGIN v_dst_loc := NULLIF(pg_catalog.btrim(v_action->>'destination_location_id'), '')::uuid;
                EXCEPTION WHEN invalid_text_representation THEN v_dst_loc := NULL; END;
                BEGIN v_var_id := NULLIF(pg_catalog.btrim(v_action->>'variant_id'), '')::uuid;
                EXCEPTION WHEN invalid_text_representation THEN v_var_id := NULL; END;
                BEGIN v_qty := (v_action->>'quantity_units')::integer;
                EXCEPTION WHEN OTHERS THEN v_qty := NULL; END;

                IF v_src_loc IS NULL THEN v_missing_fields := pg_catalog.array_append(v_missing_fields, 'source_location_id'); END IF;
                IF v_dst_loc IS NULL THEN v_missing_fields := pg_catalog.array_append(v_missing_fields, 'destination_location_id'); END IF;
                IF v_src_loc IS NOT NULL AND v_dst_loc IS NOT NULL AND v_src_loc = v_dst_loc THEN
                    v_missing_fields := pg_catalog.array_append(v_missing_fields, 'distinct_locations_required');
                END IF;
                IF v_var_id IS NULL  THEN v_missing_fields := pg_catalog.array_append(v_missing_fields, 'variant_id'); END IF;
                IF v_qty IS NULL OR v_qty <= 0 THEN v_missing_fields := pg_catalog.array_append(v_missing_fields, 'quantity_units'); END IF;

                IF pg_catalog.array_length(v_missing_fields, 1) IS NOT NULL THEN
                    v_incomplete_acts := v_incomplete_acts || pg_catalog.jsonb_build_array(
                        pg_catalog.jsonb_build_object('type', v_action_type, 'missing_or_invalid_fields', pg_catalog.to_jsonb(v_missing_fields))
                    );
                ELSE
                    IF auth.role() IS DISTINCT FROM 'service_role' THEN
                        IF NOT (public.is_business_owner(p_business_id) OR public.has_business_permission(p_business_id, 'transfers.manage')) THEN
                            v_block_reasons := pg_catalog.array_append(v_block_reasons, 'permission_denied:transfers.manage');
                        END IF;
                        IF NOT v_caller_has_profile THEN
                            v_block_reasons := pg_catalog.array_append(v_block_reasons, 'caller_profile_missing');
                        END IF;
                    END IF;

                    IF NOT EXISTS (SELECT 1 FROM public.locations l WHERE l.id = v_src_loc AND l.business_id = p_business_id AND l.status = 'active') THEN
                        v_block_reasons := pg_catalog.array_append(v_block_reasons, 'source_location_unavailable');
                    ELSIF auth.role() IS DISTINCT FROM 'service_role' THEN
                        BEGIN PERFORM public.require_location_access(p_business_id, v_src_loc);
                        EXCEPTION WHEN OTHERS THEN v_block_reasons := pg_catalog.array_append(v_block_reasons, 'source_location_access_denied'); END;
                    END IF;

                    IF NOT EXISTS (SELECT 1 FROM public.locations l WHERE l.id = v_dst_loc AND l.business_id = p_business_id AND l.status = 'active') THEN
                        v_block_reasons := pg_catalog.array_append(v_block_reasons, 'destination_location_unavailable');
                    ELSIF auth.role() IS DISTINCT FROM 'service_role' THEN
                        BEGIN PERFORM public.require_location_access(p_business_id, v_dst_loc);
                        EXCEPTION WHEN OTHERS THEN v_block_reasons := pg_catalog.array_append(v_block_reasons, 'destination_location_access_denied'); END;
                    END IF;

                    IF NOT EXISTS (
                        SELECT 1 FROM public.product_variants pv JOIN public.products p ON p.id = pv.product_id
                        WHERE pv.id = v_var_id AND p.business_id = p_business_id AND pv.status = 'active' AND p.status = 'active'
                    ) THEN
                        v_block_reasons := pg_catalog.array_append(v_block_reasons, 'variant_unavailable');
                    END IF;

                    IF pg_catalog.array_length(v_block_reasons, 1) IS NOT NULL THEN
                        v_blocked_acts := v_blocked_acts || pg_catalog.jsonb_build_array(
                            pg_catalog.jsonb_build_object('type', v_action_type, 'blocked_reasons', pg_catalog.to_jsonb(v_block_reasons))
                        );
                    END IF;
                END IF;

                v_proposed_actions := v_proposed_actions || pg_catalog.jsonb_build_array(
                    v_action || pg_catalog.jsonb_build_object(
                        'is_supported', true,
                        'is_complete', (pg_catalog.array_length(v_missing_fields, 1) IS NULL),
                        'is_executable', (pg_catalog.array_length(v_missing_fields, 1) IS NULL AND pg_catalog.array_length(v_block_reasons, 1) IS NULL),
                        'missing_or_invalid_fields', pg_catalog.to_jsonb(v_missing_fields),
                        'blocked_reasons', pg_catalog.to_jsonb(v_block_reasons)
                    )
                );

            ELSIF v_action_type = 'log_audit_event' THEN
                -- Audit-only action does NOT require a public.profiles row
                v_proposed_actions := v_proposed_actions || pg_catalog.jsonb_build_array(
                    v_action || pg_catalog.jsonb_build_object('is_supported', true, 'is_complete', true, 'is_executable', true)
                );

            ELSE
                v_unsupported_acts := v_unsupported_acts || pg_catalog.jsonb_build_array(
                    pg_catalog.jsonb_build_object('type', COALESCE(v_action->>'type', ''), 'reason', 'Unsupported action in V1')
                );
                v_proposed_actions := v_proposed_actions || pg_catalog.jsonb_build_array(
                    v_action || pg_catalog.jsonb_build_object('is_supported', false, 'is_complete', false, 'is_executable', false)
                );
            END IF;
        END LOOP;
    END IF;

    v_would_execute := v_loc_allowed
                   AND v_trigger_matched
                   AND v_conditions_passed
                   AND NOT v_has_unsupported_c
                   AND NOT v_has_invalid_acts
                   AND pg_catalog.jsonb_array_length(v_unsupported_acts) = 0
                   AND pg_catalog.jsonb_array_length(v_incomplete_acts) = 0
                   AND pg_catalog.jsonb_array_length(v_blocked_acts) = 0;

    v_status := CASE
        WHEN v_has_invalid_acts
          OR pg_catalog.jsonb_array_length(v_unsupported_acts) > 0
          OR pg_catalog.jsonb_array_length(v_incomplete_acts) > 0 THEN 'blocked_unsupported_or_incomplete'
        WHEN pg_catalog.jsonb_array_length(v_blocked_acts) > 0 THEN 'blocked_authorization_or_entity'
        WHEN v_would_execute THEN 'would_execute'
        ELSE 'skipped'
    END;

    RETURN pg_catalog.jsonb_build_object(
        'dry_run', true,
        'persisted', false,
        'status', v_status,
        'would_execute', v_would_execute,
        'location_allowed', v_loc_allowed,
        'trigger_matched', v_trigger_matched,
        'trigger_reason', v_trigger_reason,
        'conditions_passed', v_conditions_passed,
        'has_unsupported_conditions', v_has_unsupported_c,
        'has_invalid_actions', v_has_invalid_acts,
        'condition_results', v_cond_results,
        'proposed_actions', v_proposed_actions,
        'unsupported_actions', v_unsupported_acts,
        'incomplete_actions', v_incomplete_acts,
        'blocked_actions', v_blocked_acts
    );
END;
$$;

-- 4d. Canonical Authoritative Execution RPC
--     Document-specific public.profiles check ONLY inside PO/transfer actions
--     (audit-only log_audit_event succeeds without a public.profiles row).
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

    -- Consistent acyclic lock order: Lock 1 (event advisory lock) -> Lock 2 (rule FOR SHARE)
    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended(p_business_id::text || ':' || v_key, 0)
    );

    SELECT * INTO v_rule
    FROM public.automation_rules
    WHERE id = p_rule_id AND business_id = p_business_id
    FOR SHARE;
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
        UPDATE public.automation_runs
        SET status = 'skipped', error_message = COALESCE(v_trigger_reason, 'Trigger location outside location_scope'), completed_at = pg_catalog.now()
        WHERE id = v_run_id;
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
        UPDATE public.automation_runs SET status = 'skipped', error_message = 'Conditions not met', completed_at = pg_catalog.now() WHERE id = v_run_id;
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

        UPDATE public.automation_runs SET status = 'succeeded', completed_at = pg_catalog.now() WHERE id = v_run_id;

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

        UPDATE public.automation_runs
        SET status = 'failed', error_code = v_err_code, error_message = v_err_msg, completed_at = pg_catalog.now()
        WHERE id = v_run_id;

        RETURN pg_catalog.jsonb_build_object(
            'run_id', v_run_id, 'status', 'failed', 'attempt_number', v_next_attempt,
            'retry_of_run_id', CASE WHEN COALESCE(p_is_retry, false) THEN p_retry_of_run_id ELSE NULL END,
            'idempotency_key', v_key, 'error_code', v_err_code, 'error_message', v_err_msg,
            'rolled_back', true, 'duplicate_delivery', false, 'persisted', true
        );
    END;
END;
$$;

-- =============================================================================
-- 5. IMMUTABLE business_id TRIGGER ON public.automation_rules
-- =============================================================================
CREATE OR REPLACE FUNCTION public.prevent_automation_rule_business_id_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    IF NEW.business_id IS DISTINCT FROM OLD.business_id THEN
        RAISE EXCEPTION 'business_id on public.automation_rules is immutable' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_automation_rules_immutable_business_id ON public.automation_rules;
CREATE TRIGGER trg_automation_rules_immutable_business_id
    BEFORE UPDATE ON public.automation_rules
    FOR EACH ROW EXECUTE FUNCTION public.prevent_automation_rule_business_id_change();

-- =============================================================================
-- 6. SEPARATE RLS POLICIES (INCLUDING EXPLICIT SERVICE-POLICY RECREATION)
-- =============================================================================
ALTER TABLE public.automation_rules     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.automation_runs      ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.automation_run_steps ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS automation_rules_select_policy ON public.automation_rules;
CREATE POLICY automation_rules_select_policy ON public.automation_rules
    FOR SELECT TO authenticated
    USING (auth.uid() IS NOT NULL AND public.check_user_business_access(business_id) AND (public.is_business_owner(business_id) OR public.has_business_permission(business_id, 'settings.manage')));

DROP POLICY IF EXISTS automation_rules_insert_policy ON public.automation_rules;
CREATE POLICY automation_rules_insert_policy ON public.automation_rules
    FOR INSERT TO authenticated
    WITH CHECK (auth.uid() IS NOT NULL AND public.check_user_business_access(business_id) AND (public.is_business_owner(business_id) OR public.has_business_permission(business_id, 'settings.manage')));

DROP POLICY IF EXISTS automation_rules_update_policy ON public.automation_rules;
CREATE POLICY automation_rules_update_policy ON public.automation_rules
    FOR UPDATE TO authenticated
    USING (auth.uid() IS NOT NULL AND public.check_user_business_access(business_id) AND (public.is_business_owner(business_id) OR public.has_business_permission(business_id, 'settings.manage')))
    WITH CHECK (auth.uid() IS NOT NULL AND public.check_user_business_access(business_id) AND (public.is_business_owner(business_id) OR public.has_business_permission(business_id, 'settings.manage')));

DROP POLICY IF EXISTS automation_rules_delete_policy ON public.automation_rules;
REVOKE DELETE ON public.automation_rules FROM PUBLIC, anon, authenticated;

DROP POLICY IF EXISTS automation_runs_select_policy ON public.automation_runs;
CREATE POLICY automation_runs_select_policy ON public.automation_runs
    FOR SELECT TO authenticated
    USING (auth.uid() IS NOT NULL AND public.check_user_business_access(business_id) AND (public.is_business_owner(business_id) OR public.has_business_permission(business_id, 'settings.manage')));

DROP POLICY IF EXISTS automation_runs_service_policy ON public.automation_runs;
CREATE POLICY automation_runs_service_policy ON public.automation_runs
    FOR ALL TO service_role USING (true) WITH CHECK (true);

REVOKE INSERT, UPDATE, DELETE ON public.automation_runs FROM PUBLIC, anon, authenticated;

DROP POLICY IF EXISTS automation_run_steps_select_policy ON public.automation_run_steps;
CREATE POLICY automation_run_steps_select_policy ON public.automation_run_steps
    FOR SELECT TO authenticated
    USING (
        auth.uid() IS NOT NULL AND EXISTS (
            SELECT 1 FROM public.automation_runs ar
            WHERE ar.id = public.automation_run_steps.automation_run_id
              AND public.check_user_business_access(ar.business_id)
              AND (public.is_business_owner(ar.business_id) OR public.has_business_permission(ar.business_id, 'settings.manage'))
        )
    );

DROP POLICY IF EXISTS automation_run_steps_service_policy ON public.automation_run_steps;
CREATE POLICY automation_run_steps_service_policy ON public.automation_run_steps
    FOR ALL TO service_role USING (true) WITH CHECK (true);

REVOKE INSERT, UPDATE, DELETE ON public.automation_run_steps FROM PUBLIC, anon, authenticated;

-- =============================================================================
-- 7. FUNCTION-BY-FUNCTION EXECUTE GRANTS
-- =============================================================================
REVOKE ALL ON FUNCTION public.check_user_business_access(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.check_user_business_access(uuid) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.evaluate_automation_condition(jsonb, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.evaluate_automation_condition(jsonb, jsonb) TO service_role;

REVOKE ALL ON FUNCTION public.test_run_automation_rule(uuid, jsonb, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.test_run_automation_rule(uuid, jsonb, jsonb) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.execute_automation_rule(uuid, uuid, jsonb, text, boolean, text, boolean, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.execute_automation_rule(uuid, uuid, jsonb, text, boolean, text, boolean, uuid) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.prevent_automation_rule_business_id_change() FROM PUBLIC, anon, authenticated;

COMMIT;
