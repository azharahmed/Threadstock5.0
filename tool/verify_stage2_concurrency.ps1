# ThreadStock 5.0 - Stage 2 Concurrency & Authorization Verification
$ErrorActionPreference = "Stop"

Write-Host "=== Setting up Synthetic Fixtures for Concurrent Receipt Test ==="

$setupSql = @"
DO `$setup`$
DECLARE
    c_biz_id uuid := '88889999-aaaa-bbbb-cccc-179198600006'::uuid;
    c_owner_id uuid := 'b5859677-b28c-4154-8f10-444b2232770c'::uuid;
    c_loc_active uuid := 'aaaa9999-bbbb-cccc-dddd-179198600006'::uuid;
    
    v_po_id uuid := '99990001-aaaa-bbbb-cccc-179210600001'::uuid;
    v_sup_id uuid := '99990002-aaaa-bbbb-cccc-179210600001'::uuid;
    v_prod_id uuid := '99990003-aaaa-bbbb-cccc-179210600001'::uuid;
    v_var_id uuid := '99990004-aaaa-bbbb-cccc-179210600001'::uuid;
    v_line_id uuid := '99990005-aaaa-bbbb-cccc-179210600001'::uuid;
BEGIN
    -- Cleanup any prior run of these specific test IDs
    DELETE FROM public.purchase_order_receipt_lines WHERE business_id = c_biz_id AND purchase_order_line_id = v_line_id;
    DELETE FROM public.purchase_order_receipts WHERE business_id = c_biz_id AND purchase_order_id = v_po_id;
    DELETE FROM public.inventory_ledger WHERE business_id = c_biz_id AND variant_id = v_var_id;
    DELETE FROM public.inventory_balances WHERE business_id = c_biz_id AND variant_id = v_var_id;
    DELETE FROM public.purchase_order_lines WHERE id = v_line_id;
    DELETE FROM public.purchase_orders WHERE id = v_po_id;
    DELETE FROM public.product_variants WHERE id = v_var_id;
    DELETE FROM public.products WHERE id = v_prod_id;
    DELETE FROM public.suppliers WHERE id = v_sup_id;

    -- Create Supplier
    INSERT INTO public.suppliers (id, business_id, name, contact_email, status)
    VALUES (v_sup_id, c_biz_id, 'Concurrency Test Supplier', 'concurrency@test.com', 'active');

    -- Create Product & Variant
    INSERT INTO public.products (id, business_id, name, supplier_id, status)
    VALUES (v_prod_id, c_biz_id, 'Concurrency Silk Tunic', v_sup_id, 'active');

    INSERT INTO public.product_variants (id, product_id, sku, color, size, cost_price_cents, retail_price_cents, status)
    VALUES (v_var_id, v_prod_id, 'CONCUR-SILK-01', 'Ivory', 'M', 5000, 15000, 'active');

    -- Create Purchase Order (status: ordered, destination: active location)
    INSERT INTO public.purchase_orders (
        id, business_id, supplier_id, destination_location_id,
        po_number, status, total_amount_cents, created_by
    ) VALUES (
        v_po_id, c_biz_id, v_sup_id, c_loc_active,
        'PO-CONCUR-001', 'ordered', 50000, c_owner_id
    );

    -- Create PO Line (10 units ordered, 0 received)
    INSERT INTO public.purchase_order_lines (
        id, business_id, purchase_order_id, product_id, variant_id,
        product_name, sku, quantity, received_quantity, unit_cost_cents, total_cost_cents
    ) VALUES (
        v_line_id, c_biz_id, v_po_id, v_prod_id, v_var_id,
        'Concurrency Silk Tunic', 'CONCUR-SILK-01', 10, 0, 5000, 50000
    );
END `$setup`$;
"@

$setupSql | docker exec -i supabase_db_threadstock psql -U postgres -d postgres
Write-Host "Fixtures prepared successfully."

$poId = "99990001-aaaa-bbbb-cccc-179210600001"
$lineId = "99990005-aaaa-bbbb-cccc-179210600001"
$varId = "99990004-aaaa-bbbb-cccc-179210600001"
$sharedIdempotencyKey = "77778888-9999-aaaa-bbbb-179210600001"
$ownerId = "b5859677-b28c-4154-8f10-444b2232770c"

Write-Host "=== Launching 2 Simultaneous Concurrent Receipt Submissions ==="
Write-Host "PO ID: $poId"
Write-Host "Line ID: $lineId"
Write-Host "Shared Idempotency Key: $sharedIdempotencyKey"

