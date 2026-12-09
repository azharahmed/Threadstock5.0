-- ============================================================================
-- Migration: 030_sales_schema_numbering_repair
--
-- Authoritative repair of sales schema dependencies, numbering, and stock integrity.
-- Comprehensive synthesis of Sales Integrity Issues 1–5:
-- 1. Eliminates ghost column references (sequence_number, held_by_name,
--    customer_name, customer_phone) from live sales RPCs.
-- 2. Restores normalized joins:
--    - sales.customer_id -> customers.id (and customers.business_id = sales.business_id)
--    - sales.held_by     -> profiles.id
--    - sales.location_id -> locations.id (and locations.business_id = sales.business_id)
-- 3. Establishes transactional sales numbering under transactional advisory lock:
--    - Format: TS-YYYY-NNNNNN
--    - Scope: business + calendar year
--    - Advisory lock: hashtext('threadstock-sale-' || business_id || '-' || YYYY)
--    - Sequence calculation: MAX suffix from existing sales + 1, with collision loop
-- 4. Ensures zero references to obsolete 'stock_movements' table (uses inventory_ledger).
-- 5. Fixes record null check on idempotency replay (TS-15).
-- 6. Enforces explicit location (removes oldest-location fallback).
-- 7. Carries products.track_stock_levels through server resolution:
--    - Untracked products (track_stock_levels = false): sellable without balance or ledger.
--    - Tracked products (track_stock_levels = true): strictly require available stock at exact location.
--    - Deterministic locking order (ORDER BY ib.variant_id FOR UPDATE).
--    - Duplicate variant aggregation before check and lock.
--    - Defensive guarded balance decrement with actionable domain error message.
-- 8. Adds schema invariant validation asserting required columns/tables exist,
--    ghost columns are absent from public.sales, and repaired function bodies
--    contain no ghost column or obsolete table references.
-- ============================================================================

BEGIN;

-- ----------------------------------------------------------------------------
-- Preflight: Validate necessary foundation columns exist
-- ----------------------------------------------------------------------------
DO $$
declare
    v_col boolean;
begin
    select exists(select 1 from information_schema.columns
        where table_schema='public' and table_name='products' and column_name='track_stock_levels')
    into v_col;
    if not v_col then raise exception 'INVARIANT: products.track_stock_levels missing'; end if;

    select exists(select 1 from information_schema.columns
        where table_schema='public' and table_name='inventory_ledger' and column_name='available_delta')
    into v_col;
    if not v_col then raise exception 'INVARIANT: inventory_ledger.available_delta missing'; end if;

    select exists(select 1 from information_schema.columns
        where table_schema='public' and table_name='inventory_ledger' and column_name='actor_id')
    into v_col;
    if not v_col then raise exception 'INVARIANT: inventory_ledger.actor_id missing'; end if;
end;
$$;

-- ----------------------------------------------------------------------------
-- 1. resolve_sale_lines: authoritatively resolves track_stock_levels per line
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.resolve_sale_lines(p_business_id uuid, p_items jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path TO 'pg_catalog','public' AS $func$
declare
    v_item jsonb; v_lines jsonb:='[]'::jsonb;
    v_requested_product_id uuid; v_product_id uuid; v_variant_id uuid;
    v_qty integer; v_sku text; v_name text; v_tax_category text;
    v_variant_title text; v_price bigint; v_cost bigint;
    v_track_stock boolean; v_currency text; v_subtotal bigint:=0;
begin
    if p_business_id is null then raise exception 'business_id is required'; end if;
    if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items)=0 then
        raise exception 'Cart is empty. Add at least one item.'; end if;
    select b.currency_code into v_currency from public.businesses b where b.id=p_business_id;
    if v_currency is null or v_currency !~ '^[A-Z]{3}$' then
        raise exception 'Business currency is not configured'; end if;
    for v_item in select value from jsonb_array_elements(p_items) loop
        v_requested_product_id:=nullif(v_item->>'product_id','')::uuid;
        v_variant_id:=nullif(v_item->>'variant_id','')::uuid;
        v_qty:=coalesce((v_item->>'quantity')::integer,0);
        if v_qty<=0 then raise exception 'Quantity must be greater than 0.'; end if;
        if v_variant_id is null and v_requested_product_id is not null then
            select pv.id into v_variant_id from public.product_variants pv
            join public.products p on p.id=pv.product_id
            where pv.product_id=v_requested_product_id and p.business_id=p_business_id
              and p.status='active' and pv.status='active' and pv.retail_price_cents>0
            order by pv.created_at asc limit 1; end if;
        select p.id,pv.id,pv.sku,p.name,p.tax_category,
            nullif(trim(concat_ws(' / ',nullif(trim(pv.color),''),nullif(trim(pv.size),''),nullif(trim(pv.material),''))),'' ),
            pv.retail_price_cents,pv.cost_price_cents,coalesce(p.track_stock_levels,false)
        into v_product_id,v_variant_id,v_sku,v_name,v_tax_category,v_variant_title,v_price,v_cost,v_track_stock
        from public.product_variants pv join public.products p on p.id=pv.product_id
        where pv.id=v_variant_id and p.business_id=p_business_id
          and p.status='active' and pv.status='active' and pv.retail_price_cents>0
          and (v_requested_product_id is null or p.id=v_requested_product_id);
        if not found then raise exception 'Product is not available'; end if;
        v_subtotal:=v_subtotal+(v_price*v_qty);
        v_lines:=v_lines||jsonb_build_array(jsonb_build_object(
            'product_id',v_product_id,'variant_id',v_variant_id,'quantity',v_qty,
            'sku_snapshot',v_sku,'product_name_snapshot',v_name,'variant_title_snapshot',v_variant_title,
            'unit_price_minor',v_price,'unit_cost_minor',v_cost,'tax_category_snapshot',v_tax_category,
            'line_gross_minor',v_price*v_qty,'track_stock_levels',v_track_stock));
    end loop;
    return jsonb_build_object('currency_code',v_currency,'subtotal_minor',v_subtotal,'lines',v_lines);
end;
$func$;
ALTER FUNCTION public.resolve_sale_lines(uuid,jsonb) OWNER TO postgres;

