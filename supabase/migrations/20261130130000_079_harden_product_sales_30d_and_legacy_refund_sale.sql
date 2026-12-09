-- ============================================================================
-- ThreadStock 5.0 — Migration 079: Harden get_product_sales_30d (S1) and
-- Legacy Four-Argument refund_sale (S2)
-- ============================================================================
-- Scope: Strictly focused forward-only closure for S1 and S2 atop reviewed 078.
--   - Historical migrations 001-077 and reviewed 078 are preserved unchanged.
--   - Broad non-reporting ACL cleanup (H1/H2) and Edge Functions (H3/U1) are
--     intentionally kept out of scope for separate review.
--
-- Security Invariants Enforced:
--   S1. public.get_product_sales_30d(uuid, uuid):
--       - Revokes EXECUTE from PUBLIC and anon; grants to authenticated and
--         service_role only; fixes search_path to 'pg_catalog, public, pg_temp'.
--       - Enforces authenticated caller, active membership + active team_member,
--         required grant ('inventory.view' OR 'sales.view' OR 'insights.view',
--         preserving legitimate Inventory UI use; Business Owners always allowed),
--         and location scope via public.resolve_caller_reporting_locations.
--       - Explicit unauthorized p_location_id raises 42501; NULL p_location_id
--         aggregates ONLY the caller's authorized locations.
--   S2. Legacy 4-argument public.refund_sale(uuid, uuid, bigint, text):
--       - Preserves the 4-argument signature and legacy response keys
--         ('success', 'sale_id', 'status') for backward compatibility with older
--         installed clients or integrations rather than dropping the overload.
--       - Revokes EXECUTE from PUBLIC and anon; fixes search_path to
--         'pg_catalog, public, pg_temp'.
--       - Enforces authenticated caller, active membership + active team_member,
--         'sales.refund' permission, and authorized location scope (42501 on
--         unauthorized location before mutating state).
--       - Locks the target sale FOR UPDATE, verifies status = 'completed',
--         computes remaining unreturned line quantities against completed
--         public.sale_returns / public.sale_return_items, rejects already-fully-
--         refunded sales (eliminating repeated restocking), and delegates to
--         canonical public.process_sale_return(jsonb) so all refunds record a
--         063-reconciled sale_returns/sale_return_items audit trail and atomic
--         inventory_balances + inventory_ledger restock.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- S1. Harden public.get_product_sales_30d(p_business_id uuid, p_location_id uuid)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_product_sales_30d(
    p_business_id uuid,
    p_location_id uuid DEFAULT NULL::uuid
)
RETURNS TABLE(product_id uuid, units_sold bigint)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_allowed_locations uuid[];
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF p_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    -- Preserves legitimate Inventory UI usage (inventory.view) as well as
    -- sales.view / insights.view and Business Owners, strictly bounded to
    -- authorized locations (explicit unauthorized p_location_id raises 42501).
    v_allowed_locations := public.resolve_caller_reporting_locations(
        p_business_id,
        ARRAY['inventory.view', 'sales.view', 'insights.view'],
        p_location_id
    );

    IF COALESCE(array_length(v_allowed_locations, 1), 0) = 0 THEN
        RETURN;
    END IF;

    RETURN QUERY
    SELECT
        si.product_id,
        COALESCE(SUM(si.quantity), 0)::bigint AS units_sold
    FROM public.sale_items si
    JOIN public.sales s
      ON s.id = si.sale_id
    WHERE s.business_id = p_business_id
      AND s.status = 'completed'
      AND COALESCE(s.completed_at, s.created_at) >= (now() - INTERVAL '30 days')
      AND s.location_id = ANY(v_allowed_locations)
      AND si.product_id IS NOT NULL
    GROUP BY si.product_id;
END;
$$;

