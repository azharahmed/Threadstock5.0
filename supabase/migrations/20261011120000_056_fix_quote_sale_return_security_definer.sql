-- Migration: 20261011120000_056_fix_quote_sale_return_security_definer.sql
-- Description: Restore SECURITY DEFINER and empty items array support to quote_sale_return RPC.

CREATE OR REPLACE FUNCTION public.quote_sale_return(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $func$
DECLARE
    v_business_id uuid := coalesce((payload->>'business_id')::uuid, (payload->>'p_business_id')::uuid);
    v_sale_id uuid := coalesce((payload->>'sale_id')::uuid, (payload->>'p_sale_id')::uuid);
    v_items jsonb := coalesce(payload->'items', payload->'p_items', '[]'::jsonb);
    v_sale public.sales%ROWTYPE;
    v_line public.sale_items%ROWTYPE;
    v_requested jsonb;
    v_returned integer;
    v_qty integer;
    v_previous_tax bigint;
    v_previous_total bigint;
    v_previous_subtotal bigint;
    v_condition text;
    v_subtotal bigint;
    v_tax bigint;
    v_total bigint;
    v_subtotal_sum bigint := 0;
    v_tax_sum bigint := 0;
    v_total_sum bigint := 0;
    v_lines jsonb := '[]'::jsonb;
    v_sale_items jsonb := '[]'::jsonb;
    v_result jsonb;
    v_req_variant_id text;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF v_business_id IS NULL THEN RAISE EXCEPTION 'business_id is required'; END IF;
    IF v_sale_id IS NULL THEN RAISE EXCEPTION 'sale_id is required'; END IF;
    PERFORM public.require_business_access(v_business_id);
    IF NOT (public.is_business_owner(v_business_id) OR public.has_business_permission(v_business_id, 'sales.refund')) THEN
        RAISE EXCEPTION 'Permission denied: sales.refund required' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_sale FROM public.sales WHERE id = v_sale_id AND business_id = v_business_id;
    IF NOT FOUND OR v_sale.status <> 'completed' THEN
        RAISE EXCEPTION 'A completed sale in this business is required';
    END IF;

    IF jsonb_typeof(v_items) IS DISTINCT FROM 'array' THEN
        RAISE EXCEPTION 'Return items must be an array';
    END IF;

    FOR v_line IN SELECT * FROM public.sale_items WHERE sale_id = v_sale.id ORDER BY id LOOP
        SELECT coalesce(sum(ri.quantity), 0),
               coalesce(sum(ri.tax_amount_minor), 0),
               coalesce(sum(ri.total_amount_minor), 0)
        INTO v_returned, v_previous_tax, v_previous_total
        FROM public.sale_return_items ri
        JOIN public.sale_returns r ON r.id = ri.return_id
        WHERE ri.sale_item_id = v_line.id
          AND ri.business_id = v_business_id
          AND r.business_id = v_business_id
          AND r.status = 'completed';

        v_previous_subtotal := v_previous_total - v_previous_tax;

        IF v_line.quantity <= 0 OR v_line.taxable_amount_minor < 0 OR v_line.tax_minor < 0
            OR v_line.line_total_minor <> v_line.taxable_amount_minor + v_line.tax_minor
            OR v_returned > v_line.quantity OR v_previous_subtotal < 0
            OR v_previous_subtotal > v_line.taxable_amount_minor
            OR v_previous_tax < 0 OR v_previous_tax > v_line.tax_minor
            OR v_previous_total > v_line.line_total_minor THEN
            RAISE EXCEPTION 'Original sale or return snapshots require reconciliation';
        END IF;

        v_sale_items := v_sale_items || jsonb_build_array(to_jsonb(v_line) || jsonb_build_object(
            'returned_quantity', v_returned,
            'returnable_quantity', v_line.quantity - v_returned));

        SELECT value INTO v_requested FROM jsonb_array_elements(v_items)
            WHERE (value->>'sale_item_id')::uuid = v_line.id;
        IF NOT FOUND THEN CONTINUE; END IF;

        IF coalesce(v_requested->>'quantity', '') !~ '^[1-9][0-9]*$' THEN
            RAISE EXCEPTION 'Return quantity must be a positive integer';
        END IF;

        v_qty := (v_requested->>'quantity')::integer;
        IF v_qty > v_line.quantity - v_returned THEN
            RAISE EXCEPTION 'Return quantity exceeds remaining returnable quantity';
        END IF;

        v_req_variant_id := nullif(trim(v_requested->>'variant_id'), '');

        IF v_line.variant_id IS NOT NULL THEN
            IF v_req_variant_id IS NULL OR v_req_variant_id::uuid IS DISTINCT FROM v_line.variant_id THEN
                RAISE EXCEPTION 'Variant must match the original sale item';
            END IF;

            IF NOT EXISTS (SELECT 1 FROM public.product_variants pv JOIN public.products p ON p.id = pv.product_id
                WHERE pv.id = v_line.variant_id AND p.business_id = v_business_id) THEN
                RAISE EXCEPTION 'Original variant does not belong to this business';
            END IF;

            v_condition := coalesce(v_requested->>'restock_condition', 'available');
            IF v_condition NOT IN ('available', 'damaged', 'none') THEN
                RAISE EXCEPTION 'Invalid restock condition';
            END IF;
        ELSE
            -- Custom non-inventory line: no variant exists, restock condition is always 'none'
            v_condition := 'none';
        END IF;

        IF v_returned + v_qty = v_line.quantity THEN
            v_subtotal := v_line.taxable_amount_minor - v_previous_subtotal;
            v_tax := v_line.tax_minor - v_previous_tax;
        ELSE
            v_subtotal := greatest(0, round(v_line.taxable_amount_minor::numeric * (v_returned + v_qty) / v_line.quantity)::bigint - v_previous_subtotal);
            v_tax := greatest(0, round(v_line.tax_minor::numeric * (v_returned + v_qty) / v_line.quantity)::bigint - v_previous_tax);
        END IF;
        v_total := v_subtotal + v_tax;

        IF v_total > v_line.line_total_minor - v_previous_total THEN
            RAISE EXCEPTION 'Refund exceeds remaining original line value';
        END IF;

        v_subtotal_sum := v_subtotal_sum + v_subtotal;
        v_tax_sum := v_tax_sum + v_tax;
        v_total_sum := v_total_sum + v_total;

        v_lines := v_lines || jsonb_build_array(jsonb_build_object(
            'sale_item_id', v_line.id,
            'variant_id', v_line.variant_id,
            'quantity', v_qty,
            'restock_condition', v_condition,
            'unit_price_minor', v_line.unit_price_minor,
            'refund_subtotal_minor', v_subtotal,
            'refund_tax_minor', v_tax,
            'refund_total_minor', v_total,
            'tax_category_snapshot', v_line.tax_category_snapshot,
            'tax_rate_snapshot', v_line.tax_rate_snapshot));
    END LOOP;

    v_result := jsonb_build_object(
        'sale_id', v_sale.id,
        'sale_number', v_sale.sale_number,
        'location_id', v_sale.location_id,
        'currency_code', v_sale.currency_code,
        'sale_items', v_sale_items,
        'lines', v_lines,
        'payment_methods', (SELECT coalesce(jsonb_agg(DISTINCT payment_method), '[]'::jsonb) FROM public.sale_payments WHERE sale_id = v_sale.id),
        'refund_subtotal_minor', v_subtotal_sum,
        'refund_tax_minor', v_tax_sum,
        'refund_total_minor', v_total_sum);

    RETURN v_result || jsonb_build_object('quote_token', md5(v_result::text));
END;
$func$;

ALTER FUNCTION public.quote_sale_return(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.quote_sale_return(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.quote_sale_return(jsonb) TO authenticated, service_role;