$jobScript = {
    param($poId, $lineId, $idempotencyKey, $ownerId, $workerId)
    $sql = @"
    SET request.jwt.claim.sub = '$ownerId';
    SELECT public.receive_purchase_order_lines(
        '$poId'::uuid,
        '$idempotencyKey'::uuid,
        jsonb_build_array(jsonb_build_object('line_id', '$lineId', 'quantity', 4))
    ) AS result;
"@
    $res = $sql | docker exec -i supabase_db_threadstock psql -U postgres -d postgres -t -A
    return [PSCustomObject]@{
        Worker = $workerId
        Result = $res
    }
}

$job1 = Start-Job -ScriptBlock $jobScript -ArgumentList $poId, $lineId, $sharedIdempotencyKey, $ownerId, "Worker-1"
$job2 = Start-Job -ScriptBlock $jobScript -ArgumentList $poId, $lineId, $sharedIdempotencyKey, $ownerId, "Worker-2"

$results = Wait-Job $job1, $job2 | Receive-Job
Remove-Job $job1, $job2

foreach ($r in $results) {
    Write-Host "[$($r.Worker)] Output: $($r.Result)"
}

Write-Host "=== Inspecting PostgreSQL Database State ==="
$verifySql = @"
DO `$inspect`$
DECLARE
    c_biz_id uuid := '88889999-aaaa-bbbb-cccc-179198600006'::uuid;
    v_po_id uuid := '$poId'::uuid;
    v_var_id uuid := '$varId'::uuid;
    v_line_id uuid := '$lineId'::uuid;
    v_key uuid := '$sharedIdempotencyKey'::uuid;

    v_receipt_count int;
    v_ledger_count int;
    v_balance_qty int;
    v_line_received_qty int;
    v_po_status text;
BEGIN
    -- 1. Receipt records
    SELECT count(*) INTO v_receipt_count
    FROM public.purchase_order_receipts
    WHERE purchase_order_id = v_po_id;

    -- 2. Ledger records
    SELECT count(*) INTO v_ledger_count
    FROM public.inventory_ledger
    WHERE business_id = c_biz_id AND variant_id = v_var_id;

    -- 3. Balance
    SELECT available_qty INTO v_balance_qty
    FROM public.inventory_balances
    WHERE business_id = c_biz_id AND variant_id = v_var_id;

    -- 4. PO Line received_quantity
    SELECT received_quantity INTO v_line_received_qty
    FROM public.purchase_order_lines
    WHERE id = v_line_id;

    -- 5. PO status
    SELECT status INTO v_po_status
    FROM public.purchase_orders
    WHERE id = v_po_id;

    RAISE NOTICE '--- CONCURRENCY VERIFICATION SUMMARY ---';
    RAISE NOTICE 'Receipt Headers Recorded: % (Expected: 1)', v_receipt_count;
    RAISE NOTICE 'Inventory Ledger Entries: % (Expected: 1)', v_ledger_count;
    RAISE NOTICE 'Available Stock Balance: % (Expected: 4)', v_balance_qty;
    RAISE NOTICE 'PO Line Received Quantity: % (Expected: 4)', v_line_received_qty;
    RAISE NOTICE 'Purchase Order Status: % (Expected: partially_received)', v_po_status;

    IF v_receipt_count != 1 THEN
        RAISE EXCEPTION 'CONCURRENCY FAILED: % receipts created (expected exactly 1)', v_receipt_count;
    END IF;
    IF v_ledger_count != 1 THEN
        RAISE EXCEPTION 'CONCURRENCY FAILED: % ledger rows created (expected exactly 1)', v_ledger_count;
    END IF;
    IF v_balance_qty != 4 THEN
        RAISE EXCEPTION 'CONCURRENCY FAILED: Balance is % (expected exactly 4)', v_balance_qty;
    END IF;
    IF v_line_received_qty != 4 THEN
        RAISE EXCEPTION 'CONCURRENCY FAILED: Line received is % (expected exactly 4)', v_line_received_qty;
    END IF;
    IF v_po_status != 'partially_received' THEN
        RAISE EXCEPTION 'CONCURRENCY FAILED: Status is % (expected partially_received)', v_po_status;
    END IF;

    RAISE NOTICE 'SUCCESS: Both workers resolved with ZERO duplicate posting!';
END `$inspect`$;
"@

$verifySql | docker exec -i supabase_db_threadstock psql -U postgres -d postgres
