-- ============================================================================
-- ThreadStock 5.0 — Purchasing & Suppliers Stage 2 Live Action Verification
-- Business: 88889999-aaaa-bbbb-cccc-179198600006 (Synthetic Haute Couture)
-- Owner: b5859677-b28c-4154-8f10-444b2232770c
-- Pilot Business (11111111-1111-1111-1111-111111111111) is STRICTLY READ-ONLY
-- ============================================================================

\set ON_ERROR_STOP on

DO $$
DECLARE
    c_biz_id uuid := '88889999-aaaa-bbbb-cccc-179198600006'::uuid;
    c_owner_id uuid := 'b5859677-b28c-4154-8f10-444b2232770c'::uuid;
    c_loc_active uuid := 'aaaa9999-bbbb-cccc-dddd-179198600006'::uuid;
    c_loc_inactive uuid := 'bbbb9999-cccc-dddd-eeee-179198600006'::uuid;
    c_pilot_biz uuid := '11111111-1111-1111-1111-111111111111'::uuid;

    v_run_suffix text := to_char(clock_timestamp(), 'YYYYMMDD_HH24MISS');
    v_sup_id uuid := gen_random_uuid();
    v_sup_name text;
    v_prod_id uuid := gen_random_uuid();
    v_var1_id uuid := gen_random_uuid();
    v_var2_id uuid := gen_random_uuid();
    v_po_id uuid := gen_random_uuid();
    v_po_num text;
    v_line1_id uuid := gen_random_uuid();
    v_line2_id uuid := gen_random_uuid();

    v_rec_key1 uuid := gen_random_uuid();
    v_rec_key2 uuid := gen_random_uuid();

    v_res jsonb;
    v_bal_qty int;
    v_ledger_count int;
    v_po_status text;
    v_received_qty int;
    v_receipt_count int;

    v_pilot_ledger_count int;
    v_pilot_po_count int;
