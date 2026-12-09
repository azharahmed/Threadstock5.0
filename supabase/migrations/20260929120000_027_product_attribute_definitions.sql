-- Migration 027: Product Attribute Definitions and Values
-- Date: 2026-09-29
-- Description: Adds schema for business-specific custom product and variant attribute definitions
--              and normalized attribute values, with granular RBAC (inventory.manage / inventory.view).
--
-- IMPORTANT: Migration prepared for review. NOT deployed automatically.

-- 1. Product Attribute Definitions
CREATE TABLE IF NOT EXISTS public.product_attribute_definitions (
    id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
    business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
    name text NOT NULL CONSTRAINT attribute_definitions_name_check CHECK (length(trim(both from name)) > 0),
    code text NOT NULL CONSTRAINT attribute_definitions_code_check CHECK (length(trim(both from code)) > 0),
    data_type text NOT NULL CONSTRAINT attribute_definitions_data_type_check CHECK (data_type IN ('text', 'number', 'select', 'multi_select', 'boolean')),
    applies_to text NOT NULL CONSTRAINT attribute_definitions_applies_to_check CHECK (applies_to IN ('product', 'variant')),
    options jsonb DEFAULT '[]'::jsonb NOT NULL,
    required boolean DEFAULT false NOT NULL,
    status text DEFAULT 'active' NOT NULL CONSTRAINT attribute_definitions_status_check CHECK (status IN ('active', 'archived')),
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT uq_attribute_definitions_business_code UNIQUE (business_id, code)
);

CREATE INDEX IF NOT EXISTS idx_attribute_definitions_business_id
    ON public.product_attribute_definitions USING btree (business_id);

CREATE INDEX IF NOT EXISTS idx_attribute_definitions_applies_to
    ON public.product_attribute_definitions USING btree (business_id, applies_to);

-- 2. Product Attribute Values
CREATE TABLE IF NOT EXISTS public.product_attribute_values (
    id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
    business_id uuid NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
    attribute_definition_id uuid NOT NULL REFERENCES public.product_attribute_definitions(id) ON DELETE CASCADE,
    product_id uuid REFERENCES public.products(id) ON DELETE CASCADE,
    variant_id uuid REFERENCES public.product_variants(id) ON DELETE CASCADE,
    value jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_attribute_value_target CHECK (
        (product_id IS NOT NULL AND variant_id IS NULL) OR
        (product_id IS NULL AND variant_id IS NOT NULL)
    )
);

CREATE INDEX IF NOT EXISTS idx_attribute_values_business_id
    ON public.product_attribute_values USING btree (business_id);

CREATE INDEX IF NOT EXISTS idx_attribute_values_definition_id
    ON public.product_attribute_values USING btree (attribute_definition_id);

CREATE UNIQUE INDEX IF NOT EXISTS uq_attribute_values_product
    ON public.product_attribute_values (attribute_definition_id, product_id)
    WHERE product_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_attribute_values_variant
    ON public.product_attribute_values (attribute_definition_id, variant_id)
    WHERE variant_id IS NOT NULL;

-- 3. Row Level Security (RLS)
ALTER TABLE public.product_attribute_definitions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_attribute_values ENABLE ROW LEVEL SECURITY;

-- Definitions RLS
CREATE POLICY "product_attribute_definitions_select"
    ON public.product_attribute_definitions
    FOR SELECT
    USING (
        public.is_business_member(business_id, auth.uid()) OR
        public.is_business_owner(business_id)
    );

CREATE POLICY "product_attribute_definitions_modify"
    ON public.product_attribute_definitions
    FOR ALL
    USING (
        public.is_business_owner(business_id) OR
        public.has_business_permission(business_id, 'inventory.manage')
    )
    WITH CHECK (
        public.is_business_owner(business_id) OR
        public.has_business_permission(business_id, 'inventory.manage')
    );

-- Values RLS
CREATE POLICY "product_attribute_values_select"
    ON public.product_attribute_values
    FOR SELECT
    USING (
        public.is_business_member(business_id, auth.uid()) OR
        public.is_business_owner(business_id)
    );

CREATE POLICY "product_attribute_values_modify"
    ON public.product_attribute_values
    FOR ALL
    USING (
        public.is_business_owner(business_id) OR
        public.has_business_permission(business_id, 'inventory.manage')
    )
    WITH CHECK (
        public.is_business_owner(business_id) OR
        public.has_business_permission(business_id, 'inventory.manage')
    );

-- 4. Triggers for updated_at
CREATE OR REPLACE TRIGGER trg_product_attribute_definitions_set_updated_at
    BEFORE UPDATE ON public.product_attribute_definitions
    FOR EACH ROW
    EXECUTE FUNCTION public.set_collection_updated_at();

CREATE OR REPLACE TRIGGER trg_product_attribute_values_set_updated_at
    BEFORE UPDATE ON public.product_attribute_values
    FOR EACH ROW
    EXECUTE FUNCTION public.set_collection_updated_at();

-- 5. Grants
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.product_attribute_definitions TO authenticated;
GRANT ALL ON TABLE public.product_attribute_definitions TO service_role;

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.product_attribute_values TO authenticated;
GRANT ALL ON TABLE public.product_attribute_values TO service_role;
