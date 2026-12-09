-- ===========================================================================
-- ThreadStock Migration 033
-- File: 20261001120000_033_transfers_and_integrity_fixes.sql
-- Description:
--   1. Case-insensitive unique indexes for suppliers and collections per business (H-02).
--   2. Tables stock_transfers and stock_transfer_lines with RLS and permissions (H-04).
--   3. RPCs create_stock_transfer, ship_stock_transfer, receive_stock_transfer, list_stock_transfers (H-04).
--   4. Function delete_my_account() for account deletion (H-09).
--   5. Invariant DO block verifying all created objects.
-- ===========================================================================

-- 1. DEDUPLICATE & ADD CASE-INSENSITIVE UNIQUE INDEXES (H-02)

-- A. Deduplicate existing suppliers per business_id by lower(btrim(name))
DO $$
BEGIN
    WITH ranked_suppliers AS (
        SELECT id, business_id, lower(btrim(name)) AS lname,
               ROW_NUMBER() OVER (
                   PARTITION BY business_id, lower(btrim(name))
                   ORDER BY created_at ASC, id ASC
               ) AS rn
        FROM public.suppliers
    )
    UPDATE public.suppliers s
    SET name = s.name || ' (' || r.rn || ')'
    FROM ranked_suppliers r
    WHERE s.id = r.id AND r.rn > 1;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS idx_suppliers_biz_lower_name
ON public.suppliers (business_id, lower(btrim(name)));

-- B. Deduplicate existing collections per business_id by lower(btrim(name))
DO $$
BEGIN
    WITH ranked_collections AS (
        SELECT id, business_id, lower(btrim(name)) AS lname,
               ROW_NUMBER() OVER (
                   PARTITION BY business_id, lower(btrim(name))
                   ORDER BY created_at ASC, id ASC
               ) AS rn
        FROM public.collections
    )
    UPDATE public.collections c
    SET name = c.name || ' (' || r.rn || ')'
    FROM ranked_collections r
    WHERE c.id = r.id AND r.rn > 1;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS idx_collections_biz_lower_name
ON public.collections (business_id, lower(btrim(name)));


-- 2. STOCK TRANSFERS & LINES (H-04)

CREATE TABLE IF NOT EXISTS public.stock_transfers (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
    transfer_number text NOT NULL,
    source_location_id uuid NOT NULL REFERENCES public.locations(id) ON DELETE RESTRICT,
    destination_location_id uuid NOT NULL REFERENCES public.locations(id) ON DELETE RESTRICT,
    status text NOT NULL DEFAULT 'draft'
        CONSTRAINT stock_transfers_status_check
        CHECK (status IN ('draft', 'pending', 'in_transit', 'received', 'cancelled')),
    expected_date date,
    notes text,
    created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT stock_transfers_biz_number_key UNIQUE (business_id, transfer_number),
    CONSTRAINT stock_transfers_different_locations CHECK (source_location_id <> destination_location_id)
);

CREATE INDEX IF NOT EXISTS idx_stock_transfers_biz_id ON public.stock_transfers(business_id);
CREATE INDEX IF NOT EXISTS idx_stock_transfers_status ON public.stock_transfers(status);
CREATE INDEX IF NOT EXISTS idx_stock_transfers_source ON public.stock_transfers(source_location_id);
CREATE INDEX IF NOT EXISTS idx_stock_transfers_dest ON public.stock_transfers(destination_location_id);

CREATE TABLE IF NOT EXISTS public.stock_transfer_lines (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    transfer_id uuid NOT NULL REFERENCES public.stock_transfers(id) ON DELETE CASCADE,
    business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
    variant_id uuid REFERENCES public.product_variants(id) ON DELETE SET NULL,
    product_name text NOT NULL,
    sku text,
    quantity integer NOT NULL CHECK (quantity > 0),
    received_quantity integer NOT NULL DEFAULT 0 CHECK (received_quantity >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_stock_transfer_lines_transfer_id ON public.stock_transfer_lines(transfer_id);
CREATE INDEX IF NOT EXISTS idx_stock_transfer_lines_variant_id ON public.stock_transfer_lines(variant_id);


-- 3. RLS POLICIES FOR STOCK TRANSFERS

ALTER TABLE public.stock_transfers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stock_transfer_lines ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "stock_transfers_select" ON public.stock_transfers;
CREATE POLICY "stock_transfers_select" ON public.stock_transfers
FOR SELECT TO authenticated
USING (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'transfers.view')
    OR public.has_business_permission(business_id, 'transfers.manage')
);

DROP POLICY IF EXISTS "stock_transfers_insert" ON public.stock_transfers;
CREATE POLICY "stock_transfers_insert" ON public.stock_transfers
FOR INSERT TO authenticated
WITH CHECK (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'transfers.manage')
);

