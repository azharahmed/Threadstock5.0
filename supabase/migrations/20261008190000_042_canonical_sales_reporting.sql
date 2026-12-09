-- ============================================================================
-- Migration: 20261008190000_042_canonical_sales_reporting.sql
-- Description: Canonical Server-Authoritative Sales & Returns Reporting Layer
-- Architecture:
--   1. View: public.sale_reporting_transactions (per-sale aggregated return state)
--   2. View: public.sale_reporting_events (financial timeline events: sales & returns)
--   3. RPC: public.get_sales_reporting_summary (single source of truth for KPI cards)
--   4. RPC: public.get_sales_reporting_series (single source of truth for daily trend)
--   5. RPC: public.get_sales_reporting_transactions (authoritative paginated list)
--   6. RPC: public.get_customer_reporting_metrics (authoritative customer spend)
--   7. RPC: public.check_sales_returns_integrity (assertion & health audit)
-- Note: DO NOT deploy automatically. Prepared for code review and test validation.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. CANONICAL TRANSACTION READ MODEL: sale_reporting_transactions
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW public.sale_reporting_transactions AS
WITH item_quantities AS (
    SELECT
        sale_id,
        COALESCE(SUM(quantity), 0)::integer AS purchased_quantity
    FROM public.sale_items
    GROUP BY sale_id
),
return_aggregates AS (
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
)
SELECT
    s.id AS sale_id,
    s.sale_number,
    s.business_id,
    s.location_id,
    s.customer_id,
    s.created_by,
    s.status AS sale_status,
    s.completed_at,
    s.created_at,
    s.subtotal_minor AS gross_subtotal_minor,
    COALESCE(s.discount_minor, 0) AS discount_minor,
    COALESCE(s.tax_minor, 0) AS sale_tax_minor,
    s.total_minor AS sale_total_minor,
    COALESCE(ra.returned_subtotal_minor, 0) AS returned_subtotal_minor,
    COALESCE(ra.returned_tax_minor, 0) AS returned_tax_minor,
    COALESCE(ra.returned_total_minor, 0) AS returned_total_minor,
    COALESCE(ra.returned_quantity, 0) AS returned_quantity,
    COALESCE(iq.purchased_quantity, 0) AS purchased_quantity,
    GREATEST(0, COALESCE(iq.purchased_quantity, 0) - COALESCE(ra.returned_quantity, 0)) AS remaining_quantity,
    (s.subtotal_minor - COALESCE(ra.returned_subtotal_minor, 0)) AS net_sales_minor,
    (COALESCE(s.tax_minor, 0) - COALESCE(ra.returned_tax_minor, 0)) AS net_tax_minor,
    (s.total_minor - COALESCE(ra.returned_total_minor, 0)) AS net_collected_minor,
    CASE
        WHEN COALESCE(ra.returned_quantity, 0) <= 0 AND COALESCE(ra.returned_total_minor, 0) <= 0 THEN 'none'
        WHEN COALESCE(ra.returned_quantity, 0) >= COALESCE(iq.purchased_quantity, 0) AND COALESCE(iq.purchased_quantity, 0) > 0 THEN 'returned'
        ELSE 'partially_returned'
    END AS return_state
FROM public.sales s
LEFT JOIN item_quantities iq ON iq.sale_id = s.id
LEFT JOIN return_aggregates ra ON ra.sale_id = s.id;

