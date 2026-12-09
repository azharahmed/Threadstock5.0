-- ============================================================================
-- Migration: 20261016120000_066_secure_list_stock_transfers_authorization.sql
-- Module: Stock Transfers Stage 1 Authorization Remediation
-- Status: PROPOSED FOR APPROVAL (UNEXECUTED — AWAITING EXPLICIT USER APPROVAL)
-- Severity: CRITICAL SECURITY FIX
--
-- Vulnerability Reference: SEC-INC-20261016-TRANSFERS-01
--
-- Description:
--   Remediates critical cross-tenant data disclosure and RBAC authorization bypass
--   in public.list_stock_transfers(p_business_id uuid).
--
-- Design Architecture:
--   - Implements Principle of Least Privilege: Configured as SECURITY INVOKER
--     (caller executes under authenticated role).
--   - Enforces fail-closed entry-point authorization validation:
--       * auth.uid() IS NULL -> SQLSTATE 42501 (Authentication required)
--       * p_business_id IS NULL -> SQLSTATE 42501 (Access denied)
--       * has_business_permission('transfers.view' / 'transfers.manage') <> TRUE -> SQLSTATE 42501
--   - Defense-in-Depth: Because caller runs as authenticated, underlying table RLS on
--     stock_transfers, stock_transfer_lines, and locations provides a second independent
--     security boundary.
--   - Cross-Tenant Join Integrity: Explicit business_id predicates on all LEFT JOINs
--     (locations, stock_transfer_lines) prevent foreign tenant data disclosure.
--   - Output Contract Preservation: Exact 12-key return table with total_units bigint,
--     guaranteeing signature compatibility with CREATE OR REPLACE without DROP/CASCADE.
--   - ACL Hardening: Revokes EXECUTE from PUBLIC and anon.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Precondition Verification: Detect Unexpected Catalog Drift Before Applying
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_proc_ret text;
    v_proc_secdef boolean;
    v_proc_owner text;
    v_proc_cfg text[];
    v_sha text;
    v_pol record;
    v_pol_count integer;
