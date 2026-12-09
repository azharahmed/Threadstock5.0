-- ============================================================================
-- ThreadStock 5.0 — Migration 078: Enforce Reporting Authorization & Location Scope
-- ============================================================================
-- Description:
--   Forward-only server-side authorization correction for the canonical sales
--   and returns reporting layer and exposed sales/refund read surfaces.
--   Historical migrations 061–077 are preserved unchanged.
--
-- Security Invariants Enforced:
--   1. Least-privilege action-grant enforcement across all reporting RPCs, views, and tables:
--      - Aggregate analytics RPCs (summary, series, overview): 'sales.view' OR 'insights.view'
--        (Business Owners hold authoritative clearance for all known grants).
--      - Detailed sales tables, views, transaction lists & integrity checks: 'sales.view' ONLY
--        (insights.view intentionally excluded from row-level sales/payment/item/cost records).
--      - Return tables & return listings: 'sales.view' OR 'sales.refund'.
--      - Customer-identifying details & customer metrics: require 'customers.view'
--        (customer_id/customer_name/customer_phone redacted to NULL and excluded from search
--        when absent; get_customer_reporting_metrics requires BOTH 'sales.view' AND 'customers.view').
--   2. Location-scope enforcement:
--      - Owners and roles with location_scope = 'all' may read all locations
--        belonging to the requested business.
--      - Roles with location_scope = 'selected' may read ONLY locations
--        explicitly assigned in public.role_locations for that business;
--        zero assigned locations fails closed.
--      - Explicit unauthorized location requests (same-tenant unauthorized
--        branch, foreign-tenant branch, or nonexistent location) fail closed
--        with SQLSTATE 42501 and disclose no protected data.
--      - Omitted, empty, or 'all' location requests aggregate/return ONLY the
--        caller's authorized locations (including customer metrics and KPIs).
--   3. Membership & tenant integrity:
--      - Anonymous callers (auth.uid() IS NULL), foreign tenants, and revoked
--        or inactive memberships/team_members fail closed with SQLSTATE 42501.
--      - Cross-tenant joins on locations, customers, payments, and return
--        items carry explicit business_id predicates.
--   4. Direct table & view defense-in-depth:
--      - public.sale_reporting_events and public.sale_reporting_transactions
--        are hardened with security_invoker = true, security_barrier = true,
--        and anonymous privileges revoked.
--      - RLS SELECT policies on public.sales, public.sale_items,
--        public.sale_payments, public.sale_returns, and
--        public.sale_return_items enforce both action grants and location
--        scope via InitPlan-friendly public.get_user_authorized_locations().
--      - Excessive anon/PUBLIC/DDL privileges on these tables, views, and
--        reporting RPCs are revoked.
--
-- Note:
--   No standalone BEGIN/COMMIT wrapper so this file executes cleanly inside
--   both standard Supabase CLI replay and an atomic multi-file upgrade
--   transaction (061 + 062 + 063 + 078).
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. InitPlan-Friendly Authorized Location Set Helper (for RLS Policies)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_user_authorized_locations(
    p_permission_codes text[]
)
RETURNS TABLE (
    business_id uuid,
    location_id uuid
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
    -- 1. Business owners have read access to all locations of their own businesses
    SELECT
        l.business_id,
        l.id AS location_id
    FROM public.businesses b
    JOIN public.locations l
      ON l.business_id = b.id
    WHERE (SELECT auth.uid()) IS NOT NULL
      AND b.owner_user_id = (SELECT auth.uid())
      AND p_permission_codes IS NOT NULL
      AND cardinality(p_permission_codes) > 0
      AND EXISTS (
          SELECT 1
          FROM public.permissions p
          WHERE p.code = ANY(p_permission_codes)
      )

    UNION

    -- 2. Active members with a granted permission and matching role location scope
    SELECT
        l.business_id,
        l.id AS location_id
    FROM public.memberships m
    JOIN public.team_members tm
      ON tm.business_id = m.business_id
     AND tm.user_id = m.user_id
    JOIN public.roles r
      ON r.id = tm.role_id
     AND r.business_id = m.business_id
    JOIN public.locations l
      ON l.business_id = m.business_id
    WHERE (SELECT auth.uid()) IS NOT NULL
      AND m.user_id = (SELECT auth.uid())
      AND m.status = 'active'
      AND tm.status = 'active'
      AND p_permission_codes IS NOT NULL
      AND cardinality(p_permission_codes) > 0
      AND EXISTS (
          SELECT 1
          FROM public.role_permissions rp
          JOIN public.permissions p
            ON p.id = rp.permission_id
          WHERE rp.role_id = r.id
            AND p.code = ANY(p_permission_codes)
      )
      AND (
          r.location_scope = 'all'
          OR (
              r.location_scope = 'selected'
              AND EXISTS (
                  SELECT 1
                  FROM public.role_locations rl
                  WHERE rl.role_id = r.id
                    AND rl.location_id = l.id
              )
          )
      );
$$;

ALTER FUNCTION public.get_user_authorized_locations(text[]) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.get_user_authorized_locations(text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_user_authorized_locations(text[]) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. Internal Reporting Authorization & Location Scope Resolver (for RPCs)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.resolve_caller_reporting_locations(
    p_business_id uuid,
    p_permission_codes text[],
    p_requested_location_id uuid DEFAULT NULL
)
RETURNS uuid[]
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_owner_id uuid;
    v_role_id uuid;
    v_location_scope text;
    v_allowed_locations uuid[];
BEGIN
    -- 1. Require authenticated caller
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    -- 2. Require business_id and valid permission set
    IF p_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    IF p_permission_codes IS NULL
       OR cardinality(p_permission_codes) = 0
       OR NOT EXISTS (
           SELECT 1 FROM public.permissions p
           WHERE p.code = ANY(p_permission_codes)
       ) THEN
        RAISE EXCEPTION 'Permission denied: invalid reporting permission specification'
            USING ERRCODE = '42501';
    END IF;

    -- 3. Verify target business exists
    SELECT b.owner_user_id
      INTO v_owner_id
    FROM public.businesses b
    WHERE b.id = p_business_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Access denied to business reporting' USING ERRCODE = '42501';
    END IF;

    -- 4. Resolve authority (owner vs active member + role + action grant)
    IF v_owner_id = v_user_id THEN
        v_location_scope := 'all';
    ELSE
        SELECT tm.role_id, r.location_scope
          INTO v_role_id, v_location_scope
        FROM public.memberships m
        JOIN public.team_members tm
          ON tm.business_id = m.business_id
         AND tm.user_id = m.user_id
        JOIN public.roles r
          ON r.id = tm.role_id
         AND r.business_id = p_business_id
        WHERE m.business_id = p_business_id
          AND m.user_id = v_user_id
          AND m.status = 'active'
          AND tm.status = 'active';

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Access denied: active business membership required'
                USING ERRCODE = '42501';
        END IF;

        IF NOT EXISTS (
            SELECT 1
            FROM public.role_permissions rp
            JOIN public.permissions p
              ON p.id = rp.permission_id
            WHERE rp.role_id = v_role_id
              AND p.code = ANY(p_permission_codes)
        ) THEN
            RAISE EXCEPTION 'Permission denied: required reporting grant not assigned'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    -- 5. Resolve authorized locations for this business
    IF v_location_scope = 'all' THEN
        SELECT COALESCE(array_agg(l.id ORDER BY l.id), ARRAY[]::uuid[])
          INTO v_allowed_locations
        FROM public.locations l
        WHERE l.business_id = p_business_id;
    ELSIF v_location_scope = 'selected' THEN
        SELECT COALESCE(array_agg(DISTINCT l.id ORDER BY l.id), ARRAY[]::uuid[])
          INTO v_allowed_locations
        FROM public.role_locations rl
        JOIN public.locations l
          ON l.id = rl.location_id
         AND l.business_id = p_business_id
        WHERE rl.role_id = v_role_id;
    ELSE
        -- Unknown or missing scope fails closed
        v_allowed_locations := ARRAY[]::uuid[];
    END IF;

    -- 6. Enforce explicit location requests fail-closed
    IF p_requested_location_id IS NOT NULL THEN
        IF NOT (p_requested_location_id = ANY(v_allowed_locations)) THEN
            RAISE EXCEPTION 'Access denied: not authorized for the requested location'
                USING ERRCODE = '42501';
        END IF;
        RETURN ARRAY[p_requested_location_id];
    END IF;

    RETURN v_allowed_locations;
END;
$$;

ALTER FUNCTION public.resolve_caller_reporting_locations(uuid, text[], uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.resolve_caller_reporting_locations(uuid, text[], uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.resolve_caller_reporting_locations(uuid, text[], uuid) TO service_role;

-- ----------------------------------------------------------------------------
-- 3. Harden Direct Sales/Refund Table Privileges & Location-Scoped RLS
-- ----------------------------------------------------------------------------
ALTER TABLE public.sales ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sale_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sale_payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sale_returns ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sale_return_items ENABLE ROW LEVEL SECURITY;

-- Enforce least-privilege table grants (no anon access; authenticated read-only)
REVOKE ALL ON TABLE
    public.sales,
    public.sale_items,
    public.sale_payments,
    public.sale_returns,
    public.sale_return_items
FROM PUBLIC, anon, authenticated;

GRANT SELECT ON TABLE
    public.sales,
    public.sale_items,
    public.sale_payments,
    public.sale_returns,
    public.sale_return_items
TO authenticated;

GRANT ALL ON TABLE
    public.sales,
    public.sale_items,
    public.sale_payments,
    public.sale_returns,
    public.sale_return_items
TO service_role;

-- 3A. public.sales (requires sales.view + authorized location; insights.view excluded)
DROP POLICY IF EXISTS "sales_select_sales_view" ON public.sales;
CREATE POLICY "sales_select_sales_view" ON public.sales
FOR SELECT TO authenticated
USING (
    (business_id, location_id) IN (
        SELECT ual.business_id, ual.location_id
        FROM public.get_user_authorized_locations(ARRAY['sales.view']) AS ual
    )
);

-- 3B. public.sale_items (inherits parent sale tenant + location + sales.view)
DROP POLICY IF EXISTS "sale_items_select_sales_view" ON public.sale_items;
CREATE POLICY "sale_items_select_sales_view" ON public.sale_items
FOR SELECT TO authenticated
USING (
    EXISTS (
        SELECT 1
        FROM public.sales s
        WHERE s.id = sale_items.sale_id
          AND (s.business_id, s.location_id) IN (
              SELECT ual.business_id, ual.location_id
              FROM public.get_user_authorized_locations(ARRAY['sales.view']) AS ual
          )
    )
);

-- 3C. public.sale_payments (joins parent sale to enforce location + sales.view)
DROP POLICY IF EXISTS "sale_payments_select_sales_view" ON public.sale_payments;
CREATE POLICY "sale_payments_select_sales_view" ON public.sale_payments
FOR SELECT TO authenticated
USING (
    EXISTS (
        SELECT 1
        FROM public.sales s
        WHERE s.id = sale_payments.sale_id
          AND s.business_id = sale_payments.business_id
          AND (s.business_id, s.location_id) IN (
              SELECT ual.business_id, ual.location_id
              FROM public.get_user_authorized_locations(ARRAY['sales.view']) AS ual
          )
    )
);

-- 3D. public.sale_returns (requires sales.view OR sales.refund + authorized location)
DROP POLICY IF EXISTS "sale_returns_select" ON public.sale_returns;
CREATE POLICY "sale_returns_select" ON public.sale_returns
FOR SELECT TO authenticated
USING (
    (business_id, location_id) IN (
        SELECT ual.business_id, ual.location_id
        FROM public.get_user_authorized_locations(ARRAY['sales.view', 'sales.refund']) AS ual
    )
);

DROP POLICY IF EXISTS "sale_returns_insert" ON public.sale_returns;
CREATE POLICY "sale_returns_insert" ON public.sale_returns
FOR INSERT TO authenticated
WITH CHECK (
    (business_id, location_id) IN (
        SELECT ual.business_id, ual.location_id
        FROM public.get_user_authorized_locations(ARRAY['sales.refund']) AS ual
    )
);

-- 3E. public.sale_return_items (joins parent sale_return to enforce location + action grant)
DROP POLICY IF EXISTS "sale_return_items_select" ON public.sale_return_items;
CREATE POLICY "sale_return_items_select" ON public.sale_return_items
FOR SELECT TO authenticated
USING (
    EXISTS (
        SELECT 1
        FROM public.sale_returns sr
        WHERE sr.id = sale_return_items.return_id
          AND sr.business_id = sale_return_items.business_id
          AND (sr.business_id, sr.location_id) IN (
              SELECT ual.business_id, ual.location_id
              FROM public.get_user_authorized_locations(ARRAY['sales.view', 'sales.refund']) AS ual
          )
    )
);

DROP POLICY IF EXISTS "sale_return_items_insert" ON public.sale_return_items;
CREATE POLICY "sale_return_items_insert" ON public.sale_return_items
FOR INSERT TO authenticated
WITH CHECK (
    EXISTS (
        SELECT 1
        FROM public.sale_returns sr
        WHERE sr.id = sale_return_items.return_id
          AND sr.business_id = sale_return_items.business_id
          AND (sr.business_id, sr.location_id) IN (
              SELECT ual.business_id, ual.location_id
              FROM public.get_user_authorized_locations(ARRAY['sales.refund']) AS ual
          )
    )
);

-- ----------------------------------------------------------------------------
-- 4. Harden Reporting Views (security_invoker + security_barrier + Least Privilege)
-- ----------------------------------------------------------------------------
ALTER VIEW public.sale_reporting_transactions
    SET (security_invoker = true, security_barrier = true);

ALTER VIEW public.sale_reporting_events
    SET (security_invoker = true, security_barrier = true);

REVOKE ALL ON
    public.sale_reporting_transactions,
    public.sale_reporting_events
FROM PUBLIC, anon, authenticated;

GRANT SELECT ON
    public.sale_reporting_transactions,
    public.sale_reporting_events
TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. Hardened Reporting RPC 1: public.get_sales_reporting_summary(payload jsonb)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_sales_reporting_summary(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_business_id uuid;
    v_location_raw text;
    v_location_id uuid;
    v_allowed_locations uuid[];
    v_date_from text;
    v_date_to text;
    v_tz_name text;
    v_tz_offset_minutes integer;
    v_tz_interval interval;
    v_start_date date;
    v_end_date date;
    v_result jsonb;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    v_business_id := NULLIF(TRIM(COALESCE(payload->>'business_id', '')), '')::uuid;
    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    v_location_raw := NULLIF(TRIM(COALESCE(payload->>'location_id', '')), '');
    IF v_location_raw IS NOT NULL AND LOWER(v_location_raw) <> 'all' THEN
        v_location_id := v_location_raw::uuid;
    END IF;

    v_allowed_locations := public.resolve_caller_reporting_locations(
        v_business_id,
        ARRAY['sales.view', 'insights.view'],
        v_location_id
    );

    -- Resolve timezone strictly within authorized tenant/location scope
    v_tz_name := COALESCE(payload->>'timezone', '');
    IF v_tz_name = '' THEN
        IF v_location_id IS NOT NULL THEN
            SELECT timezone INTO v_tz_name
            FROM public.locations
            WHERE id = v_location_id
              AND business_id = v_business_id;
        END IF;
        IF v_tz_name IS NULL OR v_tz_name = '' THEN
            SELECT timezone INTO v_tz_name
            FROM public.business_profile_settings
            WHERE business_id = v_business_id;
        END IF;
    END IF;

    IF v_tz_name IS NULL OR v_tz_name = '' THEN
        v_tz_offset_minutes := COALESCE((payload->>'timezone_offset_minutes')::integer, 330);
        v_tz_interval := (v_tz_offset_minutes || ' minutes')::interval;
    ELSE
        v_tz_interval := NULL;
    END IF;

    v_date_from := NULLIF(TRIM(COALESCE(payload->>'date_from', '')), '');
    v_date_to := NULLIF(TRIM(COALESCE(payload->>'date_to', '')), '');

    IF v_date_from IS NULL THEN
        IF v_tz_interval IS NOT NULL THEN
            v_start_date := (now() AT TIME ZONE 'UTC' + v_tz_interval)::date;
        ELSE
            v_start_date := (now() AT TIME ZONE v_tz_name)::date;
        END IF;
    ELSE
        v_start_date := v_date_from::date;
    END IF;

    IF v_date_to IS NULL THEN
        v_end_date := v_start_date;
    ELSE
        v_end_date := v_date_to::date;
    END IF;

    WITH filtered_events AS (
        SELECT
            e.*,
            CASE
                WHEN v_tz_interval IS NOT NULL THEN (e.event_at AT TIME ZONE 'UTC' + v_tz_interval)::date
                ELSE (e.event_at AT TIME ZONE v_tz_name)::date
            END AS local_date
        FROM public.sale_reporting_events e
        WHERE e.business_id = v_business_id
          AND e.location_id = ANY(v_allowed_locations)
    ),
    period_events AS (
        SELECT *
        FROM filtered_events
        WHERE local_date >= v_start_date AND local_date <= v_end_date
    )
    SELECT jsonb_build_object(
        'business_id', v_business_id,
        'location_id', v_location_id,
        'date_from', v_start_date,
        'date_to', v_end_date,
        'gross_sales_minor', COALESCE(SUM(gross_sales_minor), 0)::bigint,
        'discount_minor', COALESCE(SUM(discount_minor), 0)::bigint,
        'returns_subtotal_minor', COALESCE(SUM(returns_subtotal_minor), 0)::bigint,
        'net_sales_minor', (COALESCE(SUM(gross_sales_minor), 0) - COALESCE(SUM(returns_subtotal_minor), 0))::bigint,
        'tax_collected_minor', COALESCE(SUM(tax_collected_minor), 0)::bigint,
        'tax_refunded_minor', COALESCE(SUM(tax_refunded_minor), 0)::bigint,
        'net_tax_minor', (COALESCE(SUM(tax_collected_minor), 0) - COALESCE(SUM(tax_refunded_minor), 0))::bigint,
        'gross_collected_minor', COALESCE(SUM(gross_collected_minor), 0)::bigint,
        'refund_total_minor', COALESCE(SUM(refund_total_minor), 0)::bigint,
        'net_collected_minor', (COALESCE(SUM(gross_collected_minor), 0) - COALESCE(SUM(refund_total_minor), 0))::bigint,
        'order_count', COALESCE(SUM(orders_count), 0)::integer,
        'return_count', COALESCE(SUM(returns_count), 0)::integer,
        'average_order_value_minor', CASE
            WHEN COALESCE(SUM(orders_count), 0) > 0 THEN (COALESCE(SUM(gross_collected_minor), 0) / SUM(orders_count))::bigint
            ELSE 0::bigint
        END,
        'items_sold', COALESCE(SUM(items_sold), 0)::integer,
        'items_returned', COALESCE(SUM(items_returned), 0)::integer
    ) INTO v_result
    FROM period_events;

    RETURN v_result;
END;
$$;

-- ----------------------------------------------------------------------------
-- 6. Hardened Reporting RPC 2: public.get_sales_reporting_series(payload jsonb)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_sales_reporting_series(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_business_id uuid;
    v_location_raw text;
    v_location_id uuid;
    v_allowed_locations uuid[];
    v_tz_name text;
    v_tz_offset_minutes integer;
    v_tz_interval interval;
    v_date_from text;
    v_date_to text;
    v_days integer;
    v_start_date date;
    v_end_date date;
    v_result jsonb;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    v_business_id := NULLIF(TRIM(COALESCE(payload->>'business_id', '')), '')::uuid;
    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    v_location_raw := NULLIF(TRIM(COALESCE(payload->>'location_id', '')), '');
    IF v_location_raw IS NOT NULL AND LOWER(v_location_raw) <> 'all' THEN
        v_location_id := v_location_raw::uuid;
    END IF;

    v_allowed_locations := public.resolve_caller_reporting_locations(
        v_business_id,
        ARRAY['sales.view', 'insights.view'],
        v_location_id
    );

    -- Resolve timezone strictly within authorized tenant/location scope
    v_tz_name := COALESCE(payload->>'timezone', '');
    IF v_tz_name = '' THEN
        IF v_location_id IS NOT NULL THEN
            SELECT timezone INTO v_tz_name
            FROM public.locations
            WHERE id = v_location_id
              AND business_id = v_business_id;
        END IF;
        IF v_tz_name IS NULL OR v_tz_name = '' THEN
            SELECT timezone INTO v_tz_name
            FROM public.business_profile_settings
            WHERE business_id = v_business_id;
        END IF;
    END IF;

    IF v_tz_name IS NULL OR v_tz_name = '' THEN
        v_tz_offset_minutes := COALESCE((payload->>'timezone_offset_minutes')::integer, 330);
        v_tz_interval := (v_tz_offset_minutes || ' minutes')::interval;
    ELSE
        v_tz_interval := NULL;
    END IF;

    v_date_from := NULLIF(TRIM(COALESCE(payload->>'date_from', '')), '');
    v_date_to := NULLIF(TRIM(COALESCE(payload->>'date_to', '')), '');
    v_days := COALESCE((payload->>'days')::integer, 7);

    IF v_date_to IS NULL THEN
        IF v_tz_interval IS NOT NULL THEN
            v_end_date := (now() AT TIME ZONE 'UTC' + v_tz_interval)::date;
        ELSE
            v_end_date := (now() AT TIME ZONE v_tz_name)::date;
        END IF;
    ELSE
        v_end_date := v_date_to::date;
    END IF;

    IF v_date_from IS NULL THEN
        v_start_date := v_end_date - (v_days - 1);
    ELSE
        v_start_date := v_date_from::date;
    END IF;

    WITH calendar AS (
        SELECT d::date AS bucket_date
        FROM generate_series(v_start_date, v_end_date, '1 day'::interval) d
    ),
    event_buckets AS (
        SELECT
            CASE
                WHEN v_tz_interval IS NOT NULL THEN (e.event_at AT TIME ZONE 'UTC' + v_tz_interval)::date
                ELSE (e.event_at AT TIME ZONE v_tz_name)::date
            END AS bucket_date,
            SUM(e.gross_sales_minor) AS gross_sales_minor,
            SUM(e.discount_minor) AS discount_minor,
            SUM(e.returns_subtotal_minor) AS returns_subtotal_minor,
            SUM(e.tax_collected_minor) AS tax_collected_minor,
            SUM(e.tax_refunded_minor) AS tax_refunded_minor,
            SUM(e.gross_collected_minor) AS gross_collected_minor,
            SUM(e.refund_total_minor) AS refund_total_minor,
            SUM(e.orders_count) AS order_count,
            SUM(e.returns_count) AS return_count
        FROM public.sale_reporting_events e
        WHERE e.business_id = v_business_id
          AND e.location_id = ANY(v_allowed_locations)
        GROUP BY 1
    )
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'date', to_char(c.bucket_date, 'Mon DD'),
                'full_date', to_char(c.bucket_date, 'YYYY-MM-DD'),
                'bucket_date', to_char(c.bucket_date, 'YYYY-MM-DD'),
                'gross_sales_minor', COALESCE(eb.gross_sales_minor, 0)::bigint,
                'discount_minor', COALESCE(eb.discount_minor, 0)::bigint,
                'returns_subtotal_minor', COALESCE(eb.returns_subtotal_minor, 0)::bigint,
                'net_sales_minor', (COALESCE(eb.gross_sales_minor, 0) - COALESCE(eb.returns_subtotal_minor, 0))::bigint,
                'tax_collected_minor', COALESCE(eb.tax_collected_minor, 0)::bigint,
                'tax_refunded_minor', COALESCE(eb.tax_refunded_minor, 0)::bigint,
                'net_tax_minor', (COALESCE(eb.tax_collected_minor, 0) - COALESCE(eb.tax_refunded_minor, 0))::bigint,
                'gross_collected_minor', COALESCE(eb.gross_collected_minor, 0)::bigint,
                'refund_total_minor', COALESCE(eb.refund_total_minor, 0)::bigint,
                'net_collected_minor', (COALESCE(eb.gross_collected_minor, 0) - COALESCE(eb.refund_total_minor, 0))::bigint,
                'orders_count', COALESCE(eb.order_count, 0)::integer,
                'returns_count', COALESCE(eb.return_count, 0)::integer
            )
            ORDER BY c.bucket_date ASC
        ),
        '[]'::jsonb
    ) INTO v_result
    FROM calendar c
    LEFT JOIN event_buckets eb ON eb.bucket_date = c.bucket_date;

    RETURN v_result;
END;
$$;

-- ----------------------------------------------------------------------------
-- 7. Hardened Reporting RPC 3: public.get_sales_reporting_transactions(payload jsonb)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_sales_reporting_transactions(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_business_id uuid;
    v_location_raw text;
    v_location_id uuid;
    v_allowed_locations uuid[];
    v_can_view_customers boolean := false;
    v_customer_id uuid;
    v_limit integer;
    v_offset integer;
    v_result jsonb;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    v_business_id := NULLIF(TRIM(COALESCE(payload->>'business_id', '')), '')::uuid;
    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    v_location_raw := NULLIF(TRIM(COALESCE(payload->>'location_id', '')), '');
    IF v_location_raw IS NOT NULL AND LOWER(v_location_raw) <> 'all' THEN
        v_location_id := v_location_raw::uuid;
    END IF;

    v_allowed_locations := public.resolve_caller_reporting_locations(
        v_business_id,
        ARRAY['sales.view'],
        v_location_id
    );

    v_can_view_customers := EXISTS (
        SELECT 1
        FROM public.get_user_authorized_locations(ARRAY['customers.view']) ual
        WHERE ual.business_id = v_business_id
          AND ual.location_id = ANY(v_allowed_locations)
    );

    v_customer_id := NULLIF(TRIM(COALESCE(payload->>'customer_id', '')), '')::uuid;
    IF v_customer_id IS NOT NULL AND NOT v_can_view_customers THEN
        RAISE EXCEPTION 'Permission denied: customers.view required for customer-filtered reporting'
            USING ERRCODE = '42501';
    END IF;
    v_limit := LEAST(GREATEST(COALESCE((payload->>'limit')::integer, 100), 0), 1000);
    v_offset := GREATEST(COALESCE((payload->>'offset')::integer, 0), 0);

    WITH scoped_transactions AS (
        SELECT
            t.sale_id,
            t.sale_number,
            t.business_id,
            t.location_id,
            loc.name AS location_name,
            CASE WHEN v_can_view_customers THEN t.customer_id ELSE NULL END AS customer_id,
            CASE WHEN v_can_view_customers THEN cust.name ELSE NULL END AS customer_name,
            CASE WHEN v_can_view_customers THEN cust.phone ELSE NULL END AS customer_phone,
            t.sale_status,
            t.completed_at,
            t.created_at,
            t.gross_subtotal_minor,
            t.discount_minor,
            t.sale_tax_minor,
            t.sale_total_minor,
            t.returned_subtotal_minor,
            t.returned_tax_minor,
            t.returned_total_minor,
            t.returned_quantity,
            t.purchased_quantity,
            t.remaining_quantity,
            t.net_sales_minor,
            t.net_tax_minor,
            t.net_collected_minor,
            t.return_state
        FROM public.sale_reporting_transactions t
        LEFT JOIN public.locations loc
          ON loc.id = t.location_id
         AND loc.business_id = v_business_id
        LEFT JOIN public.customers cust
          ON cust.id = t.customer_id
         AND cust.business_id = v_business_id
        WHERE t.business_id = v_business_id
          AND t.location_id = ANY(v_allowed_locations)
          AND (v_customer_id IS NULL OR t.customer_id = v_customer_id)
          AND t.sale_status IN ('completed', 'partially_refunded', 'refunded')
        ORDER BY t.created_at DESC, t.sale_id DESC
        LIMIT v_limit OFFSET v_offset
    )
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'sale_id', st.sale_id,
                'sale_number', st.sale_number,
                'business_id', st.business_id,
                'location_id', st.location_id,
                'location_name', st.location_name,
                'customer_id', st.customer_id,
                'customer_name', st.customer_name,
                'customer_phone', st.customer_phone,
                'sale_status', st.sale_status,
                'completed_at', st.completed_at,
                'created_at', st.created_at,
                'gross_subtotal_minor', st.gross_subtotal_minor,
                'discount_minor', st.discount_minor,
                'sale_tax_minor', st.sale_tax_minor,
                'sale_total_minor', st.sale_total_minor,
                'returned_subtotal_minor', st.returned_subtotal_minor,
                'returned_tax_minor', st.returned_tax_minor,
                'returned_total_minor', st.returned_total_minor,
                'returned_quantity', st.returned_quantity,
                'purchased_quantity', st.purchased_quantity,
                'remaining_quantity', st.remaining_quantity,
                'net_sales_minor', st.net_sales_minor,
                'net_tax_minor', st.net_tax_minor,
                'net_collected_minor', st.net_collected_minor,
                'return_state', st.return_state,
                'payments', COALESCE((
                    SELECT jsonb_agg(jsonb_build_object(
                        'payment_method', sp.payment_method,
                        'amount_minor', sp.amount_minor
                    ))
                    FROM public.sale_payments sp
                    WHERE sp.sale_id = st.sale_id
                      AND sp.business_id = v_business_id
                ), '[]'::jsonb),
                'items', COALESCE((
                    SELECT jsonb_agg(jsonb_build_object(
                        'id', si.id,
                        'product_id', si.product_id,
                        'variant_id', si.variant_id,
                        'product_name', si.product_name_snapshot,
                        'variant_title', si.variant_title_snapshot,
                        'sku', si.sku_snapshot,
                        'quantity', si.quantity,
                        'unit_price_minor', si.unit_price_minor,
                        'line_total_minor', si.line_total_minor,
                        'tax_minor', si.tax_minor
                    ))
                    FROM public.sale_items si
                    WHERE si.sale_id = st.sale_id
                ), '[]'::jsonb)
            )
            ORDER BY st.created_at DESC, st.sale_id DESC
        ),
        '[]'::jsonb
    ) INTO v_result
    FROM scoped_transactions st;

    RETURN v_result;
END;
$$;

-- ----------------------------------------------------------------------------
-- 8. Hardened Reporting RPC 4: public.get_customer_reporting_metrics(payload jsonb)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_customer_reporting_metrics(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_business_id uuid;
    v_location_raw text;
    v_location_id uuid;
    v_allowed_locations uuid[];
    v_allowed_customer_locations uuid[];
    v_customer_id uuid;
    v_result jsonb;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    v_business_id := NULLIF(TRIM(COALESCE(payload->>'business_id', '')), '')::uuid;
    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    v_location_raw := NULLIF(TRIM(COALESCE(payload->>'location_id', '')), '');
    IF v_location_raw IS NOT NULL AND LOWER(v_location_raw) <> 'all' THEN
        v_location_id := v_location_raw::uuid;
    END IF;

    v_allowed_locations := public.resolve_caller_reporting_locations(
        v_business_id,
        ARRAY['sales.view'],
        v_location_id
    );
    v_allowed_customer_locations := public.resolve_caller_reporting_locations(
        v_business_id,
        ARRAY['customers.view'],
        v_location_id
    );
    SELECT COALESCE(array_agg(loc), ARRAY[]::uuid[])
    INTO v_allowed_locations
    FROM unnest(v_allowed_locations) AS loc
    WHERE loc = ANY(v_allowed_customer_locations);

    v_customer_id := NULLIF(TRIM(COALESCE(payload->>'customer_id', '')), '')::uuid;

    WITH customer_summary AS (
        SELECT
            t.customer_id,
            COUNT(DISTINCT t.sale_id)::integer AS order_count,
            COALESCE(SUM(t.gross_subtotal_minor), 0)::bigint AS gross_purchases_minor,
            COALESCE(SUM(t.returned_subtotal_minor), 0)::bigint AS returned_subtotal_minor,
            COALESCE(SUM(t.net_sales_minor), 0)::bigint AS lifetime_spend_minor,
            COALESCE(SUM(t.sale_total_minor), 0)::bigint AS gross_charged_minor,
            COALESCE(SUM(t.returned_total_minor), 0)::bigint AS refund_total_minor,
            COALESCE(SUM(t.net_collected_minor), 0)::bigint AS net_collected_minor,
            COALESCE(SUM(CASE WHEN t.return_state <> 'none' THEN 1 ELSE 0 END), 0)::integer AS orders_with_returns,
            MAX(t.created_at) AS last_order_at
        FROM public.sale_reporting_transactions t
        WHERE t.business_id = v_business_id
          AND t.location_id = ANY(v_allowed_locations)
          AND t.customer_id IS NOT NULL
          AND (v_customer_id IS NULL OR t.customer_id = v_customer_id)
          AND t.sale_status IN ('completed', 'partially_refunded', 'refunded')
        GROUP BY t.customer_id
    )
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'customer_id', cs.customer_id,
                'order_count', cs.order_count,
                'gross_purchases_minor', cs.gross_purchases_minor,
                'returned_subtotal_minor', cs.returned_subtotal_minor,
                'lifetime_spend_minor', cs.lifetime_spend_minor,
                'gross_charged_minor', cs.gross_charged_minor,
                'refund_total_minor', cs.refund_total_minor,
                'net_collected_minor', cs.net_collected_minor,
                'orders_with_returns', cs.orders_with_returns,
                'last_order_at', cs.last_order_at
            )
            ORDER BY cs.customer_id
        ),
        '[]'::jsonb
    ) INTO v_result
    FROM customer_summary cs;

    RETURN v_result;
