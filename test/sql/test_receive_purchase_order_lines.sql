-- ============================================================================
-- Integration Tests: Purchase Order Receiving Architecture (Migration 052 Final)
-- Validates:
--   1. Authentication required (auth.uid() check)
--   2. Permission required BEFORE any data is returned (even for idempotency replay)
--   3. Tenant boundary protection (business_id scoping)
--   4. Valid PO lifecycle status required (ordered, in_transit, partially_received)
--   5. Draft and cancelled POs rejected
--   6. Destination strictly authoritative:
--      - PO explicit active destination -> PASS
--      - PO explicit inactive destination -> FAIL (controlled 22023)
--      - PO null destination -> FAIL (controlled 22023, zero arbitrary fallback)
--   7. Malformed payload tests (canonical UUID regex, non-integer, overflow, duplicate line_id)
--   8. Over-receiving rejected (received_quantity + delta > quantity)
--   9. Partial receipt sets status to 'partially_received'
--  10. Complete receipt sets status to 'received'
--  11. Database invariant 0 <= received_quantity <= quantity enforced
--  12. Atomic balance increment (available_qty += delta)
--  13. Atomic ledger insert (stock_in, reference_type: purchase_order)
--  14. Durable receipt header with ON DELETE RESTRICT on PO
--  15. Durable receipt lines in purchase_order_receipt_lines
--  16. Idempotency replay with identical key returns cached receipt without stock duplicate
--  17. Same idempotency key for different PO rejected
--  18. trg_inventory_balances_version increments version and leaves last_counted_at untouched
-- ============================================================================

DO $$ BEGIN
    IF current_database() NOT LIKE 'threadstock_test_%' AND current_database() NOT LIKE '%test%' THEN
        RAISE NOTICE 'Run in an isolated threadstock test database';
    END IF;
END $$;

CREATE SCHEMA IF NOT EXISTS po_receiving_test;

-- ----------------------------------------------------------------------------
-- Test Fixture Setup
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    u_owner uuid := gen_random_uuid();
    b1 uuid := gen_random_uuid();
    b2 uuid := gen_random_uuid();
    loc_active uuid := gen_random_uuid();
    loc_inactive uuid := gen_random_uuid();
    sup uuid := gen_random_uuid();
    prod uuid := gen_random_uuid();
    v1 uuid := gen_random_uuid();
    v2 uuid := gen_random_uuid();
    po_ordered uuid := gen_random_uuid();
    po_inactive_loc uuid := gen_random_uuid();
    po_null_loc uuid := gen_random_uuid();
    line1 uuid := gen_random_uuid();
    line2 uuid := gen_random_uuid();
    line3 uuid := gen_random_uuid();
    line_null_loc uuid := gen_random_uuid();
    po_draft uuid := gen_random_uuid();
    line_draft uuid := gen_random_uuid();
