-- ============================================================================
-- ThreadStock 5.0 — Migration 062: Repair Reporting RPC Schema Drift
-- ============================================================================
-- Description:
-- Repairs column reference schema drift in sales reporting RPCs:
-- 1. public.get_sales_transactions:
--    - Replaces non-existent 's.fulfillment_status' and 's.payment_status' on table 'sales'
--      with derived/default literals ('fulfilled' and 'paid').
--    - Replaces non-existent 'sri.reason' on 'sale_return_items' with 'sr.reason'.
-- 2. public.list_sale_returns:
--    - Replaces non-existent 'sri.reason' and 'sri.restock_location_id' on 'sale_return_items'
--      with actual columns 'sri.restock_condition', 'sri.unit_price_minor',
--      'sri.tax_amount_minor', and 'sri.total_amount_minor'.
--
-- Safety & Boundaries:
-- - Hard tenant and location boundaries preserved.
-- - Caller authentication & authorization checks preserved.
-- - Exact monetary integer cents preserved.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. public.get_sales_transactions(payload jsonb)
-- ----------------------------------------------------------------------------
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
        v_has_access := public.is_business_member(v_business_id, auth.uid());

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
        BEGIN
            v_tz_interval := (timezone(v_tz_name, now()) - timezone('UTC', now()));
        EXCEPTION WHEN OTHERS THEN
            v_tz_interval := interval '330 minutes';
        END;
    END IF;

    v_date_from := payload->>'date_from';
    v_date_to := payload->>'date_to';

    WITH sales_events AS (
        SELECT
            'sale'::text AS event_type,
            s.id AS transaction_id,
            s.id AS sale_id,
            NULL::uuid AS return_id,
            s.sale_number AS number,
            s.created_at AS event_at,
            s.location_id,
            l.name AS location_name,
            s.customer_id,
            c.name AS customer_name,
            c.phone AS customer_phone,
            s.total_minor AS amount_minor,
            s.subtotal_minor,
            s.tax_minor,
            s.currency_code,
            s.status AS record_status,
            'fulfilled'::text AS fulfillment_status,
            'paid'::text AS payment_status,
            COALESCE(si_agg.total_quantity, 0)::integer AS items_count,
            COALESCE(si_agg.preview_titles, '[]'::jsonb) AS items_preview
        FROM public.sales s
        LEFT JOIN public.locations l ON l.id = s.location_id
        LEFT JOIN public.customers c ON c.id = s.customer_id
        LEFT JOIN (
            SELECT
                sale_id,
                SUM(quantity) AS total_quantity,
                jsonb_agg(
                    jsonb_build_object(
                        'name', product_name_snapshot,
                        'variant', variant_title_snapshot,
                        'quantity', quantity,
                        'sku', sku_snapshot
                    )
                ) AS preview_titles
            FROM public.sale_items
            GROUP BY sale_id
        ) si_agg ON si_agg.sale_id = s.id
        WHERE s.business_id = v_business_id
          AND (v_location_id IS NULL OR s.location_id = v_location_id)
          AND s.status = 'completed'
          AND (v_date_from IS NULL OR (s.created_at AT TIME ZONE 'UTC' + v_tz_interval)::date >= v_date_from::date)
          AND (v_date_to IS NULL OR (s.created_at AT TIME ZONE 'UTC' + v_tz_interval)::date <= v_date_to::date)
    ),
    returns_events AS (
        SELECT
            'return'::text AS event_type,
            sr.id AS transaction_id,
            sr.sale_id,
            sr.id AS return_id,
            sr.return_number AS number,
            sr.created_at AS event_at,
            sr.location_id,
            l.name AS location_name,
            s.customer_id,
            c.name AS customer_name,
            c.phone AS customer_phone,
            -sr.refund_total_minor AS amount_minor,
            -sr.refund_subtotal_minor AS subtotal_minor,
            -sr.refund_tax_minor AS tax_minor,
            s.currency_code,
            sr.status AS record_status,
            'refunded'::text AS fulfillment_status,
            'refunded'::text AS payment_status,
            COALESCE(sri_agg.total_quantity, 0)::integer AS items_count,
            COALESCE(sri_agg.preview_titles, '[]'::jsonb) AS items_preview
        FROM public.sale_returns sr
        JOIN public.sales s ON s.id = sr.sale_id
        LEFT JOIN public.locations l ON l.id = sr.location_id
        LEFT JOIN public.customers c ON c.id = s.customer_id
        LEFT JOIN (
            SELECT
                sri.return_id,
                SUM(sri.quantity) AS total_quantity,
                jsonb_agg(
                    jsonb_build_object(
                        'name', COALESCE(si.product_name_snapshot, 'Item'),
                        'variant', si.variant_title_snapshot,
                        'quantity', sri.quantity,
                        'sku', si.sku_snapshot,
                        'restock_condition', sri.restock_condition
                    )
                ) AS preview_titles
            FROM public.sale_return_items sri
            LEFT JOIN public.sale_items si ON si.id = sri.sale_item_id
            GROUP BY sri.return_id
        ) sri_agg ON sri_agg.return_id = sr.id
        WHERE sr.business_id = v_business_id
          AND (v_location_id IS NULL OR sr.location_id = v_location_id)
          AND sr.status = 'completed'
          AND (v_date_from IS NULL OR (sr.created_at AT TIME ZONE 'UTC' + v_tz_interval)::date >= v_date_from::date)
          AND (v_date_to IS NULL OR (sr.created_at AT TIME ZONE 'UTC' + v_tz_interval)::date <= v_date_to::date)
    ),
    all_events AS (
        SELECT * FROM sales_events WHERE v_type IN ('all', 'sales', 'sale')
        UNION ALL
        SELECT * FROM returns_events WHERE v_type IN ('all', 'returns', 'return')
    ),
    filtered_events AS (
        SELECT *
        FROM all_events
        WHERE (
            v_search = ''
            OR LOWER(number) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(customer_name, '')) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(customer_phone, '')) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(location_name, '')) LIKE ('%' || v_search || '%')
        )
    )
    SELECT
        COUNT(*)::integer,
        COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'transaction_type', event_type,
                    'transaction_id', transaction_id,
                    'sale_id', sale_id,
                    'return_id', return_id,
                    'transaction_number', number,
                    'timestamp', event_at,
                    'location_id', location_id,
                    'location_name', location_name,
                    'customer_id', customer_id,
                    'customer_name', customer_name,
                    'customer_phone', customer_phone,
                    'transaction_amount_minor', amount_minor,
                    'subtotal_minor', subtotal_minor,
                    'tax_minor', tax_minor,
                    'currency_code', currency_code,
                    'display_status', record_status,
                    'fulfillment_status', fulfillment_status,
                    'payment_status', payment_status,
                    'items_count', items_count,
                    'items_preview', items_preview
                )
            ),
            '[]'::jsonb
        )
    INTO v_total_count, v_rows
    FROM (
        SELECT *
        FROM filtered_events
        ORDER BY event_at DESC
        LIMIT v_limit
        OFFSET v_offset
    ) paginated;

    RETURN jsonb_build_object(
        'success', true,
        'total_count', COALESCE(v_total_count, 0),
        'transactions', COALESCE(v_rows, '[]'::jsonb)
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.get_sales_transactions(jsonb) TO authenticated;

-- ----------------------------------------------------------------------------
-- 2. public.list_sale_returns(payload jsonb)
-- ----------------------------------------------------------------------------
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
        v_has_access := public.is_business_member(v_business_id, auth.uid());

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
            sri.return_id,
            SUM(sri.quantity)::integer AS items_count,
            jsonb_agg(
                jsonb_build_object(
                    'sale_item_id', sri.sale_item_id,
                    'product_name', COALESCE(si.product_name_snapshot, 'Item'),
                    'variant_title', si.variant_title_snapshot,
                    'sku', si.sku_snapshot,
                    'quantity', sri.quantity,
                    'restock_condition', sri.restock_condition,
                    'unit_price_minor', sri.unit_price_minor,
                    'tax_amount_minor', sri.tax_amount_minor,
                    'total_amount_minor', sri.total_amount_minor
                )
            ) AS items
        FROM public.sale_return_items sri
        LEFT JOIN public.sale_items si ON si.id = sri.sale_item_id
        GROUP BY sri.return_id
    ),
    raw_returns AS (
        SELECT
            sr.id,
            sr.business_id,
            sr.location_id,
            l.name AS location_name,
            sr.sale_id,
            s.sale_number,
            sr.return_number,
            sr.reason,
            sr.refund_subtotal_minor,
            sr.refund_tax_minor,
            sr.refund_total_minor,
            sr.refund_method,
            sr.status,
            sr.created_at,
            s.customer_id,
            cust.name AS customer_name,
            cust.phone AS customer_phone,
            COALESCE(ra.items_count, 0) AS items_count,
            COALESCE(ra.items, '[]'::jsonb) AS items
        FROM public.sale_returns sr
        JOIN public.sales s ON s.id = sr.sale_id
        LEFT JOIN public.locations l ON l.id = sr.location_id
        LEFT JOIN public.customers cust ON cust.id = s.customer_id
        LEFT JOIN return_aggregates ra ON ra.return_id = sr.id
        WHERE sr.business_id = v_business_id
          AND (v_location_id IS NULL OR sr.location_id = v_location_id)
          AND (v_sale_id IS NULL OR sr.sale_id = v_sale_id)
    ),
    filtered_returns AS (
        SELECT *
        FROM raw_returns
        WHERE (
            v_search = ''
            OR LOWER(return_number) LIKE ('%' || v_search || '%')
            OR LOWER(sale_number) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(customer_name, '')) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(customer_phone, '')) LIKE ('%' || v_search || '%')
            OR LOWER(COALESCE(reason, '')) LIKE ('%' || v_search || '%')
        )
    )
    SELECT
        COUNT(*)::integer,
        COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'id', id,
                    'business_id', business_id,
                    'location_id', location_id,
                    'location_name', location_name,
                    'sale_id', sale_id,
                    'sale_number', sale_number,
                    'return_number', return_number,
                    'reason', reason,
                    'refund_subtotal_minor', refund_subtotal_minor,
                    'refund_tax_minor', refund_tax_minor,
                    'refund_total_minor', refund_total_minor,
                    'refund_method', refund_method,
                    'status', status,
                    'created_at', created_at,
                    'customer_id', customer_id,
                    'customer_name', customer_name,
                    'customer_phone', customer_phone,
                    'items_count', items_count,
                    'items', items
                )
            ),
            '[]'::jsonb
        )
    INTO v_total_count, v_rows
    FROM (
        SELECT *
        FROM filtered_returns
        ORDER BY created_at DESC
        LIMIT v_limit
        OFFSET v_offset
    ) paginated;

    RETURN jsonb_build_object(
        'success', true,
        'total_count', COALESCE(v_total_count, 0),
        'returns', COALESCE(v_rows, '[]'::jsonb)
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.list_sale_returns(jsonb) TO authenticated;
