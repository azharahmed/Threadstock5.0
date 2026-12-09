-- =============================================================================
-- Migration 088: Edge Function PostgreSQL Rate Limiting (SEC-6) &
--                Product Media Bucket Upload Limits (SEC-7)
-- =============================================================================
-- 1. Replaces process-local isolate rate limiting for Edge Functions (such as
--    `places-search`) with a concurrency-safe, multi-isolate PostgreSQL-backed
--    rate limiter (`public.edge_function_rate_limits` +
--    `public.check_and_increment_edge_rate_limit`).
--    - Runs under the caller's authenticated JWT (no service_role needed).
--    - Strictly scoped to `(SELECT auth.uid())` with immutable search_path.
--    - Zero anonymous privileges; zero client write privileges.
-- 2. Enforces server-side upload limits on the private `product-media` bucket:
--    - `public = false`
--    - `file_size_limit = 10485760` (10 MB, matching ProductMediaRepository)
--    - `allowed_mime_types = ARRAY['image/jpeg', 'image/png', 'image/webp']`
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. PostgreSQL-Backed Edge Function Rate Limits (SEC-6)
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.edge_function_rate_limits (
    user_id uuid NOT NULL,
    endpoint text NOT NULL CHECK (char_length(endpoint) BETWEEN 1 AND 64),
    window_started_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
    request_count integer NOT NULL DEFAULT 1 CHECK (request_count >= 0),
    updated_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
    PRIMARY KEY (user_id, endpoint)
);

ALTER TABLE public.edge_function_rate_limits ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.edge_function_rate_limits FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.edge_function_rate_limits TO authenticated;

DROP POLICY IF EXISTS edge_function_rate_limits_select_own
    ON public.edge_function_rate_limits;

CREATE POLICY edge_function_rate_limits_select_own
    ON public.edge_function_rate_limits
    FOR SELECT
    TO authenticated
    USING (user_id = (SELECT auth.uid()));

CREATE OR REPLACE FUNCTION public.check_and_increment_edge_rate_limit(
    p_endpoint text,
    p_max_requests integer DEFAULT 60,
    p_window_seconds integer DEFAULT 60
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_user_id uuid;
    v_endpoint text;
    v_max_requests integer;
    v_window_seconds integer;
    v_now timestamptz := pg_catalog.now();
    v_window_started_at timestamptz;
    v_count integer;
    v_reset_at timestamptz;
    v_retry_after integer;
BEGIN
    v_user_id := (SELECT auth.uid());
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required for rate-limited endpoint.'
            USING ERRCODE = '42501';
    END IF;

    v_endpoint := btrim(COALESCE(p_endpoint, ''));
    IF v_endpoint = '' OR char_length(v_endpoint) > 64 THEN
        RAISE EXCEPTION 'Invalid rate-limit endpoint identifier.'
            USING ERRCODE = '22023';
    END IF;

    -- Clamp bounds defensively so callers cannot disable rate limiting.
    v_max_requests := LEAST(GREATEST(COALESCE(p_max_requests, 60), 1), 600);
    v_window_seconds := LEAST(GREATEST(COALESCE(p_window_seconds, 60), 10), 3600);

    INSERT INTO public.edge_function_rate_limits (
        user_id,
        endpoint,
        window_started_at,
        request_count,
        updated_at
    )
    VALUES (
        v_user_id,
        v_endpoint,
        v_now,
        1,
        v_now
    )
    ON CONFLICT (user_id, endpoint) DO UPDATE
    SET
        window_started_at = CASE
            WHEN public.edge_function_rate_limits.window_started_at
                 + pg_catalog.make_interval(secs => v_window_seconds) <= v_now
                THEN v_now
            ELSE public.edge_function_rate_limits.window_started_at
        END,
        request_count = CASE
            WHEN public.edge_function_rate_limits.window_started_at
                 + pg_catalog.make_interval(secs => v_window_seconds) <= v_now
                THEN 1
            ELSE public.edge_function_rate_limits.request_count + 1
        END,
        updated_at = v_now
    RETURNING window_started_at, request_count
    INTO v_window_started_at, v_count;

    v_reset_at := v_window_started_at + pg_catalog.make_interval(secs => v_window_seconds);
    v_retry_after := GREATEST(1, CEIL(EXTRACT(EPOCH FROM (v_reset_at - v_now)))::integer);

    RETURN jsonb_build_object(
        'allowed', v_count <= v_max_requests,
        'count', v_count,
        'limit', v_max_requests,
        'remaining', GREATEST(0, v_max_requests - v_count),
        'reset_at', v_reset_at,
        'retry_after_seconds', CASE WHEN v_count <= v_max_requests THEN 0 ELSE v_retry_after END
    );
END;
$$;

REVOKE ALL ON FUNCTION public.check_and_increment_edge_rate_limit(text, integer, integer)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.check_and_increment_edge_rate_limit(text, integer, integer)
    TO authenticated;

-- -----------------------------------------------------------------------------
-- 2. Enforce Server-Side Upload MIME & Size Limits on `product-media` (SEC-7)
-- -----------------------------------------------------------------------------
UPDATE storage.buckets
SET
    public = false,
    file_size_limit = 10485760,
    allowed_mime_types = ARRAY['image/jpeg', 'image/png', 'image/webp']
WHERE id = 'product-media';

COMMIT;
