-- ============================================================================
-- Migration: 20261008233000_047_unified_sales_and_returns_stream.sql
-- Description: Canonical Unified Sales & Returns Transaction Stream RPC
-- Architecture:
--   1. RPC: public.get_sales_transactions(payload jsonb)
--      Server-authoritative UNION ALL stream of completed sales and returns.
--      - Sale events: positive total, quantity-derived lifecycle status.
--      - Return events: negative refund total (-refund_total_minor),
--        item preview resolved through sale_return_items.sale_item_id.
--      - Single chronological stream ordered by event_at DESC.
-- Note: Prepared for review. DO NOT deploy automatically.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_sales_transactions(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_business_id uuid;
    v_location_id uuid;
    v_type text;
    v_search text;
    v_limit integer;
    v_offset integer;
    v_date_from text;
    v_date_to text;
    v_tz_name text;
    v_tz_offset_minutes integer;
    v_tz_interval interval;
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
            RAISE EXCEPTION 'Access denied to sales transactions';
        END IF;
    END IF;

    IF payload->>'location_id' IS NOT NULL AND (payload->>'location_id') <> '' AND (payload->>'location_id') <> 'all' THEN
        v_location_id := (payload->>'location_id')::uuid;
    END IF;

    v_type := LOWER(COALESCE(payload->>'transaction_type', 'all'));
    v_search := LOWER(TRIM(COALESCE(payload->>'search', '')));
    v_limit := COALESCE((payload->>'limit')::integer, 50);
    v_offset := COALESCE((payload->>'offset')::integer, 0);

    -- Resolve timezone
    v_tz_name := COALESCE(payload->>'timezone', '');
    IF v_tz_name = '' THEN
        IF v_location_id IS NOT NULL THEN
            SELECT timezone INTO v_tz_name FROM public.locations WHERE id = v_location_id;
        END IF;
        IF v_tz_name IS NULL OR v_tz_name = '' THEN
            SELECT timezone INTO v_tz_name FROM public.business_profile_settings WHERE business_id = v_business_id;
        END IF;
    END IF;

    IF v_tz_name IS NULL OR v_tz_name = '' THEN
        v_tz_offset_minutes := COALESCE((payload->>'timezone_offset_minutes')::integer, 330);
        v_tz_interval := (v_tz_offset_minutes || ' minutes')::interval;
    ELSE
        v_tz_interval := NULL;
    END IF;

    WITH sale_quantities AS (
        SELECT
            sale_id,
            COALESCE(SUM(quantity), 0)::integer AS purchased_quantity,
            COUNT(id)::integer AS total_distinct_items
        FROM public.sale_items
        GROUP BY sale_id
    ),
    sale_return_aggregates AS (
        SELECT
            sr.sale_id,
            COALESCE(SUM(sr.refund_subtotal_minor), 0)::bigint AS returned_subtotal_minor,
            COALESCE(SUM(sr.refund_tax_minor), 0)::bigint AS returned_tax_minor,
            COALESCE(SUM(sr.refund_total_minor), 0)::bigint AS returned_total_minor,
            COALESCE(SUM(sri.quantity), 0)::integer AS returned_quantity
        FROM public.sale_returns sr
        LEFT JOIN public.sale_return_items sri ON sri.return_id = sr.id
        WHERE sr.status = 'completed'
        GROUP BY sr.sale_id
    ),
    sale_first_items AS (
        SELECT DISTINCT ON (sale_id)
            sale_id,
            product_id,
            variant_id,
            product_name_snapshot,
            variant_title_snapshot,
            sku_snapshot
        FROM public.sale_items
        ORDER BY sale_id, id ASC
    ),
    sale_primary_images AS (
        SELECT DISTINCT ON (product_id)
            product_id,
            storage_path
        FROM public.product_media
        ORDER BY product_id, is_primary DESC, sort_order ASC
    ),
    return_first_items AS (
        SELECT DISTINCT ON (sri.return_id)
            sri.return_id,
            si.product_id,
            si.variant_id,
            si.product_name_snapshot,
            si.variant_title_snapshot,
            si.sku_snapshot,
            sri.quantity AS returned_item_qty
        FROM public.sale_return_items sri
        JOIN public.sale_items si ON si.id = sri.sale_item_id
        ORDER BY sri.return_id, sri.id ASC
    ),
    return_aggregates_per_return AS (
        SELECT
            return_id,
            COUNT(DISTINCT id)::integer AS distinct_return_items,
            COALESCE(SUM(quantity), 0)::integer AS total_returned_qty
        FROM public.sale_return_items
        GROUP BY return_id
    ),
    unified_stream AS (
        -- 1. SALE EVENTS
        SELECT
            ('sale_' || s.id::text) AS transaction_id,
            'sale' AS transaction_type,
            s.id AS sale_id,
            s.sale_number AS sale_number,
            NULL::uuid AS return_id,
            NULL::text AS return_number,
            s.business_id,
            s.location_id,
            COALESCE(loc.name, '—') AS location_name,
            s.customer_id,
            COALESCE(cust.name, 'Walk-in') AS customer_name,
            cust.phone AS customer_phone,
            COALESCE(
                (SELECT sp.payment_method FROM public.sale_payments sp WHERE sp.sale_id = s.id ORDER BY sp.amount_minor DESC LIMIT 1),
                'Cash'
            ) AS payment_method,
            COALESCE(s.completed_at, s.created_at) AS event_at,
            s.total_minor::bigint AS original_total_minor,
            s.total_minor::bigint AS transaction_amount_minor, -- POSITIVE
            COALESCE(sra.returned_total_minor, 0)::bigint AS returned_total_minor,
            COALESCE(sq.purchased_quantity, 0)::integer AS purchased_quantity,
            COALESCE(sra.returned_quantity, 0)::integer AS returned_quantity,
            CASE
                WHEN COALESCE(sra.returned_quantity, 0) <= 0 AND COALESCE(sra.returned_total_minor, 0) <= 0 THEN 'Completed'
                WHEN COALESCE(sra.returned_quantity, 0) >= COALESCE(sq.purchased_quantity, 0) AND COALESCE(sq.purchased_quantity, 0) > 0 THEN 'Returned'
                ELSE 'Partially Returned'
            END AS display_status,
            sfi.product_name_snapshot AS product_preview,
            sfi.variant_title_snapshot AS variant_preview,
            sfi.sku_snapshot AS sku_preview,
            spi.storage_path AS image_url,
            GREATEST(0, COALESCE(sq.total_distinct_items, 1) - 1)::integer AS additional_item_count,
            COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                    'id', si.id,
                    'product_id', si.product_id,
                    'variant_id', si.variant_id,
                    'product_name', si.product_name_snapshot,
                    'variant_title', si.variant_title_snapshot,
                    'sku', si.sku_snapshot,
                    'quantity', si.quantity,
                    'unit_price_minor', si.unit_price_minor,
                    'line_total_minor', si.line_total_minor,
                    'tax_minor', si.tax_minor
                ) ORDER BY si.id ASC)
                FROM public.sale_items si
                WHERE si.sale_id = s.id
            ), '[]'::jsonb) AS items,
            COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                    'payment_method', sp.payment_method,
                    'amount_minor', sp.amount_minor
                ))
                FROM public.sale_payments sp
                WHERE sp.sale_id = s.id
            ), '[]'::jsonb) AS payments
        FROM public.sales s
        LEFT JOIN public.locations loc ON loc.id = s.location_id
        LEFT JOIN public.customers cust ON cust.id = s.customer_id
        LEFT JOIN sale_quantities sq ON sq.sale_id = s.id
        LEFT JOIN sale_return_aggregates sra ON sra.sale_id = s.id
        LEFT JOIN sale_first_items sfi ON sfi.sale_id = s.id
        LEFT JOIN sale_primary_images spi ON spi.product_id = sfi.product_id
        WHERE s.business_id = v_business_id
          AND (v_location_id IS NULL OR s.location_id = v_location_id)
          AND s.status IN ('completed', 'partially_refunded', 'refunded')
          AND (v_type = 'all' OR v_type = 'sale')

        UNION ALL

        -- 2. RETURN EVENTS
        SELECT
            ('return_' || sr.id::text) AS transaction_id,
            'return' AS transaction_type,
            s.id AS sale_id,
            s.sale_number AS sale_number,
            sr.id AS return_id,
            sr.return_number AS return_number,
            sr.business_id,
            sr.location_id,
            COALESCE(loc.name, '—') AS location_name,
            s.customer_id,
            COALESCE(cust.name, 'Walk-in') AS customer_name,
            cust.phone AS customer_phone,
            'Refund' AS payment_method,
            sr.created_at AS event_at,
            s.total_minor::bigint AS original_total_minor,
            (-sr.refund_total_minor)::bigint AS transaction_amount_minor, -- NEGATIVE
            sr.refund_total_minor::bigint AS returned_total_minor,
            COALESCE(sq.purchased_quantity, 0)::integer AS purchased_quantity,
            COALESCE(rapr.total_returned_qty, 0)::integer AS returned_quantity,
            'Returned' AS display_status,
            rfi.product_name_snapshot AS product_preview,
            CASE
                WHEN rfi.variant_title_snapshot IS NOT NULL AND rfi.variant_title_snapshot <> ''
                    THEN (rfi.variant_title_snapshot || ' • Returned ×' || rfi.returned_item_qty)
                ELSE ('Returned ×' || rfi.returned_item_qty)
            END AS variant_preview,
            rfi.sku_snapshot AS sku_preview,
            spi.storage_path AS image_url,
            GREATEST(0, COALESCE(rapr.distinct_return_items, 1) - 1)::integer AS additional_item_count,
            COALESCE((
                SELECT jsonb_agg(jsonb_build_object(
                    'id', sri.id,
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
                    'restock_condition', sri.restock_condition
                ) ORDER BY sri.id ASC)
                FROM public.sale_return_items sri
                JOIN public.sale_items si ON si.id = sri.sale_item_id
                WHERE sri.return_id = sr.id
            ), '[]'::jsonb) AS items,
            jsonb_build_array(jsonb_build_object(
                'payment_method', 'Refund',
                'amount_minor', sr.refund_total_minor
            )) AS payments
        FROM public.sale_returns sr
        JOIN public.sales s ON s.id = sr.sale_id
        LEFT JOIN public.locations loc ON loc.id = sr.location_id
        LEFT JOIN public.customers cust ON cust.id = s.customer_id
        LEFT JOIN sale_quantities sq ON sq.sale_id = s.id
        LEFT JOIN return_first_items rfi ON rfi.return_id = sr.id
        LEFT JOIN return_aggregates_per_return rapr ON rapr.return_id = sr.id
        LEFT JOIN sale_primary_images spi ON spi.product_id = rfi.product_id
        WHERE sr.business_id = v_business_id
          AND (v_location_id IS NULL OR sr.location_id = v_location_id)
          AND sr.status = 'completed'
          AND (v_type = 'all' OR v_type = 'return')
    ),
    filtered_stream AS (
        SELECT *
        FROM unified_stream
        WHERE (
            v_search = ''
            OR LOWER(sale_number) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(return_number, '')) LIKE ('%' || v_search || '%')
            OR LOWER(customer_name) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(customer_phone, '')) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(product_preview, '')) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(sku_preview, '')) LIKE ('%' || v_search || '%')
        )
    )
    SELECT
        COUNT(*)::integer,
        COALESCE(
            jsonb_agg(to_jsonb(f) ORDER BY f.event_at DESC, f.transaction_id DESC),
            '[]'::jsonb
        )
    INTO v_total_count, v_rows
    FROM (
        SELECT *
        FROM filtered_stream
        ORDER BY event_at DESC, transaction_id DESC
        LIMIT v_limit OFFSET v_offset
    ) f;

    RETURN jsonb_build_object(
        'business_id', v_business_id,
        'location_id', v_location_id,
        'transactions', COALESCE(v_rows, '[]'::jsonb),
        'total_count', COALESCE(v_total_count, 0),
        'limit', v_limit,
        'offset', v_offset
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.get_sales_transactions(jsonb) TO authenticated;
