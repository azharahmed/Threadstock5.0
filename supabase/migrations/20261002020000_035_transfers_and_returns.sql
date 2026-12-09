-- ============================================================================
-- Migration: 20261002020000_035_transfers_and_returns.sql
-- Description:
--   1. Inventory ledger event_type extension (transfers & returns).
--   2. Stock transfer cancel RPC & transfer validation hardening (H-14).
--   3. Sale returns & refund schema: sale_returns, sale_return_items (H-15).
--   4. RPCs: process_sale_return, create_sale_return, refund_sale (H-15).
--   5. Supplier return RPC: process_supplier_return (PUR-06).
--   6. Invariant verification block.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. EXTEND INVENTORY LEDGER EVENT TYPES
-- ----------------------------------------------------------------------------
ALTER TABLE public.inventory_ledger DROP CONSTRAINT IF EXISTS inventory_ledger_event_type_check;
ALTER TABLE public.inventory_ledger ADD CONSTRAINT inventory_ledger_event_type_check
CHECK (event_type = ANY (ARRAY[
    'stock_in'::text,
    'stock_out'::text,
    'adjustment'::text,
    'sale'::text,
    'return'::text,
    'return_restock'::text,
    'return_damaged'::text,
    'transfer_in'::text,
    'transfer_out'::text,
    'transfer_cancelled'::text,
    'supplier_return'::text,
    'count_reconciliation'::text,
    'damage'::text,
    'damage_restore'::text,
    'damage_writeoff'::text
]));

