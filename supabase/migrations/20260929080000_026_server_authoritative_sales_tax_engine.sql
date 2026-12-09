-- Migration 026: Server-Authoritative Sales Tax / GST Engine
-- Description:
--   Establishes a robust, effective-dated tax rules schema, jurisdiction-aware tax resolution,
--   and integrates server-side tax calculation into complete_sale and hold_sale_with_session.
--
-- Business Tax Registration Policy:
--   - Under GST/VAT jurisprudence, businesses that are NOT registered for GST (gst_registered = false)
--     are legally prohibited from charging, collecting, or issuing invoices with GST/tax.
--   - Therefore, if gst_registered is false in business_commerce_profiles, the tax engine resolves
--     an effective tax rate of 0.0000% across all products, persisting tax_minor = 0 and
--     taxable_amount_minor = line_gross - line_discount.
--   - When gst_registered is true, the engine resolves product tax categories against effective-dated
--     tax rules for the business jurisdiction, calculates tax on the post-discount taxable amount,
--     applies deterministic minor-unit rounding (half-up), and sums item taxes into the sale total.

-- 1. Create Tax Rules Table
CREATE TABLE IF NOT EXISTS public.tax_rules (
    id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
    country_code text NOT NULL,                      -- ISO 3166-1 alpha-2, e.g. 'IN', 'US', 'GB', 'AE'
    tax_system text NOT NULL,                        -- e.g. 'GST — India', 'VAT', 'Sales Tax'
    tax_category text NOT NULL,                      -- e.g. 'Apparel Standard (12% GST)', 'Luxury Apparel (18% GST)', 'Export Zero-Rated (0% GST)'
    tax_rate numeric(6, 4) NOT NULL,                 -- e.g. 12.0000 for 12%, 18.0000 for 18%, 0.0000 for 0%
    tax_name text NOT NULL,                          -- Display label, e.g. 'GST 12%', 'GST 18%'
    description text,
    effective_from timestamptz DEFAULT now() NOT NULL,
    effective_to timestamptz,                        -- NULL indicates active indefinitely
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamptz DEFAULT now() NOT NULL,
    updated_at timestamptz DEFAULT now() NOT NULL,
    CONSTRAINT tax_rules_country_code_check CHECK (country_code ~ '^[A-Z]{2}$'),
    CONSTRAINT tax_rules_tax_rate_check CHECK (tax_rate >= 0 AND tax_rate <= 100)
);

ALTER TABLE public.tax_rules OWNER TO postgres;

-- Index for high-performance rule resolution
CREATE INDEX IF NOT EXISTS idx_tax_rules_lookup
ON public.tax_rules (country_code, tax_system, tax_category, is_active, effective_from);

-- 2. Add tax_rate_snapshot column to sale_items if missing
ALTER TABLE public.sale_items
ADD COLUMN IF NOT EXISTS tax_rate_snapshot numeric(6, 4) DEFAULT 0.0000;

-- 3. Row-Level Security for tax_rules
ALTER TABLE public.tax_rules ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "tax_rules_read_all_authenticated" ON public.tax_rules;
CREATE POLICY "tax_rules_read_all_authenticated"
ON public.tax_rules FOR SELECT
TO authenticated
USING (true);

DROP POLICY IF EXISTS "tax_rules_service_role_all" ON public.tax_rules;
CREATE POLICY "tax_rules_service_role_all"
ON public.tax_rules FOR ALL
TO service_role
USING (true)
WITH CHECK (true);

-- 4. Seed Canonical Tax Rules
-- GST - India (Country: IN)
INSERT INTO public.tax_rules (country_code, tax_system, tax_category, tax_rate, tax_name, description)
VALUES
    ('IN', 'GST — India', 'Apparel Standard (12% GST)', 12.0000, 'GST 12%', 'Standard GST on clothing and textiles'),
    ('IN', 'GST — India', 'Luxury Apparel (18% GST)', 18.0000, 'GST 18%', 'GST on luxury apparel and fine garments'),
    ('IN', 'GST — India', 'Export Zero-Rated (0% GST)', 0.0000, 'Zero Rate', 'Zero-rated export and non-taxable apparel'),
    ('IN', 'GST — India', 'standard', 12.0000, 'GST 12%', 'Default apparel GST'),
    ('IN', 'GST — India', 'apparel_standard', 12.0000, 'GST 12%', 'Normalized apparel standard GST'),
    ('IN', 'GST — India', 'luxury', 18.0000, 'GST 18%', 'Default luxury apparel GST'),
    ('IN', 'GST — India', 'luxury_apparel', 18.0000, 'GST 18%', 'Normalized luxury apparel GST'),
    ('IN', 'GST — India', 'exempt', 0.0000, 'Exempt', 'Exempt goods'),
    ('IN', 'GST — India', 'zero', 0.0000, 'Zero Rate', 'Zero rate goods'),
    ('AE', 'VAT', 'standard', 5.0000, 'VAT 5%', 'Standard UAE VAT'),
    ('GB', 'VAT', 'standard', 20.0000, 'VAT 20%', 'Standard UK VAT'),
    ('US', 'Sales Tax', 'standard', 0.0000, 'Sales Tax 0%', 'US Origin Sales Tax (Placeholder)')
