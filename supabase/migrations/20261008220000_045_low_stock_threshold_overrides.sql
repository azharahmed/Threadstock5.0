BEGIN;

-- Per-variant low stock threshold overrides.
-- NULL means "inherit the product default" (public.products.low_stock_threshold).
ALTER TABLE public.product_variants
    ADD COLUMN IF NOT EXISTS low_stock_threshold integer;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'product_variants_low_stock_threshold_non_negative'
    ) THEN
        ALTER TABLE public.product_variants
            ADD CONSTRAINT product_variants_low_stock_threshold_non_negative
            CHECK (low_stock_threshold IS NULL OR low_stock_threshold >= 0);
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'products_low_stock_threshold_non_negative'
    ) THEN
        ALTER TABLE public.products
            ADD CONSTRAINT products_low_stock_threshold_non_negative
            CHECK (low_stock_threshold IS NULL OR low_stock_threshold >= 0) NOT VALID;
    END IF;
END $$;

-- Saves the product default threshold and (optionally) per-variant overrides atomically.
-- payload:
--   business_id uuid, product_id uuid,
--   default_threshold integer (required, >= 0),
--   mode text: 'all' (clear every override) | 'per_variant',
--   overrides: [{ variant_id uuid, threshold integer|null }]  (null = inherit default)
-- Only configuration columns are touched. Stock balances, ledger and sales are never modified.
CREATE OR REPLACE FUNCTION public.save_low_stock_thresholds(payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE
    v_business uuid := (payload->>'business_id')::uuid;
    v_product uuid := (payload->>'product_id')::uuid;
    v_default integer := (payload->>'default_threshold')::integer;
    v_mode text := coalesce(payload->>'mode', 'all');
    v_item jsonb;
    v_variant uuid;
    v_value integer;
BEGIN
    PERFORM public.require_business_access(v_business);
    IF NOT public.has_business_permission(v_business, 'inventory.manage') THEN
        RAISE EXCEPTION 'Permission denied: inventory.manage required' USING ERRCODE = '42501';
    END IF;
    IF v_default IS NULL OR v_default < 0 THEN
        RAISE EXCEPTION 'Low stock threshold must be zero or greater';
    END IF;
    IF v_mode NOT IN ('all', 'per_variant') THEN
        RAISE EXCEPTION 'Invalid threshold mode';
    END IF;

    PERFORM 1 FROM public.products WHERE id = v_product AND business_id = v_business FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Product not found in this business'; END IF;

    UPDATE public.products
    SET low_stock_threshold = v_default, updated_at = now()
    WHERE id = v_product AND business_id = v_business;

    IF v_mode = 'all' THEN
        UPDATE public.product_variants SET low_stock_threshold = NULL
        WHERE product_id = v_product AND low_stock_threshold IS NOT NULL;
    ELSE
        IF jsonb_typeof(coalesce(payload->'overrides', '[]'::jsonb)) IS DISTINCT FROM 'array' THEN
            RAISE EXCEPTION 'Overrides must be an array';
        END IF;
        FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(payload->'overrides', '[]'::jsonb)) LOOP
            v_variant := (v_item->>'variant_id')::uuid;
            v_value := nullif(v_item->>'threshold', '')::integer;
            IF v_value IS NOT NULL AND v_value < 0 THEN
                RAISE EXCEPTION 'Variant threshold must be zero or greater';
            END IF;
            UPDATE public.product_variants SET low_stock_threshold = v_value
            WHERE id = v_variant AND product_id = v_product;
            IF NOT FOUND THEN RAISE EXCEPTION 'Variant does not belong to this product'; END IF;
        END LOOP;
    END IF;

    RETURN jsonb_build_object(
        'product_id', v_product,
        'default_threshold', v_default,
        'overrides', (
            SELECT coalesce(jsonb_agg(jsonb_build_object('variant_id', id, 'threshold', low_stock_threshold)), '[]'::jsonb)
            FROM public.product_variants
            WHERE product_id = v_product AND low_stock_threshold IS NOT NULL
        )
    );
END;
$$;

REVOKE ALL ON FUNCTION public.save_low_stock_thresholds(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.save_low_stock_thresholds(jsonb) TO authenticated;

COMMIT;
