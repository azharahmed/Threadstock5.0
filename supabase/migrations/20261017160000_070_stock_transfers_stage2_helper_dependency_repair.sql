-- Migration 070: Stock Transfers Stage 2 Helper Dependency Repair
-- Fixes missing helper dependency across Stage 2 stock transfer routines:
-- Replaces non-existent 'has_location_access' calls with catalog helper 'public.check_caller_location_access'.
-- Enforces exact helper function preconditions (check_caller_location_access -> bool, require_location_access -> void, is_business_owner -> bool, has_business_permission -> bool).
-- Preserves all reviewed business logic, row locking, cumulative receipt, discrepancy resolution, recovery idempotency, and ACLs.
-- NOTE: Prepared on disk for review. UNAPPLIED to local PostgreSQL database.

-- ============================================================================
-- 1. DEPLOYMENT PRECONDITIONS & TYPE VERIFICATION
-- ============================================================================
DO $$
BEGIN
    -- Verify required tables exist
    IF NOT EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'stock_transfers') THEN
        RAISE EXCEPTION 'Precondition failed: table public.stock_transfers does not exist';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'stock_transfer_lines') THEN
        RAISE EXCEPTION 'Precondition failed: table public.stock_transfer_lines does not exist';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'inventory_balances') THEN
        RAISE EXCEPTION 'Precondition failed: table public.inventory_balances does not exist';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'inventory_ledger') THEN
        RAISE EXCEPTION 'Precondition failed: table public.inventory_ledger does not exist';
    END IF;

    -- Verify exact column types for inventory balances
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'inventory_balances'
          AND column_name = 'available_qty' AND data_type = 'integer'
    ) THEN
        RAISE EXCEPTION 'Precondition failed: inventory_balances.available_qty must be integer';
    END IF;

    -- Verify exact column types for inventory ledger
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'inventory_ledger'
          AND column_name = 'quantity_delta' AND data_type = 'integer'
    ) THEN
        RAISE EXCEPTION 'Precondition failed: inventory_ledger.quantity_delta must be integer';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'inventory_ledger'
          AND column_name = 'available_delta' AND data_type = 'integer'
    ) THEN
        RAISE EXCEPTION 'Precondition failed: inventory_ledger.available_delta must be integer';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'inventory_ledger'
          AND column_name = 'actor_id' AND data_type = 'uuid'
    ) THEN
        RAISE EXCEPTION 'Precondition failed: inventory_ledger.actor_id must be uuid';
    END IF;

    -- Verify exact column types for stock transfers
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'stock_transfers'
          AND column_name = 'status'
    ) THEN
        RAISE EXCEPTION 'Precondition failed: stock_transfers.status must exist';
    END IF;

    -- Verify exact column types for stock transfer lines
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'stock_transfer_lines'
          AND column_name = 'received_quantity' AND data_type = 'integer'
    ) THEN
        RAISE EXCEPTION 'Precondition failed: stock_transfer_lines.received_quantity must be integer';
    END IF;

    -- Verify exact helper function signatures and return types
    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'check_caller_location_access'
          AND oidvectortypes(p.proargtypes) = 'uuid, uuid'
          AND pg_get_function_result(p.oid) = 'boolean'
    ) THEN
        RAISE EXCEPTION 'Precondition failed: public.check_caller_location_access(uuid, uuid) -> boolean does not exist';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'require_location_access'
          AND oidvectortypes(p.proargtypes) = 'uuid, uuid'
          AND pg_get_function_result(p.oid) = 'void'
    ) THEN
        RAISE EXCEPTION 'Precondition failed: public.require_location_access(uuid, uuid) -> void does not exist';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'is_business_owner'
          AND oidvectortypes(p.proargtypes) = 'uuid'
          AND pg_get_function_result(p.oid) = 'boolean'
    ) THEN
        RAISE EXCEPTION 'Precondition failed: public.is_business_owner(uuid) -> boolean does not exist';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public' AND p.proname = 'has_business_permission'
          AND oidvectortypes(p.proargtypes) = 'uuid, text'
          AND pg_get_function_result(p.oid) = 'boolean'
    ) THEN
        RAISE EXCEPTION 'Precondition failed: public.has_business_permission(uuid, text) -> boolean does not exist';
    END IF;
