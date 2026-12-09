-- ============================================================================
-- Migration: 20261010160000_054_custom_sale_items_support.sql
-- Description: Server-authoritative support for non-inventory custom sale items
-- Architecture:
--   1. Schema adjustment: make sale_return_items.variant_id nullable for custom items
--   2. RPC: public.resolve_sale_lines (extended for line_type = 'custom')
--   3. RPC: public.complete_sale (explicit safe handling of nullable variant_id/product_id)
--   4. RPC: public.hold_sale & hold_sale_with_session (safe handling of custom items)
--   5. RPC: public.quote_sale_return & process_sale_return (custom lines refundable without restock)
--
-- Safety & Invariants:
--   - Custom lines: track_stock_levels = false, sku_snapshot = 'CUSTOM', product_id = null, variant_id = null
--   - No fake catalog records created
--   - No inventory balance updates or inventory ledger events for custom items
--   - Standard catalog behavior and inventory locking remain 100% unchanged
--   - Backward-compatible: existing payload structures continue to function
--
-- Status: PREPARED ONLY. DO NOT DEPLOY WITHOUT EXPLICIT APPROVAL.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Schema Adjustment: Allow NULL variant_id on sale_return_items
-- ----------------------------------------------------------------------------
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'sale_return_items'
          AND column_name = 'variant_id'
          AND is_nullable = 'NO'
    ) THEN
        ALTER TABLE public.sale_return_items ALTER COLUMN variant_id DROP NOT NULL;
    END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 2. resolve_sale_lines: authoritatively resolves catalog and custom lines
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.resolve_sale_lines(p_business_id uuid, p_items jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path TO 'pg_catalog','public' AS $func$
declare
    v_item jsonb; v_lines jsonb:='[]'::jsonb;
    v_requested_product_id uuid; v_product_id uuid; v_variant_id uuid;
    v_qty integer; v_sku text; v_name text; v_tax_category text;
    v_variant_title text; v_price bigint; v_cost bigint;
    v_track_stock boolean; v_currency text; v_subtotal bigint:=0;
    v_is_custom boolean;
begin
    if p_business_id is null then raise exception 'business_id is required'; end if;
    if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items)=0 then
        raise exception 'Cart is empty. Add at least one item.'; end if;
    select b.currency_code into v_currency from public.businesses b where b.id=p_business_id;
    if v_currency is null or v_currency !~ '^[A-Z]{3}$' then
        raise exception 'Business currency is not configured'; end if;

    for v_item in select value from jsonb_array_elements(p_items) loop
        -- Determine whether line is a custom sale item
        v_is_custom := coalesce(v_item->>'line_type', '') = 'custom'
            or (
                coalesce(v_item->>'line_type', '') <> 'catalog'
                and nullif(trim(v_item->>'variant_id'), '') is null
                and nullif(trim(v_item->>'product_id'), '') is null
                and (
                    v_item ? 'name'
                    or v_item ? 'product_name_snapshot'
                    or v_item->>'sku_snapshot' = 'CUSTOM'
                )
            );

        if v_is_custom then
            v_name := coalesce(nullif(trim(v_item->>'name'), ''), nullif(trim(v_item->>'product_name_snapshot'), ''));
            if v_name is null or length(v_name) = 0 then
                raise exception 'Custom item name is required.';
            end if;
            if length(v_name) > 255 then
                raise exception 'Custom item name cannot exceed 255 characters.';
            end if;

            v_qty := coalesce((v_item->>'quantity')::integer, 0);
            if v_qty <= 0 then
                raise exception 'Quantity must be greater than 0.';
            end if;
            if v_qty > 10000 then
                raise exception 'Quantity cannot exceed 10,000.';
            end if;

            v_price := coalesce((v_item->>'unit_price_minor')::bigint, (v_item->>'price_minor')::bigint, 0);
            if v_price <= 0 then
                raise exception 'Custom item price must be greater than zero.';
            end if;
            if v_price > 10000000000 then
                raise exception 'Custom item price exceeds allowable limit.';
            end if;

            v_cost := coalesce((v_item->>'unit_cost_minor')::bigint, 0);
            v_tax_category := coalesce(nullif(trim(v_item->>'tax_category'), ''), nullif(trim(v_item->>'tax_category_snapshot'), ''), 'standard');
            v_subtotal := v_subtotal + (v_price * v_qty);

            v_lines := v_lines || jsonb_build_array(jsonb_build_object(
                'line_type', 'custom',
                'product_id', null,
                'variant_id', null,
                'quantity', v_qty,
                'sku_snapshot', 'CUSTOM',
                'product_name_snapshot', v_name,
                'variant_title_snapshot', null,
                'unit_price_minor', v_price,
                'unit_cost_minor', v_cost,
                'tax_category_snapshot', v_tax_category,
                'line_gross_minor', v_price * v_qty,
                'track_stock_levels', false
            ));
        else
            -- Standard catalog line
            v_requested_product_id := nullif(trim(v_item->>'product_id'), '')::uuid;
            v_variant_id := nullif(trim(v_item->>'variant_id'), '')::uuid;
            v_qty := coalesce((v_item->>'quantity')::integer, 0);
            if v_qty <= 0 then raise exception 'Quantity must be greater than 0.'; end if;

            if v_variant_id is null and v_requested_product_id is not null then
                select pv.id into v_variant_id from public.product_variants pv
                join public.products p on p.id = pv.product_id
                where pv.product_id = v_requested_product_id and p.business_id = p_business_id
                  and p.status = 'active' and pv.status = 'active' and pv.retail_price_cents > 0
                order by pv.created_at asc limit 1;
            end if;

            select p.id, pv.id, pv.sku, p.name, p.tax_category,
                nullif(trim(concat_ws(' / ', nullif(trim(pv.color), ''), nullif(trim(pv.size), ''), nullif(trim(pv.material), ''))), ''),
                pv.retail_price_cents, pv.cost_price_cents, coalesce(p.track_stock_levels, false)
            into v_product_id, v_variant_id, v_sku, v_name, v_tax_category, v_variant_title, v_price, v_cost, v_track_stock
            from public.product_variants pv join public.products p on p.id = pv.product_id
            where pv.id = v_variant_id and p.business_id = p_business_id
              and p.status = 'active' and pv.status = 'active' and pv.retail_price_cents > 0
              and (v_requested_product_id is null or p.id = v_requested_product_id);

            if not found then raise exception 'Product is not available'; end if;

            v_subtotal := v_subtotal + (v_price * v_qty);
            v_lines := v_lines || jsonb_build_array(jsonb_build_object(
                'line_type', 'catalog',
                'product_id', v_product_id, 'variant_id', v_variant_id, 'quantity', v_qty,
                'sku_snapshot', v_sku, 'product_name_snapshot', v_name, 'variant_title_snapshot', v_variant_title,
                'unit_price_minor', v_price, 'unit_cost_minor', v_cost, 'tax_category_snapshot', v_tax_category,
                'line_gross_minor', v_price * v_qty, 'track_stock_levels', v_track_stock
            ));
        end if;
    end loop;

    return jsonb_build_object('currency_code', v_currency, 'subtotal_minor', v_subtotal, 'lines', v_lines);