ON CONFLICT DO NOTHING;

-- 5. Helper Function: Resolve Product Tax Rate
--    Returns tax_rate, tax_name, and is_registered status for a business + tax category.
CREATE OR REPLACE FUNCTION public.resolve_product_tax_rate(
    p_business_id uuid,
    p_tax_category text,
    p_at_time timestamptz DEFAULT now()
) RETURNS TABLE (
    tax_rate numeric(6, 4),
    tax_name text,
    is_registered boolean,
    tax_category_used text
)
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'public'
AS $$
declare
    v_country text;
    v_tax_system text;
    v_gst_registered boolean;
    v_rule record;
    v_norm_cat text := coalesce(trim(p_tax_category), 'standard');
begin
    -- 1. Fetch business jurisdiction and tax registration settings
    select
        b.country_code,
        coalesce(cp.tax_system, case when b.country_code = 'IN' then 'GST — India' else 'Standard' end),
        coalesce(cp.gst_registered, false)
    into
        v_country,
        v_tax_system,
        v_gst_registered
    from public.businesses b
    left join public.business_commerce_profiles cp on cp.business_id = b.id
    where b.id = p_business_id;

    if not found then
        raise exception 'Business % not found', p_business_id;
    end if;

    -- 2. GST-Registration Rule:
    --    If business is NOT tax/GST registered, it cannot collect tax by law.
    --    Return 0.0000% tax rate deterministically.
    if not v_gst_registered then
        return query select
            0.0000::numeric(6, 4),
            'Unregistered (0% Tax)'::text,
            false,
            v_norm_cat;
        return;
    end if;

    -- 3. Business is registered: Look up active effective-dated tax rule
    select
        tr.tax_rate,
        tr.tax_name,
        tr.tax_category
    into v_rule
    from public.tax_rules tr
    where tr.country_code = v_country
      and tr.tax_system = v_tax_system
      and (
          tr.tax_category = v_norm_cat
          or lower(trim(tr.tax_category)) = lower(v_norm_cat)
      )
      and tr.is_active = true
      and tr.effective_from <= coalesce(p_at_time, now())
      and (tr.effective_to is null or tr.effective_to > coalesce(p_at_time, now()))
    order by tr.effective_from desc
    limit 1;

    -- 4. Fuzzy fallback if exact category name wasn't found
    if v_rule is null then
        select
            tr.tax_rate,
            tr.tax_name,
            tr.tax_category
        into v_rule
        from public.tax_rules tr
        where tr.country_code = v_country
          and tr.tax_system = v_tax_system
          and (
              v_norm_cat ilike '%' || tr.tax_category || '%'
              or tr.tax_category ilike '%' || v_norm_cat || '%'
              or tr.tax_category = 'standard'
          )
          and tr.is_active = true
          and tr.effective_from <= coalesce(p_at_time, now())
          and (tr.effective_to is null or tr.effective_to > coalesce(p_at_time, now()))
        order by
            case when tr.tax_category = 'standard' then 2 else 1 end,
            tr.effective_from desc
        limit 1;
    end if;

    if v_rule is not null then
        return query select
            v_rule.tax_rate::numeric(6, 4),
            v_rule.tax_name,
            true,
            v_rule.tax_category;
    else
        -- If no rule matched, zero tax with registered flag
        return query select
            0.0000::numeric(6, 4),
            'Zero Tax'::text,
            true,
            v_norm_cat;
    end if;
end;
$$;

ALTER FUNCTION public.resolve_product_tax_rate(uuid, text, timestamptz) OWNER TO postgres;

-- 6. Batch Tax Calculation Function
--    Resolves line-item tax and computes total sale tax with deterministic minor-unit rounding.
CREATE OR REPLACE FUNCTION public.resolve_sale_taxes(
    p_business_id uuid,
    p_lines jsonb,
    p_discounts jsonb,
    p_at_time timestamptz DEFAULT now()
) RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path TO 'pg_catalog', 'public'
AS $$
declare
    v_line jsonb;
    v_line_index integer := 0;
    v_line_gross bigint;
    v_item_disc bigint;
    v_taxable_amount bigint;
    v_tax_category text;
    v_rate_rec record;
    v_line_tax bigint;
    v_line_total bigint;
    v_total_tax bigint := 0;
    v_out_lines jsonb := '[]'::jsonb;
    v_is_registered boolean := false;