END $$;

-- Drop any older/unprotected overloads to prevent contract bypass
DROP FUNCTION IF EXISTS public.recover_resolved_transfer_stock(UUID, UUID, INT, TEXT);

-- ============================================================================
-- 2. DISCREPANCY & RECOVERY TRACKING SCHEMA ENHANCEMENTS
-- ============================================================================
ALTER TABLE public.stock_transfers ADD COLUMN IF NOT EXISTS has_discrepancy BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE public.stock_transfers ADD COLUMN IF NOT EXISTS discrepancy_summary TEXT;
ALTER TABLE public.stock_transfers ADD COLUMN IF NOT EXISTS discrepancy_resolved BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE public.stock_transfers ADD COLUMN IF NOT EXISTS discrepancy_resolved_at TIMESTAMPTZ;
ALTER TABLE public.stock_transfers ADD COLUMN IF NOT EXISTS discrepancy_resolved_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.stock_transfers ADD COLUMN IF NOT EXISTS discrepancy_resolution_notes TEXT;

ALTER TABLE public.stock_transfer_lines ADD COLUMN IF NOT EXISTS recovered_quantity INT NOT NULL DEFAULT 0;

CREATE TABLE IF NOT EXISTS public.stock_transfer_recoveries (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    request_id UUID NOT NULL UNIQUE,
    business_id UUID NOT NULL REFERENCES public.businesses(id) ON DELETE CASCADE,
    transfer_id UUID NOT NULL REFERENCES public.stock_transfers(id) ON DELETE CASCADE,
    line_id UUID NOT NULL REFERENCES public.stock_transfer_lines(id) ON DELETE CASCADE,
    quantity INT NOT NULL CHECK (quantity > 0),
    recovery_notes TEXT,
    recovered_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    recovered_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp()
);

-- Protect public.stock_transfer_recoveries against direct client manipulation
ALTER TABLE public.stock_transfer_recoveries ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.stock_transfer_recoveries FROM PUBLIC, anon;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLE public.stock_transfer_recoveries FROM authenticated;
GRANT SELECT ON TABLE public.stock_transfer_recoveries TO authenticated;
GRANT ALL ON TABLE public.stock_transfer_recoveries TO service_role;

DROP POLICY IF EXISTS stock_transfer_recoveries_select ON public.stock_transfer_recoveries;
CREATE POLICY stock_transfer_recoveries_select ON public.stock_transfer_recoveries
    FOR SELECT
    TO authenticated
    USING (
        (public.is_business_owner(business_id) OR
         public.has_business_permission(business_id, 'transfers.manage')) IS TRUE
    );

