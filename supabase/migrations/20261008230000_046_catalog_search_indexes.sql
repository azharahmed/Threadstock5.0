-- Migration 046: Catalog Search Indexes Optimization
-- Date: 2026-10-08
-- Description: Indexes to optimize catalog search by product name, SKU, barcode, and tags.
--
-- IMPORTANT: Migration prepared for review. NOT deployed.
-- Do NOT deploy automatically without explicit approval.

-- 1. Index on product tags for GIN unnesting / containment searches
CREATE INDEX IF NOT EXISTS idx_products_tags_gin
ON public.products USING gin (tags);

-- 2. Lowercase name index for prefix / equality product name search scoped by business and status
CREATE INDEX IF NOT EXISTS idx_products_name_lower
ON public.products (business_id, status, lower(name));

-- 3. Variant SKU lowercase index for fast barcode/SKU scanner and prefix searches
CREATE INDEX IF NOT EXISTS idx_product_variants_sku_lower
ON public.product_variants (status, lower(sku));

-- 4. Variant Barcode index (partial index where barcode is not null)
CREATE INDEX IF NOT EXISTS idx_product_variants_barcode
ON public.product_variants (barcode)
WHERE barcode IS NOT NULL;