END;
$$;

-- ----------------------------------------------------------------------------
-- 9. Hardened Reporting RPC 5: public.get_sales_transactions(payload jsonb)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_sales_transactions(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_business_id uuid;
    v_location_raw text;
    v_location_id uuid;
    v_allowed_locations uuid[];
    v_required_permissions text[];
    v_can_view_customers boolean := false;
    v_type text;
    v_search text;
    v_limit integer;
    v_offset integer;
    v_date_from text;
    v_date_to text;
    v_tz_name text;
    v_tz_offset_minutes integer;
    v_tz_interval interval;
    v_total_count integer;
    v_rows jsonb;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    v_business_id := NULLIF(TRIM(COALESCE(payload->>'business_id', '')), '')::uuid;
    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    v_location_raw := NULLIF(TRIM(COALESCE(payload->>'location_id', '')), '');
    IF v_location_raw IS NOT NULL AND LOWER(v_location_raw) <> 'all' THEN
        v_location_id := v_location_raw::uuid;
    END IF;

    v_type := LOWER(COALESCE(payload->>'transaction_type', 'all'));
    IF v_type IN ('return', 'returns') THEN
        v_required_permissions := ARRAY['sales.view', 'sales.refund'];
    ELSE
        v_required_permissions := ARRAY['sales.view'];
    END IF;

    v_allowed_locations := public.resolve_caller_reporting_locations(
        v_business_id,
        v_required_permissions,
        v_location_id
    );
    v_can_view_customers := EXISTS (
        SELECT 1
        FROM public.get_user_authorized_locations(ARRAY['customers.view']) ual
        WHERE ual.business_id = v_business_id
          AND ual.location_id = ANY(v_allowed_locations)
    );

    v_search := LOWER(TRIM(COALESCE(payload->>'search', '')));
    v_limit := LEAST(GREATEST(COALESCE((payload->>'limit')::integer, 50), 0), 1000);
    v_offset := GREATEST(COALESCE((payload->>'offset')::integer, 0), 0);

    -- Resolve timezone strictly within authorized tenant/location scope
    v_tz_name := COALESCE(payload->>'timezone', '');
    IF v_tz_name = '' THEN
        IF v_location_id IS NOT NULL THEN
            SELECT timezone INTO v_tz_name
            FROM public.locations
            WHERE id = v_location_id
              AND business_id = v_business_id;
        END IF;
        IF v_tz_name IS NULL OR v_tz_name = '' THEN
            SELECT timezone INTO v_tz_name
            FROM public.business_profile_settings
            WHERE business_id = v_business_id;
        END IF;
    END IF;

    IF v_tz_name IS NULL OR v_tz_name = '' THEN
        v_tz_offset_minutes := COALESCE((payload->>'timezone_offset_minutes')::integer, 330);
        v_tz_interval := (v_tz_offset_minutes || ' minutes')::interval;
    ELSE
        BEGIN
            v_tz_interval := (timezone(v_tz_name, now()) - timezone('UTC', now()));
        EXCEPTION WHEN OTHERS THEN
            v_tz_interval := interval '330 minutes';
        END;
    END IF;

    v_date_from := NULLIF(TRIM(COALESCE(payload->>'date_from', '')), '');
    v_date_to := NULLIF(TRIM(COALESCE(payload->>'date_to', '')), '');

    WITH sales_events AS (
        SELECT
            'sale'::text AS event_type,
            s.id AS transaction_id,
            s.id AS sale_id,
            NULL::uuid AS return_id,
            s.sale_number AS number,
            s.created_at AS event_at,
            s.location_id,
            l.name AS location_name,
            CASE WHEN v_can_view_customers THEN s.customer_id ELSE NULL END AS customer_id,
            CASE WHEN v_can_view_customers THEN c.name ELSE NULL END AS customer_name,
            CASE WHEN v_can_view_customers THEN c.phone ELSE NULL END AS customer_phone,
            s.total_minor AS amount_minor,
            s.subtotal_minor,
            s.tax_minor,
            s.currency_code,
            s.status AS record_status,
            'fulfilled'::text AS fulfillment_status,
            'paid'::text AS payment_status,
            COALESCE(si_agg.total_quantity, 0)::integer AS items_count,
            COALESCE(si_agg.preview_titles, '[]'::jsonb) AS items_preview
        FROM public.sales s
        LEFT JOIN public.locations l
          ON l.id = s.location_id
         AND l.business_id = v_business_id
        LEFT JOIN public.customers c
          ON c.id = s.customer_id
         AND c.business_id = v_business_id
        LEFT JOIN (
            SELECT
                si.sale_id,
                SUM(si.quantity) AS total_quantity,
                jsonb_agg(
                    jsonb_build_object(
                        'name', si.product_name_snapshot,
                        'variant', si.variant_title_snapshot,
                        'quantity', si.quantity,
                        'sku', si.sku_snapshot
                    )
                ) AS preview_titles
            FROM public.sale_items si
            GROUP BY si.sale_id
        ) si_agg ON si_agg.sale_id = s.id
        WHERE s.business_id = v_business_id
          AND s.location_id = ANY(v_allowed_locations)
          AND s.status = 'completed'
          AND (v_date_from IS NULL OR (s.created_at AT TIME ZONE 'UTC' + v_tz_interval)::date >= v_date_from::date)
          AND (v_date_to IS NULL OR (s.created_at AT TIME ZONE 'UTC' + v_tz_interval)::date <= v_date_to::date)
    ),
    returns_events AS (
        SELECT
            'return'::text AS event_type,
            sr.id AS transaction_id,
            sr.sale_id,
            sr.id AS return_id,
            sr.return_number AS number,
            sr.created_at AS event_at,
            sr.location_id,
            l.name AS location_name,
            CASE WHEN v_can_view_customers THEN s.customer_id ELSE NULL END AS customer_id,
            CASE WHEN v_can_view_customers THEN c.name ELSE NULL END AS customer_name,
            CASE WHEN v_can_view_customers THEN c.phone ELSE NULL END AS customer_phone,
            -sr.refund_total_minor AS amount_minor,
            -sr.refund_subtotal_minor AS subtotal_minor,
            -sr.refund_tax_minor AS tax_minor,
            s.currency_code,
            sr.status AS record_status,
            'refunded'::text AS fulfillment_status,
            'refunded'::text AS payment_status,
            COALESCE(sri_agg.total_quantity, 0)::integer AS items_count,
            COALESCE(sri_agg.preview_titles, '[]'::jsonb) AS items_preview
        FROM public.sale_returns sr
        JOIN public.sales s
          ON s.id = sr.sale_id
         AND s.business_id = v_business_id
        LEFT JOIN public.locations l
          ON l.id = sr.location_id
         AND l.business_id = v_business_id
        LEFT JOIN public.customers c
          ON c.id = s.customer_id
         AND c.business_id = v_business_id
        LEFT JOIN (
            SELECT
                sri.return_id,
                SUM(sri.quantity) AS total_quantity,
                jsonb_agg(
                    jsonb_build_object(
                        'name', COALESCE(si.product_name_snapshot, 'Item'),
                        'variant', si.variant_title_snapshot,
                        'quantity', sri.quantity,
                        'sku', si.sku_snapshot,
                        'restock_condition', sri.restock_condition
                    )
                ) AS preview_titles
            FROM public.sale_return_items sri
            LEFT JOIN public.sale_items si ON si.id = sri.sale_item_id
            WHERE sri.business_id = v_business_id
            GROUP BY sri.return_id
        ) sri_agg ON sri_agg.return_id = sr.id
        WHERE sr.business_id = v_business_id
          AND sr.location_id = ANY(v_allowed_locations)
          AND sr.status = 'completed'
          AND (v_date_from IS NULL OR (sr.created_at AT TIME ZONE 'UTC' + v_tz_interval)::date >= v_date_from::date)
          AND (v_date_to IS NULL OR (sr.created_at AT TIME ZONE 'UTC' + v_tz_interval)::date <= v_date_to::date)
    ),
    all_events AS (
        SELECT * FROM sales_events WHERE v_type IN ('all', 'sales', 'sale')
        UNION ALL
        SELECT * FROM returns_events WHERE v_type IN ('all', 'returns', 'return')
    ),
    filtered_events AS (
        SELECT *
        FROM all_events
        WHERE (
            v_search = ''
            OR LOWER(number) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(customer_name, '')) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(customer_phone, '')) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(location_name, '')) LIKE ('%' || v_search || '%')
        )
    )
    SELECT
        (SELECT COUNT(*)::integer FROM filtered_events),
        COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'transaction_type', paginated.event_type,
                    'transaction_id', paginated.transaction_id,
                    'sale_id', paginated.sale_id,
                    'return_id', paginated.return_id,
                    'transaction_number', paginated.number,
                    'timestamp', paginated.event_at,
                    'location_id', paginated.location_id,
                    'location_name', paginated.location_name,
                    'customer_id', paginated.customer_id,
                    'customer_name', paginated.customer_name,
                    'customer_phone', paginated.customer_phone,
                    'transaction_amount_minor', paginated.amount_minor,
                    'subtotal_minor', paginated.subtotal_minor,
                    'tax_minor', paginated.tax_minor,
                    'currency_code', paginated.currency_code,
                    'display_status', paginated.record_status,
                    'fulfillment_status', paginated.fulfillment_status,
                    'payment_status', paginated.payment_status,
                    'items_count', paginated.items_count,
                    'items_preview', paginated.items_preview
                )
                ORDER BY paginated.event_at DESC, paginated.transaction_id DESC
            ),
            '[]'::jsonb
        )
    INTO v_total_count, v_rows
    FROM (
        SELECT *
        FROM filtered_events
        ORDER BY event_at DESC, transaction_id DESC
        LIMIT v_limit
        OFFSET v_offset
    ) paginated;

    RETURN jsonb_build_object(
        'success', true,
        'total_count', COALESCE(v_total_count, 0),
        'transactions', COALESCE(v_rows, '[]'::jsonb)
    );
