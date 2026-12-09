-- Proposed follow-up to migration 075. Existing assignments are not rewritten.
-- Lock 76 serializes role edits, assignments and invitation issuance/acceptance within each business.
BEGIN;

-- Internal delegation boundary for authenticated grant paths.
CREATE FUNCTION public.require_delegable_grants(
    p_business_id uuid, p_actor_id uuid, p_management_codes text[],
    p_permission_codes text[], p_location_scope text, p_location_ids uuid[]
)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_owner_id uuid;
    v_actor_role_id uuid;
    v_actor_scope text;
    v_actor_grants text[];
BEGIN
    SELECT owner_user_id INTO v_owner_id
    FROM public.businesses
    WHERE id = p_business_id
    FOR SHARE;

    IF p_actor_id IS NULL OR v_owner_id IS NULL THEN
        RAISE EXCEPTION 'The grantor no longer has authority in this business.' USING ERRCODE = '42501';
    END IF;
    IF p_actor_id = v_owner_id THEN
        RETURN;
    END IF;

    SELECT r.id, coalesce(r.location_scope, 'all')
      INTO v_actor_role_id, v_actor_scope
    FROM public.memberships m
    JOIN public.team_members tm ON tm.business_id = m.business_id AND tm.user_id = m.user_id
    JOIN public.roles r ON r.id = tm.role_id AND r.business_id = m.business_id
    WHERE m.business_id = p_business_id AND m.user_id = p_actor_id
      AND m.status = 'active' AND tm.status = 'active'
    FOR SHARE OF m, tm, r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'The grantor no longer has authority in this business.' USING ERRCODE = '42501';
    END IF;

    SELECT ARRAY(SELECT p.code
                 FROM public.role_permissions rp
                 JOIN public.permissions p ON p.id = rp.permission_id
                 WHERE rp.role_id = v_actor_role_id
                 FOR SHARE OF rp)
      INTO v_actor_grants;
    IF NOT (v_actor_grants && p_management_codes) THEN
        RAISE EXCEPTION 'The grantor no longer has permission to manage this access.' USING ERRCODE = '42501';
    END IF;
    IF NOT (coalesce(p_permission_codes, ARRAY[]::text[]) <@ v_actor_grants) THEN
        RAISE EXCEPTION 'You can grant only permissions you hold.' USING ERRCODE = '42501';
    END IF;

    IF v_actor_scope <> 'all' AND coalesce(p_location_scope, 'all') <> 'selected' THEN
        RAISE EXCEPTION 'You cannot grant All Locations from a location-limited role.' USING ERRCODE = '42501';
    END IF;
    IF EXISTS (
        SELECT 1
        FROM unnest(p_location_ids) AS requested(id)
        WHERE NOT EXISTS (
            SELECT 1 FROM public.locations l
            WHERE l.id = requested.id AND l.business_id = p_business_id AND l.status = 'active'
              AND (v_actor_scope = 'all' OR EXISTS (
                  SELECT 1 FROM public.role_locations rl
                  WHERE rl.role_id = v_actor_role_id AND rl.location_id = l.id
              ))
        )
    ) THEN
        RAISE EXCEPTION 'You can grant access only to locations within your scope.' USING ERRCODE = '42501';
    END IF;
END;
$function$;

CREATE FUNCTION public.require_delegable_role_assignment(
    p_business_id uuid, p_actor_id uuid, p_role_id uuid,
    p_is_invitation boolean, p_invitation_location_id uuid
)
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_role_name text;
    v_scope text;
    v_locations uuid[];
    v_permissions text[];
BEGIN
    SELECT r.name, coalesce(r.location_scope, 'all')
      INTO v_role_name, v_scope
    FROM public.roles r
    WHERE r.id = p_role_id AND r.business_id = p_business_id
    FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Role does not belong to this business' USING ERRCODE = '23503';
    END IF;
    -- The invitation location label does not narrow the role's operational access.
    SELECT ARRAY(SELECT rl.location_id FROM public.role_locations rl
                 WHERE rl.role_id = p_role_id AND v_scope = 'selected')
      INTO v_locations;
    IF p_is_invitation THEN
        IF p_invitation_location_id IS NULL THEN
            v_scope := 'all';
        ELSE
            v_locations := array_append(v_locations, p_invitation_location_id);
        END IF;
    END IF;
    SELECT ARRAY(SELECT p.code FROM public.role_permissions rp
                 JOIN public.permissions p ON p.id = rp.permission_id
                 WHERE rp.role_id = p_role_id)
      INTO v_permissions;

    IF lower(v_role_name) = 'owner' AND NOT EXISTS (
        SELECT 1 FROM public.businesses b WHERE b.id = p_business_id AND b.owner_user_id = p_actor_id
    ) THEN
        RAISE EXCEPTION 'Only the business owner may assign the Owner role.' USING ERRCODE = '42501';
    END IF;
    PERFORM public.require_delegable_grants(
        p_business_id, p_actor_id, ARRAY['team.manage'], v_permissions, v_scope, v_locations
    );