-- ============================================================================
-- 3. RECEIVE STOCK TRANSFER (CUMULATIVE RECEIPT CONTRACT)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.receive_stock_transfer(
    p_transfer_id UUID,
    p_lines JSONB DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $function$
DECLARE
    v_user_id UUID;
    v_transfer RECORD;
    v_line RECORD;
    v_elem JSONB;
    v_line_id UUID;
    v_target_qty INT;
    v_existing_rcv INT;
    v_line_shipped INT;
    v_delta INT;
    v_total_delta INT := 0;
    v_processed_line_ids UUID[] := '{}';
    v_all_fully_received BOOLEAN := true;
    v_has_shortage BOOLEAN := false;
    v_total_shipped INT := 0;
    v_total_received INT := 0;
    v_discrepancy_desc TEXT := '';
BEGIN
    -- 1. Explicit authentication check
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Not authenticated'
            USING ERRCODE = '42501';
    END IF;

    -- 2. Lock and fetch transfer
    SELECT * INTO v_transfer
    FROM public.stock_transfers
    WHERE id = p_transfer_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Transfer % not found', p_transfer_id
            USING ERRCODE = 'P0002';
    END IF;

    -- 3. Fail-closed authorization checks: tenant permission and destination location access
    IF (public.is_business_owner(v_transfer.business_id) OR
        public.has_business_permission(v_transfer.business_id, 'transfers.manage')) IS NOT TRUE THEN
        RAISE EXCEPTION 'User does not have permission to manage transfers'
            USING ERRCODE = '42501';
    END IF;

    IF public.check_caller_location_access(v_transfer.business_id, v_transfer.destination_location_id) IS NOT TRUE THEN
        RAISE EXCEPTION 'Location access denied for destination location %', v_transfer.destination_location_id
            USING ERRCODE = '42501';
    END IF;

    -- 4. Status checks and terminal loss rules
    IF v_transfer.status = 'cancelled' THEN
        RAISE EXCEPTION 'Cannot receive a cancelled transfer'
            USING ERRCODE = 'P0001';
    END IF;

    IF v_transfer.status IN ('draft', 'pending') THEN
        RAISE EXCEPTION 'Transfer must be shipped (in_transit) before it can be received'
            USING ERRCODE = 'P0001';
    END IF;

    -- Terminal Loss Rule: A resolved loss cannot subsequently be credited by ordinary receipt
    IF v_transfer.discrepancy_resolved THEN
        IF p_lines IS NULL THEN
            RETURN jsonb_build_object(
                'id', v_transfer.id,
                'status', v_transfer.status,
                'discrepancy_resolved', true,
                'idempotent_replay', true,
                'received_lines', 0,
                'message', 'Transfer closed with resolved discrepancy'
            );
        END IF;
    END IF;

    IF v_transfer.status = 'received' AND NOT v_transfer.has_discrepancy THEN
        IF p_lines IS NULL THEN
            RETURN jsonb_build_object(
                'id', v_transfer.id,
                'status', 'received',
                'idempotent_replay', true,
                'received_lines', 0,
                'message', 'Transfer already fully received'
            );
        END IF;
    END IF;

    -- 5. Payload Validation
    IF p_lines IS NOT NULL THEN
        IF jsonb_typeof(p_lines) <> 'array' THEN
            RAISE EXCEPTION 'p_lines must be a JSON array of line receipts'
                USING ERRCODE = '22023';
        END IF;

        FOR v_elem IN SELECT * FROM jsonb_array_elements(p_lines) LOOP
            IF v_elem->>'line_id' IS NULL OR trim(v_elem->>'line_id') = '' THEN
                RAISE EXCEPTION 'Each receipt element must contain a valid line_id'
                    USING ERRCODE = '22023';
            END IF;

            BEGIN
                v_line_id := (v_elem->>'line_id')::uuid;
            EXCEPTION WHEN OTHERS THEN
                RAISE EXCEPTION 'Invalid UUID format for line_id: %', v_elem->>'line_id'
                    USING ERRCODE = '22023';
            END;

            IF v_line_id = ANY(v_processed_line_ids) THEN
                RAISE EXCEPTION 'Duplicate line_id in receipt payload: %', v_line_id
                    USING ERRCODE = '22023';
            END IF;
            v_processed_line_ids := array_append(v_processed_line_ids, v_line_id);

            IF v_elem->'received_quantity' IS NULL OR jsonb_typeof(v_elem->'received_quantity') <> 'number' THEN
                RAISE EXCEPTION 'Missing or invalid received_quantity for line %', v_line_id
                    USING ERRCODE = '22023';
            END IF;

            IF ((v_elem->>'received_quantity')::numeric % 1) <> 0 THEN
                RAISE EXCEPTION 'received_quantity must be an integer for line %', v_line_id
                    USING ERRCODE = '22023';
            END IF;

            v_target_qty := (v_elem->>'received_quantity')::int;
            IF v_target_qty < 0 THEN
                RAISE EXCEPTION 'received_quantity cannot be negative for line %: %', v_line_id, v_target_qty
                    USING ERRCODE = '22023';
            END IF;

            SELECT * INTO v_line
            FROM public.stock_transfer_lines
            WHERE id = v_line_id AND transfer_id = p_transfer_id AND business_id = v_transfer.business_id;

            IF NOT FOUND THEN
                RAISE EXCEPTION 'Line % does not belong to transfer %', v_line_id, p_transfer_id
                    USING ERRCODE = '23503';
            END IF;

            IF v_target_qty < v_line.received_quantity THEN
                RAISE EXCEPTION 'Cumulative received quantity cannot decrease for line % (existing: %, requested: %)',
                    v_line_id, v_line.received_quantity, v_target_qty
                    USING ERRCODE = '22023';
            END IF;

            IF v_target_qty > v_line.quantity THEN
                RAISE EXCEPTION 'Received quantity cannot exceed shipped quantity for line % (shipped: %, requested: %)',
                    v_line_id, v_line.quantity, v_target_qty
                    USING ERRCODE = '22023';
            END IF;

            -- Terminal loss check: cannot credit additional units if discrepancy was resolved
            IF v_transfer.discrepancy_resolved AND v_target_qty > v_line.received_quantity THEN
                RAISE EXCEPTION 'Cannot receive additional stock on a transfer with resolved discrepancy. Use recover_resolved_transfer_stock for audited recovery of found units'
                    USING ERRCODE = 'P0001';
            END IF;
        END LOOP;
    END IF;

    -- 6. Execute Receipts & Inventory Balance Credits
    FOR v_line IN
        SELECT *
        FROM public.stock_transfer_lines
        WHERE transfer_id = p_transfer_id
        ORDER BY variant_id, id
        FOR UPDATE
    LOOP
        v_existing_rcv := v_line.received_quantity;
        v_line_shipped := v_line.quantity;

        IF p_lines IS NULL THEN
            -- Explicit operator action: Receive all remaining unreceived units
            IF v_transfer.discrepancy_resolved THEN
                v_target_qty := v_existing_rcv;
            ELSE
                v_target_qty := v_line_shipped;
            END IF;
        ELSE
            IF v_line.id = ANY(v_processed_line_ids) THEN
                SELECT (elem->>'received_quantity')::int INTO v_target_qty
                FROM jsonb_array_elements(p_lines) elem
                WHERE (elem->>'line_id')::uuid = v_line.id;
            ELSE
                v_target_qty := v_existing_rcv;
            END IF;
        END IF;

        v_delta := v_target_qty - v_existing_rcv;

        IF v_delta > 0 THEN
            v_total_delta := v_total_delta + v_delta;

            UPDATE public.stock_transfer_lines
            SET received_quantity = v_target_qty,
                updated_at = clock_timestamp()
            WHERE id = v_line.id;

            IF v_line.variant_id IS NOT NULL THEN
                INSERT INTO public.inventory_balances (
                    business_id,
                    location_id,
                    variant_id,
                    available_qty,
                    committed_qty,
                    damaged_qty,
                    updated_at
                ) VALUES (
                    v_transfer.business_id,
                    v_transfer.destination_location_id,
                    v_line.variant_id,
                    v_delta,
                    0,
                    0,
                    clock_timestamp()
                )
                ON CONFLICT (business_id, location_id, variant_id)
                DO UPDATE SET
                    available_qty = public.inventory_balances.available_qty + EXCLUDED.available_qty,
                    updated_at = clock_timestamp();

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
                    v_transfer.business_id,
                    v_transfer.destination_location_id,
                    v_line.variant_id,
                    'transfer_in',
                    v_delta,
                    v_delta,
                    0,
                    0,
                    'stock_transfer',
                    v_transfer.id,
                    'transfer',
                    v_user_id,
                    clock_timestamp(),
                    jsonb_build_object(
                        'source_location_id', v_transfer.source_location_id,
                        'destination_location_id', v_transfer.destination_location_id,
                        'transfer_number', v_transfer.transfer_number,
                        'line_id', v_line.id
                    )
                );
            END IF;
        END IF;

        IF v_target_qty < v_line_shipped THEN
            v_all_fully_received := false;
            v_has_shortage := true;
        END IF;

        v_total_shipped := v_total_shipped + v_line_shipped;
        v_total_received := v_total_received + v_target_qty;
    END LOOP;

    -- 7. Update Transfer Header Status
    IF v_all_fully_received THEN
        UPDATE public.stock_transfers
        SET status = 'received',
            has_discrepancy = false,
            updated_at = clock_timestamp()
        WHERE id = p_transfer_id;
    ELSIF v_transfer.discrepancy_resolved THEN
        -- Preserve received status if discrepancy is already resolved
        NULL;
    ELSE
        v_discrepancy_desc := format('Partial receipt: %s of %s units received (%s outstanding in transit)',
            v_total_received, v_total_shipped, v_total_shipped - v_total_received);

        UPDATE public.stock_transfers
        SET status = 'in_transit',
            has_discrepancy = true,
            discrepancy_summary = v_discrepancy_desc,
            updated_at = clock_timestamp()
        WHERE id = p_transfer_id;
    END IF;

    -- 8. Return Truthful Replay / Update Response
    IF v_total_delta = 0 THEN
        RETURN jsonb_build_object(
            'id', v_transfer.id,
            'status', CASE WHEN v_all_fully_received OR v_transfer.discrepancy_resolved THEN 'received' ELSE 'in_transit' END,
            'idempotent_replay', true,
            'received_lines', 0,
            'discrepancy_resolved', v_transfer.discrepancy_resolved,
            'message', 'No new units received (idempotent replay)'
        );
    END IF;

    RETURN jsonb_build_object(
        'id', v_transfer.id,
        'status', CASE WHEN v_all_fully_received THEN 'received' ELSE 'in_transit' END,
        'idempotent_replay', false,
        'units_credited', v_total_delta,
        'total_shipped', v_total_shipped,
        'total_received', v_total_received,
        'has_discrepancy', v_has_shortage,
        'message', CASE WHEN v_all_fully_received THEN 'Transfer fully received' ELSE 'Transfer partially received; outstanding units remain in transit' END
    );