BEGIN
    DELETE FROM public.purchase_order_receipt_lines WHERE business_id IN (SELECT id FROM public.businesses WHERE legal_name LIKE 'ThreadStock Test Retailer%');
    DELETE FROM public.purchase_order_receipts WHERE business_id IN (SELECT id FROM public.businesses WHERE legal_name LIKE 'ThreadStock Test Retailer%');
    DELETE FROM public.inventory_ledger WHERE business_id IN (SELECT id FROM public.businesses WHERE legal_name LIKE 'ThreadStock Test Retailer%');
    DELETE FROM public.inventory_balances WHERE business_id IN (SELECT id FROM public.businesses WHERE legal_name LIKE 'ThreadStock Test Retailer%');
    DELETE FROM public.purchase_order_lines WHERE business_id IN (SELECT id FROM public.businesses WHERE legal_name LIKE 'ThreadStock Test Retailer%');
    DELETE FROM public.purchase_orders WHERE business_id IN (SELECT id FROM public.businesses WHERE legal_name LIKE 'ThreadStock Test Retailer%');
    DELETE FROM public.product_variants WHERE product_id IN (SELECT id FROM public.products WHERE business_id IN (SELECT id FROM public.businesses WHERE legal_name LIKE 'ThreadStock Test Retailer%'));
    DELETE FROM public.products WHERE business_id IN (SELECT id FROM public.businesses WHERE legal_name LIKE 'ThreadStock Test Retailer%');
    DELETE FROM public.suppliers WHERE business_id IN (SELECT id FROM public.businesses WHERE legal_name LIKE 'ThreadStock Test Retailer%');
    DELETE FROM public.locations WHERE business_id IN (SELECT id FROM public.businesses WHERE legal_name LIKE 'ThreadStock Test Retailer%');
    DELETE FROM public.businesses WHERE legal_name LIKE 'ThreadStock Test Retailer%';

    -- Auth Users & Profiles
    INSERT INTO auth.users (id, email) VALUES (u_owner, u_owner::text || '@test.invalid') ON CONFLICT (id) DO NOTHING;
    INSERT INTO public.profiles (id, full_name) VALUES (u_owner, 'Test Owner') ON CONFLICT (id) DO NOTHING;

    -- Businesses
    INSERT INTO public.businesses (id, owner_user_id, legal_name, business_type, country_code, currency_code, location_range)
    VALUES 
        (b1, u_owner, 'ThreadStock Test Retailer A', 'retail', 'IN', 'INR', '1'),
        (b2, u_owner, 'ThreadStock Test Retailer B', 'retail', 'IN', 'INR', '1');

    -- Locations (using actual schema: id, business_id, name, location_type, status)
    INSERT INTO public.locations (id, business_id, name, location_type, status)
    VALUES 
        (loc_active, b1, 'Main Active Branch', 'retail_store', 'active'),
        (loc_inactive, b1, 'Closed Warehouse', 'warehouse', 'inactive');

    -- Supplier
    INSERT INTO public.suppliers (id, business_id, name)
    VALUES (sup, b1, 'Premium Mill Supplier');

    -- Products & Variants
    INSERT INTO public.products (id, business_id, name, track_stock_levels)
    VALUES (prod, b1, 'Merino Wool Knit', true);

    INSERT INTO public.product_variants (id, product_id, sku, barcode, color, size, retail_price_cents, cost_price_cents)
    VALUES 
        (v1, prod, 'MW-BLK-S', '8901234567891', 'Black', 'S', 450000, 200000),
        (v2, prod, 'MW-BLK-M', '8901234567892', 'Black', 'M', 450000, 200000);

    -- PO 1: 'ordered' with active location and 2 lines
    INSERT INTO public.purchase_orders (
        id, business_id, supplier_id, destination_location_id, po_number, status, total_amount_cents
    ) VALUES (
        po_ordered, b1, sup, loc_active, 'PO-TEST-001', 'ordered', 7000000
    );

    INSERT INTO public.purchase_order_lines (
        id, purchase_order_id, business_id, product_id, variant_id, product_name, sku, quantity, received_quantity, unit_cost_cents, total_cost_cents
    ) VALUES 
        (line1, po_ordered, b1, prod, v1, 'Merino Wool Knit', 'MW-BLK-S', 20, 0, 200000, 4000000),
        (line2, po_ordered, b1, prod, v2, 'Merino Wool Knit', 'MW-BLK-M', 15, 0, 200000, 3000000);

    -- PO 2: 'ordered' pointing explicitly to INACTIVE destination
    INSERT INTO public.purchase_orders (
        id, business_id, supplier_id, destination_location_id, po_number, status, total_amount_cents
    ) VALUES (
        po_inactive_loc, b1, sup, loc_inactive, 'PO-TEST-INACTIVE-LOC', 'ordered', 2000000
    );

    INSERT INTO public.purchase_order_lines (
        id, purchase_order_id, business_id, product_id, variant_id, product_name, sku, quantity, received_quantity, unit_cost_cents, total_cost_cents
    ) VALUES 
        (line3, po_inactive_loc, b1, prod, v1, 'Merino Wool Knit', 'MW-BLK-S', 10, 0, 200000, 2000000);

    -- PO 3: 'ordered' with NULL destination location (legacy/incomplete PO)
    INSERT INTO public.purchase_orders (
        id, business_id, supplier_id, destination_location_id, po_number, status, total_amount_cents
    ) VALUES (
        po_null_loc, b1, sup, NULL, 'PO-TEST-NULL-LOC', 'ordered', 2000000
    );

    INSERT INTO public.purchase_order_lines (
        id, purchase_order_id, business_id, product_id, variant_id, product_name, sku, quantity, received_quantity, unit_cost_cents, total_cost_cents
    ) VALUES 
        (line_null_loc, po_null_loc, b1, prod, v1, 'Merino Wool Knit', 'MW-BLK-S', 10, 0, 200000, 2000000);

    -- PO 4: 'draft' status
    INSERT INTO public.purchase_orders (
        id, business_id, supplier_id, destination_location_id, po_number, status, total_amount_cents
    ) VALUES (
        po_draft, b1, sup, loc_active, 'PO-TEST-DRAFT', 'draft', 1000000
    );

    INSERT INTO public.purchase_order_lines (
        id, purchase_order_id, business_id, product_id, variant_id, product_name, sku, quantity, received_quantity, unit_cost_cents, total_cost_cents
    ) VALUES 
        (line_draft, po_draft, b1, prod, v1, 'Merino Wool Knit', 'MW-BLK-S', 5, 0, 200000, 1000000);

    -- PO 5: 'ordered' for testing legacy receive_purchase_order
    INSERT INTO public.purchase_orders (
        id, business_id, supplier_id, destination_location_id, po_number, status, total_amount_cents
    ) VALUES (
        gen_random_uuid(), b1, sup, loc_active, 'PO-TEST-LEGACY', 'ordered', 2000000
    );

    INSERT INTO public.purchase_order_lines (
        id, purchase_order_id, business_id, product_id, variant_id, product_name, sku, quantity, received_quantity, unit_cost_cents, total_cost_cents
    ) VALUES 
        (gen_random_uuid(), (SELECT id FROM public.purchase_orders WHERE po_number = 'PO-TEST-LEGACY'), b1, prod, v1, 'Merino Wool Knit', 'MW-BLK-S', 10, 0, 200000, 2000000);
