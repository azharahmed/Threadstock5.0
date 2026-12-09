-- ============================================================================
-- Migration: 029_sales_stock_integrity_repair  (Part C / 3)
-- hold_sale + hold_sale_with_session + grants
-- ============================================================================
BEGIN;

-- 4. hold_sale: location hardening (no inventory touched on hold)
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
    v_line_index integer:=0; v_discounts jsonb;
    v_line_gross bigint; v_item_disc bigint; v_item_taxable bigint;
    v_existing_sale record; v_sale_number text; v_seq integer;
    v_held_at timestamptz:=now(); v_loc_name text;
begin
    if v_business_id is null then raise exception 'business_id is required'; end if;
    perform public.require_business_access(v_business_id);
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
    v_discount_type:=v_quote->>'discount_type'; v_discount_rate:=(v_quote->>'discount_rate')::numeric;
    v_discount_minor:=(v_quote->>'discount_minor')::bigint;
    v_tax_minor:=coalesce((v_quote->>'tax_minor')::bigint,0);
    v_total_minor:=v_subtotal_minor-v_discount_minor+v_tax_minor;

    if v_sale_id is not null then
        select * into v_existing_sale from public.sales
        where id=v_sale_id and business_id=v_business_id for update;
        if not found or v_existing_sale.status<>'held' then raise exception 'Held sale not found'; end if;
        v_sale_number:=v_existing_sale.sale_number;
        update public.sales set location_id=v_location_id,customer_id=v_customer_id,
            subtotal_minor=v_subtotal_minor,discount_minor=v_discount_minor,tax_minor=v_tax_minor,
            total_minor=v_total_minor,currency_code=v_currency_code,discount_type=v_discount_type,
            discount_rate=v_discount_rate,note=v_note,held_at=v_held_at,held_by=auth.uid(),completed_at=null
        where id=v_sale_id and business_id=v_business_id and status='held';
        delete from public.sale_items si using public.sales s
        where si.sale_id=s.id and s.id=v_sale_id and s.business_id=v_business_id;
    else
        perform pg_advisory_xact_lock(('x'||substring(v_business_id::text,1,8))::bit(32)::int,extract(year from now())::int);
        select coalesce(max(substring(sale_number from 'TS-[0-9]{4}-([0-9]+)')::int),0)+1
        into v_seq from public.sales
        where business_id=v_business_id and sale_number like 'TS-'||to_char(now(),'YYYY')||'-%';
        v_sale_number:='TS-'||to_char(now(),'YYYY')||'-'||lpad(v_seq::text,6,'0');
        insert into public.sales(business_id,location_id,sale_number,customer_id,status,
            subtotal_minor,discount_minor,tax_minor,total_minor,currency_code,discount_type,
            discount_rate,note,created_by,held_by,held_at,completed_at)
        values(v_business_id,v_location_id,v_sale_number,v_customer_id,'held',
            v_subtotal_minor,v_discount_minor,v_tax_minor,v_total_minor,v_currency_code,
            v_discount_type,v_discount_rate,v_note,auth.uid(),auth.uid(),v_held_at,null)
        returning id into v_sale_id;
    end if;

    v_discounts:=public.allocate_sale_line_discounts(v_lines,v_subtotal_minor,v_discount_minor);
    for v_line in select value from jsonb_array_elements(v_lines) loop
        v_line_index:=v_line_index+1;
        v_line_gross:=(v_line->>'line_gross_minor')::bigint;
        v_item_disc:=coalesce((v_discounts->>(v_line_index-1))::bigint,0);
        v_item_taxable:=v_line_gross-v_item_disc;
        insert into public.sale_items(sale_id,product_id,variant_id,
            sku_snapshot,product_name_snapshot,variant_title_snapshot,
            quantity,unit_price_minor,unit_cost_minor,discount_minor,
            taxable_amount_minor,tax_minor,line_total_minor,tax_category_snapshot)
        values(v_sale_id,(v_line->>'product_id')::uuid,(v_line->>'variant_id')::uuid,
            v_line->>'sku_snapshot',v_line->>'product_name_snapshot',v_line->>'variant_title_snapshot',
            (v_line->>'quantity')::integer,(v_line->>'unit_price_minor')::bigint,
            (v_line->>'unit_cost_minor')::bigint,v_item_disc,v_item_taxable,0,v_item_taxable,
            v_line->>'tax_category_snapshot');
    end loop;

    return jsonb_build_object('success',true,'sale_id',v_sale_id,'sale_number',v_sale_number,
        'status','held','business_id',v_business_id,'location_id',v_location_id,
        'customer_id',v_customer_id,'subtotal_minor',v_subtotal_minor,
        'discount_minor',v_discount_minor,'tax_minor',v_tax_minor,'total_minor',v_total_minor,
        'currency_code',v_currency_code,'discount_type',v_discount_type,
        'discount_rate',v_discount_rate,'note',v_note,'held_at',v_held_at,'held_by',auth.uid());
end;
$func$;
ALTER FUNCTION public.hold_sale(jsonb) OWNER TO postgres;

