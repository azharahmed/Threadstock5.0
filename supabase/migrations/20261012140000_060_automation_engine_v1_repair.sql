-- =============================================================================
-- Migration 060 — Superseded No-Op Compatibility Marker
-- =============================================================================
-- Original file: 20261012140000_060_automation_engine_v1_repair.sql
-- Original SHA-256: 393eec0578be51e7cdf71a51fdf4e49454b4b56c73da95515fd4021e539e9616
-- Archived byte-for-byte at:
--   supabase/legacy_migrations/superseded_do_not_merge/20261012140000_060_automation_engine_v1_repair.sql
--
-- Superseded by:
--   supabase/migrations/20261122003000_072_automation_engine_v1_reconciliation.sql
--   (SHA-256: abc758636c9d029432a9fb1764e8d23c34cfb1530040169cbd21987f1910b6ec)
--
-- Purpose:
--   1. Prevents the unsafe legacy 060 SQL from ever executing automatically on
--      fresh environments (db reset / db push / CI).
--   2. Retains version 20261012140000 in supabase/migrations/ so Supabase CLI
--      does not fail closed on existing databases (including local QA) where
--      version 20261012140000 is already truthfully recorded in
--      supabase_migrations.schema_migrations.
--   3. Executes as a strictly side-effect-free no-op (zero DDL/DML/grants).
-- =============================================================================
DO $$
BEGIN
    NULL;
END $$;
