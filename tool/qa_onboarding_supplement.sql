-- ==============================================================================
-- THREADSTOCK 5.0 — QA TENANT ONBOARDING INSERT-ONLY SUPPLEMENT (CORRECTED REV 2)
-- Target Container: supabase_db_threadstock (verified via host docker inspection)
-- Target Database: postgres
-- Target Business: d0000000-0000-0000-0000-000000000008 (Stage2 Stock Count QA Boutique Ltd)
-- Target Owner:    b5859677-b28c-4154-8f10-444b2232770c (owner@pilot.local)
-- Target Session:  d0000000-0000-0000-0000-000000000080
-- Mode: Strictly Insert-Only, Fail-Closed Preconditions, Dual Fingerprinting
-- ==============================================================================

BEGIN;

-- ------------------------------------------------------------------------------
-- 1. Precondition: Abort if public._qa_onboarding_snapshots already exists
-- ------------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regclass('public._qa_onboarding_snapshots') IS NOT NULL THEN
    RAISE EXCEPTION 'Abort: public._qa_onboarding_snapshots already exists';
  END IF;
END $$;

-- ------------------------------------------------------------------------------
-- 2. Create administrator-only snapshot persistence table (without IF NOT EXISTS)
-- ------------------------------------------------------------------------------
CREATE TABLE public._qa_onboarding_snapshots (
  target_id uuid PRIMARY KEY,
  table_name text NOT NULL,
  snapshot_row jsonb NOT NULL,
  persisted_at timestamptz NOT NULL DEFAULT now()
);

-- Explicitly revoke access from PUBLIC, anon and authenticated; enable RLS with zero client policies
REVOKE ALL ON TABLE public._qa_onboarding_snapshots FROM PUBLIC, anon, authenticated;
ALTER TABLE public._qa_onboarding_snapshots ENABLE ROW LEVEL SECURITY;

-- ------------------------------------------------------------------------------
-- 3. Invariants, Insert-Only Mutation & Full-Row Fingerprinting
-- ------------------------------------------------------------------------------
DO $$
DECLARE
  v_owner_user_id uuid;
  v_comm_count integer;
  v_sess_count integer;
  v_target_sess_exists integer;

  -- Fingerprints & row counts (before / after) using full-row deterministic JSON serialization
  v_b_qa_bal_count integer;    v_b_qa_bal_hash text;
  v_b_qa_led_count integer;    v_b_qa_led_hash text;
  v_b_qa_sc_count integer;     v_b_qa_sc_hash text;
  v_b_qa_scl_count integer;    v_b_qa_scl_hash text;

  v_b_pilot_bal_count integer; v_b_pilot_bal_hash text;
  v_b_pilot_led_count integer; v_b_pilot_led_hash text;
  v_b_pilot_trf_count integer; v_b_pilot_trf_hash text;

  v_b_hist_sc_count integer;   v_b_hist_sc_hash text;
  v_b_hist_scl_count integer;  v_b_hist_scl_hash text;
  v_b_hist_bal_count integer;  v_b_hist_bal_hash text;
  v_b_hist_led_count integer;  v_b_hist_led_hash text;

  v_b_hist_prod_count integer; v_b_hist_prod_hash text;
  v_b_hist_var_count integer;  v_b_hist_var_hash text;

  v_a_qa_bal_count integer;    v_a_qa_bal_hash text;
  v_a_qa_led_count integer;    v_a_qa_led_hash text;
  v_a_qa_sc_count integer;     v_a_qa_sc_hash text;
  v_a_qa_scl_count integer;    v_a_qa_scl_hash text;

  v_a_pilot_bal_count integer; v_a_pilot_bal_hash text;
  v_a_pilot_led_count integer; v_a_pilot_led_hash text;
  v_a_pilot_trf_count integer; v_a_pilot_trf_hash text;

  v_a_hist_sc_count integer;   v_a_hist_sc_hash text;
  v_a_hist_scl_count integer;  v_a_hist_scl_hash text;
  v_a_hist_bal_count integer;  v_a_hist_bal_hash text;
  v_a_hist_led_count integer;  v_a_hist_led_hash text;

  v_a_hist_prod_count integer; v_a_hist_prod_hash text;
  v_a_hist_var_count integer;  v_a_hist_var_hash text;

  v_inserted_comm public.business_commerce_profiles%ROWTYPE;
  v_inserted_sess public.onboarding_sessions%ROWTYPE;
