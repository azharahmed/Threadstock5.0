## Summary
<!-- Describe the requested business outcome and any scope boundaries. -->

## Linked Audit / Spec Reference
<!-- Issue, blueprint section, or security finding ID (e.g., SEC-6, P1). -->

## Delivery Protocol & Security Checklist
- [ ] `flutter analyze --no-pub --fatal-infos --fatal-warnings lib test integration_test tool` passes with **0 issues**.
- [ ] Hermetic unit/widget tests pass locally (`flutter test --no-pub --exclude-tags live_local_docker`).
- [ ] **Multi-tenant & location scoping:** Every query, mutation, and RPC explicitly scopes by `business_id` (and `location_id` where applicable); never relies solely on RLS.
- [ ] **Database & ledger integrity:** Inventory mutations flow exclusively through `inventory_ledger` RPCs; new SQL functions are `SECURITY DEFINER` with `SET search_path = pg_catalog, public`, revoked from `PUBLIC, anon`, and tested for idempotency/concurrency.
- [ ] **Financial precision:** Settled money totals use integer minor units (`MoneyMinor` / `numeric(15,2)`), never `double`.
- [ ] **Secrets & repo hygiene:** Zero service-role keys, zero runtime cache files under `config/`, zero raw `debugPrint()` in `lib/`, zero empty `catch (_) {}` blocks, zero dead buttons or fake UI.
- [ ] **Migration impact:** Documented below (or `N/A — no schema changes`).

## Verification Evidence
<!-- Paste exact analyze/test/SQL command output and manual verification notes. -->
