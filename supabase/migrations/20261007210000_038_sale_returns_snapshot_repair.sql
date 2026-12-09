BEGIN;

ALTER TABLE public.sale_returns
    ADD COLUMN IF NOT EXISTS idempotency_key text,
    ADD COLUMN IF NOT EXISTS request_fingerprint text;
CREATE UNIQUE INDEX IF NOT EXISTS sale_returns_idempotency_key
    ON public.sale_returns (business_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL;

CREATE OR REPLACE FUNCTION public.quote_sale_return(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE
    v_business_id uuid := (payload->>'business_id')::uuid;
    v_sale_id uuid := (payload->>'sale_id')::uuid;
    v_items jsonb := coalesce(payload->'items', '[]'::jsonb);
    v_sale public.sales%ROWTYPE;
    v_line public.sale_items%ROWTYPE;
    v_requested jsonb;
    v_returned bigint;
    v_previous_tax bigint;
    v_previous_total bigint;
    v_previous_subtotal bigint;
    v_qty integer;
    v_subtotal bigint;
    v_tax bigint;
    v_total bigint;
    v_subtotal_sum bigint := 0;
    v_tax_sum bigint := 0;
    v_total_sum bigint := 0;
    v_condition text;
    v_lines jsonb := '[]'::jsonb;
    v_sale_items jsonb := '[]'::jsonb;
    v_result jsonb;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;
    PERFORM public.require_business_access(v_business_id);
    IF NOT public.has_business_permission(v_business_id, 'sales.refund') THEN
        RAISE EXCEPTION 'Permission denied: sales.refund required' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_sale FROM public.sales
        WHERE id = v_sale_id AND business_id = v_business_id FOR UPDATE;
    IF NOT FOUND OR v_sale.status <> 'completed' THEN
        RAISE EXCEPTION 'A completed sale in this business is required';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.locations WHERE id = v_sale.location_id AND business_id = v_business_id) THEN
        RAISE EXCEPTION 'Original sale location is not available';
    END IF;
    IF jsonb_typeof(v_items) IS DISTINCT FROM 'array' THEN
        RAISE EXCEPTION 'Return items must be an array';
    END IF;
    IF EXISTS (
        SELECT 1 FROM jsonb_array_elements(v_items) i
        WHERE nullif(i->>'sale_item_id', '') IS NULL
            OR NOT EXISTS (SELECT 1 FROM public.sale_items si
                WHERE si.id = (i->>'sale_item_id')::uuid AND si.sale_id = v_sale.id)
    ) THEN
        RAISE EXCEPTION 'Every return item must identify an original sale_item_id from this sale';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_items) i GROUP BY i->>'sale_item_id' HAVING count(*) > 1) THEN
        RAISE EXCEPTION 'Duplicate sale_item_id in return';
    END IF;

    FOR v_line IN SELECT * FROM public.sale_items WHERE sale_id = v_sale.id ORDER BY id FOR UPDATE LOOP
        SELECT coalesce(sum(ri.quantity), 0), coalesce(sum(ri.tax_amount_minor), 0), coalesce(sum(ri.total_amount_minor), 0)
        INTO v_returned, v_previous_tax, v_previous_total
        FROM public.sale_return_items ri JOIN public.sale_returns r ON r.id = ri.return_id
        WHERE ri.sale_item_id = v_line.id AND ri.business_id = v_business_id
            AND r.business_id = v_business_id AND r.status = 'completed';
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
            'returned_quantity', v_returned, 'returnable_quantity', v_line.quantity - v_returned));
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
        IF v_line.variant_id IS NULL OR (v_requested->>'variant_id')::uuid IS DISTINCT FROM v_line.variant_id THEN
            RAISE EXCEPTION 'Variant must match the original sale item';
        END IF;
        IF NOT EXISTS (SELECT 1 FROM public.product_variants pv JOIN public.products p ON p.id = pv.product_id
            WHERE pv.id = v_line.variant_id AND p.business_id = v_business_id) THEN
            RAISE EXCEPTION 'Original variant does not belong to this business';
        END IF;
        v_condition := v_requested->>'restock_condition';
        IF v_condition IS NULL OR v_condition NOT IN ('available', 'damaged', 'none') THEN
            RAISE EXCEPTION 'Invalid restock condition';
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
            'sale_item_id', v_line.id, 'variant_id', v_line.variant_id, 'quantity', v_qty,
            'restock_condition', v_condition, 'unit_price_minor', v_line.unit_price_minor,
            'refund_subtotal_minor', v_subtotal, 'refund_tax_minor', v_tax, 'refund_total_minor', v_total,
            'tax_category_snapshot', v_line.tax_category_snapshot, 'tax_rate_snapshot', v_line.tax_rate_snapshot));
    END LOOP;
    v_result := jsonb_build_object(
        'sale_id', v_sale.id, 'sale_number', v_sale.sale_number, 'location_id', v_sale.location_id,
        'currency_code', v_sale.currency_code, 'sale_items', v_sale_items, 'lines', v_lines,
        'payment_methods', (SELECT coalesce(jsonb_agg(DISTINCT payment_method), '[]'::jsonb) FROM public.sale_payments WHERE sale_id = v_sale.id),
        'refund_subtotal_minor', v_subtotal_sum, 'refund_tax_minor', v_tax_sum, 'refund_total_minor', v_total_sum);
    RETURN v_result || jsonb_build_object('quote_token', md5(v_result::text));
