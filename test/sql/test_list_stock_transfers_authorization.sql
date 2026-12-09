-- ============================================================================
-- Regression Test Suite: test_list_stock_transfers_authorization.sql
-- Module: Stock Transfers Stage 1 Authorization Remediation
-- Status: PREPARED FOR EXECUTION AFTER MIGRATION APPROVAL & DEPLOYMENT
--         (DO NOT EXECUTE UNDER PRESENT READ-ONLY AUTHORIZATION)
-- Execution Mode:
--   - TRANSACTIONAL TEST SUITE WITH TEMPORARY TABLE DDL/DML AND ROLLBACK.
--   - No persistent business-data or schema writes; every test block terminates in ROLLBACK.
--   - Uses in-memory TEMPORARY TABLE _expected_transfers (ON COMMIT DROP) for Test H.
--   - Fail-assert logic ensures unexpected success raises a hard exception.
--   - Clean transaction-local isolation for JWT settings prevents claim leakage.
-- ============================================================================

\set ON_ERROR_STOP on

-- ============================================================================
-- TEST A: Authorized Business Owner (owner@pilot.local)
-- Expected: SUCCESS with exactly 19 transfer records matching direct table count
-- ============================================================================
\echo '===================================================================='
\echo 'TEST A: Authorized Business Owner (owner@pilot.local)'
\echo 'Expected: SUCCESS with exactly 19 transfer records'
\echo '===================================================================='
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'b5859677-b28c-4154-8f10-444b2232770c', true);
SELECT set_config('request.jwt.claims', '{"sub":"b5859677-b28c-4154-8f10-444b2232770c","role":"authenticated"}', true);

DO $$
DECLARE
    v_count bigint;
    v_direct_count bigint;
BEGIN
    SELECT count(*) INTO v_count
    FROM public.list_stock_transfers('11111111-1111-1111-1111-111111111111');

    SELECT count(*) INTO v_direct_count
    FROM public.stock_transfers
    WHERE business_id = '11111111-1111-1111-1111-111111111111';

    IF v_count IS DISTINCT FROM 19 THEN
        RAISE EXCEPTION 'TEST A FAILED: Expected 19 transfers, got %', v_count;
    END IF;

    IF v_count IS DISTINCT FROM v_direct_count THEN
        RAISE EXCEPTION 'TEST A FAILED: RPC count (%) does not match direct table count (%)', v_count, v_direct_count;
    END IF;

    RAISE NOTICE 'TEST A PASSED: Authorized owner received % transfers matching direct table query', v_count;
END $$;
ROLLBACK;


-- ============================================================================
-- TEST B: Unauthorized Rival Tenant (rival@pilot.local)
-- Expected: DENIED with SQLSTATE 42501 (insufficient_privilege)
-- Note: PREPARED FOR POST-FIX EXECUTION (fails on vulnerable definer routine)
-- ============================================================================
\echo '===================================================================='
\echo 'TEST B: Unauthorized Rival Tenant (rival@pilot.local)'
\echo 'Expected: DENIED with SQLSTATE 42501 (insufficient_privilege)'
\echo '===================================================================='
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '331e8d2b-d28f-4e3f-a9d9-07900fc4f97c', true);
SELECT set_config('request.jwt.claims', '{"sub":"331e8d2b-d28f-4e3f-a9d9-07900fc4f97c","role":"authenticated"}', true);

DO $$
DECLARE
    v_denied_with_42501 boolean := false;
BEGIN
    BEGIN
        PERFORM * FROM public.list_stock_transfers('11111111-1111-1111-1111-111111111111');
        RAISE EXCEPTION 'TEST B FAILED: Rival user was NOT denied! RPC unexpectedly succeeded.';
    EXCEPTION
        WHEN SQLSTATE '42501' THEN
            v_denied_with_42501 := true;
    END;

    IF v_denied_with_42501 IS NOT TRUE THEN
        RAISE EXCEPTION 'TEST B FAILED: Expected SQLSTATE 42501 was not raised.';
    END IF;

    RAISE NOTICE 'TEST B PASSED: Unauthorized rival correctly rejected with SQLSTATE 42501';
