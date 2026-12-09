-- ===========================================================================
-- ThreadStock Migration 032
-- File: 20261001080000_032_purchase_orders_and_team_fixes.sql
-- Description:
--   1. Creates purchase_orders and purchase_order_lines tables with full RLS.
--   2. Grants purchasing.view, purchasing.manage, and purchasing.receive permissions.
--   3. Adds create_purchase_order and receive_purchase_order RPCs (restocks via inventory_ledger).
--   4. Allows Store Managers (team.manage) to remove non-owner team members (SCN-16A).
--   5. Adds list_team_members RPC and updates list_team_invitations to support team.view.
--   6. Adds refund_sale RPC with inventory restock and ledger tracking (sales.refund).
-- ===========================================================================

-- 1. PURCHASE ORDERS TABLE
CREATE TABLE IF NOT EXISTS public.purchase_orders (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
    supplier_id uuid REFERENCES public.suppliers(id) ON DELETE SET NULL,
    destination_location_id uuid REFERENCES public.locations(id) ON DELETE SET NULL,
    po_number text NOT NULL,
    status text NOT NULL DEFAULT 'draft'
        CONSTRAINT purchase_orders_status_check
        CHECK (status IN ('draft', 'ordered', 'awaiting_approval', 'in_transit', 'received', 'cancelled')),
    expected_delivery_date date,
    reference text,
    total_amount_cents bigint NOT NULL DEFAULT 0,
    notes text,
    created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT purchase_orders_biz_po_number_key UNIQUE (business_id, po_number)
);

CREATE INDEX IF NOT EXISTS idx_purchase_orders_business_id ON public.purchase_orders(business_id);
CREATE INDEX IF NOT EXISTS idx_purchase_orders_supplier_id ON public.purchase_orders(supplier_id);
CREATE INDEX IF NOT EXISTS idx_purchase_orders_dest_location ON public.purchase_orders(destination_location_id);
CREATE INDEX IF NOT EXISTS idx_purchase_orders_status ON public.purchase_orders(status);

-- 2. PURCHASE ORDER LINES TABLE
CREATE TABLE IF NOT EXISTS public.purchase_order_lines (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    purchase_order_id uuid NOT NULL REFERENCES public.purchase_orders(id) ON DELETE CASCADE,
    business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
    product_id uuid REFERENCES public.products(id) ON DELETE SET NULL,
    variant_id uuid REFERENCES public.product_variants(id) ON DELETE SET NULL,
    product_name text NOT NULL,
    sku text,
    quantity integer NOT NULL CHECK (quantity > 0),
    received_quantity integer NOT NULL DEFAULT 0 CHECK (received_quantity >= 0),
    unit_cost_cents bigint NOT NULL DEFAULT 0,
    total_cost_cents bigint NOT NULL DEFAULT 0,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_po_lines_po_id ON public.purchase_order_lines(purchase_order_id);
CREATE INDEX IF NOT EXISTS idx_po_lines_business_id ON public.purchase_order_lines(business_id);
CREATE INDEX IF NOT EXISTS idx_po_lines_variant_id ON public.purchase_order_lines(variant_id);

-- 3. RLS POLICIES FOR PURCHASE ORDERS
ALTER TABLE public.purchase_orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.purchase_order_lines ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "purchase_orders_select" ON public.purchase_orders;
CREATE POLICY "purchase_orders_select" ON public.purchase_orders
FOR SELECT TO authenticated
USING (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'purchasing.view')
    OR public.has_business_permission(business_id, 'purchasing.manage')
);

DROP POLICY IF EXISTS "purchase_orders_insert" ON public.purchase_orders;
CREATE POLICY "purchase_orders_insert" ON public.purchase_orders
FOR INSERT TO authenticated
WITH CHECK (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'purchasing.manage')
);

DROP POLICY IF EXISTS "purchase_orders_update" ON public.purchase_orders;
CREATE POLICY "purchase_orders_update" ON public.purchase_orders
FOR UPDATE TO authenticated
USING (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'purchasing.manage')
    OR public.has_business_permission(business_id, 'purchasing.receive')
)
WITH CHECK (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'purchasing.manage')
    OR public.has_business_permission(business_id, 'purchasing.receive')
);

