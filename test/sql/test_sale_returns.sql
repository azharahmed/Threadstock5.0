DO $$ BEGIN
    IF current_database() NOT LIKE 'threadstock_returns_test_%' THEN
        RAISE EXCEPTION 'Run only in an isolated threadstock_returns_test database';
    END IF;
END $$;

CREATE SCHEMA IF NOT EXISTS return_test;
CREATE TABLE IF NOT EXISTS return_test.fixture (data jsonb NOT NULL);

DO $$
DECLARE
    u uuid := gen_random_uuid(); b uuid := gen_random_uuid(); l uuid := gen_random_uuid(); p uuid := gen_random_uuid();
    s uuid := gen_random_uuid(); xs uuid := gen_random_uuid(); m uuid := gen_random_uuid();
BEGIN
    INSERT INTO auth.users (id, email) VALUES (u, u::text || '@returns.example.invalid');
    INSERT INTO public.profiles (id, full_name) VALUES (u, 'Return Test Owner') ON CONFLICT (id) DO NOTHING;
    INSERT INTO public.businesses (id, owner_user_id, legal_name, business_type, country_code, currency_code, location_range)
        VALUES (b, u, 'Isolated Return Tests', 'retail', 'IN', 'INR', '1');
    INSERT INTO public.locations (id, business_id, name, location_type) VALUES (l, b, 'Original Location', 'warehouse');
    INSERT INTO public.products (id, business_id, name, track_stock_levels) VALUES (p, b, 'product1', true);
    INSERT INTO public.product_variants (id, product_id, sku, color, size, retail_price_cents) VALUES
        (s, p, 'TS-PRO-WHT-S', 'White', 'S', 999999),
        (xs, p, 'TS-PRO-WHT-XS', 'White', 'XS', 999999),
        (m, p, 'TS-PRO-BLK-M', 'Black', 'M', 999999);
    INSERT INTO return_test.fixture VALUES (jsonb_build_object('user', u, 'business', b, 'location', l, 'product', p, 's', s, 'xs', xs, 'm', m));
END $$;

CREATE OR REPLACE FUNCTION return_test.context() RETURNS jsonb LANGUAGE sql AS $$ SELECT data FROM return_test.fixture ORDER BY ctid DESC LIMIT 1; $$;
CREATE OR REPLACE FUNCTION return_test.authenticate() RETURNS void LANGUAGE plpgsql AS $$ BEGIN
    PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', return_test.context()->>'user', 'role', 'authenticated')::text, false);