END $$;
ROLLBACK;


-- ============================================================================
-- TEST C: Same-Business Member Lacking Permission (cashier@pilot.local)
-- Expected: DENIED with SQLSTATE 42501 (insufficient_privilege)
-- Note: PREPARED FOR POST-FIX EXECUTION (fails on vulnerable definer routine)
-- ============================================================================
\echo '===================================================================='
\echo 'TEST C: Same-Business Member Lacking Permission (cashier@pilot.local)'
\echo 'Expected: DENIED with SQLSTATE 42501 (insufficient_privilege)'
\echo '===================================================================='
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '2983b54b-ef61-47b5-929d-a24d78cec5fa', true);
SELECT set_config('request.jwt.claims', '{"sub":"2983b54b-ef61-47b5-929d-a24d78cec5fa","role":"authenticated"}', true);

DO $$
DECLARE
    v_denied_with_42501 boolean := false;
BEGIN
    BEGIN
        PERFORM * FROM public.list_stock_transfers('11111111-1111-1111-1111-111111111111');
        RAISE EXCEPTION 'TEST C FAILED: Cashier without transfers.view was NOT denied! RPC unexpectedly succeeded.';
    EXCEPTION
        WHEN SQLSTATE '42501' THEN
            v_denied_with_42501 := true;
    END;

    IF v_denied_with_42501 IS NOT TRUE THEN
        RAISE EXCEPTION 'TEST C FAILED: Expected SQLSTATE 42501 was not raised.';
    END IF;

    RAISE NOTICE 'TEST C PASSED: Cashier lacking permission correctly rejected with SQLSTATE 42501';
END $$;
ROLLBACK;


-- ============================================================================
-- TEST D: Anonymous / Unauthenticated Client (anon role, no JWT)
-- Expected: DENIED with SQLSTATE 42501 (insufficient_privilege)
-- Note: PREPARED FOR POST-FIX EXECUTION (fails on vulnerable definer routine)
-- ============================================================================
\echo '===================================================================='
\echo 'TEST D: Anonymous / Unauthenticated Client (anon role, no JWT)'
\echo 'Expected: DENIED with SQLSTATE 42501'
\echo '===================================================================='
BEGIN;
SET LOCAL ROLE anon;
-- Explicitly clear claims transaction-locally to prevent session inheritance
SELECT set_config('request.jwt.claim.sub', '', true);
SELECT set_config('request.jwt.claims', '{}', true);

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p
        JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'list_stock_transfers'
    ) THEN
        RAISE EXCEPTION 'TEST D FAILED: Routine public.list_stock_transfers does not exist in catalog.';
    END IF;
END $$;

DO $$
DECLARE
    v_denied_with_42501 boolean := false;
BEGIN
    BEGIN
        PERFORM * FROM public.list_stock_transfers('11111111-1111-1111-1111-111111111111');
        RAISE EXCEPTION 'TEST D FAILED: Anonymous caller was NOT denied! RPC unexpectedly succeeded.';
    EXCEPTION
        WHEN SQLSTATE '42501' THEN
            v_denied_with_42501 := true;
    END;

    IF v_denied_with_42501 IS NOT TRUE THEN
        RAISE EXCEPTION 'TEST D FAILED: Expected SQLSTATE 42501 was not raised for anonymous caller.';
    END IF;

    RAISE NOTICE 'TEST D PASSED: Anonymous caller correctly rejected with SQLSTATE 42501';
END $$;
ROLLBACK;


-- ============================================================================
-- TEST E: NULL Business ID Parameter
-- Expected: DENIED with SQLSTATE 42501
-- Note: PREPARED FOR POST-FIX EXECUTION (pre-fix definer returned 0 rows without failing)
-- ============================================================================
\echo '===================================================================='
\echo 'TEST E: NULL Business ID Parameter'
\echo 'Expected: DENIED with SQLSTATE 42501'
\echo '===================================================================='
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'b5859677-b28c-4154-8f10-444b2232770c', true);
SELECT set_config('request.jwt.claims', '{"sub":"b5859677-b28c-4154-8f10-444b2232770c","role":"authenticated"}', true);