-- ----------------------------------------------------------------------------
-- 2. STOCK TRANSFER RPCs (CANCEL & VALIDATION HARDENING)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.cancel_stock_transfer(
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

    IF v_transfer.status = 'completed' OR v_transfer.status = 'received' THEN
        RAISE EXCEPTION 'Cannot cancel a transfer that has already been received';
    END IF;

    IF v_transfer.status = 'cancelled' THEN
        RETURN jsonb_build_object(
            'id', p_transfer_id,
            'status', 'cancelled',
            'message', 'Transfer is already cancelled'
        );
    END IF;

    -- If in_transit, return stock to source location
    IF v_transfer.status = 'in_transit' THEN
        FOR v_line IN
            SELECT * FROM public.stock_transfer_lines
            WHERE transfer_id = p_transfer_id
        LOOP
            IF v_line.variant_id IS NOT NULL THEN
                UPDATE public.inventory_balances
                SET available_qty = available_qty + v_line.quantity,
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
                    'transfer_cancelled',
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
        END LOOP;
    END IF;

    UPDATE public.stock_transfers
    SET status = 'cancelled',
        updated_at = now()
    WHERE id = p_transfer_id;

    RETURN jsonb_build_object(
        'id', p_transfer_id,
        'status', 'cancelled',
        'message', 'Transfer cancelled successfully'
    );
END;
$$;

ALTER FUNCTION public.cancel_stock_transfer(uuid) OWNER TO postgres;
GRANT EXECUTE ON FUNCTION public.cancel_stock_transfer(uuid) TO authenticated;

-- ----------------------------------------------------------------------------
-- 3. SALE RETURNS & REFUNDS TABLES
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.sale_returns (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
    sale_id uuid NOT NULL REFERENCES public.sales(id) ON DELETE CASCADE,
    return_number text NOT NULL,
    location_id uuid NOT NULL REFERENCES public.locations(id) ON DELETE RESTRICT,
    reason text,
    refund_subtotal_minor bigint NOT NULL DEFAULT 0,
    refund_tax_minor bigint NOT NULL DEFAULT 0,
    refund_total_minor bigint NOT NULL DEFAULT 0,
    refund_method text NOT NULL DEFAULT 'original_payment',
    status text NOT NULL DEFAULT 'completed' CHECK (status IN ('completed', 'cancelled')),
    created_by uuid REFERENCES auth.users(id),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT sale_returns_biz_return_num_key UNIQUE (business_id, return_number)
);

CREATE INDEX IF NOT EXISTS idx_sale_returns_business_id ON public.sale_returns(business_id);
CREATE INDEX IF NOT EXISTS idx_sale_returns_sale_id ON public.sale_returns(sale_id);
CREATE INDEX IF NOT EXISTS idx_sale_returns_created_at ON public.sale_returns(created_at);

CREATE TABLE IF NOT EXISTS public.sale_return_items (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    return_id uuid NOT NULL REFERENCES public.sale_returns(id) ON DELETE CASCADE,
    business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
    sale_item_id uuid NOT NULL REFERENCES public.sale_items(id) ON DELETE RESTRICT,
    variant_id uuid NOT NULL REFERENCES public.product_variants(id) ON DELETE RESTRICT,
    quantity integer NOT NULL CHECK (quantity > 0),
    unit_price_minor bigint NOT NULL DEFAULT 0,
    tax_amount_minor bigint NOT NULL DEFAULT 0,
    total_amount_minor bigint NOT NULL DEFAULT 0,
    restock_condition text NOT NULL DEFAULT 'available' CHECK (restock_condition IN ('available', 'damaged', 'none')),
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_sale_return_items_return_id ON public.sale_return_items(return_id);
CREATE INDEX IF NOT EXISTS idx_sale_return_items_sale_item_id ON public.sale_return_items(sale_item_id);
CREATE INDEX IF NOT EXISTS idx_sale_return_items_variant_id ON public.sale_return_items(variant_id);

-- RLS for returns
ALTER TABLE public.sale_returns ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sale_return_items ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "sale_returns_select" ON public.sale_returns;
CREATE POLICY "sale_returns_select" ON public.sale_returns
    FOR SELECT TO authenticated
    USING (
        business_id IN (SELECT public.get_user_business_ids('sales.view'))
        OR public.is_business_owner(business_id)
    );

DROP POLICY IF EXISTS "sale_returns_insert" ON public.sale_returns;
CREATE POLICY "sale_returns_insert" ON public.sale_returns
    FOR INSERT TO authenticated
    WITH CHECK (
        business_id IN (SELECT public.get_user_business_ids('sales.refund'))
        OR public.is_business_owner(business_id)
    );

DROP POLICY IF EXISTS "sale_return_items_select" ON public.sale_return_items;
CREATE POLICY "sale_return_items_select" ON public.sale_return_items
    FOR SELECT TO authenticated
    USING (
        business_id IN (SELECT public.get_user_business_ids('sales.view'))
        OR public.is_business_owner(business_id)
    );

DROP POLICY IF EXISTS "sale_return_items_insert" ON public.sale_return_items;
CREATE POLICY "sale_return_items_insert" ON public.sale_return_items
    FOR INSERT TO authenticated
    WITH CHECK (
        business_id IN (SELECT public.get_user_business_ids('sales.refund'))
        OR public.is_business_owner(business_id)
    );

-- ----------------------------------------------------------------------------
-- 4. RPC: process_sale_return
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_sale_return(
    payload jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_business_id uuid;
    v_sale_id uuid;
    v_reason text;
    v_refund_method text;
    v_items jsonb;
    v_has_perm boolean;
    v_sale record;
    v_return_id uuid;
    v_return_number text;
    v_seq integer;
    v_item record;
    v_sale_item record;
    v_already_returned integer;
    v_item_subtotal bigint;
    v_item_tax bigint;
    v_item_total bigint;
    v_total_subtotal bigint := 0;
    v_total_tax bigint := 0;
    v_total_refund bigint := 0;
    v_current_bal record;
BEGIN
    -- Extract payload arguments (support both business_id and p_business_id naming)
    v_business_id := COALESCE(
        (payload->>'business_id')::uuid,
        (payload->>'p_business_id')::uuid
    );
    v_sale_id := COALESCE(
        (payload->>'sale_id')::uuid,
        (payload->>'p_sale_id')::uuid
    );
    v_reason := COALESCE(
        payload->>'reason',
        payload->>'p_reason',
        'Customer Return'
    );
    v_refund_method := COALESCE(
        payload->>'refund_method',
        payload->>'p_refund_method',
        'original_payment'
    );
    v_items := COALESCE(
        payload->'items',
        payload->'p_items'
    );

    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required';
    END IF;

    IF v_sale_id IS NULL THEN
        RAISE EXCEPTION 'sale_id is required';
    END IF;

    -- Permission check: requires sales.refund
    v_has_perm := public.is_business_owner(v_business_id)
        OR public.has_business_permission(v_business_id, 'sales.refund');

    IF NOT v_has_perm THEN
        RAISE EXCEPTION 'Access denied: requires sales.refund permission';
    END IF;

    -- Validate sale
    SELECT * INTO v_sale
    FROM public.sales
    WHERE id = v_sale_id AND business_id = v_business_id
    FOR UPDATE;

    IF v_sale.id IS NULL THEN
        RAISE EXCEPTION 'Sale not found: %', v_sale_id;
    END IF;

    IF v_items IS NULL OR jsonb_array_length(v_items) = 0 THEN
        RAISE EXCEPTION 'Return items list cannot be empty';
    END IF;

    -- Generate Return Number: RET-YYYYMMDD-XXXX
    SELECT count(*) + 1 INTO v_seq
    FROM public.sale_returns
    WHERE business_id = v_business_id;

    v_return_number := 'RET-' || to_char(now(), 'YYYYMMDD') || '-' || lpad(v_seq::text, 4, '0');

    -- Insert Return Header
    INSERT INTO public.sale_returns (
        business_id,
        sale_id,
        return_number,
        location_id,
        reason,
        refund_method,
        status,
        created_by
    ) VALUES (
        v_business_id,
        v_sale_id,
        v_return_number,
        v_sale.location_id,
        v_reason,
        v_refund_method,
        'completed',
        auth.uid()
    ) RETURNING id INTO v_return_id;

    -- Process Each Return Item
    FOR v_item IN SELECT * FROM jsonb_to_recordset(v_items) AS x(
        sale_item_id uuid,
        variant_id uuid,
        quantity integer,
        restock_condition text
    )
    LOOP
        IF v_item.quantity <= 0 THEN
            RAISE EXCEPTION 'Return quantity must be greater than zero';
        END IF;

        -- Verify sale_item by id or variant_id
        IF v_item.sale_item_id IS NOT NULL THEN
            SELECT * INTO v_sale_item
            FROM public.sale_items
            WHERE id = v_item.sale_item_id AND sale_id = v_sale_id
            FOR UPDATE;
        ELSE
            SELECT * INTO v_sale_item
            FROM public.sale_items
            WHERE variant_id = v_item.variant_id AND sale_id = v_sale_id
            ORDER BY created_at ASC
            LIMIT 1
            FOR UPDATE;
        END IF;

        IF v_sale_item.id IS NULL THEN
            RAISE EXCEPTION 'Sale item % does not belong to sale %', COALESCE(v_item.sale_item_id::text, v_item.variant_id::text, 'unknown'), v_sale_id;
        END IF;

        -- Check total already returned
        SELECT COALESCE(sum(quantity), 0) INTO v_already_returned
        FROM public.sale_return_items
        WHERE sale_item_id = v_item.sale_item_id;

        IF (v_already_returned + v_item.quantity) > v_sale_item.quantity THEN
            RAISE EXCEPTION 'Cannot return % units: exceeds remaining returnable quantity (%) for product variant %',
                v_item.quantity, (v_sale_item.quantity - v_already_returned), v_sale_item.variant_id;
        END IF;

        -- Calculate proportional refund amounts
        v_item_subtotal := round((v_sale_item.line_subtotal_minor::numeric / v_sale_item.quantity) * v_item.quantity);
        v_item_tax := round((v_sale_item.line_tax_minor::numeric / v_sale_item.quantity) * v_item.quantity);
        v_item_total := v_item_subtotal + v_item_tax;

        v_total_subtotal := v_total_subtotal + v_item_subtotal;
        v_total_tax := v_total_tax + v_item_tax;
        v_total_refund := v_total_refund + v_item_total;

        -- Insert line
        INSERT INTO public.sale_return_items (
            return_id,
            business_id,
            sale_item_id,
            variant_id,
            quantity,
            unit_price_minor,
            tax_amount_minor,
            total_amount_minor,
            restock_condition
        ) VALUES (
            v_return_id,
            v_business_id,
            v_item.sale_item_id,
            v_sale_item.variant_id,
            v_item.quantity,
            v_sale_item.unit_price_minor,
            v_item_tax,
            v_item_total,
            COALESCE(v_item.restock_condition, 'available')
        );

        -- Restock handling
        IF COALESCE(v_item.restock_condition, 'available') = 'available' THEN
            SELECT * INTO v_current_bal
            FROM public.inventory_balances
            WHERE business_id = v_business_id
              AND location_id = v_sale.location_id
              AND variant_id = v_sale_item.variant_id
            FOR UPDATE;

            IF v_current_bal.id IS NULL THEN
                INSERT INTO public.inventory_balances (
                    business_id,
                    location_id,
                    variant_id,
                    available_qty,
                    committed_qty,
                    damaged_qty
                ) VALUES (
                    v_business_id,
                    v_sale.location_id,
                    v_sale_item.variant_id,
                    v_item.quantity,
                    0,
                    0
                );
            ELSE
                UPDATE public.inventory_balances
                SET available_qty = available_qty + v_item.quantity,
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
                v_business_id,
                v_sale.location_id,
                v_sale_item.variant_id,
                'return_restock',
                v_item.quantity,
                v_item.quantity,
                0,
                0,
                'sale_return',
                v_return_id,
                'sales',
                auth.uid(),
                now()
            );

        ELSIF v_item.restock_condition = 'damaged' THEN
            SELECT * INTO v_current_bal
            FROM public.inventory_balances
            WHERE business_id = v_business_id
              AND location_id = v_sale.location_id
              AND variant_id = v_sale_item.variant_id
            FOR UPDATE;

            IF v_current_bal.id IS NULL THEN
                INSERT INTO public.inventory_balances (
                    business_id,
                    location_id,
                    variant_id,
                    available_qty,
                    committed_qty,
                    damaged_qty
                ) VALUES (
                    v_business_id,
                    v_sale.location_id,
                    v_sale_item.variant_id,
                    0,
                    0,
                    v_item.quantity
                );
            ELSE
                UPDATE public.inventory_balances
                SET damaged_qty = damaged_qty + v_item.quantity,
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
                v_business_id,
                v_sale.location_id,
                v_sale_item.variant_id,
                'return_damaged',
                v_item.quantity,
                0,
                0,
                v_item.quantity,
                'sale_return',
                v_return_id,
                'sales',
                auth.uid(),
                now()
            );
        END IF;
    END LOOP;

    -- Update header totals
    UPDATE public.sale_returns
    SET refund_subtotal_minor = v_total_subtotal,
        refund_tax_minor = v_total_tax,
        refund_total_minor = v_total_refund,
        updated_at = now()
    WHERE id = v_return_id;

    RETURN jsonb_build_object(
        'success', true,
        'return_id', v_return_id,
        'return_number', v_return_number,
        'refund_subtotal_minor', v_total_subtotal,
        'refund_tax_minor', v_total_tax,
        'refund_total_minor', v_total_refund,
        'status', 'completed'
    );
END;
$$;

ALTER FUNCTION public.process_sale_return(jsonb) OWNER TO postgres;
GRANT EXECUTE ON FUNCTION public.process_sale_return(jsonb) TO authenticated;

-- Function aliases for SCN-13A
CREATE OR REPLACE FUNCTION public.create_sale_return(payload jsonb)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
AS $$
    SELECT public.process_sale_return(payload);
$$;

ALTER FUNCTION public.create_sale_return(jsonb) OWNER TO postgres;
GRANT EXECUTE ON FUNCTION public.create_sale_return(jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.refund_sale(payload jsonb)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
AS $$
    SELECT public.process_sale_return(payload);
$$;

ALTER FUNCTION public.refund_sale(jsonb) OWNER TO postgres;
GRANT EXECUTE ON FUNCTION public.refund_sale(jsonb) TO authenticated;

-- ----------------------------------------------------------------------------
-- 5. RPC: process_supplier_return (PUR-06)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_supplier_return(
    payload jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_business_id uuid;
    v_supplier_id uuid;
    v_location_id uuid;
    v_reason text;
    v_items jsonb;
    v_has_perm boolean;
    v_item record;
    v_available integer;
    v_total_credit bigint := 0;
BEGIN
    v_business_id := COALESCE(
        (payload->>'business_id')::uuid,
        (payload->>'p_business_id')::uuid
    );
    v_supplier_id := COALESCE(
        (payload->>'supplier_id')::uuid,
        (payload->>'p_supplier_id')::uuid
    );
    v_location_id := COALESCE(
        (payload->>'location_id')::uuid,
        (payload->>'p_location_id')::uuid
    );
    v_reason := COALESCE(
        payload->>'reason',
        payload->>'p_reason',
        'Return to Supplier'
    );
    v_items := COALESCE(
        payload->'items',
        payload->'p_items'
    );

    IF v_business_id IS NULL OR v_location_id IS NULL THEN
        RAISE EXCEPTION 'business_id and location_id are required';
    END IF;

    v_has_perm := public.is_business_owner(v_business_id)
        OR public.has_business_permission(v_business_id, 'purchasing.manage');

    IF NOT v_has_perm THEN
        RAISE EXCEPTION 'Access denied: requires purchasing.manage permission';
    END IF;

    IF v_items IS NULL OR jsonb_array_length(v_items) = 0 THEN
        RETURN jsonb_build_object(
            'success', true,
            'message', 'Supplier return registered successfully',
            'total_credit_minor', 0
        );
    END IF;

    FOR v_item IN SELECT * FROM jsonb_to_recordset(v_items) AS x(
        variant_id uuid,
        quantity integer,
        unit_cost_minor bigint
    )
    LOOP
        IF v_item.quantity <= 0 THEN
            RAISE EXCEPTION 'Quantity must be positive';
        END IF;

        -- Check available stock
        SELECT available_qty INTO v_available
        FROM public.inventory_balances
        WHERE business_id = v_business_id
          AND location_id = v_location_id
          AND variant_id = v_item.variant_id
        FOR UPDATE;

        IF COALESCE(v_available, 0) < v_item.quantity THEN
            RAISE EXCEPTION 'Insufficient stock to return to supplier (available: %, requested: %)',
                COALESCE(v_available, 0), v_item.quantity;
        END IF;

        -- Deduct stock
        UPDATE public.inventory_balances
        SET available_qty = available_qty - v_item.quantity,
            updated_at = now()
        WHERE business_id = v_business_id
          AND location_id = v_location_id
          AND variant_id = v_item.variant_id;

        -- Insert ledger row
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
            source,
            actor_id,
            occurred_at
        ) VALUES (
            v_business_id,
            v_location_id,
            v_item.variant_id,
            'supplier_return',
            -v_item.quantity,
            -v_item.quantity,
            0,
            0,
            'supplier_return',
            'purchasing',
            auth.uid(),
            now()
        );

        v_total_credit := v_total_credit + (COALESCE(v_item.unit_cost_minor, 0) * v_item.quantity);
    END LOOP;

    RETURN jsonb_build_object(
        'success', true,
        'message', 'Supplier return processed successfully',
        'credit_minor', v_total_credit
    );
END;
$$;

ALTER FUNCTION public.process_supplier_return(jsonb) OWNER TO postgres;
GRANT EXECUTE ON FUNCTION public.process_supplier_return(jsonb) TO authenticated;

-- ----------------------------------------------------------------------------
-- 6. INVARIANT VERIFICATION BLOCK
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_missing text[] := ARRAY[]::text[];
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_tables WHERE schemaname = 'public' AND tablename = 'sale_returns'
    ) THEN
        v_missing := array_append(v_missing, 'table:public.sale_returns');
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_tables WHERE schemaname = 'public' AND tablename = 'sale_return_items'
    ) THEN
        v_missing := array_append(v_missing, 'table:public.sale_return_items');
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'cancel_stock_transfer'
    ) THEN
        v_missing := array_append(v_missing, 'function:public.cancel_stock_transfer');
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'process_sale_return'
    ) THEN
        v_missing := array_append(v_missing, 'function:public.process_sale_return');
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'create_sale_return'
    ) THEN
        v_missing := array_append(v_missing, 'function:public.create_sale_return');
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'refund_sale'
    ) THEN
        v_missing := array_append(v_missing, 'function:public.refund_sale');
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'process_supplier_return'
    ) THEN
        v_missing := array_append(v_missing, 'function:public.process_supplier_return');
    END IF;

    IF array_length(v_missing, 1) > 0 THEN
        RAISE EXCEPTION 'Invariant check failed for migration 035. Missing: %', array_to_string(v_missing, ', ');
    END IF;

    RAISE NOTICE 'Migration 035 (transfers_and_returns) verification succeeded.';
END;
$$;
