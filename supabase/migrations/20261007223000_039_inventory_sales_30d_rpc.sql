-- Migration 039: Server-Authoritative 30-Day Product Sales Aggregation RPC
-- Computes units sold for products in a business/location scope over the last 30 days.
-- Only completed sales are counted; held, cancelled, failed, draft, or uncompleted records are excluded.
-- This function aggregates across sale_items joined with sales in a single grouped query.

CREATE OR REPLACE FUNCTION public.get_product_sales_30d(
    p_business_id UUID,
    p_location_id UUID DEFAULT NULL
)
RETURNS TABLE (
    product_id UUID,
    units_sold BIGINT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT
        si.product_id,
        COALESCE(SUM(si.quantity), 0)::BIGINT AS units_sold
    FROM public.sale_items si
    JOIN public.sales s ON s.id = si.sale_id
    WHERE s.business_id = p_business_id
      AND s.status = 'completed'
      AND COALESCE(s.completed_at, s.created_at) >= (NOW() - INTERVAL '30 days')
      AND (p_location_id IS NULL OR s.location_id = p_location_id)
      AND si.product_id IS NOT NULL
    GROUP BY si.product_id;
$$;

-- Grant execution privileges to authorized roles
GRANT EXECUTE ON FUNCTION public.get_product_sales_30d(UUID, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_product_sales_30d(UUID, UUID) TO service_role;
GRANT EXECUTE ON FUNCTION public.get_product_sales_30d(UUID, UUID) TO anon;