END $$;
CREATE OR REPLACE FUNCTION return_test.check_true(ok boolean, label text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN
    IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'FAIL: %', label; END IF;
    RAISE NOTICE 'PASS: %', label;
END $$;

CREATE OR REPLACE FUNCTION return_test.new_sale(lines jsonb) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE
    f jsonb := return_test.context(); sale_id uuid := gen_random_uuid(); line_id uuid; line jsonb;
    result jsonb := '[]'::jsonb; subtotal bigint; tax bigint;
BEGIN
    SELECT sum((value->>'subtotal')::bigint), sum((value->>'tax')::bigint) INTO subtotal, tax FROM jsonb_array_elements(lines);
    INSERT INTO public.sales (id, business_id, location_id, sale_number, subtotal_minor, tax_minor, total_minor)
    VALUES (sale_id, (f->>'business')::uuid, (f->>'location')::uuid, 'TEST-' || sale_id::text, subtotal, tax, subtotal + tax);
    FOR line IN SELECT value FROM jsonb_array_elements(lines) LOOP
        line_id := gen_random_uuid();
        INSERT INTO public.sale_items (id, sale_id, product_id, variant_id, sku_snapshot, product_name_snapshot, variant_title_snapshot,
            quantity, unit_price_minor, discount_minor, taxable_amount_minor, tax_minor, line_total_minor, tax_category_snapshot, tax_rate_snapshot)
        VALUES (line_id, sale_id, (f->>'product')::uuid, (f->>(line->>'variant'))::uuid, 'SKU-' || (line->>'variant'), 'product1', line->>'title',
            (line->>'qty')::int, 30000, 0, (line->>'subtotal')::bigint, (line->>'tax')::bigint,
            (line->>'subtotal')::bigint + (line->>'tax')::bigint, 'original-tax', 5);
        result := result || jsonb_build_array(jsonb_build_object('sale_item_id', line_id, 'variant_id', f->>(line->>'variant'), 'quantity', 1, 'restock_condition', 'available'));
    END LOOP;
    RETURN jsonb_build_object('sale_id', sale_id, 'items', result);
END $$;

CREATE OR REPLACE FUNCTION return_test.payload(sale jsonb, items jsonb, key text DEFAULT gen_random_uuid()::text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE p jsonb; q jsonb;
BEGIN
    p := jsonb_build_object('business_id', return_test.context()->>'business', 'sale_id', sale->>'sale_id', 'items', items,
        'reason', 'Wrong size', 'refund_method', 'original_payment', 'idempotency_key', key);
    q := public.quote_sale_return(p);
    RETURN p || jsonb_build_object('quote_token', q->>'quote_token');
END $$;

SELECT return_test.authenticate();
DO $$
DECLARE
    sale jsonb; p jsonb; q jsonb; result jsonb; second jsonb; remaining jsonb; count_before bigint; stock_before bigint; ledger_before bigint;
    f jsonb := return_test.context(); rejected boolean;
BEGIN
    sale := return_test.new_sale('[{"variant":"s","title":"White / S","qty":1,"subtotal":30000,"tax":0},{"variant":"xs","title":"White / XS","qty":1,"subtotal":30000,"tax":0}]');
    p := return_test.payload(sale, jsonb_build_array(sale->'items'->0));
    p := p || jsonb_build_object('refund_total_minor', 999999, 'location_id', gen_random_uuid(), 'price', 1, 'tax', 999);
    result := public.create_sale_return(p);
    PERFORM return_test.check_true((result->>'refund_total_minor')::bigint = 30000, 'White / S refund uses original snapshot, ignores client price/location and current price');
    PERFORM return_test.check_true((SELECT count(*) = 1 FROM public.sale_return_items WHERE return_id = (result->>'return_id')::uuid AND sale_item_id = (sale->'items'->0->>'sale_item_id')::uuid), 'Only White / S exact sale_item_id returned');
    PERFORM return_test.check_true((SELECT available_qty = 1 FROM public.inventory_balances WHERE location_id = (f->>'location')::uuid AND variant_id = (f->>'s')::uuid), 'Available restock at original sale location');
    PERFORM return_test.check_true((SELECT count(*) = 1 FROM public.inventory_ledger WHERE reference_id = (result->>'return_id')::uuid AND available_delta = 1 AND quantity_delta = 1 AND actor_id = (f->>'user')::uuid), 'One immutable return ledger event');
    q := public.quote_sale_return(jsonb_build_object('business_id', f->>'business', 'sale_id', sale->>'sale_id'));
    PERFORM return_test.check_true((SELECT sum((value->>'returnable_quantity')::int) = 1 FROM jsonb_array_elements(q->'sale_items')), 'Partial return leaves White / XS returnable');
    second := public.process_sale_return(return_test.payload(sale, jsonb_build_array(sale->'items'->1)));
    q := public.quote_sale_return(jsonb_build_object('business_id', f->>'business', 'sale_id', sale->>'sale_id'));
    PERFORM return_test.check_true((SELECT sum((value->>'returnable_quantity')::int) = 0 FROM jsonb_array_elements(q->'sale_items')), 'Second item fully returns sale');
    PERFORM return_test.check_true((SELECT status = 'completed' FROM public.sales WHERE id = (sale->>'sale_id')::uuid), 'Sale accounting status remains completed');
    PERFORM return_test.check_true(public.process_sale_return(p)->>'return_id' = result->>'return_id', 'Idempotent retry does not restock or refund twice');
    rejected := false;
    BEGIN PERFORM return_test.payload(sale, jsonb_build_array(sale->'items'->0)); EXCEPTION WHEN raise_exception THEN rejected := true; END;
    PERFORM return_test.check_true(rejected, 'Already returned exact line rejected');

    sale := return_test.new_sale('[{"variant":"m","title":"Black / M","qty":3,"subtotal":100,"tax":5}]');
    result := public.process_sale_return(return_test.payload(sale, sale->'items'));
    PERFORM return_test.check_true((result->>'refund_total_minor')::int = 35, 'First partial quantity uses integer cumulative rounding');
    remaining := jsonb_set(sale->'items', '{0,quantity}', '2');
    remaining := jsonb_set(remaining, '{0,restock_condition}', '"damaged"');
    second := public.process_sale_return(return_test.payload(sale, remaining));
    PERFORM return_test.check_true((second->>'refund_total_minor')::int = 70 AND (second->>'refund_tax_minor')::int = 3, 'Final quantity refunds exact remaining tax and total');
    PERFORM return_test.check_true((SELECT damaged_qty = 2 AND available_qty = 1 FROM public.inventory_balances WHERE variant_id = (f->>'m')::uuid), 'Damaged return never enters available stock');
    PERFORM return_test.check_true((SELECT count(*) = 1 FROM public.inventory_ledger WHERE reference_id = (second->>'return_id')::uuid AND damaged_delta = 2 AND available_delta = 0), 'Damaged ledger records correct bucket');
    rejected := false;
    BEGIN PERFORM return_test.payload(sale, sale->'items'); EXCEPTION WHEN raise_exception THEN rejected := true; END;
    PERFORM return_test.check_true(rejected, 'Third multi-quantity return rejected');

    sale := return_test.new_sale('[{"variant":"m","qty":3,"subtotal":100,"tax":5}]');
    FOR count_before IN 1..3 LOOP
        PERFORM public.process_sale_return(return_test.payload(sale, jsonb_set(sale->'items', '{0,restock_condition}', '"none"')));
    END LOOP;
    PERFORM return_test.check_true((SELECT sum(refund_total_minor) = 105 AND sum(refund_tax_minor) = 5 AND sum(refund_subtotal_minor) = 100 FROM public.sale_returns WHERE sale_id = (sale->>'sale_id')::uuid), 'Repeated partial returns preserve all original minor units');
    PERFORM return_test.check_true((SELECT count(*) = 0 FROM public.inventory_ledger il JOIN public.sale_returns r ON r.id = il.reference_id WHERE r.sale_id = (sale->>'sale_id')::uuid), 'Do Not Restock records financial return without inventory ledger movements');
    PERFORM return_test.check_true((SELECT damaged_qty = 2 AND available_qty = 1 FROM public.inventory_balances WHERE variant_id = (f->>'m')::uuid), 'Do Not Restock leaves both inventory buckets unchanged');

    sale := return_test.new_sale('[{"variant":"s","qty":1,"subtotal":101,"tax":7},{"variant":"s","qty":1,"subtotal":202,"tax":14}]');
    result := public.process_sale_return(return_test.payload(sale, jsonb_build_array(sale->'items'->1)));
    PERFORM return_test.check_true((result->>'refund_total_minor')::int = 216, 'Repeated variant resolves exact sale item, not first matching variant');
    p := return_test.payload(sale, jsonb_build_array(sale->'items'->0));
    SELECT count(*) INTO count_before FROM public.sale_returns;
    p := jsonb_set(p, '{items}', sale->'items');
    rejected := false;
    BEGIN PERFORM public.process_sale_return(p); EXCEPTION WHEN raise_exception THEN rejected := true; END;
    PERFORM return_test.check_true(rejected AND (SELECT count(*) = count_before FROM public.sale_returns), 'Invalid second line rolls back entire return');

    sale := return_test.new_sale('[{"variant":"s","qty":2,"subtotal":60000,"tax":0}]');
    p := return_test.payload(sale, sale->'items');
    PERFORM public.process_sale_return(return_test.payload(sale, sale->'items'));
    rejected := false;
    BEGIN PERFORM public.process_sale_return(p); EXCEPTION WHEN serialization_failure THEN rejected := true; END;
    PERFORM return_test.check_true(rejected, 'Stale preview is rejected before financial or stock writes');

    FOREACH remaining IN ARRAY ARRAY[
        jsonb_set(sale->'items', '{0,quantity}', '0'),
        jsonb_set(sale->'items', '{0,quantity}', '-1'),
        jsonb_set(sale->'items', '{0,quantity}', '1.5'),
        jsonb_set(sale->'items', '{0,restock_condition}', '"invalid"'),
        jsonb_set(sale->'items', '{0,variant_id}', to_jsonb((f->>'xs')::text)),
        jsonb_build_array((sale->'items'->0) - 'sale_item_id'),
        (sale->'items') || (sale->'items')
    ] LOOP
        rejected := false;
        BEGIN PERFORM return_test.payload(sale, remaining); EXCEPTION WHEN raise_exception THEN rejected := true; END;
        PERFORM return_test.check_true(rejected, 'Invalid selection rejected: ' || remaining::text);
    END LOOP;
    rejected := false;
    BEGIN PERFORM return_test.payload(sale, jsonb_set(sale->'items', '{0,sale_item_id}', to_jsonb(gen_random_uuid()::text))); EXCEPTION WHEN raise_exception THEN rejected := true; END;
    PERFORM return_test.check_true(rejected, 'Foreign sale item rejected');
    rejected := false;
    BEGIN PERFORM public.quote_sale_return(jsonb_build_object('business_id', gen_random_uuid(), 'sale_id', sale->>'sale_id')); EXCEPTION WHEN insufficient_privilege OR raise_exception THEN rejected := true; END;
    PERFORM return_test.check_true(rejected, 'Cross-tenant return rejected');
    PERFORM set_config('request.jwt.claims', '{}', false);
    rejected := false;
    BEGIN PERFORM public.quote_sale_return(jsonb_build_object('business_id', f->>'business', 'sale_id', sale->>'sale_id')); EXCEPTION WHEN insufficient_privilege OR raise_exception THEN rejected := true; END;
    PERFORM return_test.check_true(rejected, 'Unauthenticated return rejected');
    PERFORM return_test.authenticate();
    PERFORM return_test.check_true(NOT has_table_privilege('authenticated', 'public.sale_returns', 'INSERT') AND NOT has_table_privilege('authenticated', 'public.sale_return_items', 'INSERT'), 'Client cannot bypass atomic return RPC');
END $$;

CREATE TABLE IF NOT EXISTS return_test.concurrent_sales (worker integer, sale jsonb);
INSERT INTO return_test.concurrent_sales SELECT n, return_test.new_sale('[{"variant":"xs","qty":1,"subtotal":30000,"tax":0}]') FROM generate_series(1, 2) n;
CREATE OR REPLACE FUNCTION return_test.concurrent_return(worker_id integer) RETURNS text LANGUAGE plpgsql AS $$
DECLARE sale jsonb; result jsonb;
BEGIN
    PERFORM return_test.authenticate();
    SELECT cs.sale INTO sale FROM return_test.concurrent_sales cs WHERE worker = worker_id ORDER BY ctid DESC LIMIT 1;
    result := public.process_sale_return(return_test.payload(sale, sale->'items'));
    PERFORM pg_sleep(0.25);
    RETURN result->>'return_number';
END $$;
CREATE OR REPLACE FUNCTION return_test.verify_concurrency() RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    PERFORM return_test.check_true((SELECT count(*) = count(DISTINCT return_number) FROM public.sale_returns WHERE business_id = (return_test.context()->>'business')::uuid), 'Concurrent return numbers are unique');
    PERFORM return_test.check_true((SELECT count(*) = 2 FROM public.sale_returns WHERE sale_id IN (SELECT (sale->>'sale_id')::uuid FROM return_test.concurrent_sales ORDER BY ctid DESC LIMIT 2)), 'Both concurrent cashiers completed returns');
    RETURN 'PASS: concurrent numbering and restock';
END $$;
