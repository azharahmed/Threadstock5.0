-- =============================================================================
-- Rollback 086: Restore prior product-media policies & drop session RPCs
-- =============================================================================
BEGIN;

DROP FUNCTION IF EXISTS public.revoke_user_session(uuid);
DROP FUNCTION IF EXISTS public.get_user_sessions();

DROP POLICY IF EXISTS product_media_storage_select ON storage.objects;
DROP POLICY IF EXISTS product_media_storage_insert ON storage.objects;
DROP POLICY IF EXISTS product_media_storage_update ON storage.objects;
DROP POLICY IF EXISTS product_media_storage_delete ON storage.objects;

UPDATE storage.buckets
SET public = true
WHERE id = 'product-media';

CREATE POLICY product_media_storage_select
    ON storage.objects
    FOR SELECT
    TO public
    USING (bucket_id = 'product-media');

CREATE POLICY product_media_storage_insert
    ON storage.objects
    FOR INSERT
    TO public
    WITH CHECK (
        bucket_id = 'product-media'
        AND auth.role() = 'authenticated'
        AND public.has_business_permission(((storage.foldername(name))[1])::uuid, 'inventory.manage')
    );

CREATE POLICY product_media_storage_update
    ON storage.objects
    FOR UPDATE
    TO public
    USING (
        bucket_id = 'product-media'
        AND auth.role() = 'authenticated'
        AND public.has_business_permission(((storage.foldername(name))[1])::uuid, 'inventory.manage')
    )
    WITH CHECK (
        bucket_id = 'product-media'
        AND auth.role() = 'authenticated'
        AND public.has_business_permission(((storage.foldername(name))[1])::uuid, 'inventory.manage')
    );

CREATE POLICY product_media_storage_delete
    ON storage.objects
    FOR DELETE
    TO public
    USING (
        bucket_id = 'product-media'
        AND auth.role() = 'authenticated'
        AND public.has_business_permission(((storage.foldername(name))[1])::uuid, 'inventory.manage')
    );

DROP FUNCTION IF EXISTS public.can_manage_business_media(text);
DROP FUNCTION IF EXISTS public.can_read_business_media(text);

COMMIT;
