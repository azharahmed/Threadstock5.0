-- ============================================================================
-- Migration: 20261008200000_043_reusable_variant_option_values.sql
-- Description: Reusable Business Variant Option Values (Colors & Sizes Library)
-- Architecture:
--   - public.variant_option_values table scoped by business_id
--   - Normalized values for duplicate prevention (case-insensitive, trimmed)
--   - Granular RBAC (is_business_member, inventory.manage)
--   - Row Level Security (RLS) enabled
--
-- IMPORTANT: Migration prepared for review. DO NOT deploy automatically.
-- ============================================================================

-- 1. Create variant_option_values table
CREATE TABLE IF NOT EXISTS public.variant_option_values (
    id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
    business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
    option_type text NOT NULL CONSTRAINT chk_variant_option_values_type CHECK (option_type IN ('color', 'size')),
    value text NOT NULL CONSTRAINT chk_variant_option_values_value CHECK (length(trim(both from value)) > 0),
    normalized_value text NOT NULL CONSTRAINT chk_variant_option_values_normalized CHECK (length(trim(both from normalized_value)) > 0),
    sku_code text,
    is_system boolean DEFAULT false NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    sort_order integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT uq_variant_option_values UNIQUE (business_id, option_type, normalized_value)
);

-- 2. Indexes
CREATE INDEX IF NOT EXISTS idx_variant_option_values_business_type
    ON public.variant_option_values USING btree (business_id, option_type, is_active);

CREATE INDEX IF NOT EXISTS idx_variant_option_values_normalized
    ON public.variant_option_values USING btree (business_id, normalized_value);

-- 3. Row Level Security
ALTER TABLE public.variant_option_values ENABLE ROW LEVEL SECURITY;

CREATE POLICY "variant_option_values_select"
    ON public.variant_option_values
    FOR SELECT
    USING (
        public.is_business_member(business_id, auth.uid()) OR
        public.is_business_owner(business_id)
    );

CREATE POLICY "variant_option_values_modify"
    ON public.variant_option_values
    FOR ALL
    USING (
        public.is_business_owner(business_id) OR
        public.has_business_permission(business_id, 'inventory.manage')
    )
    WITH CHECK (
        public.is_business_owner(business_id) OR
        public.has_business_permission(business_id, 'inventory.manage')
    );

-- 4. Trigger for updated_at
CREATE OR REPLACE TRIGGER trg_variant_option_values_set_updated_at
    BEFORE UPDATE ON public.variant_option_values
    FOR EACH ROW
    EXECUTE FUNCTION public.set_variant_updated_at();

-- 5. Grants
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.variant_option_values TO authenticated;
GRANT ALL ON TABLE public.variant_option_values TO service_role;

-- 6. Comments
COMMENT ON TABLE public.variant_option_values IS
'Authoritative business-scoped library of reusable variant option values (colors, sizes) across products.';
COMMENT ON COLUMN public.variant_option_values.normalized_value IS
'Trimmed, space-collapsed, lowercase string ensuring Off White, off white, and OFF WHITE map to a single library row.';
