-- Migration: 20261022140000_071_revoke_unintended_stock_count_privileges.sql
-- Description: Targeted revocation of write, DDL, and maintenance privileges on stock-count tables
--              from client roles (anon, PUBLIC, authenticated) while preserving authenticated SELECT,
--              RLS enforcement, and existing administrative access.
-- Rule: Stock count mutations must flow strictly through server-authoritative RPCs.

-- Revoke write, schema manipulation, and maintenance privileges from anon, PUBLIC, and authenticated
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER, MAINTAIN 
ON TABLE public.stock_counts 
FROM anon, PUBLIC, authenticated;

REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER, MAINTAIN 
ON TABLE public.stock_count_lines 
FROM anon, PUBLIC, authenticated;