DO $$
DECLARE
    v_denied_with_42501 boolean := false;
BEGIN
    BEGIN
        PERFORM * FROM public.list_stock_transfers(NULL);
        RAISE EXCEPTION 'TEST E FAILED: NULL business ID was NOT denied! RPC unexpectedly succeeded.';
    EXCEPTION
        WHEN SQLSTATE '42501' THEN
            v_denied_with_42501 := true;
    END;

    IF v_denied_with_42501 IS NOT TRUE THEN
        RAISE EXCEPTION 'TEST E FAILED: Expected SQLSTATE 42501 was not raised for NULL business ID.';
    END IF;

    RAISE NOTICE 'TEST E PASSED: NULL business ID correctly rejected with SQLSTATE 42501';
END $$;
ROLLBACK;


-- ============================================================================
-- TEST F: Non-Existent Business ID
-- Expected: DENIED with SQLSTATE 42501
-- Note: PREPARED FOR POST-FIX EXECUTION
-- ============================================================================
\echo '===================================================================='
\echo 'TEST F: Non-Existent Business ID'
\echo 'Expected: DENIED with SQLSTATE 42501'
\echo '===================================================================='
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'b5859677-b28c-4154-8f10-444b2232770c', true);
SELECT set_config('request.jwt.claims', '{"sub":"b5859677-b28c-4154-8f10-444b2232770c","role":"authenticated"}', true);

DO $$
DECLARE
    v_denied_with_42501 boolean := false;
BEGIN
    BEGIN
        PERFORM * FROM public.list_stock_transfers('00000000-0000-0000-0000-000000000000'::uuid);
        RAISE EXCEPTION 'TEST F FAILED: Non-existent business ID was NOT denied! RPC unexpectedly succeeded.';
    EXCEPTION
        WHEN SQLSTATE '42501' THEN
            v_denied_with_42501 := true;
    END;

    IF v_denied_with_42501 IS NOT TRUE THEN
        RAISE EXCEPTION 'TEST F FAILED: Expected SQLSTATE 42501 was not raised for non-existent business ID.';
    END IF;

    RAISE NOTICE 'TEST F PASSED: Non-existent business ID correctly rejected with SQLSTATE 42501';
END $$;
ROLLBACK;


-- ============================================================================
-- TEST G: Authorized True-Empty Business
-- Expected: SUCCESS with 0 rows (NOT an error)
-- ============================================================================
\echo '===================================================================='
\echo 'TEST G: Authorized True-Empty Business'
\echo 'Expected: SUCCESS with 0 rows (NOT an error)'
\echo '===================================================================='
BEGIN;
SET LOCAL ROLE authenticated;
-- Rival owner querying their own business 99999999-... (which has zero transfers)
SELECT set_config('request.jwt.claim.sub', '331e8d2b-d28f-4e3f-a9d9-07900fc4f97c', true);
SELECT set_config('request.jwt.claims', '{"sub":"331e8d2b-d28f-4e3f-a9d9-07900fc4f97c","role":"authenticated"}', true);

DO $$
DECLARE
    v_count bigint;
BEGIN
    SELECT count(*) INTO v_count
    FROM public.list_stock_transfers('99999999-9999-9999-9999-999999999999');

    IF v_count IS DISTINCT FROM 0 THEN
        RAISE EXCEPTION 'TEST G FAILED: Expected 0 transfers for true-empty business, got %', v_count;
    END IF;

    RAISE NOTICE 'TEST G PASSED: Authorized true-empty business returns 0 rows cleanly';
END $$;
ROLLBACK;


-- ============================================================================
-- TEST H: Full Catalog Signature, 19 Keyed Header Assertions & Parity Checks
-- Expected: All 12 columns verified, all 19 headers assert exact expected fields,
--           keyed comparison against authoritative baseline, cumulative units = 37
-- ============================================================================
\echo '===================================================================='
\echo 'TEST H: Full Catalog Signature, 19 Keyed Header Assertions'
\echo 'Expected: 12 exact types, 19 headers match keyed baseline, total units = 37'
\echo '===================================================================='
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'b5859677-b28c-4154-8f10-444b2232770c', true);
SELECT set_config('request.jwt.claims', '{"sub":"b5859677-b28c-4154-8f10-444b2232770c","role":"authenticated"}', true);

