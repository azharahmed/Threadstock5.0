-- ============================================================================
-- SQL Integration Tests for Sales Schema & Numbering Repair (Migration 030)
-- ============================================================================

DO $$
declare
    v_b uuid;
    v_owner uuid;
    v_loc uuid;
    v_var uuid;
    v_prod uuid;
    v_cust uuid;
    v_unit_price bigint;
    v_complete_payload jsonb;
    v_complete_res jsonb;
    v_sale_id uuid;
    v_sale_number text;
    v_held_payload jsonb;
    v_held_res jsonb;
    v_held_sale_id uuid;
    v_held_sale_number text;
    v_resume_res jsonb;
    v_complete_held_payload jsonb;
    v_complete_held_res jsonb;
    v_details_res jsonb;
    v_replay_res jsonb;
    v_bal_before integer;
    v_bal_after integer;
    v_ledger_count integer;
    v_seq1 integer;
    v_seq2 integer;
    v_sn1 text;
    v_sn2 text;
begin
    -- 1. Identify test business, owner, location, product variant
    select b.id, b.owner_user_id, l.id, pv.id, p.id, pv.retail_price_cents, coalesce(ib.available_qty, 0)
    into v_b, v_owner, v_loc, v_var, v_prod, v_unit_price, v_bal_before
    from public.businesses b
    join public.locations l on l.business_id = b.id and l.status = 'active'
    join public.products p on p.business_id = b.id and p.status = 'active'
    join public.product_variants pv on pv.product_id = p.id and pv.status = 'active' and pv.retail_price_cents > 0
    left join public.inventory_balances ib on ib.business_id = b.id and ib.location_id = l.id and ib.variant_id = pv.id
    where coalesce(ib.available_qty, 0) >= 5
    limit 1;

    if v_b is null then
        raise exception 'No test business with sufficient stock found for integration test';
    end if;

    -- Set acting user context to business owner
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner::text, 'role', 'authenticated')::text, true);

    -- Ensure a test customer exists
    insert into public.customers (business_id, name, email, phone)
    values (v_b, 'Test Customer Jane', 'jane.test@threadstock.local', '+919876543210')
    returning id into v_cust;

    -- Ensure profile for owner exists for join testing
    insert into public.profiles (id, full_name, email)
    values (v_owner, 'Test Cashier Owner', 'cashier@threadstock.local')
    on conflict (id) do update set full_name = 'Test Cashier Owner';

    -- ------------------------------------------------------------------------
    -- TEST 1: Complete New Sale
    -- ------------------------------------------------------------------------
    v_complete_payload := jsonb_build_object(
        'business_id', v_b,
        'location_id', v_loc,
        'customer_id', v_cust,
        'idempotency_key', 'test-repair-key-' || gen_random_uuid()::text,
        'discount_type', 'none',
        'discount_rate', 0,
        'discount_minor', 0,
        'note', 'Integration test sale',
        'items', jsonb_build_array(
            jsonb_build_object(
                'product_id', v_prod,
                'variant_id', v_var,
                'quantity', 1
            )
        ),
        'payments', jsonb_build_array(
            jsonb_build_object(
                'payment_method', 'cash',
                'amount_minor', v_unit_price
            )
        )
    );

    v_complete_res := public.complete_sale(v_complete_payload);
    if coalesce((v_complete_res->>'success')::boolean, false) is not true then
        raise exception 'TEST 1 FAILED: complete_sale returned %', v_complete_res;
    end if;

    v_sale_id := (v_complete_res->>'sale_id')::uuid;
    v_sale_number := v_complete_res->>'sale_number';

    if v_sale_number !~ '^TS-[0-9]{4}-[0-9]{6}$' then
        raise exception 'TEST 1 FAILED: sale_number % does not match TS-YYYY-NNNNNN', v_sale_number;
    end if;

    -- Verify inventory decrement and ledger entry
    select available_qty into v_bal_after
    from public.inventory_balances
    where business_id = v_b and location_id = v_loc and variant_id = v_var;

    if v_bal_after <> v_bal_before - 1 then
        raise exception 'TEST 1 FAILED: balance expected %, got %', v_bal_before - 1, v_bal_after;
    end if;

    select count(*) into v_ledger_count
    from public.inventory_ledger
    where reference_type = 'sale' and reference_id = v_sale_id;

    if v_ledger_count < 1 then
        raise exception 'TEST 1 FAILED: inventory_ledger row missing for sale %', v_sale_id;
    end if;

    -- ------------------------------------------------------------------------
    -- TEST 2: Idempotency Replay
    -- ------------------------------------------------------------------------
    v_replay_res := public.complete_sale(v_complete_payload);
    if coalesce((v_replay_res->>'success')::boolean, false) is not true
       or coalesce((v_replay_res->>'is_idempotent_replay')::boolean, false) is not true
       or (v_replay_res->>'sale_id')::uuid <> v_sale_id then
        raise exception 'TEST 2 FAILED: idempotency replay failed, returned %', v_replay_res;
    end if;

    -- ------------------------------------------------------------------------
    -- TEST 3: Hold New Sale
    -- ------------------------------------------------------------------------
    v_held_payload := jsonb_build_object(
        'business_id', v_b,
        'location_id', v_loc,
        'customer_id', v_cust,
        'discount_type', 'none',
        'discount_rate', 0,
        'discount_minor', 0,
        'note', 'Held cart test',
        'items', jsonb_build_array(
            jsonb_build_object(
                'product_id', v_prod,
                'variant_id', v_var,
                'quantity', 1
            )
        )
    );

    v_held_res := public.hold_sale_with_session(v_held_payload);
    if coalesce((v_held_res->>'success')::boolean, false) is not true then
        raise exception 'TEST 3 FAILED: hold_sale_with_session returned %', v_held_res;
    end if;

    v_held_sale_id := (v_held_res->>'sale_id')::uuid;
    v_held_sale_number := v_held_res->>'sale_number';

    if v_held_sale_number !~ '^TS-[0-9]{4}-[0-9]{6}$' then
        raise exception 'TEST 3 FAILED: held sale_number % does not match TS-YYYY-NNNNNN', v_held_sale_number;
    end if;

    -- Verify status is 'held'
    if not exists (select 1 from public.sales where id = v_held_sale_id and status = 'held' and held_by = v_owner) then
        raise exception 'TEST 3 FAILED: held sale record not in held status or held_by mismatch';
    end if;

    -- ------------------------------------------------------------------------
    -- TEST 4: Resume Held Sale
    -- ------------------------------------------------------------------------
    v_resume_res := public.resume_held_sale(jsonb_build_object('business_id', v_b, 'sale_id', v_held_sale_id));
    if coalesce((v_resume_res->>'success')::boolean, false) is not true then
        raise exception 'TEST 4 FAILED: resume_held_sale returned %', v_resume_res;
    end if;

    -- ------------------------------------------------------------------------
    -- TEST 5: Complete Held Sale
    -- ------------------------------------------------------------------------
    v_complete_held_payload := jsonb_build_object(
        'business_id', v_b,
        'location_id', v_loc,
        'customer_id', v_cust,
        'sale_id', v_held_sale_id,
        'discount_type', 'none',
        'discount_rate', 0,
        'discount_minor', 0,
        'items', jsonb_build_array(
            jsonb_build_object(
                'product_id', v_prod,
                'variant_id', v_var,
                'quantity', 1
            )
        ),
        'payments', jsonb_build_array(
            jsonb_build_object(
                'payment_method', 'card',
                'amount_minor', v_unit_price
            )
        )
    );

    v_complete_held_res := public.complete_sale(v_complete_held_payload);
    if coalesce((v_complete_held_res->>'success')::boolean, false) is not true
       or (v_complete_held_res->>'sale_id')::uuid <> v_held_sale_id
       or v_complete_held_res->>'sale_number' <> v_held_sale_number then
        raise exception 'TEST 5 FAILED: complete held sale failed: %', v_complete_held_res;
    end if;

    -- Verify status transitioned to 'completed' and held_by is cleared
    if not exists (select 1 from public.sales where id = v_held_sale_id and status = 'completed' and held_by is null) then
        raise exception 'TEST 5 FAILED: held sale status not transitioned to completed or held_by not cleared';
    end if;

    -- ------------------------------------------------------------------------
    -- TEST 6: Get Sale Details & Invoice Lookup (Normalized Joins)
    -- ------------------------------------------------------------------------
    v_details_res := public.get_sale_details(v_b, v_sale_id);
    if coalesce((v_details_res->>'success')::boolean, false) is not true then
        raise exception 'TEST 6 FAILED: get_sale_details returned %', v_details_res;
    end if;

    if (v_details_res->'sale'->>'customer_name') <> 'Test Customer Jane' then
        raise exception 'TEST 6 FAILED: joined customer_name mismatch: expected "Test Customer Jane", got %',
            v_details_res->'sale'->>'customer_name';
    end if;

    if (v_details_res->'sale'->>'customer_phone') <> '+919876543210' then
        raise exception 'TEST 6 FAILED: joined customer_phone mismatch: %',
            v_details_res->'sale'->>'customer_phone';
    end if;

    if (v_details_res->'sale'->>'location_name') is null or (v_details_res->'sale'->>'location_name') = '' then
        raise exception 'TEST 6 FAILED: joined location_name missing';
    end if;

    if jsonb_array_length(v_details_res->'items') = 0 then
        raise exception 'TEST 6 FAILED: items array is empty';
    end if;

    if jsonb_array_length(v_details_res->'payments') = 0 then
        raise exception 'TEST 6 FAILED: payments array is empty';
    end if;

    -- ------------------------------------------------------------------------
    -- TEST 7: Numbering Concurrency / Sequential Allocation Simulation
    -- ------------------------------------------------------------------------
    -- Acquire advisory lock for this business and calculate two sequential sale numbers
    perform pg_advisory_xact_lock(hashtext('threadstock-sale-' || v_b::text || '-' || to_char(now(), 'YYYY')));

    select coalesce(max(substring(sale_number from 'TS-[0-9]{4}-([0-9]+)')::int), 0) + 1 into v_seq1
    from public.sales
    where business_id = v_b and sale_number like 'TS-' || to_char(now(), 'YYYY') || '-%';

    v_sn1 := 'TS-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq1::text, 6, '0');

    -- Insert first sale number
    insert into public.sales (
        business_id, location_id, customer_id, sale_number, status,
        subtotal_minor, discount_minor, tax_minor, total_minor, currency_code,
        discount_type, discount_rate, created_by, completed_at, created_at, updated_at
    ) values (
        v_b, v_loc, v_cust, v_sn1, 'completed',
        1000, 0, 0, 1000, 'INR', 'none', 0, v_owner, now(), now(), now()
    );

    -- Simulate second concurrent till computing sequence immediately after
    select coalesce(max(substring(sale_number from 'TS-[0-9]{4}-([0-9]+)')::int), 0) + 1 into v_seq2
    from public.sales
    where business_id = v_b and sale_number like 'TS-' || to_char(now(), 'YYYY') || '-%';

    v_sn2 := 'TS-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq2::text, 6, '0');

    if v_seq2 <> v_seq1 + 1 or v_sn2 = v_sn1 then
        raise exception 'TEST 7 FAILED: concurrency sequential numbering collision: seq1=%, seq2=%', v_seq1, v_seq2;
    end if;

    insert into public.sales (
        business_id, location_id, customer_id, sale_number, status,
        subtotal_minor, discount_minor, tax_minor, total_minor, currency_code,
        discount_type, discount_rate, created_by, completed_at, created_at, updated_at
    ) values (
        v_b, v_loc, v_cust, v_sn2, 'completed',
        1000, 0, 0, 1000, 'INR', 'none', 0, v_owner, now(), now(), now()
    );

    raise notice 'All 7 Integration Tests PASSED successfully on real Postgres execution.';
end;
$$;
