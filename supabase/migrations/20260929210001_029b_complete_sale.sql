-- ============================================================================
-- Migration: 029_sales_stock_integrity_repair  (Part B / 2)
-- complete_sale + hold_sale + hold_sale_with_session + grants
-- ============================================================================
BEGIN;

-- 3. complete_sale: location hardening, per-variant lock, track_stock_levels gate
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

    -- Idempotency replay
    if v_idempotency_key is not null then
        select * into v_existing_sale from public.sales
        where business_id=v_business_id and idempotency_key=v_idempotency_key limit 1;
        if v_existing_sale is not null and v_existing_sale.status='completed' then
            return jsonb_build_object('success',true,'is_idempotent_replay',true,
                'sale_id',v_existing_sale.id,'sale_number',v_existing_sale.sale_number,
                'subtotal_minor',v_existing_sale.subtotal_minor,'discount_minor',v_existing_sale.discount_minor,
                'tax_minor',v_existing_sale.tax_minor,'total_minor',v_existing_sale.total_minor,
                'currency_code',v_existing_sale.currency_code,'completed_at',v_existing_sale.completed_at); end if; end if;

    -- Location: hard-require, active, tenant-scoped. Silent fallback intentionally removed.
    if v_location_id is null then
        raise exception 'Sale location is required. Select a store location before completing this sale.'; end if;
    select loc.name into v_loc_name from public.locations loc
    where loc.id=v_location_id and loc.business_id=v_business_id and loc.status='active';
    if not found then raise exception 'The selected location is not available for sales. Select an active store location.'; end if;

    if v_customer_id is not null and not exists(
        select 1 from public.customers where id=v_customer_id and business_id=v_business_id)
    then raise exception 'Customer is not available'; end if;

    if jsonb_array_length(v_items)=0 then raise exception 'Cart is empty. Add at least one item to complete a sale.'; end if;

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
        raise exception 'No payment method selected. Please choose a payment method.'; end if;
    if v_total_payments<>v_total_minor then
        raise exception 'Total payments (%) must equal the sale total (%).',v_total_payments,v_total_minor; end if;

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

    -- Lock rows in deterministic order; validate availability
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
                raise exception '% is below required stock at %. Requested: %, available: %.',
                    coalesce(v_need_info->>'product_name','Product'),
                    coalesce(v_loc_name,'this location'),v_needed_qty,v_balance_rec.available_qty; end if;
            v_tracked_needs:=v_tracked_needs-(v_balance_rec.variant_id::text);
        end loop;
        if v_tracked_needs<>'{}'::jsonb then
            select key,value into v_err_key,v_err_info from jsonb_each(v_tracked_needs) limit 1;
            raise exception '% has no available stock at %. No inventory record exists at this location.',
                coalesce(v_err_info->>'product_name','Product'),coalesce(v_loc_name,'this location'); end if;
    end if;

    -- Persist sale header
    if v_requested_sale_id is not null then
        select * into v_existing_sale from public.sales
        where id=v_requested_sale_id and business_id=v_business_id for update;
        if not found or v_existing_sale.status<>'held' then raise exception 'Held sale not found'; end if;
        v_sale_id:=v_existing_sale.id; v_sale_number:=v_existing_sale.sale_number;
        delete from public.sale_items where sale_id=v_sale_id;
        delete from public.sale_payments where sale_id=v_sale_id;
        update public.sales set
            location_id=v_location_id,customer_id=v_customer_id,status='completed',
            subtotal_minor=v_subtotal_minor,discount_minor=v_discount_minor,tax_minor=v_tax_minor,
            total_minor=v_total_minor,currency_code=v_currency_code,discount_type=v_discount_type,
            discount_rate=v_discount_rate,note=v_note,idempotency_key=v_idempotency_key,
            completed_at=now(),held_by=null,held_at=null
        where id=v_sale_id;
    else
        perform pg_advisory_xact_lock(('x'||substring(v_business_id::text,1,8))::bit(32)::int,extract(year from now())::int);
        select coalesce(max(substring(sale_number from 'TS-[0-9]{4}-([0-9]+)')::int),0)+1
        into v_seq from public.sales
        where business_id=v_business_id and sale_number like 'TS-'||to_char(now(),'YYYY')||'-%';
        v_sale_number:='TS-'||to_char(now(),'YYYY')||'-'||lpad(v_seq::text,6,'0');
        insert into public.sales(business_id,location_id,customer_id,sale_number,status,
            subtotal_minor,discount_minor,tax_minor,total_minor,currency_code,discount_type,
            discount_rate,note,idempotency_key,created_by,completed_at)
        values(v_business_id,v_location_id,v_customer_id,v_sale_number,'completed',
            v_subtotal_minor,v_discount_minor,v_tax_minor,v_total_minor,v_currency_code,
            v_discount_type,v_discount_rate,v_note,v_idempotency_key,auth.uid(),now())
        returning id into v_sale_id;
    end if;

    -- Persist items + conditional inventory decrement + ledger
    for v_line in select value from jsonb_array_elements(v_tax_lines) loop
        insert into public.sale_items(sale_id,product_id,variant_id,
            sku_snapshot,product_name_snapshot,variant_title_snapshot,
            quantity,unit_price_minor,unit_cost_minor,discount_minor,
            taxable_amount_minor,tax_minor,tax_rate_snapshot,line_total_minor,tax_category_snapshot)
        values(v_sale_id,(v_line->>'product_id')::uuid,(v_line->>'variant_id')::uuid,
            v_line->>'sku_snapshot',v_line->>'product_name_snapshot',v_line->>'variant_title_snapshot',
            (v_line->>'quantity')::integer,(v_line->>'unit_price_minor')::bigint,
            (v_line->>'unit_cost_minor')::bigint,(v_line->>'discount_minor')::bigint,
            (v_line->>'taxable_amount_minor')::bigint,(v_line->>'tax_minor')::bigint,
            (v_line->>'tax_rate_snapshot')::numeric,(v_line->>'line_total_minor')::bigint,
            v_line->>'tax_category_snapshot');

        if coalesce((v_line->>'track_stock_levels')::boolean,false) then
            v_line_qty:=(v_line->>'quantity')::integer;
            v_line_variant_id:=(v_line->>'variant_id')::uuid;
            update public.inventory_balances
            set available_qty=available_qty-v_line_qty,updated_at=now()
            where business_id=v_business_id and location_id=v_location_id
              and variant_id=v_line_variant_id and available_qty>=v_line_qty;
            get diagnostics v_rows_updated=row_count;
            if v_rows_updated<>1 then
                raise exception 'Stock changed while finalising the sale for %. Please review your cart and try again.',
                    coalesce(v_line->>'product_name_snapshot','a product'); end if;
            insert into public.inventory_ledger(business_id,location_id,variant_id,
                event_type,quantity_delta,available_delta,committed_delta,damaged_delta,
                reference_type,reference_id,source,occurred_at,metadata,actor_id,created_at)
            values(v_business_id,v_location_id,v_line_variant_id,
                'sale',-v_line_qty,-v_line_qty,0,0,'sale',v_sale_id,'sale',now(),
                jsonb_build_object('sale_number',v_sale_number,
                    'unit_price_cents',(v_line->>'unit_price_minor')::bigint,
                    'sku',v_line->>'sku_snapshot','product_name',v_line->>'product_name_snapshot'),
                auth.uid(),now());
        end if;
    end loop;

    -- Persist payments
    for v_payment in select * from jsonb_array_elements(v_payments) loop
        insert into public.sale_payments(sale_id,business_id,payment_method,amount_minor,
            currency_code,status,processing_type,reference_number,notes)
        values(v_sale_id,v_business_id,v_payment->>'payment_method',
            (v_payment->>'amount_minor')::bigint,v_currency_code,'completed',
            coalesce(nullif(v_payment->>'processing_type',''),'recorded'),
            v_payment->>'reference_number',v_payment->>'notes');
    end loop;

    return jsonb_build_object('success',true,'sale_id',v_sale_id,'sale_number',v_sale_number,
        'subtotal_minor',v_subtotal_minor,'discount_minor',v_discount_minor,
        'tax_minor',v_tax_minor,'total_minor',v_total_minor,
        'currency_code',v_currency_code,'completed_at',now());
end;
$func$;
ALTER FUNCTION public.complete_sale(jsonb) OWNER TO postgres;

COMMIT;
