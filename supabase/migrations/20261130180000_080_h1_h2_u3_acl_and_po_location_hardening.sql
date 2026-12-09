-- ============================================================================
-- Migration 080 (v4): H1/H2 Defense-in-Depth ACL Cleanup & U3 Purchase Order
--                     Business Integrity, Receipt Concurrency, Reconciliation,
--                     Permission Alignment & Location-Scope Hardening
-- ============================================================================
-- Builds cleanly on reviewed 080 v3 (immutable baseline 3f83245c...) and closes
-- all confirmed functional gaps reproduced against AC1-AC6:
--   AC1. Completed ('received') POs preserve historical line items and
--        receipt-sensitive header fields (supplier_id, destination_location_id,
--        po_number, total_amount_cents, expected_delivery_date, created_by).
--   AC2. Partially received POs permit ONLY authorized metadata amendments
--        (notes, reference, expected_delivery_date); block direct line INSERT,
--        UPDATE, DELETE and receipt-sensitive header mutations.
--   AC3. Supplier and destination_location_id are immutable after any receipt
--        activity (partially_received, received, or existing receipt record).
--   AC4. Legacy receive_purchase_order fails closed (22023) when any remaining
--        line lacks variant_id (matching canonical receive_purchase_order_lines),
--        preserves variant-only lines (product_id IS NULL, variant_id NOT NULL),
--        and records unit_cost_cents on purchase_order_receipt_lines.
--   AC5. Receive-only operators (purchasing.receive without purchasing.view)
--        can SELECT purchase_orders, purchase_order_lines, purchase_order_receipts,
--        purchase_order_receipt_lines (scoped to authorized locations) and
--        suppliers, while retaining zero direct table write privileges.
--   AC6. Line INSERT/UPDATE/DELETE triggers lock parent purchase_orders FOR UPDATE
--        to serialize concurrent amendments with receiving; receive_purchase_order_lines
--        verifies locked row count = requested distinct lines (preventing empty
--        receipt headers if a line is concurrently deleted).
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. U3: Harden public.create_purchase_order(payload jsonb)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.create_purchase_order(payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
    v_variant_product_id uuid;
    v_product_name text;
    v_sku text;
    v_loc_scope text;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    v_business_id := (payload->>'business_id')::uuid;
    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    IF NOT (
        public.is_business_owner(v_business_id)
        OR public.has_business_permission(v_business_id, 'purchasing.manage')
    ) THEN
        RAISE EXCEPTION 'Permission denied: purchasing.manage required' USING ERRCODE = '42501';
    END IF;

    v_lines := coalesce(payload->'lines', '[]'::jsonb);
    IF jsonb_typeof(v_lines) IS DISTINCT FROM 'array' OR jsonb_array_length(v_lines) = 0 THEN
        RAISE EXCEPTION 'Purchase order must have at least one line item' USING ERRCODE = '22023';
    END IF;

    IF payload->>'supplier_id' IS NOT NULL AND length(trim(payload->>'supplier_id')) > 0 THEN
        v_supplier_id := (payload->>'supplier_id')::uuid;
        IF NOT EXISTS (
            SELECT 1
            FROM public.suppliers s
            WHERE s.id = v_supplier_id
              AND s.business_id = v_business_id
        ) THEN
            RAISE EXCEPTION 'Selected supplier does not belong to this business'
                USING ERRCODE = '23503';
        END IF;
    END IF;

    IF payload->>'destination_location_id' IS NOT NULL
       AND length(trim(payload->>'destination_location_id')) > 0 THEN
        v_dest_location_id := (payload->>'destination_location_id')::uuid;
        PERFORM public.require_location_access(v_business_id, v_dest_location_id);
    ELSE
        IF NOT public.is_business_owner(v_business_id) THEN
            SELECT coalesce(r.location_scope, 'all')
              INTO v_loc_scope
            FROM public.memberships m
            JOIN public.team_members tm
              ON tm.business_id = m.business_id
             AND tm.user_id = m.user_id
            JOIN public.roles r
              ON r.id = tm.role_id
             AND r.business_id = v_business_id
            WHERE m.business_id = v_business_id
              AND m.user_id = auth.uid()
              AND m.status = 'active'
              AND tm.status = 'active'
            LIMIT 1;

            IF v_loc_scope IS DISTINCT FROM 'all' THEN
                RAISE EXCEPTION 'Destination location is required for location-restricted roles'
                    USING ERRCODE = '42501';
            END IF;
        END IF;
    END IF;

    v_po_number := trim(coalesce(payload->>'po_number', ''));
    IF v_po_number = '' THEN
        v_po_number := 'PO-' || upper(substring(replace(gen_random_uuid()::text, '-', ''), 1, 8));
    END IF;

    v_status := coalesce(nullif(trim(payload->>'status'), ''), 'draft');
    IF v_status IN ('received', 'partially_received') THEN
        RAISE EXCEPTION 'Purchase orders cannot be created directly in % status; use the receipt workflow', v_status
            USING ERRCODE = '22023';
    END IF;
    IF v_status NOT IN ('draft', 'ordered', 'awaiting_approval', 'in_transit', 'cancelled') THEN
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

        v_product_id := NULL;
        IF v_line->>'product_id' IS NOT NULL AND length(trim(v_line->>'product_id')) > 0 THEN
            v_product_id := (v_line->>'product_id')::uuid;
            IF NOT EXISTS (
                SELECT 1
                FROM public.products p
                WHERE p.id = v_product_id
                  AND p.business_id = v_business_id
            ) THEN
                RAISE EXCEPTION 'Line product does not belong to this business'
                    USING ERRCODE = '23503';
            END IF;
        END IF;

        v_variant_id := NULL;
        IF v_line->>'variant_id' IS NOT NULL AND length(trim(v_line->>'variant_id')) > 0 THEN
            v_variant_id := (v_line->>'variant_id')::uuid;
            SELECT pv.product_id
              INTO v_variant_product_id
            FROM public.product_variants pv
            JOIN public.products p ON p.id = pv.product_id
            WHERE pv.id = v_variant_id
              AND p.business_id = v_business_id;

            IF NOT FOUND THEN
                RAISE EXCEPTION 'Line variant does not belong to this business'
                    USING ERRCODE = '23503';
            END IF;

            IF v_product_id IS NOT NULL AND v_variant_product_id IS DISTINCT FROM v_product_id THEN
                RAISE EXCEPTION 'Line variant does not belong to the specified product'
                    USING ERRCODE = '23514';
            END IF;
        END IF;

        v_total_cents := v_total_cents + (v_line_qty * v_line_unit_cost);
    END LOOP;

    INSERT INTO public.purchase_orders (
        business_id, supplier_id, destination_location_id, po_number, status,
        expected_delivery_date, reference, total_amount_cents, notes, created_by
    ) VALUES (
        v_business_id, v_supplier_id, v_dest_location_id, v_po_number, v_status,
        v_expected_date, v_reference, v_total_cents, v_notes, auth.uid()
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
            purchase_order_id, business_id, product_id, variant_id, product_name, sku,
            quantity, received_quantity, unit_cost_cents, total_cost_cents
        ) VALUES (
            v_po_id, v_business_id, v_product_id, v_variant_id, v_product_name, v_sku,
            v_line_qty, 0, v_line_unit_cost, v_line_total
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
$function$;

-- ----------------------------------------------------------------------------
-- 2. D1: Harden legacy public.receive_purchase_order(uuid, uuid) in-place
--        (FOR UPDATE lock, status guard, remaining-only delta, atomic balance
--         UPSERT, authoritative purchase_order_receipts & receipt_lines rows)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.receive_purchase_order(
    p_business_id uuid,
    p_po_id uuid
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
    v_user_id uuid := auth.uid();
    v_po record;
    v_line record;
    v_location_id uuid;
    v_remaining integer;
    v_total_remaining integer := 0;
    v_receipt_id uuid;
    v_idempotency_key uuid := gen_random_uuid();
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF p_business_id IS NULL OR p_po_id IS NULL THEN
        RAISE EXCEPTION 'business_id and po_id are required' USING ERRCODE = '22023';
    END IF;

    IF NOT (
        public.is_business_owner(p_business_id)
        OR public.has_business_permission(p_business_id, 'purchasing.receive')
        OR public.has_business_permission(p_business_id, 'purchasing.manage')
    ) THEN
        RAISE EXCEPTION 'Permission denied: purchasing.receive required' USING ERRCODE = '42501';
    END IF;

    -- Serialize concurrent receipt attempts against this purchase order
    SELECT * INTO v_po
    FROM public.purchase_orders
    WHERE id = p_po_id
      AND business_id = p_business_id
    FOR UPDATE;

    IF v_po.id IS NULL THEN
        RAISE EXCEPTION 'Purchase order not found' USING ERRCODE = 'P0002';
    END IF;

    IF v_po.status NOT IN ('ordered', 'in_transit', 'partially_received') THEN
        RAISE EXCEPTION 'Cannot receive purchase order in "%" status (must be ordered, in_transit, or partially_received)',
            v_po.status
            USING ERRCODE = '22023';
    END IF;

    v_location_id := v_po.destination_location_id;
    IF v_location_id IS NULL THEN
        RAISE EXCEPTION 'Purchase order has no destination location. Set a Ship To location before receiving inventory.'
            USING ERRCODE = '22023';
    END IF;

    PERFORM public.require_location_access(p_business_id, v_location_id);

    -- Lock lines in deterministic order, validate variant association, and verify remaining units (AC4)
    FOR v_line IN
        SELECT id, variant_id, quantity, received_quantity
        FROM public.purchase_order_lines
        WHERE purchase_order_id = p_po_id
          AND business_id = p_business_id
        ORDER BY id
        FOR UPDATE
    LOOP
        v_remaining := v_line.quantity - coalesce(v_line.received_quantity, 0);
        IF v_remaining > 0 THEN
            IF v_line.variant_id IS NULL THEN
                RAISE EXCEPTION 'Line % is missing product variant association', v_line.id
                    USING ERRCODE = '22023';
            END IF;
            v_total_remaining := v_total_remaining + v_remaining;
        END IF;
    END LOOP;

    IF v_total_remaining <= 0 THEN
        RAISE EXCEPTION 'Purchase order has no remaining units to receive'
            USING ERRCODE = '22023';
    END IF;

    -- Record authoritative receipt header so receipt audit trail stays reconciled
    INSERT INTO public.purchase_order_receipts (
        business_id,
        purchase_order_id,
        destination_location_id,
        idempotency_key,
        received_by,
        received_at
    ) VALUES (
        p_business_id,
        p_po_id,
        v_location_id,
        v_idempotency_key,
        v_user_id,
        now()
    )
    RETURNING id INTO v_receipt_id;

    FOR v_line IN
        SELECT *
        FROM public.purchase_order_lines
        WHERE purchase_order_id = p_po_id
          AND business_id = p_business_id
        ORDER BY id
    LOOP
        v_remaining := v_line.quantity - coalesce(v_line.received_quantity, 0);
        IF v_remaining <= 0 THEN
            CONTINUE;
        END IF;

        INSERT INTO public.purchase_order_receipt_lines (
            business_id,
            receipt_id,
            purchase_order_line_id,
            variant_id,
            quantity,
            unit_cost_cents
        ) VALUES (
            p_business_id,
            v_receipt_id,
            v_line.id,
            v_line.variant_id,
            v_remaining,
            coalesce(v_line.unit_cost_cents, 0)
        );

        INSERT INTO public.inventory_balances (
            business_id, location_id, variant_id,
            available_qty, committed_qty, damaged_qty, updated_at
        ) VALUES (
            p_business_id, v_location_id, v_line.variant_id,
            v_remaining, 0, 0, now()
        )
        ON CONFLICT (business_id, location_id, variant_id) DO UPDATE
        SET available_qty = public.inventory_balances.available_qty + EXCLUDED.available_qty,
            updated_at = now();

        INSERT INTO public.inventory_ledger (
            business_id, location_id, variant_id,
            event_type, quantity_delta, available_delta, committed_delta, damaged_delta,
            reference_type, reference_id, source, actor_id, occurred_at, metadata
        ) VALUES (
            p_business_id, v_location_id, v_line.variant_id,
            'stock_in', v_remaining, v_remaining, 0, 0,
            'purchase_order', p_po_id, 'purchase', v_user_id, now(),
            jsonb_build_object(
                'receipt_id', v_receipt_id,
                'idempotency_key', v_idempotency_key,
                'po_line_id', v_line.id,
                'sku', v_line.sku,
                'rpc', 'receive_purchase_order'
            )
        );

        UPDATE public.purchase_order_lines
        SET received_quantity = coalesce(v_line.received_quantity, 0) + v_remaining,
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
        'receipt_id', v_receipt_id,
        'status', 'received'
    );
END;
$function$;

REVOKE ALL ON FUNCTION public.receive_purchase_order(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.receive_purchase_order(uuid, uuid) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2B. AC6: Harden public.receive_purchase_order_lines(uuid, uuid, jsonb)
--          Verify v_locked_count = v_distinct_items after FOR UPDATE so a
--          concurrently deleted line can NEVER create an empty receipt header
--          or corrupt purchase_orders.status.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.receive_purchase_order_lines(
    p_purchase_order_id uuid,
    p_receipt_idempotency_key uuid,
    p_received_items jsonb
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
    v_user_id uuid;
    v_po record;
    v_business_id uuid;
    v_destination_id uuid;
    v_existing_receipt record;
    v_receipt_id uuid;
    v_total_items integer;
    v_distinct_items integer;
    v_locked_count integer := 0;
    v_item jsonb;
    v_raw_line_id text;
    v_raw_quantity text;
    v_item_qty integer;
    v_line record;
    v_all_received boolean;
    v_new_status text;
    v_return_lines jsonb := '[]'::jsonb;
BEGIN
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF p_purchase_order_id IS NULL THEN
        RAISE EXCEPTION 'Purchase order ID is required' USING ERRCODE = '22023';
    END IF;
    IF p_receipt_idempotency_key IS NULL THEN
        RAISE EXCEPTION 'Receipt idempotency key is required' USING ERRCODE = '22023';
    END IF;
    IF p_received_items IS NULL OR jsonb_typeof(p_received_items) != 'array' OR jsonb_array_length(p_received_items) = 0 THEN
        RAISE EXCEPTION 'Received items must be a non-empty array' USING ERRCODE = '22023';
    END IF;

    -- Lock purchase order row to serialize against concurrent receipts & amendments
    SELECT * INTO v_po
    FROM public.purchase_orders
    WHERE id = p_purchase_order_id
    FOR UPDATE;

    IF v_po.id IS NULL THEN
        RAISE EXCEPTION 'Purchase order not found' USING ERRCODE = 'P0002';
    END IF;

    v_business_id := v_po.business_id;

    -- Caller business authorization (Owner, Purchasing Manager, or Stock Receiver)
    IF NOT (
        public.is_business_owner(v_business_id)
        OR public.has_business_permission(v_business_id, 'purchasing.receive')
        OR public.has_business_permission(v_business_id, 'purchasing.manage')
    ) THEN
        RAISE EXCEPTION 'Permission denied: purchasing.receive required' USING ERRCODE = '42501';
    END IF;

    -- Destination location validation
    v_destination_id := v_po.destination_location_id;
    IF v_destination_id IS NULL THEN
        RAISE EXCEPTION 'Purchase order has no destination location. Set a Ship To location before receiving inventory.'
            USING ERRCODE = '22023';
    END IF;

    -- Location Authorization Guard (SEC-01)
    PERFORM public.require_location_access(v_business_id, v_destination_id);

    -- Authoritative Idempotency Check (executed strictly AFTER authorization)
    SELECT * INTO v_existing_receipt
    FROM public.purchase_order_receipts
    WHERE business_id = v_business_id AND idempotency_key = p_receipt_idempotency_key;

    IF v_existing_receipt.id IS NOT NULL THEN
        IF v_existing_receipt.purchase_order_id != p_purchase_order_id THEN
            RAISE EXCEPTION 'Idempotency key % has already been used for another purchase order',
                p_receipt_idempotency_key
                USING ERRCODE = '23505';
        END IF;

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

    IF v_po.status NOT IN ('ordered', 'in_transit', 'partially_received') THEN
        RAISE EXCEPTION 'Cannot receive items for purchase order in "%" status (must be ordered, in_transit, or partially_received)',
            v_po.status
            USING ERRCODE = '22023';
    END IF;

    -- Payload validation
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_received_items)
    LOOP
        v_raw_line_id := v_item->>'line_id';
        v_raw_quantity := v_item->>'quantity';

        IF v_raw_line_id IS NULL OR v_raw_line_id !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
            RAISE EXCEPTION 'Invalid line_id format in payload: % (must be canonical 8-4-4-4-12 UUID)',
                COALESCE(v_raw_line_id, 'null')
                USING ERRCODE = '22023';
        END IF;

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

    SELECT count(*), count(DISTINCT (item->>'line_id')::uuid)
    INTO v_total_items, v_distinct_items
    FROM jsonb_array_elements(p_received_items) AS item;

    IF v_total_items != v_distinct_items THEN
        RAISE EXCEPTION 'Duplicate line_id detected in receiving payload' USING ERRCODE = '22023';
    END IF;

    -- Lock requested lines in deterministic order and verify every line still exists (AC6)
    FOR v_line IN
        SELECT pol.*
        FROM public.purchase_order_lines pol
        WHERE pol.purchase_order_id = p_purchase_order_id
          AND pol.business_id = v_business_id
          AND pol.id IN (
              SELECT (item->>'line_id')::uuid
              FROM jsonb_array_elements(p_received_items) AS item
          )
        ORDER BY pol.id
        FOR UPDATE
    LOOP
        v_locked_count := v_locked_count + 1;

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

    IF v_locked_count != v_distinct_items THEN
        RAISE EXCEPTION 'One or more line_ids do not exist in purchase order %', p_purchase_order_id
            USING ERRCODE = 'P0002';
    END IF;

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

    FOR v_line IN
        SELECT pol.*
        FROM public.purchase_order_lines pol
        WHERE pol.purchase_order_id = p_purchase_order_id
          AND pol.business_id = v_business_id
          AND pol.id IN (
              SELECT (item->>'line_id')::uuid
              FROM jsonb_array_elements(p_received_items) AS item
          )
        ORDER BY pol.id
    LOOP
        SELECT (item->>'quantity')::integer INTO v_item_qty
        FROM jsonb_array_elements(p_received_items) AS item
        WHERE (item->>'line_id')::uuid = v_line.id;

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
            available_qty = public.inventory_balances.available_qty + EXCLUDED.available_qty,
            updated_at = now();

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
            'purchase',
            v_user_id,
            now(),
            jsonb_build_object(
                'receipt_id', v_receipt_id,
                'idempotency_key', p_receipt_idempotency_key,
                'po_line_id', v_line.id,
                'sku', v_line.sku
            )
        );

        UPDATE public.purchase_order_lines
        SET received_quantity = received_quantity + v_item_qty,
            updated_at = now()
        WHERE id = v_line.id;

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

    SELECT coalesce(bool_and(received_quantity >= quantity), false) INTO v_all_received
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
$function$;

REVOKE ALL ON FUNCTION public.receive_purchase_order_lines(uuid, uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.receive_purchase_order_lines(uuid, uuid, jsonb) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. U3 + D2: Direct Table INSERT/UPDATE/DELETE Integrity & Workflow Triggers
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.trg_po_validate_tenant_references()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.business_id IS DISTINCT FROM OLD.business_id THEN
        RAISE EXCEPTION 'Cannot change purchase order business_id'
            USING ERRCODE = '42501';
    END IF;

    IF NEW.supplier_id IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1
            FROM public.suppliers s
            WHERE s.id = NEW.supplier_id
              AND s.business_id = NEW.business_id
        ) THEN
            RAISE EXCEPTION 'Selected supplier does not belong to this business'
                USING ERRCODE = '23503';
        END IF;
    END IF;

    IF NEW.destination_location_id IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1
            FROM public.locations l
            WHERE l.id = NEW.destination_location_id
              AND l.business_id = NEW.business_id
        ) THEN
            RAISE EXCEPTION 'Selected destination location does not belong to this business'
                USING ERRCODE = '23503';
        END IF;
    END IF;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_po_validate_tenant_references ON public.purchase_orders;
CREATE TRIGGER trg_po_validate_tenant_references
    BEFORE INSERT OR UPDATE ON public.purchase_orders
    FOR EACH ROW
    EXECUTE FUNCTION public.trg_po_validate_tenant_references();

CREATE OR REPLACE FUNCTION public.trg_po_block_direct_receipt_status()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY INVOKER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
    v_has_receipts boolean := false;
BEGIN
    IF current_user IN ('authenticated', 'anon') THEN
        IF TG_OP = 'INSERT' AND NEW.status IN ('received', 'partially_received') THEN
            RAISE EXCEPTION 'Purchase order receipt statuses must be set through the receipt workflow'
                USING ERRCODE = '42501';
        END IF;

        IF TG_OP = 'UPDATE' THEN
            IF NEW.status IN ('received', 'partially_received')
               AND NEW.status IS DISTINCT FROM OLD.status THEN
                RAISE EXCEPTION 'Purchase order receipt statuses must be set through the receipt workflow'
                    USING ERRCODE = '42501';
            END IF;

            IF OLD.status IN ('received', 'partially_received')
               AND NEW.status IS DISTINCT FROM OLD.status THEN
                RAISE EXCEPTION 'Purchase order status cannot be moved out of % directly', OLD.status
                    USING ERRCODE = '42501';
            END IF;

            -- AC1, AC2, AC3: Lock receipt-sensitive header fields once any receipt activity exists
            v_has_receipts := (OLD.status IN ('partially_received', 'received'))
                OR EXISTS (
                    SELECT 1
                    FROM public.purchase_order_receipts r
                    WHERE r.purchase_order_id = OLD.id
                );

            IF v_has_receipts THEN
                IF NEW.supplier_id IS DISTINCT FROM OLD.supplier_id THEN
                    RAISE EXCEPTION 'Cannot change purchase order supplier after inventory has been received'
                        USING ERRCODE = '42501';
                END IF;

                IF NEW.destination_location_id IS DISTINCT FROM OLD.destination_location_id THEN
                    RAISE EXCEPTION 'Cannot change purchase order destination location after inventory has been received'
                        USING ERRCODE = '42501';
                END IF;

                IF NEW.po_number IS DISTINCT FROM OLD.po_number
                   OR NEW.total_amount_cents IS DISTINCT FROM OLD.total_amount_cents
                   OR NEW.created_by IS DISTINCT FROM OLD.created_by THEN
                    RAISE EXCEPTION 'Cannot directly modify receipt-sensitive purchase order fields after inventory has been received'
                        USING ERRCODE = '42501';
                END IF;

                IF OLD.status = 'received'
                   AND NEW.expected_delivery_date IS DISTINCT FROM OLD.expected_delivery_date THEN
                    RAISE EXCEPTION 'Cannot modify expected delivery date on a completed purchase order'
                        USING ERRCODE = '42501';
                END IF;
            END IF;
        END IF;
    END IF;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_po_block_direct_receipt_status ON public.purchase_orders;
CREATE TRIGGER trg_po_block_direct_receipt_status
    BEFORE INSERT OR UPDATE ON public.purchase_orders
    FOR EACH ROW
    EXECUTE FUNCTION public.trg_po_block_direct_receipt_status();

-- D2: Block direct DELETE of partially_received / received POs
CREATE OR REPLACE FUNCTION public.trg_po_block_direct_received_delete()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY INVOKER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
BEGIN
    IF current_user IN ('authenticated', 'anon') THEN
        IF OLD.status IN ('partially_received', 'received')
           OR EXISTS (
               SELECT 1
               FROM public.purchase_order_lines pol
               WHERE pol.purchase_order_id = OLD.id
                 AND coalesce(pol.received_quantity, 0) > 0
           )
           OR EXISTS (
               SELECT 1
               FROM public.purchase_order_receipts por
               WHERE por.purchase_order_id = OLD.id
           ) THEN
            RAISE EXCEPTION 'Cannot delete a purchase order that has received inventory'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    RETURN OLD;
END;
$function$;

DROP TRIGGER IF EXISTS trg_po_block_direct_received_delete ON public.purchase_orders;
CREATE TRIGGER trg_po_block_direct_received_delete
    BEFORE DELETE ON public.purchase_orders
    FOR EACH ROW
    EXECUTE FUNCTION public.trg_po_block_direct_received_delete();

CREATE OR REPLACE FUNCTION public.trg_po_line_validate_references()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
    v_po_business_id uuid;
    v_variant_product_id uuid;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.business_id IS DISTINCT FROM OLD.business_id THEN
            RAISE EXCEPTION 'Cannot change purchase order line business_id'
                USING ERRCODE = '42501';
        END IF;
        IF NEW.purchase_order_id IS DISTINCT FROM OLD.purchase_order_id THEN
            RAISE EXCEPTION 'Cannot reassign purchase order line to another purchase order'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    SELECT po.business_id
      INTO v_po_business_id
    FROM public.purchase_orders po
    WHERE po.id = NEW.purchase_order_id;

    IF NOT FOUND OR v_po_business_id IS DISTINCT FROM NEW.business_id THEN
        RAISE EXCEPTION 'Purchase order line does not belong to the parent purchase order business'
            USING ERRCODE = '23503';
    END IF;

    IF NEW.product_id IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1
            FROM public.products p
            WHERE p.id = NEW.product_id
              AND p.business_id = NEW.business_id
        ) THEN
            RAISE EXCEPTION 'Line product does not belong to this business'
                USING ERRCODE = '23503';
        END IF;
    END IF;

    IF NEW.variant_id IS NOT NULL THEN
        SELECT pv.product_id
          INTO v_variant_product_id
        FROM public.product_variants pv
        JOIN public.products p ON p.id = pv.product_id
        WHERE pv.id = NEW.variant_id
          AND p.business_id = NEW.business_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Line variant does not belong to this business'
                USING ERRCODE = '23503';
        END IF;

        IF NEW.product_id IS NOT NULL AND v_variant_product_id IS DISTINCT FROM NEW.product_id THEN
            RAISE EXCEPTION 'Line variant does not belong to the specified product'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_po_line_validate_references ON public.purchase_order_lines;