BEGIN
    -- 1.1 Assert existing routine identity, return contract, owner, and definer attribute
    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'list_stock_transfers' AND pg_get_function_identity_arguments(p.oid) = 'p_business_id uuid'
    ) THEN
        RAISE EXCEPTION 'Precondition Failed: Routine public.list_stock_transfers(p_business_id uuid) not found in catalog.';
    END IF;

    SELECT pg_get_function_result(p.oid), p.prosecdef, p.proowner::regrole::text, p.proconfig
    INTO v_proc_ret, v_proc_secdef, v_proc_owner, v_proc_cfg
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'list_stock_transfers' AND pg_get_function_identity_arguments(p.oid) = 'p_business_id uuid';

    IF v_proc_secdef IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'Precondition Failed: public.list_stock_transfers is not currently SECURITY DEFINER (unexpected drift).';
    END IF;

    IF v_proc_owner IS DISTINCT FROM 'postgres' THEN
        RAISE EXCEPTION 'Precondition Failed: public.list_stock_transfers owner is not postgres. Found: %', v_proc_owner;
    END IF;

    IF v_proc_ret IS DISTINCT FROM 'TABLE(id uuid, transfer_number text, source_location_id uuid, source_location_name text, destination_location_id uuid, destination_location_name text, status text, notes text, total_items bigint, total_units bigint, created_at timestamp with time zone, updated_at timestamp with time zone)' THEN
        RAISE EXCEPTION 'Precondition Failed: Return contract signature mismatch on public.list_stock_transfers. Found: %', v_proc_ret;
    END IF;

    IF v_proc_cfg IS DISTINCT FROM ARRAY['search_path=public, pg_temp']::text[] THEN
        RAISE EXCEPTION 'Precondition Failed: public.list_stock_transfers proconfig drifted: %', v_proc_cfg;
    END IF;

    -- 1.2 Assert exact SHA-256 fingerprints (CRLF-normalized) and attributes of deployed listing and helper bodies
    -- list_stock_transfers
    SELECT encode(extensions.digest(replace(p.prosrc, chr(13), ''), 'sha256'), 'hex') INTO v_sha
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'list_stock_transfers' AND pg_get_function_identity_arguments(p.oid) = 'p_business_id uuid';
    IF v_sha IS DISTINCT FROM '3a1ae9aed59af1331802f9909f562c53429ad0c86d32ef4d0e42e04e85958199' THEN
        RAISE EXCEPTION 'Precondition Failed: SHA-256 body hash mismatch on list_stock_transfers: %', v_sha;
    END IF;

    -- has_business_permission
    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'has_business_permission' AND pg_get_function_identity_arguments(p.oid) = 'p_business_id uuid, p_permission_code text'
    ) THEN
        RAISE EXCEPTION 'Precondition Failed: Routine public.has_business_permission not found in catalog.';
    END IF;

    SELECT encode(extensions.digest(replace(p.prosrc, chr(13), ''), 'sha256'), 'hex'), p.prosecdef, p.proowner::regrole::text, pg_get_function_result(p.oid), p.proconfig
    INTO v_sha, v_proc_secdef, v_proc_owner, v_proc_ret, v_proc_cfg
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'has_business_permission' AND pg_get_function_identity_arguments(p.oid) = 'p_business_id uuid, p_permission_code text';
    IF v_sha IS DISTINCT FROM 'a706225b3a1e19cb7e35268e63bfc94aa360d7188750abb1d4e6646082f8b17b'
       OR v_proc_secdef IS DISTINCT FROM true
       OR v_proc_owner IS DISTINCT FROM 'postgres'
       OR v_proc_ret IS DISTINCT FROM 'boolean'
       OR v_proc_cfg IS DISTINCT FROM ARRAY['search_path=pg_catalog, public']::text[] THEN
        RAISE EXCEPTION 'Precondition Failed: has_business_permission attributes drifted.';
    END IF;

    -- get_user_business_ids
    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'get_user_business_ids' AND pg_get_function_identity_arguments(p.oid) = 'p_permission_code text'
    ) THEN
        RAISE EXCEPTION 'Precondition Failed: Routine public.get_user_business_ids not found in catalog.';
    END IF;

    SELECT encode(extensions.digest(replace(p.prosrc, chr(13), ''), 'sha256'), 'hex'), p.prosecdef, p.proowner::regrole::text, pg_get_function_result(p.oid), p.proconfig
    INTO v_sha, v_proc_secdef, v_proc_owner, v_proc_ret, v_proc_cfg
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'get_user_business_ids' AND pg_get_function_identity_arguments(p.oid) = 'p_permission_code text';
    IF v_sha IS DISTINCT FROM '472191de2a33299f7388716fa68a09e6f9dfe0447c805fbf5092cefab8ea5309'
       OR v_proc_secdef IS DISTINCT FROM true
       OR v_proc_owner IS DISTINCT FROM 'postgres'
       OR v_proc_ret IS DISTINCT FROM 'SETOF uuid'
       OR v_proc_cfg IS DISTINCT FROM ARRAY['search_path=pg_catalog, public']::text[] THEN
        RAISE EXCEPTION 'Precondition Failed: get_user_business_ids attributes drifted.';
    END IF;

    -- is_business_member
    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'is_business_member' AND pg_get_function_identity_arguments(p.oid) = 'p_business_id uuid, p_user_id uuid'
    ) THEN
        RAISE EXCEPTION 'Precondition Failed: Routine public.is_business_member not found in catalog.';
    END IF;

    SELECT encode(extensions.digest(replace(p.prosrc, chr(13), ''), 'sha256'), 'hex'), p.prosecdef, p.proowner::regrole::text, pg_get_function_result(p.oid), p.proconfig
    INTO v_sha, v_proc_secdef, v_proc_owner, v_proc_ret, v_proc_cfg
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'is_business_member' AND pg_get_function_identity_arguments(p.oid) = 'p_business_id uuid, p_user_id uuid';
    IF v_sha IS DISTINCT FROM 'd9645e1ed92657131dbd46edcb9286a46ebd0720c26553667675fe1c0a2bb3da'
       OR v_proc_secdef IS DISTINCT FROM false
       OR v_proc_owner IS DISTINCT FROM 'postgres'
       OR v_proc_ret IS DISTINCT FROM 'boolean'
       OR v_proc_cfg IS DISTINCT FROM ARRAY['search_path=pg_catalog, public']::text[] THEN
        RAISE EXCEPTION 'Precondition Failed: is_business_member attributes drifted.';
    END IF;

    -- 1.3 Assert caller table SELECT privileges for SECURITY INVOKER compatibility
    IF has_table_privilege('authenticated', 'public.stock_transfers', 'SELECT') IS DISTINCT FROM true
       OR has_table_privilege('authenticated', 'public.stock_transfer_lines', 'SELECT') IS DISTINCT FROM true
       OR has_table_privilege('authenticated', 'public.locations', 'SELECT') IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'Precondition Failed: Role authenticated lacks SELECT privilege on required transfer tables.';
    END IF;

    -- 1.4 Assert Row Level Security is active
    IF NOT EXISTS (
        SELECT 1 FROM pg_tables WHERE schemaname = 'public' AND tablename = 'stock_transfers' AND rowsecurity = true
    ) OR NOT EXISTS (
        SELECT 1 FROM pg_tables WHERE schemaname = 'public' AND tablename = 'stock_transfer_lines' AND rowsecurity = true
    ) OR NOT EXISTS (
        SELECT 1 FROM pg_tables WHERE schemaname = 'public' AND tablename = 'locations' AND rowsecurity = true
    ) THEN
        RAISE EXCEPTION 'Precondition Failed: Row Level Security is not active on stock_transfers, stock_transfer_lines, or locations.';
    END IF;

    -- 1.5 Assert effective SELECT policy definitions (roles, cmd, permissive attribute, qual)
    SELECT * INTO v_pol FROM pg_policies WHERE schemaname = 'public' AND tablename = 'stock_transfers' AND policyname = 'stock_transfers_select';
    IF NOT FOUND
       OR v_pol.cmd IS DISTINCT FROM 'SELECT'
       OR v_pol.permissive IS DISTINCT FROM 'PERMISSIVE'
       OR v_pol.roles IS DISTINCT FROM '{authenticated}'::name[]
       OR regexp_replace(v_pol.qual, '\s+', ' ', 'g') IS DISTINCT FROM '((business_id IN ( SELECT get_user_business_ids(''transfers.view''::text) AS get_user_business_ids)) OR (business_id IN ( SELECT get_user_business_ids(''transfers.manage''::text) AS get_user_business_ids)))' THEN
        RAISE EXCEPTION 'Precondition Failed: stock_transfers_select policy attributes drifted: %', v_pol;
    END IF;

    SELECT * INTO v_pol FROM pg_policies WHERE schemaname = 'public' AND tablename = 'stock_transfer_lines' AND policyname = 'stock_transfer_lines_select';
    IF NOT FOUND
       OR v_pol.cmd IS DISTINCT FROM 'SELECT'
       OR v_pol.permissive IS DISTINCT FROM 'PERMISSIVE'
       OR v_pol.roles IS DISTINCT FROM '{authenticated}'::name[]
       OR regexp_replace(v_pol.qual, '\s+', ' ', 'g') IS DISTINCT FROM '(EXISTS ( SELECT 1 FROM stock_transfers st WHERE ((st.id = stock_transfer_lines.transfer_id) AND ((st.business_id IN ( SELECT get_user_business_ids(''transfers.view''::text) AS get_user_business_ids)) OR (st.business_id IN ( SELECT get_user_business_ids(''transfers.manage''::text) AS get_user_business_ids))))))' THEN
        RAISE EXCEPTION 'Precondition Failed: stock_transfer_lines_select policy attributes drifted: %', v_pol;
    END IF;

    SELECT * INTO v_pol FROM pg_policies WHERE schemaname = 'public' AND tablename = 'locations' AND policyname = 'locations_select_business_members';
    IF NOT FOUND
       OR v_pol.cmd IS DISTINCT FROM 'SELECT'
       OR v_pol.permissive IS DISTINCT FROM 'PERMISSIVE'
       OR v_pol.roles IS DISTINCT FROM '{public}'::name[]
       OR regexp_replace(v_pol.qual, '\s+', ' ', 'g') IS DISTINCT FROM '(is_business_member(business_id, auth.uid()) OR is_business_owner(business_id))' THEN
        RAISE EXCEPTION 'Precondition Failed: locations_select_business_members policy attributes drifted: %', v_pol;
    END IF;

    SELECT * INTO v_pol FROM pg_policies WHERE schemaname = 'public' AND tablename = 'locations' AND policyname = 'locations_select_own_business';
    IF NOT FOUND
       OR v_pol.cmd IS DISTINCT FROM 'SELECT'
       OR v_pol.permissive IS DISTINCT FROM 'PERMISSIVE'
       OR v_pol.roles IS DISTINCT FROM '{public}'::name[]
       OR regexp_replace(v_pol.qual, '\s+', ' ', 'g') IS DISTINCT FROM '(EXISTS ( SELECT 1 FROM businesses b WHERE ((b.id = locations.business_id) AND (b.owner_user_id = auth.uid()))))' THEN
        RAISE EXCEPTION 'Precondition Failed: locations_select_own_business policy attributes drifted: %', v_pol;
    END IF;

    SELECT * INTO v_pol FROM pg_policies WHERE schemaname = 'public' AND tablename = 'locations' AND policyname = 'locations_modify_settings_manage';
    IF NOT FOUND
       OR v_pol.cmd IS DISTINCT FROM 'ALL'
       OR v_pol.permissive IS DISTINCT FROM 'PERMISSIVE'
       OR v_pol.roles IS DISTINCT FROM '{authenticated}'::name[]
       OR regexp_replace(v_pol.qual, '\s+', ' ', 'g') IS DISTINCT FROM 'has_business_permission(business_id, ''settings.manage''::text)' THEN
        RAISE EXCEPTION 'Precondition Failed: locations_modify_settings_manage policy attributes drifted: %', v_pol;
    END IF;

    -- 1.6 Detect unexpected applicable SELECT or ALL policies that alter effective access
    SELECT count(*) INTO v_pol_count FROM pg_policies WHERE schemaname = 'public' AND tablename = 'stock_transfers' AND cmd IN ('SELECT', 'ALL');
    IF v_pol_count IS DISTINCT FROM 1 THEN
        RAISE EXCEPTION 'Precondition Failed: Unexpected SELECT/ALL policies on stock_transfers. Expected 1, found %', v_pol_count;
    END IF;

    SELECT count(*) INTO v_pol_count FROM pg_policies WHERE schemaname = 'public' AND tablename = 'stock_transfer_lines' AND cmd IN ('SELECT', 'ALL');
    IF v_pol_count IS DISTINCT FROM 1 THEN
        RAISE EXCEPTION 'Precondition Failed: Unexpected SELECT/ALL policies on stock_transfer_lines. Expected 1, found %', v_pol_count;
    END IF;

    SELECT count(*) INTO v_pol_count FROM pg_policies WHERE schemaname = 'public' AND tablename = 'locations' AND cmd IN ('SELECT', 'ALL');
    IF v_pol_count IS DISTINCT FROM 3 THEN
        RAISE EXCEPTION 'Precondition Failed: Unexpected SELECT/ALL policies on locations. Expected 3, found %', v_pol_count;
    END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 2. Atomic Replacement: Secure list_stock_transfers
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.list_stock_transfers(
    p_business_id uuid
)
RETURNS TABLE (
    id uuid,
    transfer_number text,
    source_location_id uuid,
    source_location_name text,
    destination_location_id uuid,
    destination_location_name text,
    status text,
    notes text,
    total_items bigint,
    total_units bigint,
    created_at timestamptz,
    updated_at timestamptz
)
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
BEGIN
    -- 1. Fail-closed authentication check
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '42501';
    END IF;

    -- 2. Fail-closed tenant and permission verification (explicitly null-safe)
    IF p_business_id IS NULL OR (
        public.has_business_permission(p_business_id, 'transfers.view')
        OR public.has_business_permission(p_business_id, 'transfers.manage')
    ) IS NOT TRUE THEN
        RAISE EXCEPTION 'Access denied: insufficient permissions for business transfers'
            USING ERRCODE = '42501';
    END IF;

    -- 3. Return authoritative transfer rows with defense-in-depth tenant join scoping
    RETURN QUERY
    SELECT
        t.id,
        t.transfer_number,
        t.source_location_id,
        COALESCE(loc_src.name, 'Unknown Location') AS source_location_name,
        t.destination_location_id,
        COALESCE(loc_dst.name, 'Unknown Location') AS destination_location_name,
        t.status,
        t.notes,
        COALESCE(count(tl.id), 0) AS total_items,
        COALESCE(sum(tl.quantity), 0) AS total_units,
        t.created_at,
        t.updated_at
    FROM public.stock_transfers t
    LEFT JOIN public.locations loc_src
      ON loc_src.id = t.source_location_id
     AND loc_src.business_id = p_business_id
    LEFT JOIN public.locations loc_dst
      ON loc_dst.id = t.destination_location_id
     AND loc_dst.business_id = p_business_id
    LEFT JOIN public.stock_transfer_lines tl
      ON tl.transfer_id = t.id
     AND tl.business_id = p_business_id
    WHERE t.business_id = p_business_id
    GROUP BY t.id, loc_src.name, loc_dst.name
    ORDER BY t.created_at DESC;
