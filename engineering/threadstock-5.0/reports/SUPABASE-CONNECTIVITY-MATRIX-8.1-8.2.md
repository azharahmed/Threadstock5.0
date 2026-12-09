# ThreadStock 5.0 — Verified Supabase Connectivity & All-Tables Matrix (Sections 8.1 & 8.2)

**Verified:** 2026-12-09  
**Hosted Supabase Project:** `Threadstock5.0` (`ahxyembxddwdtvvkdjeh`, `ap-south-1`, PostgreSQL 17.11)  
**Migrations Synced:** `74/74` (`001` through `090`)

---

## 1. High-Level Connectivity Summary (Section 8.1 — Post-Remediation)

| Resource Type | In Migrations (`supabase/migrations/`) | Used by Flutter `lib/` | Verified Health Status |
| :--- | :---: | :---: | :--- |
| **Public Tables** | **57** (56 baseline + `edge_function_rate_limits` in `088`; legacy unused `stock_transfer_items` dropped in Migration `089` after verifying 0 rows) | **38** direct `.from()` + **5** embedded joins + **14** RPC-only / dormant | **0 missing tables** called by app; **57/57 exact match** between migrations and hosted DB; **100% RLS enabled** (`57/57`); **0 unbounded `.select()` queries** across all 38 app-queried tables. |
| **Database Views** | **2** (`sale_reporting_events`, `sale_reporting_transactions`) | **0** direct `.from()` calls in `lib/`; accessed exclusively via reporting RPCs | Properly restricted behind RPCs (live anon GET returns `401 / 42501 permission denied`). |
| **PostgreSQL RPCs** | **133** functions | **42** app-called RPCs (direct `.rpc()` / `callRpc()` + transfer/team helpers) | **42/42 verified in migrations & LIVE on hosted DB** with strict anonymous rejection (`HTTP 401 / 42501`, `0` HTTP `200`, `0` HTTP `5xx`), including `get_user_sessions`, `revoke_user_session`, `get_location_inventory_totals`, `get_inventory_product_aggregates`, `get_stock_ageing_ledger_anchors`, and `check_and_increment_edge_rate_limit`. |
| **Storage Buckets** | **1** (`product-media`, `public = false`, `10 MB` limit, `image/jpeg`, `image/png`, `image/webp`) | **1** (`product-media` via `SignedMediaUrlService` + `ProductMediaRepository`) | **Private & hardened** (Migrations `086` & `088`); UUID v4 tenant-prefixed paths + short-lived signed URLs + cache cleared on sign-out. |
| **Edge Functions** | **2** local (`places-search`, `tax-monitor`) | **1** (`places-search` via `GooglePlacesService`) | `places-search` **v7 ACTIVE** on hosted DB (strict CORS allowlist, 6.5s `AbortController`, PostgreSQL-backed rate limiting); `tax-monitor` hardened locally and **NOT deployed** (`404`). |
| **Realtime Publication** | `inventory_balances`, `sales`, `stock_transfers` (`REPLICA IDENTITY FULL`, Migration `085`) | **3** `.onPostgresChanges()` listeners in `RealtimeSyncService` | **Connected**; tenant-filtered (`business_id=eq.<id>`), 350ms coalescing debounce, 30s fallback poll suppressed when connected; 2-PC dual-client harness in [verify_hosted_realtime_sync.dart](file:///D:/Threadstock5.0/tool/verify_hosted_realtime_sync.dart). |

---

## 2. Section 8.2 Open Table Notes — Resolution Ledger

- **`automation_rules`, `automation_runs`, `automation_run_steps`:** All queries bounded (`.limit(200)`) in [automation_repository.dart](file:///D:/Threadstock5.0/lib/features/automations/data/automation_repository.dart).
- **`businesses`, `memberships`, `team_members`, `onboarding_sessions`, `business_commerce_profiles`:** All lookups bounded in [current_business_service.dart](file:///D:/Threadstock5.0/lib/core/business/current_business_service.dart) and [onboarding_completion_evaluator.dart](file:///D:/Threadstock5.0/lib/features/onboarding/domain/onboarding_completion_evaluator.dart).
- **`categories`, `locations`, `brands`, `collections`, `product_attribute_definitions`, `variant_option_values`:** All queries bounded in their repositories and [dashboard_repository.dart](file:///D:/Threadstock5.0/lib/features/overview/data/dashboard_repository.dart).
- **`customers`, `product_variants`, `products`:** PostgREST `S3` filter sanitization (`PostgrestFilterSanitizer`), explicit `business_id` tenant scoping (including `findVariantBySkuOrBarcode`), and full pagination/bounding applied.
- **`integration_connections`, `integration_sync_checkpoints`:** Dormant schema retained cleanly; all fake/fabricated Shopify & Sync Queue Settings mockups were removed and replaced with honest read-only states in Section 4.2.
- **`inventory_balances`, `sales`, `stock_transfers`:** Bounded/paginated + added to `supabase_realtime` (`REPLICA IDENTITY FULL`, Migration `085`).
- **`product_attribute_values`:** Verified created in Migration `027` and RLS-hardened in Migration `080`; not yet written by `save_or_publish_product` (reserved for Phase 2 structured product attributes).
- **`purchase_orders`, `purchase_order_receipts`, `stock_count_lines`, `stock_transfer_recoveries`:** Migration `080` PO location hardening applied live on hosted PG 17.11; all table selects bounded.
- **`tax_rule_audit_events`, `tax_rule_review_queue`, `tax_rule_versions`, `tax_source_documents`, `tax_source_registry`:** RLS enabled with zero permissive client policies (default-deny to `anon` and `authenticated`; `service_role` only).
- **Legacy Extra Table Removed (`public.stock_transfer_items`):** Verified `0` references in `lib/` and `supabase/migrations/` and `0` rows on hosted `Threadstock5.0`, then dropped cleanly via guarded Migration `089` (`DROP TABLE public.stock_transfer_items RESTRICT` with row-count guard). Hosted DB now matches migrations **`57/57`**.

---

## 3. Section 8.3 RPC Connectivity Audit — 42/42 Verified Live

- **Previously Missing Session RPCs Now Deployed (Migration `086`):**
  - `public.get_user_sessions()` — `SECURITY DEFINER`, `SET search_path = pg_catalog, public`, revoked from `PUBLIC, anon`, granted to `authenticated`, returns exact 8 columns consumed by `UserSession.fromMap` (`id`, `user_id`, `created_at`, `updated_at`, `refreshed_at`, `not_after`, `user_agent`, `ip`).
  - `public.revoke_user_session(session_id uuid)` — `SECURITY DEFINER`, `SET search_path = pg_catalog, public`, revoked from `PUBLIC, anon`, granted to `authenticated`, verifies ownership against `auth.uid()`, revokes `auth.refresh_tokens`, and expires `auth.sessions.not_after` without deleting auth rows.
- **Complete Live Hosted Probe (`https://ahxyembxddwdtvvkdjeh.supabase.co`):**
  - All **`42/42`** distinct app-called RPCs (the 35 previously connected + `get_user_sessions`, `revoke_user_session`, `get_location_inventory_totals`, `get_inventory_product_aggregates`, `get_stock_ageing_ledger_anchors`, plus indirect transfer/team RPCs) are confirmed registered in PostgREST's live schema cache with matching parameter names and strict anonymous rejection (**HTTP `401` / `42501 permission denied`**, `0` HTTP `200`, `0` HTTP `5xx`).
  - End-to-end client-to-RPC wire tests verified in [core_supabase_connectivity_8_1_8_2_test.dart](file:///D:/Threadstock5.0/test/core_supabase_connectivity_8_1_8_2_test.dart) and [core_signed_media_and_sessions_test.dart](file:///D:/Threadstock5.0/test/core_signed_media_and_sessions_test.dart).