-- ----------------------------------------------------------------------------
-- 2. resolve_sale_taxes: passes track_stock_levels through to output lines
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.resolve_sale_taxes(
    p_business_id uuid, p_lines jsonb, p_discounts jsonb, p_at_time timestamptz DEFAULT now())
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path TO 'pg_catalog','public' AS $func$
declare
    v_line jsonb; v_line_index integer:=0;
    v_line_gross bigint; v_item_disc bigint; v_taxable_amount bigint;
    v_tax_category text; v_rate_rec record; v_line_tax bigint; v_line_total bigint;
    v_total_tax bigint:=0; v_out_lines jsonb:='[]'::jsonb; v_is_registered boolean:=false;
begin
    if p_lines is null or jsonb_typeof(p_lines)<>'array' then
        return jsonb_build_object('tax_minor',0,'gst_registered',false,'lines','[]'::jsonb); end if;
    for v_line in select value from jsonb_array_elements(p_lines) loop
        v_line_index:=v_line_index+1;
        v_line_gross:=coalesce((v_line->>'line_gross_minor')::bigint,0);
        v_item_disc:=coalesce((p_discounts->>(v_line_index-1))::bigint,0);
        v_taxable_amount:=greatest(0,v_line_gross-v_item_disc);
        v_tax_category:=coalesce(v_line->>'tax_category_snapshot','standard');
        select * into v_rate_rec from public.resolve_product_tax_rate(p_business_id,v_tax_category,p_at_time);
        v_is_registered:=v_rate_rec.is_registered;
        if v_rate_rec.tax_rate>0 and v_taxable_amount>0 then
            v_line_tax:=round((v_taxable_amount::numeric*v_rate_rec.tax_rate)/100.0)::bigint;
        else v_line_tax:=0; end if;
        v_line_total:=v_taxable_amount+v_line_tax;
        v_total_tax:=v_total_tax+v_line_tax;
        v_out_lines:=v_out_lines||jsonb_build_array(jsonb_build_object(
            'product_id',v_line->>'product_id','variant_id',v_line->>'variant_id',
            'sku_snapshot',v_line->>'sku_snapshot',
            'product_name_snapshot',v_line->>'product_name_snapshot',
            'variant_title_snapshot',v_line->>'variant_title_snapshot',
            'quantity',(v_line->>'quantity')::integer,
            'unit_price_minor',(v_line->>'unit_price_minor')::bigint,
            'unit_cost_minor',(v_line->>'unit_cost_minor')::bigint,
            'discount_minor',v_item_disc,'taxable_amount_minor',v_taxable_amount,
            'tax_minor',v_line_tax,'tax_rate_snapshot',v_rate_rec.tax_rate,
            'tax_category_snapshot',v_tax_category,'tax_name_snapshot',v_rate_rec.tax_name,
            'line_total_minor',v_line_total,
            'track_stock_levels',coalesce((v_line->>'track_stock_levels')::boolean,false)));
    end loop;
    return jsonb_build_object('tax_minor',v_total_tax,'gst_registered',v_is_registered,'lines',v_out_lines);
end;
$func$;
ALTER FUNCTION public.resolve_sale_taxes(uuid,jsonb,jsonb,timestamptz) OWNER TO postgres;