-- ----------------------------------------------------------------------------
-- 2. CANONICAL FINANCIAL EVENT READ MODEL: sale_reporting_events
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW public.sale_reporting_events AS
-- Completed Sale Events (Positive Financial Event)
SELECT
    ('sale_' || s.id::text) AS event_id,
    'sale' AS event_type,
    s.business_id,
    s.location_id,
    s.customer_id,
    s.created_by,
    s.id AS sale_id,
    s.sale_number,
    NULL::uuid AS return_id,
    NULL::text AS return_number,
    COALESCE(s.completed_at, s.created_at) AS event_at,
    s.subtotal_minor::bigint AS gross_sales_minor,
    COALESCE(s.discount_minor, 0)::bigint AS discount_minor,
    0::bigint AS returns_subtotal_minor,
    s.subtotal_minor::bigint AS net_sales_minor,
    COALESCE(s.tax_minor, 0)::bigint AS tax_collected_minor,
    0::bigint AS tax_refunded_minor,
    COALESCE(s.tax_minor, 0)::bigint AS net_tax_minor,
    s.total_minor::bigint AS gross_collected_minor,
    0::bigint AS refund_total_minor,
    s.total_minor::bigint AS net_collected_minor,
    COALESCE(iq.purchased_quantity, 0)::integer AS items_sold,
    0::integer AS items_returned,
    1::integer AS orders_count,
    0::integer AS returns_count
FROM public.sales s
LEFT JOIN (
    SELECT sale_id, COALESCE(SUM(quantity), 0) AS purchased_quantity
    FROM public.sale_items
    GROUP BY sale_id
) iq ON iq.sale_id = s.id
WHERE s.status IN ('completed', 'partially_refunded', 'refunded')

UNION ALL

-- Completed Return Events (Reversal Financial Event at Return Timestamp)
SELECT
    ('return_' || sr.id::text) AS event_id,
    'return' AS event_type,
    sr.business_id,
    sr.location_id,
    s.customer_id,
    sr.created_by,
    sr.sale_id,
    s.sale_number,
    sr.id AS return_id,
    sr.return_number,
    sr.created_at AS event_at,
    0::bigint AS gross_sales_minor,
    0::bigint AS discount_minor,
    sr.refund_subtotal_minor::bigint AS returns_subtotal_minor,
    (-sr.refund_subtotal_minor)::bigint AS net_sales_minor,
    0::bigint AS tax_collected_minor,
    sr.refund_tax_minor::bigint AS tax_refunded_minor,
    (-sr.refund_tax_minor)::bigint AS net_tax_minor,
    0::bigint AS gross_collected_minor,
    sr.refund_total_minor::bigint AS refund_total_minor,
    (-sr.refund_total_minor)::bigint AS net_collected_minor,
    0::integer AS items_sold,
    COALESCE(riq.returned_quantity, 0)::integer AS items_returned,
    0::integer AS orders_count,
    1::integer AS returns_count
FROM public.sale_returns sr
JOIN public.sales s ON s.id = sr.sale_id
LEFT JOIN (
    SELECT return_id, COALESCE(SUM(quantity), 0) AS returned_quantity
    FROM public.sale_return_items
    GROUP BY return_id
) riq ON riq.return_id = sr.id
WHERE sr.status = 'completed';

