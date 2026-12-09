-- ==============================================================================
-- THREADSTOCK 5.0 — QA TENANT ONBOARDING GUARDED REVERSAL (CORRECTED REV 2)
-- Target Container: supabase_db_threadstock (verified via host docker inspection)
-- Target Database: postgres
-- Target Business: d0000000-0000-0000-0000-000000000008 (Stage2 Stock Count QA Boutique Ltd)
-- Target Session:  d0000000-0000-0000-0000-000000000080
-- Mode: Explicit Table & Row Locks, Exact-Count Snapshot Guard, Reversal & Cleanup
-- ==============================================================================

BEGIN;

DO $$
DECLARE
  v_snap_total_count integer;
  v_snap_comm jsonb;
  v_snap_sess jsonb;
  v_actual_comm public.business_commerce_profiles%ROWTYPE;
  v_actual_sess public.onboarding_sessions%ROWTYPE;
  v_rem_comm_count integer;
  v_rem_sess_count integer;
  v_rem_id_count integer;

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
BEGIN
  -- 1. Database session confirmation
  IF current_database() != 'postgres' THEN
    RAISE EXCEPTION 'Session abort: current database is % (expected postgres)', current_database();
  END IF;

  -- 2. Verify snapshot table exists, lock it exclusively, and require exactly 2 expected entries
  IF to_regclass('public._qa_onboarding_snapshots') IS NULL THEN
    RAISE EXCEPTION 'Reversal abort: persistence table public._qa_onboarding_snapshots does not exist';
  END IF;

  LOCK TABLE public._qa_onboarding_snapshots IN ACCESS EXCLUSIVE MODE;

  SELECT count(*) INTO v_snap_total_count
  FROM public._qa_onboarding_snapshots;

  IF v_snap_total_count != 2 THEN
    RAISE EXCEPTION 'Reversal abort: snapshot table must contain exactly 2 entries (found %)', v_snap_total_count;
  END IF;

  SELECT snapshot_row INTO v_snap_comm
  FROM public._qa_onboarding_snapshots
  WHERE target_id = 'd0000000-0000-0000-0000-000000000008' AND table_name = 'business_commerce_profiles';

  SELECT snapshot_row INTO v_snap_sess
  FROM public._qa_onboarding_snapshots
  WHERE target_id = 'd0000000-0000-0000-0000-000000000080' AND table_name = 'onboarding_sessions';

  IF v_snap_comm IS NULL THEN
    RAISE EXCEPTION 'Reversal abort: missing expected snapshot entry for commerce profile (target_id d0000000-0000-0000-0000-000000000008)';
  END IF;

  IF v_snap_sess IS NULL THEN
    RAISE EXCEPTION 'Reversal abort: missing expected snapshot entry for onboarding session (target_id d0000000-0000-0000-0000-000000000080)';
  END IF;

  -- 3. Lock actual rows FOR UPDATE and verify existence
  SELECT * INTO v_actual_comm
  FROM public.business_commerce_profiles
  WHERE business_id = 'd0000000-0000-0000-0000-000000000008'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Reversal abort: target commerce profile row d0000000-0000-0000-0000-000000000008 not found';
  END IF;

  SELECT * INTO v_actual_sess
  FROM public.onboarding_sessions
  WHERE id = 'd0000000-0000-0000-0000-000000000080'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Reversal abort: target onboarding session row d0000000-0000-0000-0000-000000000080 not found';
  END IF;

  -- 4. Compare actual locked rows against persisted snapshots (abort on ANY difference)
  IF to_jsonb(v_actual_comm) IS DISTINCT FROM v_snap_comm THEN
    RAISE EXCEPTION 'Reversal abort: actual commerce profile row does not match persisted snapshot (actual: %, snapshot: %)',
      to_jsonb(v_actual_comm), v_snap_comm;
  END IF;

  IF to_jsonb(v_actual_sess) IS DISTINCT FROM v_snap_sess THEN
    RAISE EXCEPTION 'Reversal abort: actual onboarding session row does not match persisted snapshot (actual: %, snapshot: %)',
      to_jsonb(v_actual_sess), v_snap_sess;
  END IF;

  -- 5. Capture BEFORE null-safe fingerprints and row counts for protected probe scopes
  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_qa_bal_count, v_b_qa_bal_hash
  FROM (SELECT * FROM public.inventory_balances WHERE business_id = 'd0000000-0000-0000-0000-000000000008' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_qa_led_count, v_b_qa_led_hash
  FROM (SELECT * FROM public.inventory_ledger WHERE business_id = 'd0000000-0000-0000-0000-000000000008' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_qa_sc_count, v_b_qa_sc_hash
  FROM (SELECT * FROM public.stock_counts WHERE business_id = 'd0000000-0000-0000-0000-000000000008' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_qa_scl_count, v_b_qa_scl_hash
  FROM (SELECT * FROM public.stock_count_lines WHERE business_id = 'd0000000-0000-0000-0000-000000000008' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_pilot_bal_count, v_b_pilot_bal_hash
  FROM (SELECT * FROM public.inventory_balances WHERE business_id = '11111111-1111-1111-1111-111111111111' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_pilot_led_count, v_b_pilot_led_hash
  FROM (SELECT * FROM public.inventory_ledger WHERE business_id = '11111111-1111-1111-1111-111111111111' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_pilot_trf_count, v_b_pilot_trf_hash
  FROM (SELECT * FROM public.stock_transfers WHERE business_id = '11111111-1111-1111-1111-111111111111' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_hist_sc_count, v_b_hist_sc_hash
  FROM (SELECT * FROM public.stock_counts WHERE business_id = '88889999-aaaa-bbbb-cccc-179198600006' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_hist_scl_count, v_b_hist_scl_hash
  FROM (SELECT * FROM public.stock_count_lines WHERE business_id = '88889999-aaaa-bbbb-cccc-179198600006' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_hist_bal_count, v_b_hist_bal_hash
  FROM (SELECT * FROM public.inventory_balances WHERE business_id = '88889999-aaaa-bbbb-cccc-179198600006' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_hist_led_count, v_b_hist_led_hash
  FROM (SELECT * FROM public.inventory_ledger WHERE business_id = '88889999-aaaa-bbbb-cccc-179198600006' ORDER BY id) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_hist_prod_count, v_b_hist_prod_hash
  FROM (
    SELECT * FROM public.products
    WHERE name LIKE '%eded8c18%' OR name LIKE '%7781abac%'
    ORDER BY id
  ) t;

  SELECT count(*), coalesce(md5(string_agg(to_jsonb(t)::text, ';' ORDER BY t.id)), '<EMPTY>')
  INTO v_b_hist_var_count, v_b_hist_var_hash
  FROM (
    SELECT pv.* FROM public.product_variants pv
    JOIN public.products p ON p.id = pv.product_id
    WHERE p.name LIKE '%eded8c18%' OR p.name LIKE '%7781abac%'
    ORDER BY pv.id
  ) t;

  -- 6. Delete strictly by exact IDs and drop snapshot table
  DELETE FROM public.onboarding_sessions
  WHERE id = 'd0000000-0000-0000-0000-000000000080'
    AND business_id = 'd0000000-0000-0000-0000-000000000008';

  DELETE FROM public.business_commerce_profiles
  WHERE business_id = 'd0000000-0000-0000-0000-000000000008';

  DROP TABLE public._qa_onboarding_snapshots;

  -- 7. Post-deletion assertion: verify empty baseline restored
  SELECT count(*) INTO v_rem_comm_count
  FROM public.business_commerce_profiles
  WHERE business_id = 'd0000000-0000-0000-0000-000000000008';

  SELECT count(*) INTO v_rem_sess_count
  FROM public.onboarding_sessions
  WHERE business_id = 'd0000000-0000-0000-0000-000000000008';

  SELECT count(*) INTO v_rem_id_count
  FROM public.onboarding_sessions
  WHERE id = 'd0000000-0000-0000-0000-000000000080';

  IF v_rem_comm_count != 0 OR v_rem_sess_count != 0 OR v_rem_id_count != 0 THEN
    RAISE EXCEPTION 'Reversal abort: non-zero rows remain after deletion (comm: %, sess: %, target_id: %)',
      v_rem_comm_count, v_rem_sess_count, v_rem_id_count;
  END IF;

  -- 8. Capture AFTER null-safe fingerprints and row counts for protected probe scopes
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

  -- 9. Assertions: ABORT on ANY drift before COMMIT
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

  RAISE NOTICE 'SUCCESS: Reversal completed cleanly; empty baseline verified with zero protected-scope drift.';
END $$;

COMMIT;
