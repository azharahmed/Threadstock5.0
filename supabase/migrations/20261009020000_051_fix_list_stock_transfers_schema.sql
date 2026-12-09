-- ============================================================================
-- Migration: 051_fix_list_stock_transfers_schema.sql
-- Description: Align list_stock_transfers and create_stock_transfer RPCs with live
--              stock_transfers schema (removes non-existent expected_date column).
-- ============================================================================

-- 1. Drop existing functions to allow altering output row type (Error 42P13 prevention)
DROP FUNCTION IF EXISTS public.list_stock_transfers(uuid);
DROP FUNCTION IF EXISTS public.create_stock_transfer(uuid, uuid, uuid, text, text, jsonb, date);
DROP FUNCTION IF EXISTS public.create_stock_transfer(uuid, uuid, uuid, text, text, jsonb);

-- 2. Re-create list_stock_transfers without expected_date
CREATE OR REPLACE FUNCTION public.list_stock_transfers(
    p_business_id uuid
)
RETURNS TABLE (
    id uuid,
    transfer_number text,
    source_location_id uuid,
    source_location_name text,
    destination_location_id uuid,
    destination_location_name text,
    status text,
    notes text,
    total_items bigint,
    total_units bigint,
    created_at timestamptz,
    updated_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RETURN QUERY
    SELECT
        t.id,
        t.transfer_number,
        t.source_location_id,
        COALESCE(loc_src.name, 'Unknown Location') AS source_location_name,
        t.destination_location_id,
        COALESCE(loc_dst.name, 'Unknown Location') AS destination_location_name,
        t.status,
        t.notes,
        COALESCE(count(tl.id), 0) AS total_items,
        COALESCE(sum(tl.quantity), 0) AS total_units,
        t.created_at,
        t.updated_at
    FROM public.stock_transfers t
    LEFT JOIN public.locations loc_src ON loc_src.id = t.source_location_id
    LEFT JOIN public.locations loc_dst ON loc_dst.id = t.destination_location_id
    LEFT JOIN public.stock_transfer_lines tl ON tl.transfer_id = t.id
    WHERE t.business_id = p_business_id
    GROUP BY t.id, loc_src.name, loc_dst.name
    ORDER BY t.created_at DESC;
END;
$$;

ALTER FUNCTION public.list_stock_transfers(uuid) OWNER TO postgres;
GRANT EXECUTE ON FUNCTION public.list_stock_transfers(uuid) TO authenticated;

-- 3. Re-create create_stock_transfer without expected_date
CREATE OR REPLACE FUNCTION public.create_stock_transfer(
    p_business_id uuid,
    p_source_location_id uuid,
    p_destination_location_id uuid,
    p_status text DEFAULT 'draft',
    p_notes text DEFAULT NULL,
    p_lines jsonb DEFAULT '[]'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_has_perm boolean;
    v_transfer_id uuid;
    v_transfer_number text;
    v_seq integer;
    v_line record;
    v_resolved_vid uuid;
BEGIN
    -- Permission check
    v_has_perm := public.is_business_owner(p_business_id)
        OR public.has_business_permission(p_business_id, 'transfers.manage');

    IF NOT v_has_perm THEN
        RAISE EXCEPTION 'Access denied: requires transfers.manage permission';
    END IF;

    IF p_source_location_id = p_destination_location_id THEN
        RAISE EXCEPTION 'Source and destination locations must be different';
    END IF;

    -- Generate Transfer Number: TRF-YYYYMMDD-XXXX
    SELECT count(*) + 1 INTO v_seq
    FROM public.stock_transfers
    WHERE business_id = p_business_id;

    v_transfer_number := 'TRF-' || to_char(now(), 'YYYYMMDD') || '-' || lpad(v_seq::text, 4, '0');

    -- Insert Transfer Header (aligning with live schema: no expected_date)
    INSERT INTO public.stock_transfers (
        business_id,
        transfer_number,
        source_location_id,
        destination_location_id,
        status,
        notes,
        created_by
    ) VALUES (
        p_business_id,
        v_transfer_number,
        p_source_location_id,
        p_destination_location_id,
        p_status,
        p_notes,
        auth.uid()
    ) RETURNING id INTO v_transfer_id;

    -- Insert Lines
    IF p_lines IS NOT NULL AND jsonb_array_length(p_lines) > 0 THEN
        FOR v_line IN SELECT * FROM jsonb_to_recordset(p_lines) AS x(
            variant_id uuid,
            product_name text,
            sku text,
            quantity integer
        )
        LOOP
            IF v_line.quantity <= 0 THEN
                RAISE EXCEPTION 'Transfer quantity must be greater than zero for %', v_line.product_name;
            END IF;

            v_resolved_vid := v_line.variant_id;
            IF v_resolved_vid IS NULL AND v_line.sku IS NOT NULL THEN
                SELECT id INTO v_resolved_vid
                FROM public.product_variants
                WHERE business_id = p_business_id AND sku = v_line.sku
                LIMIT 1;
            END IF;

            INSERT INTO public.stock_transfer_lines (
                transfer_id,
                business_id,
                variant_id,
                product_name,
                sku,
                quantity
            ) VALUES (
                v_transfer_id,
                p_business_id,
                v_resolved_vid,
                v_line.product_name,
                v_line.sku,
                v_line.quantity
            );
        END LOOP;
    END IF;

    -- If created with in_transit status, ship it immediately
    IF p_status = 'in_transit' THEN
        PERFORM public.ship_stock_transfer(v_transfer_id);
    END IF;

    RETURN jsonb_build_object(
        'id', v_transfer_id,
        'transfer_number', v_transfer_number,
        'status', p_status,
        'message', 'Transfer created successfully'
    );
END;
$$;

ALTER FUNCTION public.create_stock_transfer(uuid, uuid, uuid, text, text, jsonb) OWNER TO postgres;
GRANT EXECUTE ON FUNCTION public.create_stock_transfer(uuid, uuid, uuid, text, text, jsonb) TO authenticated;