-- ----------------------------------------------------------------------------
-- 3. CANONICAL SUMMARY RPC: get_sales_reporting_summary
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_sales_reporting_summary(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_business_id uuid;
    v_location_id uuid;
    v_date_from text;
    v_date_to text;
    v_tz_name text;
    v_tz_offset_minutes integer;
    v_tz_interval interval;
    v_start_date date;
    v_end_date date;
    v_is_owner boolean;
    v_has_access boolean;
    v_result jsonb;
BEGIN
    v_business_id := (payload->>'business_id')::uuid;
    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required';
    END IF;

    -- Security validation: check caller membership
    v_is_owner := public.is_business_owner(v_business_id);
    IF NOT v_is_owner THEN
        SELECT EXISTS (
            SELECT 1 FROM public.business_users
            WHERE business_id = v_business_id
              AND user_id = auth.uid()
        ) INTO v_has_access;

        IF NOT v_has_access THEN
            RAISE EXCEPTION 'Access denied to business reporting';
        END IF;
    END IF;

    IF payload->>'location_id' IS NOT NULL AND (payload->>'location_id') <> '' AND (payload->>'location_id') <> 'all' THEN
        v_location_id := (payload->>'location_id')::uuid;
    END IF;

    -- Resolve timezone
    v_tz_name := COALESCE(payload->>'timezone', '');
    IF v_tz_name = '' THEN
        -- Resolve from location or business settings
        IF v_location_id IS NOT NULL THEN
            SELECT timezone INTO v_tz_name FROM public.locations WHERE id = v_location_id;
        END IF;
        IF v_tz_name IS NULL OR v_tz_name = '' THEN
            SELECT timezone INTO v_tz_name FROM public.business_profile_settings WHERE business_id = v_business_id;
        END IF;
    END IF;

    IF v_tz_name IS NULL OR v_tz_name = '' THEN
        v_tz_offset_minutes := COALESCE((payload->>'timezone_offset_minutes')::integer, 330); -- Default Asia/Kolkata +05:30
        v_tz_interval := (v_tz_offset_minutes || ' minutes')::interval;
    ELSE
        -- If valid IANA timezone name
        v_tz_interval := NULL;
    END IF;

    -- Compute local date boundaries
    v_date_from := payload->>'date_from';
    v_date_to := payload->>'date_to';

    IF v_date_from IS NULL OR v_date_from = '' THEN
        IF v_tz_interval IS NOT NULL THEN
            v_start_date := (now() AT TIME ZONE 'UTC' + v_tz_interval)::date;
        ELSE
            v_start_date := (now() AT TIME ZONE v_tz_name)::date;
        END IF;
    ELSE
        v_start_date := v_date_from::date;
    END IF;

    IF v_date_to IS NULL OR v_date_to = '' THEN
        v_end_date := v_start_date;
    ELSE
        v_end_date := v_date_to::date;
    END IF;

    -- Aggregate from canonical sale_reporting_events
    WITH filtered_events AS (
        SELECT
            e.*,
            CASE
                WHEN v_tz_interval IS NOT NULL THEN (e.event_at AT TIME ZONE 'UTC' + v_tz_interval)::date
                ELSE (e.event_at AT TIME ZONE v_tz_name)::date
            END AS local_date
        FROM public.sale_reporting_events e
        WHERE e.business_id = v_business_id
          AND (v_location_id IS NULL OR e.location_id = v_location_id)
    ),
    period_events AS (
        SELECT *
        FROM filtered_events
        WHERE local_date >= v_start_date AND local_date <= v_end_date
    )
    SELECT jsonb_build_object(
        'business_id', v_business_id,
        'location_id', v_location_id,
        'date_from', v_start_date,
        'date_to', v_end_date,
        'gross_sales_minor', COALESCE(SUM(gross_sales_minor), 0)::bigint,
        'discount_minor', COALESCE(SUM(discount_minor), 0)::bigint,
        'returns_subtotal_minor', COALESCE(SUM(returns_subtotal_minor), 0)::bigint,
        'net_sales_minor', (COALESCE(SUM(gross_sales_minor), 0) - COALESCE(SUM(returns_subtotal_minor), 0))::bigint,
        'tax_collected_minor', COALESCE(SUM(tax_collected_minor), 0)::bigint,
        'tax_refunded_minor', COALESCE(SUM(tax_refunded_minor), 0)::bigint,
        'net_tax_minor', (COALESCE(SUM(tax_collected_minor), 0) - COALESCE(SUM(tax_refunded_minor), 0))::bigint,
        'gross_collected_minor', COALESCE(SUM(gross_collected_minor), 0)::bigint,
        'refund_total_minor', COALESCE(SUM(refund_total_minor), 0)::bigint,
        'net_collected_minor', (COALESCE(SUM(gross_collected_minor), 0) - COALESCE(SUM(refund_total_minor), 0))::bigint,
        'order_count', COALESCE(SUM(orders_count), 0)::integer,
        'return_count', COALESCE(SUM(returns_count), 0)::integer,
        'average_order_value_minor', CASE
            WHEN COALESCE(SUM(orders_count), 0) > 0 THEN (COALESCE(SUM(gross_collected_minor), 0) / SUM(orders_count))::bigint
            ELSE 0::bigint
        END,
        'items_sold', COALESCE(SUM(items_sold), 0)::integer,
        'items_returned', COALESCE(SUM(items_returned), 0)::integer
    ) INTO v_result
    FROM period_events;

    RETURN v_result;
END;
$$;

-- ----------------------------------------------------------------------------
-- 4. CANONICAL TREND RPC: get_sales_reporting_series
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_sales_reporting_series(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_business_id uuid;
    v_location_id uuid;
    v_date_from text;
    v_date_to text;
    v_tz_name text;
    v_tz_offset_minutes integer;
    v_tz_interval interval;
    v_start_date date;
    v_end_date date;
    v_days integer;
    v_is_owner boolean;
    v_has_access boolean;
    v_result jsonb;
BEGIN
    v_business_id := (payload->>'business_id')::uuid;
    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required';
    END IF;

    -- Security validation
    v_is_owner := public.is_business_owner(v_business_id);
    IF NOT v_is_owner THEN
        SELECT EXISTS (
            SELECT 1 FROM public.business_users
            WHERE business_id = v_business_id
              AND user_id = auth.uid()
        ) INTO v_has_access;

        IF NOT v_has_access THEN
            RAISE EXCEPTION 'Access denied to business reporting series';
        END IF;
    END IF;

    IF payload->>'location_id' IS NOT NULL AND (payload->>'location_id') <> '' AND (payload->>'location_id') <> 'all' THEN
        v_location_id := (payload->>'location_id')::uuid;
    END IF;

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

    -- Compute local date boundaries
    v_date_from := payload->>'date_from';
    v_date_to := payload->>'date_to';
    v_days := COALESCE((payload->>'days')::integer, 7);

    IF v_date_to IS NULL OR v_date_to = '' THEN
        IF v_tz_interval IS NOT NULL THEN
            v_end_date := (now() AT TIME ZONE 'UTC' + v_tz_interval)::date;
        ELSE
            v_end_date := (now() AT TIME ZONE v_tz_name)::date;
        END IF;
    ELSE
        v_end_date := v_date_to::date;
    END IF;

    IF v_date_from IS NULL OR v_date_from = '' THEN
        v_start_date := v_end_date - (v_days - 1);
    ELSE
        v_start_date := v_date_from::date;
    END IF;

    -- Generate continuous date series and aggregate daily events
    WITH calendar AS (
        SELECT d::date AS bucket_date
        FROM generate_series(v_start_date, v_end_date, '1 day'::interval) d
    ),
    event_buckets AS (
        SELECT
            CASE
                WHEN v_tz_interval IS NOT NULL THEN (e.event_at AT TIME ZONE 'UTC' + v_tz_interval)::date
                ELSE (e.event_at AT TIME ZONE v_tz_name)::date
            END AS bucket_date,
            SUM(e.gross_sales_minor) AS gross_sales_minor,
            SUM(e.discount_minor) AS discount_minor,
            SUM(e.returns_subtotal_minor) AS returns_subtotal_minor,
            SUM(e.tax_collected_minor) AS tax_collected_minor,
            SUM(e.tax_refunded_minor) AS tax_refunded_minor,
            SUM(e.gross_collected_minor) AS gross_collected_minor,
            SUM(e.refund_total_minor) AS refund_total_minor,
            SUM(e.orders_count) AS order_count,
            SUM(e.returns_count) AS return_count
        FROM public.sale_reporting_events e
        WHERE e.business_id = v_business_id
          AND (v_location_id IS NULL OR e.location_id = v_location_id)
        GROUP BY 1
    )
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'date', to_char(c.bucket_date, 'Mon DD'),
                'full_date', to_char(c.bucket_date, 'YYYY-MM-DD'),
                'bucket_date', to_char(c.bucket_date, 'YYYY-MM-DD'),
                'gross_sales_minor', COALESCE(eb.gross_sales_minor, 0)::bigint,
                'discount_minor', COALESCE(eb.discount_minor, 0)::bigint,
                'returns_subtotal_minor', COALESCE(eb.returns_subtotal_minor, 0)::bigint,
                'net_sales_minor', (COALESCE(eb.gross_sales_minor, 0) - COALESCE(eb.returns_subtotal_minor, 0))::bigint,
                'tax_collected_minor', COALESCE(eb.tax_collected_minor, 0)::bigint,
                'tax_refunded_minor', COALESCE(eb.tax_refunded_minor, 0)::bigint,
                'net_tax_minor', (COALESCE(eb.tax_collected_minor, 0) - COALESCE(eb.tax_refunded_minor, 0))::bigint,
                'gross_collected_minor', COALESCE(eb.gross_collected_minor, 0)::bigint,
                'refund_total_minor', COALESCE(eb.refund_total_minor, 0)::bigint,
                'net_collected_minor', (COALESCE(eb.gross_collected_minor, 0) - COALESCE(eb.refund_total_minor, 0))::bigint,
                'orders_count', COALESCE(eb.order_count, 0)::integer,
                'returns_count', COALESCE(eb.return_count, 0)::integer
            )
            ORDER BY c.bucket_date ASC
        ),
        '[]'::jsonb
    ) INTO v_result
    FROM calendar c
    LEFT JOIN event_buckets eb ON eb.bucket_date = c.bucket_date;

    RETURN v_result;
