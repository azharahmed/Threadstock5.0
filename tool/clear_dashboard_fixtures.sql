-- Clear sales, returns, and customers to test Fresh Workspace onboarding state
DELETE FROM sale_returns WHERE business_id = '11111111-1111-1111-1111-111111111111';
DELETE FROM sale_items WHERE sale_id IN (SELECT id FROM sales WHERE business_id = '11111111-1111-1111-1111-111111111111');
DELETE FROM sales WHERE business_id = '11111111-1111-1111-1111-111111111111';
DELETE FROM customers WHERE business_id = '11111111-1111-1111-1111-111111111111';
UPDATE purchase_orders SET status = 'draft' WHERE business_id = '11111111-1111-1111-1111-111111111111';
UPDATE stock_transfers SET status = 'received' WHERE business_id = '11111111-1111-1111-1111-111111111111';
