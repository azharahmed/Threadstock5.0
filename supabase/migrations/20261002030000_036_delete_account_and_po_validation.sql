-- ============================================================================
-- ThreadStock Migration 036: Account Deletion FK Cleanup & PO Zero-Item Guard
-- Description:
--   1. Changes foreign key constraints referencing profiles(id) and auth.users(id)
--      to ON DELETE SET NULL to prevent deletion failures when sole owner deletes account (H-17).
--   2. Updates delete_my_account() to nullify all historical references before
--      safely deleting memberships, profile, and auth.users atomically.
--   3. Updates create_purchase_order() RPC to require at least one line item and
--      validate quantity > 0 and unit_cost_cents >= 0 (H-11).
--   4. Idempotent, transaction-safe, invariant DO $$ ... $$ checks at end.
-- ============================================================================

-- 1. FOREIGN KEY CONSTRAINTS ON DELETE SET NULL (H-17)

-- memberships.invited_by
ALTER TABLE public.memberships ALTER COLUMN invited_by DROP NOT NULL;
ALTER TABLE public.memberships DROP CONSTRAINT IF EXISTS memberships_invited_by_fkey;
ALTER TABLE public.memberships
    ADD CONSTRAINT memberships_invited_by_fkey
    FOREIGN KEY (invited_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

-- team_members.invited_by
ALTER TABLE public.team_members ALTER COLUMN invited_by DROP NOT NULL;
ALTER TABLE public.team_members DROP CONSTRAINT IF EXISTS team_members_invited_by_fkey;
ALTER TABLE public.team_members
    ADD CONSTRAINT team_members_invited_by_fkey
    FOREIGN KEY (invited_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

-- locations.created_by
ALTER TABLE public.locations ALTER COLUMN created_by DROP NOT NULL;
ALTER TABLE public.locations DROP CONSTRAINT IF EXISTS locations_created_by_fkey;
ALTER TABLE public.locations
    ADD CONSTRAINT locations_created_by_fkey
    FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

-- tax_rule_audit_events.approved_by
ALTER TABLE public.tax_rule_audit_events ALTER COLUMN approved_by DROP NOT NULL;
ALTER TABLE public.tax_rule_audit_events DROP CONSTRAINT IF EXISTS tax_rule_audit_events_approved_by_fkey;
ALTER TABLE public.tax_rule_audit_events
    ADD CONSTRAINT tax_rule_audit_events_approved_by_fkey
    FOREIGN KEY (approved_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

-- tax_rule_versions.approved_by
ALTER TABLE public.tax_rule_versions ALTER COLUMN approved_by DROP NOT NULL;
ALTER TABLE public.tax_rule_versions DROP CONSTRAINT IF EXISTS tax_rule_versions_approved_by_fkey;
ALTER TABLE public.tax_rule_versions
    ADD CONSTRAINT tax_rule_versions_approved_by_fkey
    FOREIGN KEY (approved_by) REFERENCES public.profiles(id) ON DELETE SET NULL;

-- business_invitations.invited_by & accepted_by
ALTER TABLE public.business_invitations ALTER COLUMN invited_by DROP NOT NULL;
ALTER TABLE public.business_invitations ALTER COLUMN accepted_by DROP NOT NULL;
ALTER TABLE public.business_invitations DROP CONSTRAINT IF EXISTS business_invitations_invited_by_fkey;
ALTER TABLE public.business_invitations
    ADD CONSTRAINT business_invitations_invited_by_fkey
    FOREIGN KEY (invited_by) REFERENCES auth.users(id) ON DELETE SET NULL;

ALTER TABLE public.business_invitations DROP CONSTRAINT IF EXISTS business_invitations_accepted_by_fkey;
ALTER TABLE public.business_invitations
    ADD CONSTRAINT business_invitations_accepted_by_fkey
    FOREIGN KEY (accepted_by) REFERENCES auth.users(id) ON DELETE SET NULL;

-- sale_returns.created_by (if table exists)
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'sale_returns') THEN
        ALTER TABLE public.sale_returns ALTER COLUMN created_by DROP NOT NULL;
        ALTER TABLE public.sale_returns DROP CONSTRAINT IF EXISTS sale_returns_created_by_fkey;
        ALTER TABLE public.sale_returns
            ADD CONSTRAINT sale_returns_created_by_fkey
            FOREIGN KEY (created_by) REFERENCES auth.users(id) ON DELETE SET NULL;
    END IF;
END $$;


-- 2. ROBUST delete_my_account() RPC (H-17)

CREATE OR REPLACE FUNCTION public.delete_my_account()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_user_id uuid;
    v_owned_biz RECORD;
    v_other_members_count integer;
    v_email text;
BEGIN
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Not authenticated';
    END IF;

    -- Retrieve email
    SELECT email INTO v_email FROM auth.users WHERE id = v_user_id;

    -- 1. Check if user owns any business with other active members
    FOR v_owned_biz IN
        SELECT b.id, b.legal_name
        FROM public.businesses b
        WHERE b.owner_user_id = v_user_id
    LOOP
        SELECT count(*)
        INTO v_other_members_count
        FROM public.memberships m
        WHERE m.business_id = v_owned_biz.id
          AND m.user_id <> v_user_id
          AND m.status = 'active';

        IF v_other_members_count > 0 THEN
            RAISE EXCEPTION 'Cannot delete account: You are the owner of business "%" which has other active team members. Please transfer ownership or remove all team members first.', v_owned_biz.legal_name;
        END IF;

        -- Sole owner: unlink business from user so ledger & sales audit remain
        UPDATE public.businesses
        SET owner_user_id = NULL
        WHERE id = v_owned_biz.id;
    END LOOP;

    -- 2. Anonymise / null out all inviter and actor references across the system
    UPDATE public.memberships SET invited_by = NULL WHERE invited_by = v_user_id;
    UPDATE public.team_members SET invited_by = NULL WHERE invited_by = v_user_id;
    UPDATE public.locations SET created_by = NULL WHERE created_by = v_user_id;
    UPDATE public.tax_rule_audit_events SET approved_by = NULL WHERE approved_by = v_user_id;
    UPDATE public.tax_rule_versions SET approved_by = NULL WHERE approved_by = v_user_id;
    UPDATE public.business_invitations SET invited_by = NULL WHERE invited_by = v_user_id;
    UPDATE public.business_invitations SET accepted_by = NULL WHERE accepted_by = v_user_id;
    UPDATE public.inventory_ledger SET actor_id = NULL WHERE actor_id = v_user_id;
    UPDATE public.sales SET created_by = NULL WHERE created_by = v_user_id;
    UPDATE public.sales SET held_by = NULL WHERE held_by = v_user_id;
    UPDATE public.purchase_orders SET created_by = NULL WHERE created_by = v_user_id;
    UPDATE public.stock_transfers SET created_by = NULL WHERE created_by = v_user_id;

    -- Dynamic table updates for optionally present tables
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'sale_returns') THEN
        EXECUTE 'UPDATE public.sale_returns SET created_by = NULL WHERE created_by = $1' USING v_user_id;
    END IF;

    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'stock_counts') THEN
        EXECUTE 'UPDATE public.stock_counts SET started_by = NULL WHERE started_by = $1' USING v_user_id;
        EXECUTE 'UPDATE public.stock_counts SET submitted_by = NULL WHERE submitted_by = $1' USING v_user_id;
        EXECUTE 'UPDATE public.stock_counts SET completed_by = NULL WHERE completed_by = $1' USING v_user_id;
        EXECUTE 'UPDATE public.stock_counts SET cancelled_by = NULL WHERE cancelled_by = $1' USING v_user_id;
    END IF;

    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'stock_count_items') THEN
        EXECUTE 'UPDATE public.stock_count_items SET counted_by = NULL WHERE counted_by = $1' USING v_user_id;
    END IF;

    -- 3. Delete user memberships and team_members
    DELETE FROM public.memberships WHERE user_id = v_user_id;
    DELETE FROM public.team_members WHERE user_id = v_user_id;

    IF v_email IS NOT NULL THEN
        DELETE FROM public.business_invitations WHERE lower(trim(email)) = lower(trim(v_email));
    END IF;

    -- 4. Delete profile
    DELETE FROM public.profiles WHERE id = v_user_id;

    -- 5. Delete auth user
    DELETE FROM auth.users WHERE id = v_user_id;

    RETURN jsonb_build_object(
        'success', true,
        'message', 'Account deleted successfully.'
    );