DO $$
DECLARE
    v_ret text;
    v_rec record;
    v_record_count integer := 0;
    v_cumulative_units bigint := 0;
    v_cumulative_items bigint := 0;
    v_expected_units bigint;
    v_expected_items bigint;
    v_expected_src text;
    v_expected_dst text;
    v_expected_status text;
    v_expected_num text;
BEGIN
    -- 1. Assert exact 12-column signature from catalog metadata
    SELECT pg_get_function_result(p.oid) INTO v_ret
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'list_stock_transfers'
      AND pg_get_function_identity_arguments(p.oid) = 'p_business_id uuid';

    IF v_ret IS DISTINCT FROM 'TABLE(id uuid, transfer_number text, source_location_id uuid, source_location_name text, destination_location_id uuid, destination_location_name text, status text, notes text, total_items bigint, total_units bigint, created_at timestamp with time zone, updated_at timestamp with time zone)' THEN
        RAISE EXCEPTION 'TEST H FAILED: Return signature drift. Found: %', v_ret;
    END IF;

    -- 2. Create in-memory authoritative baseline keyed by transfer ID
    CREATE TEMPORARY TABLE _expected_transfers (
        id uuid PRIMARY KEY,
        transfer_number text NOT NULL,
        src text NOT NULL,
        dst text NOT NULL,
        status text NOT NULL,
        items bigint NOT NULL,
        units bigint NOT NULL
    ) ON COMMIT DROP;

    INSERT INTO _expected_transfers VALUES
        ('52c11882-28a5-4b21-9bbe-f7d3feaa015d', 'TRF-20261014-0019', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('407b1837-26f4-4885-ae1a-21bb307969e2', 'TRF-20261014-0018', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('e3e38aa8-2055-4d11-9b6d-098817d2b575', 'TRF-20261014-0017', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('1ea6a668-d176-495a-a4e5-cd2ba3cc0796', 'TRF-20261014-0016', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('5a129826-d0c1-4689-842b-bd5c73b28f4e', 'TRF-20261014-0015', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('4f1e8abb-f28b-4031-8aba-213a92e02894', 'TRF-20261014-0014', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('3cd7bc28-1653-4597-ae02-631c64873e02', 'TRF-20261014-0013', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('a8631288-f48a-46fc-9b74-8542dac05e43', 'TRF-20261014-0012', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('20265e7e-a7ed-42f1-96e6-2da4d18d51c3', 'TRF-20261014-0011', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('0b842964-79b5-42e2-a7ce-a47ac9876116', 'TRF-20261014-0010', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('c3d0fc1b-f767-4701-a4cb-e81bb16e03d7', 'TRF-20261014-0009', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('48a4ef8d-dc0c-4aa3-9b1e-6d332463a680', 'TRF-20261014-0008', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('6b659bb7-139b-4a1c-84cf-bec276d7e093', 'TRF-20261014-0007', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('44a68e97-490f-4199-8fc4-9180df1f6db8', 'TRF-20261014-0006', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('6ae3b06c-8189-4f93-af79-3e60f0c6b568', 'TRF-20261014-0005', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('17d8e051-57ff-454d-8337-7ec46fc250ef', 'TRF-20261014-0004', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('a65455a2-80f1-479b-9930-1f79a0544243', 'TRF-20261014-0003', 'Flagship Store', 'Central Warehouse', 'in_transit', 1, 1),
        ('7081c55f-94c2-468f-acab-aa8631419694', 'TRF-20261013-0002', 'Central Warehouse', 'Flagship Store', 'draft', 1, 10),
        ('545e6439-6a26-4ce3-80c4-5016c9b00286', 'TRF-20261013-0001', 'Central Warehouse', 'Flagship Store', 'in_transit', 1, 10);

    -- 3. Iterate through EVERY returned transfer header and assert against keyed baseline
    FOR v_rec IN (
        SELECT * FROM public.list_stock_transfers('11111111-1111-1111-1111-111111111111')
        ORDER BY created_at DESC
    ) LOOP
        v_record_count := v_record_count + 1;

        -- Explicit NULL rejection
        IF v_rec.id IS NULL OR v_rec.transfer_number IS NULL OR v_rec.status IS NULL THEN
            RAISE EXCEPTION 'TEST H FAILED: Mandatory header fields are NULL in row %', v_record_count;
        END IF;

        IF v_rec.total_units IS NULL THEN
            RAISE EXCEPTION 'TEST H FAILED: total_units is NULL in transfer %', v_rec.transfer_number;
        END IF;

        IF v_rec.total_items IS NULL THEN
            RAISE EXCEPTION 'TEST H FAILED: total_items is NULL in transfer %', v_rec.transfer_number;
        END IF;

        -- Keyed lookup against authoritative baseline
        SELECT transfer_number, src, dst, status, items, units
        INTO v_expected_num, v_expected_src, v_expected_dst, v_expected_status, v_expected_items, v_expected_units
        FROM _expected_transfers
        WHERE id = v_rec.id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'TEST H FAILED: Unknown transfer ID % returned by routine', v_rec.id;
        END IF;

        -- Keyed assertions for each row
        IF v_rec.transfer_number IS DISTINCT FROM v_expected_num THEN
            RAISE EXCEPTION 'TEST H FAILED: Transfer number mismatch for %: got %, expected %', v_rec.id, v_rec.transfer_number, v_expected_num;
        END IF;

        IF v_rec.source_location_name IS DISTINCT FROM v_expected_src THEN
            RAISE EXCEPTION 'TEST H FAILED: Source location mismatch for %: got %, expected %', v_rec.transfer_number, v_rec.source_location_name, v_expected_src;
        END IF;

        IF v_rec.destination_location_name IS DISTINCT FROM v_expected_dst THEN
            RAISE EXCEPTION 'TEST H FAILED: Destination location mismatch for %: got %, expected %', v_rec.transfer_number, v_rec.destination_location_name, v_expected_dst;
        END IF;

        IF v_rec.status IS DISTINCT FROM v_expected_status THEN
            RAISE EXCEPTION 'TEST H FAILED: Status mismatch for %: got %, expected %', v_rec.transfer_number, v_rec.status, v_expected_status;
        END IF;

        IF v_rec.total_items IS DISTINCT FROM v_expected_items THEN
            RAISE EXCEPTION 'TEST H FAILED: Total items mismatch for %: got %, expected %', v_rec.transfer_number, v_rec.total_items, v_expected_items;
        END IF;

        IF v_rec.total_units IS DISTINCT FROM v_expected_units THEN
            RAISE EXCEPTION 'TEST H FAILED: Total units mismatch for %: got %, expected %', v_rec.transfer_number, v_rec.total_units, v_expected_units;
        END IF;

        v_cumulative_items := v_cumulative_items + v_rec.total_items;
        v_cumulative_units := v_cumulative_units + v_rec.total_units;
    END LOOP;

    -- 4. Assert totals using NULL-safe comparisons
    IF v_record_count IS DISTINCT FROM 19 THEN
        RAISE EXCEPTION 'TEST H FAILED: Expected 19 transfers, evaluated %', v_record_count;
    END IF;

    IF COALESCE(v_cumulative_items, 0) IS DISTINCT FROM 19::bigint THEN
        RAISE EXCEPTION 'TEST H FAILED: Cumulative items (%) != expected 19', v_cumulative_items;
    END IF;

    IF COALESCE(v_cumulative_units, 0) IS DISTINCT FROM 37::bigint THEN
        RAISE EXCEPTION 'TEST H FAILED: Cumulative units (%) != expected 37 units', v_cumulative_units;
    END IF;

    RAISE NOTICE 'TEST H PASSED: All 19 headers assert valid non-null fields, match keyed baseline, and sum to 37 units';
END $$;
ROLLBACK;


-- ============================================================================
-- TEST I: Historical Inactive-Location Name Resolution
-- Expected: Caller authorized for synthetic business resolves inactive Central Depo
-- ============================================================================
\echo '===================================================================='
\echo 'TEST I: Historical Inactive-Location Name Resolution'
\echo 'Expected: Inactive location Central Depo resolves its truthful name'
\echo '===================================================================='
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'b5859677-b28c-4154-8f10-444b2232770c', true);
SELECT set_config('request.jwt.claims', '{"sub":"b5859677-b28c-4154-8f10-444b2232770c","role":"authenticated"}', true);

DO $$
DECLARE
    v_rec record;
    v_loc_status text;
BEGIN
    -- 1. Assert that the source location is indeed inactive in the database
    SELECT status INTO v_loc_status
    FROM public.locations
    WHERE id = 'bbbb9999-cccc-dddd-eeee-179198600006';

    IF v_loc_status IS DISTINCT FROM 'inactive' THEN
        RAISE EXCEPTION 'TEST I FAILED: Expected Central Depo to have status inactive, found: %', v_loc_status;
    END IF;

    -- 2. Query list_stock_transfers for synthetic business
    SELECT * INTO v_rec
    FROM public.list_stock_transfers('88889999-aaaa-bbbb-cccc-179198600006')
    WHERE transfer_number = 'TRF-20261014-0001';

    IF v_rec.id IS NULL THEN
        RAISE EXCEPTION 'TEST I FAILED: Expected transfer TRF-20261014-0001 does not exist';
    END IF;

    -- 3. Reject NULL, empty, or 'Unknown Location' using IS DISTINCT FROM
    IF v_rec.source_location_name IS DISTINCT FROM 'Central Depo' THEN
        RAISE EXCEPTION 'TEST I FAILED: Inactive location name resolved incorrectly. Found: % (expected: Central Depo)', v_rec.source_location_name;
    END IF;

    IF v_rec.destination_location_name IS DISTINCT FROM 'Flagship Atelier' THEN
        RAISE EXCEPTION 'TEST I FAILED: Destination location name resolved incorrectly. Found: % (expected: Flagship Atelier)', v_rec.destination_location_name;
    END IF;

    IF v_rec.total_units IS DISTINCT FROM 8::bigint THEN
        RAISE EXCEPTION 'TEST I FAILED: Expected total_units 8 for TRF-20261014-0001, got %', v_rec.total_units;
    END IF;

    RAISE NOTICE 'TEST I PASSED: Historical inactive Central Depo resolves correctly to % (8 units)', v_rec.source_location_name;
END $$;
ROLLBACK;


-- ============================================================================
-- TEST J: UNAVAILABLE CASES STATUS & PROPOSED MINIMUM FIXTURE SETUP
-- ============================================================================
-- The following cases remain NOT VERIFIED because corresponding test fixtures
-- do NOT exist in the local database:
--   1. View-Only User ('transfers.view' without 'transfers.manage'): NOT VERIFIED.
--   2. Manage-Only User ('transfers.manage' without 'transfers.view'): NOT VERIFIED.
--   3. Transfer-Authorized User without 'inventory.view': NOT VERIFIED.
--   4. Inactive/Revoked Membership User: NOT VERIFIED.
--
-- MINIMUM ISOLATED FIXTURE SETUP (PROPOSED FOR FUTURE AUTHORIZED EXECUTION):
-- STATUS: STRICTLY UNAPPROVED AND NOT CREATED.
-- Requirements:
--   - Use unique, run-owned identities with tracked UUIDs (e.g. view_transfers_<runId>@pilot.local).
--   - Created strictly via Supabase Admin API, never raw SQL into auth.users.
--   - Dedicated isolated test business tenant; NEVER touch or rely on pilot business.
--   - NEVER delete shared users (e.g. owner@pilot.local, cashier@pilot.local).
--   - Preserve all existing records and Silk Trench Coat 95 available / 15 damaged baseline.
--   - Hard teardown of run-owned identities immediately following verification.