END;
$$;

-- ----------------------------------------------------------------------------
-- 10. Hardened Reporting RPC 6: public.list_sale_returns(payload jsonb)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.list_sale_returns(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_business_id uuid;
    v_location_raw text;
    v_location_id uuid;
    v_allowed_locations uuid[];
    v_can_view_customers boolean := false;
    v_sale_id uuid;
    v_search text;
    v_limit integer;
    v_offset integer;
    v_total_count integer;
    v_rows jsonb;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    v_business_id := NULLIF(TRIM(COALESCE(payload->>'business_id', '')), '')::uuid;
    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    v_location_raw := NULLIF(TRIM(COALESCE(payload->>'location_id', '')), '');
    IF v_location_raw IS NOT NULL AND LOWER(v_location_raw) <> 'all' THEN
        v_location_id := v_location_raw::uuid;
    END IF;

    v_allowed_locations := public.resolve_caller_reporting_locations(
        v_business_id,
        ARRAY['sales.view', 'sales.refund'],
        v_location_id
    );
    v_can_view_customers := EXISTS (
        SELECT 1
        FROM public.get_user_authorized_locations(ARRAY['customers.view']) ual
        WHERE ual.business_id = v_business_id
          AND ual.location_id = ANY(v_allowed_locations)
    );

    v_sale_id := NULLIF(TRIM(COALESCE(payload->>'sale_id', '')), '')::uuid;
    v_search := LOWER(TRIM(COALESCE(payload->>'search', '')));
    v_limit := LEAST(GREATEST(COALESCE((payload->>'limit')::integer, 50), 0), 1000);
    v_offset := GREATEST(COALESCE((payload->>'offset')::integer, 0), 0);

    WITH return_aggregates AS (
        SELECT
            sri.return_id,
            SUM(sri.quantity)::integer AS items_count,
            jsonb_agg(
                jsonb_build_object(
                    'sale_item_id', sri.sale_item_id,
                    'product_name', COALESCE(si.product_name_snapshot, 'Item'),
                    'variant_title', si.variant_title_snapshot,
                    'sku', si.sku_snapshot,
                    'quantity', sri.quantity,
                    'restock_condition', sri.restock_condition,
                    'unit_price_minor', sri.unit_price_minor,
                    'tax_amount_minor', sri.tax_amount_minor,
                    'total_amount_minor', sri.total_amount_minor
                )
            ) AS items
        FROM public.sale_return_items sri
        LEFT JOIN public.sale_items si ON si.id = sri.sale_item_id
        WHERE sri.business_id = v_business_id
        GROUP BY sri.return_id
    ),
    raw_returns AS (
        SELECT
            sr.id,
            sr.business_id,
            sr.location_id,
            l.name AS location_name,
            sr.sale_id,
            s.sale_number,
            sr.return_number,
            sr.reason,
            sr.refund_subtotal_minor,
            sr.refund_tax_minor,
            sr.refund_total_minor,
            sr.refund_method,
            sr.status,
            sr.created_at,
            CASE WHEN v_can_view_customers THEN s.customer_id ELSE NULL END AS customer_id,
            CASE WHEN v_can_view_customers THEN cust.name ELSE NULL END AS customer_name,
            CASE WHEN v_can_view_customers THEN cust.phone ELSE NULL END AS customer_phone,
            COALESCE(ra.items_count, 0) AS items_count,
            COALESCE(ra.items, '[]'::jsonb) AS items
        FROM public.sale_returns sr
        JOIN public.sales s
          ON s.id = sr.sale_id
         AND s.business_id = v_business_id
        LEFT JOIN public.locations l
          ON l.id = sr.location_id
         AND l.business_id = v_business_id
        LEFT JOIN public.customers cust
          ON cust.id = s.customer_id
         AND cust.business_id = v_business_id
        LEFT JOIN return_aggregates ra ON ra.return_id = sr.id
        WHERE sr.business_id = v_business_id
          AND sr.location_id = ANY(v_allowed_locations)
          AND (v_sale_id IS NULL OR sr.sale_id = v_sale_id)
    ),
    filtered_returns AS (
        SELECT *
        FROM raw_returns
        WHERE (
            v_search = ''
            OR LOWER(return_number) LIKE ('%' || v_search || '%')
            OR LOWER(sale_number) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(customer_name, '')) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(customer_phone, '')) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(reason, '')) LIKE ('%' || v_search || '%')
        )
    )
    SELECT
        (SELECT COUNT(*)::integer FROM filtered_returns),
        COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'id', paginated.id,
                    'business_id', paginated.business_id,
                    'location_id', paginated.location_id,
                    'location_name', paginated.location_name,
                    'sale_id', paginated.sale_id,
                    'sale_number', paginated.sale_number,
                    'return_number', paginated.return_number,
                    'reason', paginated.reason,
                    'refund_subtotal_minor', paginated.refund_subtotal_minor,
                    'refund_tax_minor', paginated.refund_tax_minor,
                    'refund_total_minor', paginated.refund_total_minor,
                    'refund_method', paginated.refund_method,
                    'status', paginated.status,
                    'created_at', paginated.created_at,
                    'customer_id', paginated.customer_id,
                    'customer_name', paginated.customer_name,
                    'customer_phone', paginated.customer_phone,
                    'items_count', paginated.items_count,
                    'items', paginated.items
                )
                ORDER BY paginated.created_at DESC, paginated.id DESC
            ),
            '[]'::jsonb
        )
    INTO v_total_count, v_rows
    FROM (
        SELECT *
        FROM filtered_returns
        ORDER BY created_at DESC, id DESC
        LIMIT v_limit
        OFFSET v_offset
    ) paginated;

    RETURN jsonb_build_object(
        'success', true,
        'total_count', COALESCE(v_total_count, 0),
        'returns', COALESCE(v_rows, '[]'::jsonb)
    );
