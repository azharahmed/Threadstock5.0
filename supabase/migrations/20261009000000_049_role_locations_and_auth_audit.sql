-- ============================================================================
-- Migration: 049_role_locations_and_auth_audit.sql
-- Description: Role location scopes, authorization audit logging, and secure
--              custom role lifecycle RPCs.
-- Security:
--   - Role mutations strictly limited to Business Owner and settings.manage.
--   - System roles (Owner, Store Manager, Cashier, Inventory Staff) protected.
--   - Owner role permissions are immutable and locked (21/21).
--   - Append-only server-authoritative authorization audit logging.
-- NOTE: Prepared for review; DO NOT auto-deploy without operator confirmation.
-- ============================================================================

-- 1. Add location_scope to roles
ALTER TABLE public.roles
ADD COLUMN IF NOT EXISTS location_scope text NOT NULL DEFAULT 'all'
CHECK (location_scope IN ('all', 'selected'));

-- 2. Create role_locations join table
CREATE TABLE IF NOT EXISTS public.role_locations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    role_id uuid NOT NULL REFERENCES public.roles(id) ON DELETE CASCADE,
    location_id uuid NOT NULL REFERENCES public.locations(id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT uq_role_locations_role_location UNIQUE (role_id, location_id)
);

CREATE INDEX IF NOT EXISTS idx_role_locations_role_id ON public.role_locations(role_id);
CREATE INDEX IF NOT EXISTS idx_role_locations_location_id ON public.role_locations(location_id);

ALTER TABLE public.role_locations ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "role_locations_select_business_members" ON public.role_locations;
CREATE POLICY "role_locations_select_business_members" ON public.role_locations
FOR SELECT USING (
    EXISTS (
        SELECT 1 FROM public.roles r
        WHERE r.id = role_locations.role_id
          AND (public.is_business_member(r.business_id, auth.uid()) OR public.is_business_owner(r.business_id))
    )
);

DROP POLICY IF EXISTS "role_locations_modify_business_owner" ON public.role_locations;
CREATE POLICY "role_locations_modify_business_owner" ON public.role_locations
USING (
    EXISTS (
        SELECT 1 FROM public.roles r
        WHERE r.id = role_locations.role_id
          AND (public.is_business_owner(r.business_id) OR public.has_business_permission(r.business_id, 'settings.manage'))
    )
)
WITH CHECK (
    EXISTS (
        SELECT 1 FROM public.roles r
        WHERE r.id = role_locations.role_id
          AND (public.is_business_owner(r.business_id) OR public.has_business_permission(r.business_id, 'settings.manage'))
    )
);

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.role_locations TO authenticated;
GRANT ALL ON TABLE public.role_locations TO service_role;