begin
    if p_lines is null or jsonb_typeof(p_lines) <> 'array' then
        return jsonb_build_object(
            'tax_minor', 0,
            'gst_registered', false,
            'lines', '[]'::jsonb
        );
    end if;

    for v_line in select value from jsonb_array_elements(p_lines) loop
        v_line_index := v_line_index + 1;
        v_line_gross := coalesce((v_line->>'line_gross_minor')::bigint, 0);
        v_item_disc := coalesce((p_discounts->>(v_line_index - 1))::bigint, 0);

        -- Discount-before-tax: Tax is assessed strictly on the post-discount taxable amount
        v_taxable_amount := greatest(0, v_line_gross - v_item_disc);
        v_tax_category := coalesce(v_line->>'tax_category_snapshot', 'standard');

        -- Authoritative tax rate lookup
        select * into v_rate_rec
        from public.resolve_product_tax_rate(p_business_id, v_tax_category, p_at_time);

        v_is_registered := v_rate_rec.is_registered;

        -- Minor-unit rounding: standard half-up rounding to nearest integer paise/cents
        if v_rate_rec.tax_rate > 0 and v_taxable_amount > 0 then
            v_line_tax := round((v_taxable_amount::numeric * v_rate_rec.tax_rate) / 100.0)::bigint;
        else
            v_line_tax := 0;
        end if;

        v_line_total := v_taxable_amount + v_line_tax;
        v_total_tax := v_total_tax + v_line_tax;

        v_out_lines := v_out_lines || jsonb_build_array(jsonb_build_object(
            'product_id', v_line->>'product_id',
            'variant_id', v_line->>'variant_id',
            'sku_snapshot', v_line->>'sku_snapshot',
            'product_name_snapshot', v_line->>'product_name_snapshot',
            'variant_title_snapshot', v_line->>'variant_title_snapshot',
            'quantity', (v_line->>'quantity')::integer,
            'unit_price_minor', (v_line->>'unit_price_minor')::bigint,
            'unit_cost_minor', (v_line->>'unit_cost_minor')::bigint,
            'discount_minor', v_item_disc,
            'taxable_amount_minor', v_taxable_amount,
            'tax_minor', v_line_tax,
            'tax_rate_snapshot', v_rate_rec.tax_rate,
            'tax_category_snapshot', v_tax_category,
            'tax_name_snapshot', v_rate_rec.tax_name,
            'line_total_minor', v_line_total
        ));
    end loop;

    return jsonb_build_object(
        'tax_minor', v_total_tax,
        'gst_registered', v_is_registered,
        'lines', v_out_lines
    );
end;
$$;

ALTER FUNCTION public.resolve_sale_taxes(uuid, jsonb, jsonb, timestamptz) OWNER TO postgres;

CREATE OR REPLACE FUNCTION public.quote_sale_tax_and_total(
    p_business_id uuid,
    p_items jsonb,
    p_discount_type text DEFAULT 'none',
    p_discount_rate numeric DEFAULT 0,
    p_flat_minor bigint DEFAULT 0
) RETURNS jsonb
LANGUAGE plpgsql STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
declare
    v_resolved jsonb;
    v_subtotal_minor bigint;
    v_lines jsonb;
    v_quote jsonb;
    v_discount_minor bigint;
    v_discounts jsonb;
    v_tax_result jsonb;
    v_tax_minor bigint;
    v_total_minor bigint;
begin
    if p_business_id is null then
        raise exception 'business_id is required';
    end if;

    -- Enforce authentication & business membership
    perform public.require_business_access(p_business_id);

    -- Granular RBAC Check: sales.create
    if not public.has_business_permission(p_business_id, 'sales.create') then
        raise exception 'Permission denied: sales.create required' using errcode = '42501';
    end if;

    v_resolved := public.resolve_sale_lines(p_business_id, p_items);
    v_subtotal_minor := (v_resolved->>'subtotal_minor')::bigint;
    v_lines := v_resolved->'lines';

    v_quote := public.calculate_sale_discount(v_subtotal_minor, p_discount_type, p_discount_rate, p_flat_minor);
    v_discount_minor := (v_quote->>'discount_minor')::bigint;
    v_discounts := public.allocate_sale_line_discounts(v_lines, v_subtotal_minor, v_discount_minor);

    v_tax_result := public.resolve_sale_taxes(p_business_id, v_lines, v_discounts, now());
    v_tax_minor := (v_tax_result->>'tax_minor')::bigint;
    v_total_minor := v_subtotal_minor - v_discount_minor + v_tax_minor;

    return jsonb_build_object(
        'currency_code', v_resolved->>'currency_code',
        'subtotal_minor', v_subtotal_minor,
        'discount_minor', v_discount_minor,
        'taxable_amount_minor', v_subtotal_minor - v_discount_minor,
        'tax_minor', v_tax_minor,
        'total_minor', v_total_minor,
        'gst_registered', v_tax_result->'gst_registered',
        'lines', v_tax_result->'lines'
    );
end;
$$;