END;
$$;

-- ----------------------------------------------------------------------------
-- 3. Set Function Ownership & ACL Hardening
-- ----------------------------------------------------------------------------
ALTER FUNCTION public.list_stock_transfers(uuid) OWNER TO postgres;

-- Revoke all permissions from untrusted roles
REVOKE ALL ON FUNCTION public.list_stock_transfers(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.list_stock_transfers(uuid) FROM anon;

-- Grant execution strictly to authenticated application users and service role
GRANT EXECUTE ON FUNCTION public.list_stock_transfers(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_stock_transfers(uuid) TO service_role;

-- ----------------------------------------------------------------------------
-- 4. Post-Replacement Verification Assertions (Inside Same Transaction)
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_proc_ret text;
    v_proc_secdef boolean;
    v_has_anon_execute boolean;
    v_has_auth_execute boolean;
    v_has_service_execute boolean;
BEGIN
    -- 4.1 Verify listing is SECURITY INVOKER (prosecdef is false)
    SELECT pg_get_function_result(p.oid), p.prosecdef
    INTO v_proc_ret, v_proc_secdef
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'list_stock_transfers'
      AND pg_get_function_identity_arguments(p.oid) = 'p_business_id uuid';

    IF v_proc_secdef IS NOT FALSE THEN
        RAISE EXCEPTION 'Post-Replacement Assertion Failed: list_stock_transfers is not SECURITY INVOKER (prosecdef is not false).';
    END IF;

    -- 4.2 Verify exact return contract remains intact
    IF v_proc_ret IS DISTINCT FROM 'TABLE(id uuid, transfer_number text, source_location_id uuid, source_location_name text, destination_location_id uuid, destination_location_name text, status text, notes text, total_items bigint, total_units bigint, created_at timestamp with time zone, updated_at timestamp with time zone)' THEN
        RAISE EXCEPTION 'Post-Replacement Assertion Failed: Return contract drifted. Found: %', v_proc_ret;
    END IF;

    -- 4.3 Verify ACL: anon has no EXECUTE, authenticated and service_role retain EXECUTE
    SELECT has_function_privilege('anon', 'public.list_stock_transfers(uuid)', 'EXECUTE'),
           has_function_privilege('authenticated', 'public.list_stock_transfers(uuid)', 'EXECUTE'),
           has_function_privilege('service_role', 'public.list_stock_transfers(uuid)', 'EXECUTE')
    INTO v_has_anon_execute, v_has_auth_execute, v_has_service_execute;

    IF v_has_anon_execute IS NOT FALSE THEN
        RAISE EXCEPTION 'Post-Replacement Assertion Failed: anon has effective EXECUTE privilege.';
    END IF;

    IF v_has_auth_execute IS NOT TRUE THEN
        RAISE EXCEPTION 'Post-Replacement Assertion Failed: authenticated lacks EXECUTE privilege.';
    END IF;

    IF v_has_service_execute IS NOT TRUE THEN
        RAISE EXCEPTION 'Post-Replacement Assertion Failed: service_role lacks EXECUTE privilege.';
    END IF;
END $$;

-- ============================================================================
-- RECOVERY / EMERGENCY CONTAINMENT PROCEDURE (DO NOT EXECUTE UNLESS REQUIRED)
-- ============================================================================
-- If unexpected production issues occur, do NOT revert to the vulnerable
-- anonymous-leaking definition. Apply fail-closed containment:
--
--   REVOKE EXECUTE ON FUNCTION public.list_stock_transfers(uuid) FROM authenticated;
--   REVOKE EXECUTE ON FUNCTION public.list_stock_transfers(uuid) FROM anon;
--   REVOKE EXECUTE ON FUNCTION public.list_stock_transfers(uuid) FROM PUBLIC;
--
-- AVAILABILITY & BEHAVIOR IMPACT:
-- Because TransfersRepository deliberately and correctly rethrows SQLSTATE 42501
-- (to prevent unauthorized callers from silently receiving direct-table fallback),
-- revoking EXECUTE will cause the application UI to display the standard Error state
-- with a Retry button. It does NOT activate direct-table fallback. This is the
-- intended fail-closed security behavior.
--
-- SERVICE ROLE TREATMENT:
-- Containment blocks ordinary anon and authenticated client execution.
-- Role service_role (which has rolsuper = false and rolbypassrls = true) retains
-- EXECUTE solely for backend operations and automated maintenance.
-- ============================================================================