END;
$$;

ALTER FUNCTION public.delete_my_account() OWNER TO postgres;
GRANT EXECUTE ON FUNCTION public.delete_my_account() TO authenticated;
GRANT ALL ON FUNCTION public.delete_my_account() TO service_role;


-- 3. RPC: create_purchase_order WITH ZERO-ITEM & VALUE VALIDATION (H-11)

CREATE OR REPLACE FUNCTION public.create_purchase_order(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE
    v_business_id uuid;
    v_supplier_id uuid;
    v_dest_location_id uuid;
    v_po_number text;
    v_status text;
    v_expected_date date;
    v_reference text;
    v_notes text;
    v_po_id uuid;
    v_lines jsonb;
    v_line jsonb;
    v_total_cents bigint := 0;
    v_line_qty int;
    v_line_unit_cost bigint;
    v_line_total bigint;
    v_product_id uuid;
    v_variant_id uuid;
    v_product_name text;
    v_sku text;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    v_business_id := (payload->>'business_id')::uuid;
    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    IF NOT (public.is_business_owner(v_business_id) OR public.has_business_permission(v_business_id, 'purchasing.manage')) THEN
        RAISE EXCEPTION 'Permission denied: purchasing.manage required' USING ERRCODE = '42501';
    END IF;

    -- Enforce at least one line item (H-11)
    v_lines := coalesce(payload->'lines', '[]'::jsonb);
    IF jsonb_array_length(v_lines) = 0 THEN
        RAISE EXCEPTION 'Purchase order must have at least one line item' USING ERRCODE = '22023';
    END IF;

    IF payload->>'supplier_id' IS NOT NULL AND length(trim(payload->>'supplier_id')) > 0 THEN
        v_supplier_id := (payload->>'supplier_id')::uuid;
    END IF;

    IF payload->>'destination_location_id' IS NOT NULL AND length(trim(payload->>'destination_location_id')) > 0 THEN
        v_dest_location_id := (payload->>'destination_location_id')::uuid;
    END IF;

    v_po_number := trim(coalesce(payload->>'po_number', ''));
    IF v_po_number = '' THEN
        v_po_number := 'PO-' || upper(substring(replace(gen_random_uuid()::text, '-', ''), 1, 8));
    END IF;

    v_status := coalesce(payload->>'status', 'draft');
    IF v_status NOT IN ('draft', 'ordered', 'awaiting_approval', 'in_transit', 'received', 'cancelled') THEN
        v_status := 'draft';
    END IF;

    IF payload->>'expected_delivery_date' IS NOT NULL AND length(trim(payload->>'expected_delivery_date')) > 0 THEN
        BEGIN
            v_expected_date := (payload->>'expected_delivery_date')::date;
        EXCEPTION WHEN OTHERS THEN
            v_expected_date := NULL;
        END;
    END IF;

    v_reference := payload->>'reference';
    v_notes := payload->>'notes';

    -- Validate all line items
    FOR v_line IN SELECT * FROM jsonb_array_elements(v_lines)
    LOOP
        v_line_qty := coalesce((v_line->>'quantity')::int, 0);
        IF v_line_qty <= 0 THEN
            RAISE EXCEPTION 'Line item quantity must be greater than zero' USING ERRCODE = '22023';
        END IF;

        v_line_unit_cost := coalesce((v_line->>'unit_cost_cents')::bigint, 0);
        IF v_line_unit_cost < 0 THEN
            RAISE EXCEPTION 'Line item unit cost cannot be negative' USING ERRCODE = '22023';
        END IF;

        v_total_cents := v_total_cents + (v_line_qty * v_line_unit_cost);
    END LOOP;

    INSERT INTO public.purchase_orders (
        business_id,
        supplier_id,
        destination_location_id,
        po_number,
        status,
        expected_delivery_date,
        reference,
        total_amount_cents,
        notes,
        created_by
    ) VALUES (
        v_business_id,
        v_supplier_id,
        v_dest_location_id,
        v_po_number,
        v_status,
        v_expected_date,
        v_reference,
        v_total_cents,
        v_notes,
        auth.uid()
    )
    RETURNING id INTO v_po_id;

    FOR v_line IN SELECT * FROM jsonb_array_elements(v_lines)
    LOOP
        v_line_qty := coalesce((v_line->>'quantity')::int, 1);
        v_line_unit_cost := coalesce((v_line->>'unit_cost_cents')::bigint, 0);
        v_line_total := v_line_qty * v_line_unit_cost;
        v_product_name := coalesce(v_line->>'product_name', 'Item');
        v_sku := v_line->>'sku';

        v_product_id := NULL;
        IF v_line->>'product_id' IS NOT NULL AND length(trim(v_line->>'product_id')) > 0 THEN
            v_product_id := (v_line->>'product_id')::uuid;
        END IF;

        v_variant_id := NULL;
        IF v_line->>'variant_id' IS NOT NULL AND length(trim(v_line->>'variant_id')) > 0 THEN
            v_variant_id := (v_line->>'variant_id')::uuid;
        END IF;

        INSERT INTO public.purchase_order_lines (
            purchase_order_id,
            business_id,
            product_id,
            variant_id,
            product_name,
            sku,
            quantity,
            received_quantity,
            unit_cost_cents,
            total_cost_cents
        ) VALUES (
            v_po_id,
            v_business_id,
            v_product_id,
            v_variant_id,
            v_product_name,
            v_sku,
            v_line_qty,
            0,
            v_line_unit_cost,
            v_line_total
        );
    END LOOP;

    RETURN jsonb_build_object(
        'success', true,
        'id', v_po_id,
        'po_number', v_po_number,
        'status', v_status,
        'total_amount_cents', v_total_cents
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.create_purchase_order(jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.create_purchase_order(jsonb) TO service_role;


-- 4. INVARIANT VERIFICATION (Must raise error if any expected object is missing)
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'delete_my_account') THEN
        RAISE EXCEPTION 'Invariant violation: delete_my_account RPC missing';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'create_purchase_order') THEN
        RAISE EXCEPTION 'Invariant violation: create_purchase_order RPC missing';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM information_schema.table_constraints
        WHERE constraint_name = 'memberships_invited_by_fkey'
    ) THEN
        RAISE EXCEPTION 'Invariant violation: memberships_invited_by_fkey missing';
    END IF;
END $$;
