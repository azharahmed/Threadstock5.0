-- ============================================================================
-- Migration: 20261016000000_065_damaged_stock_idempotency_and_concurrency_repair.sql
-- Module: Inventory & Stock Reports (Stage 5 Closeout)
-- Description:
--   1. Replaces `public.record_damaged_stock(payload jsonb)` to:
--      a) Accept and require `idempotency_key` (UUID) in the payload.
--      b) Guard against concurrent duplicate submissions via `pg_advisory_xact_lock` on the key.
--      c) Complete idempotency payload matching: checks location_id, variant_id, action, quantity,
--         normalized reason, reference_type, and reference_id.
--      d) Detect replays: return historical operation recorded deltas AND live current balances
--         without re-mutating balances or creating duplicate ledger rows.
--      e) Reject conflicting reuses of the same idempotency key for differing payloads (PT409).
--      f) Prevent balance race conditions via coordinate-level advisory locks and FOR UPDATE locks.
--      g) Persist `idempotency_key` into `public.inventory_ledger` for auditability and indexing.
--
-- PREPARED FOR REVIEW ONLY — DO NOT EXECUTE WITHOUT OPERATOR CONFIRMATION
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Hardened Operational RPC: record_damaged_stock
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.record_damaged_stock(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_business_id uuid := (payload->>'business_id')::uuid;
    v_location_id uuid := (payload->>'location_id')::uuid;
    v_variant_id uuid := (payload->>'variant_id')::uuid;
    v_action text := nullif(trim(payload->>'action'), '');
    v_quantity integer := (payload->>'quantity')::integer;
    v_reason text := nullif(trim(payload->>'reason'), '');
    v_reference_type text := coalesce(nullif(trim(payload->>'reference_type'), ''), 'damaged_stock');
    v_reference_id uuid := nullif(trim(payload->>'reference_id'), '')::uuid;
    v_idempotency_key uuid := nullif(trim(payload->>'idempotency_key'), '')::uuid;
    v_notes text := nullif(trim(payload->>'notes'), '');

    v_valid_variant_id uuid;
    v_balance record;
    v_previous_available integer;
    v_previous_damaged integer;
    v_new_available integer;
    v_new_damaged integer;
    v_avail_delta integer := 0;
    v_dam_delta integer := 0;
    v_on_hand_delta integer := 0;
    v_event_type text;
    v_ledger_id uuid;
    v_existing_op record;
BEGIN
    -- 1. Authentication Guard
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    -- 2. Payload Validation & Fail-Closed Idempotency Requirement
    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;
    IF v_location_id IS NULL THEN
        RAISE EXCEPTION 'location_id is required' USING ERRCODE = '22023';
    END IF;
    IF v_variant_id IS NULL THEN
        RAISE EXCEPTION 'variant_id is required' USING ERRCODE = '22023';
    END IF;
    IF v_action IS NULL OR v_action NOT IN ('mark_damaged', 'restore_sellable', 'write_off') THEN
        RAISE EXCEPTION 'action must be mark_damaged, restore_sellable, or write_off' USING ERRCODE = '22023';
    END IF;
    IF v_quantity IS NULL OR v_quantity <= 0 THEN
        RAISE EXCEPTION 'quantity must be positive' USING ERRCODE = '22023';
    END IF;
    IF v_reason IS NULL THEN
        RAISE EXCEPTION 'reason is required for damaged stock operations' USING ERRCODE = '22023';
    END IF;
    IF v_idempotency_key IS NULL THEN
        RAISE EXCEPTION 'idempotency_key is required for damaged stock operations' USING ERRCODE = '22023';
    END IF;

    -- 3. Granular RBAC Check: inventory.adjust (plus owner administrative clearance)
    IF NOT public.has_business_permission(v_business_id, 'inventory.adjust') THEN
        RAISE EXCEPTION 'Permission denied: inventory.adjust required' USING ERRCODE = '42501';
    END IF;

    -- 4. Location Authorization Guard (SEC-01)
    PERFORM public.require_location_access(v_business_id, v_location_id);

    -- 5. Validate variant belongs to business via its parent product
    SELECT pv.id INTO v_valid_variant_id
    FROM public.product_variants pv
    JOIN public.products p ON p.id = pv.product_id
    WHERE pv.id = v_variant_id AND p.business_id = v_business_id;

    IF v_valid_variant_id IS NULL THEN
        RAISE EXCEPTION 'Variant not found or does not belong to this business' USING ERRCODE = '23503';
    END IF;

    -- 6. Transactional Idempotency Check & Advisory Lock
    -- Serialize concurrent attempts carrying the identical operation key
    PERFORM pg_advisory_xact_lock(hashtext('idempotency:' || v_business_id::text || ':' || v_idempotency_key::text));

    -- Check if this operation has already committed
    SELECT il.id, il.location_id, il.variant_id, il.event_type, il.quantity_delta,
           il.available_delta, il.damaged_delta, il.metadata,
           il.reference_type, il.reference_id,
           ib.id AS balance_id, ib.available_qty AS live_available_qty, ib.damaged_qty AS live_damaged_qty
    INTO v_existing_op
    FROM public.inventory_ledger il
    LEFT JOIN public.inventory_balances ib
      ON ib.business_id = il.business_id
     AND ib.location_id = il.location_id
     AND ib.variant_id = il.variant_id
    WHERE il.business_id = v_business_id
      AND il.idempotency_key = v_idempotency_key;

    IF v_existing_op.id IS NOT NULL THEN
        -- Comprehensive validation of business intent against committed operation:
        -- Location, variant, action, quantity, reason, reference_type, reference_id, and notes must match
        -- using the unified normalization policy (trim + lower-case on textual intent fields).
        IF v_existing_op.location_id <> v_location_id OR
           v_existing_op.variant_id <> v_variant_id OR
           coalesce(v_existing_op.metadata->>'action', '') <> v_action OR
           abs(v_existing_op.damaged_delta) <> v_quantity OR
           lower(trim(coalesce(v_existing_op.metadata->>'reason', ''))) <> lower(trim(coalesce(v_reason, ''))) OR
           lower(trim(coalesce(v_existing_op.reference_type, 'damaged_stock'))) <> lower(trim(coalesce(v_reference_type, 'damaged_stock'))) OR
           lower(trim(coalesce(v_existing_op.reference_id::text, ''))) <> lower(trim(coalesce(v_reference_id::text, ''))) OR
           lower(trim(coalesce(v_existing_op.metadata->>'notes', ''))) <> lower(trim(coalesce(v_notes, ''))) THEN
            RAISE EXCEPTION 'Idempotency conflict: idempotency_key % was already executed for a different operation payload',
                v_idempotency_key USING ERRCODE = 'PT409';
        END IF;

        -- Return authoritative previously committed historical result AND live current balances
        RETURN jsonb_build_object(
            'success', true,
            'balance_id', v_existing_op.balance_id,
            'location_id', v_existing_op.location_id,
            'variant_id', v_existing_op.variant_id,
            'action', v_action,
            'previous_available', coalesce((v_existing_op.metadata->>'previous_available')::integer, 0),
            'new_available', coalesce((v_existing_op.metadata->>'new_available')::integer, v_existing_op.live_available_qty),
            'previous_damaged', coalesce((v_existing_op.metadata->>'previous_damaged')::integer, 0),
            'new_damaged', coalesce((v_existing_op.metadata->>'new_damaged')::integer, v_existing_op.live_damaged_qty),
            'current_available_qty', coalesce(v_existing_op.live_available_qty, (v_existing_op.metadata->>'new_available')::integer),
            'current_damaged_qty', coalesce(v_existing_op.live_damaged_qty, (v_existing_op.metadata->>'new_damaged')::integer),
            'available_delta', v_existing_op.available_delta,
            'damaged_delta', v_existing_op.damaged_delta,
            'quantity_delta', v_existing_op.quantity_delta,
            'ledger_id', v_existing_op.id,
            'idempotent_replay', true
        );
    END IF;

    -- 7. Coordinate Advisory Lock & Row Lock on Balance Row
    PERFORM pg_advisory_xact_lock(hashtext('balance:' || v_business_id::text || ':' || v_location_id::text || ':' || v_variant_id::text));

    SELECT * INTO v_balance
    FROM public.inventory_balances
    WHERE business_id = v_business_id
      AND location_id = v_location_id
      AND variant_id = v_variant_id
    FOR UPDATE;

    IF NOT FOUND THEN
        v_previous_available := 0;
        v_previous_damaged := 0;
    ELSE
        v_previous_available := v_balance.available_qty;
        v_previous_damaged := v_balance.damaged_qty;
    END IF;

    -- 8. Compute bucket transitions atomically
    IF v_action = 'mark_damaged' THEN
        IF v_previous_available < v_quantity THEN
            RAISE EXCEPTION 'Insufficient available stock to mark damaged (available: %, requested: %)',
                v_previous_available, v_quantity USING ERRCODE = '22003';
        END IF;
        v_new_available := v_previous_available - v_quantity;
        v_new_damaged   := v_previous_damaged + v_quantity;
        v_avail_delta   := -v_quantity;
        v_dam_delta     := +v_quantity;
        v_on_hand_delta := 0;
        v_event_type := 'damage';

    ELSIF v_action = 'restore_sellable' THEN
        IF v_previous_damaged < v_quantity THEN
            RAISE EXCEPTION 'Insufficient damaged stock to restore (damaged: %, requested: %)',
                v_previous_damaged, v_quantity USING ERRCODE = '22003';
        END IF;
        v_new_available := v_previous_available + v_quantity;
        v_new_damaged   := v_previous_damaged - v_quantity;
        v_avail_delta   := +v_quantity;
        v_dam_delta     := -v_quantity;
        v_on_hand_delta := 0;
        v_event_type := 'damage_restore';

    ELSIF v_action = 'write_off' THEN
        IF v_previous_damaged < v_quantity THEN
            RAISE EXCEPTION 'Insufficient damaged stock to write off (damaged: %, requested: %)',
                v_previous_damaged, v_quantity USING ERRCODE = '22003';
        END IF;
        v_new_available := v_previous_available;
        v_new_damaged   := v_previous_damaged - v_quantity;
        v_avail_delta   := 0;
        v_dam_delta     := -v_quantity;
        v_on_hand_delta := -v_quantity;
        v_event_type := 'damage_writeoff';
    END IF;

    -- 9. Update or insert balance
    IF v_balance.id IS NULL THEN
        INSERT INTO public.inventory_balances (
            business_id, location_id, variant_id,
            available_qty, committed_qty, damaged_qty,
            last_counted_at, created_at, updated_at
        ) VALUES (
            v_business_id, v_location_id, v_variant_id,
            v_new_available, 0, v_new_damaged,
            NULL, now(), now()
        )
        ON CONFLICT (business_id, location_id, variant_id)
        DO UPDATE SET
            available_qty = EXCLUDED.available_qty,
            damaged_qty   = EXCLUDED.damaged_qty,
            updated_at    = now()
        RETURNING * INTO v_balance;
    ELSE
        UPDATE public.inventory_balances
        SET available_qty = v_new_available,
            damaged_qty   = v_new_damaged,
            updated_at    = now()
        WHERE id = v_balance.id
        RETURNING * INTO v_balance;
    END IF;

    -- 10. Append-only audit ledger entry with idempotency key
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
        idempotency_key,
        source,
        occurred_at,
        metadata,
        actor_id,
        created_at
    ) VALUES (
        v_business_id,
        v_location_id,
        v_variant_id,
        v_event_type,
        v_on_hand_delta,
        v_avail_delta,
        0,
        v_dam_delta,
        v_reference_type,
        v_reference_id,
        v_idempotency_key,
        'manual',
        now(),
        jsonb_build_object(
            'action', v_action,
            'reason', v_reason,
            'notes', v_notes,
            'adjusted_by', auth.uid(),
            'previous_available', v_previous_available,
            'new_available', v_new_available,
            'previous_damaged', v_previous_damaged,
            'new_damaged', v_new_damaged
        ),
        auth.uid(),
        now()
    ) RETURNING id INTO v_ledger_id;

    RETURN jsonb_build_object(
        'success', true,
        'balance_id', v_balance.id,
        'location_id', v_location_id,
        'variant_id', v_variant_id,
        'action', v_action,
        'previous_available', v_previous_available,
        'new_available', v_new_available,
        'previous_damaged', v_previous_damaged,
        'new_damaged', v_new_damaged,
        'current_available_qty', v_new_available,
        'current_damaged_qty', v_new_damaged,
        'available_delta', v_avail_delta,
        'damaged_delta', v_dam_delta,
        'quantity_delta', v_on_hand_delta,
        'ledger_id', v_ledger_id,
        'idempotent_replay', false
    );
END;
$$;

ALTER FUNCTION public.record_damaged_stock(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.record_damaged_stock(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_damaged_stock(jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.record_damaged_stock(jsonb) TO service_role;
