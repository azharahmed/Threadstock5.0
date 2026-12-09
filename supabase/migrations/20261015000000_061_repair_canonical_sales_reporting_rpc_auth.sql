-- ============================================================================
-- Migration: 20261015000000_061_repair_canonical_sales_reporting_rpc_auth.sql
-- Description:
--   Repair Sales Reporting & Returns RPC authorization checks to use canonical
--   public.is_business_member(business_id, auth.uid()) instead of the non-existent
--   public.business_users relation.
--   Safely drop local ad-hoc compatibility view public.business_users.
-- Note: Source-controlled migration proposal for review.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Remove ad-hoc non-canonical compatibility view if present (RESTRICT safety)
-- ----------------------------------------------------------------------------
DROP VIEW IF EXISTS public.business_users RESTRICT;

-- ----------------------------------------------------------------------------
-- 2. public.get_sales_reporting_summary(payload jsonb) (from 042)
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
        v_has_access := public.is_business_member(v_business_id, auth.uid());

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
        v_tz_interval := NULL;
    END IF;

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
-- 3. public.get_sales_reporting_series(payload jsonb) (from 042)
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
    v_tz_name text;
    v_tz_offset_minutes integer;
    v_tz_interval interval;
    v_date_from text;
    v_date_to text;
    v_days integer;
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

    -- Security validation
    v_is_owner := public.is_business_owner(v_business_id);
    IF NOT v_is_owner THEN
        v_has_access := public.is_business_member(v_business_id, auth.uid());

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
-- 4. public.get_sales_reporting_transactions(payload jsonb) (from 042)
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
        v_has_access := public.is_business_member(v_business_id, auth.uid());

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
-- 5. public.get_customer_reporting_metrics(payload jsonb) (from 042)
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
        v_has_access := public.is_business_member(v_business_id, auth.uid());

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
-- 6. public.get_sales_transactions(payload jsonb) (from 047)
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
            COALESCE(s.fulfillment_status, 'fulfilled') AS fulfillment_status,
            COALESCE(s.payment_status, 'paid') AS payment_status,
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
                        'reason', sri.reason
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
            OR LOWER(location_name) LIKE ('%' || v_search || '%')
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
        FROM filtered_events
        ORDER BY event_at DESC, transaction_id DESC
        LIMIT v_limit OFFSET v_offset
    ) f;

    RETURN jsonb_build_object(
        'business_id', v_business_id,
        'location_id', v_location_id,
        'transaction_type', v_type,
        'transactions', COALESCE(v_rows, '[]'::jsonb),
        'total_count', COALESCE(v_total_count, 0),
        'limit', v_limit,
        'offset', v_offset
    );
END;
$$;

-- ----------------------------------------------------------------------------
-- 7. public.list_sale_returns(payload jsonb) (from 048)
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
                    'reason', sri.reason,
                    'restock_location_id', sri.restock_location_id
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

-- ----------------------------------------------------------------------------
-- 8. Permitted function execution grants
-- ----------------------------------------------------------------------------
GRANT EXECUTE ON FUNCTION public.get_sales_reporting_summary(jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_sales_reporting_series(jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_sales_reporting_transactions(jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_customer_reporting_metrics(jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_sales_transactions(jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_sale_returns(jsonb) TO authenticated;
