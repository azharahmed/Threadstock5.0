-- ============================================================================
-- Migration: 20261012130000_059_fix_stock_transfers_contract.sql
-- Description:
--   1. Correct contradictory create-and-ship state transition in create_stock_transfer.
--      Transfers requested with p_status = 'in_transit' are initialized as 'draft',
--      populated with line items, and dispatched via ship_stock_transfer atomically,
--      returning final status 'in_transit'.
--   2. Enforce canonical ledger source ('transfer') across ship_stock_transfer,
--      receive_stock_transfer, and cancel_stock_transfer, strictly adhering to
--      inventory_ledger_source_check (Constraint 23514 prevention).
--   3. Preserve SEC-01 location authorization, permissions, and row-level locks.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Hardened create_stock_transfer
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.create_stock_transfer(
    p_business_id uuid,
    p_source_location_id uuid,
    p_destination_location_id uuid,
    p_status text DEFAULT 'draft',
    p_notes text DEFAULT NULL,
    p_lines jsonb DEFAULT '[]'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_has_perm boolean;
    v_transfer_id uuid;
    v_transfer_number text;
    v_seq integer;
    v_line record;
    v_resolved_vid uuid;
    v_initial_status text;
BEGIN
    -- Permission check
    v_has_perm := public.is_business_owner(p_business_id)
        OR public.has_business_permission(p_business_id, 'transfers.manage');

    IF NOT v_has_perm THEN
        RAISE EXCEPTION 'Access denied: requires transfers.manage permission';
    END IF;

    -- Validate permitted initial statuses (strictly draft or in_transit)
    IF p_status NOT IN ('draft', 'in_transit') THEN
        RAISE EXCEPTION 'Invalid transfer status for creation: %. Permitted: draft, in_transit', p_status;
    END IF;

    IF p_source_location_id = p_destination_location_id THEN
        RAISE EXCEPTION 'Source and destination locations must be different';
    END IF;

    -- Location Authorization Guard (SEC-01): Creator must be authorized for source location
    PERFORM public.require_location_access(p_business_id, p_source_location_id);

    -- Destination location validation: Must exist, belong to business, and be active
    IF NOT EXISTS (
        SELECT 1 FROM public.locations
        WHERE id = p_destination_location_id
          AND business_id = p_business_id
          AND status = 'active'
    ) THEN
        RAISE EXCEPTION 'Destination location does not exist, is inactive, or does not belong to this business'
            USING ERRCODE = '23503';
    END IF;

    -- Require line items if dispatching immediately
    IF p_status = 'in_transit' AND (p_lines IS NULL OR jsonb_array_length(p_lines) = 0) THEN
        RAISE EXCEPTION 'Cannot ship a transfer with no line items';
    END IF;

    -- Generate Transfer Number: TRF-YYYYMMDD-XXXX
    SELECT count(*) + 1 INTO v_seq
    FROM public.stock_transfers
    WHERE business_id = p_business_id;

    v_transfer_number := 'TRF-' || to_char(now(), 'YYYYMMDD') || '-' || lpad(v_seq::text, 4, '0');

    -- State machine fix: If requested status is 'in_transit', create as 'draft' first
    -- so ship_stock_transfer can validate and execute dispatch transition cleanly
    v_initial_status := CASE WHEN p_status = 'in_transit' THEN 'draft' ELSE p_status END;

    INSERT INTO public.stock_transfers (
        business_id,
        transfer_number,
        source_location_id,
        destination_location_id,
        status,
        notes,
        created_by
    ) VALUES (
        p_business_id,
        v_transfer_number,
        p_source_location_id,
        p_destination_location_id,
        v_initial_status,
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
                RAISE EXCEPTION 'Transfer quantity must be greater than zero for %', v_line.product_name;
            END IF;

            v_resolved_vid := v_line.variant_id;
            IF v_resolved_vid IS NULL AND v_line.sku IS NOT NULL THEN
                SELECT pv.id INTO v_resolved_vid
                FROM public.product_variants pv
                JOIN public.products p ON p.id = pv.product_id
                WHERE p.business_id = p_business_id AND pv.sku = v_line.sku
                LIMIT 1;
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

    -- If requested status was in_transit, execute shipment atomically
    IF p_status = 'in_transit' THEN
        PERFORM public.ship_stock_transfer(v_transfer_id);
    END IF;

    RETURN jsonb_build_object(
        'id', v_transfer_id,
        'transfer_number', v_transfer_number,
        'status', p_status,
        'message', 'Transfer created successfully'
    );
END;
$$;

ALTER FUNCTION public.create_stock_transfer(uuid, uuid, uuid, text, text, jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.create_stock_transfer(uuid, uuid, uuid, text, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_stock_transfer(uuid, uuid, uuid, text, text, jsonb) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. Hardened ship_stock_transfer (Canonical source = 'transfer')
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.ship_stock_transfer(
    p_transfer_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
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

    -- Location Authorization Guard (SEC-01): Dispatcher must have source location access
    PERFORM public.require_location_access(v_transfer.business_id, v_transfer.source_location_id);

    IF v_transfer.status <> 'draft' THEN
        RAISE EXCEPTION 'Only draft transfers can be shipped. Current status: %', v_transfer.status;
    END IF;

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
                'transfer',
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
REVOKE ALL ON FUNCTION public.ship_stock_transfer(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ship_stock_transfer(uuid) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. Hardened receive_stock_transfer (Canonical source = 'transfer')
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.receive_stock_transfer(
    p_transfer_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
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

    -- Location Authorization Guard (SEC-01): Receiver must have destination location access
    PERFORM public.require_location_access(v_transfer.business_id, v_transfer.destination_location_id);

    IF v_transfer.status <> 'in_transit' THEN
        RAISE EXCEPTION 'Only in_transit transfers can be received. Current status: %', v_transfer.status;
    END IF;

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
                'transfer',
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
REVOKE ALL ON FUNCTION public.receive_stock_transfer(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.receive_stock_transfer(uuid) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. Hardened cancel_stock_transfer (Canonical source = 'transfer')
-- ----------------------------------------------------------------------------
-- Drop redundant single-argument overload if it exists to eliminate PostgREST resolution ambiguity
DROP FUNCTION IF EXISTS public.cancel_stock_transfer(uuid);

CREATE OR REPLACE FUNCTION public.cancel_stock_transfer(
    p_transfer_id uuid,
    p_reason text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_transfer record;
    v_has_perm boolean;
    v_line record;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Not authenticated';
    END IF;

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

    -- Location Authorization Guard (SEC-01): Operator must have source location access
    PERFORM public.require_location_access(v_transfer.business_id, v_transfer.source_location_id);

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

    -- If in_transit, return stock to source location and record in immutable ledger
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
                    'transfer',
                    auth.uid(),
                    now()
                );
            END IF;
        END LOOP;
    END IF;

    UPDATE public.stock_transfers
    SET status = 'cancelled',
        notes = CASE
            WHEN p_reason IS NOT NULL AND trim(p_reason) <> '' THEN
                CASE
                    WHEN notes IS NULL OR trim(notes) = '' THEN 'Cancellation reason: ' || trim(p_reason)
                    ELSE notes || E'\nCancellation reason: ' || trim(p_reason)
                END
            ELSE notes
        END,
        updated_at = now()
    WHERE id = p_transfer_id;

    RETURN jsonb_build_object(
        'id', p_transfer_id,
        'status', 'cancelled',
        'message', 'Transfer cancelled successfully'
    );
END;
$$;

ALTER FUNCTION public.cancel_stock_transfer(uuid, text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.cancel_stock_transfer(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_stock_transfer(uuid, text) TO authenticated, service_role;