ALTER FUNCTION public.get_product_sales_30d(uuid, uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.get_product_sales_30d(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_product_sales_30d(uuid, uuid) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- S2. Harden legacy 4-arg public.refund_sale(uuid, uuid, bigint, text) in place
--     (preserves signature & response contract for supported older clients)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.refund_sale(
    p_business_id uuid,
    p_sale_id uuid,
    p_refund_amount_cents bigint DEFAULT NULL::bigint,
    p_reason text DEFAULT 'Customer Return'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_sale public.sales%ROWTYPE;
    v_reason text;
    v_return_items jsonb;
    v_quote jsonb;
    v_quote_total bigint;
    v_ret_res jsonb;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF p_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    IF p_sale_id IS NULL THEN
        RAISE EXCEPTION 'sale_id is required' USING ERRCODE = '22023';
    END IF;

    -- Gate tenant membership + sales.refund BEFORE reading sale row so
    -- unauthorized callers cannot probe sale existence.
    PERFORM public.resolve_caller_reporting_locations(
        p_business_id,
        ARRAY['sales.refund'],
        NULL
    );

    -- Lock target sale row to prevent concurrent duplicate restocking.
    SELECT *
      INTO v_sale
      FROM public.sales
     WHERE id = p_sale_id
       AND business_id = p_business_id
       FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Sale not found' USING ERRCODE = 'P0002';
    END IF;

    -- Enforce authorized location scope on the target sale's branch (42501).
    IF v_sale.location_id IS NULL THEN
        RAISE EXCEPTION 'Sale location is required for refund authorization'
            USING ERRCODE = '42501';
    END IF;
    PERFORM public.resolve_caller_reporting_locations(
        p_business_id,
        ARRAY['sales.refund'],
        v_sale.location_id
    );

    IF v_sale.status IS DISTINCT FROM 'completed' THEN
        RAISE EXCEPTION 'Sale is not eligible for refund (status: %)', v_sale.status
            USING ERRCODE = 'P0001';
    END IF;

    -- Compute remaining unreturned quantities so repeated calls cannot
    -- restock inventory multiple times.
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'sale_item_id', rem.sale_item_id,
                'variant_id', rem.variant_id,
                'quantity', rem.remaining_qty,
                'restock_condition', 'available'
            )
            ORDER BY rem.sale_item_id
        ),
        '[]'::jsonb
    )
    INTO v_return_items
    FROM (
        SELECT
            si.id AS sale_item_id,
            si.variant_id,
            (si.quantity - COALESCE((
                SELECT SUM(sri.quantity)
                FROM public.sale_return_items sri
                JOIN public.sale_returns sr
                  ON sr.id = sri.return_id
                 AND sr.business_id = p_business_id
                 AND sr.status = 'completed'
                WHERE sri.sale_item_id = si.id
            ), 0))::integer AS remaining_qty
        FROM public.sale_items si
        WHERE si.sale_id = p_sale_id
    ) rem
    WHERE rem.remaining_qty > 0;

    IF jsonb_array_length(v_return_items) = 0 THEN
        RAISE EXCEPTION 'Sale has already been fully refunded'
            USING ERRCODE = 'P0001';
    END IF;

    v_reason := COALESCE(NULLIF(TRIM(COALESCE(p_reason, '')), ''), 'Customer Return');
    IF length(v_reason) > 500 THEN
        RAISE EXCEPTION 'A return reason of at most 500 characters is required'
            USING ERRCODE = '22023';
    END IF;

    -- Validate caller-supplied legacy refund amount (if provided) against the
    -- server-authoritative remaining refundable total.
    v_quote := public.quote_sale_return(jsonb_build_object(
        'business_id', p_business_id,
        'sale_id', p_sale_id,
        'items', v_return_items
    ));
    v_quote_total := (v_quote->>'refund_total_minor')::bigint;

    IF p_refund_amount_cents IS NOT NULL THEN
        IF p_refund_amount_cents <= 0 OR p_refund_amount_cents IS DISTINCT FROM v_quote_total THEN
            RAISE EXCEPTION 'Legacy refund amount (%) must match server-authoritative remaining refundable total (%)',
                p_refund_amount_cents, v_quote_total
                USING ERRCODE = '22023';
        END IF;
    END IF;

    -- Delegate to canonical process_sale_return so 063 reconciliation,
    -- sale_returns/sale_return_items audit records, and atomic inventory_balances
    -- + inventory_ledger updates are enforced uniformly.
    v_ret_res := public.process_sale_return(jsonb_build_object(
        'business_id', p_business_id,
        'sale_id', p_sale_id,
        'reason', v_reason,
        'refund_method', 'original_payment',
        'quote_token', v_quote->>'quote_token',
        'items', v_return_items
    ));

    RETURN jsonb_build_object(
        'success', true,
        'sale_id', p_sale_id,
        'status', 'refunded',
        'return_id', v_ret_res->>'return_id',
        'return_number', v_ret_res->>'return_number',
        'refund_subtotal_minor', (v_ret_res->>'refund_subtotal_minor')::bigint,
        'refund_tax_minor', (v_ret_res->>'refund_tax_minor')::bigint,
        'refund_total_minor', (v_ret_res->>'refund_total_minor')::bigint
    );
END;
$$;

ALTER FUNCTION public.refund_sale(uuid, uuid, bigint, text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.refund_sale(uuid, uuid, bigint, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.refund_sale(uuid, uuid, bigint, text) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Post-migration privilege & configuration assertions
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_sig text;
BEGIN
    FOREACH v_sig IN ARRAY ARRAY[
        'public.get_product_sales_30d(uuid,uuid)',
        'public.refund_sale(uuid,uuid,bigint,text)'
    ] LOOP
        IF has_function_privilege('anon', v_sig, 'EXECUTE') IS NOT FALSE THEN
            RAISE EXCEPTION 'Invariant failed: anon retains EXECUTE on %', v_sig;
        END IF;
        IF has_function_privilege('public', v_sig, 'EXECUTE') IS NOT FALSE THEN
            RAISE EXCEPTION 'Invariant failed: PUBLIC retains EXECUTE on %', v_sig;
        END IF;
        IF has_function_privilege('authenticated', v_sig, 'EXECUTE') IS NOT TRUE THEN
            RAISE EXCEPTION 'Invariant failed: authenticated lacks EXECUTE on %', v_sig;
        END IF;
        IF has_function_privilege('service_role', v_sig, 'EXECUTE') IS NOT TRUE THEN
            RAISE EXCEPTION 'Invariant failed: service_role lacks EXECUTE on %', v_sig;
        END IF;
    END LOOP;
END;
$$;
