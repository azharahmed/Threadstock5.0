-- =============================================================================
-- Migration 086: Real Session Management RPCs & Private Product Media Hardening
-- =============================================================================
-- 1. Adds server-authoritative session inspection and revocation RPCs:
--      - public.get_user_sessions()
--      - public.revoke_user_session(session_id uuid)
--    Both are SECURITY DEFINER with fixed search_path, strictly scoped to
--    auth.uid(), and revoke refresh tokens + expire auth.sessions.not_after
--    without hard-deleting auth rows.
-- 2. Hardens the `product-media` storage bucket:
--      - Sets `public = false` so anonymous public URLs can no longer read
--        tenant imagery.
--      - Adds SECURITY DEFINER tenant-membership/permission path validators
--        (`can_read_business_media`, `can_manage_business_media`) enforcing
--        strict UUID v4/tenant folder prefixes and rejecting path traversal.
--      - Replaces `storage.objects` policies for `product-media` to scope
--        SELECT/INSERT/UPDATE/DELETE strictly to `authenticated` tenant users.
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. Storage Tenant Path Guards
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.can_read_business_media(p_object_name text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_user_id uuid;
    v_prefix text;
    v_business_id uuid;
BEGIN
    v_user_id := (SELECT auth.uid());
    IF v_user_id IS NULL OR p_object_name IS NULL THEN
        RETURN false;
    END IF;

    -- Reject path traversal or root-level objects without a tenant folder.
    IF position('/' IN p_object_name) = 0 OR position('..' IN p_object_name) > 0 THEN
        RETURN false;
    END IF;

    v_prefix := split_part(p_object_name, '/', 1);
    IF v_prefix !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
        RETURN false;
    END IF;

    v_business_id := v_prefix::uuid;

    RETURN EXISTS (
        SELECT 1
        FROM public.businesses b
        WHERE b.id = v_business_id
          AND b.owner_user_id = v_user_id
    ) OR EXISTS (
        SELECT 1
        FROM public.memberships m
        WHERE m.business_id = v_business_id
          AND m.user_id = v_user_id
          AND m.status = 'active'
    );
END;
$$;

REVOKE ALL ON FUNCTION public.can_read_business_media(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_read_business_media(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.can_manage_business_media(p_object_name text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_user_id uuid;
    v_prefix text;
    v_second text;
    v_business_id uuid;
BEGIN
    v_user_id := (SELECT auth.uid());
    IF v_user_id IS NULL OR p_object_name IS NULL THEN
        RETURN false;
    END IF;

    IF position('/' IN p_object_name) = 0 OR position('..' IN p_object_name) > 0 THEN
        RETURN false;
    END IF;

    v_prefix := split_part(p_object_name, '/', 1);
    IF v_prefix !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
        RETURN false;
    END IF;

    v_business_id := v_prefix::uuid;
    v_second := split_part(p_object_name, '/', 2);

    IF v_second = 'company' THEN
        RETURN public.has_business_permission(v_business_id, 'settings.manage')
            OR public.has_business_permission(v_business_id, 'inventory.manage');
    END IF;

    RETURN public.has_business_permission(v_business_id, 'inventory.manage');
END;
$$;

REVOKE ALL ON FUNCTION public.can_manage_business_media(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_manage_business_media(text) TO authenticated;

-- -----------------------------------------------------------------------------
-- 2. Harden `product-media` Bucket & Storage RLS Policies
-- -----------------------------------------------------------------------------
UPDATE storage.buckets
SET public = false
WHERE id = 'product-media';

DROP POLICY IF EXISTS product_media_storage_select ON storage.objects;
DROP POLICY IF EXISTS product_media_storage_insert ON storage.objects;
DROP POLICY IF EXISTS product_media_storage_update ON storage.objects;
DROP POLICY IF EXISTS product_media_storage_delete ON storage.objects;

CREATE POLICY product_media_storage_select
    ON storage.objects
    FOR SELECT
    TO authenticated
    USING (
        bucket_id = 'product-media'
        AND public.can_read_business_media(name)
    );

CREATE POLICY product_media_storage_insert
    ON storage.objects
    FOR INSERT
    TO authenticated
    WITH CHECK (
        bucket_id = 'product-media'
        AND public.can_manage_business_media(name)
    );

CREATE POLICY product_media_storage_update
    ON storage.objects
    FOR UPDATE
    TO authenticated
    USING (
        bucket_id = 'product-media'
        AND public.can_manage_business_media(name)
    )
    WITH CHECK (
        bucket_id = 'product-media'
        AND public.can_manage_business_media(name)
    );

CREATE POLICY product_media_storage_delete
    ON storage.objects
    FOR DELETE
    TO authenticated
    USING (
        bucket_id = 'product-media'
        AND public.can_manage_business_media(name)
    );

-- -----------------------------------------------------------------------------
-- 3. Real User Session Management RPCs
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_user_sessions()
RETURNS TABLE (
    id uuid,
    user_id uuid,
    created_at timestamptz,
    updated_at timestamptz,
    refreshed_at timestamptz,
    not_after timestamptz,
    user_agent text,
    ip text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_user_id uuid;
BEGIN
    v_user_id := (SELECT auth.uid());
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required to inspect active sessions.'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        s.id,
        s.user_id,
        s.created_at,
        s.updated_at,
        CASE
            WHEN s.refreshed_at IS NOT NULL THEN (s.refreshed_at AT TIME ZONE 'UTC')
            ELSE NULL
        END AS refreshed_at,
        s.not_after,
        s.user_agent,
        CASE
            WHEN s.ip IS NOT NULL THEN host(s.ip)
            ELSE NULL
        END AS ip
    FROM auth.sessions s
    WHERE s.user_id = v_user_id
      AND (s.not_after IS NULL OR s.not_after > pg_catalog.now())
    ORDER BY COALESCE(
        CASE WHEN s.refreshed_at IS NOT NULL THEN (s.refreshed_at AT TIME ZONE 'UTC') END,
        s.updated_at,
        s.created_at
    ) DESC
    LIMIT 50;
END;
$$;

REVOKE ALL ON FUNCTION public.get_user_sessions() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_user_sessions() TO authenticated;

CREATE OR REPLACE FUNCTION public.revoke_user_session(session_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_user_id uuid;
    v_owned boolean;
BEGIN
    v_user_id := (SELECT auth.uid());
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required to revoke sessions.'
            USING ERRCODE = '42501';
    END IF;

    IF revoke_user_session.session_id IS NULL THEN
        RAISE EXCEPTION 'session_id is required.'
            USING ERRCODE = '22023';
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM auth.sessions s
        WHERE s.id = revoke_user_session.session_id
          AND s.user_id = v_user_id
    ) INTO v_owned;

    IF NOT v_owned THEN
        RAISE EXCEPTION 'Session not found or does not belong to the authenticated user.'
            USING ERRCODE = '42501';
    END IF;

    -- Revoke all active refresh tokens associated with this session.
    UPDATE auth.refresh_tokens rt
    SET revoked = true,
        updated_at = pg_catalog.now()
    WHERE rt.session_id = revoke_user_session.session_id
      AND rt.user_id = v_user_id::text
      AND coalesce(rt.revoked, false) = false;

    -- Expire the session cleanly via not_after without deleting auth audit rows.
    UPDATE auth.sessions s
    SET not_after = LEAST(COALESCE(s.not_after, pg_catalog.now()), pg_catalog.now()),
        updated_at = pg_catalog.now()
    WHERE s.id = revoke_user_session.session_id
      AND s.user_id = v_user_id;

    RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION public.revoke_user_session(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.revoke_user_session(uuid) TO authenticated;

COMMIT;
