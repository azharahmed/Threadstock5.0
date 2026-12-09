-- Reconciliation SQL for Stage 2 Live Evidence Run 7781abac
-- Tenant: e7a7ab63-98cd-440e-a2b5-69ce027f035d

-- 1. All Seven Transfers with Line Details, Derived Dispatch Quantities, and Ledger Confirmation
SELECT 
    t.transfer_number,
    t.id AS transfer_id,
    t.status,
    tl.id AS line_id,
    pv.sku,
    tl.variant_id,
    tl.quantity AS line_requested_qty,
    -- Shipped quantity derived from transfer dispatch status:
    -- If transfer is in_transit or received, dispatch occurred; if draft, dispatch was rolled back/uncommitted.
    CASE 
        WHEN t.status IN ('in_transit', 'received') THEN tl.quantity
        ELSE 0
    END AS derived_shipped_qty,
    -- Actual dispatched quantity verified from immutable inventory_ledger transfer_out rows:
    COALESCE(ABS(l_out.quantity_delta), 0) AS ledger_dispatched_qty,
    COALESCE(tl.received_quantity, 0) AS received_quantity,
    COALESCE(tl.recovered_quantity, 0) AS recovered_quantity,
    -- Outstanding in-transit quantity calculation:
    CASE 
        WHEN t.status = 'in_transit' THEN (tl.quantity - COALESCE(tl.received_quantity, 0) - COALESCE(tl.recovered_quantity, 0))
        ELSE 0
    END AS outstanding_in_transit_qty
FROM stock_transfers t
JOIN stock_transfer_lines tl ON tl.transfer_id = t.id
JOIN product_variants pv ON pv.id = tl.variant_id
LEFT JOIN inventory_ledger l_out 
    ON l_out.reference_id = t.id 
   AND l_out.variant_id = tl.variant_id 
   AND l_out.event_type = 'transfer_out'
WHERE t.business_id = 'e7a7ab63-98cd-440e-a2b5-69ce027f035d'
ORDER BY t.created_at, t.transfer_number, tl.id;

-- 2. Tenant Inventory Balances
SELECT 
    l.name AS location_name,
    pv.sku,
    b.available_qty,
    b.damaged_qty,
    b.location_id,
    b.variant_id
FROM inventory_balances b
JOIN locations l ON l.id = b.location_id
JOIN product_variants pv ON pv.id = b.variant_id
WHERE b.business_id = 'e7a7ab63-98cd-440e-a2b5-69ce027f035d'
ORDER BY l.name, pv.sku;

-- 3. Tenant Immutable Inventory Ledger
SELECT 
    id AS ledger_id,
    created_at,
    event_type,
    quantity_delta,
    available_delta,
    damaged_delta,
    reference_type,
    reference_id,
    location_id,
    variant_id
FROM inventory_ledger
WHERE business_id = 'e7a7ab63-98cd-440e-a2b5-69ce027f035d'
ORDER BY created_at, id;