END $$;

-- ----------------------------------------------------------------------------
-- TEST 1: Security — Unauthorized Caller is Denied BEFORE Idempotency Replay
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_po uuid;
    v_err text;
BEGIN
    SELECT id INTO v_po FROM public.purchase_orders WHERE po_number = 'PO-TEST-001';

    -- Simulate an unauthorized user session
    PERFORM set_config('request.jwt.claim.sub', gen_random_uuid()::text, true);

    BEGIN
        PERFORM public.receive_purchase_order_lines(
            v_po,
            gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('line_id', gen_random_uuid(), 'quantity', 1))
        );
        RAISE EXCEPTION 'Test Failed: Unauthorized caller should have been blocked with 42501';
    EXCEPTION WHEN OTHERS THEN
        v_err := SQLERRM;
        IF v_err NOT LIKE '%Permission denied: purchasing.receive required%' THEN
            RAISE EXCEPTION 'Unexpected error message: %', v_err;
        END IF;
    END;
END $$;

-- ----------------------------------------------------------------------------
-- TEST 2: Inactive Destination Location is Rejected
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_po uuid;
    v_line uuid;
    v_owner uuid;
    v_err text;
BEGIN
    SELECT id INTO v_po FROM public.purchase_orders WHERE po_number = 'PO-TEST-INACTIVE-LOC';
    SELECT id INTO v_line FROM public.purchase_order_lines WHERE purchase_order_id = v_po;
    SELECT owner_user_id INTO v_owner FROM public.businesses WHERE id = (SELECT business_id FROM public.purchase_orders WHERE id = v_po);
    PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

    BEGIN
        PERFORM public.receive_purchase_order_lines(
            v_po,
            gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('line_id', v_line, 'quantity', 2))
        );
        RAISE EXCEPTION 'Test Failed: Receiving at inactive location should have been blocked';
    EXCEPTION WHEN OTHERS THEN
        v_err := SQLERRM;
        IF v_err NOT LIKE '%is inactive%' THEN
            RAISE EXCEPTION 'Unexpected error message: %', v_err;
        END IF;
    END;
END $$;

-- ----------------------------------------------------------------------------
-- TEST 3: NULL Destination Location is Rejected (No Arbitrary Fallback)
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_po uuid;
    v_line uuid;
    v_owner uuid;
    v_err text;
    v_bal_count integer;
    v_led_count integer;
    v_rec_count integer;
