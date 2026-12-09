-- Proposed only. The existing authorization predicates remain in the public RPCs.
BEGIN;

CREATE FUNCTION public.validate_custom_role_grant_input(
    p_business_id uuid, p_permission_codes text[], p_location_scope text, p_location_ids uuid[]
)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'public'
AS $validator$
DECLARE
    v_matching_locations int;
BEGIN
    IF coalesce(p_location_scope, 'all') NOT IN ('all', 'selected') THEN
        RAISE EXCEPTION 'Invalid role location scope.' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (
        SELECT 1 FROM unnest(p_permission_codes) AS requested(code)
        WHERE NOT EXISTS (SELECT 1 FROM public.permissions p WHERE p.code = requested.code)
    ) THEN
        RAISE EXCEPTION 'A requested grant does not exist.' USING ERRCODE = '22023';
    END IF;
    IF p_location_scope = 'selected' THEN
        IF array_position(p_location_ids, NULL::uuid) IS NOT NULL THEN
            RAISE EXCEPTION 'Invalid location assignment.' USING ERRCODE = '22023';
        END IF;
        SELECT count(*) INTO v_matching_locations
        FROM (
            SELECT l.id FROM public.locations l
            WHERE l.business_id = p_business_id AND l.id = ANY(p_location_ids)
            ORDER BY l.id FOR SHARE
        ) AS local_locations;
        IF v_matching_locations <> (SELECT count(DISTINCT id) FROM unnest(p_location_ids) AS requested(id)) THEN
            RAISE EXCEPTION 'A location does not belong to this business.' USING ERRCODE = '22023';
        END IF;
    END IF;
END;
$validator$;

REVOKE ALL ON FUNCTION public.validate_custom_role_grant_input(uuid,text[],text,uuid[]) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.create_custom_role(p_business_id uuid, p_name text, p_description text, p_permission_codes text[] DEFAULT ARRAY[]::text[], p_location_scope text DEFAULT 'all'::text, p_location_ids uuid[] DEFAULT ARRAY[]::uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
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
    IF v_clean_name IS NULL OR length(v_clean_name) < 2 THEN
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

    PERFORM public.validate_custom_role_grant_input(
        p_business_id, p_permission_codes, p_location_scope, p_location_ids
    );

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
$function$;

CREATE OR REPLACE FUNCTION public.update_role_permissions(p_role_id uuid, p_permission_codes text[], p_location_scope text DEFAULT 'all'::text, p_location_ids uuid[] DEFAULT ARRAY[]::uuid[])
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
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

    -- Serialize grant replacement against concurrent updates or deletion.
    SELECT name INTO v_role_name
    FROM public.roles
    WHERE id = p_role_id AND business_id = v_biz_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Role not found.' USING ERRCODE = 'P0002';
    END IF;

    -- Owner role is locked and protected
    IF lower(v_role_name) = 'owner' THEN
        RAISE EXCEPTION 'Owner permissions are permanently locked and cannot be altered.';
    END IF;

    PERFORM public.validate_custom_role_grant_input(
        v_biz_id, p_permission_codes, p_location_scope, p_location_ids
    );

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
$function$;

-- The audit FK must remain NULL after deletion. JSON retains historical identity.
CREATE FUNCTION public.delete_custom_role_confirmed(p_business_id uuid, p_role_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $confirmed_delete$
DECLARE
    v_actor_id uuid := auth.uid();
    v_role_name text;
    v_is_system boolean;
    v_audit_id uuid;
BEGIN
    IF v_actor_id IS NULL OR p_business_id IS NULL OR NOT (
        public.is_business_owner(p_business_id)
        OR public.has_business_permission(p_business_id, 'settings.manage')
    ) THEN
        RAISE EXCEPTION 'Permission denied' USING ERRCODE = '42501';
    END IF;

    SELECT r.name, r.is_system INTO v_role_name, v_is_system
    FROM public.roles r
    WHERE r.id = p_role_id AND r.business_id = p_business_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Role not found.' USING ERRCODE = 'P0002';
    END IF;
    IF v_is_system OR lower(v_role_name) = 'owner' THEN
        RAISE EXCEPTION 'System roles cannot be deleted.' USING ERRCODE = '22023';
    END IF;

    -- History rows in both tables retain restrictive foreign keys.
    IF EXISTS (SELECT 1 FROM public.team_members WHERE role_id = p_role_id)
        OR EXISTS (SELECT 1 FROM public.business_invitations WHERE role_id = p_role_id) THEN
        RAISE EXCEPTION 'This role is still referenced.' USING ERRCODE = '23503';
    END IF;

    DELETE FROM public.roles
    WHERE id = p_role_id AND business_id = p_business_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Role not deleted.' USING ERRCODE = 'P0002';
    END IF;

    INSERT INTO public.authorization_audit_log (
        business_id, actor_user_id, role_id, event_type, before_state, after_state
    ) VALUES (
        p_business_id, v_actor_id, NULL, 'role.deleted',
        jsonb_build_object('role_id', p_role_id, 'role_name', v_role_name),
        jsonb_build_object('role_id', p_role_id, 'role_name', v_role_name)
    )
    RETURNING id INTO v_audit_id;
    IF v_audit_id IS NULL THEN
        RAISE EXCEPTION 'Role deletion audit could not be recorded.';
    END IF;

    RETURN jsonb_build_object(
        'deleted', true, 'business_id', p_business_id, 'role_id', p_role_id,
        'role_name', v_role_name, 'actor_user_id', v_actor_id, 'event_type', 'role.deleted',
        'audit_event_id', v_audit_id
    );
END;
$confirmed_delete$;

REVOKE ALL ON FUNCTION public.delete_custom_role_confirmed(uuid,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_custom_role_confirmed(uuid,uuid) TO authenticated, service_role;

-- Keep the existing boolean endpoint compatible for earlier callers.
CREATE OR REPLACE FUNCTION public.delete_custom_role(p_role_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $legacy_delete$
DECLARE
    v_business_id uuid;
    v_receipt jsonb;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;
    SELECT business_id INTO v_business_id FROM public.roles WHERE id = p_role_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Role not found.' USING ERRCODE = 'P0002';
    END IF;
    v_receipt := public.delete_custom_role_confirmed(v_business_id, p_role_id);
    RETURN (v_receipt->>'deleted')::boolean;
END;
$legacy_delete$;

COMMIT;
