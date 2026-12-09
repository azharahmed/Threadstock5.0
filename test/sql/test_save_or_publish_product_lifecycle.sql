-- ============================================================================
-- SQL Integration Tests for Save Draft -> Publish Product Lifecycle
-- Tests:
-- 1. Create draft returns product_id and draft status
-- 2. Subsequent Save Draft with product_id uses UPDATE (1 product row, same UUID)
-- 3. Publish with product_id uses UPDATE (status active, published_at set, no 23505)
-- 4. True duplicate name with product_id NULL throws 23505
-- 5. Opening stock is idempotent and not duplicated
-- ============================================================================

CREATE OR REPLACE FUNCTION pg_temp.run_save_or_publish_lifecycle_tests()
RETURNS TABLE(test_id text, test_name text, status text, detail text)
LANGUAGE plpgsql AS $suite$
declare
    v_b uuid := '6a03db49-181c-4fbf-9653-46d1ed7efd98'::uuid;
    v_owner uuid := '918f3f6f-5f77-457b-aa20-60334c7c90af'::uuid;
    v_loc uuid := '9e29a641-bd38-4759-8032-40fe8e14d613'::uuid;

    v_prod_name text := 'Lifecycle Test Product ' || substring(gen_random_uuid()::text from 1 for 6);
    v_prod_id uuid;
    v_res jsonb;
    v_prod_count integer;
    v_status text;
    v_published_at timestamptz;
    v_caught_23505 boolean := false;
    v_ledger_count integer;