CREATE TRIGGER trg_po_line_validate_references
    BEFORE INSERT OR UPDATE ON public.purchase_order_lines
    FOR EACH ROW
    EXECUTE FUNCTION public.trg_po_line_validate_references();

CREATE OR REPLACE FUNCTION public.trg_po_line_block_direct_receipt_mutation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY INVOKER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
    v_po_status text;
    v_has_receipts boolean := false;
BEGIN
    IF current_user IN ('authenticated', 'anon') THEN
        -- AC6: Serialize line INSERT/UPDATE with concurrent receipt RPCs by locking parent PO
        SELECT po.status
          INTO v_po_status
        FROM public.purchase_orders po
        WHERE po.id = NEW.purchase_order_id
        FOR UPDATE;

        v_has_receipts := (v_po_status IN ('partially_received', 'received'))
            OR EXISTS (
                SELECT 1
                FROM public.purchase_order_receipts r
                WHERE r.purchase_order_id = NEW.purchase_order_id
            );

        IF TG_OP = 'INSERT' THEN
            IF coalesce(NEW.received_quantity, 0) <> 0 THEN
                RAISE EXCEPTION 'Purchase order line received_quantity must start at 0 and be updated through the receipt workflow'
                    USING ERRCODE = '42501';
            END IF;

            IF v_has_receipts OR v_po_status = 'cancelled' THEN
                RAISE EXCEPTION 'Cannot add purchase order lines to a % purchase order', coalesce(v_po_status, 'closed')
                    USING ERRCODE = '42501';
            END IF;
        END IF;

        IF TG_OP = 'UPDATE' THEN
            IF NEW.received_quantity IS DISTINCT FROM OLD.received_quantity THEN
                RAISE EXCEPTION 'Purchase order line received_quantity can only be updated through the receipt workflow'
                    USING ERRCODE = '42501';
            END IF;

            IF (
                   coalesce(OLD.received_quantity, 0) > 0
                   OR v_has_receipts
                   OR v_po_status = 'cancelled'
               )
               AND (
                   NEW.quantity IS DISTINCT FROM OLD.quantity
                   OR NEW.product_id IS DISTINCT FROM OLD.product_id
                   OR NEW.variant_id IS DISTINCT FROM OLD.variant_id
                   OR NEW.product_name IS DISTINCT FROM OLD.product_name
                   OR NEW.sku IS DISTINCT FROM OLD.sku
                   OR NEW.unit_cost_cents IS DISTINCT FROM OLD.unit_cost_cents
                   OR NEW.total_cost_cents IS DISTINCT FROM OLD.total_cost_cents
               ) THEN
                RAISE EXCEPTION 'Cannot directly modify line items on a partially or fully received purchase order'
                    USING ERRCODE = '42501';
            END IF;
        END IF;
    END IF;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_po_line_block_direct_receipt_mutation ON public.purchase_order_lines;
