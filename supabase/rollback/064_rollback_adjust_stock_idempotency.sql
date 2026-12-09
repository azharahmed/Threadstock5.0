-- ============================================================================
-- Rollback: 064_rollback_adjust_stock_idempotency.sql
-- Description: Restores public.adjust_stock(payload jsonb) to migration 057 state.
--
-- RECOVERY POLICY & ARCHITECTURAL SAFETY RULES:
-- 1. EMERGENCY REVERSAL ONLY (PRE-TRANSACTION WINDOW):
--    This script is ONLY safe to apply if Migration 064 was applied and ZERO
--    subsequent stock adjustments with idempotency keys were committed.
-- 2. POST-TRANSACTION PROHIBITION:
--    If ANY stock adjustments were committed under Migration 064, rolling back
--    to pre-064 RPC drops idempotency verification and will permit duplicate
--    stock mutations on client network retries.
-- 3. PREFERRED RECOVERY:
--    A non-destructive forward-repair migration (e.g. 065) must be used
--    whenever committed 064 movements exist.
-- 4. The safety guard below programmatically halts execution if committed
--    idempotent ledger records are detected.
-- ============================================================================

DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM public.inventory_ledger
        WHERE idempotency_key IS NOT NULL
        LIMIT 1
    ) THEN
        RAISE EXCEPTION 'SAFETY HALT: Cannot execute rollback because committed transactions with idempotency keys exist in public.inventory_ledger. Restoring the pre-064 RPC would drop idempotency guarantees and allow duplicate stock mutations on retry. Use a forward-repair migration instead.'
            USING ERRCODE = '55000';
    END IF;
END $$;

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
    v_reason text := nullif(trim(payload->>'reason'), '');
    v_reference_type text := coalesce(nullif(trim(payload->>'reference_type'), ''), 'adjustment');
    v_reference_id uuid := nullif(payload->>'reference_id', '')::uuid;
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
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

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

    -- Granular RBAC Check: inventory.adjust
    IF NOT public.has_business_permission(v_business_id, 'inventory.adjust') THEN
        RAISE EXCEPTION 'Permission denied: inventory.adjust required' USING ERRCODE = '42501';
    END IF;

    -- Location Authorization Guard (SEC-01)
    PERFORM public.require_location_access(v_business_id, v_location_id);

    -- Validate variant belongs to business via its parent product
    SELECT pv.id INTO v_valid_variant_id
    FROM public.product_variants pv
    JOIN public.products p ON p.id = pv.product_id
    WHERE pv.id = v_variant_id AND p.business_id = v_business_id;

    IF v_valid_variant_id IS NULL THEN
        RAISE EXCEPTION 'Variant not found or does not belong to this business' USING ERRCODE = '23503';
    END IF;

    -- Lock the balance row to prevent race conditions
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
            RAISE EXCEPTION 'Insufficient stock: available quantity cannot be negative (current: 0, requested delta: %)', v_quantity_delta USING ERRCODE = '22003';
        END IF;

        IF v_expected_current_qty IS NOT NULL AND v_expected_current_qty != 0 THEN
            RAISE EXCEPTION 'Concurrency conflict: current available quantity (0) does not match expected (%)', v_expected_current_qty USING ERRCODE = '40001';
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
            NULL,
            now(),
            now()
        ) RETURNING * INTO v_balance;
    ELSE
        v_previous_available := v_balance.available_qty;
        v_new_available := v_previous_available + v_quantity_delta;
        IF v_new_available < 0 THEN
            RAISE EXCEPTION 'Insufficient stock: available quantity cannot be negative (current: %, requested delta: %)', v_previous_available, v_quantity_delta USING ERRCODE = '22003';
        END IF;

        IF v_expected_current_qty IS NOT NULL AND v_expected_current_qty != v_previous_available THEN
            RAISE EXCEPTION 'Concurrency conflict: current available quantity (%) does not match expected (%)', v_previous_available, v_expected_current_qty USING ERRCODE = '40001';
        END IF;

        UPDATE public.inventory_balances
        SET available_qty = v_new_available,
            updated_at = now()
        WHERE id = v_balance.id
        RETURNING * INTO v_balance;
    END IF;

    -- Strictly append-only ledger write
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
        'manual',
        now(),
        jsonb_build_object(
            'adjusted_by', auth.uid(),
            'reason', coalesce(v_reason, ''),
            'previous_qty', v_previous_available,
            'new_qty', v_new_available
        ),
        auth.uid(),
        now()
    ) RETURNING id INTO v_ledger_id;

    RETURN jsonb_build_object(
        'success', true,
        'balance_id', v_balance.id,
        'location_id', v_location_id,
        'variant_id', v_variant_id,
        'previous_qty', v_previous_available,
        'new_qty', v_new_available,
        'quantity_delta', v_quantity_delta,
        'ledger_id', v_ledger_id
    );
END;
$$;

ALTER FUNCTION public.adjust_stock(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.adjust_stock(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.adjust_stock(jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.adjust_stock(jsonb) TO service_role;

DROP INDEX IF EXISTS public.idx_inventory_ledger_biz_idempotency;

NOTIFY pgrst, 'reload schema';