begin
    -- Set auth context
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner::text, 'role', 'authenticated')::text, true);

    -- Ensure business and location exist
    insert into public.businesses (id, name, owner_id)
    values (v_b, 'Lifecycle Test Business', v_owner)
    on conflict (id) do nothing;

    insert into public.locations (id, business_id, name, location_type, status)
    values (v_loc, v_b, 'Main Warehouse', 'warehouse', 'active')
    on conflict (id) do nothing;

    -- ------------------------------------------------------------------------
    -- Test 1: First Save Draft creates a draft and returns product_id
    -- ------------------------------------------------------------------------
    begin
        select public.save_or_publish_product(
            jsonb_build_object(
                'business_id', v_b,
                'name', v_prod_name,
                'description', 'Draft description v1',
                'intent', 'save_draft',
                'action', 'save',
                'retail_price', 1500,
                'cost_price', 800,
                'track_stock_levels', true,
                'variants', jsonb_build_array(
                    jsonb_build_object(
                        'sku', 'LC-SKU-1',
                        'retail_price', 1500,
                        'cost_price', 800,
                        'option1_value', 'Black',
                        'option2_value', 'M'
                    )
                )
            )
        ) into v_res;

        v_prod_id := (v_res->>'product_id')::uuid;

        select p.status into v_status from public.products p where p.id = v_prod_id;

        if v_prod_id is not null and v_status = 'draft' then
            test_id := 'T1';
            test_name := 'Initial Save Draft creates draft record';
            status := 'PASS';
            detail := format('Product ID: %s, Status: %s', v_prod_id, v_status);
            return next;
        else
            test_id := 'T1';
            test_name := 'Initial Save Draft creates draft record';
            status := 'FAIL';
            detail := format('Unexpected product_id: %s or status: %s', v_prod_id, v_status);
            return next;
        end if;
    exception when others then
        test_id := 'T1';
        test_name := 'Initial Save Draft creates draft record';
        status := 'FAIL';
        detail := SQLERRM;
        return next;
    end;

    -- ------------------------------------------------------------------------
    -- Test 2: Repeat Save Draft with returned product_id updates in-place
    -- ------------------------------------------------------------------------
    begin
        select public.save_or_publish_product(
            jsonb_build_object(
                'business_id', v_b,
                'product_id', v_prod_id,
                'id', v_prod_id,
                'name', v_prod_name,
                'description', 'Draft description v2 modified',
                'intent', 'save_draft',
                'action', 'save',
                'retail_price', 1600,
                'cost_price', 850,
                'track_stock_levels', true,
                'variants', jsonb_build_array(
                    jsonb_build_object(
                        'sku', 'LC-SKU-1',
                        'retail_price', 1600,
                        'cost_price', 850,
                        'option1_value', 'Black',
                        'option2_value', 'M'
                    )
                )
            )
        ) into v_res;

        select count(*) into v_prod_count from public.products where business_id = v_b and name = v_prod_name;
        select p.status into v_status from public.products p where p.id = v_prod_id;

        if v_prod_count = 1 and v_status = 'draft' and (v_res->>'product_id')::uuid = v_prod_id then
            test_id := 'T2';
            test_name := 'Repeat Save Draft reuses product_id without duplicate row';
            status := 'PASS';
            detail := format('Count = %s, Product ID preserved: %s', v_prod_count, v_prod_id);
            return next;
        else
            test_id := 'T2';
            test_name := 'Repeat Save Draft reuses product_id without duplicate row';
            status := 'FAIL';
            detail := format('Count = %s, expected 1. Returned: %s', v_prod_count, v_res);
            return next;
        end if;
    exception when others then
        test_id := 'T2';
        test_name := 'Repeat Save Draft reuses product_id without duplicate row';
        status := 'FAIL';
        detail := SQLERRM;
        return next;
    end;

    -- ------------------------------------------------------------------------
    -- Test 3: Publish existing draft updates row to active, sets published_at, no 23505
    -- ------------------------------------------------------------------------
    begin
        select public.save_or_publish_product(
            jsonb_build_object(
                'business_id', v_b,
                'product_id', v_prod_id,
                'id', v_prod_id,
                'name', v_prod_name,
                'description', 'Draft description published',
                'intent', 'publish',
                'action', 'publish',
                'location_id', v_loc,
                'initial_stock', 20,
                'retail_price', 1600,
                'cost_price', 850,
                'track_stock_levels', true,
                'variants', jsonb_build_array(
                    jsonb_build_object(
                        'sku', 'LC-SKU-1',
                        'retail_price', 1600,
                        'cost_price', 850,
                        'option1_value', 'Black',
                        'option2_value', 'M',
                        'initial_stock', 20
                    )
                )
            )
        ) into v_res;

        select count(*) into v_prod_count from public.products where business_id = v_b and name = v_prod_name;
        select p.status, p.published_at into v_status, v_published_at from public.products p where p.id = v_prod_id;

        if v_prod_count = 1 and v_status in ('active', 'published') and v_published_at is not null then
            test_id := 'T3';
            test_name := 'Publish existing draft updates row and sets published_at';
            status := 'PASS';
            detail := format('Count = %s, Status: %s, PublishedAt: %s', v_prod_count, v_status, v_published_at);
            return next;
        else
            test_id := 'T3';
            test_name := 'Publish existing draft updates row and sets published_at';
            status := 'FAIL';
            detail := format('Count: %s, Status: %s, PublishedAt: %s', v_prod_count, v_status, v_published_at);
            return next;
        end if;
    exception when others then
        test_id := 'T3';
        test_name := 'Publish existing draft updates row and sets published_at';
        status := 'FAIL';
        detail := SQLERRM;
        return next;
    end;

    -- ------------------------------------------------------------------------
    -- Test 4: Genuine duplicate product name with product_id NULL throws 23505
    -- ------------------------------------------------------------------------
    begin
        v_caught_23505 := false;
        select public.save_or_publish_product(
            jsonb_build_object(
                'business_id', v_b,
                'name', v_prod_name,
                'intent', 'publish',
                'action', 'publish'
            )
        ) into v_res;
    exception when unique_violation then
        v_caught_23505 := true;
    when others then
        v_caught_23505 := false;
    end;

    if v_caught_23505 then
        test_id := 'T4';
        test_name := 'True duplicate name on new product correctly triggers 23505';
        status := 'PASS';
        detail := 'PostgreSQL 23505 unique constraint strictly maintained';
        return next;
    else
        test_id := 'T4';
        test_name := 'True duplicate name on new product correctly triggers 23505';
        status := 'FAIL';
        detail := 'Expected 23505 unique_violation was not raised';
        return next;
    end if;

    -- ------------------------------------------------------------------------
    -- Test 5: Opening stock idempotency
    -- ------------------------------------------------------------------------
    begin
        -- Count ledger movements for the product variants
        select count(*) into v_ledger_count
        from public.stock_ledger
        where business_id = v_b and movement_type = 'opening_stock'
          and variant_id in (select id from public.product_variants where product_id = v_prod_id);

        -- Re-publish the same product with initial_stock specified
        select public.save_or_publish_product(
            jsonb_build_object(
                'business_id', v_b,
                'product_id', v_prod_id,
                'id', v_prod_id,
                'name', v_prod_name,
                'intent', 'publish',
                'action', 'publish',
                'location_id', v_loc,
                'initial_stock', 20
            )
        ) into v_res;

        declare
            v_ledger_count_after integer;
        begin
            select count(*) into v_ledger_count_after
            from public.stock_ledger
            where business_id = v_b and movement_type = 'opening_stock'
              and variant_id in (select id from public.product_variants where product_id = v_prod_id);

            if v_ledger_count_after = v_ledger_count then
                test_id := 'T5';
                test_name := 'Opening stock movements are idempotent and not duplicated';
                status := 'PASS';
                detail := format('Ledger movements before: %s, after: %s', v_ledger_count, v_ledger_count_after);
                return next;
            else
                test_id := 'T5';
                test_name := 'Opening stock movements are idempotent and not duplicated';
                status := 'FAIL';
                detail := format('Ledger movements duplicated: %s -> %s', v_ledger_count, v_ledger_count_after);
                return next;
            end if;
        end;
    exception when others then
        test_id := 'T5';
        test_name := 'Opening stock movements are idempotent and not duplicated';
        status := 'FAIL';
        detail := SQLERRM;
        return next;
    end;

end;
$suite$;
