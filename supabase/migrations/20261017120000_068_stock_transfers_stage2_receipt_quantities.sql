-- ==============================================================================
-- Migration: 20261017120000_068_stock_transfers_stage2_receipt_quantities.sql
-- Description: Stock Transfers Stage 2 — Line Quantity Controls in Receiving
--
-- Domain Invariant:
-- - Resolves receipt semantics: destination balance only increases by verified
--   received quantities (INV-10: no invisible balance increases).
-- - Backward-compatible: p_lines defaults to NULL (full receipt of all lines).
-- - If p_lines is supplied, validates 0 <= received_quantity <= line.quantity.
-- - Immutable ledger entry transfer_in records exact received_quantity.
-- ==============================================================================

BEGIN;

DROP FUNCTION IF EXISTS public.receive_stock_transfer(uuid);

CREATE OR REPLACE FUNCTION public.receive_stock_transfer(
    p_transfer_id uuid,
    p_lines jsonb DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_transfer record;
    v_line record;
    v_line_elem jsonb;
    v_rcv_qty integer;
    v_existing_rcv_qty integer;
    v_is_idempotent_replay boolean := false;
BEGIN
    -- 1. Lock and validate transfer header
    SELECT * INTO v_transfer
    FROM public.stock_transfers
    WHERE id = p_transfer_id
    FOR UPDATE;

    IF v_transfer.id IS NULL THEN
        RAISE EXCEPTION 'Stock transfer % not found', p_transfer_id;
    END IF;

    -- 2. Authorization: Caller must be business owner or hold transfers.manage
    IF NOT (
        public.is_business_owner(v_transfer.business_id)
        OR public.has_business_permission(v_transfer.business_id, 'transfers.manage')
    ) THEN
        RAISE EXCEPTION 'Access denied: requires transfers.manage permission'
            USING ERRCODE = '42501';
    END IF;

    -- 3. Idempotent Replay Handling
    IF v_transfer.status = 'received' THEN
        RETURN jsonb_build_object(
            'id', p_transfer_id,
            'status', 'received',
            'idempotent_replay', true,
            'message', 'Transfer was already marked received. No duplicate stock or ledger changes were made.'
        );
    END IF;

    -- 4. Status Check
    IF v_transfer.status <> 'in_transit' THEN
        RAISE EXCEPTION 'Only in_transit transfers can be received. Current status: %', v_transfer.status;
    END IF;

    -- 5. Process lines in deterministic order (ORDER BY variant_id, id)
    FOR v_line IN
        SELECT * FROM public.stock_transfer_lines
        WHERE transfer_id = p_transfer_id
        ORDER BY variant_id, id
    LOOP
        -- Determine received quantity for this line
        v_rcv_qty := v_line.quantity; -- default to full line quantity

        IF p_lines IS NOT NULL AND jsonb_typeof(p_lines) = 'array' THEN
            -- Find matching line element by line_id, variant_id, or sku
            SELECT elem INTO v_line_elem
            FROM jsonb_array_elements(p_lines) elem
            WHERE (elem->>'id' IS NOT NULL AND elem->>'id' = v_line.id::text)
               OR (elem->>'line_id' IS NOT NULL AND elem->>'line_id' = v_line.id::text)
               OR (elem->>'variant_id' IS NOT NULL AND elem->>'variant_id' = v_line.variant_id::text)
               OR (elem->>'sku' IS NOT NULL AND v_line.sku IS NOT NULL AND elem->>'sku' = v_line.sku)
            LIMIT 1;

            IF v_line_elem IS NOT NULL AND v_line_elem->>'received_quantity' IS NOT NULL THEN
                v_rcv_qty := (v_line_elem->>'received_quantity')::integer;
            END IF;
        END IF;

        -- Validate line receipt range
        IF v_rcv_qty < 0 THEN
            RAISE EXCEPTION 'Received quantity cannot be negative for product "%": %',
                v_line.product_name, v_rcv_qty;
        END IF;

        IF v_rcv_qty > v_line.quantity THEN
            RAISE EXCEPTION 'Received quantity (%) exceeds transferred quantity (%) for product "%"',
                v_rcv_qty, v_line.quantity, v_line.product_name;
        END IF;

        -- Apply inventory balance increase at destination if v_rcv_qty > 0
        IF v_line.variant_id IS NOT NULL AND v_rcv_qty > 0 THEN
            INSERT INTO public.inventory_balances (
                business_id,
                location_id,
                variant_id,
                available_qty,
                committed_qty,
                damaged_qty,
                updated_at
            ) VALUES (
                v_transfer.business_id,
                v_transfer.destination_location_id,
                v_line.variant_id,
                v_rcv_qty,
                0,
                0,
                now()
            )
            ON CONFLICT (business_id, location_id, variant_id) DO UPDATE
            SET available_qty = public.inventory_balances.available_qty + EXCLUDED.available_qty,
                updated_at = now();

            -- Immutable inventory ledger entry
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
                v_rcv_qty,
                v_rcv_qty,
                0,
                0,
                'stock_transfer',
                p_transfer_id,
                'transfer',
                auth.uid(),
                now()
            );
        END IF;

        -- Record actual received quantity on the line
        UPDATE public.stock_transfer_lines
        SET received_quantity = v_rcv_qty,
            updated_at = now()
        WHERE id = v_line.id;
    END LOOP;

    -- 6. Transition transfer status to received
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

ALTER FUNCTION public.receive_stock_transfer(uuid, jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.receive_stock_transfer(uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.receive_stock_transfer(uuid, jsonb) TO authenticated, service_role;

-- Record migration history atomically
INSERT INTO supabase_migrations.schema_migrations (version, name)
VALUES ('20261017120000', '068_stock_transfers_stage2_receipt_quantities')
ON CONFLICT (version) DO NOTHING;

COMMIT;