END;
$$;

-- ----------------------------------------------------------------------------
-- 5. CANONICAL TRANSACTION LIST RPC: get_sales_reporting_transactions
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_sales_reporting_transactions(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_business_id uuid;
    v_location_id uuid;
    v_customer_id uuid;
    v_limit integer;
    v_offset integer;
    v_is_owner boolean;
    v_has_access boolean;
    v_result jsonb;
BEGIN
    v_business_id := (payload->>'business_id')::uuid;
    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required';
    END IF;

    v_is_owner := public.is_business_owner(v_business_id);
    IF NOT v_is_owner THEN
        SELECT EXISTS (
            SELECT 1 FROM public.business_users
            WHERE business_id = v_business_id
              AND user_id = auth.uid()
        ) INTO v_has_access;

        IF NOT v_has_access THEN
            RAISE EXCEPTION 'Access denied to transactions reporting';
        END IF;
    END IF;

    IF payload->>'location_id' IS NOT NULL AND (payload->>'location_id') <> '' AND (payload->>'location_id') <> 'all' THEN
        v_location_id := (payload->>'location_id')::uuid;
    END IF;

    IF payload->>'customer_id' IS NOT NULL AND (payload->>'customer_id') <> '' THEN
        v_customer_id := (payload->>'customer_id')::uuid;
    END IF;

    v_limit := COALESCE((payload->>'limit')::integer, 100);
    v_offset := COALESCE((payload->>'offset')::integer, 0);

    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'sale_id', t.sale_id,
                'sale_number', t.sale_number,
                'business_id', t.business_id,
                'location_id', t.location_id,
                'location_name', loc.name,
                'customer_id', t.customer_id,
                'customer_name', cust.name,
                'customer_phone', cust.phone,
                'sale_status', t.sale_status,
                'completed_at', t.completed_at,
                'created_at', t.created_at,
                'gross_subtotal_minor', t.gross_subtotal_minor,
                'discount_minor', t.discount_minor,
                'sale_tax_minor', t.sale_tax_minor,
                'sale_total_minor', t.sale_total_minor,
                'returned_subtotal_minor', t.returned_subtotal_minor,
                'returned_tax_minor', t.returned_tax_minor,
                'returned_total_minor', t.returned_total_minor,
                'returned_quantity', t.returned_quantity,
                'purchased_quantity', t.purchased_quantity,
                'remaining_quantity', t.remaining_quantity,
                'net_sales_minor', t.net_sales_minor,
                'net_tax_minor', t.net_tax_minor,
                'net_collected_minor', t.net_collected_minor,
                'return_state', t.return_state,
                'payments', COALESCE((
                    SELECT jsonb_agg(jsonb_build_object(
                        'payment_method', sp.payment_method,
                        'amount_minor', sp.amount_minor
                    ))
                    FROM public.sale_payments sp
                    WHERE sp.sale_id = t.sale_id
                ), '[]'::jsonb),
                'items', COALESCE((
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
                    ))
                    FROM public.sale_items si
                    WHERE si.sale_id = t.sale_id
                ), '[]'::jsonb)
            )
            ORDER BY t.created_at DESC
        ),
        '[]'::jsonb
    ) INTO v_result
    FROM public.sale_reporting_transactions t
    LEFT JOIN public.locations loc ON loc.id = t.location_id
    LEFT JOIN public.customers cust ON cust.id = t.customer_id
    WHERE t.business_id = v_business_id
      AND (v_location_id IS NULL OR t.location_id = v_location_id)
      AND (v_customer_id IS NULL OR t.customer_id = v_customer_id)
      AND t.sale_status IN ('completed', 'partially_refunded', 'refunded')
    LIMIT v_limit OFFSET v_offset;

    RETURN v_result;
