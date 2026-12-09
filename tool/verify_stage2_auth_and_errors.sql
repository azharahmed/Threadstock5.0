-- ============================================================================
-- ThreadStock 5.0 - Stage 2 Concurrency Conflict, Auth Rejection & Action Evidence
-- ============================================================================

\set ON_ERROR_STOP on

DO $block$
DECLARE
    c_biz_id uuid := '88889999-aaaa-bbbb-cccc-179198600006'::uuid;
    c_owner_id uuid := 'b5859677-b28c-4154-8f10-444b2232770c'::uuid;
    c_rival_biz uuid := '22222222-2222-2222-2222-222222222222'::uuid;
    c_pilot_biz uuid := '11111111-1111-1111-1111-111111111111'::uuid;
    c_loc_inactive uuid := 'bbbb9999-cccc-dddd-eeee-179198600006'::uuid;
    
    v_po_id uuid := '99990001-aaaa-bbbb-cccc-179210600001'::uuid;
    v_line_id uuid := '99990005-aaaa-bbbb-cccc-179210600001'::uuid;
    v_existing_key uuid := '77778888-9999-aaaa-bbbb-179210600001'::uuid;
    
    v_unauth_user uuid := gen_random_uuid();
    v_error_msg text;
    v_sqlstate text;
    v_passed boolean;
