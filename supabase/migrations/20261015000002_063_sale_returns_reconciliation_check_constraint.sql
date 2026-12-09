-- ============================================================================
-- ThreadStock 5.0 — Migration 063: Sale Returns Reconciliation Constraint
-- ============================================================================
-- Description:
-- Adds a database CHECK constraint on public.sale_returns to enforce the
-- mathematical integrity invariant:
--   refund_total_minor = refund_subtotal_minor + refund_tax_minor
--
-- Rationale:
-- ThreadStock's financial domain model strictly defines total refund as the sum
-- of merchandise refund subtotal and tax refund. The schema contains no fee or
-- discount columns on sale_returns. Without this constraint, scripts or raw SQL
-- could insert unreconciled headers (e.g. 190000 + 100000 = 200000).
--
-- Safety & Migration Protocol:
-- - This file is a source-controlled migration proposal for architectural review.
-- - Must NOT be applied to databases containing historical unreconciled records
--   until a formal credit-adjustment / data migration is approved.
-- - Do NOT deploy or run on remote environments during Stage 4.
-- ============================================================================

DO $$
BEGIN
    -- 1. Ensure table exists
    IF EXISTS (
        SELECT 1 FROM information_schema.tables 
        WHERE table_schema = 'public' AND table_name = 'sale_returns'
    ) THEN
        -- 2. Add constraint if not already present
        IF NOT EXISTS (
            SELECT 1 FROM pg_constraint 
            WHERE conname = 'sale_returns_refund_components_reconcile_check'
        ) THEN
            ALTER TABLE public.sale_returns
            ADD CONSTRAINT sale_returns_refund_components_reconcile_check
            CHECK (refund_total_minor = refund_subtotal_minor + refund_tax_minor);
        END IF;
    END IF;
END $$;