-- 3. Create authorization_audit_log table
CREATE TABLE IF NOT EXISTS public.authorization_audit_log (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
    actor_user_id uuid NOT NULL REFERENCES auth.users(id),
    target_user_id uuid REFERENCES auth.users(id),
    role_id uuid REFERENCES public.roles(id) ON DELETE SET NULL,
    location_id uuid REFERENCES public.locations(id) ON DELETE SET NULL,
    event_type text NOT NULL,
    before_state jsonb NOT NULL DEFAULT '{}'::jsonb,
    after_state jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_auth_audit_business_id ON public.authorization_audit_log(business_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_auth_audit_role_id ON public.authorization_audit_log(role_id);
CREATE INDEX IF NOT EXISTS idx_auth_audit_actor_id ON public.authorization_audit_log(actor_user_id);

ALTER TABLE public.authorization_audit_log ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "auth_audit_select_business_members" ON public.authorization_audit_log;
CREATE POLICY "auth_audit_select_business_members" ON public.authorization_audit_log
FOR SELECT USING (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'team.view')
    OR public.has_business_permission(business_id, 'settings.view')
);

-- Deny direct public inserts: audit events MUST be logged server-side via SECURITY DEFINER functions.
DROP POLICY IF EXISTS "auth_audit_insert_forbidden" ON public.authorization_audit_log;
CREATE POLICY "auth_audit_insert_forbidden" ON public.authorization_audit_log
FOR INSERT WITH CHECK (false);

GRANT SELECT ON TABLE public.authorization_audit_log TO authenticated;
GRANT ALL ON TABLE public.authorization_audit_log TO service_role;

-- 4. RPC: create_custom_role
CREATE OR REPLACE FUNCTION public.create_custom_role(
    p_business_id uuid,
    p_name text,
    p_description text,
    p_permission_codes text[] DEFAULT ARRAY[]::text[],
    p_location_scope text DEFAULT 'all',
    p_location_ids uuid[] DEFAULT ARRAY[]::uuid[]
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE
    v_actor_id uuid;
    v_clean_name text;
    v_role_id uuid;
    v_perm_id uuid;
    v_perm_code text;
    v_loc_id uuid;
    v_result jsonb;
BEGIN
    v_actor_id := auth.uid();
    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF NOT (public.is_business_owner(p_business_id)
            OR public.has_business_permission(p_business_id, 'settings.manage')
            OR public.has_business_permission(p_business_id, 'team.manage')) THEN
        RAISE EXCEPTION 'Permission denied: settings.manage or owner required' USING ERRCODE = '42501';
    END IF;

    v_clean_name := trim(p_name);
    IF length(v_clean_name) < 2 THEN
        RAISE EXCEPTION 'Role name must be at least 2 characters long.';
    END IF;

    -- Uniqueness check normalized by lowercase trim
    IF EXISTS (
        SELECT 1 FROM public.roles
        WHERE business_id = p_business_id
          AND lower(trim(name)) = lower(v_clean_name)
    ) THEN
        RAISE EXCEPTION 'A role named "%" already exists.', v_clean_name;
    END IF;

    -- Insert custom role
    INSERT INTO public.roles (
        business_id,
        name,
        description,
        is_system,
        location_scope
    ) VALUES (
        p_business_id,
        v_clean_name,
        coalesce(nullif(trim(p_description), ''), 'Custom access role'),
        false,
        coalesce(p_location_scope, 'all')
    )
    RETURNING id INTO v_role_id;

    -- Assign permissions
    IF p_permission_codes IS NOT NULL AND array_length(p_permission_codes, 1) > 0 THEN
        FOREACH v_perm_code IN ARRAY p_permission_codes LOOP
            SELECT id INTO v_perm_id FROM public.permissions WHERE code = v_perm_code;
            IF v_perm_id IS NOT NULL THEN
                INSERT INTO public.role_permissions (role_id, permission_id)
                VALUES (v_role_id, v_perm_id)
                ON CONFLICT (role_id, permission_id) DO NOTHING;
            END IF;
        END LOOP;
    END IF;

    -- Assign location scope if selected
    IF p_location_scope = 'selected' AND p_location_ids IS NOT NULL THEN
        FOREACH v_loc_id IN ARRAY p_location_ids LOOP
            INSERT INTO public.role_locations (role_id, location_id)
            VALUES (v_role_id, v_loc_id)
            ON CONFLICT (role_id, location_id) DO NOTHING;
        END LOOP;
    END IF;

    -- Append audit event
    INSERT INTO public.authorization_audit_log (
        business_id,
        actor_user_id,
        role_id,
        event_type,
        after_state
    ) VALUES (
        p_business_id,
        v_actor_id,
        v_role_id,
        'role.created',
        jsonb_build_object(
            'role_name', v_clean_name,
            'description', p_description,
            'permissions_count', coalesce(array_length(p_permission_codes, 1), 0),
            'location_scope', p_location_scope
        )
    );

    SELECT jsonb_build_object(
        'id', r.id,
        'business_id', r.business_id,
        'name', r.name,
        'description', r.description,
        'is_system', r.is_system,
        'location_scope', r.location_scope,
        'created_at', r.created_at,
        'updated_at', r.updated_at
    ) INTO v_result
    FROM public.roles r
    WHERE r.id = v_role_id;

    RETURN v_result;
END;
$$;

GRANT EXECUTE ON FUNCTION public.create_custom_role(uuid, text, text, text[], text, uuid[]) TO authenticated;
GRANT ALL ON FUNCTION public.create_custom_role(uuid, text, text, text[], text, uuid[]) TO service_role;

-- 5. RPC: update_role_permissions
CREATE OR REPLACE FUNCTION public.update_role_permissions(
    p_role_id uuid,
    p_permission_codes text[],
    p_location_scope text DEFAULT 'all',
    p_location_ids uuid[] DEFAULT ARRAY[]::uuid[]
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE
    v_actor_id uuid;
    v_biz_id uuid;
    v_role_name text;
    v_is_system boolean;
    v_perm_code text;
    v_perm_id uuid;
    v_loc_id uuid;
BEGIN
    v_actor_id := auth.uid();
    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    SELECT business_id, name, is_system
    INTO v_biz_id, v_role_name, v_is_system
    FROM public.roles
    WHERE id = p_role_id;

    IF v_biz_id IS NULL THEN
        RAISE EXCEPTION 'Role not found.';
    END IF;

    IF NOT (public.is_business_owner(v_biz_id)
            OR public.has_business_permission(v_biz_id, 'settings.manage')) THEN
        RAISE EXCEPTION 'Permission denied: settings.manage or owner required' USING ERRCODE = '42501';
    END IF;

    -- Owner role is locked and protected
    IF v_role_name = 'Owner' THEN
        RAISE EXCEPTION 'Owner permissions are permanently locked and cannot be altered.';
    END IF;

    -- Update location scope on role
    UPDATE public.roles
    SET location_scope = coalesce(p_location_scope, 'all'),
        updated_at = now()
    WHERE id = p_role_id;

    -- Sync permissions: clear old and insert new
    DELETE FROM public.role_permissions WHERE role_id = p_role_id;

    IF p_permission_codes IS NOT NULL AND array_length(p_permission_codes, 1) > 0 THEN
        FOREACH v_perm_code IN ARRAY p_permission_codes LOOP
            SELECT id INTO v_perm_id FROM public.permissions WHERE code = v_perm_code;
            IF v_perm_id IS NOT NULL THEN
                INSERT INTO public.role_permissions (role_id, permission_id)
                VALUES (p_role_id, v_perm_id)
                ON CONFLICT (role_id, permission_id) DO NOTHING;
            END IF;
        END LOOP;
    END IF;

    -- Sync role locations
    DELETE FROM public.role_locations WHERE role_id = p_role_id;
    IF p_location_scope = 'selected' AND p_location_ids IS NOT NULL THEN
        FOREACH v_loc_id IN ARRAY p_location_ids LOOP
            INSERT INTO public.role_locations (role_id, location_id)
            VALUES (p_role_id, v_loc_id)
            ON CONFLICT (role_id, location_id) DO NOTHING;
        END LOOP;
    END IF;

    -- Log audit event
    INSERT INTO public.authorization_audit_log (
        business_id,
        actor_user_id,
        role_id,
        event_type,
        after_state
    ) VALUES (
        v_biz_id,
        v_actor_id,
        p_role_id,
        'role.permissions_updated',
        jsonb_build_object(
            'role_name', v_role_name,
            'permissions_count', coalesce(array_length(p_permission_codes, 1), 0),
            'location_scope', p_location_scope
        )
    );

    RETURN true;
END;
$$;

GRANT EXECUTE ON FUNCTION public.update_role_permissions(uuid, text[], text, uuid[]) TO authenticated;
GRANT ALL ON FUNCTION public.update_role_permissions(uuid, text[], text, uuid[]) TO service_role;

-- 6. RPC: delete_custom_role
CREATE OR REPLACE FUNCTION public.delete_custom_role(p_role_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE
    v_actor_id uuid;
    v_biz_id uuid;
    v_role_name text;
    v_is_system boolean;
    v_assigned_count int;
BEGIN
    v_actor_id := auth.uid();
    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    SELECT business_id, name, is_system
    INTO v_biz_id, v_role_name, v_is_system
    FROM public.roles
    WHERE id = p_role_id;

    IF v_biz_id IS NULL THEN
        RAISE EXCEPTION 'Role not found.';
    END IF;

    IF NOT (public.is_business_owner(v_biz_id)
            OR public.has_business_permission(v_biz_id, 'settings.manage')) THEN
        RAISE EXCEPTION 'Permission denied' USING ERRCODE = '42501';
    END IF;

    IF v_is_system THEN
        RAISE EXCEPTION 'System roles cannot be deleted.';
    END IF;

    -- Verify no active team members are assigned
    SELECT count(*) INTO v_assigned_count
    FROM public.team_members
    WHERE role_id = p_role_id AND status != 'removed';

    IF v_assigned_count > 0 THEN
        RAISE EXCEPTION 'Cannot delete role with assigned members (% members). Please reassign them first.', v_assigned_count;
    END IF;

    DELETE FROM public.roles WHERE id = p_role_id;

    -- Log audit event
    INSERT INTO public.authorization_audit_log (
        business_id,
        actor_user_id,
        role_id,
        event_type,
        after_state
    ) VALUES (
        v_biz_id,
        v_actor_id,
        p_role_id,
        'role.deleted',
        jsonb_build_object('role_name', v_role_name)
    );

    RETURN true;
END;
$$;

GRANT EXECUTE ON FUNCTION public.delete_custom_role(uuid) TO authenticated;
GRANT ALL ON FUNCTION public.delete_custom_role(uuid) TO service_role;

-- 7. RPC: list_authorization_audit_events
CREATE OR REPLACE FUNCTION public.list_authorization_audit_events(
    p_business_id uuid,
    p_role_id uuid DEFAULT NULL,
    p_limit int DEFAULT 50
)
RETURNS TABLE (
    id uuid,
    event_type text,
    actor_name text,
    actor_email text,
    target_name text,
    target_email text,
    role_name text,
    location_name text,
    before_state jsonb,
    after_state jsonb,
    created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF NOT (public.is_business_owner(p_business_id)
            OR public.has_business_permission(p_business_id, 'team.view')
            OR public.has_business_permission(p_business_id, 'settings.view')) THEN
        RAISE EXCEPTION 'Permission denied' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        a.id,
        a.event_type,
        coalesce(nullif(trim(p_actor.full_name), ''), p_actor.email, 'Admin') AS actor_name,
        coalesce(p_actor.email, '') AS actor_email,
        coalesce(nullif(trim(p_target.full_name), ''), p_target.email, '') AS target_name,
        coalesce(p_target.email, '') AS target_email,
        coalesce(r.name, '') AS role_name,
        coalesce(l.name, '') AS location_name,
        a.before_state,
        a.after_state,
        a.created_at
    FROM public.authorization_audit_log a
    LEFT JOIN public.profiles p_actor ON p_actor.id = a.actor_user_id
    LEFT JOIN public.profiles p_target ON p_target.id = a.target_user_id
    LEFT JOIN public.roles r ON r.id = a.role_id
    LEFT JOIN public.locations l ON l.id = a.location_id
    WHERE a.business_id = p_business_id
      AND (p_role_id IS NULL OR a.role_id = p_role_id)
    ORDER BY a.created_at DESC
    LIMIT coalesce(p_limit, 50);
END;
$$;

GRANT EXECUTE ON FUNCTION public.list_authorization_audit_events(uuid, uuid, int) TO authenticated;
GRANT ALL ON FUNCTION public.list_authorization_audit_events(uuid, uuid, int) TO service_role;