CREATE TRIGGER trg_po_line_block_direct_receipt_mutation
    BEFORE INSERT OR UPDATE ON public.purchase_order_lines
    FOR EACH ROW
    EXECUTE FUNCTION public.trg_po_line_block_direct_receipt_mutation();

-- D2 + AC6: Block direct DELETE of received PO lines or lines under partially_received/received POs
CREATE OR REPLACE FUNCTION public.trg_po_line_block_direct_received_delete()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY INVOKER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
    v_po_status text;
BEGIN
    IF current_user IN ('authenticated', 'anon') THEN
        -- AC6: Lock parent PO row to serialize line deletion against concurrent receiving
        SELECT po.status
          INTO v_po_status
        FROM public.purchase_orders po
        WHERE po.id = OLD.purchase_order_id
        FOR UPDATE;

        IF coalesce(OLD.received_quantity, 0) > 0
           OR v_po_status IN ('partially_received', 'received')
           OR EXISTS (
               SELECT 1
               FROM public.purchase_order_receipts r
               WHERE r.purchase_order_id = OLD.purchase_order_id
           ) THEN
            RAISE EXCEPTION 'Cannot delete a purchase order line that has received inventory'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    RETURN OLD;
END;
$function$;

DROP TRIGGER IF EXISTS trg_po_line_block_direct_received_delete ON public.purchase_order_lines;
CREATE TRIGGER trg_po_line_block_direct_received_delete
    BEFORE DELETE ON public.purchase_order_lines
    FOR EACH ROW
    EXECUTE FUNCTION public.trg_po_line_block_direct_received_delete();

