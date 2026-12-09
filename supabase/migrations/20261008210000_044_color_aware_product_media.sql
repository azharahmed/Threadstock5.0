BEGIN;

ALTER TABLE public.product_media
    ADD COLUMN IF NOT EXISTS color_option_value_id uuid REFERENCES public.variant_option_values(id) ON DELETE RESTRICT,
    ADD COLUMN IF NOT EXISTS is_color_primary boolean NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS sort_order integer NOT NULL DEFAULT 0;
ALTER TABLE public.product_variants
    ADD COLUMN IF NOT EXISTS color_option_value_id uuid REFERENCES public.variant_option_values(id) ON DELETE RESTRICT;

CREATE OR REPLACE FUNCTION public.ensure_product_color_option(p_business_id uuid, p_value text)
RETURNS public.variant_option_values LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE v_option public.variant_option_values; v_value text := trim(regexp_replace(p_value, '\s+', ' ', 'g'));
BEGIN
    PERFORM public.require_business_access(p_business_id);
    IF NOT public.has_business_permission(p_business_id, 'inventory.manage') THEN
        RAISE EXCEPTION 'Permission denied: inventory.manage required' USING ERRCODE = '42501';
    END IF;
    IF v_value IS NULL OR v_value = '' THEN RAISE EXCEPTION 'Color is required'; END IF;
    INSERT INTO public.variant_option_values (business_id, option_type, value, normalized_value)
    VALUES (p_business_id, 'color', v_value, lower(v_value))
    ON CONFLICT (business_id, option_type, normalized_value) DO UPDATE SET normalized_value = excluded.normalized_value
    RETURNING * INTO v_option;
    RETURN v_option;
END;
$$;

INSERT INTO public.variant_option_values (business_id, option_type, value, normalized_value)
SELECT p.business_id, 'color', min(trim(regexp_replace(v.color, '\s+', ' ', 'g'))), lower(trim(regexp_replace(v.color, '\s+', ' ', 'g')))
FROM public.product_variants v JOIN public.products p ON p.id = v.product_id
WHERE nullif(trim(v.color), '') IS NOT NULL
GROUP BY p.business_id, lower(trim(regexp_replace(v.color, '\s+', ' ', 'g')))
ON CONFLICT (business_id, option_type, normalized_value) DO NOTHING;

UPDATE public.product_variants v SET color_option_value_id = o.id
FROM public.products p, public.variant_option_values o
WHERE p.id = v.product_id AND o.business_id = p.business_id AND o.option_type = 'color'
    AND o.normalized_value = lower(trim(regexp_replace(v.color, '\s+', ' ', 'g')))
    AND v.color_option_value_id IS NULL;

CREATE OR REPLACE FUNCTION public.link_variant_color_option()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE v_business_id uuid; v_value text := nullif(trim(regexp_replace(NEW.color, '\s+', ' ', 'g')), '');
BEGIN
    SELECT business_id INTO v_business_id FROM public.products WHERE id = NEW.product_id;
    IF TG_OP = 'UPDATE' AND NEW.color IS DISTINCT FROM OLD.color THEN NEW.color_option_value_id := NULL; END IF;
    IF v_value IS NULL THEN NEW.color_option_value_id := NULL;
    ELSIF NEW.color_option_value_id IS NULL THEN
        INSERT INTO public.variant_option_values (business_id, option_type, value, normalized_value)
        VALUES (v_business_id, 'color', v_value, lower(v_value))
        ON CONFLICT (business_id, option_type, normalized_value) DO UPDATE SET normalized_value = excluded.normalized_value
        RETURNING id INTO NEW.color_option_value_id;
    END IF;
    IF NEW.color_option_value_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.variant_option_values
        WHERE id = NEW.color_option_value_id AND business_id = v_business_id AND option_type = 'color') THEN
        RAISE EXCEPTION 'Color option does not belong to the product business';
    END IF;
    RETURN NEW;
END;
$$;
CREATE OR REPLACE TRIGGER product_variants_color_identity
    BEFORE INSERT OR UPDATE OF color, color_option_value_id, product_id ON public.product_variants
    FOR EACH ROW EXECUTE FUNCTION public.link_variant_color_option();

WITH ranked AS (
    SELECT id, row_number() OVER (PARTITION BY product_id ORDER BY sort_order, created_at, id) AS rank
    FROM public.product_media WHERE is_primary
)
UPDATE public.product_media m SET is_primary = false FROM ranked r WHERE m.id = r.id AND r.rank > 1;
CREATE UNIQUE INDEX IF NOT EXISTS product_media_one_product_primary ON public.product_media(product_id) WHERE is_primary;
CREATE UNIQUE INDEX IF NOT EXISTS product_media_one_color_primary ON public.product_media(product_id, color_option_value_id) WHERE is_color_primary;
CREATE UNIQUE INDEX IF NOT EXISTS product_media_unique_path ON public.product_media(product_id, storage_path);
ALTER TABLE public.product_media ADD CONSTRAINT product_media_color_primary_scope CHECK (NOT is_color_primary OR color_option_value_id IS NOT NULL);

