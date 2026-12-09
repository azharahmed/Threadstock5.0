BEGIN TRANSACTION READ ONLY;

-- =============================================================================
-- MODULE 08: STOCK COUNTS & AUDITS — STAGE 1 READ-ONLY DATABASE PROBES
-- Target: supabase_db_threadstock (http://127.0.0.1:55321)
-- Mode: STRICTLY READ ONLY (Zero mutations, zero schema changes, zero cleanup)
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. DATABASE ENVIRONMENT & IDENTITY
-- -----------------------------------------------------------------------------
SELECT 
    current_database() AS target_database,
    current_user AS session_user,
    inet_server_addr() AS server_addr,
    inet_server_port() AS server_port,
    version() AS postgres_version;

-- -----------------------------------------------------------------------------
-- 2. TABLE COLUMNS & DATA TYPES (stock_counts & stock_count_lines)
-- -----------------------------------------------------------------------------
SELECT 
    table_name,
    ordinal_position,
    column_name,
    data_type,
    is_nullable,
    column_default
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name IN ('stock_counts', 'stock_count_lines')
ORDER BY table_name, ordinal_position;

-- -----------------------------------------------------------------------------
-- 3. CONSTRAINTS (Primary, Foreign Key, Unique, Check)
-- -----------------------------------------------------------------------------
SELECT 
    conrelid::regclass AS table_name,
    conname AS constraint_name,
    contype AS constraint_type,
    pg_get_constraintdef(oid) AS constraint_definition
FROM pg_constraint
WHERE conrelid IN ('public.stock_counts'::regclass, 'public.stock_count_lines'::regclass)
ORDER BY conrelid::regclass::text, conname;

-- -----------------------------------------------------------------------------
-- 4. INDEXES
-- -----------------------------------------------------------------------------
SELECT 
    tablename AS table_name,
    indexname AS index_name,
    indexdef AS index_definition
FROM pg_indexes
WHERE schemaname = 'public'
  AND tablename IN ('stock_counts', 'stock_count_lines')
ORDER BY tablename, indexname;

-- -----------------------------------------------------------------------------
-- 5. ROW LEVEL SECURITY (RLS) STATUS & POLICIES
-- -----------------------------------------------------------------------------
SELECT 
    c.relname AS table_name,
    c.relrowsecurity AS rls_enabled,
    c.relforcerowsecurity AS rls_forced
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public'
  AND c.relname IN ('stock_counts', 'stock_count_lines', 'inventory_ledger');

SELECT 
    tablename AS table_name,
    policyname AS policy_name,
    permissive,
    roles,
    cmd AS command,
    qual AS using_expression,
    with_check AS with_check_expression
FROM pg_policies
WHERE schemaname = 'public'
  AND tablename IN ('stock_counts', 'stock_count_lines', 'inventory_ledger')
ORDER BY tablename, policyname;

-- -----------------------------------------------------------------------------
-- 6. EFFECTIVE TABLE PRIVILEGES (anon, authenticated, service_role)
-- -----------------------------------------------------------------------------
SELECT 
    table_name,
    grantee,
    privilege_type,
    is_grantable
FROM information_schema.role_table_grants
WHERE table_schema = 'public'
  AND table_name IN ('stock_counts', 'stock_count_lines', 'inventory_ledger', 'inventory_balances')
  AND grantee IN ('anon', 'authenticated', 'service_role')
ORDER BY table_name, grantee, privilege_type;

-- -----------------------------------------------------------------------------
-- 7. FUNCTION SIGNATURES, SECURITY SETTINGS & SEARCH PATH
-- -----------------------------------------------------------------------------
SELECT 
    p.proname AS function_name,
    pg_get_function_identity_arguments(p.oid) AS arguments,
    pg_get_function_result(p.oid) AS return_type,
    p.prosecdef AS is_security_definer,
    CASE p.provolatile
        WHEN 'v' THEN 'VOLATILE'
        WHEN 's' THEN 'STABLE'
        WHEN 'i' THEN 'IMMUTABLE'
    END AS volatility,
    p.proconfig AS configuration_settings
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname IN ('start_stock_count', 'submit_stock_count', 'complete_stock_count', 'cancel_stock_count')
ORDER BY p.proname;

-- -----------------------------------------------------------------------------
-- 8. FUNCTION EXECUTION GRANTS
-- -----------------------------------------------------------------------------
SELECT 
    routine_name AS function_name,
    grantee,
    privilege_type,
    is_grantable
FROM information_schema.routine_privileges
WHERE specific_schema = 'public'
  AND routine_name IN ('start_stock_count', 'submit_stock_count', 'complete_stock_count', 'cancel_stock_count')
  AND grantee IN ('anon', 'authenticated', 'service_role', 'PUBLIC')
ORDER BY routine_name, grantee;

-- -----------------------------------------------------------------------------
-- 9. DEPLOYED FUNCTION DEFINITIONS (VERBATIM PL/pgSQL DDL)
-- -----------------------------------------------------------------------------
SELECT 
    p.proname AS function_name,
    pg_get_functiondef(p.oid) AS definition
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname IN ('start_stock_count', 'submit_stock_count', 'complete_stock_count', 'cancel_stock_count')
ORDER BY p.proname;

-- -----------------------------------------------------------------------------
-- 10. RELEVANT AUTHORIZATION HELPERS
-- -----------------------------------------------------------------------------
SELECT 
    p.proname AS helper_name,
    pg_get_function_identity_arguments(p.oid) AS arguments,
    pg_get_function_result(p.oid) AS return_type,
    p.prosecdef AS is_security_definer,
    p.proconfig AS search_path,
    pg_get_functiondef(p.oid) AS definition
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname IN ('has_business_permission', 'require_location_access', 'authorize_staff_location')
ORDER BY p.proname;

-- -----------------------------------------------------------------------------
-- 11. RECONCILIATION OF STAGE 5 LIVE TEST WRITES
-- -----------------------------------------------------------------------------
-- 11.1 All Stage 5 Count Sessions in public.stock_counts
SELECT 
    id AS count_id,
    business_id,
    count_number,
    location_id,
    status,
    count_type,
    notes,
    created_at,
    completed_at
FROM public.stock_counts
WHERE notes LIKE 'Stage 5%'
   OR business_id = '88889999-aaaa-bbbb-cccc-179198600006' AND created_at >= '2026-10-22 00:00:00+00'
ORDER BY created_at DESC;

-- 11.2 Stock Count Lines Summary for Identified Stage 5 Counts
SELECT 
    scl.count_id,
    sc.count_number,
    sc.status AS count_status,
    sc.location_id,
    count(*) AS total_lines,
    count(*) FILTER (WHERE scl.counted_qty IS NOT NULL) AS counted_lines,
    count(*) FILTER (WHERE scl.reconciled_qty IS NOT NULL) AS reconciled_lines,
    count(*) FILTER (WHERE scl.counted_qty != scl.expected_qty) AS variance_lines,
    sum(scl.expected_qty) AS sum_expected,
    sum(scl.counted_qty) AS sum_counted,
    sum(scl.reconciled_qty) AS sum_reconciled
FROM public.stock_count_lines scl
JOIN public.stock_counts sc ON sc.id = scl.count_id
WHERE sc.notes LIKE 'Stage 5%'
   OR sc.business_id = '88889999-aaaa-bbbb-cccc-179198600006' AND sc.created_at >= '2026-10-22 00:00:00+00'
GROUP BY scl.count_id, sc.count_number, sc.status, sc.location_id
ORDER BY sc.count_number DESC;

-- 11.3 Associated Ledger Entries for Stage 5 Counts
SELECT 
    id AS ledger_id,
    business_id,
    location_id,
    variant_id,
    event_type,
    quantity_delta,
    reference_type,
    reference_id,
    metadata,
    created_at
FROM public.inventory_ledger
WHERE reference_id IN (
    SELECT id FROM public.stock_counts
    WHERE notes LIKE 'Stage 5%'
       OR business_id = '88889999-aaaa-bbbb-cccc-179198600006' AND created_at >= '2026-10-22 00:00:00+00'
)
ORDER BY created_at ASC;

-- 11.4 Inventory Balances at Location Audited in Stage 5 (0769c17d-0509-496b-b221-7be715aa291b)
SELECT 
    ib.location_id,
    ib.variant_id,
    pv.sku,
    p.name AS product_name,
    ib.available_qty,
    ib.committed_qty,
    ib.damaged_qty,
    ib.last_counted_at,
    ib.updated_at
FROM public.inventory_balances ib
JOIN public.product_variants pv ON pv.id = ib.variant_id
JOIN public.products p ON p.id = pv.product_id
WHERE ib.business_id = '88889999-aaaa-bbbb-cccc-179198600006'
  AND ib.location_id = '0769c17d-0509-496b-b221-7be715aa291b'
ORDER BY pv.sku
LIMIT 20;

COMMIT;