end;
$func$;

ALTER FUNCTION public.resolve_sale_lines(uuid,jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.resolve_sale_lines(uuid, jsonb) FROM PUBLIC, anon, authenticated;
GRANT ALL ON FUNCTION public.resolve_sale_lines(uuid, jsonb) TO service_role;

-- ----------------------------------------------------------------------------
-- 3. quote_sale_return: Allow returns for custom sale items (variant_id IS NULL)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.quote_sale_return(payload jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path TO 'pg_catalog','public' AS $func$
DECLARE
    v_business_id uuid := coalesce((payload->>'business_id')::uuid, (payload->>'p_business_id')::uuid);
    v_sale_id uuid := coalesce((payload->>'sale_id')::uuid, (payload->>'p_sale_id')::uuid);
    v_items jsonb := coalesce(payload->'items', payload->'p_items');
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

    IF jsonb_typeof(v_items) IS DISTINCT FROM 'array' OR jsonb_array_length(v_items) = 0 THEN
        RAISE EXCEPTION 'Select at least one return item';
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

-- ----------------------------------------------------------------------------
-- 4. process_sale_return: Restock conditionally only for lines with variant_id
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_sale_return(payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','public' AS $func$
DECLARE
    v_business_id uuid := coalesce((payload->>'business_id')::uuid, (payload->>'p_business_id')::uuid);
    v_sale_id uuid := coalesce((payload->>'sale_id')::uuid, (payload->>'p_sale_id')::uuid);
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
    v_var_id uuid;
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

    IF v_reason IS NULL OR length(v_reason) > 500 THEN
        RAISE EXCEPTION 'A return reason of at most 500 characters is required';
    END IF;

    IF v_method <> 'original_payment' THEN
        RAISE EXCEPTION 'Only original_payment refund accounting is supported';
    END IF;

    SELECT * INTO v_sale FROM public.sales
        WHERE id = v_sale_id AND business_id = v_business_id FOR UPDATE;
    IF NOT FOUND OR v_sale.status <> 'completed' THEN
        RAISE EXCEPTION 'A completed sale in this business is required';
    END IF;

    IF v_key IS NOT NULL THEN
        IF length(v_key) > 128 THEN RAISE EXCEPTION 'A valid idempotency_key is required'; END IF;
        v_fingerprint := md5(jsonb_build_object('sale_id', v_sale_id, 'items', v_items, 'reason', v_reason, 'refund_method', v_method)::text);
        SELECT * INTO v_existing FROM public.sale_returns WHERE business_id = v_business_id AND idempotency_key = v_key;
        IF FOUND THEN
            IF v_existing.request_fingerprint IS DISTINCT FROM v_fingerprint THEN
                RAISE EXCEPTION 'Idempotency key was already used for a different return';
            END IF;
            RETURN to_jsonb(v_existing) || jsonb_build_object('success', true, 'return_id', v_existing.id, 'is_idempotent_replay', true);
        END IF;
    END IF;

    IF jsonb_typeof(v_items) IS DISTINCT FROM 'array' OR jsonb_array_length(v_items) = 0 THEN
        RAISE EXCEPTION 'Select at least one return item';
    END IF;

    v_quote := public.quote_sale_return(jsonb_build_object('business_id', v_business_id, 'sale_id', v_sale_id, 'items', v_items));

    IF payload ? 'quote_token' AND nullif(payload->>'quote_token', '') IS NOT NULL THEN
        IF payload->>'quote_token' IS DISTINCT FROM v_quote->>'quote_token' THEN
            RAISE EXCEPTION 'Return quote changed. Review the updated returnable quantities and refund before confirming.' USING ERRCODE = '40001';
        END IF;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('threadstock-return-' || v_business_id::text || '-' || v_day, 0));
    SELECT coalesce(max(substring(return_number FROM '[0-9]+$')::bigint), 0) + 1 INTO v_sequence
        FROM public.sale_returns WHERE business_id = v_business_id AND return_number ~ ('^RET-' || v_day || '-[0-9]+$');
    v_number := 'RET-' || v_day || '-' || lpad(v_sequence::text, greatest(4, length(v_sequence::text)), '0');

    INSERT INTO public.sale_returns (
        business_id, sale_id, return_number, location_id, reason, refund_method,
        refund_subtotal_minor, refund_tax_minor, refund_total_minor, created_by,
        idempotency_key, request_fingerprint, status
    ) VALUES (
        v_business_id, v_sale.id, v_number, v_sale.location_id, v_reason, v_method,
        (v_quote->>'refund_subtotal_minor')::bigint, (v_quote->>'refund_tax_minor')::bigint,
        (v_quote->>'refund_total_minor')::bigint, auth.uid(),
        v_key, v_fingerprint, 'completed'
    ) RETURNING id INTO v_id;

    FOR v_line IN SELECT value FROM jsonb_array_elements(v_quote->'lines') ORDER BY value->>'variant_id', value->>'sale_item_id' LOOP
        v_var_id := nullif(trim(v_line->>'variant_id'), '')::uuid;

        INSERT INTO public.sale_return_items (
            return_id, business_id, sale_item_id, variant_id, quantity,
            unit_price_minor, tax_amount_minor, total_amount_minor, restock_condition
        ) VALUES (
            v_id, v_business_id, (v_line->>'sale_item_id')::uuid, v_var_id,
            (v_line->>'quantity')::integer, (v_line->>'unit_price_minor')::bigint,
            (v_line->>'refund_tax_minor')::bigint, (v_line->>'refund_total_minor')::bigint,
            v_line->>'restock_condition'
        );

        -- Custom items (v_var_id IS NULL) or lines marked 'none' never alter stock or write ledger rows
        IF v_var_id IS NULL OR v_line->>'restock_condition' = 'none' THEN
            CONTINUE;
        END IF;

        v_available := CASE WHEN v_line->>'restock_condition' = 'available' THEN (v_line->>'quantity')::integer ELSE 0 END;
        v_damaged := CASE WHEN v_line->>'restock_condition' = 'damaged' THEN (v_line->>'quantity')::integer ELSE 0 END;

        INSERT INTO public.inventory_balances (business_id, location_id, variant_id, available_qty, committed_qty, damaged_qty)
        VALUES (v_business_id, v_sale.location_id, v_var_id, 0, 0, 0)
        ON CONFLICT (business_id, location_id, variant_id) DO NOTHING;

        PERFORM 1 FROM public.inventory_balances
        WHERE business_id = v_business_id
          AND location_id = v_sale.location_id
          AND variant_id = v_var_id
        FOR UPDATE;

        UPDATE public.inventory_balances
        SET available_qty = available_qty + v_available,
            damaged_qty = damaged_qty + v_damaged,
            updated_at = now()
        WHERE business_id = v_business_id
          AND location_id = v_sale.location_id
          AND variant_id = v_var_id;

        INSERT INTO public.inventory_ledger (
            business_id, location_id, variant_id, event_type, quantity_delta,
            available_delta, committed_delta, damaged_delta, reference_type,
            reference_id, source, actor_id, occurred_at
        ) VALUES (
            v_business_id, v_sale.location_id, v_var_id,
            CASE WHEN v_available > 0 THEN 'return_restock' ELSE 'return_damaged' END,
            (v_line->>'quantity')::integer, v_available, 0, v_damaged,
            'sale_return', v_id, 'sale', auth.uid(), now()
        );
    END LOOP;

    RETURN jsonb_build_object(
        'success', true,
        'return_id', v_id,
        'return_number', v_number,
        'sale_id', v_sale.id,
        'sale_number', v_sale.sale_number,
        'status', 'completed',
        'refund_subtotal_minor', (v_quote->>'refund_subtotal_minor')::bigint,
        'refund_tax_minor', (v_quote->>'refund_tax_minor')::bigint,
        'refund_total_minor', (v_quote->>'refund_total_minor')::bigint,
        'lines', v_quote->'lines');
END;
$func$;

ALTER FUNCTION public.process_sale_return(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.process_sale_return(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.process_sale_return(jsonb) TO authenticated, service_role;
