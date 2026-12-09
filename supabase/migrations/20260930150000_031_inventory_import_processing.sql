-- ============================================================================
-- Migration: 031_inventory_import_processing
--
-- Authoritative server-side inventory import processing (F-01, F-03)
-- 1. Checks business access and 'inventory.import' permission
-- 2. Matches or creates categories, suppliers, and locations by name
-- 3. Groups rows into products by product name (case-insensitive)
-- 4. Creates variants with sku, barcode, attributes, and minor-unit prices
-- 5. Populates opening stock via inventory_balances and append-only inventory_ledger ('stock_in')
-- 6. Handles duplicates without multiplying stock or creating duplicate variants
-- 7. Records row-level results in inventory_import_rows and inventory_import_errors
-- 8. Updates inventory_import_jobs to 'completed' with accurate accepted/rejected counts
-- ============================================================================

BEGIN;

CREATE OR REPLACE FUNCTION public.process_inventory_import(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $func$
DECLARE
    v_job_id uuid := (payload->>'job_id')::uuid;
    v_business_id uuid := (payload->>'business_id')::uuid;
    v_skip_errors boolean := coalesce((payload->>'skip_errors')::boolean, true);
    v_rows jsonb := coalesce(payload->'rows', '[]'::jsonb);
    
    v_job record;
    v_row jsonb;
    v_row_num integer := 0;
    v_accepted_rows integer := 0;
    v_rejected_rows integer := 0;
    
    v_prod_name text;
    v_sku text;
    v_barcode text;
    v_color text;
    v_size text;
    v_material text;
    v_cat_name text;
    v_supp_name text;
    v_loc_name text;
    v_qty_str text;
    v_qty integer;
    v_cost_str text;
    v_retail_str text;
    v_cost_cents bigint;
    v_retail_cents bigint;
    
    v_cat_id uuid;
    v_supp_id uuid;
    v_target_loc_id uuid;
    v_prod_id uuid;
    v_var_id uuid;
    v_existing_barcode_var_id uuid;
    v_existing_balance record;
    v_is_new_variant boolean;
    v_err_msg text;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    IF v_job_id IS NULL THEN
        RAISE EXCEPTION 'job_id is required' USING ERRCODE = '22023';
    END IF;

    -- Enforce RBAC permission: inventory.import
    PERFORM public.require_business_access(v_business_id);
    IF NOT public.has_business_permission(v_business_id, 'inventory.import') THEN
        RAISE EXCEPTION 'Permission denied: inventory.import required' USING ERRCODE = '42501';
    END IF;

    -- Validate job exists and belongs to business
    SELECT * INTO v_job
    FROM public.inventory_import_jobs
    WHERE id = v_job_id AND business_id = v_business_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Import job not found' USING ERRCODE = '23503';
    END IF;

    -- Update job to importing
    UPDATE public.inventory_import_jobs
    SET status = 'importing',
        started_at = coalesce(started_at, now()),
        updated_at = now()
    WHERE id = v_job_id;

    -- Clean up previous run rows if job was retried
    DELETE FROM public.inventory_import_errors WHERE job_id = v_job_id;
    DELETE FROM public.inventory_import_rows WHERE job_id = v_job_id;

    -- Process rows
    FOR v_row IN SELECT value FROM jsonb_array_elements(v_rows) LOOP
        v_row_num := coalesce((v_row->>'row_number')::integer, v_row_num + 1);
        v_prod_name := trim(coalesce(v_row->>'product_name', ''));
        v_sku := trim(coalesce(v_row->>'sku', ''));
        v_barcode := nullif(trim(coalesce(v_row->>'barcode', '')), '');
        v_color := nullif(trim(coalesce(v_row->>'color', '')), '');
        v_size := nullif(trim(coalesce(v_row->>'size', '')), '');
        v_material := nullif(trim(coalesce(v_row->>'material', coalesce(v_row->>'fabric', ''))), '');
        v_cat_name := nullif(trim(coalesce(v_row->>'category', '')), '');
        v_supp_name := nullif(trim(coalesce(v_row->>'supplier', '')), '');
        v_loc_name := nullif(trim(coalesce(v_row->>'location', '')), '');
        v_qty_str := trim(coalesce(v_row->>'quantity', '0'));
        v_cost_str := trim(coalesce(v_row->>'cost_price', coalesce(v_row->>'cost', '')));
        v_retail_str := trim(coalesce(v_row->>'retail_price', coalesce(v_row->>'retail', '')));

        -- Validation: SKU and Product Name required
        v_err_msg := NULL;
        IF v_prod_name = '' AND v_sku = '' THEN
            v_err_msg := 'Missing product name and SKU';
        ELSIF v_sku = '' THEN
            v_err_msg := 'Missing SKU';
        ELSIF v_prod_name = '' THEN
            v_err_msg := 'Missing product name';
        END IF;

        -- Validate Quantity
        IF v_err_msg IS NULL THEN
            IF v_qty_str !~ '^-?[0-9,]+$' THEN
                v_err_msg := 'Invalid quantity';
            ELSE
                v_qty := replace(v_qty_str, ',', '')::integer;
                IF v_qty < 0 THEN
                    v_err_msg := 'Negative quantity';
                END IF;
            END IF;
        END IF;

        IF v_err_msg IS NOT NULL THEN
            IF v_skip_errors THEN
                INSERT INTO public.inventory_import_errors (job_id, business_id, severity, code, message)
                VALUES (v_job_id, v_business_id, 'error', 'ROW_VALIDATION_ERROR', 'Row ' || v_row_num || ': ' || v_err_msg);

                INSERT INTO public.inventory_import_rows (job_id, business_id, row_number, raw_payload, mapped_payload, status, error_message)
                VALUES (v_job_id, v_business_id, v_row_num, coalesce(v_row->'raw', v_row), v_row, 'error', v_err_msg);

                v_rejected_rows := v_rejected_rows + 1;
                CONTINUE;
            ELSE
                RAISE EXCEPTION 'Import row % error: %', v_row_num, v_err_msg;
            END IF;
        END IF;

        -- Parse Prices to minor units (paise/cents)
        v_cost_cents := 0;
        IF v_cost_str <> '' THEN
            v_cost_str := replace(v_cost_str, ',', '');
            IF v_cost_str ~ '^[0-9]+(\.[0-9]+)?$' THEN
                v_cost_cents := round(v_cost_str::numeric * 100)::bigint;
            END IF;
        END IF;

        v_retail_cents := 0;
        IF v_retail_str <> '' THEN
            v_retail_str := replace(v_retail_str, ',', '');
            IF v_retail_str ~ '^[0-9]+(\.[0-9]+)?$' THEN
                v_retail_cents := round(v_retail_str::numeric * 100)::bigint;
            END IF;
        END IF;

        -- 1. Match or Create Category
        v_cat_id := NULL;
        IF v_cat_name IS NOT NULL AND v_cat_name <> '' THEN
            SELECT id INTO v_cat_id FROM public.categories
            WHERE business_id = v_business_id AND lower(name) = lower(v_cat_name) LIMIT 1;
            IF v_cat_id IS NULL THEN
                INSERT INTO public.categories (business_id, name)
                VALUES (v_business_id, v_cat_name)
                ON CONFLICT (business_id, name) DO UPDATE SET updated_at = now()
                RETURNING id INTO v_cat_id;
            END IF;
        END IF;

        -- 2. Match or Create Supplier
        v_supp_id := NULL;
        IF v_supp_name IS NOT NULL AND v_supp_name <> '' THEN
            SELECT id INTO v_supp_id FROM public.suppliers
            WHERE business_id = v_business_id AND lower(name) = lower(v_supp_name) LIMIT 1;
            IF v_supp_id IS NULL THEN
                INSERT INTO public.suppliers (business_id, name, status)
                VALUES (v_business_id, v_supp_name, 'active')
                ON CONFLICT (business_id, name) DO UPDATE SET updated_at = now()
                RETURNING id INTO v_supp_id;
            END IF;
        END IF;

        -- 3. Match or Create Location
        v_target_loc_id := NULL;
        IF v_loc_name IS NOT NULL AND v_loc_name <> '' THEN
            SELECT id INTO v_target_loc_id FROM public.locations
            WHERE business_id = v_business_id AND lower(name) = lower(v_loc_name) LIMIT 1;
            IF v_target_loc_id IS NULL THEN
                INSERT INTO public.locations (business_id, name, location_type, status)
                VALUES (v_business_id, v_loc_name, 'retail_store', 'active')
                ON CONFLICT (business_id, name) DO UPDATE SET updated_at = now()
                RETURNING id INTO v_target_loc_id;
            END IF;
        ELSE
            SELECT id INTO v_target_loc_id FROM public.locations
            WHERE business_id = v_business_id AND status = 'active'
            ORDER BY created_at ASC LIMIT 1;
        END IF;

        -- 4. Match or Create Product
        SELECT id INTO v_prod_id FROM public.products
        WHERE business_id = v_business_id AND lower(name) = lower(v_prod_name) LIMIT 1;
        IF v_prod_id IS NULL THEN
            INSERT INTO public.products (
                business_id, name, category_id, supplier_id, status, track_stock_levels
            ) VALUES (
                v_business_id, v_prod_name, v_cat_id, v_supp_id, 'active', true
            )
            ON CONFLICT (business_id, name) DO UPDATE
                SET track_stock_levels = true,
                    category_id = coalesce(products.category_id, excluded.category_id),
                    supplier_id = coalesce(products.supplier_id, excluded.supplier_id),
                    updated_at = now()
            RETURNING id INTO v_prod_id;
        ELSE
            UPDATE public.products
            SET track_stock_levels = true,
                category_id = coalesce(category_id, v_cat_id),
                supplier_id = coalesce(supplier_id, v_supp_id),
                updated_at = now()
            WHERE id = v_prod_id;
        END IF;

        -- 5. Match or Create Variant
        v_is_new_variant := false;
        SELECT id INTO v_var_id FROM public.product_variants
        WHERE product_id = v_prod_id AND lower(sku) = lower(v_sku) LIMIT 1;

        IF v_var_id IS NULL THEN
            -- Check if SKU already exists under any product in this business
            SELECT pv.id INTO v_var_id
            FROM public.product_variants pv
            JOIN public.products p ON p.id = pv.product_id
            WHERE p.business_id = v_business_id AND lower(pv.sku) = lower(v_sku) LIMIT 1;
        END IF;

        IF v_barcode IS NOT NULL THEN
            SELECT pv.id INTO v_existing_barcode_var_id
            FROM public.product_variants pv
            WHERE pv.barcode = v_barcode LIMIT 1;
            IF v_existing_barcode_var_id IS NOT NULL AND (v_var_id IS NULL OR v_existing_barcode_var_id <> v_var_id) THEN
                v_barcode := NULL;
            END IF;
        END IF;

        IF v_var_id IS NULL THEN
            INSERT INTO public.product_variants (
                product_id, sku, barcode, color, size, material,
                cost_price_cents, retail_price_cents, status
            ) VALUES (
                v_prod_id, v_sku, v_barcode, v_color, v_size, v_material,
                v_cost_cents, v_retail_cents, 'active'
            )
            ON CONFLICT (product_id, sku) DO UPDATE
                SET cost_price_cents = CASE WHEN excluded.cost_price_cents > 0 THEN excluded.cost_price_cents ELSE product_variants.cost_price_cents END,
                    retail_price_cents = CASE WHEN excluded.retail_price_cents > 0 THEN excluded.retail_price_cents ELSE product_variants.retail_price_cents END,
                    color = coalesce(product_variants.color, excluded.color),
                    size = coalesce(product_variants.size, excluded.size),
                    material = coalesce(product_variants.material, excluded.material),
                    updated_at = now()
            RETURNING id INTO v_var_id;
            v_is_new_variant := true;
        ELSE
            -- Variant exists: update attributes without duplicating
            UPDATE public.product_variants
            SET cost_price_cents = CASE WHEN v_cost_cents > 0 THEN v_cost_cents ELSE cost_price_cents END,
                retail_price_cents = CASE WHEN v_retail_cents > 0 THEN v_retail_cents ELSE retail_price_cents END,
                color = coalesce(color, v_color),
                size = coalesce(size, v_size),
                material = coalesce(material, v_material),
                updated_at = now()
            WHERE id = v_var_id;
        END IF;

        -- 6. Opening stock & ledger event
        IF v_qty > 0 AND v_target_loc_id IS NOT NULL THEN
            SELECT * INTO v_existing_balance
            FROM public.inventory_balances
            WHERE business_id = v_business_id
              AND location_id = v_target_loc_id
              AND variant_id = v_var_id
            FOR UPDATE;

            IF NOT FOUND THEN
                INSERT INTO public.inventory_balances (
                    business_id, location_id, variant_id, available_qty, committed_qty, damaged_qty, created_at, updated_at
                ) VALUES (
                    v_business_id, v_target_loc_id, v_var_id, v_qty, 0, 0, now(), now()
                );

                INSERT INTO public.inventory_ledger (
                    business_id, location_id, variant_id,
                    event_type, quantity_delta, available_delta, committed_delta, damaged_delta,
                    reference_type, reference_id, source, occurred_at, metadata, actor_id, created_at
                ) VALUES (
                    v_business_id, v_target_loc_id, v_var_id,
                    'stock_in', v_qty, v_qty, 0, 0,
                    'inventory_import', v_job_id, 'import', now(),
                    jsonb_build_object(
                        'source_filename', v_job.source_filename,
                        'sku', v_sku,
                        'product_name', v_prod_name,
                        'unit_cost_cents', v_cost_cents,
                        'unit_retail_cents', v_retail_cents
                    ),
                    auth.uid(), now()
                );
            ELSE
                -- Balance row exists: if this is a re-import of the exact file, do not duplicate stock
                -- If available_qty is 0, initialize it
                IF v_existing_balance.available_qty = 0 THEN
                    UPDATE public.inventory_balances
                    SET available_qty = v_qty, updated_at = now()
                    WHERE id = v_existing_balance.id;

                    INSERT INTO public.inventory_ledger (
                        business_id, location_id, variant_id,
                        event_type, quantity_delta, available_delta, committed_delta, damaged_delta,
                        reference_type, reference_id, source, occurred_at, metadata, actor_id, created_at
                    ) VALUES (
                        v_business_id, v_target_loc_id, v_var_id,
                        'stock_in', v_qty, v_qty, 0, 0,
                        'inventory_import', v_job_id, 'import', now(),
                        jsonb_build_object(
                            'source_filename', v_job.source_filename,
                            'sku', v_sku,
                            'product_name', v_prod_name,
                            'unit_cost_cents', v_cost_cents,
                            'unit_retail_cents', v_retail_cents
                        ),
                        auth.uid(), now()
                    );
                END IF;
            END IF;
        END IF;

        -- Record row in inventory_import_rows
        INSERT INTO public.inventory_import_rows (
            job_id, business_id, row_number, raw_payload, mapped_payload, status, created_variant_id
        ) VALUES (
            v_job_id, v_business_id, v_row_num, coalesce(v_row->'raw', v_row), v_row, 'imported', v_var_id
        );

        v_accepted_rows := v_accepted_rows + 1;
    END LOOP;

    -- Finalize job status
    UPDATE public.inventory_import_jobs
    SET status = 'completed',
        accepted_rows = v_accepted_rows,
        rejected_rows = v_rejected_rows,
        completed_at = now(),
        updated_at = now()
    WHERE id = v_job_id;

    RETURN jsonb_build_object(
        'success', true,
        'job_id', v_job_id,
        'total_rows', v_accepted_rows + v_rejected_rows,
        'accepted_rows', v_accepted_rows,
        'rejected_rows', v_rejected_rows
    );
END;
$func$;

ALTER FUNCTION public.process_inventory_import(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.process_inventory_import(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.process_inventory_import(jsonb) FROM anon;
GRANT EXECUTE ON FUNCTION public.process_inventory_import(jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.process_inventory_import(jsonb) TO service_role;

-- ----------------------------------------------------------------------------
-- Postflight Invariants
-- ----------------------------------------------------------------------------
DO $$
BEGIN
    IF to_regprocedure('public.process_inventory_import(jsonb)') IS NULL THEN
        RAISE EXCEPTION 'Invariant check failed: process_inventory_import(jsonb) missing';
    END IF;
END;
$$;

COMMIT;