END;
$$;

-- ----------------------------------------------------------------------------
-- 11. Companion 042 Reporting RPCs: get_sales_overview_metrics & check_sales_returns_integrity
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_sales_overview_metrics(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_summary jsonb;
    v_series jsonb;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    v_summary := public.get_sales_reporting_summary(payload);
    v_series := public.get_sales_reporting_series(payload);

    RETURN jsonb_build_object(
        'success', true,
        'today', jsonb_build_object(
            'gross_sales_minor', (v_summary->>'gross_sales_minor')::bigint,
            'returns_subtotal_minor', (v_summary->>'returns_subtotal_minor')::bigint,
            'net_sales_minor', (v_summary->>'net_sales_minor')::bigint,
            'tax_minor', (v_summary->>'tax_collected_minor')::bigint,
            'refunded_tax_minor', (v_summary->>'tax_refunded_minor')::bigint,
            'gross_charged_minor', (v_summary->>'gross_collected_minor')::bigint,
            'refund_total_minor', (v_summary->>'refund_total_minor')::bigint,
            'net_collected_minor', (v_summary->>'net_collected_minor')::bigint,
            'orders_count', (v_summary->>'order_count')::integer,
            'returns_count', (v_summary->>'return_count')::integer,
            'aov_minor', (v_summary->>'average_order_value_minor')::bigint
        ),
        'chart', v_series
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.check_sales_returns_integrity(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_business_id uuid;
    v_location_raw text;
    v_location_id uuid;
    v_allowed_locations uuid[];
    v_over_returns_count integer;
    v_excess_refund_count integer;
    v_orphan_items_count integer;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    v_business_id := NULLIF(TRIM(COALESCE(payload->>'business_id', '')), '')::uuid;
    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    v_location_raw := NULLIF(TRIM(COALESCE(payload->>'location_id', '')), '');
    IF v_location_raw IS NOT NULL AND LOWER(v_location_raw) <> 'all' THEN
        v_location_id := v_location_raw::uuid;
    END IF;

    v_allowed_locations := public.resolve_caller_reporting_locations(
        v_business_id,
        ARRAY['sales.view'],
        v_location_id
    );

    SELECT COUNT(*)::integer INTO v_over_returns_count
    FROM public.sale_reporting_transactions
    WHERE business_id = v_business_id
      AND location_id = ANY(v_allowed_locations)
      AND returned_quantity > purchased_quantity;

    SELECT COUNT(*)::integer INTO v_excess_refund_count
    FROM public.sale_reporting_transactions
    WHERE business_id = v_business_id
      AND location_id = ANY(v_allowed_locations)
      AND returned_total_minor > sale_total_minor;

    SELECT COUNT(*)::integer INTO v_orphan_items_count
    FROM public.sale_return_items sri
    JOIN public.sale_returns sr
      ON sr.id = sri.return_id
     AND sr.business_id = v_business_id
    LEFT JOIN public.sale_items si
      ON si.id = sri.sale_item_id
     AND si.sale_id = sr.sale_id
    WHERE sri.business_id = v_business_id
      AND sr.location_id = ANY(v_allowed_locations)
      AND si.id IS NULL;

    RETURN jsonb_build_object(
        'business_id', v_business_id,
        'passed', (v_over_returns_count = 0 AND v_excess_refund_count = 0 AND v_orphan_items_count = 0),
        'over_returns_count', v_over_returns_count,
        'excess_refund_count', v_excess_refund_count,
        'orphan_items_count', v_orphan_items_count
    );
END;
$$;

-- ----------------------------------------------------------------------------
-- 12. Ownership & Least-Privilege Function ACLs
-- ----------------------------------------------------------------------------
ALTER FUNCTION public.get_sales_reporting_summary(jsonb) OWNER TO postgres;
ALTER FUNCTION public.get_sales_reporting_series(jsonb) OWNER TO postgres;
ALTER FUNCTION public.get_sales_reporting_transactions(jsonb) OWNER TO postgres;
ALTER FUNCTION public.get_customer_reporting_metrics(jsonb) OWNER TO postgres;
ALTER FUNCTION public.get_sales_transactions(jsonb) OWNER TO postgres;
ALTER FUNCTION public.list_sale_returns(jsonb) OWNER TO postgres;
ALTER FUNCTION public.get_sales_overview_metrics(jsonb) OWNER TO postgres;
ALTER FUNCTION public.check_sales_returns_integrity(jsonb) OWNER TO postgres;

REVOKE ALL ON FUNCTION
    public.get_sales_reporting_summary(jsonb),
    public.get_sales_reporting_series(jsonb),
    public.get_sales_reporting_transactions(jsonb),
    public.get_customer_reporting_metrics(jsonb),
    public.get_sales_transactions(jsonb),
    public.list_sale_returns(jsonb),
    public.get_sales_overview_metrics(jsonb),
    public.check_sales_returns_integrity(jsonb)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
    public.get_sales_reporting_summary(jsonb),
    public.get_sales_reporting_series(jsonb),
    public.get_sales_reporting_transactions(jsonb),
    public.get_customer_reporting_metrics(jsonb),
    public.get_sales_transactions(jsonb),
    public.list_sale_returns(jsonb),
    public.get_sales_overview_metrics(jsonb),
    public.check_sales_returns_integrity(jsonb)
TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 13. Post-Install Security Invariant Assertions
-- ----------------------------------------------------------------------------
DO $verify$
DECLARE
    v_fn text;
    v_tbl text;
    v_view text;
    v_opts text[];
BEGIN
    FOREACH v_fn IN ARRAY ARRAY[
        'public.get_sales_reporting_summary(jsonb)',
        'public.get_sales_reporting_series(jsonb)',
        'public.get_sales_reporting_transactions(jsonb)',
        'public.get_customer_reporting_metrics(jsonb)',
        'public.get_sales_transactions(jsonb)',
        'public.list_sale_returns(jsonb)',
        'public.get_sales_overview_metrics(jsonb)',
        'public.check_sales_returns_integrity(jsonb)'
    ] LOOP
        IF has_function_privilege('anon', v_fn, 'EXECUTE') IS NOT FALSE THEN
            RAISE EXCEPTION 'Invariant failed: anon retains EXECUTE on %', v_fn;
        END IF;
        IF has_function_privilege('authenticated', v_fn, 'EXECUTE') IS NOT TRUE THEN
            RAISE EXCEPTION 'Invariant failed: authenticated lacks EXECUTE on %', v_fn;
        END IF;
    END LOOP;

    IF has_function_privilege('anon', 'public.resolve_caller_reporting_locations(uuid,text[],uuid)', 'EXECUTE') IS NOT FALSE
       OR has_function_privilege('authenticated', 'public.resolve_caller_reporting_locations(uuid,text[],uuid)', 'EXECUTE') IS NOT FALSE THEN
        RAISE EXCEPTION 'Invariant failed: resolve_caller_reporting_locations must not be executable by anon or authenticated';
    END IF;

    FOREACH v_tbl IN ARRAY ARRAY['sales', 'sale_items', 'sale_payments', 'sale_returns', 'sale_return_items'] LOOP
        IF NOT EXISTS (
            SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE n.nspname = 'public' AND c.relname = v_tbl AND c.relrowsecurity = true
        ) THEN
            RAISE EXCEPTION 'Invariant failed: RLS not enabled on public.%', v_tbl;
        END IF;
        IF has_table_privilege('anon', 'public.' || v_tbl, 'SELECT') IS NOT FALSE THEN
            RAISE EXCEPTION 'Invariant failed: anon retains SELECT on public.%', v_tbl;
        END IF;
        IF has_table_privilege('authenticated', 'public.' || v_tbl, 'SELECT') IS NOT TRUE THEN
            RAISE EXCEPTION 'Invariant failed: authenticated lacks SELECT on public.%', v_tbl;
        END IF;
    END LOOP;

    FOREACH v_view IN ARRAY ARRAY['sale_reporting_events', 'sale_reporting_transactions'] LOOP
        SELECT c.reloptions INTO v_opts
        FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = 'public' AND c.relname = v_view AND c.relkind = 'v';
        IF v_opts IS NULL OR NOT ('security_invoker=true' = ANY(v_opts)) THEN
            RAISE EXCEPTION 'Invariant failed: public.% missing security_invoker=true', v_view;
        END IF;
        IF has_table_privilege('anon', 'public.' || v_view, 'SELECT') IS NOT FALSE THEN
            RAISE EXCEPTION 'Invariant failed: anon retains SELECT on public.%', v_view;
        END IF;
        IF has_table_privilege('authenticated', 'public.' || v_view, 'SELECT') IS NOT TRUE THEN
            RAISE EXCEPTION 'Invariant failed: authenticated lacks SELECT on public.%', v_view;
        END IF;
    END LOOP;
END;
$verify$;
