-- Migration: 20261009010000_050_team_invitations_mobile.sql
-- Description: Add mobile phone number support to business_invitations table and update invitation RPCs.
-- Status: PENDING REVIEW (Do not deploy automatically)

-- 1. Add phone column to business_invitations if missing
ALTER TABLE public.business_invitations
    ADD COLUMN IF NOT EXISTS phone text;

-- 2. Partial unique index to prevent duplicate pending invitations by phone within the same business
CREATE UNIQUE INDEX IF NOT EXISTS idx_business_invitations_active_pending_phone
    ON public.business_invitations (business_id, phone)
    WHERE status = 'pending' AND phone IS NOT NULL AND length(trim(phone)) > 0;

-- 3. Update create_team_invitation RPC to accept p_phone (optional E.164 phone number)
-- Drop the legacy 5-argument signature first. Otherwise CREATE OR REPLACE adds a
-- second overload, and any call that leaves out p_phone fails with
-- "function public.create_team_invitation(...) is not unique".
DROP FUNCTION IF EXISTS public.create_team_invitation(uuid, text, uuid, uuid, integer);

CREATE OR REPLACE FUNCTION public.create_team_invitation(
    p_business_id uuid,
    p_email text,
    p_role_id uuid,
    p_location_id uuid DEFAULT NULL,
    p_expires_in_days integer DEFAULT 7,
    p_phone text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $$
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

    -- Delegation Protection 2: Non-owners cannot assign roles containing permissions they lack
    IF NOT v_is_actual_owner THEN
        IF EXISTS (
            SELECT 1
            FROM public.role_permissions rp
            JOIN public.permissions p ON p.id = rp.permission_id
            WHERE rp.role_id = p_role_id
              AND NOT public.has_business_permission(p_business_id, p.code)
        ) THEN
            RAISE EXCEPTION 'Privilege escalation denied: cannot assign a role with permissions exceeding your own' USING ERRCODE = '42501';
        END IF;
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
$$;

ALTER FUNCTION public.create_team_invitation(uuid, text, uuid, uuid, integer, text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.create_team_invitation(uuid, text, uuid, uuid, integer, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_team_invitation(uuid, text, uuid, uuid, integer, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.create_team_invitation(uuid, text, uuid, uuid, integer, text) TO authenticated;
GRANT ALL ON FUNCTION public.create_team_invitation(uuid, text, uuid, uuid, integer, text) TO service_role;

-- 4. Update list_team_invitations to include phone column
-- The RETURNS TABLE row type changes (new phone column), which CREATE OR REPLACE
-- cannot do (SQLSTATE 42P13). Drop and recreate; grants are re-applied below.
DROP FUNCTION IF EXISTS public.list_team_invitations(uuid);

CREATE OR REPLACE FUNCTION public.list_team_invitations(
    p_business_id uuid
)
RETURNS TABLE (
    id uuid,
    business_id uuid,
    email text,
    phone text,
    role_id uuid,
    role_name text,
    location_id uuid,
    status text,
    invited_by uuid,
    expires_at timestamptz,
    accepted_at timestamptz,
    created_at timestamptz,
    updated_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $$
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF p_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    IF NOT (public.is_business_owner(p_business_id) 
            OR public.has_business_permission(p_business_id, 'team.view')
            OR public.has_business_permission(p_business_id, 'team.manage')) THEN
        RAISE EXCEPTION 'Permission denied: team.view required' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT 
        bi.id,
        bi.business_id,
        bi.email,
        bi.phone,
        bi.role_id,
        r.name AS role_name,
        bi.location_id,
        bi.status,
        bi.invited_by,
        bi.expires_at,
        bi.accepted_at,
        bi.created_at,
        bi.updated_at
    FROM public.business_invitations bi
    LEFT JOIN public.roles r ON r.id = bi.role_id
    WHERE bi.business_id = p_business_id
    ORDER BY bi.created_at DESC;
END;
$$;

ALTER FUNCTION public.list_team_invitations(uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.list_team_invitations(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.list_team_invitations(uuid) FROM anon;
GRANT EXECUTE ON FUNCTION public.list_team_invitations(uuid) TO authenticated;
GRANT ALL ON FUNCTION public.list_team_invitations(uuid) TO service_role;