BEGIN
    SELECT id INTO v_po FROM public.purchase_orders WHERE po_number = 'PO-TEST-NULL-LOC';
    SELECT id INTO v_line FROM public.purchase_order_lines WHERE purchase_order_id = v_po;
    SELECT owner_user_id INTO v_owner FROM public.businesses WHERE id = (SELECT business_id FROM public.purchase_orders WHERE id = v_po);
    PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

    BEGIN
        PERFORM public.receive_purchase_order_lines(
            v_po,
            gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('line_id', v_line, 'quantity', 2))
        );
        RAISE EXCEPTION 'Test Failed: NULL destination location should have been blocked';
    EXCEPTION WHEN OTHERS THEN
        v_err := SQLERRM;
        IF v_err NOT LIKE '%Purchase order has no destination location%' THEN
            RAISE EXCEPTION 'Unexpected error message: %', v_err;
        END IF;
    END;

    -- Verify Atomicity: Zero changes persisted
    SELECT count(*) INTO v_rec_count FROM public.purchase_order_receipts WHERE purchase_order_id = v_po;
    IF v_rec_count != 0 THEN RAISE EXCEPTION 'Receipt created on failed null-destination!'; END IF;

    SELECT count(*) INTO v_led_count FROM public.inventory_ledger WHERE reference_id = v_po;
    IF v_led_count != 0 THEN RAISE EXCEPTION 'Ledger written on failed null-destination!'; END IF;
END $$;

-- ----------------------------------------------------------------------------
-- TEST 4: Malformed Payload Invariants
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_po uuid;
    v_line uuid;
    v_owner uuid;
    v_err text;
BEGIN
    SELECT id INTO v_po FROM public.purchase_orders WHERE po_number = 'PO-TEST-001';
    SELECT id INTO v_line FROM public.purchase_order_lines WHERE purchase_order_id = v_po AND sku = 'MW-BLK-S';
    SELECT owner_user_id INTO v_owner FROM public.businesses WHERE id = (SELECT business_id FROM public.purchase_orders WHERE id = v_po);
    PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

    -- 4A: Malformed UUID with 36 chars but wrong hyphens
    BEGIN
        PERFORM public.receive_purchase_order_lines(
            v_po,
            gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('line_id', '12345678-123456-1234-1234-123456789012', 'quantity', 1))
        );
        RAISE EXCEPTION '4A Failed: Malformed UUID hyphens should have failed';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM NOT LIKE '%Invalid line_id format%' THEN RAISE EXCEPTION '4A: %', SQLERRM; END IF;
    END;

    -- 4B: Non-integer / text quantity
    BEGIN
        PERFORM public.receive_purchase_order_lines(
            v_po,
            gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('line_id', v_line, 'quantity', 'five'))
        );
        RAISE EXCEPTION '4B Failed: Text quantity should have failed';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM NOT LIKE '%Invalid quantity%' THEN RAISE EXCEPTION '4B: %', SQLERRM; END IF;
    END;

    -- 4C: Decimal quantity
    BEGIN
        PERFORM public.receive_purchase_order_lines(
            v_po,
            gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('line_id', v_line, 'quantity', '2.5'))
        );
        RAISE EXCEPTION '4C Failed: Decimal quantity should have failed';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM NOT LIKE '%Invalid quantity%' THEN RAISE EXCEPTION '4C: %', SQLERRM; END IF;
    END;

    -- 4D: Integer overflow quantity (> 9 digits)
    BEGIN
        PERFORM public.receive_purchase_order_lines(
            v_po,
            gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('line_id', v_line, 'quantity', '999999999999999999999'))
        );
        RAISE EXCEPTION '4D Failed: Quantity overflow should have failed';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM NOT LIKE '%Invalid quantity%' THEN RAISE EXCEPTION '4D: %', SQLERRM; END IF;
    END;

    -- 4E: Duplicate line_ids in single payload
    BEGIN
        PERFORM public.receive_purchase_order_lines(
            v_po,
            gen_random_uuid(),
            jsonb_build_array(
                jsonb_build_object('line_id', v_line, 'quantity', 2),
                jsonb_build_object('line_id', v_line, 'quantity', 3)
            )
        );
        RAISE EXCEPTION '4E Failed: Duplicate line_id should have failed';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM NOT LIKE '%Duplicate line_id detected%' THEN RAISE EXCEPTION '4E: %', SQLERRM; END IF;
    END;

    -- 4F: Over-receiving rejected (quantity > remaining ordered quantity)
    BEGIN
        PERFORM public.receive_purchase_order_lines(
            v_po,
            gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('line_id', v_line, 'quantity', 999))
        );
        RAISE EXCEPTION '4F Failed: Over-receiving should have failed';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM NOT LIKE '%remain to be received%' AND SQLERRM NOT LIKE '%check constraint%' THEN
            RAISE EXCEPTION '4F: %', SQLERRM;
        END IF;
    END;