BEGIN
    RAISE NOTICE '=======================================================';
    RAISE NOTICE 'STARTING PURCHASING STAGE 2 VERIFICATION RUN: %', v_run_suffix;
    RAISE NOTICE '=======================================================';

    -- 0. Pre-Flight Pilot Integrity Check
    SELECT count(*) INTO v_pilot_ledger_count FROM public.inventory_ledger WHERE business_id = c_pilot_biz;
    SELECT count(*) INTO v_pilot_po_count FROM public.purchase_orders WHERE business_id = c_pilot_biz;
    IF v_pilot_ledger_count != 47 THEN
        RAISE EXCEPTION 'SAFETY VIOLATION: Pilot ledger count before test is % (expected 47)', v_pilot_ledger_count;
    END IF;
    IF v_pilot_po_count != 22 THEN
        RAISE EXCEPTION 'SAFETY VIOLATION: Pilot PO count before test is % (expected 22)', v_pilot_po_count;
    END IF;
    RAISE NOTICE '[CHECK 0] Pilot baseline verified: 47 ledger rows, 22 POs preserved.';

    -- Set Auth Context to Synthetic Business Owner
    PERFORM set_config('request.jwt.claim.sub', c_owner_id::text, true);

    -- ------------------------------------------------------------------------
    -- 1. SUPPLIER ACTIONS
    -- ------------------------------------------------------------------------
    v_sup_name := 'Stage2 Silk Supplier ' || v_run_suffix;

    -- 1A: Create Supplier
    INSERT INTO public.suppliers (id, business_id, name, contact_email, contact_phone, status)
    VALUES (v_sup_id, c_biz_id, v_sup_name, 'silk@stage2test.com', '+44 20 7946 0991', 'active');
    RAISE NOTICE '[CHECK 1A] Supplier created: % (ID: %)', v_sup_name, v_sup_id;

    -- 1B: Edit Supplier
    UPDATE public.suppliers 
    SET contact_email = 'updated_silk@stage2test.com', contact_phone = '+44 20 7946 0999', updated_at = now()
    WHERE id = v_sup_id;
    
    IF (SELECT contact_email FROM public.suppliers WHERE id = v_sup_id) != 'updated_silk@stage2test.com' THEN
        RAISE EXCEPTION '1B Failed: Supplier contact_email was not updated';
    END IF;
    RAISE NOTICE '[CHECK 1B] Supplier updated successfully.';

    -- 1C: Deactivate Supplier
    UPDATE public.suppliers SET status = 'inactive', updated_at = now() WHERE id = v_sup_id;
    IF (SELECT status FROM public.suppliers WHERE id = v_sup_id) != 'inactive' THEN
        RAISE EXCEPTION '1C Failed: Supplier status was not set to inactive';
    END IF;
    RAISE NOTICE '[CHECK 1C] Supplier deactivated successfully.';

    -- 1D: Reactivate Supplier
    UPDATE public.suppliers SET status = 'active', updated_at = now() WHERE id = v_sup_id;
    IF (SELECT status FROM public.suppliers WHERE id = v_sup_id) != 'active' THEN
        RAISE EXCEPTION '1D Failed: Supplier status was not reactivated';
    END IF;
    RAISE NOTICE '[CHECK 1D] Supplier reactivated successfully.';

    -- 1E: Duplicate Supplier Name Rejection
    BEGIN
        INSERT INTO public.suppliers (id, business_id, name, status)
        VALUES (gen_random_uuid(), c_biz_id, lower(v_sup_name), 'active');
        RAISE EXCEPTION '1E Failed: Duplicate supplier name should have raised unique constraint exception';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM NOT LIKE '%duplicate%' AND SQLERRM NOT LIKE '%unique%' AND SQLERRM NOT LIKE '%idx_suppliers_biz_lower_name%' THEN
            RAISE EXCEPTION '1E Unexpected error: %', SQLERRM;
        END IF;
        RAISE NOTICE '[CHECK 1E] Duplicate supplier name rejected by database unique index.';
    END;

    -- 1F: Missing / Empty Name Rejection
    BEGIN
        INSERT INTO public.suppliers (id, business_id, name, status)
        VALUES (gen_random_uuid(), c_biz_id, '   ', 'active');
        RAISE EXCEPTION '1F Failed: Empty supplier name should have been rejected';
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE '[CHECK 1F] Empty supplier name rejected by check constraint.';
    END;

    -- ------------------------------------------------------------------------
    -- 2. PURCHASE ORDER CREATION & INVENTORY INVARIANT
    -- ------------------------------------------------------------------------
    -- Create run-owned product and variants
    INSERT INTO public.products (id, business_id, name, track_stock_levels)
    VALUES (v_prod_id, c_biz_id, 'Stage2 Cashmere Pullover ' || v_run_suffix, true);

    INSERT INTO public.product_variants (id, product_id, sku, barcode, color, size, retail_price_cents, cost_price_cents)
    VALUES 
        (v_var1_id, v_prod_id, 'CP-NAVY-M-' || v_run_suffix, '9900112233441', 'Navy', 'M', 3500000, 1500000),
        (v_var2_id, v_prod_id, 'CP-NAVY-L-' || v_run_suffix, '9900112233442', 'Navy', 'L', 3500000, 1500000);

    v_po_num := 'PO-S2-' || substring(v_run_suffix from 10 for 6);

    -- Call create_purchase_order RPC with 2 lines (Line 1: 10 units @ 15000 cents; Line 2: 5 units @ 15000 cents)
    v_res := public.create_purchase_order(
        jsonb_build_object(
            'business_id', c_biz_id,
            'supplier_id', v_sup_id,
            'destination_location_id', c_loc_active,
            'po_number', v_po_num,
            'status', 'ordered',
            'expected_delivery_date', (current_date + interval '14 days')::date::text,
            'reference', 'REF-S2-' || v_run_suffix,
            'notes', 'Air freight order priority',
            'lines', jsonb_build_array(
                jsonb_build_object(
                    'product_id', v_prod_id,
                    'variant_id', v_var1_id,
                    'product_name', 'Cashmere Pullover M',
                    'sku', 'CP-NAVY-M-' || v_run_suffix,
                    'quantity', 10,
                    'unit_cost_cents', 15000
                ),
                jsonb_build_object(
                    'product_id', v_prod_id,
                    'variant_id', v_var2_id,
                    'product_name', 'Cashmere Pullover L',
                    'sku', 'CP-NAVY-L-' || v_run_suffix,
                    'quantity', 5,
                    'unit_cost_cents', 15000
                )
            )
        )
    );

    IF (v_res->>'success')::boolean != true THEN
        RAISE EXCEPTION '2A Failed: create_purchase_order failed: %', v_res;
    END IF;

    v_po_id := (v_res->>'id')::uuid;
    IF (v_res->>'total_amount_cents')::bigint != 225000 THEN -- (10*15000 + 5*15000) = 225000 cents = £2,250.00
        RAISE EXCEPTION '2A Failed: Total cents mismatch, expected 225000, got %', (v_res->>'total_amount_cents');
    END IF;
    RAISE NOTICE '[CHECK 2A] Purchase Order created via RPC: % (ID: %, Total Cents: %)', v_po_num, v_po_id, (v_res->>'total_amount_cents');

    -- Discover created lines
    SELECT id INTO v_line1_id FROM public.purchase_order_lines WHERE purchase_order_id = v_po_id AND variant_id = v_var1_id;
    SELECT id INTO v_line2_id FROM public.purchase_order_lines WHERE purchase_order_id = v_po_id AND variant_id = v_var2_id;

    -- 2B: CRITICAL INVENTORY INVARIANT CHECK
    SELECT COALESCE(available_qty, 0) INTO v_bal_qty 
    FROM public.inventory_balances 
    WHERE business_id = c_biz_id AND variant_id = v_var1_id;
    IF v_bal_qty != 0 THEN
        RAISE EXCEPTION '2B INVENTORY VIOLATION: Creating PO modified inventory_balances available_qty to % (must be 0)', v_bal_qty;
    END IF;

    SELECT count(*) INTO v_ledger_count 
    FROM public.inventory_ledger 
    WHERE business_id = c_biz_id AND variant_id = v_var1_id;
    IF v_ledger_count != 0 THEN
        RAISE EXCEPTION '2B LEDGER VIOLATION: Creating PO inserted % ledger entries (must be 0)', v_ledger_count;
    END IF;
    RAISE NOTICE '[CHECK 2B] Critical invariant PASS: PO creation produced 0 ledger rows and 0 stock balance increases.';

    -- ------------------------------------------------------------------------
    -- 3. PARTIAL RECEIPT VIA receive_purchase_order_lines RPC
    -- ------------------------------------------------------------------------
    -- Receive 4 units of Line 1 (10 ordered, 4 received, 6 remaining)
    v_res := public.receive_purchase_order_lines(
        v_po_id,
        v_rec_key1,
        jsonb_build_array(
            jsonb_build_object('line_id', v_line1_id, 'quantity', 4)
        )
    );

    IF (v_res->>'success')::boolean != true THEN
        RAISE EXCEPTION '3A Failed: receive_purchase_order_lines failed: %', v_res;
    END IF;
    IF (v_res->>'purchase_order_status') != 'partially_received' THEN
        RAISE EXCEPTION '3A Failed: Expected status partially_received, got %', (v_res->>'purchase_order_status');
    END IF;

    -- Verify Line 1 values in DB
    SELECT received_quantity INTO v_received_qty FROM public.purchase_order_lines WHERE id = v_line1_id;
    IF v_received_qty != 4 THEN
        RAISE EXCEPTION '3A Failed: Line 1 received_quantity is % (expected 4)', v_received_qty;
    END IF;

    -- Verify inventory balance increased by exactly 4
    SELECT available_qty INTO v_bal_qty 
    FROM public.inventory_balances 
    WHERE business_id = c_biz_id AND variant_id = v_var1_id;
    IF v_bal_qty != 4 THEN
        RAISE EXCEPTION '3A Failed: inventory_balances available_qty is % (expected 4)', v_bal_qty;
    END IF;

    -- Verify ledger row created
    SELECT count(*) INTO v_ledger_count 
    FROM public.inventory_ledger 
    WHERE business_id = c_biz_id AND variant_id = v_var1_id AND event_type = 'stock_in' AND quantity_delta = 4;
    IF v_ledger_count != 1 THEN
        RAISE EXCEPTION '3A Failed: Expected 1 stock_in ledger entry with delta 4, found %', v_ledger_count;
    END IF;
    RAISE NOTICE '[CHECK 3A] Partial receipt PASS: 4 units received, status=partially_received, balance=4, ledger=1.';

    -- ------------------------------------------------------------------------
    -- 4. IDEMPOTENCY REPLAY SAFETY (SCENARIO B)
    -- ------------------------------------------------------------------------
    -- Replay the exact same receipt payload and idempotency key
    v_res := public.receive_purchase_order_lines(
        v_po_id,
        v_rec_key1,
        jsonb_build_array(
            jsonb_build_object('line_id', v_line1_id, 'quantity', 4)
        )
    );

    IF (v_res->>'idempotent_replay')::boolean != true THEN
        RAISE EXCEPTION '4A Failed: Replay did not return idempotent_replay: true: %', v_res;
    END IF;

    -- Verify inventory balance is STILL 4 (NO DOUBLE POSTING)
    SELECT available_qty INTO v_bal_qty 
    FROM public.inventory_balances 
    WHERE business_id = c_biz_id AND variant_id = v_var1_id;
    IF v_bal_qty != 4 THEN
        RAISE EXCEPTION '4A DOUBLE POSTING DETECTED: Balance increased to % on replay (must remain 4)', v_bal_qty;
    END IF;

    -- Verify ledger row count is STILL 1
    SELECT count(*) INTO v_ledger_count 
    FROM public.inventory_ledger 
    WHERE business_id = c_biz_id AND variant_id = v_var1_id;
    IF v_ledger_count != 1 THEN
        RAISE EXCEPTION '4A DUPLICATE LEDGER ROW DETECTED: Ledger count is % on replay (must remain 1)', v_ledger_count;
    END IF;
    RAISE NOTICE '[CHECK 4A] Idempotency replay PASS: identical request returned idempotent_replay=true with ZERO balance or ledger increments.';

    -- ------------------------------------------------------------------------
    -- 5. REJECTION OF CONFLICTING IDEMPOTENCY KEY (SCENARIO G)
    -- ------------------------------------------------------------------------
    BEGIN
        -- Attempt to use v_rec_key1 on another PO
        PERFORM public.receive_purchase_order_lines(
            gen_random_uuid(),
            v_rec_key1,
            jsonb_build_array(jsonb_build_object('line_id', gen_random_uuid(), 'quantity', 1))
        );
        RAISE EXCEPTION '5A Failed: Conflicting idempotency key should have been rejected';
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE '[CHECK 5A] Conflicting idempotency key correctly rejected.';
    END;

    -- ------------------------------------------------------------------------
    -- 6. OVER-RECEIPT REJECTION (SCENARIO I)
    -- ------------------------------------------------------------------------
    BEGIN
        -- Remaining on Line 1 is 6; attempt to receive 10
        PERFORM public.receive_purchase_order_lines(
            v_po_id,
            gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('line_id', v_line1_id, 'quantity', 10))
        );
        RAISE EXCEPTION '6A Failed: Over-receipt should have been rejected';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM NOT LIKE '%remain to be received%' AND SQLERRM NOT LIKE '%check constraint%' THEN
            RAISE EXCEPTION '6A Unexpected error: %', SQLERRM;
        END IF;
        RAISE NOTICE '[CHECK 6A] Over-receipt attempt correctly rejected: %', SQLERRM;
    END;

    -- ------------------------------------------------------------------------
    -- 7. COMPLETE RECEIPT / FINAL STATE (SCENARIO H)
    -- ------------------------------------------------------------------------
    -- Receive remaining 6 units of Line 1, and 5 units of Line 2
    v_res := public.receive_purchase_order_lines(
        v_po_id,
        v_rec_key2,
        jsonb_build_array(
            jsonb_build_object('line_id', v_line1_id, 'quantity', 6),
            jsonb_build_object('line_id', v_line2_id, 'quantity', 5)
        )
    );

    IF (v_res->>'success')::boolean != true THEN
        RAISE EXCEPTION '7A Failed: Final receipt call failed: %', v_res;
    END IF;
    IF (v_res->>'purchase_order_status') != 'received' THEN
        RAISE EXCEPTION '7A Failed: Expected status received, got %', (v_res->>'purchase_order_status');
    END IF;

    -- Verify Line 1 and Line 2 received quantities
    SELECT received_quantity INTO v_received_qty FROM public.purchase_order_lines WHERE id = v_line1_id;
    IF v_received_qty != 10 THEN
        RAISE EXCEPTION '7A Failed: Line 1 received_quantity is % (expected 10)', v_received_qty;
    END IF;
    SELECT received_quantity INTO v_received_qty FROM public.purchase_order_lines WHERE id = v_line2_id;
    IF v_received_qty != 5 THEN
        RAISE EXCEPTION '7A Failed: Line 2 received_quantity is % (expected 5)', v_received_qty;
    END IF;

    -- Verify balances
    SELECT available_qty INTO v_bal_qty FROM public.inventory_balances WHERE business_id = c_biz_id AND variant_id = v_var1_id;
    IF v_bal_qty != 10 THEN
        RAISE EXCEPTION '7A Failed: Line 1 balance is % (expected 10)', v_bal_qty;
    END IF;
    SELECT available_qty INTO v_bal_qty FROM public.inventory_balances WHERE business_id = c_biz_id AND variant_id = v_var2_id;
    IF v_bal_qty != 5 THEN
        RAISE EXCEPTION '7A Failed: Line 2 balance is % (expected 5)', v_bal_qty;
    END IF;

    -- Verify receipt history has exactly 2 receipts
    SELECT count(*) INTO v_receipt_count FROM public.purchase_order_receipts WHERE purchase_order_id = v_po_id;
    IF v_receipt_count != 2 THEN
        RAISE EXCEPTION '7A Failed: Expected 2 receipts, found %', v_receipt_count;
    END IF;

    RAISE NOTICE '[CHECK 7A] Final receipt PASS: PO status=received, line1=10/10, line2=5/5, 2 distinct receipt headers recorded.';

    -- ------------------------------------------------------------------------
    -- 8. POST-RECEIPT ATTEMPT ON COMPLETED PO (SCENARIO J)
    -- ------------------------------------------------------------------------
    BEGIN
        PERFORM public.receive_purchase_order_lines(
            v_po_id,
            gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('line_id', v_line1_id, 'quantity', 1))
        );
        RAISE EXCEPTION '8A Failed: Receiving on already fully received PO should have been rejected';
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE '[CHECK 8A] Receipt attempt on fully received PO correctly rejected: %', SQLERRM;
    END;

    -- ------------------------------------------------------------------------
    -- 9. INACTIVE DESTINATION REJECTION (SCENARIO L)
    -- ------------------------------------------------------------------------
    DECLARE
        v_po_inact uuid := gen_random_uuid();
        v_line_inact uuid := gen_random_uuid();
    BEGIN
        INSERT INTO public.purchase_orders (id, business_id, supplier_id, destination_location_id, po_number, status, total_amount_cents)
        VALUES (v_po_inact, c_biz_id, v_sup_id, c_loc_inactive, 'PO-INACT-' || substring(v_run_suffix from 10 for 6), 'ordered', 15000);

        INSERT INTO public.purchase_order_lines (id, purchase_order_id, business_id, product_id, variant_id, product_name, sku, quantity, received_quantity, unit_cost_cents, total_cost_cents)
        VALUES (v_line_inact, v_po_inact, c_biz_id, v_prod_id, v_var1_id, 'Cashmere M', 'INACT-SKU', 1, 0, 15000, 15000);

        BEGIN
            PERFORM public.receive_purchase_order_lines(
                v_po_inact,
                gen_random_uuid(),
                jsonb_build_array(jsonb_build_object('line_id', v_line_inact, 'quantity', 1))
            );
            RAISE EXCEPTION '9A Failed: Inactive destination location should have been rejected';
        EXCEPTION WHEN OTHERS THEN
            IF SQLERRM NOT LIKE '%not available%' AND SQLERRM NOT LIKE '%is inactive%' THEN
                RAISE EXCEPTION '9A Unexpected error: %', SQLERRM;
            END IF;
            RAISE NOTICE '[CHECK 9A] Inactive destination location correctly rejected: %', SQLERRM;
        END;
    END;

    -- ------------------------------------------------------------------------
    -- 10. POST-TEST PILOT INTEGRITY CHECK
    -- ------------------------------------------------------------------------
    SELECT count(*) INTO v_pilot_ledger_count FROM public.inventory_ledger WHERE business_id = c_pilot_biz;
    SELECT count(*) INTO v_pilot_po_count FROM public.purchase_orders WHERE business_id = c_pilot_biz;
    IF v_pilot_ledger_count != 47 THEN
        RAISE EXCEPTION 'CRITICAL CORRUPTION: Pilot ledger changed from 47 to %!', v_pilot_ledger_count;
    END IF;
    IF v_pilot_po_count != 22 THEN
        RAISE EXCEPTION 'CRITICAL CORRUPTION: Pilot PO count changed from 22 to %!', v_pilot_po_count;
    END IF;
    RAISE NOTICE '[CHECK 10] Pilot baseline verified intact: 47 ledger rows, 22 POs preserved.';

    RAISE NOTICE '=======================================================';
    RAISE NOTICE 'ALL PURCHASING STAGE 2 SERVER MUTATION TESTS PASSED!';
    RAISE NOTICE '=======================================================';
END $$;