-- ----------------------------------------------------------------------------
-- 4. U3 + D3: Location-Scope Helper & Least-Privilege Write RLS Policies
--    (Removed over-privileged purchasing.receive from direct UPDATE RLS!)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.caller_can_access_po_location(
    p_business_id uuid,
    p_destination_location_id uuid
)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
    v_loc_scope text;
BEGIN
    IF auth.uid() IS NULL OR p_business_id IS NULL THEN
        RETURN false;
    END IF;

    IF p_destination_location_id IS NOT NULL THEN
        RETURN public.check_caller_location_access(p_business_id, p_destination_location_id);
    END IF;

    IF public.is_business_owner(p_business_id) THEN
        RETURN true;
    END IF;

    SELECT coalesce(r.location_scope, 'all')
      INTO v_loc_scope
    FROM public.memberships m
    JOIN public.team_members tm
      ON tm.business_id = m.business_id
     AND tm.user_id = m.user_id
    JOIN public.roles r
      ON r.id = tm.role_id
     AND r.business_id = p_business_id
    WHERE m.business_id = p_business_id
      AND m.user_id = auth.uid()
      AND m.status = 'active'
      AND tm.status = 'active'
    LIMIT 1;

    RETURN v_loc_scope IS NOT DISTINCT FROM 'all' AND v_loc_scope IS NOT NULL;
