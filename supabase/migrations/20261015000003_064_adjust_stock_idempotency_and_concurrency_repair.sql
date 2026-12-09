-- ============================================================================
-- Migration: 20261015000003_064_adjust_stock_idempotency_and_concurrency_repair.sql
-- Module: Inventory & Stock Reports (Stage 2 Closeout)
-- Description:
--   1. Adds nullable `idempotency_key` column to `public.inventory_ledger`.
--   2. Adds unique index `idx_inventory_ledger_biz_idempotency` on (business_id, idempotency_key)
--      WHERE idempotency_key IS NOT NULL.
--   3. Replaces `public.adjust_stock(payload jsonb)` to:
--      a) Strictly require `idempotency_key` (fail-closed enforcement closing the null-key bypass).
--      b) Guard against concurrent duplicate submissions via `pg_advisory_xact_lock` on the key.
--      c) Complete idempotency payload matching: checks location_id, variant_id, quantity_delta,
--         normalized reason, reference_type, and reference_id.
--      d) Detect replays: return historical operation posted qty AND live current available stock
--         without re-mutating balances or creating duplicate ledger rows.
--      e) Reject conflicting reuses of the same idempotency key for differing payloads (PT409).
--      f) Prevent first-time balance creation concurrency races via coordinate-level advisory
--         locks and ON CONFLICT handling.
--      g) Replace SQLSTATE '40001' with 'PT409' on optimistic concurrency mismatch
--         to eliminate PostgREST 14 automatic retry loops and 60s gateway timeouts.
--
-- PREPARED FOR REVIEW ONLY — DO NOT EXECUTE WITHOUT OPERATOR CONFIRMATION
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Schema Enhancement: Dedicated Ledger Idempotency Key
-- ----------------------------------------------------------------------------

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'inventory_ledger'
          AND column_name = 'idempotency_key'
    ) THEN
        ALTER TABLE public.inventory_ledger
        ADD COLUMN idempotency_key uuid;

        COMMENT ON COLUMN public.inventory_ledger.idempotency_key IS
            'Client-generated operation UUID guaranteeing exactly-once transactional execution per business. Distinct from reference_id (business document).';
    END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 2. Unique Index on (business_id, idempotency_key)
-- ----------------------------------------------------------------------------
-- Partial index: only indexes non-null idempotency keys.
-- Preserves existing null reference_ids and multi-line business document references.
CREATE UNIQUE INDEX IF NOT EXISTS idx_inventory_ledger_biz_idempotency
ON public.inventory_ledger (business_id, idempotency_key)
WHERE idempotency_key IS NOT NULL;