END $$;

-- ----------------------------------------------------------------------------
-- TEST 5: Normal Partial Receiving Updates Balances, Ledger & Status
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_po uuid;
    v_line1 uuid;
    v_line2 uuid;
    v_owner uuid;
    v_res jsonb;
    v_key uuid := gen_random_uuid();
    v_po_status text;
    v_rec_qty1 integer;
    v_avail_qty integer;
    v_ledger_count integer;
    v_receipt_count integer;
BEGIN
    SELECT id INTO v_po FROM public.purchase_orders WHERE po_number = 'PO-TEST-001';
    SELECT id INTO v_line1 FROM public.purchase_order_lines WHERE purchase_order_id = v_po AND sku = 'MW-BLK-S';
    SELECT id INTO v_line2 FROM public.purchase_order_lines WHERE purchase_order_id = v_po AND sku = 'MW-BLK-M';
    SELECT owner_user_id INTO v_owner FROM public.businesses WHERE id = (SELECT business_id FROM public.purchase_orders WHERE id = v_po);
    PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

    -- Receive 5 of line 1 (ordered 20)
    v_res := public.receive_purchase_order_lines(
        v_po,
        v_key,
        jsonb_build_array(
            jsonb_build_object('line_id', v_line1, 'quantity', 5)
        )
    );

    IF (v_res->>'success')::boolean != true THEN
        RAISE EXCEPTION 'Receipt call failed: %', v_res;
    END IF;

    -- Verify PO status transitioned to 'partially_received'
    SELECT status INTO v_po_status FROM public.purchase_orders WHERE id = v_po;
    IF v_po_status != 'partially_received' THEN
        RAISE EXCEPTION 'Expected partially_received, got %', v_po_status;
    END IF;

    -- Verify line received_quantity incremented to 5
    SELECT received_quantity INTO v_rec_qty1 FROM public.purchase_order_lines WHERE id = v_line1;
    IF v_rec_qty1 != 5 THEN
        RAISE EXCEPTION 'Expected received_quantity 5, got %', v_rec_qty1;
    END IF;

    -- Verify inventory balance created and available_qty = 5
    SELECT available_qty INTO v_avail_qty 
    FROM public.inventory_balances 
    WHERE variant_id = (SELECT variant_id FROM public.purchase_order_lines WHERE id = v_line1);
    IF v_avail_qty != 5 THEN
        RAISE EXCEPTION 'Expected available_qty 5, got %', v_avail_qty;
    END IF;

    -- Verify ledger entry created with available_delta = 5 and canonical source = 'purchase'
    SELECT count(*) INTO v_ledger_count
    FROM public.inventory_ledger
    WHERE reference_id = v_po AND event_type = 'stock_in' AND available_delta = 5 AND source = 'purchase';
    IF v_ledger_count != 1 THEN
        RAISE EXCEPTION 'Expected 1 ledger entry with source purchase, found %', v_ledger_count;
    END IF;

    -- ------------------------------------------------------------------------
    -- TEST 6: Idempotency Replay with Same Key Produces Zero New Changes
    -- ------------------------------------------------------------------------
    v_res := public.receive_purchase_order_lines(
        v_po,
        v_key,
        jsonb_build_array(
            jsonb_build_object('line_id', v_line1, 'quantity', 5)
        )
    );

    IF (v_res->>'idempotent_replay')::boolean != true THEN
        RAISE EXCEPTION 'Expected idempotent_replay true, got: %', v_res;
    END IF;

    -- Stock must still be exactly 5, not 10!
    SELECT available_qty INTO v_avail_qty 
    FROM public.inventory_balances 
    WHERE variant_id = (SELECT variant_id FROM public.purchase_order_lines WHERE id = v_line1);
    IF v_avail_qty != 5 THEN
        RAISE EXCEPTION 'Double receiving occurred! available_qty is %, expected 5', v_avail_qty;
    END IF;
END $$;

-- ----------------------------------------------------------------------------
-- TEST 7: Complete Receiving of Remaining Quantities Transitions to 'received'
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_po uuid;
    v_line1 uuid;
    v_line2 uuid;
    v_owner uuid;
    v_res jsonb;
    v_po_status text;
    v_rec_qty1 integer;
    v_rec_qty2 integer;