END;
$function$;

ALTER FUNCTION public.receive_stock_transfer(UUID, JSONB) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.receive_stock_transfer(UUID, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.receive_stock_transfer(UUID, JSONB) TO authenticated, service_role;

-- ============================================================================
-- 4. CANCEL STOCK TRANSFER (FAIL-CLOSED, REJECT IN-TRANSIT CANCELLATION)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.cancel_stock_transfer(
    p_transfer_id UUID,
    p_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $function$
DECLARE
    v_user_id UUID;
    v_transfer RECORD;
BEGIN
    -- 1. Explicit authentication check
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Not authenticated'
            USING ERRCODE = '42501';
    END IF;

    -- 2. Lock and fetch transfer
    SELECT * INTO v_transfer
    FROM public.stock_transfers
    WHERE id = p_transfer_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Transfer % not found', p_transfer_id
            USING ERRCODE = 'P0002';
    END IF;

    -- 3. Fail-closed authorization checks: tenant permission and source location access
    IF (public.is_business_owner(v_transfer.business_id) OR
        public.has_business_permission(v_transfer.business_id, 'transfers.manage')) IS NOT TRUE THEN
        RAISE EXCEPTION 'User does not have permission to manage transfers'
            USING ERRCODE = '42501';
    END IF;

    IF public.check_caller_location_access(v_transfer.business_id, v_transfer.source_location_id) IS NOT TRUE THEN
        RAISE EXCEPTION 'Location access denied for source location %', v_transfer.source_location_id
            USING ERRCODE = '42501';
    END IF;

    -- 4. Status checks and idempotent replay
    IF v_transfer.status = 'cancelled' THEN
        RETURN jsonb_build_object(
            'id', v_transfer.id,
            'status', 'cancelled',
            'idempotent_replay', true,
            'message', 'Transfer already cancelled'
        );
    END IF;

    IF v_transfer.status = 'received' THEN
        RAISE EXCEPTION 'Cannot cancel a fully received transfer'
            USING ERRCODE = 'P0001';
    END IF;

    -- 5. Bounded Rule: Generic cancellation must not restore in-transit stock without verified physical return.
    -- Until that verified physical return workflow exists, reject in-transit cancellation.
    IF v_transfer.status = 'in_transit' THEN
        RAISE EXCEPTION 'Cannot cancel an in-transit transfer without a verified physical return workflow'
            USING ERRCODE = 'P0001';
    END IF;

    -- 6. Safe Draft Cancellation (draft / pending)
    IF v_transfer.status NOT IN ('draft', 'pending') THEN
        RAISE EXCEPTION 'Cannot cancel transfer with status: %', v_transfer.status
            USING ERRCODE = 'P0001';
    END IF;

    -- Update draft transfer record to cancelled
    UPDATE public.stock_transfers
    SET status = 'cancelled',
        notes = CASE
            WHEN p_reason IS NOT NULL AND trim(p_reason) <> ''
            THEN coalesce(notes || ' | Cancellation reason: ', 'Cancellation reason: ') || trim(p_reason)
            ELSE notes
        END,
        updated_at = clock_timestamp()
    WHERE id = p_transfer_id;

    RETURN jsonb_build_object(
        'id', v_transfer.id,
        'status', 'cancelled',
        'idempotent_replay', false,
        'units_restored_to_source', 0,
        'message', 'Draft transfer cancelled successfully'
    );
END;
$function$;

ALTER FUNCTION public.cancel_stock_transfer(UUID, TEXT) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.cancel_stock_transfer(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_stock_transfer(UUID, TEXT) TO authenticated, service_role;

-- ============================================================================
-- 5. RESOLVE TRANSFER DISCREPANCY (FAIL-CLOSED LOCATION & PERMISSION GUARDS)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.resolve_transfer_discrepancy(
    p_transfer_id UUID,
    p_resolution_notes TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $function$
DECLARE
    v_user_id UUID;
    v_transfer RECORD;
BEGIN
    -- 1. Explicit authentication check
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Not authenticated'
            USING ERRCODE = '42501';
    END IF;

    -- 2. Require meaningful resolution notes
    IF p_resolution_notes IS NULL OR trim(p_resolution_notes) = '' THEN
        RAISE EXCEPTION 'Resolution notes are required to resolve a discrepancy'
            USING ERRCODE = '22023';
    END IF;

    -- 3. Lock and fetch transfer
    SELECT * INTO v_transfer
    FROM public.stock_transfers
    WHERE id = p_transfer_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Transfer % not found', p_transfer_id
            USING ERRCODE = 'P0002';
    END IF;

    -- 4. Fail-closed authorization checks (tenant and combined location predicate)
    IF (public.is_business_owner(v_transfer.business_id) OR
        public.has_business_permission(v_transfer.business_id, 'transfers.manage')) IS NOT TRUE THEN
        RAISE EXCEPTION 'User does not have permission to manage transfers'
            USING ERRCODE = '42501';
    END IF;

    IF (public.check_caller_location_access(v_transfer.business_id, v_transfer.destination_location_id) OR
        public.check_caller_location_access(v_transfer.business_id, v_transfer.source_location_id)) IS NOT TRUE THEN
        RAISE EXCEPTION 'Location access denied for transfer locations'
            USING ERRCODE = '42501';
    END IF;

    -- 5. Validate status and retry safety
    IF v_transfer.discrepancy_resolved THEN
        RETURN jsonb_build_object(
            'id', v_transfer.id,
            'status', v_transfer.status,
            'discrepancy_resolved', true,
            'idempotent_replay', true,
            'message', 'Transfer discrepancy is already resolved'
        );
    END IF;

    IF v_transfer.status <> 'in_transit' THEN
        RAISE EXCEPTION 'Discrepancy can only be resolved for an in_transit transfer (current status: %)', v_transfer.status
            USING ERRCODE = 'P0001';
    END IF;

    IF NOT v_transfer.has_discrepancy THEN
        RAISE EXCEPTION 'Transfer does not have an active discrepancy'
            USING ERRCODE = 'P0001';
    END IF;

    -- 6. Formalize transit loss without duplicate deduction
    UPDATE public.stock_transfers
    SET status = 'received',
        discrepancy_resolved = true,
        discrepancy_resolved_at = clock_timestamp(),
        discrepancy_resolved_by = v_user_id,
        discrepancy_resolution_notes = trim(p_resolution_notes),
        updated_at = clock_timestamp()
    WHERE id = p_transfer_id;

    RETURN jsonb_build_object(
        'id', v_transfer.id,
        'status', 'received',
        'discrepancy_resolved', true,
        'idempotent_replay', false,
        'message', 'Transfer discrepancy resolved and transfer closed without duplicate stock deduction'
    );
END;
$function$;

ALTER FUNCTION public.resolve_transfer_discrepancy(UUID, TEXT) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.resolve_transfer_discrepancy(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.resolve_transfer_discrepancy(UUID, TEXT) TO authenticated, service_role;

-- ============================================================================
-- 6. AUDITED RECOVERY OF RESOLVED DISCREPANCY STOCK (MANDATORY REQUEST UUID)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.recover_resolved_transfer_stock(
    p_transfer_id UUID,
    p_line_id UUID,
    p_quantity INT,
    p_recovery_notes TEXT,
    p_request_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $function$
DECLARE
    v_user_id UUID;
    v_transfer RECORD;
    v_line RECORD;
    v_existing_recovery RECORD;
    v_outstanding INT;
    v_all_accounted BOOLEAN;
BEGIN
    -- 1. Explicit authentication check
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Not authenticated'
            USING ERRCODE = '42501';
    END IF;

    -- 2. Input validation: mandatory non-null request identity and positive quantity
    IF p_request_id IS NULL THEN
        RAISE EXCEPTION 'p_request_id is mandatory for audited stock recovery'
            USING ERRCODE = '22023';
    END IF;

    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Recovery quantity must be greater than zero'
            USING ERRCODE = '22023';
    END IF;

    IF p_recovery_notes IS NULL OR trim(p_recovery_notes) = '' THEN
        RAISE EXCEPTION 'Recovery notes are mandatory for audited recovery of resolved loss'
            USING ERRCODE = '22023';
    END IF;

    -- 3. Lock transfer & fail-closed authorization FIRST (before stored replay check)
    SELECT * INTO v_transfer
    FROM public.stock_transfers
    WHERE id = p_transfer_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Transfer % not found', p_transfer_id
            USING ERRCODE = 'P0002';
    END IF;

    IF (public.is_business_owner(v_transfer.business_id) OR
        public.has_business_permission(v_transfer.business_id, 'transfers.manage')) IS NOT TRUE THEN
        RAISE EXCEPTION 'User does not have permission to manage transfers'
            USING ERRCODE = '42501';
    END IF;

    IF public.check_caller_location_access(v_transfer.business_id, v_transfer.destination_location_id) IS NOT TRUE THEN
        RAISE EXCEPTION 'Location access denied for destination location %', v_transfer.destination_location_id
            USING ERRCODE = '42501';
    END IF;

    IF NOT v_transfer.discrepancy_resolved THEN
        RAISE EXCEPTION 'Cannot use recovery routine on a transfer without resolved discrepancy'
            USING ERRCODE = 'P0001';
    END IF;

    -- 4. Authorized Stored Replay Check: Idempotent replay vs Conflicting retry
    SELECT * INTO v_existing_recovery
    FROM public.stock_transfer_recoveries
    WHERE request_id = p_request_id;

    IF FOUND THEN
        -- Check payload consistency
        IF v_existing_recovery.transfer_id = p_transfer_id AND
           v_existing_recovery.line_id = p_line_id AND
           v_existing_recovery.quantity = p_quantity THEN
            -- Identical retry: credit zero, return idempotent replay
            RETURN jsonb_build_object(
                'id', p_transfer_id,
                'line_id', p_line_id,
                'request_id', p_request_id,
                'recovered_quantity', 0,
                'idempotent_replay', true,
                'message', 'Audited recovery already processed with identical request_id'
            );
        ELSE
            -- Conflicting retry: fail-closed with 22023
            RAISE EXCEPTION 'Request ID % already used with conflicting recovery payload (existing: line %, qty %; requested: line %, qty %)',
                p_request_id,
                v_existing_recovery.line_id, v_existing_recovery.quantity,
                p_line_id, p_quantity
                USING ERRCODE = '22023';
        END IF;
    END IF;

    -- 5. Lock line item
    SELECT * INTO v_line
    FROM public.stock_transfer_lines
    WHERE id = p_line_id AND transfer_id = p_transfer_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Line % does not belong to transfer %', p_line_id, p_transfer_id
            USING ERRCODE = '23503';
    END IF;

    -- Outstanding lost quantity is shipped minus received minus already recovered
    v_outstanding := v_line.quantity - (v_line.received_quantity + v_line.recovered_quantity);
    IF p_quantity > v_outstanding THEN
        RAISE EXCEPTION 'Recovery quantity (%) exceeds outstanding lost quantity (%) for line %',
            p_quantity, v_outstanding, p_line_id
            USING ERRCODE = '22023';
    END IF;

    -- 6. Credit recovered physical stock to destination inventory balance
    UPDATE public.stock_transfer_lines
    SET recovered_quantity = recovered_quantity + p_quantity,
        updated_at = clock_timestamp()
    WHERE id = p_line_id;

    IF v_line.variant_id IS NOT NULL THEN
        INSERT INTO public.inventory_balances (
            business_id,
            location_id,
            variant_id,
            available_qty,
            committed_qty,
            damaged_qty,
            updated_at
        ) VALUES (
            v_transfer.business_id,
            v_transfer.destination_location_id,
            v_line.variant_id,
            p_quantity,
            0,
            0,
            clock_timestamp()
        )
        ON CONFLICT (business_id, location_id, variant_id)
        DO UPDATE SET
            available_qty = public.inventory_balances.available_qty + EXCLUDED.available_qty,
            updated_at = clock_timestamp();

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
            v_transfer.business_id,
            v_transfer.destination_location_id,
            v_line.variant_id,
            'transfer_in',
            p_quantity,
            p_quantity,
            0,
            0,
            'stock_transfer',
            v_transfer.id,
            'transfer',
            v_user_id,
            clock_timestamp(),
            jsonb_build_object(
                'recovery_reason', 'found_transit_recovery',
                'line_id', p_line_id,
                'request_id', p_request_id,
                'recovery_notes', trim(p_recovery_notes)
            )
        );
    END IF;

    -- 7. Persist request record for retry safety
    INSERT INTO public.stock_transfer_recoveries (
        request_id,
        business_id,
        transfer_id,
        line_id,
        quantity,
        recovery_notes,
        recovered_by,
        recovered_at
    ) VALUES (
        p_request_id,
        v_transfer.business_id,
        p_transfer_id,
        p_line_id,
        p_quantity,
        trim(p_recovery_notes),
        v_user_id,
        clock_timestamp()
    );

    -- 8. Check if all lines are now accounted for
    SELECT coalesce(bool_and((received_quantity + recovered_quantity) = quantity), false) INTO v_all_accounted
    FROM public.stock_transfer_lines
    WHERE transfer_id = p_transfer_id;

    IF v_all_accounted THEN
        UPDATE public.stock_transfers
        SET has_discrepancy = false,
            discrepancy_summary = 'All units recovered after initial discrepancy resolution',
            updated_at = clock_timestamp()
        WHERE id = p_transfer_id;
    END IF;

    RETURN jsonb_build_object(
        'id', v_transfer.id,
        'line_id', p_line_id,
        'request_id', p_request_id,
        'recovered_quantity', p_quantity,
        'new_total_accounted', v_line.received_quantity + v_line.recovered_quantity + p_quantity,
        'all_accounted', v_all_accounted,
        'idempotent_replay', false,
        'message', 'Resolved stock recovered and credited to destination with audit trail'
    );
END;
$function$;

ALTER FUNCTION public.recover_resolved_transfer_stock(UUID, UUID, INT, TEXT, UUID) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.recover_resolved_transfer_stock(UUID, UUID, INT, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.recover_resolved_transfer_stock(UUID, UUID, INT, TEXT, UUID) TO authenticated, service_role;