DROP POLICY IF EXISTS "stock_transfers_update" ON public.stock_transfers;
CREATE POLICY "stock_transfers_update" ON public.stock_transfers
FOR UPDATE TO authenticated
USING (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'transfers.manage')
)
WITH CHECK (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'transfers.manage')
);

DROP POLICY IF EXISTS "stock_transfers_delete" ON public.stock_transfers;
CREATE POLICY "stock_transfers_delete" ON public.stock_transfers
FOR DELETE TO authenticated
USING (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'transfers.manage')
);

-- Lines policies
DROP POLICY IF EXISTS "stock_transfer_lines_select" ON public.stock_transfer_lines;
CREATE POLICY "stock_transfer_lines_select" ON public.stock_transfer_lines
FOR SELECT TO authenticated
USING (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'transfers.view')
    OR public.has_business_permission(business_id, 'transfers.manage')
);

DROP POLICY IF EXISTS "stock_transfer_lines_insert" ON public.stock_transfer_lines;
CREATE POLICY "stock_transfer_lines_insert" ON public.stock_transfer_lines
FOR INSERT TO authenticated
WITH CHECK (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'transfers.manage')
);

DROP POLICY IF EXISTS "stock_transfer_lines_update" ON public.stock_transfer_lines;
CREATE POLICY "stock_transfer_lines_update" ON public.stock_transfer_lines
FOR UPDATE TO authenticated
USING (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'transfers.manage')
)
WITH CHECK (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'transfers.manage')
);

DROP POLICY IF EXISTS "stock_transfer_lines_delete" ON public.stock_transfer_lines;
CREATE POLICY "stock_transfer_lines_delete" ON public.stock_transfer_lines
FOR DELETE TO authenticated
USING (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'transfers.manage')
);


-- 4. RPCS FOR TRANSFERS (create_stock_transfer, ship_stock_transfer, receive_stock_transfer, list_stock_transfers)