-- ----------------------------------------------------------------------------
-- 3. complete_sale: Server-authoritative sale completion with safe numbering & stock integrity
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.complete_sale("payload" jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','public' AS $func$
declare
    v_business_id       uuid      :=(payload->>'business_id')::uuid;
    v_location_id       uuid      :=nullif(payload->>'location_id','')::uuid;
    v_customer_id       uuid      :=nullif(payload->>'customer_id','')::uuid;
    v_requested_sale_id uuid      :=nullif(payload->>'sale_id','')::uuid;
    v_idempotency_key   text      :=nullif(trim(payload->>'idempotency_key'),'');
    v_note              text      :=nullif(trim(payload->>'note'),'');
    v_discount_type     text      :=coalesce(nullif(payload->>'discount_type',''),'none');
    v_discount_rate     numeric   :=coalesce((payload->>'discount_rate')::numeric,0);
    v_flat_minor        bigint    :=coalesce((payload->>'discount_minor')::bigint,0);
    v_items             jsonb     :=case when payload->'items' is null or jsonb_typeof(payload->'items')<>'array' then '[]'::jsonb else payload->'items' end;
    v_payments          jsonb     :=case when payload->'payments' is null or jsonb_typeof(payload->'payments')<>'array' then '[]'::jsonb else payload->'payments' end;
    v_resolved jsonb; v_lines jsonb; v_quote jsonb; v_discounts jsonb;
    v_tax_result jsonb; v_tax_lines jsonb; v_line jsonb;
    v_currency_code text; v_subtotal_minor bigint; v_discount_minor bigint;
    v_tax_minor bigint; v_total_minor bigint;
    v_existing_sale record; v_sale_id uuid; v_sale_number text; v_seq integer;
    v_payment jsonb; v_pay_amount bigint; v_total_payments bigint:=0;
    v_loc_name text;
    v_tracked_needs   jsonb  :='{}'::jsonb;
    v_tracked_var_ids uuid[] :='{}';
    v_need_info jsonb; v_needed_qty integer;
    v_line_variant_id uuid; v_line_qty integer; v_is_tracked boolean;
    v_balance_rec record; v_rows_updated integer;
    v_err_key text; v_err_info jsonb;
begin
    if v_business_id is null then raise exception 'business_id is required'; end if;
    perform public.require_business_access(v_business_id);
    if not public.has_business_permission(v_business_id,'sales.create') then
        raise exception 'Permission denied: sales.create required' using errcode='42501'; end if;

    -- Idempotency replay check (test v_existing_sale.id to avoid composite record null bug)
    if v_idempotency_key is not null then
        select * into v_existing_sale from public.sales
        where business_id=v_business_id and idempotency_key=v_idempotency_key limit 1;
        if found and v_existing_sale.status='completed' then
            return jsonb_build_object('success',true,'is_idempotent_replay',true,
                'sale_id',v_existing_sale.id,'sale_number',v_existing_sale.sale_number,
                'subtotal_minor',v_existing_sale.subtotal_minor,'discount_minor',v_existing_sale.discount_minor,
                'tax_minor',v_existing_sale.tax_minor,'total_minor',v_existing_sale.total_minor,
                'currency_code',v_existing_sale.currency_code,'completed_at',v_existing_sale.completed_at);
        end if;
    end if;

    -- Location: hard-require, active, tenant-scoped. Silent fallback removed.
    if v_location_id is null then
        raise exception 'Sale location is required. Select a store location before completing this sale.';
    end if;
    select loc.name into v_loc_name from public.locations loc
    where loc.id=v_location_id and loc.business_id=v_business_id and loc.status='active';
    if not found then
        raise exception 'The selected location is not available for sales. Select an active store location.';
    end if;

    if v_customer_id is not null and not exists(
        select 1 from public.customers where id=v_customer_id and business_id=v_business_id)
    then
        raise exception 'Customer is not available';
    end if;

    if jsonb_array_length(v_items)=0 then
        raise exception 'Cart is empty. Add at least one item to complete a sale.';
    end if;

    v_resolved:=public.resolve_sale_lines(v_business_id,v_items);
    v_currency_code:=v_resolved->>'currency_code';
    v_subtotal_minor:=(v_resolved->>'subtotal_minor')::bigint;
    v_lines:=v_resolved->'lines';

    v_quote:=public.calculate_sale_discount(v_subtotal_minor,v_discount_type,v_discount_rate,v_flat_minor);
    v_discount_type:=v_quote->>'discount_type';
    v_discount_rate:=(v_quote->>'discount_rate')::numeric;
    v_discount_minor:=(v_quote->>'discount_minor')::bigint;
    v_discounts:=public.allocate_sale_line_discounts(v_lines,v_subtotal_minor,v_discount_minor);

    v_tax_result:=public.resolve_sale_taxes(v_business_id,v_lines,v_discounts,now());
    v_tax_minor:=(v_tax_result->>'tax_minor')::bigint;
    v_tax_lines:=v_tax_result->'lines';
    v_total_minor:=v_subtotal_minor-v_discount_minor+v_tax_minor;
    if v_total_minor<0 then raise exception 'Sale total is not valid'; end if;

    -- Payment totals validation
    for v_payment in select * from jsonb_array_elements(v_payments) loop
        v_pay_amount:=coalesce((v_payment->>'amount_minor')::bigint,0);
        if v_pay_amount<=0 then raise exception 'Payment amount must be greater than zero.'; end if;
        v_total_payments:=v_total_payments+v_pay_amount;
    end loop;
    if v_total_minor>0 and jsonb_array_length(v_payments)=0 then
        raise exception 'No payment method selected. Please choose a payment method.';
    end if;
    if v_total_payments<>v_total_minor then
        raise exception 'Total payments (%) must equal the sale total (%).',v_total_payments,v_total_minor;
    end if;

    -- Stock integrity: aggregate per-variant quantities (untracked lines skipped)
    for v_line in select value from jsonb_array_elements(v_lines) loop
        v_is_tracked:=coalesce((v_line->>'track_stock_levels')::boolean,false);
        if not v_is_tracked then continue; end if;
        v_line_variant_id:=(v_line->>'variant_id')::uuid;
        v_line_qty:=(v_line->>'quantity')::integer;
        v_need_info:=v_tracked_needs->(v_line_variant_id::text);
        if v_need_info is null then
            v_tracked_needs:=jsonb_set(v_tracked_needs,array[v_line_variant_id::text],
                jsonb_build_object('qty',v_line_qty,'product_name',v_line->>'product_name_snapshot',
                    'sku',v_line->>'sku_snapshot','variant_title',v_line->>'variant_title_snapshot'));
            v_tracked_var_ids:=array_append(v_tracked_var_ids,v_line_variant_id);
        else
            v_tracked_needs:=jsonb_set(v_tracked_needs,array[v_line_variant_id::text],
                jsonb_set(v_need_info,'{qty}',to_jsonb((v_need_info->>'qty')::integer+v_line_qty)));
        end if;
    end loop;

    -- Lock tracked rows in deterministic order; validate availability
    if array_length(v_tracked_var_ids,1)>0 then
        for v_balance_rec in
            select ib.variant_id,ib.available_qty from public.inventory_balances ib
            where ib.business_id=v_business_id and ib.location_id=v_location_id
              and ib.variant_id=any(v_tracked_var_ids)
            order by ib.variant_id for update
        loop
            v_need_info:=v_tracked_needs->(v_balance_rec.variant_id::text);
            v_needed_qty:=(v_need_info->>'qty')::integer;
            if v_balance_rec.available_qty<v_needed_qty then
                if v_balance_rec.available_qty <= 0 then
                    raise exception '% has no available stock at %.',
                        case when coalesce(nullif(trim(v_need_info->>'variant_title'),''),'') <> ''
                             then (v_need_info->>'product_name') || ' — ' || (v_need_info->>'variant_title')
                             when coalesce(nullif(trim(v_need_info->>'sku'),''),'') <> ''
                             then (v_need_info->>'product_name') || ' (' || (v_need_info->>'sku') || ')'
                             else coalesce(v_need_info->>'product_name','Product')
                        end,
                        coalesce(v_loc_name,'this location');
                else
                    raise exception 'Only % % of % % available at %.',
                        v_balance_rec.available_qty,
                        case when v_balance_rec.available_qty = 1 then 'unit' else 'units' end,
                        case when coalesce(nullif(trim(v_need_info->>'variant_title'),''),'') <> ''
                             then (v_need_info->>'product_name') || ' — ' || (v_need_info->>'variant_title')
                             when coalesce(nullif(trim(v_need_info->>'sku'),''),'') <> ''
                             then (v_need_info->>'product_name') || ' (' || (v_need_info->>'sku') || ')'
                             else coalesce(v_need_info->>'product_name','Product')
                        end,
                        case when v_balance_rec.available_qty = 1 then 'is' else 'are' end,
                        coalesce(v_loc_name,'this location');
                end if;
            end if;
            v_tracked_needs:=v_tracked_needs-(v_balance_rec.variant_id::text);
        end loop;
        if v_tracked_needs<>'{}'::jsonb then
            select key,value into v_err_key,v_err_info from jsonb_each(v_tracked_needs) limit 1;
            raise exception '% has no available stock at %.',
                case when coalesce(nullif(trim(v_err_info->>'variant_title'),''),'') <> ''
                     then (v_err_info->>'product_name') || ' — ' || (v_err_info->>'variant_title')
                     when coalesce(nullif(trim(v_err_info->>'sku'),''),'') <> ''
                     then (v_err_info->>'product_name') || ' (' || (v_err_info->>'sku') || ')'
                     else coalesce(v_err_info->>'product_name','Product')
                end,
                coalesce(v_loc_name,'this location');
        end if;
    end if;

    -- Persist sale header
    if v_requested_sale_id is not null then
        select * into v_existing_sale from public.sales
        where id=v_requested_sale_id and business_id=v_business_id for update;
        if not found or v_existing_sale.status<>'held' then
            raise exception 'Held sale not found';
        end if;
        v_sale_id:=v_existing_sale.id;
        v_sale_number:=v_existing_sale.sale_number;
        delete from public.sale_items where sale_id=v_sale_id;
        delete from public.sale_payments where sale_id=v_sale_id;
        update public.sales set
            location_id=v_location_id,
            customer_id=v_customer_id,
            status='completed',
            subtotal_minor=v_subtotal_minor,
            discount_minor=v_discount_minor,
            tax_minor=v_tax_minor,
            total_minor=v_total_minor,
            currency_code=v_currency_code,
            discount_type=v_discount_type,
            discount_rate=v_discount_rate,
            note=v_note,
            idempotency_key=v_idempotency_key,
            completed_at=now(),
            held_by=null,
            held_at=null,
            updated_at=now()
        where id=v_sale_id;
    else
        -- Transactional numbering under advisory lock scoped to (business + calendar year)
        perform pg_advisory_xact_lock(hashtext('threadstock-sale-' || v_business_id::text || '-' || to_char(now(), 'YYYY')));

        select coalesce(
            max(substring(sale_number from 'TS-[0-9]{4}-([0-9]+)')::int), 0
        ) + 1 into v_seq
        from public.sales
        where business_id = v_business_id
          and sale_number like 'TS-' || to_char(now(), 'YYYY') || '-%';

        v_sale_number := 'TS-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq::text, 6, '0');
        while exists (
            select 1 from public.sales
            where business_id = v_business_id
              and sale_number = v_sale_number
        ) loop
            v_seq := v_seq + 1;
            v_sale_number := 'TS-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq::text, 6, '0');
        end loop;

        insert into public.sales(
            business_id, location_id, customer_id, sale_number, status,
            subtotal_minor, discount_minor, tax_minor, total_minor, currency_code,
            discount_type, discount_rate, note, idempotency_key, created_by,
            completed_at, created_at, updated_at
        ) values (
            v_business_id, v_location_id, v_customer_id, v_sale_number, 'completed',
            v_subtotal_minor, v_discount_minor, v_tax_minor, v_total_minor, v_currency_code,
            v_discount_type, v_discount_rate, v_note, v_idempotency_key, auth.uid(),
            now(), now(), now()
        ) returning id into v_sale_id;
    end if;

    -- Persist items + conditional inventory decrement + append-only inventory ledger
    for v_line in select value from jsonb_array_elements(v_tax_lines) loop
        insert into public.sale_items(
            sale_id, product_id, variant_id,
            sku_snapshot, product_name_snapshot, variant_title_snapshot,
            quantity, unit_price_minor, unit_cost_minor, discount_minor,
            taxable_amount_minor, tax_minor, tax_rate_snapshot, line_total_minor,
            tax_category_snapshot
        ) values (
            v_sale_id, (v_line->>'product_id')::uuid, (v_line->>'variant_id')::uuid,
            v_line->>'sku_snapshot', v_line->>'product_name_snapshot', v_line->>'variant_title_snapshot',
            (v_line->>'quantity')::integer, (v_line->>'unit_price_minor')::bigint,
            (v_line->>'unit_cost_minor')::bigint, (v_line->>'discount_minor')::bigint,
            (v_line->>'taxable_amount_minor')::bigint, (v_line->>'tax_minor')::bigint,
            (v_line->>'tax_rate_snapshot')::numeric, (v_line->>'line_total_minor')::bigint,
            v_line->>'tax_category_snapshot'
        );

        if coalesce((v_line->>'track_stock_levels')::boolean, false) then
            v_line_qty := (v_line->>'quantity')::integer;
            v_line_variant_id := (v_line->>'variant_id')::uuid;

            update public.inventory_balances
            set available_qty = available_qty - v_line_qty,
                updated_at = now()
            where business_id = v_business_id
              and location_id = v_location_id
              and variant_id = v_line_variant_id
              and available_qty >= v_line_qty;

            get diagnostics v_rows_updated = row_count;
            if v_rows_updated <> 1 then
                raise exception 'Stock changed while you were completing the sale. Review the updated quantities and try again.';
            end if;

            insert into public.inventory_ledger (
                business_id, location_id, variant_id,
                event_type, quantity_delta, available_delta, committed_delta, damaged_delta,
                reference_type, reference_id, source, occurred_at, metadata, actor_id, created_at
            ) values (
                v_business_id, v_location_id, v_line_variant_id,
                'sale', -v_line_qty, -v_line_qty, 0, 0,
                'sale', v_sale_id, 'sale', now(),
                jsonb_build_object(
                    'sale_number', v_sale_number,
                    'unit_price_cents', (v_line->>'unit_price_minor')::bigint,
                    'sku', v_line->>'sku_snapshot',
                    'product_name', v_line->>'product_name_snapshot'
                ),
                auth.uid(), now()
            );
        end if;
    end loop;

    -- Persist payments
    for v_payment in select * from jsonb_array_elements(v_payments) loop
        insert into public.sale_payments(
            sale_id, business_id, payment_method, amount_minor,
            currency_code, status, processing_type, reference_number, notes, created_at
        ) values (
            v_sale_id, v_business_id, v_payment->>'payment_method',
            (v_payment->>'amount_minor')::bigint, v_currency_code, 'completed',
            coalesce(nullif(v_payment->>'processing_type',''), 'recorded'),
            v_payment->>'reference_number', v_payment->>'notes', now()
        );
    end loop;

    return jsonb_build_object(
        'success', true,
        'sale_id', v_sale_id,
        'sale_number', v_sale_number,
        'subtotal_minor', v_subtotal_minor,
        'discount_minor', v_discount_minor,
        'tax_minor', v_tax_minor,
        'total_minor', v_total_minor,
        'currency_code', v_currency_code,
        'completed_at', now()
    );
end;
$func$;
ALTER FUNCTION public.complete_sale(jsonb) OWNER TO postgres;

-- ----------------------------------------------------------------------------
-- 4. hold_sale: Server-authoritative hold sale with safe numbering
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.hold_sale("payload" jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','public' AS $func$
declare
    v_business_id    uuid        :=(payload->>'business_id')::uuid;
    v_location_id    uuid        :=nullif(payload->>'location_id','')::uuid;
    v_customer_id    uuid        :=nullif(payload->>'customer_id','')::uuid;
    v_sale_id        uuid        :=nullif(payload->>'sale_id','')::uuid;
    v_subtotal_minor bigint; v_discount_minor bigint; v_tax_minor bigint; v_total_minor bigint;
    v_currency_code  text;
    v_discount_type  text        :=coalesce(nullif(payload->>'discount_type',''),'none');
    v_discount_rate  numeric     :=coalesce((payload->>'discount_rate')::numeric,0);
    v_flat_minor     bigint      :=coalesce((payload->>'discount_minor')::bigint,0);
    v_note           text        :=nullif(trim(payload->>'note'),'');
    v_items          jsonb       :=case when payload->'items' is null or jsonb_typeof(payload->'items')<>'array' then '[]'::jsonb else payload->'items' end;
    v_resolved jsonb; v_lines jsonb; v_quote jsonb; v_line jsonb;
    v_discounts jsonb; v_tax_result jsonb; v_tax_lines jsonb;
    v_existing_sale record; v_sale_number text; v_seq integer;
    v_held_at timestamptz:=now(); v_loc_name text;
begin
    if v_business_id is null then raise exception 'business_id is required'; end if;
    perform public.require_business_access(v_business_id);
    if not public.has_business_permission(v_business_id,'sales.hold') then
        raise exception 'Permission denied: sales.hold required' using errcode='42501'; end if;

    if v_location_id is null then
        raise exception 'Sale location is required. Select a store location before holding this sale.'; end if;
    select loc.name into v_loc_name from public.locations loc
    where loc.id=v_location_id and loc.business_id=v_business_id and loc.status='active';
    if not found then raise exception 'The selected location is not available. Select an active store location.'; end if;

    if v_customer_id is not null and not exists(
        select 1 from public.customers where id=v_customer_id and business_id=v_business_id)
    then raise exception 'Customer is not available'; end if;

    if jsonb_typeof(v_items)<>'array' or jsonb_array_length(v_items)=0 then
        raise exception 'Cart is empty. Add at least one item to hold a sale.'; end if;

    v_resolved:=public.resolve_sale_lines(v_business_id,v_items);
    v_currency_code:=v_resolved->>'currency_code';
    v_subtotal_minor:=(v_resolved->>'subtotal_minor')::bigint;
    v_lines:=v_resolved->'lines';

    v_quote:=public.calculate_sale_discount(v_subtotal_minor,v_discount_type,v_discount_rate,v_flat_minor);
    v_discount_type:=v_quote->>'discount_type';
    v_discount_rate:=(v_quote->>'discount_rate')::numeric;
    v_discount_minor:=(v_quote->>'discount_minor')::bigint;
    v_discounts:=public.allocate_sale_line_discounts(v_lines,v_subtotal_minor,v_discount_minor);

    v_tax_result:=public.resolve_sale_taxes(v_business_id,v_lines,v_discounts,now());
    v_tax_minor:=(v_tax_result->>'tax_minor')::bigint;
    v_tax_lines:=v_tax_result->'lines';
    v_total_minor:=v_subtotal_minor-v_discount_minor+v_tax_minor;

    if v_sale_id is not null then
        select * into v_existing_sale from public.sales
        where id=v_sale_id and business_id=v_business_id for update;
        if not found or v_existing_sale.status<>'held' then
            raise exception 'Held sale not found'; end if;
        v_sale_number:=v_existing_sale.sale_number;
        update public.sales set
            location_id=v_location_id,
            customer_id=v_customer_id,
            subtotal_minor=v_subtotal_minor,
            discount_minor=v_discount_minor,
            tax_minor=v_tax_minor,
            total_minor=v_total_minor,
            currency_code=v_currency_code,
            discount_type=v_discount_type,
            discount_rate=v_discount_rate,
            note=v_note,
            held_by=auth.uid(),
            held_at=v_held_at,
            updated_at=now()
        where id=v_sale_id;
        delete from public.sale_items where sale_id=v_sale_id;
    else
        -- Transactional numbering under advisory lock scoped to (business + calendar year)
        perform pg_advisory_xact_lock(hashtext('threadstock-sale-' || v_business_id::text || '-' || to_char(now(), 'YYYY')));

        select coalesce(
            max(substring(sale_number from 'TS-[0-9]{4}-([0-9]+)')::int), 0
        ) + 1 into v_seq
        from public.sales
        where business_id = v_business_id
          and sale_number like 'TS-' || to_char(now(), 'YYYY') || '-%';

        v_sale_number := 'TS-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq::text, 6, '0');
        while exists (
            select 1 from public.sales
            where business_id = v_business_id
              and sale_number = v_sale_number
        ) loop
            v_seq := v_seq + 1;
            v_sale_number := 'TS-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq::text, 6, '0');
        end loop;

        insert into public.sales(
            business_id, location_id, customer_id, sale_number, status,
            subtotal_minor, discount_minor, tax_minor, total_minor, currency_code,
            discount_type, discount_rate, note, created_by, held_by, held_at,
            completed_at, created_at, updated_at
        ) values (
            v_business_id, v_location_id, v_customer_id, v_sale_number, 'held',
            v_subtotal_minor, v_discount_minor, v_tax_minor, v_total_minor, v_currency_code,
            v_discount_type, v_discount_rate, v_note, auth.uid(), auth.uid(), v_held_at,
            null, now(), now()
        ) returning id into v_sale_id;
    end if;

    for v_line in select value from jsonb_array_elements(v_tax_lines) loop
        insert into public.sale_items(
            sale_id, product_id, variant_id,
            sku_snapshot, product_name_snapshot, variant_title_snapshot,
            quantity, unit_price_minor, unit_cost_minor, discount_minor, taxable_amount_minor,
            tax_minor, tax_rate_snapshot, line_total_minor, tax_category_snapshot
        ) values (
            v_sale_id, (v_line->>'product_id')::uuid, (v_line->>'variant_id')::uuid,
            v_line->>'sku_snapshot', v_line->>'product_name_snapshot', v_line->>'variant_title_snapshot',
            (v_line->>'quantity')::integer, (v_line->>'unit_price_minor')::bigint,
            (v_line->>'unit_cost_minor')::bigint, (v_line->>'discount_minor')::bigint,
            (v_line->>'taxable_amount_minor')::bigint, (v_line->>'tax_minor')::bigint,
            (v_line->>'tax_rate_snapshot')::numeric, (v_line->>'line_total_minor')::bigint,
            v_line->>'tax_category_snapshot'
        );
    end loop;

    return jsonb_build_object(
        'success', true,
        'sale_id', v_sale_id,
        'sale_number', v_sale_number,
        'status', 'held',
        'business_id', v_business_id,
        'location_id', v_location_id,
        'customer_id', v_customer_id,
        'subtotal_minor', v_subtotal_minor,
        'discount_minor', v_discount_minor,
        'tax_minor', v_tax_minor,
        'total_minor', v_total_minor,
        'currency_code', v_currency_code,
        'discount_type', v_discount_type,
        'discount_rate', v_discount_rate,
        'note', v_note,
        'held_at', v_held_at,
        'held_by', auth.uid()
    );
end;
$func$;
ALTER FUNCTION public.hold_sale(jsonb) OWNER TO postgres;

-- ----------------------------------------------------------------------------
-- 5. hold_sale_with_session: ActiveSaleSession hold endpoint with safe numbering
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.hold_sale_with_session("payload" jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','public' AS $func$
declare
    v_business_id    uuid        :=(payload->>'business_id')::uuid;
    v_location_id    uuid        :=nullif(payload->>'location_id','')::uuid;
    v_customer_id    uuid        :=nullif(payload->>'customer_id','')::uuid;
    v_sale_id        uuid        :=nullif(payload->>'sale_id','')::uuid;
    v_subtotal_minor bigint; v_discount_minor bigint; v_tax_minor bigint; v_total_minor bigint;
    v_currency_code  text;
    v_discount_type  text        :=coalesce(nullif(payload->>'discount_type',''),'none');
    v_discount_rate  numeric     :=coalesce((payload->>'discount_rate')::numeric,0);
    v_flat_minor     bigint      :=coalesce((payload->>'discount_minor')::bigint,0);
    v_note           text        :=nullif(trim(payload->>'note'),'');
    v_items          jsonb       :=case when payload->'items' is null or jsonb_typeof(payload->'items')<>'array' then '[]'::jsonb else payload->'items' end;
    v_resolved jsonb; v_lines jsonb; v_quote jsonb; v_line jsonb;
    v_discounts jsonb; v_tax_result jsonb; v_tax_lines jsonb;
    v_existing_sale record; v_sale_number text; v_seq integer;
    v_held_at timestamptz:=now(); v_loc_name text;
begin
    if v_business_id is null then raise exception 'business_id is required'; end if;
    perform public.require_business_access(v_business_id);
    if not public.has_business_permission(v_business_id,'sales.hold') then
        raise exception 'Permission denied: sales.hold required' using errcode='42501'; end if;

    if v_location_id is null then
        raise exception 'Sale location is required. Select a store location before holding this sale.'; end if;
    select loc.name into v_loc_name from public.locations loc
    where loc.id=v_location_id and loc.business_id=v_business_id and loc.status='active';
    if not found then raise exception 'The selected location is not available. Select an active store location.'; end if;

    if v_customer_id is not null and not exists(
        select 1 from public.customers where id=v_customer_id and business_id=v_business_id)
    then raise exception 'Customer is not available'; end if;

    if jsonb_typeof(v_items)<>'array' or jsonb_array_length(v_items)=0 then
        raise exception 'Cart is empty. Add at least one item to hold a sale.'; end if;

    v_resolved:=public.resolve_sale_lines(v_business_id,v_items);
    v_currency_code:=v_resolved->>'currency_code';
    v_subtotal_minor:=(v_resolved->>'subtotal_minor')::bigint;
    v_lines:=v_resolved->'lines';

    v_quote:=public.calculate_sale_discount(v_subtotal_minor,v_discount_type,v_discount_rate,v_flat_minor);
    v_discount_type:=v_quote->>'discount_type';
    v_discount_rate:=(v_quote->>'discount_rate')::numeric;
    v_discount_minor:=(v_quote->>'discount_minor')::bigint;
    v_discounts:=public.allocate_sale_line_discounts(v_lines,v_subtotal_minor,v_discount_minor);

    v_tax_result:=public.resolve_sale_taxes(v_business_id,v_lines,v_discounts,now());
    v_tax_minor:=(v_tax_result->>'tax_minor')::bigint;
    v_tax_lines:=v_tax_result->'lines';
    v_total_minor:=v_subtotal_minor-v_discount_minor+v_tax_minor;

    if v_sale_id is not null then
        select * into v_existing_sale from public.sales
        where id=v_sale_id and business_id=v_business_id for update;
        if not found or v_existing_sale.status<>'held' then
            raise exception 'Held sale not found'; end if;
        v_sale_number:=v_existing_sale.sale_number;
        update public.sales set
            location_id=v_location_id,
            customer_id=v_customer_id,
            subtotal_minor=v_subtotal_minor,
            discount_minor=v_discount_minor,
            tax_minor=v_tax_minor,
            total_minor=v_total_minor,
            currency_code=v_currency_code,
            discount_type=v_discount_type,
            discount_rate=v_discount_rate,
            note=v_note,
            held_by=auth.uid(),
            held_at=v_held_at,
            updated_at=now()
        where id=v_sale_id;
        delete from public.sale_items where sale_id=v_sale_id;
    else
        -- Transactional numbering under advisory lock scoped to (business + calendar year)
        perform pg_advisory_xact_lock(hashtext('threadstock-sale-' || v_business_id::text || '-' || to_char(now(), 'YYYY')));

        select coalesce(
            max(substring(sale_number from 'TS-[0-9]{4}-([0-9]+)')::int), 0
        ) + 1 into v_seq
        from public.sales
        where business_id = v_business_id
          and sale_number like 'TS-' || to_char(now(), 'YYYY') || '-%';

        v_sale_number := 'TS-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq::text, 6, '0');
        while exists (
            select 1 from public.sales
            where business_id = v_business_id
              and sale_number = v_sale_number
        ) loop
            v_seq := v_seq + 1;
            v_sale_number := 'TS-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq::text, 6, '0');
        end loop;

        insert into public.sales(
            business_id, location_id, customer_id, sale_number, status,
            subtotal_minor, discount_minor, tax_minor, total_minor, currency_code,
            discount_type, discount_rate, note, created_by, held_by, held_at,
            completed_at, created_at, updated_at
        ) values (
            v_business_id, v_location_id, v_customer_id, v_sale_number, 'held',
            v_subtotal_minor, v_discount_minor, v_tax_minor, v_total_minor, v_currency_code,
            v_discount_type, v_discount_rate, v_note, auth.uid(), auth.uid(), v_held_at,
            null, now(), now()
        ) returning id into v_sale_id;
    end if;

    for v_line in select value from jsonb_array_elements(v_tax_lines) loop
        insert into public.sale_items(
            sale_id, product_id, variant_id,
            sku_snapshot, product_name_snapshot, variant_title_snapshot,
            quantity, unit_price_minor, unit_cost_minor, discount_minor, taxable_amount_minor,
            tax_minor, tax_rate_snapshot, line_total_minor, tax_category_snapshot
        ) values (
            v_sale_id, (v_line->>'product_id')::uuid, (v_line->>'variant_id')::uuid,
            v_line->>'sku_snapshot', v_line->>'product_name_snapshot', v_line->>'variant_title_snapshot',
            (v_line->>'quantity')::integer, (v_line->>'unit_price_minor')::bigint,
            (v_line->>'unit_cost_minor')::bigint, (v_line->>'discount_minor')::bigint,
            (v_line->>'taxable_amount_minor')::bigint, (v_line->>'tax_minor')::bigint,
            (v_line->>'tax_rate_snapshot')::numeric, (v_line->>'line_total_minor')::bigint,
            v_line->>'tax_category_snapshot'
        );
    end loop;

    return jsonb_build_object(
        'success', true,
        'sale_id', v_sale_id,
        'sale_number', v_sale_number,
        'subtotal_minor', v_subtotal_minor,
        'discount_minor', v_discount_minor,
        'tax_minor', v_tax_minor,
        'total_minor', v_total_minor,
        'held_at', v_held_at
    );
end;
$func$;
ALTER FUNCTION public.hold_sale_with_session(jsonb) OWNER TO postgres;

-- ----------------------------------------------------------------------------
-- 6. get_sale_details: Normalized joins, no ghost column references
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_sale_details(
    p_business_id uuid,
    p_sale_id uuid
) RETURNS jsonb
LANGUAGE plpgsql STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
declare
    v_sale record;
    v_items jsonb := '[]'::jsonb;
    v_payments jsonb := '[]'::jsonb;
    v_item record;
    v_payment record;
    v_available integer;
    v_variant_in_tenant boolean;
    v_warnings jsonb := '[]'::jsonb;
begin
    if p_business_id is null or p_sale_id is null then
        return jsonb_build_object('success', false, 'message', 'business_id and sale_id are required');
    end if;

    perform public.require_business_access(p_business_id);

    select
        s.id,
        s.business_id,
        s.location_id as joined_location_id,
        loc.name as location_name,
        s.sale_number,
        s.customer_id as joined_customer_id,
        c.name as customer_name,
        c.phone as customer_phone,
        s.status,
        s.subtotal_minor,
        s.discount_minor,
        s.tax_minor,
        s.total_minor,
        s.currency_code,
        s.discount_type,
        s.discount_rate,
        s.note,
        s.held_at,
        s.held_by,
        coalesce(p.full_name, p.email) as held_by_name,
        s.completed_at,
        s.created_at
    into v_sale
    from public.sales s
    left join public.locations loc
        on loc.id = s.location_id
       and loc.business_id = s.business_id
    left join public.customers c
        on c.id = s.customer_id
       and c.business_id = s.business_id
    left join public.profiles p
        on p.id = s.held_by
    where s.id = p_sale_id
      and s.business_id = p_business_id;

    if not found then
        return jsonb_build_object('success', false, 'message', 'Sale not found');
    end if;

    for v_item in
        select
            si.id,
            si.product_id,
            si.variant_id,
            si.sku_snapshot,
            si.product_name_snapshot,
            si.variant_title_snapshot,
            si.quantity,
            si.unit_price_minor,
            si.unit_cost_minor,
            si.discount_minor,
            si.taxable_amount_minor,
            si.tax_minor,
            coalesce(si.tax_rate_snapshot, 0.0000) as tax_rate_snapshot,
            si.line_total_minor,
            si.tax_category_snapshot
        from public.sale_items si
        where si.sale_id = v_sale.id
        order by si.created_at asc
    loop
        select ib.available_qty into v_available
        from public.inventory_balances ib
        where ib.business_id = p_business_id
          and ib.location_id = v_sale.joined_location_id
          and ib.variant_id = v_item.variant_id;

        select exists (
            select 1
            from public.product_variants pv
            join public.products p on p.id = pv.product_id
            where pv.id = v_item.variant_id
              and p.business_id = p_business_id
              and p.status = 'active'
              and pv.status = 'active'
        ) into v_variant_in_tenant;

        v_items := v_items || jsonb_build_array(
            jsonb_build_object(
                'id', v_item.id,
                'product_id', v_item.product_id,
                'variant_id', v_item.variant_id,
                'sku_snapshot', v_item.sku_snapshot,
                'product_name_snapshot', v_item.product_name_snapshot,
                'variant_title_snapshot', v_item.variant_title_snapshot,
                'quantity', v_item.quantity,
                'unit_price_minor', v_item.unit_price_minor,
                'unit_cost_minor', v_item.unit_cost_minor,
                'discount_minor', v_item.discount_minor,
                'taxable_amount_minor', v_item.taxable_amount_minor,
                'tax_minor', v_item.tax_minor,
                'tax_rate_snapshot', v_item.tax_rate_snapshot,
                'line_total_minor', v_item.line_total_minor,
                'tax_category_snapshot', v_item.tax_category_snapshot,
                'available_qty', v_available
            )
        );

        if v_variant_in_tenant and v_available is not null and v_item.quantity > v_available then
            v_warnings := v_warnings || jsonb_build_array(
                jsonb_build_object(
                    'product_name', v_item.product_name_snapshot,
                    'sku', v_item.sku_snapshot,
                    'variant_id', v_item.variant_id,
                    'requested', v_item.quantity,
                    'available', v_available
                )
            );
        end if;
    end loop;

    for v_payment in
        select
            sp.id,
            sp.payment_method,
            sp.amount_minor,
            sp.currency_code,
            sp.status,
            sp.processing_type,
            sp.reference_number,
            sp.notes,
            sp.created_at
        from public.sale_payments sp
        where sp.sale_id = v_sale.id
        order by sp.created_at asc
    loop
        v_payments := v_payments || jsonb_build_array(
            jsonb_build_object(
                'id', v_payment.id,
                'payment_method', v_payment.payment_method,
                'amount_minor', v_payment.amount_minor,
                'currency_code', v_payment.currency_code,
                'status', v_payment.status,
                'processing_type', v_payment.processing_type,
                'reference_number', v_payment.reference_number,
                'notes', v_payment.notes,
                'created_at', v_payment.created_at
            )
        );
    end loop;

    return jsonb_build_object(
        'success', true,
        'sale', jsonb_build_object(
            'id', v_sale.id,
            'business_id', v_sale.business_id,
            'location_id', v_sale.joined_location_id,
            'location_name', v_sale.location_name,
            'sale_number', v_sale.sale_number,
            'customer_id', v_sale.joined_customer_id,
            'customer_name', v_sale.customer_name,
            'customer_phone', v_sale.customer_phone,
            'status', v_sale.status,
            'subtotal_minor', v_sale.subtotal_minor,
            'discount_minor', v_sale.discount_minor,
            'tax_minor', v_sale.tax_minor,
            'total_minor', v_sale.total_minor,
            'currency_code', v_sale.currency_code,
            'discount_type', v_sale.discount_type,
            'discount_rate', v_sale.discount_rate,
            'note', v_sale.note,
            'held_at', v_sale.held_at,
            'held_by', v_sale.held_by,
            'held_by_name', v_sale.held_by_name,
            'completed_at', v_sale.completed_at,
            'created_at', v_sale.created_at
        ),
        'items', v_items,
        'payments', v_payments,
        'warnings', v_warnings
    );
end;
$$;
ALTER FUNCTION public.get_sale_details(uuid, uuid) OWNER TO postgres;

-- ----------------------------------------------------------------------------
-- 7. Grants & Permissions
-- ----------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public.resolve_sale_lines(uuid, jsonb) FROM PUBLIC, anon, authenticated;
GRANT ALL ON FUNCTION public.resolve_sale_lines(uuid, jsonb) TO service_role;

REVOKE ALL ON FUNCTION public.resolve_sale_taxes(uuid, jsonb, jsonb, timestamptz) FROM PUBLIC, anon, authenticated;
GRANT ALL ON FUNCTION public.resolve_sale_taxes(uuid, jsonb, jsonb, timestamptz) TO service_role;

REVOKE ALL ON FUNCTION public.complete_sale(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.complete_sale(jsonb) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.hold_sale(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.hold_sale(jsonb) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.hold_sale_with_session(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.hold_sale_with_session(jsonb) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.get_sale_details(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_sale_details(uuid, uuid) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 8. Schema Invariant & Function Definition Assertions (Fail-Closed)
-- ----------------------------------------------------------------------------
DO $$
declare
    _bad_cols text[];
    _required_col text;
    _required_table text;
    _func_def text;
    _func_name text;
begin
    -- A. Assert required tables exist
    foreach _required_table in array array['sales', 'sale_items', 'sale_payments', 'inventory_balances', 'inventory_ledger']
    loop
        if not exists (
            select 1 from information_schema.tables
            where table_schema = 'public' and table_name = _required_table
        ) then
            raise exception 'Schema invariant violation: required table public.% does not exist', _required_table;
        end if;
    end loop;

    -- B. Assert required columns exist on public.sales
    foreach _required_col in array array[
        'id', 'business_id', 'location_id', 'sale_number', 'customer_id',
        'status', 'held_by', 'held_at', 'subtotal_minor', 'discount_minor',
        'tax_minor', 'total_minor', 'currency_code', 'completed_at', 'created_at', 'updated_at'
    ]
    loop
        if not exists (
            select 1 from information_schema.columns
            where table_schema = 'public' and table_name = 'sales' and column_name = _required_col
        ) then
            raise exception 'Schema invariant violation: public.sales is missing required column: %', _required_col;
        end if;
    end loop;

    -- C. Assert ghost columns do NOT exist on public.sales
    select array_agg(column_name::text)
    into _bad_cols
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'sales'
      and column_name in ('sequence_number', 'held_by_name', 'customer_name', 'customer_phone');

    if _bad_cols is not null and cardinality(_bad_cols) > 0 then
        raise exception 'Schema invariant violation: public.sales contains unexpected ghost columns: [%]',
            array_to_string(_bad_cols, ', ');
    end if;

    -- D. Assert repaired function bodies contain no references to ghost columns or obsolete tables
    foreach _func_name in array array['complete_sale(jsonb)', 'hold_sale(jsonb)', 'hold_sale_with_session(jsonb)', 'get_sale_details(uuid,uuid)']
    loop
        _func_def := pg_get_functiondef(('public.' || _func_name)::regprocedure);

        if _func_def ilike '%stock_movements%' then
            raise exception 'Function invariant violation: % references obsolete table stock_movements', _func_name;
        end if;

        if _func_def ilike '%sequence_number%' then
            raise exception 'Function invariant violation: % references nonexistent column sequence_number', _func_name;
        end if;

        if _func_def ~* 's\.customer_name|sales\.customer_name' then
            raise exception 'Function invariant violation: % references nonexistent column sales.customer_name', _func_name;
        end if;

        if _func_def ~* 's\.customer_phone|sales\.customer_phone' then
            raise exception 'Function invariant violation: % references nonexistent column sales.customer_phone', _func_name;
        end if;

        if _func_def ~* 's\.held_by_name|sales\.held_by_name' then
            raise exception 'Function invariant violation: % references nonexistent column sales.held_by_name', _func_name;
        end if;
    end loop;

    raise notice 'Migration 030 invariant checks passed successfully.';
end;
$$;

COMMIT;
