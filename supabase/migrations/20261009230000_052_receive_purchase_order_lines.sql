-- ============================================================================
-- ThreadStock Migration 052 (Final Revision)
-- File: 20261009230000_052_receive_purchase_order_lines.sql
-- Description:
--   1. Updates purchase_orders_status_check to include 'partially_received'.
--   2. Enforces invariant 0 <= received_quantity <= quantity on purchase_order_lines.
--   3. Creates public.purchase_order_receipts with unique (business_id, idempotency_key)
--      and RESTRICT on purchase_order_id to protect audit history.
--   4. Creates public.purchase_order_receipt_lines with unique (receipt_id, purchase_order_line_id).
--   5. Creates atomic, concurrency-safe public.receive_purchase_order_lines RPC:
--      - Hardened search_path = pg_catalog, public
--      - Explicit business authorization executed BEFORE idempotency replay lookup
--      - Strict canonical UUID validation and quantity integer overflow guards
--      - purchase_orders.destination_location_id is authoritative; zero arbitrary fallback
--      - Active destination location verification (status = 'active')
--      - Preserves inventory_balances trigger versioning and leaves last_counted_at untouched
--   6. Enforces strict immutable RLS policies on receipt tables.
--   7. Revokes default PUBLIC/anon execute privileges on the RPC.
--   8. Retains legacy public.receive_purchase_order for backward compatibility.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. UPDATE PURCHASE ORDERS STATUS CONSTRAINT TO ALLOW 'partially_received'
-- ----------------------------------------------------------------------------
ALTER TABLE public.purchase_orders
    DROP CONSTRAINT IF EXISTS purchase_orders_status_check;

ALTER TABLE public.purchase_orders
    ADD CONSTRAINT purchase_orders_status_check
    CHECK (status IN (
        'draft',
        'ordered',
        'awaiting_approval',
        'in_transit',
        'partially_received',
        'received',
        'cancelled'
    ));

-- ----------------------------------------------------------------------------
-- 2. ENFORCE RECEIVED QUANTITY INVARIANT ON PURCHASE ORDER LINES
-- ----------------------------------------------------------------------------
ALTER TABLE public.purchase_order_lines
    DROP CONSTRAINT IF EXISTS purchase_order_lines_received_quantity_check,
    DROP CONSTRAINT IF EXISTS po_lines_received_quantity_range_check;

ALTER TABLE public.purchase_order_lines
    ADD CONSTRAINT po_lines_received_quantity_range_check
    CHECK (received_quantity >= 0 AND received_quantity <= quantity);

-- ----------------------------------------------------------------------------
-- 3. CREATE PURCHASE ORDER RECEIPTS TABLE (HEADER AUDIT & IDEMPOTENCY LOCK)
-- ----------------------------------------------------------------------------
-- Fail-fast creation: fails loudly if incompatible table structure already exists
CREATE TABLE public.purchase_order_receipts (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
    purchase_order_id uuid NOT NULL REFERENCES public.purchase_orders(id) ON DELETE RESTRICT,
    destination_location_id uuid NOT NULL REFERENCES public.locations(id) ON DELETE RESTRICT,
    idempotency_key uuid NOT NULL,
    received_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
    received_at timestamptz NOT NULL DEFAULT now(),
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT purchase_order_receipts_biz_idempotency_key UNIQUE (business_id, idempotency_key)
);

CREATE INDEX idx_po_receipts_business_id
    ON public.purchase_order_receipts(business_id);
CREATE INDEX idx_po_receipts_po_id
    ON public.purchase_order_receipts(purchase_order_id);
CREATE INDEX idx_po_receipts_dest_loc
    ON public.purchase_order_receipts(destination_location_id);
CREATE INDEX idx_po_receipts_received_at
    ON public.purchase_order_receipts(received_at DESC);