CREATE OR REPLACE FUNCTION public.create_stock_transfer(
    p_business_id uuid,
    p_source_location_id uuid,
    p_destination_location_id uuid,
    p_status text DEFAULT 'draft',
    p_notes text DEFAULT NULL,
    p_lines jsonb DEFAULT '[]'::jsonb,
    p_expected_date date DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_has_perm boolean;
    v_transfer_id uuid;
    v_transfer_number text;
    v_seq integer;
    v_line record;
    v_source_available integer;
    v_source_bal record;
    v_resolved_vid uuid;
BEGIN
    -- Permission check
    v_has_perm := public.is_business_owner(p_business_id)
        OR public.has_business_permission(p_business_id, 'transfers.manage');

    IF NOT v_has_perm THEN
        RAISE EXCEPTION 'Access denied: requires transfers.manage permission';
    END IF;

    IF p_source_location_id = p_destination_location_id THEN
        RAISE EXCEPTION 'Source and destination locations must be different';
    END IF;

    -- Generate Transfer Number: TRF-YYYYMMDD-XXXX
    SELECT count(*) + 1 INTO v_seq
    FROM public.stock_transfers
    WHERE business_id = p_business_id;

    v_transfer_number := 'TRF-' || to_char(now(), 'YYYYMMDD') || '-' || lpad(v_seq::text, 4, '0');

    -- Insert Transfer Header
    INSERT INTO public.stock_transfers (
        business_id,
        transfer_number,
        source_location_id,
        destination_location_id,
        status,
        expected_date,
        notes,
        created_by
    ) VALUES (
        p_business_id,
        v_transfer_number,
        p_source_location_id,
        p_destination_location_id,
        p_status,
        p_expected_date,
        p_notes,
        auth.uid()
    ) RETURNING id INTO v_transfer_id;

    -- Insert Lines
    IF p_lines IS NOT NULL AND jsonb_array_length(p_lines) > 0 THEN
        FOR v_line IN SELECT * FROM jsonb_to_recordset(p_lines) AS x(
            variant_id uuid,
            product_name text,
            sku text,
            quantity integer
        )
        LOOP
            IF v_line.quantity <= 0 THEN
                RAISE EXCEPTION 'Line quantity must be greater than zero for %', v_line.product_name;
            END IF;

            -- Try to resolve variant_id by sku if null
            IF v_line.variant_id IS NOT NULL THEN
                v_resolved_vid := v_line.variant_id;
            ELSIF v_line.sku IS NOT NULL AND length(trim(v_line.sku)) > 0 THEN
                SELECT pv.id INTO v_resolved_vid
                FROM public.product_variants pv
                WHERE pv.sku = v_line.sku
                LIMIT 1;
            ELSE
                v_resolved_vid := NULL;
            END IF;

            -- If immediately shipping, check source stock
            IF p_status = 'in_transit' AND v_resolved_vid IS NOT NULL THEN
                SELECT available_qty INTO v_source_available
                FROM public.inventory_balances
                WHERE business_id = p_business_id
                  AND location_id = p_source_location_id
                  AND variant_id = v_resolved_vid
                FOR UPDATE;

                IF COALESCE(v_source_available, 0) < v_line.quantity THEN
                    RAISE EXCEPTION 'Insufficient stock for product "%" at source location (available: %, requested: %)',
                        v_line.product_name, COALESCE(v_source_available, 0), v_line.quantity;
                END IF;

                -- Deduct stock from source balance
                UPDATE public.inventory_balances
                SET available_qty = available_qty - v_line.quantity,
                    updated_at = now()
                WHERE business_id = p_business_id
                  AND location_id = p_source_location_id
                  AND variant_id = v_resolved_vid;

                -- Log ledger entry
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
                    p_source_location_id,
                    v_resolved_vid,
                    'transfer_out',
                    -v_line.quantity,
                    -v_line.quantity,
                    0,
                    0,
                    'stock_transfer',
                    v_transfer_id,
                    'transfers',
                    auth.uid(),
                    now()
                );
            END IF;

            INSERT INTO public.stock_transfer_lines (
                transfer_id,
                business_id,
                variant_id,
                product_name,
                sku,
                quantity
            ) VALUES (
                v_transfer_id,
                p_business_id,
                v_resolved_vid,
                v_line.product_name,
                v_line.sku,
                v_line.quantity
            );
        END LOOP;
    END IF;

    RETURN jsonb_build_object(
        'id', v_transfer_id,
        'transfer_number', v_transfer_number,
        'status', p_status
    );
END;
$$;

ALTER FUNCTION public.create_stock_transfer(uuid, uuid, uuid, text, text, jsonb, date) OWNER TO postgres;
GRANT EXECUTE ON FUNCTION public.create_stock_transfer(uuid, uuid, uuid, text, text, jsonb, date) TO authenticated;


CREATE OR REPLACE FUNCTION public.ship_stock_transfer(
    p_transfer_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_transfer record;
    v_has_perm boolean;
    v_line record;
    v_source_available integer;
BEGIN
    SELECT * INTO v_transfer
    FROM public.stock_transfers
    WHERE id = p_transfer_id
    FOR UPDATE;

    IF v_transfer.id IS NULL THEN
        RAISE EXCEPTION 'Transfer not found: %', p_transfer_id;
    END IF;

    v_has_perm := public.is_business_owner(v_transfer.business_id)
        OR public.has_business_permission(v_transfer.business_id, 'transfers.manage');

    IF NOT v_has_perm THEN
        RAISE EXCEPTION 'Access denied: requires transfers.manage permission';
    END IF;

    IF v_transfer.status <> 'draft' AND v_transfer.status <> 'pending' THEN
        RAISE EXCEPTION 'Only draft or pending transfers can be shipped. Current status: %', v_transfer.status;
    END IF;

    -- Deduct stock for all lines
    FOR v_line IN
        SELECT * FROM public.stock_transfer_lines
        WHERE transfer_id = p_transfer_id
    LOOP
        IF v_line.variant_id IS NOT NULL THEN
            SELECT available_qty INTO v_source_available
            FROM public.inventory_balances
            WHERE business_id = v_transfer.business_id
              AND location_id = v_transfer.source_location_id
              AND variant_id = v_line.variant_id
            FOR UPDATE;

            IF COALESCE(v_source_available, 0) < v_line.quantity THEN
                RAISE EXCEPTION 'Insufficient stock for product "%" at source location (available: %, requested: %)',
                    v_line.product_name, COALESCE(v_source_available, 0), v_line.quantity;
            END IF;

            UPDATE public.inventory_balances
            SET available_qty = available_qty - v_line.quantity,
                updated_at = now()
            WHERE business_id = v_transfer.business_id
              AND location_id = v_transfer.source_location_id
              AND variant_id = v_line.variant_id;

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
                v_transfer.business_id,
                v_transfer.source_location_id,
                v_line.variant_id,
                'transfer_out',
                -v_line.quantity,
                -v_line.quantity,
                0,
                0,
                'stock_transfer',
                p_transfer_id,
                'transfers',
                auth.uid(),
                now()
            );
        END IF;
    END LOOP;

    UPDATE public.stock_transfers
    SET status = 'in_transit',
        updated_at = now()
    WHERE id = p_transfer_id;

    RETURN jsonb_build_object(
        'id', p_transfer_id,
        'status', 'in_transit',
        'message', 'Transfer shipped successfully'
    );