CREATE OR REPLACE FUNCTION public.validate_product_media_color()
RETURNS trigger LANGUAGE plpgsql SET search_path TO 'pg_catalog', 'public'
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM public.products WHERE id = NEW.product_id AND business_id = NEW.business_id) THEN
        RAISE EXCEPTION 'Media product business mismatch';
    END IF;
    IF NEW.color_option_value_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.variant_option_values
        WHERE id = NEW.color_option_value_id AND business_id = NEW.business_id AND option_type = 'color') THEN
        RAISE EXCEPTION 'Media requires a color option from the same business';
    END IF;
    RETURN NEW;
END;
$$;
CREATE OR REPLACE TRIGGER product_media_color_identity
    BEFORE INSERT OR UPDATE ON public.product_media FOR EACH ROW EXECUTE FUNCTION public.validate_product_media_color();

CREATE OR REPLACE FUNCTION public.save_product_media(payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public'
AS $$
DECLARE
    v_business uuid := (payload->>'business_id')::uuid;
    v_product uuid := (payload->>'product_id')::uuid;
    v_items jsonb := payload->'items';
    v_item jsonb; v_color uuid; v_path text; v_id uuid;
BEGIN
    PERFORM public.require_business_access(v_business);
    IF NOT public.has_business_permission(v_business, 'inventory.manage') THEN
        RAISE EXCEPTION 'Permission denied: inventory.manage required' USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM public.products WHERE id = v_product AND business_id = v_business FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Product not found in this business'; END IF;
    IF jsonb_typeof(v_items) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Media items must be an array'; END IF;
    IF (SELECT count(*) FROM jsonb_array_elements(v_items) i WHERE (i->>'is_primary')::boolean) > 1
        OR EXISTS (SELECT 1 FROM jsonb_array_elements(v_items) i WHERE (i->>'is_color_primary')::boolean
            GROUP BY i->>'color_option_value_id' HAVING count(*) > 1) THEN
        RAISE EXCEPTION 'Only one primary image per scope is allowed';
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_items) i GROUP BY i->>'storage_path' HAVING count(*) > 1) THEN
        RAISE EXCEPTION 'Duplicate media path';
    END IF;
    FOR v_item IN SELECT value FROM jsonb_array_elements(coalesce(payload->'removed_ids', '[]'::jsonb)) LOOP
        v_id := (v_item #>> '{}')::uuid;
        IF EXISTS (SELECT 1 FROM public.product_media WHERE id = v_id AND (product_id <> v_product OR business_id <> v_business)) THEN
            RAISE EXCEPTION 'Media does not belong to this product';
        END IF;
        DELETE FROM public.product_media WHERE id = v_id AND product_id = v_product AND business_id = v_business;
    END LOOP;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_items) i WHERE (i->>'is_primary')::boolean) THEN
        UPDATE public.product_media SET is_primary = false WHERE product_id = v_product AND business_id = v_business AND is_primary;
    END IF;
    UPDATE public.product_media SET is_color_primary = false
    WHERE product_id = v_product AND business_id = v_business AND is_color_primary AND (
        color_option_value_id IN (SELECT (i->>'color_option_value_id')::uuid FROM jsonb_array_elements(v_items) i WHERE (i->>'is_color_primary')::boolean)
        OR storage_path IN (SELECT i->>'storage_path' FROM jsonb_array_elements(v_items) i));
    FOR v_item IN SELECT value FROM jsonb_array_elements(v_items) LOOP
        v_color := nullif(v_item->>'color_option_value_id', '')::uuid;
        v_path := v_item->>'storage_path';
        IF v_path IS NULL OR v_path NOT LIKE v_business::text || '/' || v_product::text || '/%' OR v_path LIKE '%..%' THEN
            RAISE EXCEPTION 'Media storage path must belong to this business and product';
        END IF;
        IF NOT EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id = 'product-media' AND name = v_path) THEN
            RAISE EXCEPTION 'Upload the image before saving its media record';
        END IF;
        IF v_item->>'id' IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.product_media
            WHERE id = (v_item->>'id')::uuid AND business_id = v_business AND product_id = v_product AND storage_path = v_path) THEN
            RAISE EXCEPTION 'Existing media record does not match this product';
        END IF;
        INSERT INTO public.product_media (business_id, product_id, storage_path, media_type, alt_text, is_primary, color_option_value_id, is_color_primary, sort_order)
        VALUES (v_business, v_product, v_path, 'image', v_item->>'name', coalesce((v_item->>'is_primary')::boolean, false), v_color,
            coalesce((v_item->>'is_color_primary')::boolean, false), coalesce((v_item->>'sort_order')::integer, 0))
        ON CONFLICT (product_id, storage_path) DO UPDATE SET
            alt_text = excluded.alt_text, is_primary = excluded.is_primary, color_option_value_id = excluded.color_option_value_id,
            is_color_primary = excluded.is_color_primary, sort_order = excluded.sort_order;
    END LOOP;
    RETURN (SELECT coalesce(jsonb_agg(to_jsonb(m) ORDER BY m.sort_order, m.created_at, m.id), '[]'::jsonb)
        FROM public.product_media m WHERE product_id = v_product AND business_id = v_business);
END;
$$;
REVOKE ALL ON FUNCTION public.ensure_product_color_option(uuid, text), public.save_product_media(jsonb), public.link_variant_color_option() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ensure_product_color_option(uuid, text), public.save_product_media(jsonb) TO authenticated;
COMMIT;