END;
$function$;

REVOKE ALL ON FUNCTION public.caller_can_access_po_location(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.caller_can_access_po_location(uuid, uuid) TO authenticated, service_role;

-- AC5: Align SELECT policies so receive-only operators can view POs, lines, receipts
--      within their authorized locations (and supplier names on POs), while preserving
--      purchasing.view / purchasing.manage read behavior.
DROP POLICY IF EXISTS purchase_orders_select ON public.purchase_orders;
CREATE POLICY purchase_orders_select
    ON public.purchase_orders
    FOR SELECT
    TO authenticated
    USING (
        business_id IN (SELECT public.get_user_business_ids('purchasing.view'::text))
        OR business_id IN (SELECT public.get_user_business_ids('purchasing.manage'::text))
        OR (
            business_id IN (SELECT public.get_user_business_ids('purchasing.receive'::text))
            AND public.caller_can_access_po_location(business_id, destination_location_id)
        )
    );

DROP POLICY IF EXISTS purchase_order_lines_select ON public.purchase_order_lines;
CREATE POLICY purchase_order_lines_select
    ON public.purchase_order_lines
    FOR SELECT
    TO authenticated
    USING (
        EXISTS (
            SELECT 1
            FROM public.purchase_orders po
            WHERE po.id = purchase_order_lines.purchase_order_id
              AND (
                  po.business_id IN (SELECT public.get_user_business_ids('purchasing.view'::text))
                  OR po.business_id IN (SELECT public.get_user_business_ids('purchasing.manage'::text))
                  OR (
                      po.business_id IN (SELECT public.get_user_business_ids('purchasing.receive'::text))
                      AND public.caller_can_access_po_location(po.business_id, po.destination_location_id)
                  )
              )
        )
    );

DROP POLICY IF EXISTS po_receipts_select ON public.purchase_order_receipts;
CREATE POLICY po_receipts_select
    ON public.purchase_order_receipts
    FOR SELECT
    TO authenticated
    USING (
        public.is_business_owner(business_id)
        OR public.has_business_permission(business_id, 'purchasing.view'::text)
        OR public.has_business_permission(business_id, 'purchasing.manage'::text)
        OR (
            public.has_business_permission(business_id, 'purchasing.receive'::text)
            AND public.check_caller_location_access(business_id, destination_location_id)
        )
    );

DROP POLICY IF EXISTS po_receipt_lines_select ON public.purchase_order_receipt_lines;
CREATE POLICY po_receipt_lines_select
    ON public.purchase_order_receipt_lines
    FOR SELECT
    TO authenticated
    USING (
        public.is_business_owner(business_id)
        OR public.has_business_permission(business_id, 'purchasing.view'::text)
        OR public.has_business_permission(business_id, 'purchasing.manage'::text)
        OR (
            public.has_business_permission(business_id, 'purchasing.receive'::text)
            AND EXISTS (
                SELECT 1
                FROM public.purchase_order_receipts r
                WHERE r.id = purchase_order_receipt_lines.receipt_id
                  AND public.check_caller_location_access(r.business_id, r.destination_location_id)
            )
        )
    );

DROP POLICY IF EXISTS suppliers_select_purchasing_view ON public.suppliers;
CREATE POLICY suppliers_select_purchasing_view
    ON public.suppliers
    FOR SELECT
    TO authenticated
    USING (
        business_id IN (SELECT public.get_user_business_ids('purchasing.view'::text))
        OR business_id IN (SELECT public.get_user_business_ids('purchasing.manage'::text))
        OR business_id IN (SELECT public.get_user_business_ids('purchasing.receive'::text))
    );

DROP POLICY IF EXISTS purchase_orders_insert ON public.purchase_orders;
CREATE POLICY purchase_orders_insert
    ON public.purchase_orders
    FOR INSERT
    TO authenticated
    WITH CHECK (
        (public.is_business_owner(business_id) OR public.has_business_permission(business_id, 'purchasing.manage'::text))
        AND public.caller_can_access_po_location(business_id, destination_location_id)
    );

DROP POLICY IF EXISTS purchase_orders_update ON public.purchase_orders;
CREATE POLICY purchase_orders_update
    ON public.purchase_orders
    FOR UPDATE
    TO authenticated
    USING (
        (public.is_business_owner(business_id) OR public.has_business_permission(business_id, 'purchasing.manage'::text))
        AND public.caller_can_access_po_location(business_id, destination_location_id)
    )
    WITH CHECK (
        (public.is_business_owner(business_id) OR public.has_business_permission(business_id, 'purchasing.manage'::text))
        AND public.caller_can_access_po_location(business_id, destination_location_id)
    );

DROP POLICY IF EXISTS purchase_orders_delete ON public.purchase_orders;
CREATE POLICY purchase_orders_delete
    ON public.purchase_orders
    FOR DELETE
    TO authenticated
    USING (
        (public.is_business_owner(business_id) OR public.has_business_permission(business_id, 'purchasing.manage'::text))
        AND public.caller_can_access_po_location(business_id, destination_location_id)
    );

DROP POLICY IF EXISTS purchase_order_lines_insert ON public.purchase_order_lines;
CREATE POLICY purchase_order_lines_insert
    ON public.purchase_order_lines
    FOR INSERT
    TO authenticated
    WITH CHECK (
        (public.is_business_owner(business_id) OR public.has_business_permission(business_id, 'purchasing.manage'::text))
        AND EXISTS (
            SELECT 1
            FROM public.purchase_orders po
            WHERE po.id = purchase_order_lines.purchase_order_id
              AND po.business_id = purchase_order_lines.business_id
              AND public.caller_can_access_po_location(po.business_id, po.destination_location_id)
        )
    );

DROP POLICY IF EXISTS purchase_order_lines_update ON public.purchase_order_lines;
CREATE POLICY purchase_order_lines_update
    ON public.purchase_order_lines
    FOR UPDATE
    TO authenticated
    USING (
        (public.is_business_owner(business_id) OR public.has_business_permission(business_id, 'purchasing.manage'::text))
        AND EXISTS (
            SELECT 1
            FROM public.purchase_orders po
            WHERE po.id = purchase_order_lines.purchase_order_id
              AND po.business_id = purchase_order_lines.business_id
              AND public.caller_can_access_po_location(po.business_id, po.destination_location_id)
        )
    )
    WITH CHECK (
        (public.is_business_owner(business_id) OR public.has_business_permission(business_id, 'purchasing.manage'::text))
        AND EXISTS (
            SELECT 1
            FROM public.purchase_orders po
            WHERE po.id = purchase_order_lines.purchase_order_id
              AND po.business_id = purchase_order_lines.business_id
              AND public.caller_can_access_po_location(po.business_id, po.destination_location_id)
        )
    );

DROP POLICY IF EXISTS purchase_order_lines_delete ON public.purchase_order_lines;
CREATE POLICY purchase_order_lines_delete
    ON public.purchase_order_lines
    FOR DELETE
    TO authenticated
    USING (
        (public.is_business_owner(business_id) OR public.has_business_permission(business_id, 'purchasing.manage'::text))
        AND EXISTS (
            SELECT 1
            FROM public.purchase_orders po
            WHERE po.id = purchase_order_lines.purchase_order_id
              AND po.business_id = purchase_order_lines.business_id
              AND public.caller_can_access_po_location(po.business_id, po.destination_location_id)
        )
    );

-- ----------------------------------------------------------------------------
-- 5. H1: Revoke PUBLIC/anon EXECUTE on the 12 remaining non-reporting functions
--        and all 6 new trigger functions; pin mutable trigger search_path
-- ----------------------------------------------------------------------------
ALTER FUNCTION public.trg_inventory_balances_version_increment()
    SET search_path = pg_catalog, public, pg_temp;

REVOKE EXECUTE ON FUNCTION public.create_custom_role(uuid, text, text, text[], text, uuid[]) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.create_purchase_order(jsonb) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.delete_custom_role(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.delete_my_account() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.get_user_business_ids(text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.list_authorization_audit_events(uuid, uuid, integer) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.list_team_members(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.remove_team_member(uuid, uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.update_role_permissions(uuid, text[], text, uuid[]) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.trg_inventory_balances_version_increment() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.trg_inventory_ledger_bucket_compat() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.validate_product_media_color() FROM PUBLIC, anon;

REVOKE ALL ON FUNCTION public.trg_po_validate_tenant_references() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.trg_po_block_direct_receipt_status() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.trg_po_block_direct_received_delete() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.trg_po_line_validate_references() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.trg_po_line_block_direct_receipt_mutation() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.trg_po_line_block_direct_received_delete() FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.create_purchase_order(jsonb) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 6. H2: Revoke anon table grants (16 tables), authenticated TRUNCATE/TRIGGER/
--        REFERENCES (18 tables), and unused authenticated DML on tax_rules
-- ----------------------------------------------------------------------------
REVOKE ALL ON TABLE
    public.authorization_audit_log,
    public.automation_events,
    public.automation_rules,
    public.automation_run_steps,
    public.automation_runs,
    public.product_attribute_definitions,
    public.product_attribute_values,
    public.purchase_order_lines,
    public.purchase_order_receipt_lines,
    public.purchase_order_receipts,
    public.purchase_orders,
    public.role_locations,
    public.stock_transfer_lines,
    public.stock_transfers,
    public.tax_rules,
    public.variant_option_values
FROM PUBLIC, anon;

REVOKE TRUNCATE, TRIGGER, REFERENCES ON TABLE
    public.authorization_audit_log,
    public.automation_events,
    public.automation_rules,
    public.automation_run_steps,
    public.automation_runs,
    public.business_invitations,
    public.product_attribute_definitions,
    public.product_attribute_values,
    public.purchase_order_lines,
    public.purchase_order_receipt_lines,
    public.purchase_order_receipts,
    public.purchase_orders,
    public.role_locations,
    public.stock_transfer_lines,
    public.stock_transfer_recoveries,
    public.stock_transfers,
    public.tax_rules,
    public.variant_option_values
FROM authenticated;

REVOKE INSERT, UPDATE, DELETE ON TABLE public.tax_rules FROM authenticated;