END;
$$;

ALTER FUNCTION public.ship_stock_transfer(uuid) OWNER TO postgres;
GRANT EXECUTE ON FUNCTION public.ship_stock_transfer(uuid) TO authenticated;


CREATE OR REPLACE FUNCTION public.receive_stock_transfer(
    p_transfer_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_transfer record;
    v_has_perm boolean;
    v_line record;
    v_current_bal record;
BEGIN
    SELECT * INTO v_transfer
    FROM public.stock_transfers
    WHERE id = p_transfer_id
    FOR UPDATE;

    IF v_transfer.id IS NULL THEN
        RAISE EXCEPTION 'Transfer not found: %', p_transfer_id;
    END IF;

    v_has_perm := public.is_business_owner(v_transfer.business_id)
        OR public.has_business_permission(v_transfer.business_id, 'transfers.manage');

    IF NOT v_has_perm THEN
        RAISE EXCEPTION 'Access denied: requires transfers.manage permission';
    END IF;

    IF v_transfer.status <> 'in_transit' THEN
        RAISE EXCEPTION 'Only in_transit transfers can be received. Current status: %', v_transfer.status;
    END IF;

    -- Add stock for all lines to destination location
    FOR v_line IN
        SELECT * FROM public.stock_transfer_lines
        WHERE transfer_id = p_transfer_id
    LOOP
        IF v_line.variant_id IS NOT NULL THEN
            SELECT * INTO v_current_bal
            FROM public.inventory_balances
            WHERE business_id = v_transfer.business_id
              AND location_id = v_transfer.destination_location_id
              AND variant_id = v_line.variant_id
            FOR UPDATE;

            IF v_current_bal.id IS NULL THEN
                INSERT INTO public.inventory_balances (
                    business_id,
                    location_id,
                    variant_id,
                    available_qty,
                    committed_qty,
                    damaged_qty,
                    created_at,
                    updated_at
                ) VALUES (
                    v_transfer.business_id,
                    v_transfer.destination_location_id,
                    v_line.variant_id,
                    v_line.quantity,
                    0,
                    0,
                    now(),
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
                v_transfer.business_id,
                v_transfer.destination_location_id,
                v_line.variant_id,
                'transfer_in',
                v_line.quantity,
                v_line.quantity,
                0,
                0,
                'stock_transfer',
                p_transfer_id,
                'transfers',
                auth.uid(),
                now()
            );
        END IF;

        UPDATE public.stock_transfer_lines
        SET received_quantity = quantity,
            updated_at = now()
        WHERE id = v_line.id;
    END LOOP;

    UPDATE public.stock_transfers
    SET status = 'received',
        updated_at = now()
    WHERE id = p_transfer_id;

    RETURN jsonb_build_object(
        'id', p_transfer_id,
        'status', 'received',
        'message', 'Transfer received and inventory restocked successfully'
    );
END;
$$;

ALTER FUNCTION public.receive_stock_transfer(uuid) OWNER TO postgres;
GRANT EXECUTE ON FUNCTION public.receive_stock_transfer(uuid) TO authenticated;


CREATE OR REPLACE FUNCTION public.list_stock_transfers(
    p_business_id uuid
)
RETURNS TABLE (
    id uuid,
    transfer_number text,
    source_location_id uuid,
    source_location_name text,
    destination_location_id uuid,
    destination_location_name text,
    status text,
    expected_date date,
    notes text,
    total_items bigint,
    total_units bigint,
    created_at timestamptz,
    updated_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RETURN QUERY
    SELECT
        t.id,
        t.transfer_number,
        t.source_location_id,
        COALESCE(loc_src.name, 'Unknown Location') AS source_location_name,
        t.destination_location_id,
        COALESCE(loc_dst.name, 'Unknown Location') AS destination_location_name,
        t.status,
        t.expected_date,
        t.notes,
        COALESCE(count(tl.id), 0) AS total_items,
        COALESCE(sum(tl.quantity), 0) AS total_units,
        t.created_at,
        t.updated_at
    FROM public.stock_transfers t
    LEFT JOIN public.locations loc_src ON loc_src.id = t.source_location_id
    LEFT JOIN public.locations loc_dst ON loc_dst.id = t.destination_location_id
    LEFT JOIN public.stock_transfer_lines tl ON tl.transfer_id = t.id
    WHERE t.business_id = p_business_id
    GROUP BY t.id, loc_src.name, loc_dst.name
    ORDER BY t.created_at DESC;
END;
$$;

ALTER FUNCTION public.list_stock_transfers(uuid) OWNER TO postgres;
GRANT EXECUTE ON FUNCTION public.list_stock_transfers(uuid) TO authenticated;


-- 5. FUNCTION delete_my_account() (H-09)

-- Allow owner_user_id to be NULL on businesses so deleted sole owners can be anonymised
ALTER TABLE public.businesses ALTER COLUMN owner_user_id DROP NOT NULL;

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

    -- 2. Anonymise audit references across system (preserves append-only ledger & sales)
    UPDATE public.inventory_ledger SET actor_id = NULL WHERE actor_id = v_user_id;
    UPDATE public.sales SET created_by = NULL WHERE created_by = v_user_id;
    UPDATE public.sales SET held_by = NULL WHERE held_by = v_user_id;
    UPDATE public.purchase_orders SET created_by = NULL WHERE created_by = v_user_id;
    UPDATE public.stock_transfers SET created_by = NULL WHERE created_by = v_user_id;

    -- 3. Delete user memberships and invitations
    DELETE FROM public.memberships WHERE user_id = v_user_id;
    IF v_email IS NOT NULL THEN
        DELETE FROM public.business_invitations WHERE email = v_email;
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


-- 6. INVARIANT CHECKS (Must raise if any expected object is missing)
DO $$
BEGIN
    -- Check unique indexes
    IF NOT EXISTS (
        SELECT 1 FROM pg_indexes
        WHERE schemaname = 'public' AND tablename = 'suppliers' AND indexname = 'idx_suppliers_biz_lower_name'
    ) THEN
        RAISE EXCEPTION 'Assertion failed: idx_suppliers_biz_lower_name is missing';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_indexes
        WHERE schemaname = 'public' AND tablename = 'collections' AND indexname = 'idx_collections_biz_lower_name'
    ) THEN
        RAISE EXCEPTION 'Assertion failed: idx_collections_biz_lower_name is missing';
    END IF;

    -- Check transfer tables
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.tables
        WHERE table_schema = 'public' AND table_name = 'stock_transfers'
    ) THEN
        RAISE EXCEPTION 'Assertion failed: stock_transfers table is missing';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM information_schema.tables
        WHERE table_schema = 'public' AND table_name = 'stock_transfer_lines'
    ) THEN
        RAISE EXCEPTION 'Assertion failed: stock_transfer_lines table is missing';
    END IF;

    -- Check RPCs
    IF NOT EXISTS (
        SELECT 1 FROM pg_proc WHERE proname = 'create_stock_transfer'
    ) THEN
        RAISE EXCEPTION 'Assertion failed: create_stock_transfer RPC is missing';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc WHERE proname = 'ship_stock_transfer'
    ) THEN
        RAISE EXCEPTION 'Assertion failed: ship_stock_transfer RPC is missing';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc WHERE proname = 'receive_stock_transfer'
    ) THEN
        RAISE EXCEPTION 'Assertion failed: receive_stock_transfer RPC is missing';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc WHERE proname = 'list_stock_transfers'
    ) THEN
        RAISE EXCEPTION 'Assertion failed: list_stock_transfers RPC is missing';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc WHERE proname = 'delete_my_account'
    ) THEN
        RAISE EXCEPTION 'Assertion failed: delete_my_account RPC is missing';
    END IF;
END $$;