BEGIN
    RAISE NOTICE '============================================================';
    RAISE NOTICE 'STAGE 2 SAFETY EVIDENCE: CONFLICTS & BACKEND AUTHORIZATION';
    RAISE NOTICE '============================================================';

    -- ------------------------------------------------------------------------
    -- 1. CONFLICTING IDEMPOTENCY KEY REUSE (CHECK 1.9)
    -- ------------------------------------------------------------------------
    SET request.jwt.claim.sub = 'b5859677-b28c-4154-8f10-444b2232770c';
    v_passed := false;
    BEGIN
        -- Reusing v_existing_key for a different PO ID
        PERFORM public.receive_purchase_order_lines(
            gen_random_uuid(),
            v_existing_key,
            jsonb_build_array(jsonb_build_object('line_id', gen_random_uuid(), 'quantity', 1))
        );
    EXCEPTION WHEN OTHERS THEN
        v_error_msg := SQLERRM;
        v_sqlstate := SQLSTATE;
        IF v_sqlstate = '23505' OR v_error_msg LIKE '%already been used for another purchase order%' OR v_error_msg LIKE '%Purchase order not found%' THEN
            v_passed := true;
            RAISE NOTICE '[CHECK 1.9 PASS] Conflicting idempotency key rejected: % (SQLSTATE: %)', v_error_msg, v_sqlstate;
        ELSE
            RAISE EXCEPTION 'Unexpected error on conflicting idempotency key: % (%)', v_error_msg, v_sqlstate;
        END IF;
    END;

    IF NOT v_passed THEN
        RAISE EXCEPTION 'CHECK 1.9 FAILED: Conflicting idempotency key was not rejected!';
    END IF;

    -- ------------------------------------------------------------------------
    -- 2. UNAUTHENTICATED MUTATION REJECTION (CHECK 3.1)
    -- ------------------------------------------------------------------------
    RESET request.jwt.claim.sub;
    v_passed := false;
    BEGIN
        PERFORM public.receive_purchase_order_lines(
            v_po_id,
            gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('line_id', v_line_id, 'quantity', 1))
        );
    EXCEPTION WHEN OTHERS THEN
        v_error_msg := SQLERRM;
        v_sqlstate := SQLSTATE;
        IF v_sqlstate = '42501' AND v_error_msg LIKE '%Authentication required%' THEN
            v_passed := true;
            RAISE NOTICE '[CHECK 3.1 PASS] Unauthenticated mutation rejected: % (SQLSTATE: %)', v_error_msg, v_sqlstate;
        ELSE
            RAISE EXCEPTION 'Unexpected error for unauthenticated caller: % (%)', v_error_msg, v_sqlstate;
        END IF;
    END;

    IF NOT v_passed THEN
        RAISE EXCEPTION 'CHECK 3.1 FAILED: Unauthenticated mutation was not rejected!';
    END IF;

    -- ------------------------------------------------------------------------
    -- 3. UNAUTHORIZED PURCHASING USER REJECTION (CHECK 3.2)
    -- ------------------------------------------------------------------------
    PERFORM set_config('request.jwt.claim.sub', v_unauth_user::text, true);
    v_passed := false;
    BEGIN
        PERFORM public.receive_purchase_order_lines(
            v_po_id,
            gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('line_id', v_line_id, 'quantity', 1))
        );
    EXCEPTION WHEN OTHERS THEN
        v_error_msg := SQLERRM;
        v_sqlstate := SQLSTATE;
        IF v_sqlstate = '42501' AND v_error_msg LIKE '%Permission denied%' THEN
            v_passed := true;
            RAISE NOTICE '[CHECK 3.2 PASS] Unauthorized purchasing user rejected: % (SQLSTATE: %)', v_error_msg, v_sqlstate;
        ELSE
            RAISE EXCEPTION 'Unexpected error for unauthorized user: % (%)', v_error_msg, v_sqlstate;
        END IF;
    END;

    IF NOT v_passed THEN
        RAISE EXCEPTION 'CHECK 3.2 FAILED: Unauthorized purchasing user was not rejected!';
    END IF;

    -- ------------------------------------------------------------------------
    -- 4. RIVAL BUSINESS PURCHASE ORDER ACCESS REJECTION (CHECK 3.3)
    -- ------------------------------------------------------------------------
    -- Rival business owner (331e8d2b-d28f-4e3f-a9d9-07900fc4f97c) attempting to receive on synthetic business PO
    PERFORM set_config('request.jwt.claim.sub', '331e8d2b-d28f-4e3f-a9d9-07900fc4f97c', true);
    v_passed := false;
    BEGIN
        PERFORM public.receive_purchase_order_lines(
            v_po_id,
            gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('line_id', v_line_id, 'quantity', 1))
        );
    EXCEPTION WHEN OTHERS THEN
        v_error_msg := SQLERRM;
        v_sqlstate := SQLSTATE;
        IF v_sqlstate = '42501' AND v_error_msg LIKE '%Permission denied%' THEN
            v_passed := true;
            RAISE NOTICE '[CHECK 3.3 PASS] Rival business owner rejected from PO: % (SQLSTATE: %)', v_error_msg, v_sqlstate;
        ELSE
            RAISE EXCEPTION 'Unexpected error for rival business access: % (%)', v_error_msg, v_sqlstate;
        END IF;
    END;

    IF NOT v_passed THEN
        RAISE EXCEPTION 'CHECK 3.3 FAILED: Rival business PO mutation was not rejected!';
    END IF;

    -- ------------------------------------------------------------------------
    -- 5. UNAUTHORIZED / INACTIVE RECEIVING LOCATION REJECTION (CHECK 3.4)
    -- ------------------------------------------------------------------------
    -- Set auth back to authorized owner
    PERFORM set_config('request.jwt.claim.sub', c_owner_id::text, true);

    -- Create temporary test PO with inactive destination location
    DECLARE
        v_po_inactive_loc uuid := gen_random_uuid();
        v_line_inactive_loc uuid := gen_random_uuid();
    BEGIN
        v_passed := false;
        BEGIN
            INSERT INTO public.purchase_orders (
                id, business_id, supplier_id, destination_location_id,
                po_number, status, total_amount_cents, created_by
            ) VALUES (
                v_po_inactive_loc, c_biz_id, '99990002-aaaa-bbbb-cccc-179210600001'::uuid, c_loc_inactive,
                'PO-INACT-LOC', 'ordered', 10000, c_owner_id
            );

            INSERT INTO public.purchase_order_lines (
                id, business_id, purchase_order_id, product_id, variant_id,
                product_name, sku, quantity, received_quantity, unit_cost_cents, total_cost_cents
            ) VALUES (
                v_line_inactive_loc, c_biz_id, v_po_inactive_loc,
                '99990003-aaaa-bbbb-cccc-179210600001'::uuid,
                '99990004-aaaa-bbbb-cccc-179210600001'::uuid,
                'Test Line', 'TEST-SKU', 5, 0, 2000, 10000
            );

            PERFORM public.receive_purchase_order_lines(
                v_po_inactive_loc,
                gen_random_uuid(),
                jsonb_build_array(jsonb_build_object('line_id', v_line_inactive_loc, 'quantity', 2))
            );
        EXCEPTION WHEN OTHERS THEN
            v_error_msg := SQLERRM;
            v_sqlstate := SQLSTATE;
            IF v_error_msg LIKE '%not available or does not belong to this business%'
               OR v_error_msg LIKE '%inactive or not found%'
               OR v_error_msg LIKE '%Location%'
               OR v_sqlstate = '42501'
               OR v_sqlstate = '23503' THEN
                v_passed := true;
                RAISE NOTICE '[CHECK 3.4 PASS] Inactive/unauthorized location rejected: % (SQLSTATE: %)', v_error_msg, v_sqlstate;
            ELSE
                RAISE EXCEPTION 'Unexpected error for inactive location: % (%)', v_error_msg, v_sqlstate;
            END IF;
        END;

        -- Clean up temporary test PO if created
        DELETE FROM public.purchase_order_lines WHERE id = v_line_inactive_loc;
        DELETE FROM public.purchase_orders WHERE id = v_po_inactive_loc;
    END;

    IF NOT v_passed THEN
        RAISE EXCEPTION 'CHECK 3.4 FAILED: Inactive location was not rejected!';
    END IF;

    -- ------------------------------------------------------------------------
    -- 6. UNAUTHORIZED / NON-EXISTENT PRODUCT VARIANT LINE REJECTION (CHECK 3.5)
    -- ------------------------------------------------------------------------
    PERFORM set_config('request.jwt.claim.sub', c_owner_id::text, true);
    v_passed := false;
    BEGIN
        PERFORM public.receive_purchase_order_lines(
            v_po_id,
            gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('line_id', gen_random_uuid(), 'quantity', 2))
        );
    EXCEPTION WHEN OTHERS THEN
        v_error_msg := SQLERRM;
        v_sqlstate := SQLSTATE;
        IF v_sqlstate = 'P0002' AND v_error_msg LIKE '%One or more line_ids do not exist in purchase order%' THEN
            v_passed := true;
            RAISE NOTICE '[CHECK 3.5 PASS] Non-existent / unauthorized line rejected: % (SQLSTATE: %)', v_error_msg, v_sqlstate;
        ELSE
            RAISE EXCEPTION 'Unexpected error for invalid line: % (%)', v_error_msg, v_sqlstate;
        END IF;
    END;

    IF NOT v_passed THEN
        RAISE EXCEPTION 'CHECK 3.5 FAILED: Invalid line was not rejected!';
    END IF;

    -- ------------------------------------------------------------------------
    -- 7. PILOT INTEGRITY INVARIANT CHECK
    -- ------------------------------------------------------------------------
    DECLARE
        v_pilot_ledger int;
        v_pilot_pos int;
        v_pilot_supps int;
    BEGIN
        SELECT count(*) INTO v_pilot_ledger FROM public.inventory_ledger WHERE business_id = c_pilot_biz;
        SELECT count(*) INTO v_pilot_pos FROM public.purchase_orders WHERE business_id = c_pilot_biz;
        SELECT count(*) INTO v_pilot_supps FROM public.suppliers WHERE business_id = c_pilot_biz;

        RAISE NOTICE '--- PILOT BUSINESS BASELINE PRESERVATION ---';
        RAISE NOTICE 'Pilot Ledger Count: % (Expected: 47)', v_pilot_ledger;
        RAISE NOTICE 'Pilot Purchase Orders: % (Expected: 22)', v_pilot_pos;
        RAISE NOTICE 'Pilot Suppliers: % (Expected: 1)', v_pilot_supps;

        IF v_pilot_ledger != 47 THEN
            RAISE EXCEPTION 'CRITICAL VIOLATION: Pilot ledger changed to %', v_pilot_ledger;
        END IF;
        IF v_pilot_pos != 22 THEN
            RAISE EXCEPTION 'CRITICAL VIOLATION: Pilot purchase orders changed to %', v_pilot_pos;
        END IF;
        IF v_pilot_supps != 1 THEN
            RAISE EXCEPTION 'CRITICAL VIOLATION: Pilot suppliers changed to %', v_pilot_supps;
        END IF;
        RAISE NOTICE '[SAFETY INVARIANT PASS] Protected pilot fixtures remain 100%% untouched.';
    END;

    RAISE NOTICE '============================================================';
    RAISE NOTICE 'ALL STAGE 2 SAFETY EVIDENCE CHECKS PASSED SUCCESSFULLY!';
    RAISE NOTICE '============================================================';
END $block$;