-- ----------------------------------------------------------------------------
-- 4. CREATE PURCHASE ORDER RECEIPT LINES TABLE (LINE RECEIPT AUDIT)
-- ----------------------------------------------------------------------------
CREATE TABLE public.purchase_order_receipt_lines (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    receipt_id uuid NOT NULL REFERENCES public.purchase_order_receipts(id) ON DELETE CASCADE,
    business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
    purchase_order_line_id uuid NOT NULL REFERENCES public.purchase_order_lines(id) ON DELETE RESTRICT,
    variant_id uuid NOT NULL REFERENCES public.product_variants(id) ON DELETE RESTRICT,
    quantity integer NOT NULL CHECK (quantity > 0),
    unit_cost_cents bigint NOT NULL DEFAULT 0,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT po_receipt_lines_receipt_line_unique UNIQUE (receipt_id, purchase_order_line_id)
);

CREATE INDEX idx_po_receipt_lines_receipt_id
    ON public.purchase_order_receipt_lines(receipt_id);
CREATE INDEX idx_po_receipt_lines_business_id
    ON public.purchase_order_receipt_lines(business_id);
CREATE INDEX idx_po_receipt_lines_variant_id
    ON public.purchase_order_receipt_lines(variant_id);
CREATE INDEX idx_po_receipt_lines_po_line_id
    ON public.purchase_order_receipt_lines(purchase_order_line_id);

-- ----------------------------------------------------------------------------
-- 5. RLS AND IMMUTABILITY RULES FOR RECEIPT AUDIT TABLES
-- ----------------------------------------------------------------------------
ALTER TABLE public.purchase_order_receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.purchase_order_receipt_lines ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "po_receipts_select" ON public.purchase_order_receipts;
CREATE POLICY "po_receipts_select" ON public.purchase_order_receipts
FOR SELECT TO authenticated
USING (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'purchasing.view')
    OR public.has_business_permission(business_id, 'purchasing.manage')
    OR public.has_business_permission(business_id, 'purchasing.receive')
);

DROP POLICY IF EXISTS "po_receipt_lines_select" ON public.purchase_order_receipt_lines;
CREATE POLICY "po_receipt_lines_select" ON public.purchase_order_receipt_lines
FOR SELECT TO authenticated
USING (
    public.is_business_owner(business_id)
    OR public.has_business_permission(business_id, 'purchasing.view')
    OR public.has_business_permission(business_id, 'purchasing.manage')
    OR public.has_business_permission(business_id, 'purchasing.receive')
);

-- Deny direct client INSERT, UPDATE, DELETE to preserve audit immutability
REVOKE INSERT, UPDATE, DELETE ON public.purchase_order_receipts FROM authenticated, anon;
REVOKE INSERT, UPDATE, DELETE ON public.purchase_order_receipt_lines FROM authenticated, anon;

GRANT SELECT ON public.purchase_order_receipts TO authenticated;
GRANT SELECT ON public.purchase_order_receipt_lines TO authenticated;
GRANT ALL ON public.purchase_order_receipts TO service_role;
GRANT ALL ON public.purchase_order_receipt_lines TO service_role;