ALTER FUNCTION public.quote_sale_tax_and_total(uuid, jsonb, text, numeric, bigint) OWNER TO postgres;

-- 8. Replace complete_sale with Authoritative Server Tax Calculation
CREATE OR REPLACE FUNCTION public.complete_sale("payload" "jsonb") RETURNS "jsonb"
LANGUAGE "plpgsql"
SECURITY DEFINER
SET "search_path" TO 'pg_catalog', 'public'
AS $$
declare
    v_business_id uuid := (payload->>'business_id')::uuid;
    v_location_id uuid := nullif(payload->>'location_id', '')::uuid;
    v_customer_id uuid := nullif(payload->>'customer_id', '')::uuid;
    v_subtotal_minor bigint;
    v_discount_minor bigint;
    v_tax_minor bigint;
    v_total_minor bigint;
    v_currency_code text;
    v_discount_type text := coalesce(nullif(payload->>'discount_type', ''), 'none');
    v_discount_rate numeric := coalesce((payload->>'discount_rate')::numeric, 0);
    v_flat_minor bigint := coalesce((payload->>'discount_minor')::bigint, 0);
    v_note text := payload->>'note';
    v_idempotency_key text := nullif(trim(payload->>'idempotency_key'), '');
    v_requested_sale_id uuid := nullif(payload->>'sale_id', '')::uuid;
    v_items jsonb := case
        when payload->'items' is null or jsonb_typeof(payload->'items') <> 'array'
        then '[]'::jsonb
        else payload->'items'
    end;
    v_payments jsonb := case
        when payload->'payments' is null or jsonb_typeof(payload->'payments') <> 'array'
        then '[]'::jsonb
        else payload->'payments'
    end;
    v_resolved jsonb;
    v_lines jsonb;
    v_quote jsonb;
    v_line jsonb;
    v_discounts jsonb;
    v_tax_result jsonb;
    v_tax_lines jsonb;
    v_stock record;

    v_existing_sale record;
    v_sale_id uuid;
    v_sale_number text;
    v_seq integer;

    v_current_available integer;
    v_total_payments bigint := 0;
    v_payment jsonb;
    v_pay_amount bigint;