-- ----------------------------------------------------------------------------
-- 3. Hardened adjust_stock RPC
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.adjust_stock(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_business_id uuid := (payload->>'business_id')::uuid;
    v_location_id uuid := (payload->>'location_id')::uuid;
    v_variant_id uuid := (payload->>'variant_id')::uuid;
    v_quantity_delta integer := (payload->>'quantity_delta')::integer;
    v_reason text := coalesce(nullif(trim(payload->>'reason'), ''), '');
    v_reference_type text := coalesce(nullif(trim(payload->>'reference_type'), ''), 'adjustment');
    v_reference_id uuid := nullif(trim(payload->>'reference_id'), '')::uuid;
    v_idempotency_key uuid := nullif(trim(payload->>'idempotency_key'), '')::uuid;
    v_expected_current_qty integer := CASE
        WHEN payload ? 'expected_current_qty' AND nullif(trim(payload->>'expected_current_qty'), '') IS NOT NULL
        THEN (payload->>'expected_current_qty')::integer
        ELSE NULL
    END;

    v_valid_variant_id uuid;
    v_balance record;
    v_previous_available integer;
    v_new_available integer;
    v_ledger_id uuid;
    v_existing_op record;
    v_fingerprint text;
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
    IF v_quantity_delta IS NULL OR v_quantity_delta = 0 THEN
        RAISE EXCEPTION 'quantity_delta must be non-zero' USING ERRCODE = '22023';
    END IF;
    IF v_idempotency_key IS NULL THEN
        RAISE EXCEPTION 'idempotency_key is required for stock adjustment' USING ERRCODE = '22023';
    END IF;

    -- Compute canonical business intent fingerprint (excluding concurrency precondition expected_current_qty)
    v_fingerprint := md5(format(
        '%s|%s|%s|%s|%s|%s|%s',
        v_business_id,
        v_location_id,
        v_variant_id,
        v_quantity_delta,
        v_reason,
        v_reference_type,
        coalesce(v_reference_id::text, '')
    ));

    -- 3. Granular RBAC Check: inventory.adjust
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
    SELECT il.id, il.location_id, il.variant_id, il.quantity_delta, il.metadata,
           il.reference_type, il.reference_id,
           ib.id AS balance_id, ib.available_qty AS live_available_qty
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
        -- Location, variant, delta, reason, reference_type, and reference_id must match.
        -- Note: expected_current_qty is deliberately NOT checked on replay because the client snapshot
        -- may have legitimately refreshed after an uncertain outcome.
        IF v_existing_op.location_id <> v_location_id OR
           v_existing_op.variant_id <> v_variant_id OR
           v_existing_op.quantity_delta <> v_quantity_delta OR
           coalesce(v_existing_op.metadata->>'reason', '') <> v_reason OR
           coalesce(v_existing_op.reference_type, 'adjustment') <> v_reference_type OR
           coalesce(v_existing_op.reference_id::text, '') <> coalesce(v_reference_id::text, '') THEN
            RAISE EXCEPTION 'Idempotency conflict: idempotency_key % was already executed for a different operation payload',
                v_idempotency_key USING ERRCODE = 'PT409';
        END IF;

        -- Return authoritative previously committed historical result AND live current stock
        RETURN jsonb_build_object(
            'success', true,
            'balance_id', v_existing_op.balance_id,
            'location_id', v_existing_op.location_id,
            'variant_id', v_existing_op.variant_id,
            'quantity_delta', v_existing_op.quantity_delta,
            'operation_previous_qty', coalesce((v_existing_op.metadata->>'previous_qty')::integer, 0),
            'operation_posted_qty', coalesce((v_existing_op.metadata->>'new_qty')::integer, v_existing_op.live_available_qty),
            'current_available_qty', coalesce(v_existing_op.live_available_qty, (v_existing_op.metadata->>'new_qty')::integer),
            'balance_after', coalesce(v_existing_op.live_available_qty, (v_existing_op.metadata->>'new_qty')::integer),
            'previous_qty', coalesce((v_existing_op.metadata->>'previous_qty')::integer, 0),
            'new_qty', coalesce((v_existing_op.metadata->>'new_qty')::integer, v_existing_op.live_available_qty),
            'ledger_id', v_existing_op.id,
            'idempotent_replay', true
        );
    END IF;

    -- 7. Coordinate Advisory Lock & Row Lock on Balance Row
    -- Advisory lock serializes first-time balance creation across concurrent transactions
    PERFORM pg_advisory_xact_lock(hashtext('balance:' || v_business_id::text || ':' || v_location_id::text || ':' || v_variant_id::text));

    SELECT * INTO v_balance
    FROM public.inventory_balances
    WHERE business_id = v_business_id
      AND location_id = v_location_id
      AND variant_id = v_variant_id
    FOR UPDATE;

    IF NOT FOUND THEN
        v_previous_available := 0;
        v_new_available := v_quantity_delta;
        IF v_new_available < 0 THEN
            RAISE EXCEPTION 'Insufficient stock: available quantity cannot be negative (current: 0, requested delta: %)',
                v_quantity_delta USING ERRCODE = '22003';
        END IF;

        -- Concurrency check using PT409 to prevent PostgREST retry loops
        IF v_expected_current_qty IS NOT NULL AND v_expected_current_qty != 0 THEN
            RAISE EXCEPTION 'Concurrency conflict: current available quantity (0) does not match expected (%)',
                v_expected_current_qty USING ERRCODE = 'PT409';
        END IF;

        INSERT INTO public.inventory_balances (
            business_id,
            location_id,
            variant_id,
            available_qty,
            committed_qty,
            damaged_qty,
            last_counted_at,
            created_at,
            updated_at
        ) VALUES (
            v_business_id,
            v_location_id,
            v_variant_id,
            v_new_available,
            0,
            0,
            NULL, -- DO NOT set last_counted_at on ordinary adjustment
            now(),
            now()
        )
        ON CONFLICT (business_id, location_id, variant_id)
        DO UPDATE SET
            available_qty = public.inventory_balances.available_qty + EXCLUDED.available_qty,
            updated_at = now()
        RETURNING * INTO v_balance;

        -- Authoritative balance derivation reflecting the true database transition
        -- (Ensures accurate ledger delta and previous/posted quantities if ON CONFLICT DO UPDATE executed)
        v_new_available := v_balance.available_qty;
        v_previous_available := v_new_available - v_quantity_delta;

        IF v_new_available < 0 THEN
            RAISE EXCEPTION 'Insufficient stock: available quantity cannot be negative (current: %, requested delta: %)',
                v_previous_available, v_quantity_delta USING ERRCODE = '22003';
        END IF;

        IF v_expected_current_qty IS NOT NULL AND v_expected_current_qty != v_previous_available THEN
            RAISE EXCEPTION 'Concurrency conflict: current available quantity (%) does not match expected (%)',
                v_previous_available, v_expected_current_qty USING ERRCODE = 'PT409';
        END IF;
    ELSE
        v_previous_available := v_balance.available_qty;
        v_new_available := v_previous_available + v_quantity_delta;
        IF v_new_available < 0 THEN
            RAISE EXCEPTION 'Insufficient stock: available quantity cannot be negative (current: %, requested delta: %)',
                v_previous_available, v_quantity_delta USING ERRCODE = '22003';
        END IF;

        -- Concurrency check using PT409 to prevent PostgREST retry loops
        IF v_expected_current_qty IS NOT NULL AND v_expected_current_qty != v_previous_available THEN
            RAISE EXCEPTION 'Concurrency conflict: current available quantity (%) does not match expected (%)',
                v_previous_available, v_expected_current_qty USING ERRCODE = 'PT409';
        END IF;

        -- PRESERVE existing last_counted_at; only touch updated_at and available_qty
        UPDATE public.inventory_balances
        SET available_qty = v_new_available,
            updated_at = now()
        WHERE id = v_balance.id
        RETURNING * INTO v_balance;
    END IF;

    -- 8. Append-Only Ledger Write with Dedicated Idempotency Key & Fingerprint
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
        'adjustment',
        v_quantity_delta,
        v_quantity_delta,
        0,
        0,
        v_reference_type,
        v_reference_id,
        v_idempotency_key,
        'manual',
        now(),
        jsonb_build_object(
            'adjusted_by', auth.uid(),
            'reason', v_reason,
            'previous_qty', v_previous_available,
            'new_qty', v_new_available,
            'fingerprint', v_fingerprint
        ),
        auth.uid(),
        now()
    ) RETURNING id INTO v_ledger_id;

    RETURN jsonb_build_object(
        'success', true,
        'balance_id', v_balance.id,
        'location_id', v_location_id,
        'variant_id', v_variant_id,
        'quantity_delta', v_quantity_delta,
        'operation_previous_qty', v_previous_available,
        'operation_posted_qty', v_new_available,
        'current_available_qty', v_new_available,
        'balance_after', v_new_available,
        'previous_qty', v_previous_available,
        'new_qty', v_new_available,
        'ledger_id', v_ledger_id,
        'idempotent_replay', false
    );
END;
$$;

-- ----------------------------------------------------------------------------
-- 4. Function Ownership and Permissions Lockdown
-- ----------------------------------------------------------------------------
ALTER FUNCTION public.adjust_stock(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.adjust_stock(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.adjust_stock(jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.adjust_stock(jsonb) TO service_role;

-- Notify PostgREST to reload schema cache
NOTIFY pgrst, 'reload schema';