-- ----------------------------------------------------------------------------
-- 6. RPC: receive_purchase_order_lines
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.receive_purchase_order_lines(
    p_purchase_order_id uuid,
    p_receipt_idempotency_key uuid,
    p_received_items jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_user_id uuid;
    v_po record;
    v_business_id uuid;
    v_destination_id uuid;
    v_existing_receipt record;
    v_receipt_id uuid;
    v_total_items integer;
    v_distinct_items integer;
    v_item jsonb;
    v_raw_line_id text;
    v_raw_quantity text;
    v_item_qty integer;
    v_line record;
    v_all_received boolean;
    v_new_status text;
    v_return_lines jsonb := '[]'::jsonb;
BEGIN
    -- 1. Authentication check
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    -- 2. Basic parameter presence check
    IF p_purchase_order_id IS NULL THEN
        RAISE EXCEPTION 'Purchase order ID is required' USING ERRCODE = '22023';
    END IF;
    IF p_receipt_idempotency_key IS NULL THEN
        RAISE EXCEPTION 'Receipt idempotency key is required' USING ERRCODE = '22023';
    END IF;
    IF p_received_items IS NULL OR jsonb_typeof(p_received_items) != 'array' OR jsonb_array_length(p_received_items) = 0 THEN
        RAISE EXCEPTION 'Received items must be a non-empty array' USING ERRCODE = '22023';
    END IF;

    -- 3. Lock purchase order row to discover business_id and destination_location_id
    SELECT * INTO v_po
    FROM public.purchase_orders
    WHERE id = p_purchase_order_id
    FOR UPDATE;

    IF v_po.id IS NULL THEN
        RAISE EXCEPTION 'Purchase order not found' USING ERRCODE = 'P0002';
    END IF;

    v_business_id := v_po.business_id;

    -- 4. SECURITY GATE: Caller authorization MUST execute BEFORE any data is returned
    -- Even if an idempotency replay exists, an unauthorized caller must not read receipt records.
    IF NOT (
        public.is_business_owner(v_business_id)
        OR public.has_business_permission(v_business_id, 'purchasing.receive')
        OR public.has_business_permission(v_business_id, 'purchasing.manage')
    ) THEN
        RAISE EXCEPTION 'Permission denied: purchasing.receive required' USING ERRCODE = '42501';
    END IF;

    -- 5. Authoritative Idempotency Check (executed strictly AFTER authorization)
    -- Response semantics:
    --   - receipt lines quantity_received_now = original receipt quantities
    --   - PO cumulative quantities & status = current authoritative database state
    SELECT * INTO v_existing_receipt
    FROM public.purchase_order_receipts
    WHERE business_id = v_business_id AND idempotency_key = p_receipt_idempotency_key;

    IF v_existing_receipt.id IS NOT NULL THEN
        -- Verify idempotency key belongs to the same purchase order
        IF v_existing_receipt.purchase_order_id != p_purchase_order_id THEN
            RAISE EXCEPTION 'Idempotency key % has already been used for another purchase order',
                p_receipt_idempotency_key
                USING ERRCODE = '23505';
        END IF;

        -- Return replay of existing receipt without any state mutation
        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'line_id', rl.purchase_order_line_id,
                    'variant_id', rl.variant_id,
                    'quantity_received_now', rl.quantity,
                    'received_quantity', pol.received_quantity,
                    'ordered_quantity', pol.quantity,
                    'remaining_quantity', (pol.quantity - pol.received_quantity)
                )
            ),
            '[]'::jsonb
        ) INTO v_return_lines
        FROM public.purchase_order_receipt_lines rl
        JOIN public.purchase_order_lines pol ON pol.id = rl.purchase_order_line_id
        WHERE rl.receipt_id = v_existing_receipt.id;

        RETURN jsonb_build_object(
            'success', true,
            'idempotent_replay', true,
            'receipt_id', v_existing_receipt.id,
            'purchase_order_id', p_purchase_order_id,
            'purchase_order_status', v_po.status,
            'received_at', v_existing_receipt.received_at,
            'destination_location_id', v_existing_receipt.destination_location_id,
            'lines', v_return_lines
        );
    END IF;

    -- 6. Purchase order lifecycle validation
    IF v_po.status NOT IN ('ordered', 'in_transit', 'partially_received') THEN
        RAISE EXCEPTION 'Cannot receive items for purchase order in "%" status (must be ordered, in_transit, or partially_received)',
            v_po.status
            USING ERRCODE = '22023';
    END IF;

    -- 7. Destination location validation: purchase_orders.destination_location_id is strictly authoritative
    v_destination_id := v_po.destination_location_id;
    IF v_destination_id IS NULL THEN
        RAISE EXCEPTION 'Purchase order has no destination location. Set a Ship To location before receiving inventory.'
            USING ERRCODE = '22023';
    END IF;

    -- Validate destination belongs to this business and is currently ACTIVE
    IF NOT EXISTS (
        SELECT 1 FROM public.locations
        WHERE id = v_destination_id
          AND business_id = v_business_id
          AND status = 'active'
    ) THEN
        RAISE EXCEPTION 'Destination location % does not exist, is inactive, or does not belong to business %',
            v_destination_id, v_business_id
            USING ERRCODE = '22023';
    END IF;

    -- 8. Payload validation: check string format FIRST, prevent overflow before casting
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_received_items)
    LOOP
        v_raw_line_id := v_item->>'line_id';
        v_raw_quantity := v_item->>'quantity';

        -- Canonical 8-4-4-4-12 UUID format check before cast
        IF v_raw_line_id IS NULL OR v_raw_line_id !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
            RAISE EXCEPTION 'Invalid line_id format in payload: % (must be canonical 8-4-4-4-12 UUID)',
                COALESCE(v_raw_line_id, 'null')
                USING ERRCODE = '22023';
        END IF;

        -- Quantity integer validation: 1 to 9 digits prevents signed 32-bit integer overflow
        IF v_raw_quantity IS NULL OR v_raw_quantity !~ '^[0-9]{1,9}$' THEN
            RAISE EXCEPTION 'Invalid quantity in payload for line %: must be positive integer up to 9 digits',
                v_raw_line_id
                USING ERRCODE = '22023';
        END IF;

        IF v_raw_quantity::integer <= 0 THEN
            RAISE EXCEPTION 'Quantity for line % must be greater than zero',
                v_raw_line_id
                USING ERRCODE = '22023';
        END IF;
    END LOOP;

    -- Duplicate line_id rejection (executed safely after structural format validation)
    SELECT count(*), count(DISTINCT (item->>'line_id')::uuid)
    INTO v_total_items, v_distinct_items
    FROM jsonb_array_elements(p_received_items) AS item;

    IF v_total_items != v_distinct_items THEN
        RAISE EXCEPTION 'Duplicate line_id detected in receiving payload' USING ERRCODE = '22023';
    END IF;

    -- 9. Check all payload line_ids belong to this purchase order and business
    IF (
        SELECT count(DISTINCT (item->>'line_id')::uuid)
        FROM jsonb_array_elements(p_received_items) AS item
    ) != (
        SELECT count(*)
        FROM public.purchase_order_lines pol
        WHERE pol.purchase_order_id = p_purchase_order_id
          AND pol.business_id = v_business_id
          AND pol.id IN (
              SELECT (item->>'line_id')::uuid
              FROM jsonb_array_elements(p_received_items) AS item
          )
    ) THEN
        RAISE EXCEPTION 'One or more line_ids do not exist in purchase order %', p_purchase_order_id
            USING ERRCODE = 'P0002';
    END IF;

    -- 10. Lock all target purchase_order_lines in deterministic order (ORDER BY id)
    -- and perform preflight over-receiving checks
    FOR v_line IN
        SELECT pol.*
        FROM public.purchase_order_lines pol
        WHERE pol.purchase_order_id = p_purchase_order_id
          AND pol.id IN (
              SELECT (item->>'line_id')::uuid
              FROM jsonb_array_elements(p_received_items) AS item
          )
        ORDER BY pol.id
        FOR UPDATE
    LOOP
        IF v_line.variant_id IS NULL THEN
            RAISE EXCEPTION 'Line % is missing product variant association', v_line.id
                USING ERRCODE = '22023';
        END IF;

        SELECT (item->>'quantity')::integer INTO v_item_qty
        FROM jsonb_array_elements(p_received_items) AS item
        WHERE (item->>'line_id')::uuid = v_line.id;

        IF (v_line.received_quantity + v_item_qty) > v_line.quantity THEN
            RAISE EXCEPTION 'Cannot receive % units for line % (%): only % units remain to be received (ordered %, already received %)',
                v_item_qty,
                v_line.product_name,
                COALESCE(v_line.sku, 'No SKU'),
                (v_line.quantity - v_line.received_quantity),
                v_line.quantity,
                v_line.received_quantity
                USING ERRCODE = '22023';
        END IF;
    END LOOP;

    -- 11. Insert Receipt Header Audit record (establishing uniqueness lock)
    INSERT INTO public.purchase_order_receipts (
        business_id,
        purchase_order_id,
        destination_location_id,
        idempotency_key,
        received_by,
        received_at
    ) VALUES (
        v_business_id,
        p_purchase_order_id,
        v_destination_id,
        p_receipt_idempotency_key,
        v_user_id,
        now()
    ) RETURNING id INTO v_receipt_id;

    -- 12. Atomic Execution: Receipt Lines, Inventory Balances, Ledger, and PO Lines
    FOR v_line IN
        SELECT pol.*
        FROM public.purchase_order_lines pol
        WHERE pol.purchase_order_id = p_purchase_order_id
          AND pol.id IN (
              SELECT (item->>'line_id')::uuid
              FROM jsonb_array_elements(p_received_items) AS item
          )
        ORDER BY pol.id
    LOOP
        SELECT (item->>'quantity')::integer INTO v_item_qty
        FROM jsonb_array_elements(p_received_items) AS item
        WHERE (item->>'line_id')::uuid = v_line.id;

        -- 12A. Insert Receipt Line Audit
        INSERT INTO public.purchase_order_receipt_lines (
            receipt_id,
            business_id,
            purchase_order_line_id,
            variant_id,
            quantity,
            unit_cost_cents
        ) VALUES (
            v_receipt_id,
            v_business_id,
            v_line.id,
            v_line.variant_id,
            v_item_qty,
            v_line.unit_cost_cents
        );

        -- 12B. Upsert Inventory Balance (available_qty += receive_qty)
        -- Note: trg_inventory_balances_version automatically increments version on UPDATE.
        -- last_counted_at is intentionally preserved unchanged.
        INSERT INTO public.inventory_balances (
            business_id,
            location_id,
            variant_id,
            available_qty,
            committed_qty,
            damaged_qty,
            updated_at
        ) VALUES (
            v_business_id,
            v_destination_id,
            v_line.variant_id,
            v_item_qty,
            0,
            0,
            now()
        )
        ON CONFLICT (business_id, location_id, variant_id)
        DO UPDATE SET
            available_qty = inventory_balances.available_qty + EXCLUDED.available_qty,
            updated_at = now();

        -- 12C. Append Immutable Inventory Ledger Record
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
            occurred_at,
            metadata
        ) VALUES (
            v_business_id,
            v_destination_id,
            v_line.variant_id,
            'stock_in',
            v_item_qty,
            v_item_qty,
            0,
            0,
            'purchase_order',
            p_purchase_order_id,
            'purchasing',
            v_user_id,
            now(),
            jsonb_build_object(
                'receipt_id', v_receipt_id,
                'idempotency_key', p_receipt_idempotency_key,
                'po_line_id', v_line.id,
                'sku', v_line.sku
            )
        );

        -- 12D. Update PO line received quantity
        UPDATE public.purchase_order_lines
        SET received_quantity = received_quantity + v_item_qty,
            updated_at = now()
        WHERE id = v_line.id;

        -- 12E. Append to return payload
        v_return_lines := v_return_lines || jsonb_build_array(
            jsonb_build_object(
                'line_id', v_line.id,
                'variant_id', v_line.variant_id,
                'quantity_received_now', v_item_qty,
                'received_quantity', (v_line.received_quantity + v_item_qty),
                'ordered_quantity', v_line.quantity,
                'remaining_quantity', (v_line.quantity - (v_line.received_quantity + v_item_qty))
            )
        );
    END LOOP;

    -- 13. Server-Derive Purchase Order Status
    SELECT bool_and(received_quantity >= quantity) INTO v_all_received
    FROM public.purchase_order_lines
    WHERE purchase_order_id = p_purchase_order_id;

    IF v_all_received THEN
        v_new_status := 'received';
    ELSE
        v_new_status := 'partially_received';
    END IF;

    UPDATE public.purchase_orders
    SET status = v_new_status,
        updated_at = now()
    WHERE id = p_purchase_order_id;

    -- 14. Return structured response
    RETURN jsonb_build_object(
        'success', true,
        'idempotent_replay', false,
        'receipt_id', v_receipt_id,
        'purchase_order_id', p_purchase_order_id,
        'purchase_order_status', v_new_status,
        'received_at', now(),
        'destination_location_id', v_destination_id,
        'lines', v_return_lines
    );
END;
$$;

-- ----------------------------------------------------------------------------
-- 7. FUNCTION GRANTS & EXPOSURE HARDENING
-- ----------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public.receive_purchase_order_lines(uuid, uuid, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.receive_purchase_order_lines(uuid, uuid, jsonb) FROM anon;

GRANT EXECUTE ON FUNCTION public.receive_purchase_order_lines(uuid, uuid, jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.receive_purchase_order_lines(uuid, uuid, jsonb) TO service_role;

-- ----------------------------------------------------------------------------
-- 8. LEGACY RPC COMPATIBILITY NOTE
-- ----------------------------------------------------------------------------
-- public.receive_purchase_order(uuid, uuid) is preserved untouched from migration 032
-- for existing callers until Phase 3 migrates them to receive_purchase_order_lines.