DROP POLICY IF EXISTS "purchase_orders_delete" ON public.purchase_orders;
CREATE POLICY "purchase_orders_delete" ON public.purchase_orders
FOR DELETE TO authenticated
USING (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'purchasing.manage')
);

-- purchase_order_lines policies
DROP POLICY IF EXISTS "purchase_order_lines_select" ON public.purchase_order_lines;
CREATE POLICY "purchase_order_lines_select" ON public.purchase_order_lines
FOR SELECT TO authenticated
USING (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'purchasing.view')
    OR public.has_business_permission(business_id, 'purchasing.manage')
);

DROP POLICY IF EXISTS "purchase_order_lines_insert" ON public.purchase_order_lines;
CREATE POLICY "purchase_order_lines_insert" ON public.purchase_order_lines
FOR INSERT TO authenticated
WITH CHECK (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'purchasing.manage')
);

DROP POLICY IF EXISTS "purchase_order_lines_update" ON public.purchase_order_lines;
CREATE POLICY "purchase_order_lines_update" ON public.purchase_order_lines
FOR UPDATE TO authenticated
USING (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'purchasing.manage')
    OR public.has_business_permission(business_id, 'purchasing.receive')
)
WITH CHECK (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'purchasing.manage')
    OR public.has_business_permission(business_id, 'purchasing.receive')
);

DROP POLICY IF EXISTS "purchase_order_lines_delete" ON public.purchase_order_lines;
CREATE POLICY "purchase_order_lines_delete" ON public.purchase_order_lines
FOR DELETE TO authenticated
USING (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'purchasing.manage')
);

GRANT SELECT, INSERT, UPDATE, DELETE ON public.purchase_orders TO authenticated;
GRANT ALL ON public.purchase_orders TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.purchase_order_lines TO authenticated;
GRANT ALL ON public.purchase_order_lines TO service_role;

-- 4. RPC: create_purchase_order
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
    v_lines := coalesce(payload->'lines', '[]'::jsonb);

    FOR v_line IN SELECT * FROM jsonb_array_elements(v_lines)
    LOOP
        v_line_qty := coalesce((v_line->>'quantity')::int, 1);
        v_line_unit_cost := coalesce((v_line->>'unit_cost_cents')::bigint, 0);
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

