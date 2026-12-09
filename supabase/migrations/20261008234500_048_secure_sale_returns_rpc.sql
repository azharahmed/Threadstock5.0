-- ============================================================================
-- Migration: 20261008234500_048_secure_sale_returns_rpc.sql
-- Description: Secure Authenticated Sale Returns Listing RPC
-- Architecture:
--   1. RPC: public.list_sale_returns(payload jsonb)
--      Server-authoritative, permission-gated read model for completed returns.
--      Enforces business isolation and membership without granting broad table SELECT.
-- Note: Prepared for review. DO NOT deploy automatically.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.list_sale_returns(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_business_id uuid;
    v_location_id uuid;
    v_sale_id uuid;
    v_search text;
    v_limit integer;
    v_offset integer;
    v_is_owner boolean;
    v_has_access boolean;
    v_total_count integer;
    v_rows jsonb;
BEGIN
    v_business_id := (payload->>'business_id')::uuid;
    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required';
    END IF;

    -- Security validation: authenticate & authorize caller
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    v_is_owner := public.is_business_owner(v_business_id);
    IF NOT v_is_owner THEN
        SELECT EXISTS (
            SELECT 1 FROM public.business_users
            WHERE business_id = v_business_id
              AND user_id = auth.uid()
        ) INTO v_has_access;

        IF NOT v_has_access THEN
            RAISE EXCEPTION 'Access denied to sale returns';
        END IF;
    END IF;

    IF payload->>'location_id' IS NOT NULL AND (payload->>'location_id') <> '' AND (payload->>'location_id') <> 'all' THEN
        v_location_id := (payload->>'location_id')::uuid;
    END IF;

    IF payload->>'sale_id' IS NOT NULL AND (payload->>'sale_id') <> '' THEN
        v_sale_id := (payload->>'sale_id')::uuid;
    END IF;

    v_search := LOWER(TRIM(COALESCE(payload->>'search', '')));
    v_limit := COALESCE((payload->>'limit')::integer, 50);
    v_offset := COALESCE((payload->>'offset')::integer, 0);

    WITH return_aggregates AS (
        SELECT
            sr.id AS return_id,
            COUNT(sri.id)::integer AS item_count,
            COALESCE(SUM(sri.quantity), 0)::integer AS total_returned_qty
        FROM public.sale_returns sr
        LEFT JOIN public.sale_return_items sri ON sri.return_id = sr.id
        WHERE sr.business_id = v_business_id
          AND (v_location_id IS NULL OR sr.location_id = v_location_id)
          AND (v_sale_id IS NULL OR sr.sale_id = v_sale_id)
          AND sr.status = 'completed'
        GROUP BY sr.id
    ),
    raw_returns AS (
        SELECT
            sr.id,
            sr.business_id,
            sr.location_id,
            COALESCE(loc.name, '—') AS location_name,
            sr.sale_id,
            s.sale_number,
            sr.return_number,
            sr.refund_subtotal_minor,
            sr.refund_tax_minor,
            sr.refund_total_minor,
            sr.status,
            COALESCE(sr.reason, 'Customer Return') AS reason,
            COALESCE(s.currency_code, 'INR') AS currency_code,
            sr.created_at,
            COALESCE(cust.name, 'Walk-in') AS customer_name,
            cust.phone AS customer_phone,
            COALESCE(ra.total_returned_qty, 0) AS total_returned_qty,
            COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                    'id', sri.id,
                    'return_id', sri.return_id,
                    'sale_item_id', sri.sale_item_id,
                    'product_id', si.product_id,
                    'variant_id', si.variant_id,
                    'product_name', si.product_name_snapshot,
                    'variant_title', si.variant_title_snapshot,
                    'sku', si.sku_snapshot,
                    'quantity', sri.quantity,
                    'unit_price_minor', sri.unit_price_minor,
                    'total_amount_minor', sri.total_amount_minor,
                    'tax_amount_minor', sri.tax_amount_minor,
                    'restock_condition', sri.restock_condition,
                    'created_at', sri.created_at
                ) ORDER BY sri.id ASC)
                FROM public.sale_return_items sri
                JOIN public.sale_items si ON si.id = sri.sale_item_id
                WHERE sri.return_id = sr.id
            ), '[]'::jsonb) AS items
        FROM public.sale_returns sr
        JOIN public.sales s ON s.id = sr.sale_id
        LEFT JOIN public.locations loc ON loc.id = sr.location_id
        LEFT JOIN public.customers cust ON cust.id = s.customer_id
        LEFT JOIN return_aggregates ra ON ra.return_id = sr.id
        WHERE sr.business_id = v_business_id
          AND (v_location_id IS NULL OR sr.location_id = v_location_id)
          AND (v_sale_id IS NULL OR sr.sale_id = v_sale_id)
          AND sr.status = 'completed'
    ),
    filtered_returns AS (
        SELECT *
        FROM raw_returns
        WHERE (
            v_search = ''
            OR LOWER(return_number) LIKE ('%' || v_search || '%')
            OR LOWER(sale_number) LIKE ('%' || v_search || '%')
            OR LOWER(customer_name) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(customer_phone, '')) LIKE ('%' || v_search || '%')
            OR LOWER(location_name) LIKE ('%' || v_search || '%')
        )
    )
    SELECT
        COUNT(*)::integer,
        COALESCE(
            jsonb_agg(to_jsonb(f) ORDER BY f.created_at DESC, f.id DESC),
            '[]'::jsonb
        )
    INTO v_total_count, v_rows
    FROM (
        SELECT *
        FROM filtered_returns
        ORDER BY created_at DESC, id DESC
        LIMIT v_limit OFFSET v_offset
    ) f;

    RETURN jsonb_build_object(
        'business_id', v_business_id,
        'location_id', v_location_id,
        'returns', COALESCE(v_rows, '[]'::jsonb),
        'total_count', COALESCE(v_total_count, 0),
        'limit', v_limit,
        'offset', v_offset
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.list_sale_returns(jsonb) TO authenticated;