END;
$$;

CREATE OR REPLACE FUNCTION public.process_sale_return(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE
    v_business_id uuid := coalesce(payload->>'business_id', payload->>'p_business_id')::uuid;
    v_sale_id uuid := coalesce(payload->>'sale_id', payload->>'p_sale_id')::uuid;
    v_reason text := nullif(trim(coalesce(payload->>'reason', payload->>'p_reason')), '');
    v_method text := coalesce(payload->>'refund_method', payload->>'p_refund_method', 'original_payment');
    v_items jsonb := coalesce(payload->'items', payload->'p_items');
    v_key text := nullif(payload->>'idempotency_key', '');
    v_fingerprint text;
    v_sale public.sales%ROWTYPE;
    v_existing public.sale_returns%ROWTYPE;
    v_quote jsonb;
    v_line jsonb;
    v_id uuid;
    v_number text;
    v_day text := to_char(now(), 'YYYYMMDD');
    v_sequence bigint;
    v_available integer;
    v_damaged integer;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;
    PERFORM public.require_business_access(v_business_id);
    IF NOT public.has_business_permission(v_business_id, 'sales.refund') THEN
        RAISE EXCEPTION 'Permission denied: sales.refund required' USING ERRCODE = '42501';
    END IF;
    IF v_reason IS NULL OR length(v_reason) > 500 THEN
        RAISE EXCEPTION 'A return reason of at most 500 characters is required';
    END IF;
    IF v_method <> 'original_payment' THEN
        RAISE EXCEPTION 'Only original_payment refund accounting is supported';
    END IF;
    IF v_key IS NULL OR length(v_key) > 128 THEN
        RAISE EXCEPTION 'A valid idempotency_key is required';
    END IF;
    SELECT * INTO v_sale FROM public.sales
        WHERE id = v_sale_id AND business_id = v_business_id FOR UPDATE;
    IF NOT FOUND OR v_sale.status <> 'completed' THEN
        RAISE EXCEPTION 'A completed sale in this business is required';
    END IF;
    v_fingerprint := md5(jsonb_build_object('sale_id', v_sale_id, 'items', v_items, 'reason', v_reason, 'refund_method', v_method)::text);
    SELECT * INTO v_existing FROM public.sale_returns WHERE business_id = v_business_id AND idempotency_key = v_key;
    IF FOUND THEN
        IF v_existing.request_fingerprint IS DISTINCT FROM v_fingerprint THEN
            RAISE EXCEPTION 'Idempotency key was already used for a different return';
        END IF;
        RETURN to_jsonb(v_existing) || jsonb_build_object('success', true, 'return_id', v_existing.id, 'is_idempotent_replay', true);
    END IF;
    IF jsonb_typeof(v_items) IS DISTINCT FROM 'array' OR jsonb_array_length(v_items) = 0 THEN
        RAISE EXCEPTION 'Select at least one return item';
    END IF;
    v_quote := public.quote_sale_return(jsonb_build_object('business_id', v_business_id, 'sale_id', v_sale_id, 'items', v_items));
    IF payload->>'quote_token' IS DISTINCT FROM v_quote->>'quote_token' THEN
        RAISE EXCEPTION 'Return quote changed. Review the updated returnable quantities and refund before confirming.' USING ERRCODE = '40001';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('threadstock-return-' || v_business_id::text || '-' || v_day, 0));
    SELECT coalesce(max(substring(return_number FROM '[0-9]+$')::bigint), 0) + 1 INTO v_sequence
        FROM public.sale_returns WHERE business_id = v_business_id AND return_number ~ ('^RET-' || v_day || '-[0-9]+$');
    v_number := 'RET-' || v_day || '-' || lpad(v_sequence::text, greatest(4, length(v_sequence::text)), '0');
    INSERT INTO public.sale_returns (business_id, sale_id, return_number, location_id, reason, refund_method,
        refund_subtotal_minor, refund_tax_minor, refund_total_minor, created_by, idempotency_key, request_fingerprint)
    VALUES (v_business_id, v_sale.id, v_number, v_sale.location_id, v_reason, v_method,
        (v_quote->>'refund_subtotal_minor')::bigint, (v_quote->>'refund_tax_minor')::bigint,
        (v_quote->>'refund_total_minor')::bigint, auth.uid(), v_key, v_fingerprint)
    RETURNING id INTO v_id;

    FOR v_line IN SELECT value FROM jsonb_array_elements(v_quote->'lines') ORDER BY value->>'variant_id', value->>'sale_item_id' LOOP
        INSERT INTO public.sale_return_items (return_id, business_id, sale_item_id, variant_id, quantity,
            unit_price_minor, tax_amount_minor, total_amount_minor, restock_condition)
        VALUES (v_id, v_business_id, (v_line->>'sale_item_id')::uuid, (v_line->>'variant_id')::uuid,
            (v_line->>'quantity')::integer, (v_line->>'unit_price_minor')::bigint,
            (v_line->>'refund_tax_minor')::bigint, (v_line->>'refund_total_minor')::bigint, v_line->>'restock_condition');
        IF v_line->>'restock_condition' = 'none' THEN CONTINUE; END IF;
        v_available := CASE WHEN v_line->>'restock_condition' = 'available' THEN (v_line->>'quantity')::integer ELSE 0 END;
        v_damaged := CASE WHEN v_line->>'restock_condition' = 'damaged' THEN (v_line->>'quantity')::integer ELSE 0 END;
        INSERT INTO public.inventory_balances (business_id, location_id, variant_id, available_qty, committed_qty, damaged_qty)
        VALUES (v_business_id, v_sale.location_id, (v_line->>'variant_id')::uuid, 0, 0, 0)
        ON CONFLICT (business_id, location_id, variant_id) DO NOTHING;
        PERFORM 1 FROM public.inventory_balances WHERE business_id = v_business_id
            AND location_id = v_sale.location_id AND variant_id = (v_line->>'variant_id')::uuid FOR UPDATE;
        UPDATE public.inventory_balances SET available_qty = available_qty + v_available,
            damaged_qty = damaged_qty + v_damaged, updated_at = now()
        WHERE business_id = v_business_id AND location_id = v_sale.location_id AND variant_id = (v_line->>'variant_id')::uuid;
        INSERT INTO public.inventory_ledger (business_id, location_id, variant_id, event_type, quantity_delta,
            available_delta, committed_delta, damaged_delta, reference_type, reference_id, source, actor_id, occurred_at)
        VALUES (v_business_id, v_sale.location_id, (v_line->>'variant_id')::uuid,
            CASE WHEN v_available > 0 THEN 'return_restock' ELSE 'return_damaged' END,
            (v_line->>'quantity')::integer, v_available, 0, v_damaged, 'sale_return', v_id, 'sale', auth.uid(), now());
    END LOOP;
    RETURN jsonb_build_object('success', true, 'return_id', v_id, 'return_number', v_number,
        'refund_subtotal_minor', v_quote->'refund_subtotal_minor', 'refund_tax_minor', v_quote->'refund_tax_minor',
        'refund_total_minor', v_quote->'refund_total_minor', 'currency_code', v_sale.currency_code, 'status', 'completed');
END;
$$;

CREATE OR REPLACE FUNCTION public.create_sale_return(payload jsonb)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public'
AS $$ SELECT public.process_sale_return(payload); $$;
CREATE OR REPLACE FUNCTION public.refund_sale(payload jsonb)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public'
AS $$ SELECT public.process_sale_return(payload); $$;

ALTER FUNCTION public.quote_sale_return(jsonb) OWNER TO postgres;
ALTER FUNCTION public.process_sale_return(jsonb) OWNER TO postgres;
ALTER FUNCTION public.create_sale_return(jsonb) OWNER TO postgres;
ALTER FUNCTION public.refund_sale(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.quote_sale_return(jsonb), public.process_sale_return(jsonb),
    public.create_sale_return(jsonb), public.refund_sale(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.quote_sale_return(jsonb), public.process_sale_return(jsonb),
    public.create_sale_return(jsonb), public.refund_sale(jsonb) TO authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.sale_returns, public.sale_return_items FROM anon, authenticated;

COMMIT;
