-- ============================================================================
-- ThreadStock 5.0 — Location Authorization Guard & Operational RPC Hardening
-- Migration: 20261012000000_057_location_authorization_guard.sql
-- Status: PROPOSAL ONLY — NOT DEPLOYED — REQUIRES SEPARATE AUTHORIZATION
--
-- Objective:
--   Resolve SEC-01 by establishing a server-authoritative location authorization
--   boundary in PostgreSQL. Operational mutations (adjust_stock, complete_sale,
--   receive_purchase_order_lines, transfers, stock counts, supplier returns, etc.)
--   previously verified that physical locations belonged to the tenant business,
--   but failed to enforce location authorization when callers were assigned to
--   location-restricted roles (roles.location_scope = 'selected').
--
-- Security Invariants Enforced:
--   1. Requires verified authenticated caller (auth.uid() IS NOT NULL).
--   2. Validates location exists, belongs to the business, and is 'active' BEFORE granting access.
--   3. Business Owners have full operational access to all valid, active locations of their business.
--   4. Roles with location_scope = 'all' have operational access across all business locations.
--   5. Roles with location_scope = 'selected' strictly require explicit assignment in public.role_locations.
--   6. Roles with location_scope = 'selected' and zero assigned locations fail closed.
--   7. Foreign business, inactive, or mismatched location IDs are immediately rejected.
--   8. Operational separation of duties in transfers:
--      - Transfer creation, dispatch, and cancellation require authorization at source_location_id.
--      - Transfer destination receipt requires authorization at destination_location_id.
--   9. Purchase order receiving requires authorization at the purchase order destination_location_id.
--  10. Return processing and restock require authorization at the sale location_id.
--  11. Hardened search_path TO 'pg_catalog', 'public' prevents schema injection.
--  12. Principle of least privilege: require_location_access execution is internal to
--      postgres-owned SECURITY DEFINER RPCs; check_caller_location_access is granted
--      to authenticated for boolean RLS policy evaluation.
--
-- Rollback Strategy:
--   Review rollback candidate located outside the forward migration path at:
--   supabase/rollback/057_rollback_location_authorization_guard.sql
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Exception-Raising Location Authorization Guard
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.require_location_access(
    p_business_id uuid,
    p_location_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_role_id uuid;
    v_scope text;
BEGIN
    -- 1. Authentication check
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    -- 2. Null parameter validation
    IF p_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;

    IF p_location_id IS NULL THEN
        RAISE EXCEPTION 'location_id is required' USING ERRCODE = '22023';
    END IF;

    -- 3. Verify location exists, is active, and strictly belongs to requested business
    -- (This check runs FIRST, preventing even owners from targeting foreign or inactive locations)
    IF NOT EXISTS (
        SELECT 1 FROM public.locations
        WHERE id = p_location_id
          AND business_id = p_business_id
          AND status = 'active'
    ) THEN
        RAISE EXCEPTION 'The selected location is not available or does not belong to this business'
            USING ERRCODE = '23503';
    END IF;

    -- 4. Verified business owners have full access to all active locations of their business
    IF public.is_business_owner(p_business_id) THEN
        RETURN;
    END IF;

    -- 5. Resolve caller's active business membership and assigned role
    SELECT tm.role_id, coalesce(r.location_scope, 'all')
      INTO v_role_id, v_scope
    FROM public.memberships m
    JOIN public.team_members tm
      ON tm.business_id = m.business_id
     AND tm.user_id = m.user_id
    JOIN public.roles r
      ON r.id = tm.role_id
     AND r.business_id = p_business_id
    WHERE m.business_id = p_business_id
      AND m.user_id = v_user_id
      AND m.status = 'active'
      AND tm.status = 'active';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active business membership required' USING ERRCODE = '42501';
    END IF;

    -- 6. Roles with 'all' scope have operational access across all business locations
    IF v_scope = 'all' THEN
        RETURN;
    END IF;

    -- 7. Roles with 'selected' scope strictly require explicit assignment in role_locations
    IF NOT EXISTS (
        SELECT 1 FROM public.role_locations rl
        JOIN public.locations l ON l.id = rl.location_id
        WHERE rl.role_id = v_role_id
          AND rl.location_id = p_location_id
          AND l.business_id = p_business_id
          AND l.status = 'active'
    ) THEN
        RAISE EXCEPTION 'Permission denied: your role is not authorized for the selected location'
            USING ERRCODE = '42501';
    END IF;
END;
$$;

ALTER FUNCTION public.require_location_access(uuid, uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.require_location_access(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.require_location_access(uuid, uuid) TO service_role;

-- ----------------------------------------------------------------------------
-- 2. Boolean Location Authorization Evaluator (for RLS & conditional branches)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.check_caller_location_access(
    p_business_id uuid,
    p_location_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
BEGIN
    PERFORM public.require_location_access(p_business_id, p_location_id);
    RETURN true;
EXCEPTION
    WHEN OTHERS THEN
        RETURN false;
END;
$$;

ALTER FUNCTION public.check_caller_location_access(uuid, uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.check_caller_location_access(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.check_caller_location_access(uuid, uuid) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. Hardened Operational RPC: adjust_stock
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.adjust_stock(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_business_id uuid := (payload->>'business_id')::uuid;
    v_location_id uuid := (payload->>'location_id')::uuid;
    v_variant_id uuid := (payload->>'variant_id')::uuid;
    v_quantity_delta integer := (payload->>'quantity_delta')::integer;
    v_reason text := nullif(trim(payload->>'reason'), '');
    v_reference_type text := coalesce(nullif(trim(payload->>'reference_type'), ''), 'adjustment');
    v_reference_id uuid := nullif(payload->>'reference_id', '')::uuid;
    v_expected_current_qty integer := CASE
        WHEN payload ? 'expected_current_qty' AND nullif(trim(payload->>'expected_current_qty'), '') IS NOT NULL
        THEN (payload->>'expected_current_qty')::integer
        ELSE NULL
    END;

    v_valid_variant_id uuid;
    v_balance record;
    v_previous_available integer;
    v_new_available integer;
    v_ledger_id uuid;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;
    IF v_location_id IS NULL THEN
        RAISE EXCEPTION 'location_id is required' USING ERRCODE = '22023';
    END IF;
    IF v_variant_id IS NULL THEN
        RAISE EXCEPTION 'variant_id is required' USING ERRCODE = '22023';
    END IF;
    IF v_quantity_delta IS NULL OR v_quantity_delta = 0 THEN
        RAISE EXCEPTION 'quantity_delta must be non-zero' USING ERRCODE = '22023';
    END IF;

    -- Granular RBAC Check: inventory.adjust
    IF NOT public.has_business_permission(v_business_id, 'inventory.adjust') THEN
        RAISE EXCEPTION 'Permission denied: inventory.adjust required' USING ERRCODE = '42501';
    END IF;

    -- Location Authorization Guard (SEC-01)
    PERFORM public.require_location_access(v_business_id, v_location_id);

    -- Validate variant belongs to business via its parent product
    SELECT pv.id INTO v_valid_variant_id
    FROM public.product_variants pv
    JOIN public.products p ON p.id = pv.product_id
    WHERE pv.id = v_variant_id AND p.business_id = v_business_id;

    IF v_valid_variant_id IS NULL THEN
        RAISE EXCEPTION 'Variant not found or does not belong to this business' USING ERRCODE = '23503';
    END IF;

    -- Lock the balance row to prevent race conditions
    SELECT * INTO v_balance
    FROM public.inventory_balances
    WHERE business_id = v_business_id
      AND location_id = v_location_id
      AND variant_id = v_variant_id
    FOR UPDATE;

    IF NOT FOUND THEN
        v_previous_available := 0;
        v_new_available := v_quantity_delta;
        IF v_new_available < 0 THEN
            RAISE EXCEPTION 'Insufficient stock: available quantity cannot be negative (current: 0, requested delta: %)', v_quantity_delta USING ERRCODE = '22003';
        END IF;

        IF v_expected_current_qty IS NOT NULL AND v_expected_current_qty != 0 THEN
            RAISE EXCEPTION 'Concurrency conflict: current available quantity (0) does not match expected (%)', v_expected_current_qty USING ERRCODE = '40001';
        END IF;

        INSERT INTO public.inventory_balances (
            business_id,
            location_id,
            variant_id,
            available_qty,
            committed_qty,
            damaged_qty,
            last_counted_at,
            created_at,
            updated_at
        ) VALUES (
            v_business_id,
            v_location_id,
            v_variant_id,
            v_new_available,
            0,
            0,
            NULL, -- DO NOT set last_counted_at on ordinary adjustment
            now(),
            now()
        ) RETURNING * INTO v_balance;
    ELSE
        v_previous_available := v_balance.available_qty;
        v_new_available := v_previous_available + v_quantity_delta;
        IF v_new_available < 0 THEN
            RAISE EXCEPTION 'Insufficient stock: available quantity cannot be negative (current: %, requested delta: %)', v_previous_available, v_quantity_delta USING ERRCODE = '22003';
        END IF;

        IF v_expected_current_qty IS NOT NULL AND v_expected_current_qty != v_previous_available THEN
            RAISE EXCEPTION 'Concurrency conflict: current available quantity (%) does not match expected (%)', v_previous_available, v_expected_current_qty USING ERRCODE = '40001';
        END IF;

        -- PRESERVE existing last_counted_at; only touch updated_at and available_qty
        UPDATE public.inventory_balances
        SET available_qty = v_new_available,
            updated_at = now()
        WHERE id = v_balance.id
        RETURNING * INTO v_balance;
    END IF;

    -- Strictly append-only ledger write with explicit bucket deltas and actor_id
    INSERT INTO public.inventory_ledger (
        business_id,
        location_id,
        variant_id,
        event_type,
        quantity_delta,
        available_delta,
        committed_delta,
        damaged_delta,
        reference_type,
        reference_id,
        source,
        occurred_at,
        metadata,
        actor_id,
        created_at
    ) VALUES (
        v_business_id,
        v_location_id,
        v_variant_id,
        'adjustment',
        v_quantity_delta,
        v_quantity_delta,
        0,
        0,
        v_reference_type,
        v_reference_id,
        'manual',
        now(),
        jsonb_build_object(
            'adjusted_by', auth.uid(),
            'reason', coalesce(v_reason, ''),
            'previous_qty', v_previous_available,
            'new_qty', v_new_available
        ),
        auth.uid(),
        now()
    ) RETURNING id INTO v_ledger_id;

    RETURN jsonb_build_object(
        'success', true,
        'balance_id', v_balance.id,
        'location_id', v_location_id,
        'variant_id', v_variant_id,
        'previous_qty', v_previous_available,
        'new_qty', v_new_available,
        'quantity_delta', v_quantity_delta,
        'ledger_id', v_ledger_id
    );
END;
$$;

ALTER FUNCTION public.adjust_stock(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.adjust_stock(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.adjust_stock(jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.adjust_stock(jsonb) TO service_role;

-- ----------------------------------------------------------------------------
-- 4. Hardened Operational RPC: record_damaged_stock
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.record_damaged_stock(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_business_id uuid := (payload->>'business_id')::uuid;
    v_location_id uuid := (payload->>'location_id')::uuid;
    v_variant_id uuid := (payload->>'variant_id')::uuid;
    v_action text := nullif(trim(payload->>'action'), '');
    v_quantity integer := (payload->>'quantity')::integer;
    v_reason text := nullif(trim(payload->>'reason'), '');
    v_reference_type text := coalesce(nullif(trim(payload->>'reference_type'), ''), 'damaged_stock');
    v_reference_id uuid := nullif(payload->>'reference_id', '')::uuid;

    v_valid_variant_id uuid;
    v_balance record;
    v_previous_available integer;
    v_previous_damaged integer;
    v_new_available integer;
    v_new_damaged integer;
    v_avail_delta integer := 0;
    v_dam_delta integer := 0;
    v_on_hand_delta integer := 0;
    v_event_type text;
    v_ledger_id uuid;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;
    IF v_location_id IS NULL THEN
        RAISE EXCEPTION 'location_id is required' USING ERRCODE = '22023';
    END IF;
    IF v_variant_id IS NULL THEN
        RAISE EXCEPTION 'variant_id is required' USING ERRCODE = '22023';
    END IF;
    IF v_action IS NULL OR v_action NOT IN ('mark_damaged', 'restore_sellable', 'write_off') THEN
        RAISE EXCEPTION 'action must be mark_damaged, restore_sellable, or write_off' USING ERRCODE = '22023';
    END IF;
    IF v_quantity IS NULL OR v_quantity <= 0 THEN
        RAISE EXCEPTION 'quantity must be positive' USING ERRCODE = '22023';
    END IF;
    IF v_reason IS NULL THEN
        RAISE EXCEPTION 'reason is required for damaged stock operations' USING ERRCODE = '22023';
    END IF;

    -- Granular RBAC Check: inventory.adjust
    IF NOT public.has_business_permission(v_business_id, 'inventory.adjust') THEN
        RAISE EXCEPTION 'Permission denied: inventory.adjust required' USING ERRCODE = '42501';
    END IF;

    -- Location Authorization Guard (SEC-01)
    PERFORM public.require_location_access(v_business_id, v_location_id);

    -- Validate variant belongs to business via its parent product
    SELECT pv.id INTO v_valid_variant_id
    FROM public.product_variants pv
    JOIN public.products p ON p.id = pv.product_id
    WHERE pv.id = v_variant_id AND p.business_id = v_business_id;

    IF v_valid_variant_id IS NULL THEN
        RAISE EXCEPTION 'Variant not found or does not belong to this business' USING ERRCODE = '23503';
    END IF;

    -- Lock balance row FOR UPDATE
    SELECT * INTO v_balance
    FROM public.inventory_balances
    WHERE business_id = v_business_id
      AND location_id = v_location_id
      AND variant_id = v_variant_id
    FOR UPDATE;

    IF NOT FOUND THEN
        v_previous_available := 0;
        v_previous_damaged := 0;
    ELSE
        v_previous_available := v_balance.available_qty;
        v_previous_damaged := v_balance.damaged_qty;
    END IF;

    -- Compute bucket transitions atomically
    IF v_action = 'mark_damaged' THEN
        IF v_previous_available < v_quantity THEN
            RAISE EXCEPTION 'Insufficient available stock to mark damaged (available: %, requested: %)',
                v_previous_available, v_quantity USING ERRCODE = '22003';
        END IF;
        v_new_available := v_previous_available - v_quantity;
        v_new_damaged   := v_previous_damaged + v_quantity;
        v_avail_delta   := -v_quantity;
        v_dam_delta     := +v_quantity;
        v_on_hand_delta := 0;
        v_event_type    := 'damage';

    ELSIF v_action = 'restore_sellable' THEN
        IF v_previous_damaged < v_quantity THEN
            RAISE EXCEPTION 'Insufficient damaged stock to restore (damaged: %, requested: %)',
                v_previous_damaged, v_quantity USING ERRCODE = '22003';
        END IF;
        v_new_available := v_previous_available + v_quantity;
        v_new_damaged   := v_previous_damaged - v_quantity;
        v_avail_delta   := +v_quantity;
        v_dam_delta     := -v_quantity;
        v_on_hand_delta := 0;
        v_event_type    := 'damage_restore';

    ELSIF v_action = 'write_off' THEN
        IF v_previous_damaged < v_quantity THEN
            RAISE EXCEPTION 'Insufficient damaged stock to write off (damaged: %, requested: %)',
                v_previous_damaged, v_quantity USING ERRCODE = '22003';
        END IF;
        v_new_available := v_previous_available;
        v_new_damaged   := v_previous_damaged - v_quantity;
        v_avail_delta   := 0;
        v_dam_delta     := -v_quantity;
        v_on_hand_delta := -v_quantity;
        v_event_type    := 'damage_writeoff';
    END IF;

    -- Update or insert balance
    IF v_balance.id IS NULL THEN
        INSERT INTO public.inventory_balances (
            business_id, location_id, variant_id,
            available_qty, committed_qty, damaged_qty,
            last_counted_at, created_at, updated_at
        ) VALUES (
            v_business_id, v_location_id, v_variant_id,
            v_new_available, 0, v_new_damaged,
            NULL, now(), now()
        ) RETURNING * INTO v_balance;
    ELSE
        UPDATE public.inventory_balances
        SET available_qty = v_new_available,
            damaged_qty   = v_new_damaged,
            updated_at    = now()
        WHERE id = v_balance.id
        RETURNING * INTO v_balance;
    END IF;

    -- Append-only audit ledger entry
    INSERT INTO public.inventory_ledger (
        business_id,
        location_id,
        variant_id,
        event_type,
        quantity_delta,
        available_delta,
        committed_delta,
        damaged_delta,
        reference_type,
        reference_id,
        source,
        occurred_at,
        metadata,
        actor_id,
        created_at
    ) VALUES (
        v_business_id,
        v_location_id,
        v_variant_id,
        v_event_type,
        v_on_hand_delta,
        v_avail_delta,
        0,
        v_dam_delta,
        v_reference_type,
        v_reference_id,
        'manual',
        now(),
        jsonb_build_object(
            'action', v_action,
            'reason', v_reason,
            'adjusted_by', auth.uid(),
            'previous_available', v_previous_available,
            'new_available', v_new_available,
            'previous_damaged', v_previous_damaged,
            'new_damaged', v_new_damaged
        ),
        auth.uid(),
        now()
    ) RETURNING id INTO v_ledger_id;

    RETURN jsonb_build_object(
        'success', true,
        'balance_id', v_balance.id,
        'location_id', v_location_id,
        'variant_id', v_variant_id,
        'action', v_action,
        'previous_available', v_previous_available,
        'new_available', v_new_available,
        'previous_damaged', v_previous_damaged,
        'new_damaged', v_new_damaged,
        'available_delta', v_avail_delta,
        'damaged_delta', v_dam_delta,
        'quantity_delta', v_on_hand_delta,
        'ledger_id', v_ledger_id
    );
END;
$$;

ALTER FUNCTION public.record_damaged_stock(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.record_damaged_stock(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_damaged_stock(jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.record_damaged_stock(jsonb) TO service_role;

-- ----------------------------------------------------------------------------
-- 5. Hardened Operational RPC: complete_sale
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.complete_sale("payload" jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $func$
declare
    v_business_id       uuid      :=(payload->>'business_id')::uuid;
    v_location_id       uuid      :=nullif(payload->>'location_id','')::uuid;
    v_customer_id       uuid      :=nullif(payload->>'customer_id','')::uuid;
    v_requested_sale_id uuid      :=nullif(payload->>'sale_id','')::uuid;
    v_idempotency_key   text      :=nullif(trim(payload->>'idempotency_key'),'');
    v_note              text      :=nullif(trim(payload->>'note'),'');
    v_discount_type     text      :=coalesce(nullif(payload->>'discount_type',''),'none');
    v_discount_rate     numeric   :=coalesce((payload->>'discount_rate')::numeric,0);
    v_flat_minor        bigint    :=coalesce((payload->>'discount_minor')::bigint,0);
    v_items             jsonb     :=case when payload->'items' is null or jsonb_typeof(payload->'items')<>'array' then '[]'::jsonb else payload->'items' end;
    v_payments          jsonb     :=case when payload->'payments' is null or jsonb_typeof(payload->'payments')<>'array' then '[]'::jsonb else payload->'payments' end;
    v_resolved jsonb; v_lines jsonb; v_quote jsonb; v_discounts jsonb;
    v_tax_result jsonb; v_tax_lines jsonb; v_line jsonb;
    v_currency_code text; v_subtotal_minor bigint; v_discount_minor bigint;
    v_tax_minor bigint; v_total_minor bigint;
    v_existing_sale record; v_sale_id uuid; v_sale_number text; v_seq integer;
    v_payment jsonb; v_pay_amount bigint; v_total_payments bigint:=0;
    v_loc_name text;
    v_tracked_needs   jsonb  :='{}'::jsonb;
    v_tracked_var_ids uuid[] :='{}';
    v_need_info jsonb; v_needed_qty integer;
    v_line_variant_id uuid; v_line_qty integer; v_is_tracked boolean;
    v_balance_rec record; v_rows_updated integer;
    v_err_key text; v_err_info jsonb;
begin
    if v_business_id is null then raise exception 'business_id is required'; end if;
    perform public.require_business_access(v_business_id);
    if not public.has_business_permission(v_business_id,'sales.create') then
        raise exception 'Permission denied: sales.create required' using errcode='42501'; end if;

    -- Location Authorization Guard (SEC-01): caller must be authorized for location before any operation
    if v_location_id is null then
        raise exception 'Sale location is required. Select a store location before completing this sale.';
    end if;
    perform public.require_location_access(v_business_id, v_location_id);

    -- Idempotency replay check (executed strictly AFTER location authorization)
    if v_idempotency_key is not null then
        select * into v_existing_sale from public.sales
        where business_id=v_business_id and idempotency_key=v_idempotency_key limit 1;
        if found and v_existing_sale.status='completed' then
            return jsonb_build_object('success',true,'is_idempotent_replay',true,
                'sale_id',v_existing_sale.id,'sale_number',v_existing_sale.sale_number,
                'subtotal_minor',v_existing_sale.subtotal_minor,'discount_minor',v_existing_sale.discount_minor,
                'tax_minor',v_existing_sale.tax_minor,'total_minor',v_existing_sale.total_minor,
                'currency_code',v_existing_sale.currency_code,'completed_at',v_existing_sale.completed_at);
        end if;
    end if;

    select loc.name into v_loc_name from public.locations loc
    where loc.id=v_location_id and loc.business_id=v_business_id and loc.status='active';

    if v_customer_id is not null and not exists(
        select 1 from public.customers where id=v_customer_id and business_id=v_business_id)
    then
        raise exception 'Customer is not available';
    end if;

    if jsonb_array_length(v_items)=0 then
        raise exception 'Cart is empty. Add at least one item to complete a sale.';
    end if;

    v_resolved:=public.resolve_sale_lines(v_business_id,v_items);
    v_currency_code:=v_resolved->>'currency_code';
    v_subtotal_minor:=(v_resolved->>'subtotal_minor')::bigint;
    v_lines:=v_resolved->'lines';

    v_quote:=public.calculate_sale_discount(v_subtotal_minor,v_discount_type,v_discount_rate,v_flat_minor);
    v_discount_type:=v_quote->>'discount_type';
    v_discount_rate:=(v_quote->>'discount_rate')::numeric;
    v_discount_minor:=(v_quote->>'discount_minor')::bigint;
    v_discounts:=public.allocate_sale_line_discounts(v_lines,v_subtotal_minor,v_discount_minor);

    v_tax_result:=public.resolve_sale_taxes(v_business_id,v_lines,v_discounts,now());
    v_tax_minor:=(v_tax_result->>'tax_minor')::bigint;
    v_tax_lines:=v_tax_result->'lines';
    v_total_minor:=v_subtotal_minor-v_discount_minor+v_tax_minor;
    if v_total_minor<0 then raise exception 'Sale total is not valid'; end if;

    -- Payment totals validation
    for v_payment in select * from jsonb_array_elements(v_payments) loop
        v_pay_amount:=coalesce((v_payment->>'amount_minor')::bigint,0);
        if v_pay_amount<=0 then raise exception 'Payment amount must be greater than zero.'; end if;
        v_total_payments:=v_total_payments+v_pay_amount;
    end loop;
    if v_total_minor>0 and jsonb_array_length(v_payments)=0 then
        raise exception 'No payment method selected. Please choose a payment method.';
    end if;
    if v_total_payments<>v_total_minor then
        raise exception 'Total payments (%) must equal the sale total (%).',v_total_payments,v_total_minor;
    end if;

    -- Stock integrity: aggregate per-variant quantities
    for v_line in select value from jsonb_array_elements(v_lines) loop
        v_is_tracked:=coalesce((v_line->>'track_stock_levels')::boolean,false);
        if not v_is_tracked then continue; end if;
        v_line_variant_id:=(v_line->>'variant_id')::uuid;
        v_line_qty:=(v_line->>'quantity')::integer;
        v_need_info:=v_tracked_needs->(v_line_variant_id::text);
        if v_need_info is null then
            v_tracked_needs:=jsonb_set(v_tracked_needs,array[v_line_variant_id::text],
                jsonb_build_object('qty',v_line_qty,'product_name',v_line->>'product_name_snapshot',
                    'sku',v_line->>'sku_snapshot','variant_title',v_line->>'variant_title_snapshot'));
            v_tracked_var_ids:=array_append(v_tracked_var_ids,v_line_variant_id);
        else
            v_tracked_needs:=jsonb_set(v_tracked_needs,array[v_line_variant_id::text],
                jsonb_set(v_need_info,'{qty}',to_jsonb((v_need_info->>'qty')::integer+v_line_qty)));
        end if;
    end loop;

    -- Lock tracked rows in deterministic order; validate availability
    if array_length(v_tracked_var_ids,1)>0 then
        for v_balance_rec in
            select ib.variant_id,ib.available_qty from public.inventory_balances ib
            where ib.business_id=v_business_id and ib.location_id=v_location_id
              and ib.variant_id=any(v_tracked_var_ids)
            order by ib.variant_id for update
        loop
            v_need_info:=v_tracked_needs->(v_balance_rec.variant_id::text);
            v_needed_qty:=(v_need_info->>'qty')::integer;
            if v_balance_rec.available_qty<v_needed_qty then
                if v_balance_rec.available_qty <= 0 then
                    raise exception '% has no available stock at %.',
                        case when coalesce(nullif(trim(v_need_info->>'variant_title'),''),'') <> ''
                             then (v_need_info->>'product_name') || ' — ' || (v_need_info->>'variant_title')
                             when coalesce(nullif(trim(v_need_info->>'sku'),''),'') <> ''
                             then (v_need_info->>'product_name') || ' (' || (v_need_info->>'sku') || ')'
                             else coalesce(v_need_info->>'product_name','Product')
                        end,
                        coalesce(v_loc_name,'this location');
                else
                    raise exception 'Only % % of % % available at %.',
                        v_balance_rec.available_qty,
                        case when v_balance_rec.available_qty = 1 then 'unit' else 'units' end,
                        case when coalesce(nullif(trim(v_need_info->>'variant_title'),''),'') <> ''
                             then (v_need_info->>'product_name') || ' — ' || (v_need_info->>'variant_title')
                             when coalesce(nullif(trim(v_need_info->>'sku'),''),'') <> ''
                             then (v_need_info->>'product_name') || ' (' || (v_need_info->>'sku') || ')'
                             else coalesce(v_need_info->>'product_name','Product')
                        end,
                        case when v_balance_rec.available_qty = 1 then 'is' else 'are' end,
                        coalesce(v_loc_name,'this location');
                end if;
            end if;
            v_tracked_needs:=v_tracked_needs-(v_balance_rec.variant_id::text);
        end loop;
        if v_tracked_needs<>'{}'::jsonb then
            select key,value into v_err_key,v_err_info from jsonb_each(v_tracked_needs) limit 1;
            raise exception '% has no available stock at %.',
                case when coalesce(nullif(trim(v_err_info->>'variant_title'),''),'') <> ''
                     then (v_err_info->>'product_name') || ' — ' || (v_err_info->>'variant_title')
                     when coalesce(nullif(trim(v_err_info->>'sku'),''),'') <> ''
                     then (v_err_info->>'product_name') || ' (' || (v_err_info->>'sku') || ')'
                     else coalesce(v_err_info->>'product_name','Product')
                end,
                coalesce(v_loc_name,'this location');
        end if;
    end if;

    -- Persist sale header
    if v_requested_sale_id is not null then
        select * into v_existing_sale from public.sales
        where id=v_requested_sale_id and business_id=v_business_id for update;
        if not found or v_existing_sale.status<>'held' then
            raise exception 'Held sale not found';
        end if;
        v_sale_id:=v_existing_sale.id;
        v_sale_number:=v_existing_sale.sale_number;
        delete from public.sale_items where sale_id=v_sale_id;
        delete from public.sale_payments where sale_id=v_sale_id;
        update public.sales set
            location_id=v_location_id,
            customer_id=v_customer_id,
            status='completed',
            subtotal_minor=v_subtotal_minor,
            discount_minor=v_discount_minor,
            tax_minor=v_tax_minor,
            total_minor=v_total_minor,
            currency_code=v_currency_code,
            discount_type=v_discount_type,
            discount_rate=v_discount_rate,
            note=v_note,
            idempotency_key=v_idempotency_key,
            completed_at=now(),
            held_by=null,
            held_at=null,
            updated_at=now()
        where id=v_sale_id;
    else
        perform pg_advisory_xact_lock(hashtext('threadstock-sale-' || v_business_id::text || '-' || to_char(now(), 'YYYY')));

        select coalesce(
            max(substring(sale_number from 'TS-[0-9]{4}-([0-9]+)')::int), 0
        ) + 1 into v_seq
        from public.sales
        where business_id = v_business_id
          and sale_number like 'TS-' || to_char(now(), 'YYYY') || '-%';

        v_sale_number := 'TS-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq::text, 6, '0');
        while exists (
            select 1 from public.sales
            where business_id = v_business_id
              and sale_number = v_sale_number
        ) loop
            v_seq := v_seq + 1;
            v_sale_number := 'TS-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq::text, 6, '0');
        end loop;

        insert into public.sales(
            business_id, location_id, customer_id, sale_number, status,
            subtotal_minor, discount_minor, tax_minor, total_minor, currency_code,
            discount_type, discount_rate, note, idempotency_key, created_by,
            completed_at, created_at, updated_at
        ) values (
            v_business_id, v_location_id, v_customer_id, v_sale_number, 'completed',
            v_subtotal_minor, v_discount_minor, v_tax_minor, v_total_minor, v_currency_code,
            v_discount_type, v_discount_rate, v_note, v_idempotency_key, auth.uid(),
            now(), now(), now()
        ) returning id into v_sale_id;
    end if;

    -- Persist items + inventory decrement + inventory ledger
    for v_line in select value from jsonb_array_elements(v_tax_lines) loop
        insert into public.sale_items(
            sale_id, product_id, variant_id,
            sku_snapshot, product_name_snapshot, variant_title_snapshot,
            quantity, unit_price_minor, unit_cost_minor, discount_minor,
            taxable_amount_minor, tax_minor, tax_rate_snapshot, line_total_minor,
            tax_category_snapshot
        ) values (
            v_sale_id, (v_line->>'product_id')::uuid, (v_line->>'variant_id')::uuid,
            v_line->>'sku_snapshot', v_line->>'product_name_snapshot', v_line->>'variant_title_snapshot',
            (v_line->>'quantity')::integer, (v_line->>'unit_price_minor')::bigint,
            (v_line->>'unit_cost_minor')::bigint, (v_line->>'discount_minor')::bigint,
            (v_line->>'taxable_amount_minor')::bigint, (v_line->>'tax_minor')::bigint,
            (v_line->>'tax_rate_snapshot')::numeric, (v_line->>'line_total_minor')::bigint,
            v_line->>'tax_category_snapshot'
        );

        if coalesce((v_line->>'track_stock_levels')::boolean, false) then
            v_line_qty := (v_line->>'quantity')::integer;
            v_line_variant_id := (v_line->>'variant_id')::uuid;

            update public.inventory_balances
            set available_qty = available_qty - v_line_qty,
                updated_at = now()
            where business_id = v_business_id
              and location_id = v_location_id
              and variant_id = v_line_variant_id
              and available_qty >= v_line_qty;

            get diagnostics v_rows_updated = row_count;
            if v_rows_updated <> 1 then
                raise exception 'Stock changed while you were completing the sale. Review the updated quantities and try again.';
            end if;

            insert into public.inventory_ledger (
                business_id, location_id, variant_id,
                event_type, quantity_delta, available_delta, committed_delta, damaged_delta,
                reference_type, reference_id, source, occurred_at, metadata, actor_id, created_at
            ) values (
                v_business_id, v_location_id, v_line_variant_id,
                'sale', -v_line_qty, -v_line_qty, 0, 0,
                'sale', v_sale_id, 'sale', now(),
                jsonb_build_object(
                    'sale_number', v_sale_number,
                    'unit_price_cents', (v_line->>'unit_price_minor')::bigint,
                    'sku', v_line->>'sku_snapshot',
                    'product_name', v_line->>'product_name_snapshot'
                ),
                auth.uid(), now()
            );
        end if;
    end loop;

    -- Persist payments
    for v_payment in select * from jsonb_array_elements(v_payments) loop
        insert into public.sale_payments(
            sale_id, business_id, payment_method, amount_minor,
            currency_code, status, processing_type, reference_number, notes, created_at
        ) values (
            v_sale_id, v_business_id, v_payment->>'payment_method',
            (v_payment->>'amount_minor')::bigint, v_currency_code, 'completed',
            coalesce(nullif(v_payment->>'processing_type',''), 'recorded'),
            v_payment->>'reference_number', v_payment->>'notes', now()
        );
    end loop;

    return jsonb_build_object(
        'success', true,
        'sale_id', v_sale_id,
        'sale_number', v_sale_number,
        'subtotal_minor', v_subtotal_minor,
        'discount_minor', v_discount_minor,
        'tax_minor', v_tax_minor,
        'total_minor', v_total_minor,
        'currency_code', v_currency_code,
        'completed_at', now()
    );
end;
$func$;

ALTER FUNCTION public.complete_sale(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.complete_sale(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.complete_sale(jsonb) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 6. Hardened Operational RPC: hold_sale
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.hold_sale("payload" jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $func$
declare
    v_business_id    uuid        :=(payload->>'business_id')::uuid;
    v_location_id    uuid        :=nullif(payload->>'location_id','')::uuid;
    v_customer_id    uuid        :=nullif(payload->>'customer_id','')::uuid;
    v_sale_id        uuid        :=nullif(payload->>'sale_id','')::uuid;
    v_subtotal_minor bigint; v_discount_minor bigint; v_tax_minor bigint; v_total_minor bigint;
    v_currency_code  text;
    v_discount_type  text        :=coalesce(nullif(payload->>'discount_type',''),'none');
    v_discount_rate  numeric     :=coalesce((payload->>'discount_rate')::numeric,0);
    v_flat_minor     bigint      :=coalesce((payload->>'discount_minor')::bigint,0);
    v_note           text        :=nullif(trim(payload->>'note'),'');
    v_items          jsonb       :=case when payload->'items' is null or jsonb_typeof(payload->'items')<>'array' then '[]'::jsonb else payload->'items' end;
    v_resolved jsonb; v_lines jsonb; v_quote jsonb; v_line jsonb;
    v_discounts jsonb; v_tax_result jsonb; v_tax_lines jsonb;
    v_existing_sale record; v_sale_number text; v_seq integer;
    v_held_at timestamptz:=now(); v_loc_name text;
begin
    if v_business_id is null then raise exception 'business_id is required'; end if;
    perform public.require_business_access(v_business_id);
    if not public.has_business_permission(v_business_id,'sales.hold') then
        raise exception 'Permission denied: sales.hold required' using errcode='42501'; end if;

    -- Location Authorization Guard (SEC-01)
    if v_location_id is null then
        raise exception 'Sale location is required. Select a store location before holding this sale.'; end if;
    perform public.require_location_access(v_business_id, v_location_id);

    select loc.name into v_loc_name from public.locations loc
    where loc.id=v_location_id and loc.business_id=v_business_id and loc.status='active';

    if v_customer_id is not null and not exists(
        select 1 from public.customers where id=v_customer_id and business_id=v_business_id)
    then raise exception 'Customer is not available'; end if;

    if jsonb_typeof(v_items)<>'array' or jsonb_array_length(v_items)=0 then
        raise exception 'Cart is empty. Add at least one item to hold a sale.'; end if;

    v_resolved:=public.resolve_sale_lines(v_business_id,v_items);
    v_currency_code:=v_resolved->>'currency_code';
    v_subtotal_minor:=(v_resolved->>'subtotal_minor')::bigint;
    v_lines:=v_resolved->'lines';

    v_quote:=public.calculate_sale_discount(v_subtotal_minor,v_discount_type,v_discount_rate,v_flat_minor);
    v_discount_type:=v_quote->>'discount_type';
    v_discount_rate:=(v_quote->>'discount_rate')::numeric;
    v_discount_minor:=(v_quote->>'discount_minor')::bigint;
    v_discounts:=public.allocate_sale_line_discounts(v_lines,v_subtotal_minor,v_discount_minor);

    v_tax_result:=public.resolve_sale_taxes(v_business_id,v_lines,v_discounts,now());
    v_tax_minor:=(v_tax_result->>'tax_minor')::bigint;
    v_tax_lines:=v_tax_result->'lines';
    v_total_minor:=v_subtotal_minor-v_discount_minor+v_tax_minor;

    if v_sale_id is not null then
        select * into v_existing_sale from public.sales
        where id=v_sale_id and business_id=v_business_id for update;
        if not found or v_existing_sale.status<>'held' then
            raise exception 'Held sale not found'; end if;
        v_sale_number:=v_existing_sale.sale_number;
        update public.sales set
            location_id=v_location_id,
            customer_id=v_customer_id,
            subtotal_minor=v_subtotal_minor,
            discount_minor=v_discount_minor,
            tax_minor=v_tax_minor,
            total_minor=v_total_minor,
            currency_code=v_currency_code,
            discount_type=v_discount_type,
            discount_rate=v_discount_rate,
            note=v_note,
            held_by=auth.uid(),
            held_at=v_held_at,
            updated_at=now()
        where id=v_sale_id;
        delete from public.sale_items where sale_id=v_sale_id;
    else
        perform pg_advisory_xact_lock(hashtext('threadstock-sale-' || v_business_id::text || '-' || to_char(now(), 'YYYY')));

        select coalesce(
            max(substring(sale_number from 'TS-[0-9]{4}-([0-9]+)')::int), 0
        ) + 1 into v_seq
        from public.sales
        where business_id = v_business_id
          and sale_number like 'TS-' || to_char(now(), 'YYYY') || '-%';

        v_sale_number := 'TS-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq::text, 6, '0');
        while exists (
            select 1 from public.sales
            where business_id = v_business_id
              and sale_number = v_sale_number
        ) loop
            v_seq := v_seq + 1;
            v_sale_number := 'TS-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq::text, 6, '0');
        end loop;

        insert into public.sales(
            business_id, location_id, customer_id, sale_number, status,
            subtotal_minor, discount_minor, tax_minor, total_minor, currency_code,
            discount_type, discount_rate, note, created_by, held_by, held_at,
            completed_at, created_at, updated_at
        ) values (
            v_business_id, v_location_id, v_customer_id, v_sale_number, 'held',
            v_subtotal_minor, v_discount_minor, v_tax_minor, v_total_minor, v_currency_code,
            v_discount_type, v_discount_rate, v_note, auth.uid(), auth.uid(), v_held_at,
            null, now(), now()
        ) returning id into v_sale_id;
    end if;

    for v_line in select value from jsonb_array_elements(v_tax_lines) loop
        insert into public.sale_items(
            sale_id, product_id, variant_id,
            sku_snapshot, product_name_snapshot, variant_title_snapshot,
            quantity, unit_price_minor, unit_cost_minor, discount_minor, taxable_amount_minor,
            tax_minor, tax_rate_snapshot, line_total_minor, tax_category_snapshot
        ) values (
            v_sale_id, (v_line->>'product_id')::uuid, (v_line->>'variant_id')::uuid,
            v_line->>'sku_snapshot', v_line->>'product_name_snapshot', v_line->>'variant_title_snapshot',
            (v_line->>'quantity')::integer, (v_line->>'unit_price_minor')::bigint,
            (v_line->>'unit_cost_minor')::bigint, (v_line->>'discount_minor')::bigint,
            (v_line->>'taxable_amount_minor')::bigint, (v_line->>'tax_minor')::bigint,
            (v_line->>'tax_rate_snapshot')::numeric, (v_line->>'line_total_minor')::bigint,
            v_line->>'tax_category_snapshot'
        );
    end loop;

    return jsonb_build_object(
        'success', true,
        'sale_id', v_sale_id,
        'sale_number', v_sale_number,
        'status', 'held',
        'business_id', v_business_id,
        'location_id', v_location_id,
        'customer_id', v_customer_id,
        'subtotal_minor', v_subtotal_minor,
        'discount_minor', v_discount_minor,
        'tax_minor', v_tax_minor,
        'total_minor', v_total_minor,
        'currency_code', v_currency_code,
        'discount_type', v_discount_type,
        'discount_rate', v_discount_rate,
        'note', v_note,
        'held_at', v_held_at,
        'held_by', auth.uid()
    );
end;
$func$;

ALTER FUNCTION public.hold_sale(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.hold_sale(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.hold_sale(jsonb) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 7. Hardened Operational RPC: hold_sale_with_session
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.hold_sale_with_session("payload" jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $func$
declare
    v_business_id    uuid        :=(payload->>'business_id')::uuid;
    v_location_id    uuid        :=nullif(payload->>'location_id','')::uuid;
    v_customer_id    uuid        :=nullif(payload->>'customer_id','')::uuid;
    v_sale_id        uuid        :=nullif(payload->>'sale_id','')::uuid;
    v_subtotal_minor bigint; v_discount_minor bigint; v_tax_minor bigint; v_total_minor bigint;
    v_currency_code  text;
    v_discount_type  text        :=coalesce(nullif(payload->>'discount_type',''),'none');
    v_discount_rate  numeric     :=coalesce((payload->>'discount_rate')::numeric,0);
    v_flat_minor     bigint      :=coalesce((payload->>'discount_minor')::bigint,0);
    v_note           text        :=nullif(trim(payload->>'note'),'');
    v_items          jsonb       :=case when payload->'items' is null or jsonb_typeof(payload->'items')<>'array' then '[]'::jsonb else payload->'items' end;
    v_resolved jsonb; v_lines jsonb; v_quote jsonb; v_line jsonb;
    v_discounts jsonb; v_tax_result jsonb; v_tax_lines jsonb;
    v_existing_sale record; v_sale_number text; v_seq integer;
    v_held_at timestamptz:=now(); v_loc_name text;
begin
    if v_business_id is null then raise exception 'business_id is required'; end if;
    perform public.require_business_access(v_business_id);
    if not public.has_business_permission(v_business_id,'sales.hold') then
        raise exception 'Permission denied: sales.hold required' using errcode='42501'; end if;

    -- Location Authorization Guard (SEC-01)
    if v_location_id is null then
        raise exception 'Sale location is required. Select a store location before holding this sale.'; end if;
    perform public.require_location_access(v_business_id, v_location_id);

    select loc.name into v_loc_name from public.locations loc
    where loc.id=v_location_id and loc.business_id=v_business_id and loc.status='active';

    if v_customer_id is not null and not exists(
        select 1 from public.customers where id=v_customer_id and business_id=v_business_id)
    then raise exception 'Customer is not available'; end if;

    if jsonb_typeof(v_items)<>'array' or jsonb_array_length(v_items)=0 then
        raise exception 'Cart is empty. Add at least one item to hold a sale.'; end if;

    v_resolved:=public.resolve_sale_lines(v_business_id,v_items);
    v_currency_code:=v_resolved->>'currency_code';
    v_subtotal_minor:=(v_resolved->>'subtotal_minor')::bigint;
    v_lines:=v_resolved->'lines';

    v_quote:=public.calculate_sale_discount(v_subtotal_minor,v_discount_type,v_discount_rate,v_flat_minor);
    v_discount_type:=v_quote->>'discount_type';
    v_discount_rate:=(v_quote->>'discount_rate')::numeric;
    v_discount_minor:=(v_quote->>'discount_minor')::bigint;
    v_discounts:=public.allocate_sale_line_discounts(v_lines,v_subtotal_minor,v_discount_minor);

    v_tax_result:=public.resolve_sale_taxes(v_business_id,v_lines,v_discounts,now());
    v_tax_minor:=(v_tax_result->>'tax_minor')::bigint;
    v_tax_lines:=v_tax_result->'lines';
    v_total_minor:=v_subtotal_minor-v_discount_minor+v_tax_minor;

    if v_sale_id is not null then
        select * into v_existing_sale from public.sales
        where id=v_sale_id and business_id=v_business_id for update;
        if not found or v_existing_sale.status<>'held' then
            raise exception 'Held sale not found'; end if;
        v_sale_number:=v_existing_sale.sale_number;
        update public.sales set
            location_id=v_location_id,
            customer_id=v_customer_id,
            subtotal_minor=v_subtotal_minor,
            discount_minor=v_discount_minor,
            tax_minor=v_tax_minor,
            total_minor=v_total_minor,
            currency_code=v_currency_code,
            discount_type=v_discount_type,
            discount_rate=v_discount_rate,
            note=v_note,
            held_by=auth.uid(),
            held_at=v_held_at,
            updated_at=now()
        where id=v_sale_id;
        delete from public.sale_items where sale_id=v_sale_id;
    else
        perform pg_advisory_xact_lock(hashtext('threadstock-sale-' || v_business_id::text || '-' || to_char(now(), 'YYYY')));

        select coalesce(
            max(substring(sale_number from 'TS-[0-9]{4}-([0-9]+)')::int), 0
        ) + 1 into v_seq
        from public.sales
        where business_id = v_business_id
          and sale_number like 'TS-' || to_char(now(), 'YYYY') || '-%';

        v_sale_number := 'TS-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq::text, 6, '0');
        while exists (
            select 1 from public.sales
            where business_id = v_business_id
              and sale_number = v_sale_number
        ) loop
            v_seq := v_seq + 1;
            v_sale_number := 'TS-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq::text, 6, '0');
        end loop;

        insert into public.sales(
            business_id, location_id, customer_id, sale_number, status,
            subtotal_minor, discount_minor, tax_minor, total_minor, currency_code,
            discount_type, discount_rate, note, created_by, held_by, held_at,
            completed_at, created_at, updated_at
        ) values (
            v_business_id, v_location_id, v_customer_id, v_sale_number, 'held',
            v_subtotal_minor, v_discount_minor, v_tax_minor, v_total_minor, v_currency_code,
            v_discount_type, v_discount_rate, v_note, auth.uid(), auth.uid(), v_held_at,
            null, now(), now()
        ) returning id into v_sale_id;
    end if;

    for v_line in select value from jsonb_array_elements(v_tax_lines) loop
        insert into public.sale_items(
            sale_id, product_id, variant_id,
            sku_snapshot, product_name_snapshot, variant_title_snapshot,
            quantity, unit_price_minor, unit_cost_minor, discount_minor, taxable_amount_minor,
            tax_minor, tax_rate_snapshot, line_total_minor, tax_category_snapshot
        ) values (
            v_sale_id, (v_line->>'product_id')::uuid, (v_line->>'variant_id')::uuid,
            v_line->>'sku_snapshot', v_line->>'product_name_snapshot', v_line->>'variant_title_snapshot',
            (v_line->>'quantity')::integer, (v_line->>'unit_price_minor')::bigint,
            (v_line->>'unit_cost_minor')::bigint, (v_line->>'discount_minor')::bigint,
            (v_line->>'taxable_amount_minor')::bigint, (v_line->>'tax_minor')::bigint,
            (v_line->>'tax_rate_snapshot')::numeric, (v_line->>'line_total_minor')::bigint,
            v_line->>'tax_category_snapshot'
        );
    end loop;

    return jsonb_build_object(
        'success', true,
        'sale_id', v_sale_id,
        'sale_number', v_sale_number,
        'subtotal_minor', v_subtotal_minor,
        'discount_minor', v_discount_minor,
        'tax_minor', v_tax_minor,
        'total_minor', v_total_minor,
        'held_at', v_held_at
    );
end;
$func$;

ALTER FUNCTION public.hold_sale_with_session(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.hold_sale_with_session(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.hold_sale_with_session(jsonb) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 8. Hardened Operational RPC: quote_sale_return
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.quote_sale_return(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $func$
DECLARE
    v_business_id uuid := coalesce((payload->>'business_id')::uuid, (payload->>'p_business_id')::uuid);
    v_sale_id uuid := coalesce((payload->>'sale_id')::uuid, (payload->>'p_sale_id')::uuid);
    v_items jsonb := coalesce(payload->'items', payload->'p_items', '[]'::jsonb);
    v_sale public.sales%ROWTYPE;
    v_line public.sale_items%ROWTYPE;
    v_requested jsonb;
    v_returned integer;
    v_qty integer;
    v_previous_tax bigint;
    v_previous_total bigint;
    v_previous_subtotal bigint;
    v_condition text;
    v_subtotal bigint;
    v_tax bigint;
    v_total bigint;
    v_subtotal_sum bigint := 0;
    v_tax_sum bigint := 0;
    v_total_sum bigint := 0;
    v_lines jsonb := '[]'::jsonb;
    v_sale_items jsonb := '[]'::jsonb;
    v_result jsonb;
    v_req_variant_id text;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF v_business_id IS NULL THEN RAISE EXCEPTION 'business_id is required'; END IF;
    IF v_sale_id IS NULL THEN RAISE EXCEPTION 'sale_id is required'; END IF;
    PERFORM public.require_business_access(v_business_id);
    IF NOT (public.is_business_owner(v_business_id) OR public.has_business_permission(v_business_id, 'sales.refund')) THEN
        RAISE EXCEPTION 'Permission denied: sales.refund required' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_sale FROM public.sales WHERE id = v_sale_id AND business_id = v_business_id;
    IF NOT FOUND OR v_sale.status <> 'completed' THEN
        RAISE EXCEPTION 'A completed sale in this business is required';
    END IF;

    -- Location Authorization Guard (SEC-01)
    PERFORM public.require_location_access(v_business_id, v_sale.location_id);

    IF jsonb_typeof(v_items) IS DISTINCT FROM 'array' THEN
        RAISE EXCEPTION 'Return items must be an array';
    END IF;

    FOR v_line IN SELECT * FROM public.sale_items WHERE sale_id = v_sale.id ORDER BY id LOOP
        SELECT coalesce(sum(ri.quantity), 0),
               coalesce(sum(ri.tax_amount_minor), 0),
               coalesce(sum(ri.total_amount_minor), 0)
        INTO v_returned, v_previous_tax, v_previous_total
        FROM public.sale_return_items ri
        JOIN public.sale_returns r ON r.id = ri.return_id
        WHERE ri.sale_item_id = v_line.id
          AND ri.business_id = v_business_id
          AND r.business_id = v_business_id
          AND r.status = 'completed';

        v_previous_subtotal := v_previous_total - v_previous_tax;

        IF v_line.quantity <= 0 OR v_line.taxable_amount_minor < 0 OR v_line.tax_minor < 0
            OR v_line.line_total_minor <> v_line.taxable_amount_minor + v_line.tax_minor
            OR v_returned > v_line.quantity OR v_previous_subtotal < 0
            OR v_previous_subtotal > v_line.taxable_amount_minor
            OR v_previous_tax < 0 OR v_previous_tax > v_line.tax_minor
            OR v_previous_total > v_line.line_total_minor THEN
            RAISE EXCEPTION 'Original sale or return snapshots require reconciliation';
        END IF;

        v_sale_items := v_sale_items || jsonb_build_array(to_jsonb(v_line) || jsonb_build_object(
            'returned_quantity', v_returned,
            'returnable_quantity', v_line.quantity - v_returned));

        SELECT value INTO v_requested FROM jsonb_array_elements(v_items)
            WHERE (value->>'sale_item_id')::uuid = v_line.id;
        IF NOT FOUND THEN CONTINUE; END IF;

        IF coalesce(v_requested->>'quantity', '') !~ '^[1-9][0-9]*$' THEN
            RAISE EXCEPTION 'Return quantity must be a positive integer';
        END IF;

        v_qty := (v_requested->>'quantity')::integer;
        IF v_qty > v_line.quantity - v_returned THEN
            RAISE EXCEPTION 'Return quantity exceeds remaining returnable quantity';
        END IF;

        v_req_variant_id := nullif(trim(v_requested->>'variant_id'), '');

        IF v_line.variant_id IS NOT NULL THEN
            IF v_req_variant_id IS NULL OR v_req_variant_id::uuid IS DISTINCT FROM v_line.variant_id THEN
                RAISE EXCEPTION 'Variant must match the original sale item';
            END IF;

            IF NOT EXISTS (SELECT 1 FROM public.product_variants pv JOIN public.products p ON p.id = pv.product_id
                WHERE pv.id = v_line.variant_id AND p.business_id = v_business_id) THEN
                RAISE EXCEPTION 'Original variant does not belong to this business';
            END IF;

            v_condition := coalesce(v_requested->>'restock_condition', 'available');
            IF v_condition NOT IN ('available', 'damaged', 'none') THEN
                RAISE EXCEPTION 'Invalid restock condition';
            END IF;
        ELSE
            -- Custom non-inventory line: no variant exists, restock condition is always 'none'
            v_condition := 'none';
        END IF;

        IF v_returned + v_qty = v_line.quantity THEN
            v_subtotal := v_line.taxable_amount_minor - v_previous_subtotal;
            v_tax := v_line.tax_minor - v_previous_tax;
        ELSE
            v_subtotal := greatest(0, round(v_line.taxable_amount_minor::numeric * (v_returned + v_qty) / v_line.quantity)::bigint - v_previous_subtotal);
            v_tax := greatest(0, round(v_line.tax_minor::numeric * (v_returned + v_qty) / v_line.quantity)::bigint - v_previous_tax);
        END IF;
        v_total := v_subtotal + v_tax;

        IF v_total > v_line.line_total_minor - v_previous_total THEN
            RAISE EXCEPTION 'Refund exceeds remaining original line value';
        END IF;

        v_subtotal_sum := v_subtotal_sum + v_subtotal;
        v_tax_sum := v_tax_sum + v_tax;
        v_total_sum := v_total_sum + v_total;

        v_lines := v_lines || jsonb_build_array(jsonb_build_object(
            'sale_item_id', v_line.id,
            'variant_id', v_line.variant_id,
            'quantity', v_qty,
            'restock_condition', v_condition,
            'unit_price_minor', v_line.unit_price_minor,
            'refund_subtotal_minor', v_subtotal,
            'refund_tax_minor', v_tax,
            'refund_total_minor', v_total,
            'tax_category_snapshot', v_line.tax_category_snapshot,
            'tax_rate_snapshot', v_line.tax_rate_snapshot));
    END LOOP;

    v_result := jsonb_build_object(
        'sale_id', v_sale.id,
        'sale_number', v_sale.sale_number,
        'location_id', v_sale.location_id,
        'currency_code', v_sale.currency_code,
        'sale_items', v_sale_items,
        'lines', v_lines,
        'payment_methods', (SELECT coalesce(jsonb_agg(DISTINCT payment_method), '[]'::jsonb) FROM public.sale_payments WHERE sale_id = v_sale.id),
        'refund_subtotal_minor', v_subtotal_sum,
        'refund_tax_minor', v_tax_sum,
        'refund_total_minor', v_total_sum);

    RETURN v_result || jsonb_build_object('quote_token', md5(v_result::text));
END;
$func$;

ALTER FUNCTION public.quote_sale_return(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.quote_sale_return(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.quote_sale_return(jsonb) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 9. Hardened Operational RPC: process_sale_return
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_sale_return(payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'public', 'pg_temp' AS $func$
DECLARE
    v_business_id uuid := coalesce((payload->>'business_id')::uuid, (payload->>'p_business_id')::uuid);
    v_sale_id uuid := coalesce((payload->>'sale_id')::uuid, (payload->>'p_sale_id')::uuid);
    v_reason text := nullif(trim(coalesce(payload->>'reason', payload->>'p_reason')), '');
    v_method text := coalesce(payload->>'refund_method', payload->>'p_refund_method', 'original_payment');
    v_items jsonb := coalesce(payload->'items', payload->'p_items');
    v_key text := nullif(payload->>'idempotency_key', '');
    v_fingerprint text;
    v_sale public.sales%ROWTYPE;
    v_existing public.sale_returns%ROWTYPE;
    v_quote jsonb;
    v_line jsonb;
    v_id uuid;
    v_number text;
    v_day text := to_char(now(), 'YYYYMMDD');
    v_sequence bigint;
    v_available integer;
    v_damaged integer;
    v_var_id uuid;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF v_business_id IS NULL THEN RAISE EXCEPTION 'business_id is required'; END IF;
    IF v_sale_id IS NULL THEN RAISE EXCEPTION 'sale_id is required'; END IF;

    PERFORM public.require_business_access(v_business_id);
    IF NOT (public.is_business_owner(v_business_id) OR public.has_business_permission(v_business_id, 'sales.refund')) THEN
        RAISE EXCEPTION 'Permission denied: sales.refund required' USING ERRCODE = '42501';
    END IF;

    IF v_reason IS NULL OR length(v_reason) > 500 THEN
        RAISE EXCEPTION 'A return reason of at most 500 characters is required';
    END IF;

    IF v_method <> 'original_payment' THEN
        RAISE EXCEPTION 'Only original_payment refund accounting is supported';
    END IF;

    SELECT * INTO v_sale FROM public.sales
        WHERE id = v_sale_id AND business_id = v_business_id FOR UPDATE;
    IF NOT FOUND OR v_sale.status <> 'completed' THEN
        RAISE EXCEPTION 'A completed sale in this business is required';
    END IF;

    -- Location Authorization Guard (SEC-01)
    PERFORM public.require_location_access(v_business_id, v_sale.location_id);

    IF v_key IS NOT NULL THEN
        IF length(v_key) > 128 THEN RAISE EXCEPTION 'A valid idempotency_key is required'; END IF;
        v_fingerprint := md5(jsonb_build_object('sale_id', v_sale_id, 'items', v_items, 'reason', v_reason, 'refund_method', v_method)::text);
        SELECT * INTO v_existing FROM public.sale_returns WHERE business_id = v_business_id AND idempotency_key = v_key;
        IF FOUND THEN
            IF v_existing.request_fingerprint IS DISTINCT FROM v_fingerprint THEN
                RAISE EXCEPTION 'Idempotency key was already used for a different return';
            END IF;
            RETURN to_jsonb(v_existing) || jsonb_build_object('success', true, 'return_id', v_existing.id, 'is_idempotent_replay', true);
        END IF;
    END IF;

    IF jsonb_typeof(v_items) IS DISTINCT FROM 'array' OR jsonb_array_length(v_items) = 0 THEN
        RAISE EXCEPTION 'Select at least one return item';
    END IF;

    v_quote := public.quote_sale_return(jsonb_build_object('business_id', v_business_id, 'sale_id', v_sale_id, 'items', v_items));

    IF payload ? 'quote_token' AND nullif(payload->>'quote_token', '') IS NOT NULL THEN
        IF payload->>'quote_token' IS DISTINCT FROM v_quote->>'quote_token' THEN
            RAISE EXCEPTION 'Return quote changed. Review the updated returnable quantities and refund before confirming.' USING ERRCODE = '40001';
        END IF;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('threadstock-return-' || v_business_id::text || '-' || v_day, 0));
    SELECT coalesce(max(substring(return_number FROM '[0-9]+$')::bigint), 0) + 1 INTO v_sequence
        FROM public.sale_returns WHERE business_id = v_business_id AND return_number ~ ('^RET-' || v_day || '-[0-9]+$');
    v_number := 'RET-' || v_day || '-' || lpad(v_sequence::text, greatest(4, length(v_sequence::text)), '0');

    INSERT INTO public.sale_returns (
        business_id, sale_id, return_number, location_id, reason, refund_method,
        refund_subtotal_minor, refund_tax_minor, refund_total_minor, created_by,
        idempotency_key, request_fingerprint, status
    ) VALUES (
        v_business_id, v_sale.id, v_number, v_sale.location_id, v_reason, v_method,
        (v_quote->>'refund_subtotal_minor')::bigint, (v_quote->>'refund_tax_minor')::bigint,
        (v_quote->>'refund_total_minor')::bigint, auth.uid(),
        v_key, v_fingerprint, 'completed'
    ) RETURNING id INTO v_id;

    FOR v_line IN SELECT value FROM jsonb_array_elements(v_quote->'lines') ORDER BY value->>'variant_id', value->>'sale_item_id' LOOP
        v_var_id := nullif(trim(v_line->>'variant_id'), '')::uuid;

        INSERT INTO public.sale_return_items (
            return_id, business_id, sale_item_id, variant_id, quantity,
            unit_price_minor, tax_amount_minor, total_amount_minor, restock_condition
        ) VALUES (
            v_id, v_business_id, (v_line->>'sale_item_id')::uuid, v_var_id,
            (v_line->>'quantity')::integer, (v_line->>'unit_price_minor')::bigint,
            (v_line->>'refund_tax_minor')::bigint, (v_line->>'refund_total_minor')::bigint,
            v_line->>'restock_condition'
        );

        IF v_var_id IS NULL OR v_line->>'restock_condition' = 'none' THEN
            CONTINUE;
        END IF;

        v_available := CASE WHEN v_line->>'restock_condition' = 'available' THEN (v_line->>'quantity')::integer ELSE 0 END;
        v_damaged := CASE WHEN v_line->>'restock_condition' = 'damaged' THEN (v_line->>'quantity')::integer ELSE 0 END;

        INSERT INTO public.inventory_balances (business_id, location_id, variant_id, available_qty, committed_qty, damaged_qty)
        VALUES (v_business_id, v_sale.location_id, v_var_id, 0, 0, 0)
        ON CONFLICT (business_id, location_id, variant_id) DO NOTHING;

        PERFORM 1 FROM public.inventory_balances
        WHERE business_id = v_business_id
          AND location_id = v_sale.location_id
          AND variant_id = v_var_id
        FOR UPDATE;

        UPDATE public.inventory_balances
        SET available_qty = available_qty + v_available,
            damaged_qty = damaged_qty + v_damaged,
            updated_at = now()
        WHERE business_id = v_business_id
          AND location_id = v_sale.location_id
          AND variant_id = v_var_id;

        INSERT INTO public.inventory_ledger (
            business_id, location_id, variant_id, event_type, quantity_delta,
            available_delta, committed_delta, damaged_delta, reference_type,
            reference_id, source, actor_id, occurred_at
        ) VALUES (
            v_business_id, v_sale.location_id, v_var_id,
            CASE WHEN v_available > 0 THEN 'return_restock' ELSE 'return_damaged' END,
            (v_line->>'quantity')::integer, v_available, 0, v_damaged,
            'sale_return', v_id, 'sale', auth.uid(), now()
        );
    END LOOP;

    RETURN jsonb_build_object(
        'success', true,
        'return_id', v_id,
        'return_number', v_number,
        'sale_id', v_sale.id,
        'sale_number', v_sale.sale_number,
        'status', 'completed',
        'refund_subtotal_minor', (v_quote->>'refund_subtotal_minor')::bigint,
        'refund_tax_minor', (v_quote->>'refund_tax_minor')::bigint,
        'refund_total_minor', (v_quote->>'refund_total_minor')::bigint,
        'lines', v_quote->'lines');
END;
$func$;

ALTER FUNCTION public.process_sale_return(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.process_sale_return(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.process_sale_return(jsonb) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 10. Hardened Operational RPC: receive_purchase_order_lines
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.receive_purchase_order_lines(
    p_purchase_order_id uuid,
    p_receipt_idempotency_key uuid,
    p_received_items jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_user_id uuid;
    v_po record;
    v_business_id uuid;
    v_destination_id uuid;
    v_existing_receipt record;
    v_receipt_id uuid;
    v_total_items integer;
    v_distinct_items integer;
    v_item jsonb;
    v_raw_line_id text;
    v_raw_quantity text;
    v_item_qty integer;
    v_line record;
    v_all_received boolean;
    v_new_status text;
    v_return_lines jsonb := '[]'::jsonb;
BEGIN
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF p_purchase_order_id IS NULL THEN
        RAISE EXCEPTION 'Purchase order ID is required' USING ERRCODE = '22023';
    END IF;
    IF p_receipt_idempotency_key IS NULL THEN
        RAISE EXCEPTION 'Receipt idempotency key is required' USING ERRCODE = '22023';
    END IF;
    IF p_received_items IS NULL OR jsonb_typeof(p_received_items) != 'array' OR jsonb_array_length(p_received_items) = 0 THEN
        RAISE EXCEPTION 'Received items must be a non-empty array' USING ERRCODE = '22023';
    END IF;

    -- Lock purchase order row to discover business_id and destination_location_id
    SELECT * INTO v_po
    FROM public.purchase_orders
    WHERE id = p_purchase_order_id
    FOR UPDATE;

    IF v_po.id IS NULL THEN
        RAISE EXCEPTION 'Purchase order not found' USING ERRCODE = 'P0002';
    END IF;

    v_business_id := v_po.business_id;

    -- Caller business authorization
    IF NOT (
        public.is_business_owner(v_business_id)
        OR public.has_business_permission(v_business_id, 'purchasing.receive')
        OR public.has_business_permission(v_business_id, 'purchasing.manage')
    ) THEN
        RAISE EXCEPTION 'Permission denied: purchasing.receive required' USING ERRCODE = '42501';
    END IF;

    -- Destination location validation
    v_destination_id := v_po.destination_location_id;
    IF v_destination_id IS NULL THEN
        RAISE EXCEPTION 'Purchase order has no destination location. Set a Ship To location before receiving inventory.'
            USING ERRCODE = '22023';
    END IF;

    -- Location Authorization Guard (SEC-01)
    PERFORM public.require_location_access(v_business_id, v_destination_id);

    -- Authoritative Idempotency Check (executed strictly AFTER authorization)
    SELECT * INTO v_existing_receipt
    FROM public.purchase_order_receipts
    WHERE business_id = v_business_id AND idempotency_key = p_receipt_idempotency_key;

    IF v_existing_receipt.id IS NOT NULL THEN
        IF v_existing_receipt.purchase_order_id != p_purchase_order_id THEN
            RAISE EXCEPTION 'Idempotency key % has already been used for another purchase order',
                p_receipt_idempotency_key
                USING ERRCODE = '23505';
        END IF;

        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'line_id', rl.purchase_order_line_id,
                    'variant_id', rl.variant_id,
                    'quantity_received_now', rl.quantity,
                    'received_quantity', pol.received_quantity,
                    'ordered_quantity', pol.quantity,
                    'remaining_quantity', (pol.quantity - pol.received_quantity)
                )
            ),
            '[]'::jsonb
        ) INTO v_return_lines
        FROM public.purchase_order_receipt_lines rl
        JOIN public.purchase_order_lines pol ON pol.id = rl.purchase_order_line_id
        WHERE rl.receipt_id = v_existing_receipt.id;

        RETURN jsonb_build_object(
            'success', true,
            'idempotent_replay', true,
            'receipt_id', v_existing_receipt.id,
            'purchase_order_id', p_purchase_order_id,
            'purchase_order_status', v_po.status,
            'received_at', v_existing_receipt.received_at,
            'destination_location_id', v_existing_receipt.destination_location_id,
            'lines', v_return_lines
        );
    END IF;

    IF v_po.status NOT IN ('ordered', 'in_transit', 'partially_received') THEN
        RAISE EXCEPTION 'Cannot receive items for purchase order in "%" status (must be ordered, in_transit, or partially_received)',
            v_po.status
            USING ERRCODE = '22023';
    END IF;

    -- Payload validation
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_received_items)
    LOOP
        v_raw_line_id := v_item->>'line_id';
        v_raw_quantity := v_item->>'quantity';

        IF v_raw_line_id IS NULL OR v_raw_line_id !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
            RAISE EXCEPTION 'Invalid line_id format in payload: % (must be canonical 8-4-4-4-12 UUID)',
                COALESCE(v_raw_line_id, 'null')
                USING ERRCODE = '22023';
        END IF;

        IF v_raw_quantity IS NULL OR v_raw_quantity !~ '^[0-9]{1,9}$' THEN
            RAISE EXCEPTION 'Invalid quantity in payload for line %: must be positive integer up to 9 digits',
                v_raw_line_id
                USING ERRCODE = '22023';
        END IF;

        IF v_raw_quantity::integer <= 0 THEN
            RAISE EXCEPTION 'Quantity for line % must be greater than zero',
                v_raw_line_id
                USING ERRCODE = '22023';
        END IF;
    END LOOP;

    SELECT count(*), count(DISTINCT (item->>'line_id')::uuid)
    INTO v_total_items, v_distinct_items
    FROM jsonb_array_elements(p_received_items) AS item;

    IF v_total_items != v_distinct_items THEN
        RAISE EXCEPTION 'Duplicate line_id detected in receiving payload' USING ERRCODE = '22023';
    END IF;

    IF (
        SELECT count(DISTINCT (item->>'line_id')::uuid)
        FROM jsonb_array_elements(p_received_items) AS item
    ) != (
        SELECT count(*)
        FROM public.purchase_order_lines pol
        WHERE pol.purchase_order_id = p_purchase_order_id
          AND pol.business_id = v_business_id
          AND pol.id IN (
              SELECT (item->>'line_id')::uuid
              FROM jsonb_array_elements(p_received_items) AS item
          )
    ) THEN
        RAISE EXCEPTION 'One or more line_ids do not exist in purchase order %', p_purchase_order_id
            USING ERRCODE = 'P0002';
    END IF;

    FOR v_line IN
        SELECT pol.*
        FROM public.purchase_order_lines pol
        WHERE pol.purchase_order_id = p_purchase_order_id
          AND pol.id IN (
              SELECT (item->>'line_id')::uuid
              FROM jsonb_array_elements(p_received_items) AS item
          )
        ORDER BY pol.id
        FOR UPDATE
    LOOP
        IF v_line.variant_id IS NULL THEN
            RAISE EXCEPTION 'Line % is missing product variant association', v_line.id
                USING ERRCODE = '22023';
        END IF;

        SELECT (item->>'quantity')::integer INTO v_item_qty
        FROM jsonb_array_elements(p_received_items) AS item
        WHERE (item->>'line_id')::uuid = v_line.id;

        IF (v_line.received_quantity + v_item_qty) > v_line.quantity THEN
            RAISE EXCEPTION 'Cannot receive % units for line % (%): only % units remain to be received (ordered %, already received %)',
                v_item_qty,
                v_line.product_name,
                COALESCE(v_line.sku, 'No SKU'),
                (v_line.quantity - v_line.received_quantity),
                v_line.quantity,
                v_line.received_quantity
                USING ERRCODE = '22023';
        END IF;
    END LOOP;

    INSERT INTO public.purchase_order_receipts (
        business_id,
        purchase_order_id,
        destination_location_id,
        idempotency_key,
        received_by,
        received_at
    ) VALUES (
        v_business_id,
        p_purchase_order_id,
        v_destination_id,
        p_receipt_idempotency_key,
        v_user_id,
        now()
    ) RETURNING id INTO v_receipt_id;

    FOR v_line IN
        SELECT pol.*
        FROM public.purchase_order_lines pol
        WHERE pol.purchase_order_id = p_purchase_order_id
          AND pol.id IN (
              SELECT (item->>'line_id')::uuid
              FROM jsonb_array_elements(p_received_items) AS item
          )
        ORDER BY pol.id
    LOOP
        SELECT (item->>'quantity')::integer INTO v_item_qty
        FROM jsonb_array_elements(p_received_items) AS item
        WHERE (item->>'line_id')::uuid = v_line.id;

        INSERT INTO public.purchase_order_receipt_lines (
            receipt_id,
            business_id,
            purchase_order_line_id,
            variant_id,
            quantity,
            unit_cost_cents
        ) VALUES (
            v_receipt_id,
            v_business_id,
            v_line.id,
            v_line.variant_id,
            v_item_qty,
            v_line.unit_cost_cents
        );

        INSERT INTO public.inventory_balances (
            business_id,
            location_id,
            variant_id,
            available_qty,
            committed_qty,
            damaged_qty,
            updated_at
        ) VALUES (
            v_business_id,
            v_destination_id,
            v_line.variant_id,
            v_item_qty,
            0,
            0,
            now()
        )
        ON CONFLICT (business_id, location_id, variant_id)
        DO UPDATE SET
            available_qty = inventory_balances.available_qty + EXCLUDED.available_qty,
            updated_at = now();

        INSERT INTO public.inventory_ledger (
            business_id,
            location_id,
            variant_id,
            event_type,
            quantity_delta,
            available_delta,
            committed_delta,
            damaged_delta,
            reference_type,
            reference_id,
            source,
            actor_id,
            occurred_at,
            metadata
        ) VALUES (
            v_business_id,
            v_destination_id,
            v_line.variant_id,
            'stock_in',
            v_item_qty,
            v_item_qty,
            0,
            0,
            'purchase_order',
            p_purchase_order_id,
            'purchase',
            v_user_id,
            now(),
            jsonb_build_object(
                'receipt_id', v_receipt_id,
                'idempotency_key', p_receipt_idempotency_key,
                'po_line_id', v_line.id,
                'sku', v_line.sku
            )
        );

        UPDATE public.purchase_order_lines
        SET received_quantity = received_quantity + v_item_qty,
            updated_at = now()
        WHERE id = v_line.id;

        v_return_lines := v_return_lines || jsonb_build_array(
            jsonb_build_object(
                'line_id', v_line.id,
                'variant_id', v_line.variant_id,
                'quantity_received_now', v_item_qty,
                'received_quantity', (v_line.received_quantity + v_item_qty),
                'ordered_quantity', v_line.quantity,
                'remaining_quantity', (v_line.quantity - (v_line.received_quantity + v_item_qty))
            )
        );
    END LOOP;

    SELECT bool_and(received_quantity >= quantity) INTO v_all_received
    FROM public.purchase_order_lines
    WHERE purchase_order_id = p_purchase_order_id;

    IF v_all_received THEN
        v_new_status := 'received';
    ELSE
        v_new_status := 'partially_received';
    END IF;

    UPDATE public.purchase_orders
    SET status = v_new_status,
        updated_at = now()
    WHERE id = p_purchase_order_id;

    RETURN jsonb_build_object(
        'success', true,
        'idempotent_replay', false,
        'receipt_id', v_receipt_id,
        'purchase_order_id', p_purchase_order_id,
        'purchase_order_status', v_new_status,
        'received_at', now(),
        'destination_location_id', v_destination_id,
        'lines', v_return_lines
    );
END;
$$;

ALTER FUNCTION public.receive_purchase_order_lines(uuid, uuid, jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.receive_purchase_order_lines(uuid, uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.receive_purchase_order_lines(uuid, uuid, jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.receive_purchase_order_lines(uuid, uuid, jsonb) TO service_role;

-- ----------------------------------------------------------------------------
-- 11. Hardened Operational RPC: receive_purchase_order (Legacy)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.receive_purchase_order(p_business_id uuid, p_po_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_po record;
    v_line record;
    v_location_id uuid;
    v_current_bal record;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF NOT (public.is_business_owner(p_business_id) 
            OR public.has_business_permission(p_business_id, 'purchasing.receive')
            OR public.has_business_permission(p_business_id, 'purchasing.manage')) THEN
        RAISE EXCEPTION 'Permission denied: purchasing.receive required' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_po
    FROM public.purchase_orders
    WHERE id = p_po_id AND business_id = p_business_id;

    IF v_po.id IS NULL THEN
        RAISE EXCEPTION 'Purchase order not found' USING ERRCODE = 'P0002';
    END IF;

    v_location_id := v_po.destination_location_id;
    IF v_location_id IS NULL THEN
        RAISE EXCEPTION 'Purchase order has no destination location. Set a Ship To location before receiving inventory.'
            USING ERRCODE = '22023';
    END IF;

    -- Location Authorization Guard (SEC-01)
    PERFORM public.require_location_access(p_business_id, v_location_id);

    FOR v_line IN
        SELECT * FROM public.purchase_order_lines
        WHERE purchase_order_id = p_po_id
    LOOP
        IF v_line.variant_id IS NOT NULL AND v_location_id IS NOT NULL THEN
            SELECT * INTO v_current_bal
            FROM public.inventory_balances
            WHERE business_id = p_business_id
              AND location_id = v_location_id
              AND variant_id = v_line.variant_id;

            IF v_current_bal.id IS NULL THEN
                INSERT INTO public.inventory_balances (
                    business_id,
                    location_id,
                    variant_id,
                    available_qty,
                    committed_qty,
                    damaged_qty,
                    updated_at
                ) VALUES (
                    p_business_id,
                    v_location_id,
                    v_line.variant_id,
                    v_line.quantity,
                    0,
                    0,
                    now()
                );
            ELSE
                UPDATE public.inventory_balances
                SET available_qty = available_qty + v_line.quantity,
                    updated_at = now()
                WHERE id = v_current_bal.id;
            END IF;

            INSERT INTO public.inventory_ledger (
                business_id,
                location_id,
                variant_id,
                event_type,
                quantity_delta,
                available_delta,
                committed_delta,
                damaged_delta,
                reference_type,
                reference_id,
                source,
                actor_id,
                occurred_at
            ) VALUES (
                p_business_id,
                v_location_id,
                v_line.variant_id,
                'stock_in',
                v_line.quantity,
                v_line.quantity,
                0,
                0,
                'purchase_order',
                p_po_id,
                'purchase',
                auth.uid(),
                now()
            );
        END IF;

        UPDATE public.purchase_order_lines
        SET received_quantity = quantity,
            updated_at = now()
        WHERE id = v_line.id;
    END LOOP;

    UPDATE public.purchase_orders
    SET status = 'received',
        updated_at = now()
    WHERE id = p_po_id;

    RETURN jsonb_build_object(
        'success', true,
        'id', p_po_id,
        'status', 'received'
    );
END;
$$;

ALTER FUNCTION public.receive_purchase_order(uuid, uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.receive_purchase_order(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.receive_purchase_order(uuid, uuid) TO authenticated;
GRANT ALL ON FUNCTION public.receive_purchase_order(uuid, uuid) TO service_role;

-- ----------------------------------------------------------------------------
-- 12. Hardened Operational RPC: create_stock_transfer
-- ----------------------------------------------------------------------------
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
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_has_perm boolean;
    v_transfer_id uuid;
    v_transfer_number text;
    v_seq integer;
    v_line record;
    v_resolved_vid uuid;
BEGIN
    v_has_perm := public.is_business_owner(p_business_id)
        OR public.has_business_permission(p_business_id, 'transfers.manage');

    IF NOT v_has_perm THEN
        RAISE EXCEPTION 'Access denied: requires transfers.manage permission';
    END IF;

    IF p_source_location_id = p_destination_location_id THEN
        RAISE EXCEPTION 'Source and destination locations must be different';
    END IF;

    -- Location Authorization Guard (SEC-01): Creator must be authorized for source location
    PERFORM public.require_location_access(p_business_id, p_source_location_id);

    -- Destination location validation: Must exist, belong to business, and be active
    IF NOT EXISTS (
        SELECT 1 FROM public.locations
        WHERE id = p_destination_location_id
          AND business_id = p_business_id
          AND status = 'active'
    ) THEN
        RAISE EXCEPTION 'Destination location does not exist, is inactive, or does not belong to this business'
            USING ERRCODE = '23503';
    END IF;

    -- Generate Transfer Number: TRF-YYYYMMDD-XXXX
    SELECT count(*) + 1 INTO v_seq
    FROM public.stock_transfers
    WHERE business_id = p_business_id;

    v_transfer_number := 'TRF-' || to_char(now(), 'YYYYMMDD') || '-' || lpad(v_seq::text, 4, '0');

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
REVOKE ALL ON FUNCTION public.create_stock_transfer(uuid, uuid, uuid, text, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_stock_transfer(uuid, uuid, uuid, text, text, jsonb) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 13. Hardened Operational RPC: ship_stock_transfer
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.ship_stock_transfer(
    p_transfer_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_transfer record;
    v_has_perm boolean;
    v_line record;
    v_source_available integer;
BEGIN
    SELECT * INTO v_transfer
    FROM public.stock_transfers
    WHERE id = p_transfer_id
    FOR UPDATE;

    IF v_transfer.id IS NULL THEN
        RAISE EXCEPTION 'Transfer not found: %', p_transfer_id;
    END IF;

    v_has_perm := public.is_business_owner(v_transfer.business_id)
        OR public.has_business_permission(v_transfer.business_id, 'transfers.manage');

    IF NOT v_has_perm THEN
        RAISE EXCEPTION 'Access denied: requires transfers.manage permission';
    END IF;

    -- Location Authorization Guard (SEC-01): Dispatcher must have source location access
    PERFORM public.require_location_access(v_transfer.business_id, v_transfer.source_location_id);

    IF v_transfer.status <> 'draft' AND v_transfer.status <> 'pending' THEN
        RAISE EXCEPTION 'Only draft or pending transfers can be shipped. Current status: %', v_transfer.status;
    END IF;

    FOR v_line IN
        SELECT * FROM public.stock_transfer_lines
        WHERE transfer_id = p_transfer_id
    LOOP
        IF v_line.variant_id IS NOT NULL THEN
            SELECT available_qty INTO v_source_available
            FROM public.inventory_balances
            WHERE business_id = v_transfer.business_id
              AND location_id = v_transfer.source_location_id
              AND variant_id = v_line.variant_id
            FOR UPDATE;

            IF COALESCE(v_source_available, 0) < v_line.quantity THEN
                RAISE EXCEPTION 'Insufficient stock for product "%" at source location (available: %, requested: %)',
                    v_line.product_name, COALESCE(v_source_available, 0), v_line.quantity;
            END IF;

            UPDATE public.inventory_balances
            SET available_qty = available_qty - v_line.quantity,
                updated_at = now()
            WHERE business_id = v_transfer.business_id
              AND location_id = v_transfer.source_location_id
              AND variant_id = v_line.variant_id;

            INSERT INTO public.inventory_ledger (
                business_id,
                location_id,
                variant_id,
                event_type,
                quantity_delta,
                available_delta,
                committed_delta,
                damaged_delta,
                reference_type,
                reference_id,
                source,
                actor_id,
                occurred_at
            ) VALUES (
                v_transfer.business_id,
                v_transfer.source_location_id,
                v_line.variant_id,
                'transfer_out',
                -v_line.quantity,
                -v_line.quantity,
                0,
                0,
                'stock_transfer',
                p_transfer_id,
                'transfer',
                auth.uid(),
                now()
            );
        END IF;
    END LOOP;

    UPDATE public.stock_transfers
    SET status = 'in_transit',
        updated_at = now()
    WHERE id = p_transfer_id;

    RETURN jsonb_build_object(
        'id', p_transfer_id,
        'status', 'in_transit',
        'message', 'Transfer shipped successfully'
    );
END;
$$;

ALTER FUNCTION public.ship_stock_transfer(uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.ship_stock_transfer(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ship_stock_transfer(uuid) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 14. Hardened Operational RPC: receive_stock_transfer
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.receive_stock_transfer(
    p_transfer_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_transfer record;
    v_has_perm boolean;
    v_line record;
    v_current_bal record;
BEGIN
    SELECT * INTO v_transfer
    FROM public.stock_transfers
    WHERE id = p_transfer_id
    FOR UPDATE;

    IF v_transfer.id IS NULL THEN
        RAISE EXCEPTION 'Transfer not found: %', p_transfer_id;
    END IF;

    v_has_perm := public.is_business_owner(v_transfer.business_id)
        OR public.has_business_permission(v_transfer.business_id, 'transfers.manage');

    IF NOT v_has_perm THEN
        RAISE EXCEPTION 'Access denied: requires transfers.manage permission';
    END IF;

    -- Location Authorization Guard (SEC-01): Receiver must have destination location access
    PERFORM public.require_location_access(v_transfer.business_id, v_transfer.destination_location_id);

    IF v_transfer.status <> 'in_transit' THEN
        RAISE EXCEPTION 'Only in_transit transfers can be received. Current status: %', v_transfer.status;
    END IF;

    FOR v_line IN
        SELECT * FROM public.stock_transfer_lines
        WHERE transfer_id = p_transfer_id
    LOOP
        IF v_line.variant_id IS NOT NULL THEN
            SELECT * INTO v_current_bal
            FROM public.inventory_balances
            WHERE business_id = v_transfer.business_id
              AND location_id = v_transfer.destination_location_id
              AND variant_id = v_line.variant_id
            FOR UPDATE;

            IF v_current_bal.id IS NULL THEN
                INSERT INTO public.inventory_balances (
                    business_id,
                    location_id,
                    variant_id,
                    available_qty,
                    committed_qty,
                    damaged_qty,
                    created_at,
                    updated_at
                ) VALUES (
                    v_transfer.business_id,
                    v_transfer.destination_location_id,
                    v_line.variant_id,
                    v_line.quantity,
                    0,
                    0,
                    now(),
                    now()
                );
            ELSE
                UPDATE public.inventory_balances
                SET available_qty = available_qty + v_line.quantity,
                    updated_at = now()
                WHERE id = v_current_bal.id;
            END IF;

            INSERT INTO public.inventory_ledger (
                business_id,
                location_id,
                variant_id,
                event_type,
                quantity_delta,
                available_delta,
                committed_delta,
                damaged_delta,
                reference_type,
                reference_id,
                source,
                actor_id,
                occurred_at
            ) VALUES (
                v_transfer.business_id,
                v_transfer.destination_location_id,
                v_line.variant_id,
                'transfer_in',
                v_line.quantity,
                v_line.quantity,
                0,
                0,
                'stock_transfer',
                p_transfer_id,
                'transfer',
                auth.uid(),
                now()
            );
        END IF;

        UPDATE public.stock_transfer_lines
        SET received_quantity = quantity,
            updated_at = now()
        WHERE id = v_line.id;
    END LOOP;

    UPDATE public.stock_transfers
    SET status = 'received',
        updated_at = now()
    WHERE id = p_transfer_id;

    RETURN jsonb_build_object(
        'id', p_transfer_id,
        'status', 'received',
        'message', 'Transfer received and inventory restocked successfully'
    );
END;
$$;

ALTER FUNCTION public.receive_stock_transfer(uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.receive_stock_transfer(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.receive_stock_transfer(uuid) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 15. Hardened Operational RPC: cancel_stock_transfer
-- ----------------------------------------------------------------------------
-- Drop only the redundant 1-argument overload to eliminate PostgREST PGRST203 candidate ambiguity
DROP FUNCTION IF EXISTS public.cancel_stock_transfer(uuid);

-- Retain and harden the canonical 2-argument RPC in-place via CREATE OR REPLACE

CREATE OR REPLACE FUNCTION public.cancel_stock_transfer(
    p_transfer_id uuid,
    p_reason text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_transfer record;
    v_has_perm boolean;
    v_line record;
BEGIN
    -- Authenticated identity guard
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Not authenticated';
    END IF;

    SELECT * INTO v_transfer
    FROM public.stock_transfers
    WHERE id = p_transfer_id
    FOR UPDATE;

    IF v_transfer.id IS NULL THEN
        RAISE EXCEPTION 'Transfer not found: %', p_transfer_id;
    END IF;

    v_has_perm := public.is_business_owner(v_transfer.business_id)
        OR public.has_business_permission(v_transfer.business_id, 'transfers.manage');

    IF NOT v_has_perm THEN
        RAISE EXCEPTION 'Access denied: requires transfers.manage permission';
    END IF;

    -- Location Authorization Guard (SEC-01): Operator must have source location access
    PERFORM public.require_location_access(v_transfer.business_id, v_transfer.source_location_id);

    IF v_transfer.status = 'completed' OR v_transfer.status = 'received' THEN
        RAISE EXCEPTION 'Cannot cancel a transfer that has already been received';
    END IF;

    IF v_transfer.status = 'cancelled' THEN
        RETURN jsonb_build_object(
            'id', p_transfer_id,
            'status', 'cancelled',
            'message', 'Transfer is already cancelled'
        );
    END IF;

    -- If in_transit, return stock to source location and record in immutable ledger
    IF v_transfer.status = 'in_transit' THEN
        FOR v_line IN
            SELECT * FROM public.stock_transfer_lines
            WHERE transfer_id = p_transfer_id
        LOOP
            IF v_line.variant_id IS NOT NULL THEN
                UPDATE public.inventory_balances
                SET available_qty = available_qty + v_line.quantity,
                    updated_at = now()
                WHERE business_id = v_transfer.business_id
                  AND location_id = v_transfer.source_location_id
                  AND variant_id = v_line.variant_id;

                INSERT INTO public.inventory_ledger (
                    business_id,
                    location_id,
                    variant_id,
                    event_type,
                    quantity_delta,
                    available_delta,
                    committed_delta,
                    damaged_delta,
                    reference_type,
                    reference_id,
                    source,
                    actor_id,
                    occurred_at
                ) VALUES (
                    v_transfer.business_id,
                    v_transfer.source_location_id,
                    v_line.variant_id,
                    'transfer_cancelled',
                    v_line.quantity,
                    v_line.quantity,
                    0,
                    0,
                    'stock_transfer',
                    p_transfer_id,
                    'transfer',
                    auth.uid(),
                    now()
                );
            END IF;
        END LOOP;
    END IF;

    UPDATE public.stock_transfers
    SET status = 'cancelled',
        notes = CASE
            WHEN p_reason IS NOT NULL AND trim(p_reason) <> '' THEN
                CASE
                    WHEN notes IS NULL OR trim(notes) = '' THEN 'Cancellation reason: ' || trim(p_reason)
                    ELSE notes || E'\nCancellation reason: ' || trim(p_reason)
                END
            ELSE notes
        END,
        updated_at = now()
    WHERE id = p_transfer_id;

    RETURN jsonb_build_object(
        'id', p_transfer_id,
        'status', 'cancelled',
        'message', 'Transfer cancelled successfully'
    );
END;
$$;

ALTER FUNCTION public.cancel_stock_transfer(uuid, text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.cancel_stock_transfer(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_stock_transfer(uuid, text) TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 16. Hardened Operational RPC: start_stock_count
CREATE OR REPLACE FUNCTION public.start_stock_count(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_business_id uuid := (payload->>'business_id')::uuid;
    v_location_id uuid := (payload->>'location_id')::uuid;
    v_count_type text := coalesce(nullif(trim(payload->>'count_type'), ''), 'full');
    v_notes text := nullif(trim(payload->>'notes'), '');

    v_count_id uuid;
    v_count_number text;
    v_seq integer;
    v_lines_count integer := 0;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF v_business_id IS NULL THEN
        RAISE EXCEPTION 'business_id is required' USING ERRCODE = '22023';
    END IF;
    IF v_location_id IS NULL THEN
        RAISE EXCEPTION 'location_id is required' USING ERRCODE = '22023';
    END IF;

    -- Phase 3 Operational Restriction (Item E): Support full counts only
    IF v_count_type != 'full' THEN
        RAISE EXCEPTION 'Count type "%" is not supported in Phase 3 operations foundation. Only "full" counts are supported.', v_count_type USING ERRCODE = '22023';
    END IF;

    -- Granular RBAC Check: inventory.adjust
    IF NOT public.has_business_permission(v_business_id, 'inventory.adjust') THEN
        RAISE EXCEPTION 'Permission denied: inventory.adjust required' USING ERRCODE = '42501';
    END IF;

    -- Location Authorization Guard (SEC-01)
    PERFORM public.require_location_access(v_business_id, v_location_id);

    -- Prevent overlapping active counts for same location (Item H)
    IF EXISTS (
        SELECT 1 FROM public.stock_counts
        WHERE business_id = v_business_id
          AND location_id = v_location_id
          AND status IN ('draft', 'in_progress', 'submitted', 'in_reconciliation')
    ) THEN
        RAISE EXCEPTION 'An active stock count already exists for this location' USING ERRCODE = '23505';
    END IF;

    -- Generate unique sequential count number under advisory lock per business
    PERFORM pg_advisory_xact_lock(hashtext('threadstock-stock-count-' || v_business_id::text));

    SELECT count(*) + 1 INTO v_seq
    FROM public.stock_counts
    WHERE business_id = v_business_id
      AND extract(year from created_at) = extract(year from now());

    v_count_number := 'SC-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq::text, 5, '0');
    WHILE EXISTS (
        SELECT 1 FROM public.stock_counts
        WHERE business_id = v_business_id AND count_number = v_count_number
    ) LOOP
        v_seq := v_seq + 1;
        v_count_number := 'SC-' || to_char(now(), 'YYYY') || '-' || lpad(v_seq::text, 5, '0');
    END LOOP;

    -- Create header session in in_progress state
    INSERT INTO public.stock_counts (
        business_id,
        location_id,
        count_number,
        count_type,
        status,
        notes,
        started_by,
        started_at,
        created_at,
        updated_at
    ) VALUES (
        v_business_id,
        v_location_id,
        v_count_number,
        v_count_type,
        'in_progress',
        v_notes,
        auth.uid(),
        now(),
        now(),
        now()
    ) RETURNING id INTO v_count_id;

    -- For a full count, snapshot all active stock-tracked variants for this business
    -- If no balance row exists yet, expected_qty = 0, version = 0, and snapshot_balance_updated_at = NULL
    INSERT INTO public.stock_count_lines (
        business_id,
        count_id,
        variant_id,
        expected_qty,
        snapshot_balance_version,
        snapshot_balance_updated_at,
        status,
        created_at,
        updated_at
    )
    SELECT
        v_business_id,
        v_count_id,
        pv.id,
        coalesce(ib.available_qty, 0),
        coalesce(ib.version, 0),
        ib.updated_at,
        'pending',
        now(),
        now()
    FROM public.product_variants pv
    JOIN public.products p ON p.id = pv.product_id
    LEFT JOIN public.inventory_balances ib
        ON ib.variant_id = pv.id
       AND ib.location_id = v_location_id
       AND ib.business_id = v_business_id
    WHERE p.business_id = v_business_id
      AND p.status = 'active'
      AND p.track_stock_levels = true
      AND pv.status = 'active';

    GET DIAGNOSTICS v_lines_count = ROW_COUNT;

    RETURN jsonb_build_object(
        'success', true,
        'count_id', v_count_id,
        'count_number', v_count_number,
        'location_id', v_location_id,
        'count_type', v_count_type,
        'status', 'in_progress',
        'lines_count', v_lines_count,
        'started_at', now()
    );
END;
$$;

ALTER FUNCTION public.start_stock_count(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.start_stock_count(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.start_stock_count(jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.start_stock_count(jsonb) TO service_role;

-- ----------------------------------------------------------------------------
-- 17. Hardened Operational RPC: submit_stock_count
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.submit_stock_count(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_count_id uuid := (payload->>'count_id')::uuid;
    v_lines jsonb := payload->'lines';
    v_line jsonb;
    v_count record;
    v_variant_id uuid;
    v_counted_qty integer;
    v_reason text;
    v_existing_line record;
    v_live_version bigint;
    v_unexpected_sku record;
    v_live_bal_rec record;
    v_remaining_conflicts_count integer := 0;
    v_remaining_conflicts jsonb;
    v_updated_lines_count integer := 0;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF v_count_id IS NULL THEN
        RAISE EXCEPTION 'count_id is required' USING ERRCODE = '22023';
    END IF;

    -- Lock count header FOR UPDATE
    SELECT * INTO v_count
    FROM public.stock_counts
    WHERE id = v_count_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Stock count not found' USING ERRCODE = '23503';
    END IF;

    -- Granular RBAC Check: inventory.adjust
    IF NOT public.has_business_permission(v_count.business_id, 'inventory.adjust') THEN
        RAISE EXCEPTION 'Permission denied: inventory.adjust required' USING ERRCODE = '42501';
    END IF;

    -- Location Authorization Guard (SEC-01)
    PERFORM public.require_location_access(v_count.business_id, v_count.location_id);

    -- Allow submission from in_progress, draft, or recount recovery from in_reconciliation
    IF v_count.status NOT IN ('in_progress', 'draft', 'in_reconciliation') THEN
        RAISE EXCEPTION 'Cannot submit stock count in status: %', v_count.status USING ERRCODE = '22023';
    END IF;

    -- Ensure count is not empty
    IF NOT EXISTS (
        SELECT 1 FROM public.stock_count_lines
        WHERE count_id = v_count.id
    ) THEN
        RAISE EXCEPTION 'Cannot submit an empty stock count' USING ERRCODE = '22023';
    END IF;

    IF v_count.status = 'in_reconciliation' AND (v_lines IS NULL OR jsonb_array_length(v_lines) = 0) THEN
        RAISE EXCEPTION 'Recount submission must include lines to recount' USING ERRCODE = '22023';
    END IF;

    -- Process submitted line counts
    IF v_lines IS NOT NULL AND jsonb_typeof(v_lines) = 'array' THEN
        FOR v_line IN SELECT * FROM jsonb_array_elements(v_lines) LOOP
            v_variant_id := (v_line->>'variant_id')::uuid;
            v_counted_qty := (v_line->>'counted_qty')::integer;
            v_reason := nullif(trim(v_line->>'reason'), '');

            IF v_variant_id IS NULL THEN
                RAISE EXCEPTION 'variant_id is required in line' USING ERRCODE = '22023';
            END IF;
            IF v_counted_qty IS NULL OR v_counted_qty < 0 THEN
                RAISE EXCEPTION 'counted_qty cannot be negative' USING ERRCODE = '22023';
            END IF;

            SELECT * INTO v_existing_line
            FROM public.stock_count_lines
            WHERE count_id = v_count.id AND variant_id = v_variant_id;

            -- -----------------------------------------------------------------
            -- RECOUNT RECOVERY WORKFLOW (Count header is in_reconciliation)
            -- -----------------------------------------------------------------
            IF v_count.status = 'in_reconciliation' THEN
                IF NOT FOUND THEN
                    RAISE EXCEPTION 'Variant % is not part of this stock count', v_variant_id USING ERRCODE = '22023';
                END IF;

                -- Only permit updates to lines currently requiring recount/review
                IF v_existing_line.status != 'requires_recount' THEN
                    RAISE EXCEPTION 'Line for variant % does not require recount (current status: %)', v_variant_id, v_existing_line.status USING ERRCODE = '22023';
                END IF;

                -- Lock the corresponding live inventory_balances row
                SELECT available_qty, version, updated_at
                INTO v_live_bal_rec
                FROM public.inventory_balances
                WHERE business_id = v_count.business_id
                  AND location_id = v_count.location_id
                  AND variant_id = v_variant_id
                FOR UPDATE;

                -- Treat this operation as a NEW physical-count baseline for that line
                UPDATE public.stock_count_lines
                SET expected_qty = coalesce(v_live_bal_rec.available_qty, 0),
                    snapshot_balance_version = coalesce(v_live_bal_rec.version, 0),
                    snapshot_balance_updated_at = v_live_bal_rec.updated_at,
                    counted_qty = v_counted_qty,
                    counted_balance_version = coalesce(v_live_bal_rec.version, 0),
                    reconciled_qty = NULL,
                    discrepancy = (v_counted_qty - coalesce(v_live_bal_rec.available_qty, 0)),
                    reason = coalesce(v_reason, 'Recount completed'),
                    status = 'counted',
                    counted_by = auth.uid(),
                    counted_at = now(),
                    updated_at = now()
                WHERE id = v_existing_line.id;

                v_updated_lines_count := v_updated_lines_count + 1;

            -- -----------------------------------------------------------------
            -- INITIAL COUNT SUBMISSION (Count header is draft or in_progress)
            -- -----------------------------------------------------------------
            ELSIF FOUND THEN
                -- Fetch live balance version at moment of submission
                SELECT coalesce(version, 0) INTO v_live_version
                FROM public.inventory_balances
                WHERE business_id = v_count.business_id
                  AND location_id = v_count.location_id
                  AND variant_id = v_variant_id;

                v_live_version := coalesce(v_live_version, 0);

                -- If inventory moved between snapshot and submission, flag as requires_recount
                IF v_live_version != v_existing_line.snapshot_balance_version THEN
                    UPDATE public.stock_count_lines
                    SET counted_qty = v_counted_qty,
                        counted_balance_version = v_live_version,
                        discrepancy = (v_counted_qty - expected_qty),
                        reason      = coalesce(v_reason, 'Stale count: inventory moved before count submission'),
                        status      = 'requires_recount',
                        counted_by  = auth.uid(),
                        counted_at  = now(),
                        updated_at  = now()
                    WHERE id = v_existing_line.id;
                ELSE
                    UPDATE public.stock_count_lines
                    SET counted_qty = v_counted_qty,
                        counted_balance_version = v_live_version,
                        discrepancy = (v_counted_qty - expected_qty),
                        reason      = coalesce(v_reason, reason),
                        status      = 'counted',
                        counted_by  = auth.uid(),
                        counted_at  = now(),
                        updated_at  = now()
                    WHERE id = v_existing_line.id;
                END IF;
                v_updated_lines_count := v_updated_lines_count + 1;
            ELSE
                -- Unexpected SKU scanned during count! (Item F validation)
                -- Must belong to business, active product, active variant, and track_stock_levels = true
                SELECT pv.id, coalesce(ib.available_qty, 0) as avail, coalesce(ib.version, 0) as ver, ib.updated_at
                INTO v_unexpected_sku
                FROM public.product_variants pv
                JOIN public.products p ON p.id = pv.product_id
                LEFT JOIN public.inventory_balances ib
                    ON ib.variant_id = pv.id
                   AND ib.location_id = v_count.location_id
                   AND ib.business_id = v_count.business_id
                WHERE pv.id = v_variant_id
                  AND p.business_id = v_count.business_id
                  AND p.status = 'active'
                  AND p.track_stock_levels = true
                  AND pv.status = 'active';

                IF v_unexpected_sku.id IS NULL THEN
                    RAISE EXCEPTION 'Variant % is not eligible for stock count (must be an active, stock-tracked variant of this business)', v_variant_id USING ERRCODE = '23503';
                END IF;

                INSERT INTO public.stock_count_lines (
                    business_id,
                    count_id,
                    variant_id,
                    expected_qty,
                    snapshot_balance_version,
                    snapshot_balance_updated_at,
                    counted_qty,
                    counted_balance_version,
                    discrepancy,
                    reason,
                    status,
                    counted_by,
                    counted_at,
                    created_at,
                    updated_at
                ) VALUES (
                    v_count.business_id,
                    v_count.id,
                    v_variant_id,
                    v_unexpected_sku.avail,
                    v_unexpected_sku.ver,
                    v_unexpected_sku.updated_at,
                    v_counted_qty,
                    v_unexpected_sku.ver,
                    v_counted_qty - v_unexpected_sku.avail,
                    coalesce(v_reason, 'Unexpected SKU scanned during active count'),
                    'counted',
                    auth.uid(),
                    now(),
                    now(),
                    now()
                );
                v_updated_lines_count := v_updated_lines_count + 1;
            END IF;
        END LOOP;
    END IF;

    -- -------------------------------------------------------------------------
    -- STATUS TRANSITION & RESPONSE
    -- -------------------------------------------------------------------------
    IF v_count.status = 'in_reconciliation' THEN
        -- Check if any lines still require recount
        SELECT count(*), jsonb_agg(jsonb_build_object(
            'line_id', id,
            'variant_id', variant_id,
            'status', status,
            'reason', reason
        ))
        INTO v_remaining_conflicts_count, v_remaining_conflicts
        FROM public.stock_count_lines
        WHERE count_id = v_count.id AND status = 'requires_recount';

        IF v_remaining_conflicts_count > 0 THEN
            -- Other requires_recount lines remain, keep header in_reconciliation
            UPDATE public.stock_counts
            SET updated_at = now()
            WHERE id = v_count.id;

            RETURN jsonb_build_object(
                'success', true,
                'count_id', v_count.id,
                'count_number', v_count.count_number,
                'status', 'in_reconciliation',
                'lines_processed', v_updated_lines_count,
                'remaining_recount_lines_count', v_remaining_conflicts_count,
                'unresolved_lines', coalesce(v_remaining_conflicts, '[]'::jsonb),
                'updated_at', now()
            );
        ELSE
            -- Every required line has a valid physical count again, transition header back to submitted
            UPDATE public.stock_counts
            SET status = 'submitted',
                submitted_by = auth.uid(),
                submitted_at = now(),
                updated_at = now()
            WHERE id = v_count.id;

            RETURN jsonb_build_object(
                'success', true,
                'count_id', v_count.id,
                'count_number', v_count.count_number,
                'status', 'submitted',
                'lines_processed', v_updated_lines_count,
                'remaining_recount_lines_count', 0,
                'submitted_at', now()
            );
        END IF;
    END IF;

    -- For full count, verify that all lines have been physically counted
    IF v_count.count_type = 'full' THEN
        IF EXISTS (
            SELECT 1 FROM public.stock_count_lines
            WHERE count_id = v_count.id AND counted_qty IS NULL
        ) THEN
            RAISE EXCEPTION 'Full stock count cannot be submitted with uncounted lines. All lines must be physically counted.' USING ERRCODE = '22023';
        END IF;
    END IF;

    -- Update count status to submitted
    UPDATE public.stock_counts
    SET status = 'submitted',
        submitted_by = auth.uid(),
        submitted_at = now(),
        updated_at = now()
    WHERE id = v_count.id;

    RETURN jsonb_build_object(
        'success', true,
        'count_id', v_count.id,
        'count_number', v_count.count_number,
        'status', 'submitted',
        'lines_processed', v_updated_lines_count,
        'submitted_at', now()
    );
END;
$$;

ALTER FUNCTION public.submit_stock_count(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.submit_stock_count(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_stock_count(jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.submit_stock_count(jsonb) TO service_role;

-- ----------------------------------------------------------------------------
-- 18. Hardened Operational RPC: complete_stock_count
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.complete_stock_count(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_count_id uuid := (payload->>'count_id')::uuid;
    v_reconciled_lines jsonb := payload->'reconciled_lines';
    v_reconciled_entry jsonb;
    v_count record;
    v_line record;
    v_balance record;
    v_approved_qty integer;
    v_audit_variance integer;
    v_live_available integer;
    v_new_available integer;
    v_ledger_id uuid;
    v_reconciled_lines_count integer := 0;
    v_total_adjustments integer := 0;
    v_conflict_count integer := 0;
    v_conflicts jsonb := '[]'::jsonb;
    v_line_conflict text;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF v_count_id IS NULL THEN
        RAISE EXCEPTION 'count_id is required' USING ERRCODE = '22023';
    END IF;

    -- Lock count header FOR UPDATE
    SELECT * INTO v_count
    FROM public.stock_counts
    WHERE id = v_count_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Stock count not found' USING ERRCODE = '23503';
    END IF;

    -- Granular RBAC Check: inventory.adjust
    IF NOT public.has_business_permission(v_count.business_id, 'inventory.adjust') THEN
        RAISE EXCEPTION 'Permission denied: inventory.adjust required' USING ERRCODE = '42501';
    END IF;

    -- Location Authorization Guard (SEC-01)
    PERFORM public.require_location_access(v_count.business_id, v_count.location_id);

    -- Concurrency & Idempotency: Reject double completion or cancelled counts
    IF v_count.status = 'completed' THEN
        RAISE EXCEPTION 'Stock count % is already completed', v_count.count_number USING ERRCODE = '22023';
    END IF;
    IF v_count.status = 'cancelled' THEN
        RAISE EXCEPTION 'Cannot complete a cancelled stock count' USING ERRCODE = '22023';
    END IF;
    IF v_count.status NOT IN ('submitted', 'in_reconciliation') THEN
        RAISE EXCEPTION 'Stock count must be submitted before completion (current: %)', v_count.status USING ERRCODE = '22023';
    END IF;

    -- Apply explicit manager overrides provided in payload
    IF v_reconciled_lines IS NOT NULL AND jsonb_typeof(v_reconciled_lines) = 'array' THEN
        FOR v_reconciled_entry IN SELECT * FROM jsonb_array_elements(v_reconciled_lines) LOOP
            UPDATE public.stock_count_lines
            SET reconciled_qty = (v_reconciled_entry->>'reconciled_qty')::integer,
                reason = coalesce(nullif(trim(v_reconciled_entry->>'reason'), ''), reason),
                status = 'counted',
                updated_at = now()
            WHERE count_id = v_count.id
              AND variant_id = (v_reconciled_entry->>'variant_id')::uuid;
        END LOOP;
    END IF;

    -- =========================================================================
    -- STAGE 1: PREFLIGHT PASS (Fail-Closed Conflict Detection, Item G)
    -- =========================================================================
    FOR v_line IN
        SELECT scl.*, p.name as product_name, pv.sku as variant_sku
        FROM public.stock_count_lines scl
        JOIN public.product_variants pv ON pv.id = scl.variant_id
        JOIN public.products p ON p.id = pv.product_id
        WHERE scl.count_id = v_count.id
        ORDER BY scl.id
        FOR UPDATE OF scl
    LOOP
        v_line_conflict := NULL;

        -- 1. Uncounted line check (Item B): Never substitute expected_qty for uncounted line
        IF v_line.counted_qty IS NULL AND v_line.reconciled_qty IS NULL THEN
            v_line_conflict := 'Uncounted line in stock count';
        END IF;

        -- 2. Stale count check (Item A): Did balance version change before physical count submission?
        IF v_line_conflict IS NULL THEN
            IF v_line.status = 'requires_recount' THEN
                v_line_conflict := coalesce(v_line.reason, 'Line flagged as requiring recount');
            ELSIF v_line.counted_balance_version IS NOT NULL
                  AND v_line.counted_balance_version != v_line.snapshot_balance_version
            THEN
                v_line_conflict := 'Stale count: inventory moved before count submission (snapshot v' ||
                    v_line.snapshot_balance_version || ' != counted v' || v_line.counted_balance_version || ')';
            END IF;
        END IF;

        -- 3. Live Balance absorption check: Can live available balance absorb the audit variance?
        IF v_line_conflict IS NULL THEN
            SELECT * INTO v_balance
            FROM public.inventory_balances
            WHERE business_id = v_count.business_id
              AND location_id = v_count.location_id
              AND variant_id = v_line.variant_id;

            v_live_available := coalesce(v_balance.available_qty, 0);
            v_approved_qty := coalesce(v_line.reconciled_qty, v_line.counted_qty);
            v_audit_variance := v_approved_qty - v_line.expected_qty;
            v_new_available := v_live_available + v_audit_variance;

            IF v_new_available < 0 THEN
                v_line_conflict := 'Negative stock conflict: live available (' || v_live_available ||
                    ') cannot absorb audit variance (' || v_audit_variance || ')';
            END IF;
        END IF;

        -- If conflict discovered, mark line as requires_recount
        IF v_line_conflict IS NOT NULL THEN
            UPDATE public.stock_count_lines
            SET status = 'requires_recount',
                reason = v_line_conflict,
                updated_at = now()
            WHERE id = v_line.id;

            v_conflict_count := v_conflict_count + 1;
            v_conflicts := v_conflicts || jsonb_build_object(
                'line_id', v_line.id,
                'variant_id', v_line.variant_id,
                'variant_sku', v_line.variant_sku,
                'product_name', v_line.product_name,
                'conflict', v_line_conflict
            );
        END IF;
    END LOOP;

    -- If any conflicts detected in preflight, abort mutations cleanly and return conflict summary
    IF v_conflict_count > 0 THEN
        UPDATE public.stock_counts
        SET status = 'in_reconciliation',
            updated_at = now()
        WHERE id = v_count.id;

        RETURN jsonb_build_object(
            'success', false,
            'count_id', v_count.id,
            'count_number', v_count.count_number,
            'status', 'in_reconciliation',
            'conflict_count', v_conflict_count,
            'conflicts', v_conflicts,
            'message', 'Stock count has lines requiring recount or review. No inventory balances were modified.'
        );
    END IF;

    -- =========================================================================
    -- STAGE 2: EXECUTION PASS (Only executes when ALL lines pass preflight)
    -- =========================================================================
    FOR v_line IN
        SELECT scl.*, p.name as product_name
        FROM public.stock_count_lines scl
        JOIN public.product_variants pv ON pv.id = scl.variant_id
        JOIN public.products p ON p.id = pv.product_id
        WHERE scl.count_id = v_count.id
        ORDER BY scl.id
    LOOP
        v_approved_qty := coalesce(v_line.reconciled_qty, v_line.counted_qty);
        v_audit_variance := v_approved_qty - v_line.expected_qty;

        -- Lock live balance row FOR UPDATE
        SELECT * INTO v_balance
        FROM public.inventory_balances
        WHERE business_id = v_count.business_id
          AND location_id = v_count.location_id
          AND variant_id = v_line.variant_id
        FOR UPDATE;

        IF NOT FOUND THEN
            v_live_available := 0;
        ELSE
            v_live_available := v_balance.available_qty;
        END IF;

        v_new_available := v_live_available + v_audit_variance;

        -- Update or insert inventory balance
        IF v_balance.id IS NULL THEN
            INSERT INTO public.inventory_balances (
                business_id, location_id, variant_id,
                available_qty, committed_qty, damaged_qty,
                last_counted_at, created_at, updated_at
            ) VALUES (
                v_count.business_id, v_count.location_id, v_line.variant_id,
                v_new_available, 0, 0,
                now(), -- Authoritative physical count completed!
                now(), now()
            ) RETURNING * INTO v_balance;
        ELSE
            UPDATE public.inventory_balances
            SET available_qty   = v_new_available,
                last_counted_at = now(), -- Authoritative physical count completed!
                updated_at      = now()
            WHERE id = v_balance.id
            RETURNING * INTO v_balance;
        END IF;

        -- Append ledger entry if variance != 0
        IF v_audit_variance != 0 THEN
            INSERT INTO public.inventory_ledger (
                business_id,
                location_id,
                variant_id,
                event_type,
                quantity_delta,
                available_delta,
                committed_delta,
                damaged_delta,
                reference_type,
                reference_id,
                source,
                occurred_at,
                metadata,
                actor_id,
                created_at
            ) VALUES (
                v_count.business_id,
                v_count.location_id,
                v_line.variant_id,
                'count_reconciliation',
                v_audit_variance,
                v_audit_variance,
                0,
                0,
                'stock_count',
                v_count.id,
                'manual',
                now(),
                jsonb_build_object(
                    'count_id', v_count.id,
                    'count_number', v_count.count_number,
                    'expected_qty', v_line.expected_qty,
                    'reconciled_qty', v_approved_qty,
                    'variance', v_audit_variance,
                    'live_available_before', v_live_available,
                    'live_available_after', v_new_available,
                    'reason', coalesce(v_line.reason, 'Stock count reconciliation')
                ),
                auth.uid(),
                now()
            ) RETURNING id INTO v_ledger_id;

            v_total_adjustments := v_total_adjustments + 1;
        END IF;

        -- Mark line approved and reconciled
        UPDATE public.stock_count_lines
        SET reconciled_qty = v_approved_qty,
            discrepancy    = v_audit_variance,
            status         = 'approved',
            updated_at     = now()
        WHERE id = v_line.id;

        v_reconciled_lines_count := v_reconciled_lines_count + 1;
    END LOOP;

    -- Mark count header completed
    UPDATE public.stock_counts
    SET status = 'completed',
        completed_by = auth.uid(),
        completed_at = now(),
        updated_at = now()
    WHERE id = v_count.id;

    RETURN jsonb_build_object(
        'success', true,
        'count_id', v_count.id,
        'count_number', v_count.count_number,
        'status', 'completed',
        'lines_reconciled', v_reconciled_lines_count,
        'ledger_adjustments_posted', v_total_adjustments,
        'completed_at', now()
    );
END;
$$;

ALTER FUNCTION public.complete_stock_count(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.complete_stock_count(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.complete_stock_count(jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.complete_stock_count(jsonb) TO service_role;

-- ----------------------------------------------------------------------------
-- 19. Hardened Operational RPC: cancel_stock_count
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.cancel_stock_count(payload jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_count_id uuid := (payload->>'count_id')::uuid;
    v_reason text := nullif(trim(payload->>'reason'), '');
    v_count record;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;

    IF v_count_id IS NULL THEN
        RAISE EXCEPTION 'count_id is required' USING ERRCODE = '22023';
    END IF;

    -- Lock count header FOR UPDATE
    SELECT * INTO v_count
    FROM public.stock_counts
    WHERE id = v_count_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Stock count not found' USING ERRCODE = '23503';
    END IF;

    -- Granular RBAC Check: inventory.adjust
    IF NOT public.has_business_permission(v_count.business_id, 'inventory.adjust') THEN
        RAISE EXCEPTION 'Permission denied: inventory.adjust required' USING ERRCODE = '42501';
    END IF;

    -- Location Authorization Guard (SEC-01)
    PERFORM public.require_location_access(v_count.business_id, v_count.location_id);

    IF v_count.status = 'completed' THEN
        RAISE EXCEPTION 'Cannot cancel an already completed stock count' USING ERRCODE = '22023';
    END IF;
    IF v_count.status = 'cancelled' THEN
        RAISE EXCEPTION 'Stock count is already cancelled' USING ERRCODE = '22023';
    END IF;

    UPDATE public.stock_counts
    SET status = 'cancelled',
        cancelled_by = auth.uid(),
        cancelled_at = now(),
        notes = case
            when v_reason is not null then coalesce(notes || ' | Cancellation reason: ' || v_reason, 'Cancellation reason: ' || v_reason)
            else notes
        end,
        updated_at = now()
    WHERE id = v_count.id;

    RETURN jsonb_build_object(
        'success', true,
        'count_id', v_count.id,
        'count_number', v_count.count_number,
        'status', 'cancelled',
        'cancelled_at', now()
    );
END;
$$;

ALTER FUNCTION public.cancel_stock_count(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.cancel_stock_count(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_stock_count(jsonb) TO authenticated;
GRANT ALL ON FUNCTION public.cancel_stock_count(jsonb) TO service_role;

-- ----------------------------------------------------------------------------
-- 20. Hardened Operational RPC: process_supplier_return
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.process_supplier_return(
    payload jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $$
DECLARE
    v_business_id uuid;
    v_supplier_id uuid;
    v_location_id uuid;
    v_reason text;
    v_items jsonb;
    v_has_perm boolean;
    v_item record;
    v_available integer;
    v_total_credit bigint := 0;
BEGIN
    v_business_id := COALESCE(
        (payload->>'business_id')::uuid,
        (payload->>'p_business_id')::uuid
    );
    v_supplier_id := COALESCE(
        (payload->>'supplier_id')::uuid,
        (payload->>'p_supplier_id')::uuid
    );
    v_location_id := COALESCE(
        (payload->>'location_id')::uuid,
        (payload->>'p_location_id')::uuid
    );
    v_reason := COALESCE(
        payload->>'reason',
        payload->>'p_reason',
        'Return to Supplier'
    );
    v_items := COALESCE(
        payload->'items',
        payload->'p_items'
    );

    IF v_business_id IS NULL OR v_location_id IS NULL THEN
        RAISE EXCEPTION 'business_id and location_id are required';
    END IF;

    v_has_perm := public.is_business_owner(v_business_id)
        OR public.has_business_permission(v_business_id, 'purchasing.manage');

    IF NOT v_has_perm THEN
        RAISE EXCEPTION 'Access denied: requires purchasing.manage permission';
    END IF;

    -- Location Authorization Guard (SEC-01)
    PERFORM public.require_location_access(v_business_id, v_location_id);

    IF v_items IS NULL OR jsonb_array_length(v_items) = 0 THEN
        RETURN jsonb_build_object(
            'success', true,
            'message', 'Supplier return registered successfully',
            'total_credit_minor', 0
        );
    END IF;

    FOR v_item IN SELECT * FROM jsonb_to_recordset(v_items) AS x(
        variant_id uuid,
        quantity integer,
        unit_cost_minor bigint
    )
    LOOP
        IF v_item.quantity <= 0 THEN
            RAISE EXCEPTION 'Quantity must be positive';
        END IF;

        SELECT available_qty INTO v_available
        FROM public.inventory_balances
        WHERE business_id = v_business_id
          AND location_id = v_location_id
          AND variant_id = v_item.variant_id
        FOR UPDATE;

        IF COALESCE(v_available, 0) < v_item.quantity THEN
            RAISE EXCEPTION 'Insufficient stock to return to supplier (available: %, requested: %)',
                COALESCE(v_available, 0), v_item.quantity;
        END IF;

        UPDATE public.inventory_balances
        SET available_qty = available_qty - v_item.quantity,
            updated_at = now()
        WHERE business_id = v_business_id
          AND location_id = v_location_id
          AND variant_id = v_item.variant_id;

        INSERT INTO public.inventory_ledger (
            business_id,
            location_id,
            variant_id,
            event_type,
            quantity_delta,
            available_delta,
            committed_delta,
            damaged_delta,
            reference_type,
            source,
            actor_id,
            occurred_at
        ) VALUES (
            v_business_id,
            v_location_id,
            v_item.variant_id,
            'supplier_return',
            -v_item.quantity,
            -v_item.quantity,
            0,
            0,
            'supplier_return',
            'purchasing',
            auth.uid(),
            now()
        );

        v_total_credit := v_total_credit + (COALESCE(v_item.unit_cost_minor, 0) * v_item.quantity);
    END LOOP;

    RETURN jsonb_build_object(
        'success', true,
        'message', 'Supplier return processed successfully',
        'credit_minor', v_total_credit
    );
END;
$$;

ALTER FUNCTION public.process_supplier_return(jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.process_supplier_return(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.process_supplier_return(jsonb) TO authenticated, service_role;