BEGIN
  -- Database session confirmation (database guard, distinct from container verification)
  IF current_database() != 'postgres' THEN
    RAISE EXCEPTION 'Session abort: current database is % (expected postgres)', current_database();
  END IF;

  -- Verify active Owner relationship for QA business
  SELECT m.user_id INTO v_owner_user_id
  FROM public.memberships m
  JOIN public.team_members tm ON tm.business_id = m.business_id AND tm.user_id = m.user_id
  JOIN public.roles r ON r.id = tm.role_id
  WHERE m.business_id = 'd0000000-0000-0000-0000-000000000008'
    AND m.user_id = 'b5859677-b28c-4154-8f10-444b2232770c'
    AND m.status = 'active'
    AND r.name = 'Owner';

  IF v_owner_user_id IS NULL THEN
    RAISE EXCEPTION 'Abort: Active owner relationship b5859677-b28c-4154-8f10-444b2232770c for QA business d0000000-0000-0000-0000-000000000008 not found';
  END IF;

  -- Preconditions: Abort if Commerce profile or onboarding session already exists for QA business
  SELECT count(*) INTO v_comm_count
  FROM public.business_commerce_profiles
  WHERE business_id = 'd0000000-0000-0000-0000-000000000008';
  IF v_comm_count > 0 THEN
    RAISE EXCEPTION 'Abort: Commerce profile already exists for business d0000000-0000-0000-0000-000000000008 (count: %)', v_comm_count;
  END IF;

  SELECT count(*) INTO v_sess_count
  FROM public.onboarding_sessions
  WHERE business_id = 'd0000000-0000-0000-0000-000000000008';
  IF v_sess_count > 0 THEN
    RAISE EXCEPTION 'Abort: Onboarding session already exists for business d0000000-0000-0000-0000-000000000008 (count: %)', v_sess_count;
  END IF;

  -- Precondition: Abort if proposed session UUID exists anywhere
  SELECT count(*) INTO v_target_sess_exists
  FROM public.onboarding_sessions
  WHERE id = 'd0000000-0000-0000-0000-000000000080';
  IF v_target_sess_exists > 0 THEN
    RAISE EXCEPTION 'Abort: Proposed session ID d0000000-0000-0000-0000-000000000080 already exists globally';
  END IF;

  -- Capture BEFORE null-safe fingerprints and row counts using full-row deterministic JSON serialization
  -- Scope 1: QA Balances
  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_qa_bal_count, v_b_qa_bal_hash
  FROM (SELECT * FROM public.inventory_balances WHERE business_id = 'd0000000-0000-0000-0000-000000000008' ORDER BY id) t;

  -- Scope 2: QA Ledger
  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_qa_led_count, v_b_qa_led_hash
  FROM (SELECT * FROM public.inventory_ledger WHERE business_id = 'd0000000-0000-0000-0000-000000000008' ORDER BY id) t;

  -- Scope 3: QA Stock Counts
  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_qa_sc_count, v_b_qa_sc_hash
  FROM (SELECT * FROM public.stock_counts WHERE business_id = 'd0000000-0000-0000-0000-000000000008' ORDER BY id) t;

  -- Scope 4: QA Stock Count Lines
  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_qa_scl_count, v_b_qa_scl_hash
  FROM (SELECT * FROM public.stock_count_lines WHERE business_id = 'd0000000-0000-0000-0000-000000000008' ORDER BY id) t;

  -- Scope 5: Pilot Balances (11111111-1111-1111-1111-111111111111)
  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_pilot_bal_count, v_b_pilot_bal_hash
  FROM (SELECT * FROM public.inventory_balances WHERE business_id = '11111111-1111-1111-1111-111111111111' ORDER BY id) t;

  -- Scope 6: Pilot Ledger (11111111-1111-1111-1111-111111111111)
  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_pilot_led_count, v_b_pilot_led_hash
  FROM (SELECT * FROM public.inventory_ledger WHERE business_id = '11111111-1111-1111-1111-111111111111' ORDER BY id) t;

  -- Scope 7: Pilot Transfers (11111111-1111-1111-1111-111111111111)
  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_pilot_trf_count, v_b_pilot_trf_hash
  FROM (SELECT * FROM public.stock_transfers WHERE business_id = '11111111-1111-1111-1111-111111111111' ORDER BY id) t;

  -- Scope 8: Historical Stock Counts Scope (88889999-aaaa-bbbb-cccc-179198600006)
  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_hist_sc_count, v_b_hist_sc_hash
  FROM (SELECT * FROM public.stock_counts WHERE business_id = '88889999-aaaa-bbbb-cccc-179198600006' ORDER BY id) t;

  -- Scope 9: Historical Stock Count Lines Scope (88889999-aaaa-bbbb-cccc-179198600006)
  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_hist_scl_count, v_b_hist_scl_hash
  FROM (SELECT * FROM public.stock_count_lines WHERE business_id = '88889999-aaaa-bbbb-cccc-179198600006' ORDER BY id) t;

  -- Scope 10: Historical Inventory Balances Scope (88889999-aaaa-bbbb-cccc-179198600006)
  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_hist_bal_count, v_b_hist_bal_hash
  FROM (SELECT * FROM public.inventory_balances WHERE business_id = '88889999-aaaa-bbbb-cccc-179198600006' ORDER BY id) t;

  -- Scope 11: Historical Inventory Ledger Scope (88889999-aaaa-bbbb-cccc-179198600006)
  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_hist_led_count, v_b_hist_led_hash
  FROM (SELECT * FROM public.inventory_ledger WHERE business_id = '88889999-aaaa-bbbb-cccc-179198600006' ORDER BY id) t;

  -- Scope 12: Retained Historical Products Fixtures (eded8c18 & 7781abac)
  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_hist_prod_count, v_b_hist_prod_hash
  FROM (
    SELECT * FROM public.products
    WHERE name LIKE '%eded8c18%' OR name LIKE '%7781abac%'
    ORDER BY id
  ) t;

  -- Scope 13: Retained Historical Product Variants Fixtures (eded8c18 & 7781abac)
  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_hist_var_count, v_b_hist_var_hash
  FROM (
    SELECT pv.* FROM public.product_variants pv
    JOIN public.products p ON p.id = pv.product_id
    WHERE p.name LIKE '%eded8c18%' OR p.name LIKE '%7781abac%'
    ORDER BY pv.id
  ) t;

  -- Insert Commerce profile (plain INSERT, strictly NO ON CONFLICT DO UPDATE)
  INSERT INTO public.business_commerce_profiles (
    business_id,
    sales_channels,
    preferred_payment_terms,
    tax_system,
    gst_registered,
    gstin
  ) VALUES (
    'd0000000-0000-0000-0000-000000000008',
    ARRAY['Boutique Store'::text],
    'Immediate / Point of Sale',
    'VAT',
    false,
    NULL
  )
  RETURNING * INTO v_inserted_comm;

  -- Insert Onboarding session (plain INSERT, strictly NO ON CONFLICT DO UPDATE)
  INSERT INTO public.onboarding_sessions (
    id,
    business_id,
    user_id,
    current_step,
    status,
    completed_at,
    inventory_start_method,
    team_setup_status,
    team_setup_completed_at
  ) VALUES (
    'd0000000-0000-0000-0000-000000000080',
    'd0000000-0000-0000-0000-000000000008',
    'b5859677-b28c-4154-8f10-444b2232770c',
    6,
    'complete',
    now(),
    'manual',
    'skipped',
    now()
  )
  RETURNING * INTO v_inserted_sess;

  -- Persist the complete inserted-row snapshots into administrator-only snapshot table
  INSERT INTO public._qa_onboarding_snapshots (target_id, table_name, snapshot_row)
  VALUES 
    (v_inserted_comm.business_id, 'business_commerce_profiles', to_jsonb(v_inserted_comm)),
    (v_inserted_sess.id, 'onboarding_sessions', to_jsonb(v_inserted_sess));

  -- Capture AFTER null-safe fingerprints and row counts using full-row deterministic JSON serialization
  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_a_qa_bal_count, v_a_qa_bal_hash
  FROM (SELECT * FROM public.inventory_balances WHERE business_id = 'd0000000-0000-0000-0000-000000000008' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_a_qa_led_count, v_a_qa_led_hash
  FROM (SELECT * FROM public.inventory_ledger WHERE business_id = 'd0000000-0000-0000-0000-000000000008' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_a_qa_sc_count, v_a_qa_sc_hash
  FROM (SELECT * FROM public.stock_counts WHERE business_id = 'd0000000-0000-0000-0000-000000000008' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_a_qa_scl_count, v_a_qa_scl_hash
  FROM (SELECT * FROM public.stock_count_lines WHERE business_id = 'd0000000-0000-0000-0000-000000000008' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_a_pilot_bal_count, v_a_pilot_bal_hash
  FROM (SELECT * FROM public.inventory_balances WHERE business_id = '11111111-1111-1111-1111-111111111111' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_a_pilot_led_count, v_a_pilot_led_hash
  FROM (SELECT * FROM public.inventory_ledger WHERE business_id = '11111111-1111-1111-1111-111111111111' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_a_pilot_trf_count, v_a_pilot_trf_hash
  FROM (SELECT * FROM public.stock_transfers WHERE business_id = '11111111-1111-1111-1111-111111111111' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_a_hist_sc_count, v_a_hist_sc_hash
  FROM (SELECT * FROM public.stock_counts WHERE business_id = '88889999-aaaa-bbbb-cccc-179198600006' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_a_hist_scl_count, v_a_hist_scl_hash
  FROM (SELECT * FROM public.stock_count_lines WHERE business_id = '88889999-aaaa-bbbb-cccc-179198600006' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_a_hist_bal_count, v_a_hist_bal_hash
  FROM (SELECT * FROM public.inventory_balances WHERE business_id = '88889999-aaaa-bbbb-cccc-179198600006' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_a_hist_led_count, v_a_hist_led_hash
  FROM (SELECT * FROM public.inventory_ledger WHERE business_id = '88889999-aaaa-bbbb-cccc-179198600006' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_a_hist_prod_count, v_a_hist_prod_hash
  FROM (
    SELECT * FROM public.products
    WHERE name LIKE '%eded8c18%' OR name LIKE '%7781abac%'
    ORDER BY id
  ) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_a_hist_var_count, v_a_hist_var_hash
  FROM (
    SELECT pv.* FROM public.product_variants pv
    JOIN public.products p ON p.id = pv.product_id
    WHERE p.name LIKE '%eded8c18%' OR p.name LIKE '%7781abac%'
    ORDER BY pv.id
  ) t;

  -- Assertions: ABORT on ANY drift before COMMIT
  IF v_b_qa_bal_count != v_a_qa_bal_count OR v_b_qa_bal_hash != v_a_qa_bal_hash THEN
    RAISE EXCEPTION 'Abort: QA inventory balances mutated (% -> %, % -> %)', v_b_qa_bal_count, v_a_qa_bal_count, v_b_qa_bal_hash, v_a_qa_bal_hash;
  END IF;

  IF v_b_qa_led_count != v_a_qa_led_count OR v_b_qa_led_hash != v_a_qa_led_hash THEN
    RAISE EXCEPTION 'Abort: QA inventory ledger mutated (% -> %, % -> %)', v_b_qa_led_count, v_a_qa_led_count, v_b_qa_led_hash, v_a_qa_led_hash;
  END IF;

  IF v_b_qa_sc_count != v_a_qa_sc_count OR v_b_qa_sc_hash != v_a_qa_sc_hash THEN
    RAISE EXCEPTION 'Abort: QA stock counts mutated (% -> %, % -> %)', v_b_qa_sc_count, v_a_qa_sc_count, v_b_qa_sc_hash, v_a_qa_sc_hash;
  END IF;

  IF v_b_qa_scl_count != v_a_qa_scl_count OR v_b_qa_scl_hash != v_a_qa_scl_hash THEN
    RAISE EXCEPTION 'Abort: QA stock count lines mutated (% -> %, % -> %)', v_b_qa_scl_count, v_a_qa_scl_count, v_b_qa_scl_hash, v_a_qa_scl_hash;
  END IF;

  IF v_b_pilot_bal_count != v_a_pilot_bal_count OR v_b_pilot_bal_hash != v_a_pilot_bal_hash THEN
    RAISE EXCEPTION 'Abort: Pilot inventory balances mutated (% -> %, % -> %)', v_b_pilot_bal_count, v_a_pilot_bal_count, v_b_pilot_bal_hash, v_a_pilot_bal_hash;
  END IF;

  IF v_b_pilot_led_count != v_a_pilot_led_count OR v_b_pilot_led_hash != v_a_pilot_led_hash THEN
    RAISE EXCEPTION 'Abort: Pilot inventory ledger mutated (% -> %, % -> %)', v_b_pilot_led_count, v_a_pilot_led_count, v_b_pilot_led_hash, v_a_pilot_led_hash;
  END IF;

  IF v_b_pilot_trf_count != v_a_pilot_trf_count OR v_b_pilot_trf_hash != v_a_pilot_trf_hash THEN
    RAISE EXCEPTION 'Abort: Pilot transfers mutated (% -> %, % -> %)', v_b_pilot_trf_count, v_a_pilot_trf_count, v_b_pilot_trf_hash, v_a_pilot_trf_hash;
  END IF;

  IF v_b_hist_sc_count != v_a_hist_sc_count OR v_b_hist_sc_hash != v_a_hist_sc_hash THEN
    RAISE EXCEPTION 'Abort: Historical stock counts mutated (% -> %, % -> %)', v_b_hist_sc_count, v_a_hist_sc_count, v_b_hist_sc_hash, v_a_hist_sc_hash;
  END IF;

  IF v_b_hist_scl_count != v_a_hist_scl_count OR v_b_hist_scl_hash != v_a_hist_scl_hash THEN
    RAISE EXCEPTION 'Abort: Historical stock count lines mutated (% -> %, % -> %)', v_b_hist_scl_count, v_a_hist_scl_count, v_b_hist_scl_hash, v_a_hist_scl_hash;
  END IF;

  IF v_b_hist_bal_count != v_a_hist_bal_count OR v_b_hist_bal_hash != v_a_hist_bal_hash THEN
    RAISE EXCEPTION 'Abort: Historical inventory balances mutated (% -> %, % -> %)', v_b_hist_bal_count, v_a_hist_bal_count, v_b_hist_bal_hash, v_a_hist_bal_hash;
  END IF;

  IF v_b_hist_led_count != v_a_hist_led_count OR v_b_hist_led_hash != v_a_hist_led_hash THEN
    RAISE EXCEPTION 'Abort: Historical inventory ledger mutated (% -> %, % -> %)', v_b_hist_led_count, v_a_hist_led_count, v_b_hist_led_hash, v_a_hist_led_hash;
  END IF;

  IF v_b_hist_prod_count != v_a_hist_prod_count OR v_b_hist_prod_hash != v_a_hist_prod_hash THEN
    RAISE EXCEPTION 'Abort: Historical products mutated (% -> %, % -> %)', v_b_hist_prod_count, v_a_hist_prod_count, v_b_hist_prod_hash, v_a_hist_prod_hash;
  END IF;

  IF v_b_hist_var_count != v_a_hist_var_count OR v_b_hist_var_hash != v_a_hist_var_hash THEN
    RAISE EXCEPTION 'Abort: Historical product variants mutated (% -> %, % -> %)', v_b_hist_var_count, v_a_hist_var_count, v_b_hist_var_hash, v_a_hist_var_hash;
  END IF;

  RAISE NOTICE 'SUCCESS: All invariants, row counts, and full-row JSON fingerprints verified without drift.';
  RAISE NOTICE 'PERSISTED SNAPSHOT COMMERCE: %', to_jsonb(v_inserted_comm);
  RAISE NOTICE 'PERSISTED SNAPSHOT SESSION:  %', to_jsonb(v_inserted_sess);
END $$;

COMMIT;
