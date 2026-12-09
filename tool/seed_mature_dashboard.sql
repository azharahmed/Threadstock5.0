-- Seed mature dashboard fixtures for Pilot Boutique Ltd
DELETE FROM sale_returns WHERE business_id = '11111111-1111-1111-1111-111111111111';
DELETE FROM sale_items WHERE sale_id IN (SELECT id FROM sales WHERE business_id = '11111111-1111-1111-1111-111111111111');
DELETE FROM sales WHERE business_id = '11111111-1111-1111-1111-111111111111';
DELETE FROM customers WHERE business_id = '11111111-1111-1111-1111-111111111111';

-- Customer
INSERT INTO customers (id, business_id, name, email, phone)
VALUES ('c1111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111111', 'Aria Montgomery', 'aria@pilot.example', '+15550144');

-- Sale at Flagship Store
INSERT INTO sales (id, business_id, location_id, sale_number, customer_id, status, subtotal_minor, discount_minor, tax_minor, total_minor, currency_code, completed_at, created_at)
VALUES (
  'a1111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111111',
  '22222222-2222-2222-2222-222222222222',
  'SO-2026-STAGE1-001',
  'c1111111-1111-1111-1111-111111111111',
  'completed',
  1140000,
  0,
  60000,
  1200000,
  'INR',
  now(),
  now()
);

-- Sale line items
INSERT INTO sale_items (id, sale_id, product_id, variant_id, sku_snapshot, product_name_snapshot, variant_title_snapshot, quantity, unit_price_minor, unit_cost_minor, discount_minor, taxable_amount_minor, tax_minor, line_total_minor)
VALUES (
  'b1111111-1111-1111-1111-111111111111',
  'a1111111-1111-1111-1111-111111111111',
  '44444444-4444-4444-4444-444444444444',
  '55555555-5555-5555-5555-555555555555',
  'SILK-GOWN-S',
  'Silk Evening Gown',
  'Small / Emerald',
  2,
  570000,
  250000,
  0,
  1140000,
  60000,
  1200000
);

-- Sale Return with refund
INSERT INTO sale_returns (id, business_id, location_id, sale_id, return_number, reason, refund_subtotal_minor, refund_tax_minor, refund_total_minor, refund_method, status, created_at)
VALUES (
  'd1111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111111',
  '22222222-2222-2222-2222-222222222222',
  'a1111111-1111-1111-1111-111111111111',
  'RET-2026-STAGE1-001',
  'Customer exchange',
  190000,
  10000,
  200000,
  'original_payment',
  'completed',
  now()
);

-- Open Purchase Order
UPDATE purchase_orders SET status = 'ordered'
WHERE business_id = '11111111-1111-1111-1111-111111111111'
  AND id = (SELECT id FROM purchase_orders WHERE business_id = '11111111-1111-1111-1111-111111111111' LIMIT 1);

-- Pending Stock Transfers: 1 in_transit, 1 draft (awaiting dispatch)
UPDATE stock_transfers SET status = 'in_transit'
WHERE business_id = '11111111-1111-1111-1111-111111111111'
  AND transfer_number = 'TRF-20261013-0001';

UPDATE stock_transfers SET status = 'draft'
WHERE business_id = '11111111-1111-1111-1111-111111111111'
  AND transfer_number = 'TRF-20261013-0002';
