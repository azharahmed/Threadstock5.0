-- Proposed only. Requires reviewed Migration 076.
-- Preserve the 076 RPC signature, authorization, and receipt. Audit the change atomically.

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
    v_previous_role_id uuid;
    v_previous_status text;
    v_team_member_id uuid;
    v_updated_at timestamptz;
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

    -- Lock the current scoped row before capturing its audit preimage.
    SELECT tm.role_id, tm.status
      INTO v_previous_role_id, v_previous_status
    FROM public.team_members tm
    WHERE tm.business_id = p_business_id AND tm.user_id = p_user_id
    FOR UPDATE;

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
        updated_at = now()
    RETURNING id, updated_at INTO v_team_member_id, v_updated_at;

    IF v_previous_role_id IS DISTINCT FROM p_role_id
       OR v_previous_status IS DISTINCT FROM 'active' THEN
        INSERT INTO public.authorization_audit_log (
            business_id, actor_user_id, target_user_id, role_id,
            event_type, before_state, after_state
        ) VALUES (
            p_business_id, v_caller_id, p_user_id, p_role_id,
            'member.role_changed',
            jsonb_build_object('role_id', v_previous_role_id, 'status', v_previous_status),
            jsonb_build_object(
                'team_member_id', v_team_member_id,
                'role_id', p_role_id,
                'status', 'active',
                'source', 'update_team_member_role'
            )
        );
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'business_id', p_business_id,
        'user_id', p_user_id,
        'role_id', p_role_id,
        'role_name', v_target_role_name,
        'updated_at', v_updated_at
    );
END;
$function$;
