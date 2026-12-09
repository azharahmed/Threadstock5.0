-- ============================================================================
-- Migration: 20261012120000_058_fix_supplier_return_ledger_source.sql
-- Description: Correct inventory_ledger source constraint violation in
--              process_supplier_return. Replaces non-permitted literal
--              'purchasing' with canonical 'purchase'.
-- Forward-only patch preserving all location guards, SECDEF, and permissions.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.process_supplier_return(
    payload jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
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

    -- Location Authorization Guard (SEC-01)
    PERFORM public.require_location_access(v_business_id, v_location_id);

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

        UPDATE public.inventory_balances
        SET available_qty = available_qty - v_item.quantity,
            updated_at = now()
        WHERE business_id = v_business_id
          AND location_id = v_location_id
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
            'purchase',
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
REVOKE ALL ON FUNCTION public.process_supplier_return(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.process_supplier_return(jsonb) TO authenticated, service_role;
