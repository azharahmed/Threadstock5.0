-- Migration 024: Most-Used Product Tags RPC
-- Date: 2026-10-07
-- Description: Server-side aggregation RPC for most-used product tags within a tenant.
--              Scopes by business_id, verifies membership/access, unnests text[] tags,
--              normalizes case-insensitively, and orders by distinct product usage count desc.
--
-- IMPORTANT: Migration prepared for review. NOT deployed.
-- Do NOT deploy automatically without explicit approval.

CREATE OR REPLACE FUNCTION public.get_most_used_product_tags(
    p_business_id uuid,
    p_limit integer default 8
)
RETURNS TABLE (
    normalized_tag text,
    display_tag text,
    usage_count bigint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $$
begin
    if p_business_id is null then
        raise exception 'business_id is required';
    end if;

    perform public.require_business_access(p_business_id);

    return query
    select
        lower(trim(tag)) as normalized_tag,
        min(trim(tag)) as display_tag,
        count(distinct p.id)::bigint as usage_count
    from public.products p
    cross join lateral unnest(coalesce(p.tags, '{}'::text[])) as tag
    where p.business_id = p_business_id
      and trim(tag) <> ''
    group by lower(trim(tag))
    order by usage_count desc, display_tag asc
    limit coalesce(p_limit, 8);
end;
$$;

ALTER FUNCTION public.get_most_used_product_tags(uuid, integer) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.get_most_used_product_tags(uuid, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_most_used_product_tags(uuid, integer) FROM anon;
GRANT EXECUTE ON FUNCTION public.get_most_used_product_tags(uuid, integer) TO authenticated;
GRANT ALL ON FUNCTION public.get_most_used_product_tags(uuid, integer) TO service_role;
