-- Migration: 20261008180000_041_sales_reporting_rpc.sql
-- Description: Server-authoritative sales overview & metrics reporting RPC with returns and timezone handling.
-- DO NOT DEPLOY AUTOMATICALLY — Prepared for review.

BEGIN;

CREATE OR REPLACE FUNCTION public.get_sales_overview_metrics(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE
    v_business_id uuid := coalesce((payload->>'business_id')::uuid, (payload->>'p_business_id')::uuid);
    v_location_id uuid := nullif(coalesce(payload->>'location_id', payload->>'p_location_id'), '')::uuid;
    v_tz_offset integer := coalesce((payload->>'timezone_offset_minutes')::integer, (payload->>'p_timezone_offset_minutes')::integer, 330);
    v_chart_days integer := coalesce((payload->>'chart_days')::integer, 7);

    v_now_utc timestamptz := timezone('UTC', now());
    v_now_business timestamp := v_now_utc + (v_tz_offset || ' minutes')::interval;
    v_today_date date := v_now_business::date;
    v_chart_start_date date := v_today_date - (greatest(v_chart_days, 1) - 1);

    v_gross_sales_minor bigint := 0;
    v_tax_minor bigint := 0;
    v_gross_charged_minor bigint := 0;
    v_orders_count bigint := 0;

    v_returns_count bigint := 0;
    v_returns_subtotal_minor bigint := 0;
    v_refunded_tax_minor bigint := 0;
    v_refund_total_minor bigint := 0;

    v_net_sales_minor bigint := 0;
    v_net_collected_minor bigint := 0;
    v_aov_minor bigint := 0;

    v_chart_array jsonb := '[]'::jsonb;
    v_curr_date date;
    v_curr_gross bigint;
    v_curr_returns bigint;
    v_curr_tax bigint;
    v_curr_ref_tax bigint;
    v_curr_charged bigint;
    v_curr_ref_total bigint;
    v_curr_net_sales bigint;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required';
    END IF;

    PERFORM public.require_business_access(v_business_id);
    IF NOT (public.is_business_owner(v_business_id) OR public.has_business_permission(v_business_id, 'sales.view')) THEN
        RAISE EXCEPTION 'Permission denied: sales.view required' USING ERRCODE = '42501';
    END IF;

    -- 1. Today's Completed Sales in business timezone
    SELECT
        coalesce(sum(subtotal_minor), 0),
        coalesce(sum(tax_minor), 0),
        coalesce(sum(total_minor), 0),
        count(*)
    INTO
        v_gross_sales_minor,
        v_tax_minor,
        v_gross_charged_minor,
        v_orders_count
    FROM public.sales
    WHERE business_id = v_business_id
      AND status IN ('completed', 'partially_refunded', 'refunded')
      AND (v_location_id IS NULL OR location_id = v_location_id)
      AND ((timezone('UTC', coalesce(completed_at, created_at)) + (v_tz_offset || ' minutes')::interval)::date) = v_today_date;

    -- 2. Today's Completed Returns in business timezone
    SELECT
        coalesce(sum(refund_subtotal_minor), 0),
        coalesce(sum(refund_tax_minor), 0),
        coalesce(sum(refund_total_minor), 0),
        count(*)
    INTO
        v_returns_subtotal_minor,
        v_refunded_tax_minor,
        v_refund_total_minor,
        v_returns_count
    FROM public.sale_returns
    WHERE business_id = v_business_id
      AND status = 'completed'
      AND (v_location_id IS NULL OR location_id = v_location_id)
      AND ((timezone('UTC', created_at) + (v_tz_offset || ' minutes')::interval)::date) = v_today_date;

    -- 3. Calculate today's net metrics
    v_net_sales_minor := v_gross_sales_minor - v_returns_subtotal_minor;
    v_net_collected_minor := v_gross_charged_minor - v_refund_total_minor;
    IF v_orders_count > 0 THEN
        v_aov_minor := round(v_gross_charged_minor::numeric / v_orders_count);
    ELSE
        v_aov_minor := 0;
    END IF;

    -- 4. Build daily trend chart array
    v_curr_date := v_chart_start_date;
    WHILE v_curr_date <= v_today_date LOOP
        SELECT
            coalesce(sum(subtotal_minor), 0),
            coalesce(sum(tax_minor), 0),
            coalesce(sum(total_minor), 0)
        INTO
            v_curr_gross,
            v_curr_tax,
            v_curr_charged
        FROM public.sales
        WHERE business_id = v_business_id
          AND status IN ('completed', 'partially_refunded', 'refunded')
          AND (v_location_id IS NULL OR location_id = v_location_id)
          AND ((timezone('UTC', coalesce(completed_at, created_at)) + (v_tz_offset || ' minutes')::interval)::date) = v_curr_date;

        SELECT
            coalesce(sum(refund_subtotal_minor), 0),
            coalesce(sum(refund_tax_minor), 0),
            coalesce(sum(refund_total_minor), 0)
        INTO
            v_curr_returns,
            v_curr_ref_tax,
            v_curr_ref_total
        FROM public.sale_returns
        WHERE business_id = v_business_id
          AND status = 'completed'
          AND (v_location_id IS NULL OR location_id = v_location_id)
          AND ((timezone('UTC', created_at) + (v_tz_offset || ' minutes')::interval)::date) = v_curr_date;

        v_curr_net_sales := v_curr_gross - v_curr_returns;

        v_chart_array := v_chart_array || jsonb_build_object(
            'date', to_char(v_curr_date, 'Mon DD'),
            'fullDate', to_char(v_curr_date, 'YYYY-MM-DD'),
            'gross_sales_minor', v_curr_gross,
            'returns_subtotal_minor', v_curr_returns,
            'net_sales_minor', v_curr_net_sales,
            'tax_minor', v_curr_tax,
            'refunded_tax_minor', v_curr_ref_tax,
            'total_collected_minor', v_curr_charged,
            'refund_total_minor', v_curr_ref_total,
            'net_collected_minor', v_curr_charged - v_curr_ref_total,
            'amountCents', v_curr_net_sales,
            'amount', round((v_curr_net_sales::numeric / 100.0), 2)
        );

        v_curr_date := v_curr_date + 1;
    END LOOP;

    RETURN jsonb_build_object(
        'success', true,
        'today', jsonb_build_object(
            'gross_sales_minor', v_gross_sales_minor,
            'returns_subtotal_minor', v_returns_subtotal_minor,
            'net_sales_minor', v_net_sales_minor,
            'tax_minor', v_tax_minor,
            'refunded_tax_minor', v_refunded_tax_minor,
            'gross_charged_minor', v_gross_charged_minor,
            'refund_total_minor', v_refund_total_minor,
            'net_collected_minor', v_net_collected_minor,
            'orders_count', v_orders_count,
            'returns_count', v_returns_count,
            'aov_minor', v_aov_minor
        ),
        'chart', v_chart_array
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.get_sales_overview_metrics(jsonb) TO authenticated;

COMMIT;