begin
    if v_business_id is null then
        raise exception 'business_id is required';
    end if;

    perform public.require_business_access(v_business_id);

    -- Granular RBAC Check: sales.create
    if not public.has_business_permission(v_business_id, 'sales.create') then
        raise exception 'Permission denied: sales.create required' using errcode = '42501';
    end if;

    if v_idempotency_key is not null then
        select * into v_existing_sale
        from public.sales
        where business_id = v_business_id
          and idempotency_key = v_idempotency_key
        limit 1;

        if v_existing_sale is not null and v_existing_sale.status = 'completed' then
            return jsonb_build_object(
                'success', true,
                'is_idempotent_replay', true,
                'sale_id', v_existing_sale.id,
                'sale_number', v_existing_sale.sale_number,
                'subtotal_minor', v_existing_sale.subtotal_minor,
                'discount_minor', v_existing_sale.discount_minor,
                'tax_minor', v_existing_sale.tax_minor,
                'total_minor', v_existing_sale.total_minor,
                'currency_code', v_existing_sale.currency_code,
                'completed_at', v_existing_sale.completed_at
            );
        end if;
    end if;

    if v_location_id is null then
        select id into v_location_id
        from public.locations
        where business_id = v_business_id
        order by created_at asc
        limit 1;
    elsif not exists (
        select 1
        from public.locations
        where id = v_location_id
          and business_id = v_business_id
    ) then
        raise exception 'Location is not available';
    end if;

    if v_location_id is null then
        raise exception 'No valid location found for this business. Configure a location before making sales.';
    end if;

    if v_customer_id is not null and not exists (
        select 1
        from public.customers
        where id = v_customer_id
          and business_id = v_business_id
    ) then
        raise exception 'Customer is not available';
    end if;

    if jsonb_array_length(v_items) = 0 then
        raise exception 'Cart is empty. Add at least one item to complete a sale.';
    end if;

    -- 1. Resolve canonical line items from catalog
    v_resolved := public.resolve_sale_lines(v_business_id, v_items);
    v_currency_code := v_resolved->>'currency_code';
    v_subtotal_minor := (v_resolved->>'subtotal_minor')::bigint;
    v_lines := v_resolved->'lines';

    -- 2. Allocate order-level discount
    v_quote := public.calculate_sale_discount(v_subtotal_minor, v_discount_type, v_discount_rate, v_flat_minor);
    v_discount_type := v_quote->>'discount_type';
    v_discount_rate := (v_quote->>'discount_rate')::numeric;
    v_discount_minor := (v_quote->>'discount_minor')::bigint;
    v_discounts := public.allocate_sale_line_discounts(v_lines, v_subtotal_minor, v_discount_minor);

    -- 3. Authoritative Server Tax Calculation (Discount-before-tax, deterministic minor rounding)
    v_tax_result := public.resolve_sale_taxes(v_business_id, v_lines, v_discounts, now());
    v_tax_minor := (v_tax_result->>'tax_minor')::bigint;
    v_tax_lines := v_tax_result->'lines';

    -- 4. Authoritative Total: subtotal - discount + tax
    v_total_minor := v_subtotal_minor - v_discount_minor + v_tax_minor;

    if v_total_minor < 0 then
        raise exception 'Sale total is not valid';
    end if;

    -- 5. Payment validation against authoritative total
    for v_payment in select * from jsonb_array_elements(v_payments) loop
        v_pay_amount := coalesce((v_payment->>'amount_minor')::bigint, 0);
        if v_pay_amount <= 0 then
            raise exception 'Payment amount must be greater than zero.';
        end if;
        v_total_payments := v_total_payments + v_pay_amount;
    end loop;

    if v_total_minor > 0 and jsonb_array_length(v_payments) = 0 then
        raise exception 'No payment method selected. Please choose a payment method.';
    end if;

    if v_total_payments <> v_total_minor then
        raise exception 'Total payments (%) must equal the sale total (%).', v_total_payments, v_total_minor;
    end if;

    -- 6. Check inventory availability
    for v_stock in
        select
            (line->>'variant_id')::uuid as variant_id,
            sum((line->>'quantity')::integer) as quantity,
            max(line->>'product_name_snapshot') as product_name
        from jsonb_array_elements(v_lines) line
        group by (line->>'variant_id')::uuid
    loop
        select available_qty into v_current_available
        from public.inventory_balances
        where business_id = v_business_id
          and location_id = v_location_id
          and variant_id = v_stock.variant_id
        for update;

        if v_current_available is null or v_current_available < v_stock.quantity then
            raise exception '% only has % units available. Reduce the quantity before completing this sale.',
                v_stock.product_name,
                coalesce(v_current_available, 0);
        end if;
    end loop;

    -- 7. Persist sale header
    if v_requested_sale_id is not null then
        select * into v_existing_sale
        from public.sales
        where id = v_requested_sale_id
          and business_id = v_business_id
        for update;

        if not found or v_existing_sale.status <> 'held' then
            raise exception 'Held sale not found';
        end if;

        v_sale_id := v_existing_sale.id;
        v_sale_number := v_existing_sale.sale_number;

        delete from public.sale_items where sale_id = v_sale_id;
        delete from public.sale_payments where sale_id = v_sale_id;

        update public.sales
        set location_id = v_location_id,
            customer_id = v_customer_id,
            status = 'completed',
            subtotal_minor = v_subtotal_minor,
            discount_minor = v_discount_minor,
            tax_minor = v_tax_minor,
            total_minor = v_total_minor,
            currency_code = v_currency_code,
            discount_type = v_discount_type,
            discount_rate = v_discount_rate,
            note = v_note,
            idempotency_key = v_idempotency_key,
            completed_at = now(),
            held_by = null,
            held_at = null
        where id = v_sale_id;
    else
        -- Acquire advisory lock scoped to (business_id, current year) to prevent duplicate
        -- sale_numbers under concurrent completions. The lock is released at end of transaction.
        perform pg_advisory_xact_lock(
            ('x' || substring(v_business_id::text, 1, 8))::bit(32)::int,
            extract(year from now())::int
        );

        -- Derive next sequence from the highest numeric suffix in existing sale_numbers.
        -- Format: 'TS-YYYY-NNNNNN'
        select coalesce(
            max(
                substring(sale_number from 'TS-[0-9]{4}-([0-9]+)')::int
            ), 0
        ) + 1 into v_seq
        from public.sales
        where business_id = v_business_id
          and sale_number like 'TS-' || to_char(now(), 'YYYY') || '-%';

        v_sale_number := 'TS-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq::text, 6, '0');

        insert into public.sales (
            business_id,
            location_id,
            customer_id,
            sale_number,
            status,
            subtotal_minor,
            discount_minor,
            tax_minor,
            total_minor,
            currency_code,
            discount_type,
            discount_rate,
            note,
            idempotency_key,
            created_by,
            completed_at
        ) values (
            v_business_id,
            v_location_id,
            v_customer_id,
            v_sale_number,
            'completed',
            v_subtotal_minor,
            v_discount_minor,
            v_tax_minor,
            v_total_minor,
            v_currency_code,
            v_discount_type,
            v_discount_rate,
            v_note,
            v_idempotency_key,
            auth.uid(),
            now()
        ) returning id into v_sale_id;
    end if;

    -- 8. Insert enriched sale items with server-authoritative tax snapshots
    for v_line in select value from jsonb_array_elements(v_tax_lines) loop
        insert into public.sale_items (
            sale_id,
            product_id,
            variant_id,
            sku_snapshot,
            product_name_snapshot,
            variant_title_snapshot,
            quantity,
            unit_price_minor,
            unit_cost_minor,
            discount_minor,
            taxable_amount_minor,
            tax_minor,
            tax_rate_snapshot,
            line_total_minor,
            tax_category_snapshot
        ) values (
            v_sale_id,
            (v_line->>'product_id')::uuid,
            (v_line->>'variant_id')::uuid,
            v_line->>'sku_snapshot',
            v_line->>'product_name_snapshot',
            v_line->>'variant_title_snapshot',
            (v_line->>'quantity')::integer,
            (v_line->>'unit_price_minor')::bigint,
            (v_line->>'unit_cost_minor')::bigint,
            (v_line->>'discount_minor')::bigint,
            (v_line->>'taxable_amount_minor')::bigint,
            (v_line->>'tax_minor')::bigint,
            (v_line->>'tax_rate_snapshot')::numeric,
            (v_line->>'line_total_minor')::bigint,
            v_line->>'tax_category_snapshot'
        );

        update public.inventory_balances
        set available_qty = available_qty - (v_line->>'quantity')::integer,
            updated_at = now()
        where business_id = v_business_id
          and location_id = v_location_id
          and variant_id = (v_line->>'variant_id')::uuid;

        insert into public.inventory_ledger (
            business_id,
            location_id,
            variant_id,
            event_type,
            quantity_delta,
            available_delta,
            committed_delta,
            damaged_delta,
            reference_type,
            reference_id,
            source,
            occurred_at,
            metadata,
            actor_id,
            created_at
        ) values (
            v_business_id,
            v_location_id,
            (v_line->>'variant_id')::uuid,
            'sale',
            -(v_line->>'quantity')::integer,
            -(v_line->>'quantity')::integer,
            0,
            0,
            'sale',
            v_sale_id,
            'sale',
            now(),
            jsonb_build_object(
                'sale_number', v_sale_number,
                'unit_price_cents', (v_line->>'unit_price_minor')::bigint,
                'sku', v_line->>'sku_snapshot',
                'product_name', v_line->>'product_name_snapshot'
            ),
            auth.uid(),
            now()
        );
    end loop;

    -- 9. Insert payments
    for v_payment in select * from jsonb_array_elements(v_payments) loop
        insert into public.sale_payments (
            sale_id,
            business_id,
            payment_method,
            amount_minor,
            currency_code,
            status,
            processing_type,
            reference_number,
            notes
        ) values (
            v_sale_id,
            v_business_id,
            v_payment->>'payment_method',
            (v_payment->>'amount_minor')::bigint,
            v_currency_code,
            'completed',
            coalesce(nullif(v_payment->>'processing_type', ''), 'recorded'),
            v_payment->>'reference_number',
            v_payment->>'notes'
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
$$;

ALTER FUNCTION public.complete_sale(jsonb) OWNER TO postgres;

-- 9. Replace hold_sale_with_session with Authoritative Tax Resolution
CREATE OR REPLACE FUNCTION public.hold_sale_with_session("payload" "jsonb") RETURNS "jsonb"
LANGUAGE "plpgsql"
SECURITY DEFINER
SET "search_path" TO 'pg_catalog', 'public'
AS $$
declare
    v_business_id uuid := (payload->>'business_id')::uuid;
    v_location_id uuid := nullif(payload->>'location_id', '')::uuid;
    v_customer_id uuid := nullif(payload->>'customer_id', '')::uuid;
    v_sale_id uuid := nullif(payload->>'sale_id', '')::uuid;
    v_subtotal_minor bigint;
    v_discount_minor bigint;
    v_tax_minor bigint;
    v_total_minor bigint;
    v_currency_code text;
    v_discount_type text := coalesce(nullif(payload->>'discount_type', ''), 'none');
    v_discount_rate numeric := coalesce((payload->>'discount_rate')::numeric, 0);
    v_flat_minor bigint := coalesce((payload->>'discount_minor')::bigint, 0);
    v_note text := nullif(trim(payload->>'note'), '');
    v_items jsonb := case
        when payload->'items' is null or jsonb_typeof(payload->'items') <> 'array'
        then '[]'::jsonb
        else payload->'items'
    end;
    v_resolved jsonb;
    v_lines jsonb;
    v_quote jsonb;
    v_line jsonb;
    v_discounts jsonb;
    v_tax_result jsonb;
    v_tax_lines jsonb;

    v_existing_sale record;
    v_sale_number text;
    v_seq integer;
    v_held_at timestamptz := now();
begin
    if v_business_id is null then
        raise exception 'business_id is required';
    end if;

    perform public.require_business_access(v_business_id);

    -- Granular RBAC Check: sales.hold
    if not public.has_business_permission(v_business_id, 'sales.hold') then
        raise exception 'Permission denied: sales.hold required' using errcode = '42501';
    end if;

    if v_location_id is null then
        select id into v_location_id
        from public.locations
        where business_id = v_business_id
        order by created_at asc
        limit 1;
    elsif not exists (
        select 1
        from public.locations
        where id = v_location_id
          and business_id = v_business_id
    ) then
        raise exception 'Location is not available';
    end if;

    if v_location_id is null then
        raise exception 'No valid location found for this business. Configure a location before holding a sale.';
    end if;

    if v_customer_id is not null and not exists (
        select 1
        from public.customers
        where id = v_customer_id
          and business_id = v_business_id
    ) then
        raise exception 'Customer is not available';
    end if;

    if jsonb_typeof(v_items) <> 'array' or jsonb_array_length(v_items) = 0 then
        raise exception 'Cart is empty. Add at least one item to hold a sale.';
    end if;

    v_resolved := public.resolve_sale_lines(v_business_id, v_items);
    v_currency_code := v_resolved->>'currency_code';
    v_subtotal_minor := (v_resolved->>'subtotal_minor')::bigint;
    v_lines := v_resolved->'lines';

    v_quote := public.calculate_sale_discount(v_subtotal_minor, v_discount_type, v_discount_rate, v_flat_minor);
    v_discount_type := v_quote->>'discount_type';
    v_discount_rate := (v_quote->>'discount_rate')::numeric;
    v_discount_minor := (v_quote->>'discount_minor')::bigint;
    v_discounts := public.allocate_sale_line_discounts(v_lines, v_subtotal_minor, v_discount_minor);

    v_tax_result := public.resolve_sale_taxes(v_business_id, v_lines, v_discounts, now());
    v_tax_minor := (v_tax_result->>'tax_minor')::bigint;
    v_tax_lines := v_tax_result->'lines';
    v_total_minor := v_subtotal_minor - v_discount_minor + v_tax_minor;

    if v_sale_id is not null then
        select * into v_existing_sale
        from public.sales
        where id = v_sale_id
          and business_id = v_business_id
        for update;

        if not found or v_existing_sale.status <> 'held' then
            raise exception 'Held sale not found';
        end if;

        v_sale_number := v_existing_sale.sale_number;

        update public.sales
        set location_id = v_location_id,
            customer_id = v_customer_id,
            subtotal_minor = v_subtotal_minor,
            discount_minor = v_discount_minor,
            tax_minor = v_tax_minor,
            total_minor = v_total_minor,
            currency_code = v_currency_code,
            discount_type = v_discount_type,
            discount_rate = v_discount_rate,
            note = v_note,
            held_by = auth.uid(),
            held_at = v_held_at
        where id = v_sale_id;

        delete from public.sale_items where sale_id = v_sale_id;
    else
        -- Acquire advisory lock scoped to (business_id, current year) to prevent duplicate
        -- sale_numbers under concurrent holds. Released at end of transaction.
        perform pg_advisory_xact_lock(
            ('x' || substring(v_business_id::text, 1, 8))::bit(32)::int,
            extract(year from now())::int
        );

        select coalesce(
            max(
                substring(sale_number from 'TS-[0-9]{4}-([0-9]+)')::int
            ), 0
        ) + 1 into v_seq
        from public.sales
        where business_id = v_business_id
          and sale_number like 'TS-' || to_char(now(), 'YYYY') || '-%';

        v_sale_number := 'TS-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq::text, 6, '0');

        insert into public.sales (
            business_id,
            location_id,
            customer_id,
            sale_number,
            status,
            subtotal_minor,
            discount_minor,
            tax_minor,
            total_minor,
            currency_code,
            discount_type,
            discount_rate,
            note,
            held_by,
            held_at
        ) values (
            v_business_id,
            v_location_id,
            v_customer_id,
            v_sale_number,
            'held',
            v_subtotal_minor,
            v_discount_minor,
            v_tax_minor,
            v_total_minor,
            v_currency_code,
            v_discount_type,
            v_discount_rate,
            v_note,
            auth.uid(),
            v_held_at
        ) returning id into v_sale_id;
    end if;

    for v_line in select value from jsonb_array_elements(v_tax_lines) loop
        insert into public.sale_items (
            sale_id,
            product_id,
            variant_id,
            sku_snapshot,
            product_name_snapshot,
            variant_title_snapshot,
            quantity,
            unit_price_minor,
            unit_cost_minor,
            discount_minor,
            taxable_amount_minor,
            tax_minor,
            tax_rate_snapshot,
            line_total_minor,
            tax_category_snapshot
        ) values (
            v_sale_id,
            (v_line->>'product_id')::uuid,
            (v_line->>'variant_id')::uuid,
            v_line->>'sku_snapshot',
            v_line->>'product_name_snapshot',
            v_line->>'variant_title_snapshot',
            (v_line->>'quantity')::integer,
            (v_line->>'unit_price_minor')::bigint,
            (v_line->>'unit_cost_minor')::bigint,
            (v_line->>'discount_minor')::bigint,
            (v_line->>'taxable_amount_minor')::bigint,
            (v_line->>'tax_minor')::bigint,
            (v_line->>'tax_rate_snapshot')::numeric,
            (v_line->>'line_total_minor')::bigint,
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
$$;

ALTER FUNCTION public.hold_sale_with_session(jsonb) OWNER TO postgres;

-- 10. Update get_sale_details to expose tax_rate_snapshot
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
    left join public.locations loc on loc.id = s.location_id
    left join public.customers c on c.id = s.customer_id
    left join public.profiles p on p.id = s.held_by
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

        if v_variant_in_tenant and v_item.quantity > v_available then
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

-- 11. Grants & Permissions
GRANT SELECT ON public.tax_rules TO authenticated;
GRANT ALL ON public.tax_rules TO service_role;

-- Internal helpers remain non-client-callable:
REVOKE ALL ON FUNCTION public.resolve_product_tax_rate(uuid, text, timestamptz) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.resolve_product_tax_rate(uuid, text, timestamptz) FROM anon;
REVOKE ALL ON FUNCTION public.resolve_product_tax_rate(uuid, text, timestamptz) FROM authenticated;
GRANT ALL ON FUNCTION public.resolve_product_tax_rate(uuid, text, timestamptz) TO service_role;

REVOKE ALL ON FUNCTION public.resolve_sale_taxes(uuid, jsonb, jsonb, timestamptz) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.resolve_sale_taxes(uuid, jsonb, jsonb, timestamptz) FROM anon;
REVOKE ALL ON FUNCTION public.resolve_sale_taxes(uuid, jsonb, jsonb, timestamptz) FROM authenticated;
GRANT ALL ON FUNCTION public.resolve_sale_taxes(uuid, jsonb, jsonb, timestamptz) TO service_role;

REVOKE ALL ON FUNCTION public.quote_sale_tax_and_total(uuid, jsonb, text, numeric, bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.quote_sale_tax_and_total(uuid, jsonb, text, numeric, bigint) FROM anon;
GRANT EXECUTE ON FUNCTION public.quote_sale_tax_and_total(uuid, jsonb, text, numeric, bigint) TO authenticated;
GRANT ALL ON FUNCTION public.quote_sale_tax_and_total(uuid, jsonb, text, numeric, bigint) TO service_role;

REVOKE ALL ON FUNCTION public.complete_sale(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.complete_sale(jsonb) FROM anon;
GRANT EXECUTE ON FUNCTION public.complete_sale(jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.complete_sale(jsonb) TO service_role;

REVOKE ALL ON FUNCTION public.hold_sale_with_session(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.hold_sale_with_session(jsonb) FROM anon;
GRANT EXECUTE ON FUNCTION public.hold_sale_with_session(jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.hold_sale_with_session(jsonb) TO service_role;

REVOKE ALL ON FUNCTION public.get_sale_details(uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_sale_details(uuid, uuid) FROM anon;
GRANT EXECUTE ON FUNCTION public.get_sale_details(uuid, uuid) TO authenticated;
GRANT ALL ON FUNCTION public.get_sale_details(uuid, uuid) TO service_role;

-- 12. Schema Invariant Block
-- Asserts that the public.sales table is in the correct shape for this migration.
-- Ghost columns (sequence_number, held_by_name, customer_name, customer_phone) must NOT exist.
-- Required columns (sale_number, held_by, held_at, tax_minor) MUST exist.
-- Any violation will abort this migration with an explicit error message.
DO $$
declare
    _bad_cols text[];
    _missing_cols text[];
    _col text;
begin
    -- Columns that must NOT be present (removed or never added)
    select array_agg(column_name::text)
    into _bad_cols
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'sales'
      and column_name in ('sequence_number', 'held_by_name', 'customer_name', 'customer_phone');

    if _bad_cols is not null and cardinality(_bad_cols) > 0 then
        raise exception
            'Schema invariant violation: public.sales contains unexpected ghost columns: [%]. '
            'These columns do not exist on production and must not be referenced by any RPC. '
            'Remove them before re-running this migration.',
            array_to_string(_bad_cols, ', ');
    end if;

    -- Columns that MUST be present
    foreach _col in array array['sale_number', 'held_by', 'held_at', 'tax_minor', 'subtotal_minor', 'total_minor']
    loop
        if not exists (
            select 1
            from information_schema.columns
            where table_schema = 'public'
              and table_name = 'sales'
              and column_name = _col
        ) then
            _missing_cols := coalesce(_missing_cols, '{}') || _col;
        end if;
    end loop;

    if _missing_cols is not null and cardinality(_missing_cols) > 0 then
        raise exception
            'Schema invariant violation: public.sales is missing required columns: [%]. '
            'Ensure prior migrations (020–022) have been applied before running 026.',
            array_to_string(_missing_cols, ', ');
    end if;
end;
$$;