-- 5. RPC: receive_purchase_order
CREATE OR REPLACE FUNCTION public.receive_purchase_order(
    p_business_id uuid,
    p_po_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE
    v_po record;
    v_line record;
    v_location_id uuid;
    v_current_bal record;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF NOT (public.is_business_owner(p_business_id) 
            OR public.has_business_permission(p_business_id, 'purchasing.receive')
            OR public.has_business_permission(p_business_id, 'purchasing.manage')) THEN
        RAISE EXCEPTION 'Permission denied: purchasing.receive required' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_po
    FROM public.purchase_orders
    WHERE id = p_po_id AND business_id = p_business_id;

    IF v_po.id IS NULL THEN
        RAISE EXCEPTION 'Purchase order not found' USING ERRCODE = 'P0002';
    END IF;

    v_location_id := v_po.destination_location_id;
    IF v_location_id IS NULL THEN
        SELECT id INTO v_location_id
        FROM public.locations
        WHERE business_id = p_business_id
        ORDER BY is_default DESC, created_at ASC
        LIMIT 1;
    END IF;

    FOR v_line IN
        SELECT * FROM public.purchase_order_lines
        WHERE purchase_order_id = p_po_id
    LOOP
        IF v_line.variant_id IS NOT NULL AND v_location_id IS NOT NULL THEN
            SELECT * INTO v_current_bal
            FROM public.inventory_balances
            WHERE business_id = p_business_id
              AND location_id = v_location_id
              AND variant_id = v_line.variant_id;

            IF v_current_bal.id IS NULL THEN
                INSERT INTO public.inventory_balances (
                    business_id,
                    location_id,
                    variant_id,
                    available_qty,
                    committed_qty,
                    damaged_qty,
                    updated_at
                ) VALUES (
                    p_business_id,
                    v_location_id,
                    v_line.variant_id,
                    v_line.quantity,
                    0,
                    0,
                    now()
                );
            ELSE
                UPDATE public.inventory_balances
                SET available_qty = available_qty + v_line.quantity,
                    updated_at = now()
                WHERE id = v_current_bal.id;
            END IF;

            INSERT INTO public.inventory_ledger (
                business_id,
                location_id,
                variant_id,
                event_type,
                quantity_delta,
                available_delta,
                committed_delta,
                damaged_delta,
                reference_type,
                reference_id,
                source,
                actor_id,
                occurred_at
            ) VALUES (
                p_business_id,
                v_location_id,
                v_line.variant_id,
                'stock_in',
                v_line.quantity,
                v_line.quantity,
                0,
                0,
                'purchase_order',
                p_po_id,
                'purchasing',
                auth.uid(),
                now()
            );
        END IF;

        UPDATE public.purchase_order_lines
        SET received_quantity = quantity,
            updated_at = now()
        WHERE id = v_line.id;
    END LOOP;

    UPDATE public.purchase_orders
    SET status = 'received',
        updated_at = now()
    WHERE id = p_po_id;

    RETURN jsonb_build_object(
        'success', true,
        'id', p_po_id,
        'status', 'received'
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.receive_purchase_order(uuid, uuid) TO authenticated;
GRANT ALL ON FUNCTION public.receive_purchase_order(uuid, uuid) TO service_role;

-- 6. SCN-16A: STORE MANAGERS CAN REMOVE NON-OWNER EMPLOYEES
DROP POLICY IF EXISTS "team_members_delete_business_owner" ON "public"."team_members";
DROP POLICY IF EXISTS "team_members_delete_manage" ON "public"."team_members";
CREATE POLICY "team_members_delete_manage" ON "public"."team_members"
FOR DELETE TO authenticated
USING (
    public.is_business_owner(business_id)
    OR (
        public.has_business_permission(business_id, 'team.manage')
        AND NOT EXISTS (
            SELECT 1 FROM public.businesses b
            WHERE b.id = team_members.business_id
              AND b.owner_user_id = team_members.user_id
        )
    )
);

CREATE OR REPLACE FUNCTION public.remove_team_member(
    p_business_id uuid,
    p_user_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF NOT (public.is_business_owner(p_business_id) OR public.has_business_permission(p_business_id, 'team.manage')) THEN
        RAISE EXCEPTION 'Permission denied: team.manage required' USING ERRCODE = '42501';
    END IF;

    IF EXISTS (SELECT 1 FROM public.businesses WHERE id = p_business_id AND owner_user_id = p_user_id) THEN
        RAISE EXCEPTION 'Cannot remove business owner' USING ERRCODE = '42501';
    END IF;

    DELETE FROM public.team_members
    WHERE business_id = p_business_id AND user_id = p_user_id;

    UPDATE public.memberships
    SET status = 'revoked', updated_at = now()
    WHERE business_id = p_business_id AND user_id = p_user_id;

    RETURN jsonb_build_object('success', true);
END;
$$;

GRANT EXECUTE ON FUNCTION public.remove_team_member(uuid, uuid) TO authenticated;
GRANT ALL ON FUNCTION public.remove_team_member(uuid, uuid) TO service_role;

-- 7. RPC: list_team_members & update list_team_invitations
CREATE OR REPLACE FUNCTION public.list_team_members(p_business_id uuid)
RETURNS TABLE (
    id uuid,
    user_id uuid,
    full_name text,
    email text,
    role_id uuid,
    role_name text,
    location_id uuid,
    location_name text,
    status text,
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
            OR public.has_business_permission(p_business_id, 'team.manage')) THEN
        RAISE EXCEPTION 'Permission denied: team.view required' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        tm.id,
        tm.user_id,
        coalesce(nullif(trim(p.full_name), ''), p.email, 'Employee') AS full_name,
        coalesce(p.email, '') AS email,
        tm.role_id,
        coalesce(r.name, 'Member') AS role_name,
        tm.location_id,
        coalesce(l.name, 'All Locations') AS location_name,
        tm.status,
        tm.created_at
    FROM public.team_members tm
    LEFT JOIN public.profiles p ON p.id = tm.user_id
    LEFT JOIN public.roles r ON r.id = tm.role_id
    LEFT JOIN public.locations l ON l.id = tm.location_id
    WHERE tm.business_id = p_business_id
    ORDER BY tm.created_at ASC;
END;
$$;

GRANT EXECUTE ON FUNCTION public.list_team_members(uuid) TO authenticated;
GRANT ALL ON FUNCTION public.list_team_members(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.list_team_invitations(
    p_business_id uuid
)
RETURNS TABLE (
    id uuid,
    business_id uuid,
    email text,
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

GRANT EXECUTE ON FUNCTION public.list_team_invitations(uuid) TO authenticated;
GRANT ALL ON FUNCTION public.list_team_invitations(uuid) TO service_role;

-- 8. RPC: refund_sale (restocks inventory and logs to inventory_ledger)
CREATE OR REPLACE FUNCTION public.refund_sale(
    p_business_id uuid,
    p_sale_id uuid,
    p_refund_amount_cents bigint DEFAULT NULL,
    p_reason text DEFAULT 'Customer Return'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE
    v_sale record;
    v_item record;
    v_loc_id uuid;
    v_cur_bal record;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF NOT (public.is_business_owner(p_business_id) OR public.has_business_permission(p_business_id, 'sales.refund')) THEN
        RAISE EXCEPTION 'Permission denied: sales.refund required' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_sale
    FROM public.sales
    WHERE id = p_sale_id AND business_id = p_business_id;

    IF v_sale.id IS NULL THEN
        RAISE EXCEPTION 'Sale not found' USING ERRCODE = 'P0002';
    END IF;

    v_loc_id := v_sale.location_id;

    FOR v_item IN
        SELECT * FROM public.sale_items
        WHERE sale_id = p_sale_id
    LOOP
        IF v_item.variant_id IS NOT NULL AND v_loc_id IS NOT NULL THEN
            UPDATE public.inventory_balances
            SET available_qty = available_qty + v_item.quantity,
                updated_at = now()
            WHERE business_id = p_business_id
              AND location_id = v_loc_id
              AND variant_id = v_item.variant_id;

            INSERT INTO public.inventory_ledger (
                business_id,
                location_id,
                variant_id,
                event_type,
                quantity_delta,
                available_delta,
                committed_delta,
                damaged_delta,
                reference_type,
                reference_id,
                source,
                actor_id,
                occurred_at
            ) VALUES (
                p_business_id,
                v_loc_id,
                v_item.variant_id,
                'return',
                v_item.quantity,
                v_item.quantity,
                0,
                0,
                'sale',
                p_sale_id,
                'pos_refund',
                auth.uid(),
                now()
            );
        END IF;
    END LOOP;

    UPDATE public.sales
    SET status = 'refunded',
        updated_at = now()
    WHERE id = p_sale_id;

    RETURN jsonb_build_object(
        'success', true,
        'sale_id', p_sale_id,
        'status', 'refunded'
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.refund_sale(uuid, uuid, bigint, text) TO authenticated;
GRANT ALL ON FUNCTION public.refund_sale(uuid, uuid, bigint, text) TO service_role;

-- 9. INVARIANT VERIFICATION BLOCK
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.tables
        WHERE table_schema = 'public' AND table_name = 'purchase_orders'
    ) THEN
        RAISE EXCEPTION 'Assertion failed: purchase_orders table is missing';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM information_schema.tables
        WHERE table_schema = 'public' AND table_name = 'purchase_order_lines'
    ) THEN
        RAISE EXCEPTION 'Assertion failed: purchase_order_lines table is missing';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc WHERE proname = 'create_purchase_order'
    ) THEN
        RAISE EXCEPTION 'Assertion failed: create_purchase_order RPC is missing';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc WHERE proname = 'receive_purchase_order'
    ) THEN
        RAISE EXCEPTION 'Assertion failed: receive_purchase_order RPC is missing';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc WHERE proname = 'list_team_members'
    ) THEN
        RAISE EXCEPTION 'Assertion failed: list_team_members RPC is missing';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc WHERE proname = 'refund_sale'
    ) THEN
        RAISE EXCEPTION 'Assertion failed: refund_sale RPC is missing';
    END IF;
END $$;