-- 5. hold_sale_with_session: same location hardening (used by ActiveSaleSession)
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
    v_discount_type:=v_quote->>'discount_type'; v_discount_rate:=(v_quote->>'discount_rate')::numeric;
    v_discount_minor:=(v_quote->>'discount_minor')::bigint;
    v_discounts:=public.allocate_sale_line_discounts(v_lines,v_subtotal_minor,v_discount_minor);
    v_tax_result:=public.resolve_sale_taxes(v_business_id,v_lines,v_discounts,now());
    v_tax_minor:=(v_tax_result->>'tax_minor')::bigint;
    v_tax_lines:=v_tax_result->'lines';
    v_total_minor:=v_subtotal_minor-v_discount_minor+v_tax_minor;

    if v_sale_id is not null then
        select * into v_existing_sale from public.sales
        where id=v_sale_id and business_id=v_business_id for update;
        if not found or v_existing_sale.status<>'held' then raise exception 'Held sale not found'; end if;
        v_sale_number:=v_existing_sale.sale_number;
        update public.sales set location_id=v_location_id,customer_id=v_customer_id,
            subtotal_minor=v_subtotal_minor,discount_minor=v_discount_minor,
            tax_minor=v_tax_minor,total_minor=v_total_minor,currency_code=v_currency_code,
            discount_type=v_discount_type,discount_rate=v_discount_rate,note=v_note,
            held_by=auth.uid(),held_at=v_held_at
        where id=v_sale_id;
        delete from public.sale_items where sale_id=v_sale_id;
    else
        perform pg_advisory_xact_lock(('x'||substring(v_business_id::text,1,8))::bit(32)::int,extract(year from now())::int);
        select coalesce(max(substring(sale_number from 'TS-[0-9]{4}-([0-9]+)')::int),0)+1
        into v_seq from public.sales
        where business_id=v_business_id and sale_number like 'TS-'||to_char(now(),'YYYY')||'-%';
        v_sale_number:='TS-'||to_char(now(),'YYYY')||'-'||lpad(v_seq::text,6,'0');
        insert into public.sales(business_id,location_id,customer_id,sale_number,status,
            subtotal_minor,discount_minor,tax_minor,total_minor,currency_code,
            discount_type,discount_rate,note,held_by,held_at)
        values(v_business_id,v_location_id,v_customer_id,v_sale_number,'held',
            v_subtotal_minor,v_discount_minor,v_tax_minor,v_total_minor,v_currency_code,
            v_discount_type,v_discount_rate,v_note,auth.uid(),v_held_at)
        returning id into v_sale_id;
    end if;

    for v_line in select value from jsonb_array_elements(v_tax_lines) loop
        insert into public.sale_items(sale_id,product_id,variant_id,
            sku_snapshot,product_name_snapshot,variant_title_snapshot,
            quantity,unit_price_minor,unit_cost_minor,discount_minor,taxable_amount_minor,
            tax_minor,tax_rate_snapshot,line_total_minor,tax_category_snapshot)
        values(v_sale_id,(v_line->>'product_id')::uuid,(v_line->>'variant_id')::uuid,
            v_line->>'sku_snapshot',v_line->>'product_name_snapshot',v_line->>'variant_title_snapshot',
            (v_line->>'quantity')::integer,(v_line->>'unit_price_minor')::bigint,
            (v_line->>'unit_cost_minor')::bigint,(v_line->>'discount_minor')::bigint,
            (v_line->>'taxable_amount_minor')::bigint,(v_line->>'tax_minor')::bigint,
            (v_line->>'tax_rate_snapshot')::numeric,(v_line->>'line_total_minor')::bigint,
            v_line->>'tax_category_snapshot');
    end loop;

    return jsonb_build_object('success',true,'sale_id',v_sale_id,'sale_number',v_sale_number,
        'subtotal_minor',v_subtotal_minor,'discount_minor',v_discount_minor,
        'tax_minor',v_tax_minor,'total_minor',v_total_minor,'held_at',v_held_at);
end;
$func$;
ALTER FUNCTION public.hold_sale_with_session(jsonb) OWNER TO postgres;

-- 6. Grants
REVOKE ALL ON FUNCTION public.resolve_sale_lines(uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT  ALL ON FUNCTION public.resolve_sale_lines(uuid,jsonb) TO service_role;
REVOKE ALL ON FUNCTION public.resolve_sale_taxes(uuid,jsonb,jsonb,timestamptz) FROM PUBLIC,anon,authenticated;
GRANT  ALL ON FUNCTION public.resolve_sale_taxes(uuid,jsonb,jsonb,timestamptz) TO service_role;
REVOKE ALL ON FUNCTION public.complete_sale(jsonb) FROM PUBLIC,anon;
GRANT  ALL ON FUNCTION public.complete_sale(jsonb) TO authenticated,service_role;
REVOKE ALL ON FUNCTION public.hold_sale(jsonb) FROM PUBLIC,anon;
GRANT  ALL ON FUNCTION public.hold_sale(jsonb) TO authenticated,service_role;
REVOKE ALL ON FUNCTION public.hold_sale_with_session(jsonb) FROM PUBLIC,anon;
GRANT  ALL ON FUNCTION public.hold_sale_with_session(jsonb) TO authenticated,service_role;

COMMIT;