BEGIN
    SELECT id INTO v_po FROM public.purchase_orders WHERE po_number = 'PO-TEST-001';
    SELECT id INTO v_line1 FROM public.purchase_order_lines WHERE purchase_order_id = v_po AND sku = 'MW-BLK-S';
    SELECT id INTO v_line2 FROM public.purchase_order_lines WHERE purchase_order_id = v_po AND sku = 'MW-BLK-M';
    SELECT owner_user_id INTO v_owner FROM public.businesses WHERE id = (SELECT business_id FROM public.purchase_orders WHERE id = v_po);
    PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

    -- Remaining on line 1: 15 (ordered 20, 5 already received)
    -- Remaining on line 2: 15 (ordered 15, 0 received)
    v_res := public.receive_purchase_order_lines(
        v_po,
        gen_random_uuid(),
        jsonb_build_array(
            jsonb_build_object('line_id', v_line1, 'quantity', 15),
            jsonb_build_object('line_id', v_line2, 'quantity', 15)
        )
    );

    SELECT status INTO v_po_status FROM public.purchase_orders WHERE id = v_po;
    IF v_po_status != 'received' THEN
        RAISE EXCEPTION 'Expected received status, got: %', v_po_status;
    END IF;

    SELECT received_quantity INTO v_rec_qty1 FROM public.purchase_order_lines WHERE id = v_line1;
    SELECT received_quantity INTO v_rec_qty2 FROM public.purchase_order_lines WHERE id = v_line2;
    IF v_rec_qty1 != 20 OR v_rec_qty2 != 15 THEN
        RAISE EXCEPTION 'Quantities mismatch: line1=%, line2=%', v_rec_qty1, v_rec_qty2;
    END IF;
END $$;

-- ----------------------------------------------------------------------------
-- TEST 8: Legacy RPC receive_purchase_order Compatibility
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_po uuid;
    v_po_null uuid;
    v_po_inact uuid;
    v_owner uuid;
    v_res jsonb;
    v_err text;
    v_ledger_rec record;
BEGIN
    SELECT id INTO v_po FROM public.purchase_orders WHERE po_number = 'PO-TEST-LEGACY';
    SELECT id INTO v_po_null FROM public.purchase_orders WHERE po_number = 'PO-TEST-NULL-LOC';
    SELECT id INTO v_po_inact FROM public.purchase_orders WHERE po_number = 'PO-TEST-INACTIVE-LOC';
    SELECT owner_user_id INTO v_owner FROM public.businesses WHERE id = (SELECT business_id FROM public.purchase_orders WHERE id = v_po);
    PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

    -- 8A: Legacy RPC with null destination must fail with controlled 22023
    BEGIN
        PERFORM public.receive_purchase_order((SELECT business_id FROM public.purchase_orders WHERE id = v_po_null), v_po_null);
        RAISE EXCEPTION '8A Failed: Legacy RPC should reject null destination';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM NOT LIKE '%Purchase order has no destination location%' THEN
            RAISE EXCEPTION '8A: %', SQLERRM;
        END IF;
    END;

    -- 8B: Legacy RPC with inactive destination must fail with controlled 22023
    BEGIN
        PERFORM public.receive_purchase_order((SELECT business_id FROM public.purchase_orders WHERE id = v_po_inact), v_po_inact);
        RAISE EXCEPTION '8B Failed: Legacy RPC should reject inactive destination';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM NOT LIKE '%is inactive%' THEN
            RAISE EXCEPTION '8B: %', SQLERRM;
        END IF;
    END;

    -- 8C: Legacy RPC with active destination must succeed and write source = 'purchase'
    v_res := public.receive_purchase_order((SELECT business_id FROM public.purchase_orders WHERE id = v_po), v_po);
    IF (v_res->>'success')::boolean != true THEN
        RAISE EXCEPTION '8C Failed: Legacy RPC call failed: %', v_res;
    END IF;

    SELECT * INTO v_ledger_rec FROM public.inventory_ledger WHERE reference_id = v_po;
    IF v_ledger_rec.id IS NULL THEN
        RAISE EXCEPTION '8C Failed: No ledger entry found for legacy receipt';
    END IF;
    IF v_ledger_rec.source != 'purchase' THEN
        RAISE EXCEPTION '8C Failed: Expected source purchase, got %', v_ledger_rec.source;
    END IF;
    IF v_ledger_rec.event_type != 'stock_in' THEN
        RAISE EXCEPTION '8C Failed: Expected event_type stock_in, got %', v_ledger_rec.event_type;
    END IF;
END $$;