END;
$function$;

REVOKE ALL ON FUNCTION public.require_delegable_grants(uuid,uuid,text[],text[],text,uuid[]) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.require_delegable_role_assignment(uuid,uuid,uuid,boolean,uuid) FROM PUBLIC, anon, authenticated;

-- The old table policy allowed settings.manage to bypass the role RPC.
-- Preserve direct same-business owner writes and existing read policies.
ALTER POLICY role_locations_modify_business_owner ON public.role_locations
USING (EXISTS (
    SELECT 1 FROM public.roles r
    WHERE r.id = role_locations.role_id AND public.is_business_owner(r.business_id)
))
WITH CHECK (EXISTS (
    SELECT 1 FROM public.roles r
    JOIN public.locations l ON l.business_id = r.business_id
    WHERE r.id = role_locations.role_id AND l.id = role_locations.location_id
      AND public.is_business_owner(r.business_id)
));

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

    PERFORM pg_advisory_xact_lock(76, hashtext(p_business_id::text));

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

    PERFORM public.require_delegable_grants(
        p_business_id, v_actor_id, ARRAY['settings.manage', 'team.manage'], p_permission_codes, p_location_scope,
        CASE WHEN p_location_scope = 'selected' THEN p_location_ids END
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

    PERFORM pg_advisory_xact_lock(76, hashtext(v_biz_id::text));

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

    PERFORM public.require_delegable_grants(
        v_biz_id, v_actor_id, ARRAY['settings.manage'], p_permission_codes, p_location_scope,
        CASE WHEN p_location_scope = 'selected' THEN p_location_ids END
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

CREATE OR REPLACE FUNCTION public.update_team_member_role(p_business_id uuid, p_user_id uuid, p_role_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_caller_id uuid;
    v_actual_owner_id uuid;
    v_target_role_name text;
    v_is_actual_owner boolean;
BEGIN
    v_caller_id := auth.uid();
    IF v_caller_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF p_business_id IS NULL OR p_user_id IS NULL OR p_role_id IS NULL THEN
        RAISE EXCEPTION 'business_id, user_id, and role_id are required' USING ERRCODE = '22023';
    END IF;

    -- Granular RBAC Check: team.manage
    IF NOT public.has_business_permission(p_business_id, 'team.manage') THEN
        RAISE EXCEPTION 'Permission denied: team.manage required' USING ERRCODE = '42501';
    END IF;

    PERFORM pg_advisory_xact_lock(76, hashtext(p_business_id::text));

    SELECT b.owner_user_id INTO v_actual_owner_id
    FROM public.businesses b
    WHERE b.id = p_business_id;

    IF v_actual_owner_id IS NULL THEN
        RAISE EXCEPTION 'Business not found' USING ERRCODE = 'P0002';
    END IF;

    v_is_actual_owner := (v_actual_owner_id = v_caller_id);

    -- Protection 1: Non-owners cannot modify the actual owner's team row
    IF p_user_id = v_actual_owner_id AND NOT v_is_actual_owner THEN
        RAISE EXCEPTION 'Privilege escalation denied: cannot modify the business owner team assignment' USING ERRCODE = '42501';
    END IF;

    -- Verify target role exists in same business
    SELECT r.name INTO v_target_role_name
    FROM public.roles r
    WHERE r.id = p_role_id AND r.business_id = p_business_id;

    IF v_target_role_name IS NULL THEN
        RAISE EXCEPTION 'Role does not belong to this business' USING ERRCODE = '23503';
    END IF;

    -- Protection 2: Only actual owner can assign the Owner role
    IF v_target_role_name = 'Owner' AND NOT v_is_actual_owner THEN
        RAISE EXCEPTION 'Privilege escalation denied: only business owners can assign the Owner role' USING ERRCODE = '42501';
    END IF;

    -- Protection 4: Target user must have an active membership in the business
    IF NOT EXISTS (
        SELECT 1 FROM public.memberships m
        WHERE m.business_id = p_business_id AND m.user_id = p_user_id AND m.status = 'active'
    ) THEN
        RAISE EXCEPTION 'Target user does not have an active membership in this business' USING ERRCODE = '42501';
    END IF;

    PERFORM public.require_delegable_role_assignment(
        p_business_id, v_caller_id, p_role_id, false, NULL
    );

    -- Update or insert team_members record
    INSERT INTO public.team_members (
        business_id,
        user_id,
        role_id,
        status,
        updated_at
    ) VALUES (
        p_business_id,
        p_user_id,
        p_role_id,
        'active',
        now()
    )
    ON CONFLICT (business_id, user_id)
    DO UPDATE SET
        role_id = p_role_id,
        status = 'active',
        updated_at = now();

    RETURN jsonb_build_object(
        'success', true,
        'business_id', p_business_id,
        'user_id', p_user_id,
        'role_id', p_role_id,
        'role_name', v_target_role_name,
        'updated_at', now()
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_team_invitation(p_business_id uuid, p_email text, p_role_id uuid, p_location_id uuid DEFAULT NULL::uuid, p_expires_in_days integer DEFAULT 7, p_phone text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
DECLARE
    v_caller_id uuid;
    v_clean_email text;
    v_clean_phone text;
    v_raw_token text;
    v_token_hash text;
    v_invitation_id uuid;
    v_expires_at timestamptz;
    v_target_role_name text;
    v_is_actual_owner boolean;
BEGIN
    v_caller_id := auth.uid();
    IF v_caller_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF p_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    -- Granular RBAC Check: team.manage
    IF NOT public.has_business_permission(p_business_id, 'team.manage') THEN
        RAISE EXCEPTION 'Permission denied: team.manage required' USING ERRCODE = '42501';
    END IF;

    -- Role is strictly required for team invitations
    IF p_role_id IS NULL THEN
        RAISE EXCEPTION 'Role assignment is required for team invitations' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(76, hashtext(p_business_id::text));

    -- Validate role belongs to same business
    SELECT r.name INTO v_target_role_name
    FROM public.roles r
    WHERE r.id = p_role_id AND r.business_id = p_business_id;

    IF v_target_role_name IS NULL THEN
        RAISE EXCEPTION 'Role does not belong to this business' USING ERRCODE = '23503';
    END IF;

    v_is_actual_owner := public.is_business_owner(p_business_id);

    -- Delegation Protection 1: Only actual business owner may assign Owner role
    IF v_target_role_name = 'Owner' AND NOT v_is_actual_owner THEN
        RAISE EXCEPTION 'Privilege escalation denied: only business owners can assign the Owner role' USING ERRCODE = '42501';
    END IF;

    -- Validate location belongs to same business if provided
    IF p_location_id IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1 FROM public.locations
            WHERE id = p_location_id AND business_id = p_business_id
        ) THEN
            RAISE EXCEPTION 'Location does not belong to this business' USING ERRCODE = '23503';
        END IF;
    END IF;

    PERFORM public.require_delegable_role_assignment(
        p_business_id, v_caller_id, p_role_id, true, p_location_id
    );

    -- Normalize email
    v_clean_email := lower(trim(p_email));
    IF v_clean_email IS NULL OR length(v_clean_email) < 3 OR position('@' in v_clean_email) < 2 THEN
        RAISE EXCEPTION 'Invalid email address' USING ERRCODE = '22023';
    END IF;

    -- Normalize phone if provided
    IF p_phone IS NOT NULL AND length(trim(p_phone)) > 0 THEN
        v_clean_phone := trim(p_phone);
    ELSE
        v_clean_phone := NULL;
    END IF;

    -- Check if user is already an active member of this business
    IF EXISTS (
        SELECT 1
        FROM public.memberships m
        JOIN auth.users u ON u.id = m.user_id
        WHERE m.business_id = p_business_id
          AND lower(trim(u.email)) = v_clean_email
          AND m.status = 'active'
    ) THEN
        RAISE EXCEPTION 'User with this email is already an active member' USING ERRCODE = '23505';
    END IF;

    -- Fail-closed delegation protection: non-owners cannot invite or reactivate users with ANY existing membership
    IF NOT v_is_actual_owner THEN
        IF EXISTS (
            SELECT 1
            FROM public.memberships m
            JOIN auth.users u ON u.id = m.user_id
            WHERE m.business_id = p_business_id
              AND lower(trim(u.email)) = v_clean_email
        ) THEN
            RAISE EXCEPTION 'Privilege escalation denied: only business owners can re-invite or reactivate existing members' USING ERRCODE = '42501';
        END IF;
    END IF;

    -- Auto-expire any past-due pending invitations for this business & email
    UPDATE public.business_invitations
    SET status = 'expired', updated_at = now()
    WHERE business_id = p_business_id
      AND lower(trim(email)) = v_clean_email
      AND status = 'pending'
      AND expires_at <= now();

    -- Check for existing active pending invitation for this email in this business
    IF EXISTS (
        SELECT 1
        FROM public.business_invitations
        WHERE business_id = p_business_id
          AND lower(trim(email)) = v_clean_email
          AND status = 'pending'
          AND expires_at > now()
    ) THEN
        RAISE EXCEPTION 'A pending invitation already exists for this email' USING ERRCODE = '23505';
    END IF;

    -- Check for existing active pending invitation for this phone if provided
    IF v_clean_phone IS NOT NULL AND EXISTS (
        SELECT 1
        FROM public.business_invitations
        WHERE business_id = p_business_id
          AND phone = v_clean_phone
          AND status = 'pending'
          AND expires_at > now()
    ) THEN
        RAISE EXCEPTION 'A pending invitation already exists for this mobile number' USING ERRCODE = '23505';
    END IF;

    -- Calculate expiration (NULL, 0, or negative -> default 7 days)
    IF p_expires_in_days IS NULL OR p_expires_in_days <= 0 THEN
        p_expires_in_days := 7;
    END IF;
    v_expires_at := now() + (p_expires_in_days || ' days')::interval;

    -- Generate secure random token (64 hex characters from 32 random bytes)
    v_raw_token := encode(extensions.gen_random_bytes(32), 'hex');
    v_token_hash := encode(sha256(v_raw_token::bytea), 'hex');

    -- Insert invitation
    INSERT INTO public.business_invitations (
        business_id,
        email,
        phone,
        role_id,
        location_id,
        location_was_assigned,
        token_hash,
        status,
        invited_by,
        expires_at
    ) VALUES (
        p_business_id,
        v_clean_email,
        v_clean_phone,
        p_role_id,
        p_location_id,
        (p_location_id IS NOT NULL),
        v_token_hash,
        'pending',
        v_caller_id,
        v_expires_at
    )
    RETURNING id INTO v_invitation_id;

    RETURN jsonb_build_object(
        'success', true,
        'invitation_id', v_invitation_id,
        'business_id', p_business_id,
        'email', v_clean_email,
        'phone', v_clean_phone,
        'role_id', p_role_id,
        'role_name', v_target_role_name,
        'location_id', p_location_id,
        'token', v_raw_token,
        'raw_token', v_raw_token,
        'expires_at', v_expires_at
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.accept_team_invitation(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
DECLARE
    v_caller_id uuid;
    v_user_email text;
    v_token_hash text;
    v_invitation record;
    v_business_id uuid;
    v_membership_id uuid;
    v_team_member_id uuid;
BEGIN
    v_caller_id := auth.uid();
    IF v_caller_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF p_token IS NULL OR length(trim(p_token)) = 0 THEN
        RAISE EXCEPTION 'Invitation token is required' USING ERRCODE = '22023';
    END IF;

    -- Hash supplied token server-side
    v_token_hash := encode(sha256(trim(p_token)::bytea), 'hex');

    -- Use the same lock order as invitation issuance and edits to the offered role.
    SELECT business_id INTO v_business_id
    FROM public.business_invitations
    WHERE token_hash = v_token_hash;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invitation not found' USING ERRCODE = 'P0002';
    END IF;
    PERFORM pg_advisory_xact_lock(76, hashtext(v_business_id::text));

    SELECT * INTO v_invitation
    FROM public.business_invitations
    WHERE token_hash = v_token_hash AND business_id = v_business_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invitation not found' USING ERRCODE = 'P0002';
    END IF;

    -- Check status
    IF v_invitation.status = 'revoked' THEN
        RAISE EXCEPTION 'Invitation has been revoked' USING ERRCODE = '22023';
    END IF;

    IF v_invitation.status = 'accepted' THEN
        RAISE EXCEPTION 'Invitation has already been accepted' USING ERRCODE = '22023';
    END IF;

    IF v_invitation.status = 'expired' OR v_invitation.expires_at < now() THEN
        IF v_invitation.status <> 'expired' THEN
            UPDATE public.business_invitations
            SET status = 'expired', updated_at = now()
            WHERE id = v_invitation.id;
        END IF;
        RAISE EXCEPTION 'Invitation has expired' USING ERRCODE = '22023';
    END IF;

    IF v_invitation.status <> 'pending' THEN
        RAISE EXCEPTION 'Invitation is not in pending status' USING ERRCODE = '22023';
    END IF;

    -- Verify authenticated user's email matches invited email
    SELECT lower(trim(email)) INTO v_user_email
    FROM auth.users
    WHERE id = v_caller_id;

    IF v_user_email IS NULL OR v_user_email <> lower(trim(v_invitation.email)) THEN
        RAISE EXCEPTION 'Authenticated user email does not match invitation recipient' USING ERRCODE = '42501';
    END IF;

    -- Fail-closed: Validate business exists
    IF NOT EXISTS (SELECT 1 FROM public.businesses WHERE id = v_invitation.business_id) THEN
        RAISE EXCEPTION 'Business associated with invitation no longer exists' USING ERRCODE = '23503';
    END IF;

    -- Fail-closed: Validate role is present and still belongs to business
    IF v_invitation.role_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.roles
        WHERE id = v_invitation.role_id AND business_id = v_invitation.business_id
    ) THEN
        RAISE EXCEPTION 'Assigned role is no longer valid for this business' USING ERRCODE = '23503';
    END IF;

    -- Fail-closed: Validate location assignment
    IF v_invitation.location_was_assigned IS TRUE AND v_invitation.location_id IS NULL THEN
        RAISE EXCEPTION 'Assigned location is no longer available' USING ERRCODE = '23503';
    END IF;

    -- Fail-closed: Validate location still belongs to business if set
    IF v_invitation.location_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM public.locations
        WHERE id = v_invitation.location_id AND business_id = v_invitation.business_id
    ) THEN
        RAISE EXCEPTION 'Assigned location is no longer valid for this business' USING ERRCODE = '23503';
    END IF;

    -- A pending invitation cannot outlive the issuer's authority to grant this access.
    PERFORM public.require_delegable_role_assignment(
        v_invitation.business_id, v_invitation.invited_by, v_invitation.role_id,
        true, v_invitation.location_id
    );
    IF NOT EXISTS (
        SELECT 1 FROM public.businesses
        WHERE id = v_invitation.business_id AND owner_user_id = v_invitation.invited_by
    ) AND EXISTS (
        SELECT 1 FROM public.memberships
        WHERE business_id = v_invitation.business_id AND user_id = v_caller_id
    ) THEN
        RAISE EXCEPTION 'Only the business owner may re-invite an existing member.' USING ERRCODE = '42501';
    END IF;

    -- Ensure profile exists for this user (memberships references profiles(id))
    IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = v_caller_id) THEN
        INSERT INTO public.profiles (id, email, full_name)
        VALUES (
            v_caller_id,
            v_user_email,
            coalesce(
                (SELECT raw_user_meta_data->>'full_name' FROM auth.users WHERE id = v_caller_id),
                v_user_email
            )
        )
        ON CONFLICT (id) DO NOTHING;
    END IF;

    -- 1. Create or update memberships row
    INSERT INTO public.memberships (
        business_id,
        user_id,
        status,
        invited_by
    ) VALUES (
        v_invitation.business_id,
        v_caller_id,
        'active',
        v_invitation.invited_by
    )
    ON CONFLICT (business_id, user_id)
    DO UPDATE SET
        status = 'active',
        invited_by = EXCLUDED.invited_by,
        updated_at = now()
    RETURNING id INTO v_membership_id;

    -- 2. Create or update team_members row
    INSERT INTO public.team_members (
        business_id,
        user_id,
        role_id,
        location_id,
        status,
        invited_by
    ) VALUES (
        v_invitation.business_id,
        v_caller_id,
        v_invitation.role_id,
        v_invitation.location_id,
        'active',
        v_invitation.invited_by
    )
    ON CONFLICT (business_id, user_id)
    DO UPDATE SET
        role_id = EXCLUDED.role_id,
        location_id = EXCLUDED.location_id,
        status = 'active',
        invited_by = EXCLUDED.invited_by,
        updated_at = now()
    RETURNING id INTO v_team_member_id;

    -- 3. Mark invitation accepted
    UPDATE public.business_invitations
    SET status = 'accepted',
        accepted_at = now(),
        accepted_by = v_caller_id,
        updated_at = now()
    WHERE id = v_invitation.id;

    RETURN jsonb_build_object(
        'success', true,
        'business_id', v_invitation.business_id,
        'membership_id', v_membership_id,
        'team_member_id', v_team_member_id,
        'role_id', v_invitation.role_id,
        'location_id', v_invitation.location_id
    );
END;
$function$;

COMMIT;
