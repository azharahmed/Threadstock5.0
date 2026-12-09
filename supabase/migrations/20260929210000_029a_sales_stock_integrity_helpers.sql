-- ============================================================================
-- Migration: 029_sales_stock_integrity_repair  (Part A / 2)
-- Issues 1-5 of the Sales Integrity Audit.
-- ============================================================================
BEGIN;

-- SCHEMA INVARIANT VALIDATION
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
    raise notice 'Migration 029: invariants OK';
end;
$$;

-- 1. resolve_sale_lines: add track_stock_levels to every output line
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

-- 2. resolve_sale_taxes: pass track_stock_levels through to output lines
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

COMMIT;