END;
$$;

-- ----------------------------------------------------------------------------
-- 6. CANONICAL CUSTOMER REPORTING RPC: get_customer_reporting_metrics
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_customer_reporting_metrics(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_business_id uuid;
    v_customer_id uuid;
    v_is_owner boolean;
    v_has_access boolean;
    v_result jsonb;
BEGIN
    v_business_id := (payload->>'business_id')::uuid;
    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required';
    END IF;

    v_is_owner := public.is_business_owner(v_business_id);
    IF NOT v_is_owner THEN
        SELECT EXISTS (
            SELECT 1 FROM public.business_users
            WHERE business_id = v_business_id
              AND user_id = auth.uid()
        ) INTO v_has_access;

        IF NOT v_has_access THEN
            RAISE EXCEPTION 'Access denied to customer reporting';
        END IF;
    END IF;

    IF payload->>'customer_id' IS NOT NULL AND (payload->>'customer_id') <> '' THEN
        v_customer_id := (payload->>'customer_id')::uuid;
    END IF;

    WITH customer_summary AS (
        SELECT
            t.customer_id,
            COUNT(DISTINCT t.sale_id)::integer AS order_count,
            COALESCE(SUM(t.gross_subtotal_minor), 0)::bigint AS gross_purchases_minor,
            COALESCE(SUM(t.returned_subtotal_minor), 0)::bigint AS returned_subtotal_minor,
            COALESCE(SUM(t.net_sales_minor), 0)::bigint AS lifetime_spend_minor,
            COALESCE(SUM(t.sale_total_minor), 0)::bigint AS gross_charged_minor,
            COALESCE(SUM(t.returned_total_minor), 0)::bigint AS refund_total_minor,
            COALESCE(SUM(t.net_collected_minor), 0)::bigint AS net_collected_minor,
            COALESCE(SUM(CASE WHEN t.return_state <> 'none' THEN 1 ELSE 0 END), 0)::integer AS orders_with_returns,
            MAX(t.created_at) AS last_order_at
        FROM public.sale_reporting_transactions t
        WHERE t.business_id = v_business_id
          AND t.customer_id IS NOT NULL
          AND (v_customer_id IS NULL OR t.customer_id = v_customer_id)
          AND t.sale_status IN ('completed', 'partially_refunded', 'refunded')
        GROUP BY t.customer_id
    )
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'customer_id', cs.customer_id,
                'order_count', cs.order_count,
                'gross_purchases_minor', cs.gross_purchases_minor,
                'returned_subtotal_minor', cs.returned_subtotal_minor,
                'lifetime_spend_minor', cs.lifetime_spend_minor,
                'gross_charged_minor', cs.gross_charged_minor,
                'refund_total_minor', cs.refund_total_minor,
                'net_collected_minor', cs.net_collected_minor,
                'orders_with_returns', cs.orders_with_returns,
                'last_order_at', cs.last_order_at
            )
        ),
        '[]'::jsonb
    ) INTO v_result
    FROM customer_summary cs;

    RETURN v_result;
