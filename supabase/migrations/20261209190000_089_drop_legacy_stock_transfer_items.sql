-- Migration 089: Safely remove legacy unused public.stock_transfer_items table
-- Replaced by canonical public.stock_transfer_lines (0 references in lib/ or migrations).
-- Safety guards:
--   1. Idempotent on clean replays (no-op if table does not exist).
--   2. Refuses to drop if any row is present (count(*) > 0).
--   3. Uses RESTRICT (no CASCADE) so any unexpected dependent object blocks the drop.

DO $$
DECLARE
  v_row_count bigint;
BEGIN
  IF to_regclass('public.stock_transfer_items') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM public.stock_transfer_items' INTO v_row_count;
    IF v_row_count > 0 THEN
      RAISE EXCEPTION 'Refusing to drop public.stock_transfer_items: found % unexpected rows.', v_row_count;
    END IF;
    DROP TABLE public.stock_transfer_items RESTRICT;
  END IF;
END
$$;
