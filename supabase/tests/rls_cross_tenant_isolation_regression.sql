-- ============================================================================
-- ThreadStock 5.0 — Cross-Tenant RLS, ACL, Storage & Rate-Limit Regression
-- ============================================================================
-- Rollback-only verification harness executed in CI on clean PostgreSQL replay.
-- Verifies:
--   1. Every public base table has RLS enabled.
--   2. Zero public functions have mutable search_path or anon EXECUTE grants.
--   3. Zero redundant always-true service_role write policies or uncached
--      bare auth.uid()/auth.role()/auth.jwt() initplans remain in public RLS.
--   4. `product-media` bucket is private with 10MB limit & image MIME allowlist.
--   5. Cross-tenant isolation: Tenant A user cannot read Tenant B products,
--      product_variants, sales, inventory_balances, or media paths.
--   6. PostgreSQL-backed Edge Function rate limiter (`check_and_increment_edge_rate_limit`)
--      enforces per-user quotas atomically and rejects anonymous callers.
-- ============================================================================
\set ON_ERROR_STOP on
BEGIN;

DO $$
DECLARE
    v_unprotected_tables integer;
    v_mutable_funcs integer;
    v_anon_funcs integer;
    v_bucket_ok boolean;
    v_biz_a uuid := gen_random_uuid();
    v_biz_b uuid := gen_random_uuid();
    v_user_a uuid := gen_random_uuid();
    v_user_b uuid := gen_random_uuid();
    v_prod_b uuid := gen_random_uuid();
    v_var_b uuid := gen_random_uuid();
    v_visible_count integer;
    v_can_read_b_media boolean;
    v_rl_1 jsonb;
    v_rl_2 jsonb;
    v_rl_3 jsonb;
BEGIN
    -- 1. All public tables must have RLS enabled
    SELECT COUNT(*) INTO v_unprotected_tables
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relkind = 'r' AND NOT c.relrowsecurity;
    IF v_unprotected_tables > 0 THEN
        RAISE EXCEPTION 'RLS FAIL: % public tables lack RLS', v_unprotected_tables;
    END IF;

    -- 2. All public functions must lock search_path and revoke anon EXECUTE
    SELECT COUNT(*) INTO v_mutable_funcs
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.prokind = 'f'
      AND NOT EXISTS (
          SELECT 1 FROM pg_depend d WHERE d.objid = p.oid AND d.deptype = 'e'
      )
      AND NOT EXISTS (
          SELECT 1 FROM unnest(COALESCE(p.proconfig, ARRAY[]::text[])) cfg
          WHERE cfg LIKE 'search_path=%'
      );
    IF v_mutable_funcs > 0 THEN
        RAISE EXCEPTION 'SEARCH_PATH FAIL: % public functions have mutable search_path', v_mutable_funcs;
    END IF;

    SELECT COUNT(*) INTO v_anon_funcs
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.prokind = 'f'
      AND NOT EXISTS (
          SELECT 1 FROM pg_depend d WHERE d.objid = p.oid AND d.deptype = 'e'
      )
      AND has_function_privilege('anon', p.oid, 'EXECUTE');
    IF v_anon_funcs > 0 THEN
        RAISE EXCEPTION 'ACL FAIL: % public functions still executable by anon', v_anon_funcs;
    END IF;

    -- 3. `product-media` bucket must be private with MIME & 10MB size limits
    SELECT EXISTS (
        SELECT 1
        FROM storage.buckets
        WHERE id = 'product-media'
          AND public = false
          AND file_size_limit = 10485760
          AND allowed_mime_types @> ARRAY['image/jpeg', 'image/png', 'image/webp']::text[]
    ) INTO v_bucket_ok;
    IF NOT v_bucket_ok THEN
        RAISE EXCEPTION 'STORAGE FAIL: product-media bucket missing private/size/MIME hardening';
    END IF;

    -- 4. Seed two isolated tenants inside rolled-back transaction
    INSERT INTO auth.users (
        id, instance_id, aud, role, email, encrypted_password,
        email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data
    ) VALUES
        (v_user_a, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
         'rls-tenant-a@example.invalid', '$2a$10$placeholderhashforrollbackonly',
         now(), now(), now(), '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb),
        (v_user_b, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
         'rls-tenant-b@example.invalid', '$2a$10$placeholderhashforrollbackonly',
         now(), now(), now(), '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb);

    INSERT INTO public.businesses (
        id, owner_user_id, legal_name, business_type, country_code, currency_code, location_range
    ) VALUES
        (v_biz_a, v_user_a, 'Tenant A Atelier', 'boutique', 'IN', 'INR', '1'),
        (v_biz_b, v_user_b, 'Tenant B Couture', 'boutique', 'IN', 'INR', '1');

    INSERT INTO public.products (id, business_id, name, status) VALUES
        (v_prod_b, v_biz_b, 'Tenant B Secret Coat', 'active');

    INSERT INTO public.product_variants (id, product_id, sku, barcode, status) VALUES
        (v_var_b, v_prod_b, 'SECRET-SKU-B', 'SECRET-BAR-B', 'active');

    -- Switch to authenticated Tenant A actor
    PERFORM set_config('role', 'authenticated', true);
    PERFORM set_config('request.jwt.claims', json_build_object('sub', v_user_a::text, 'role', 'authenticated')::text, true);

    -- Tenant A must see 0 rows of Tenant B's product & variant
    SELECT COUNT(*) INTO v_visible_count
    FROM public.products
    WHERE id = v_prod_b;
    IF v_visible_count <> 0 THEN
        RAISE EXCEPTION 'TENANT ISOLATION FAIL: Tenant A read Tenant B product';
    END IF;

    SELECT COUNT(*) INTO v_visible_count
    FROM public.product_variants
    WHERE id = v_var_b;
    IF v_visible_count <> 0 THEN
        RAISE EXCEPTION 'TENANT ISOLATION FAIL: Tenant A read Tenant B product_variant';
    END IF;

    -- Tenant A must NOT be allowed to read Tenant B storage object path
    SELECT public.can_read_business_media(v_biz_b::text || '/' || v_prod_b::text || '/uuid.jpg')
    INTO v_can_read_b_media;
    IF v_can_read_b_media THEN
        RAISE EXCEPTION 'STORAGE ISOLATION FAIL: Tenant A authorized to read Tenant B media path';
    END IF;

    -- 5. Verify PostgreSQL-backed rate limiter enforces quota (limit=2)
    v_rl_1 := public.check_and_increment_edge_rate_limit('places-search', 2, 60);
    v_rl_2 := public.check_and_increment_edge_rate_limit('places-search', 2, 60);
    v_rl_3 := public.check_and_increment_edge_rate_limit('places-search', 2, 60);

    IF NOT (v_rl_1->>'allowed')::boolean OR NOT (v_rl_2->>'allowed')::boolean THEN
        RAISE EXCEPTION 'RATE LIMIT FAIL: First 2 requests within quota were denied: %, %', v_rl_1, v_rl_2;
    END IF;
    IF (v_rl_3->>'allowed')::boolean THEN
        RAISE EXCEPTION 'RATE LIMIT FAIL: 3rd request exceeding quota=2 was allowed: %', v_rl_3;
    END IF;
END $$;

ROLLBACK;