END;
$$;

-- ----------------------------------------------------------------------------
-- 7. DATA INTEGRITY CHECK RPC: check_sales_returns_integrity
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.check_sales_returns_integrity(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_business_id uuid;
    v_over_returns_count integer;
    v_excess_refund_count integer;
    v_orphan_items_count integer;
BEGIN
    v_business_id := (payload->>'business_id')::uuid;
    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required';
    END IF;

    -- 1. Check returned quantity > purchased quantity
    SELECT COUNT(*)::integer INTO v_over_returns_count
    FROM public.sale_reporting_transactions
    WHERE business_id = v_business_id
      AND returned_quantity > purchased_quantity;

    -- 2. Check returned total money > original sale total
    SELECT COUNT(*)::integer INTO v_excess_refund_count
    FROM public.sale_reporting_transactions
    WHERE business_id = v_business_id
      AND returned_total_minor > sale_total_minor;

    -- 3. Check orphan return items whose sale_item_id does not belong to parent sale
    SELECT COUNT(*)::integer INTO v_orphan_items_count
    FROM public.sale_return_items sri
    JOIN public.sale_returns sr ON sr.id = sri.return_id
    LEFT JOIN public.sale_items si ON si.id = sri.sale_item_id AND si.sale_id = sr.sale_id
    WHERE sr.business_id = v_business_id
      AND si.id IS NULL;

    RETURN jsonb_build_object(
        'business_id', v_business_id,
        'passed', (v_over_returns_count = 0 AND v_excess_refund_count = 0 AND v_orphan_items_count = 0),
        'over_returns_count', v_over_returns_count,
        'excess_refund_count', v_excess_refund_count,
        'orphan_items_count', v_orphan_items_count
    );
END;
$$;

-- ----------------------------------------------------------------------------
-- 8. COMPOSITE CONVENIENCE RPC: get_sales_overview_metrics
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_sales_overview_metrics(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_summary jsonb;
    v_series jsonb;
BEGIN
    v_summary := public.get_sales_reporting_summary(payload);
    v_series := public.get_sales_reporting_series(payload);

    RETURN jsonb_build_object(
        'success', true,
        'today', jsonb_build_object(
            'gross_sales_minor', (v_summary->>'gross_sales_minor')::bigint,
            'returns_subtotal_minor', (v_summary->>'returns_subtotal_minor')::bigint,
            'net_sales_minor', (v_summary->>'net_sales_minor')::bigint,
            'tax_minor', (v_summary->>'tax_collected_minor')::bigint,
            'refunded_tax_minor', (v_summary->>'tax_refunded_minor')::bigint,
            'gross_charged_minor', (v_summary->>'gross_collected_minor')::bigint,
            'refund_total_minor', (v_summary->>'refund_total_minor')::bigint,
            'net_collected_minor', (v_summary->>'net_collected_minor')::bigint,
            'orders_count', (v_summary->>'order_count')::integer,
            'returns_count', (v_summary->>'return_count')::integer,
            'aov_minor', (v_summary->>'average_order_value_minor')::bigint
        ),
        'chart', v_series
    );
END;
$$;

-- ----------------------------------------------------------------------------
-- 9. GRANTS
-- ----------------------------------------------------------------------------
GRANT SELECT ON public.sale_reporting_transactions TO authenticated;
GRANT SELECT ON public.sale_reporting_events TO authenticated;

GRANT EXECUTE ON FUNCTION public.get_sales_reporting_summary(jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_sales_reporting_series(jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_sales_reporting_transactions(jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_customer_reporting_metrics(jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.check_sales_returns_integrity(jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_sales_overview_metrics(jsonb) TO authenticated;

