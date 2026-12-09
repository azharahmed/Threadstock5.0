# ThreadStock – Fix Prompt for Test Run 20260930_202354

Source report: `test_reports/run_20260930_202354/report.html`
Result: 765 cases – 473 passed, 73 warnings, 21 failed, 198 skipped (most skips are caused by the blocked Transfers / Purchasing forms).
Already healthy: Import wizard 13/13, Attributes 7/7, Collections 8 pass, crawler 0 failures, backend rules DB 23/23.

---

## 0. PROMPT TO PASTE INTO ANTIGRAVITY

You are fixing real bugs in **ThreadStock** (Flutter Windows desktop + Supabase) at `D:\Threadstock5.0`.
An automated end-to-end run proved the bugs below. For each one you get: the error, why it happens, how it should work, the files to look at, and what to fix. **You make the final design decision**, but follow the guardrails.

### Guardrails (non-negotiable)
1. Do not break working features: Import wizard, Attributes, Collections, Brands, Catalog, Inventory, Sales (POS), Auth, Onboarding, Overview. Run `flutter analyze` and the unit tests before and after. Baseline: **502 passing / 70 failing**. You may reduce failures; you must never add any.
2. Backend changes only when a bug truly needs them. **Never edit an existing migration.** Add new numbered migrations only, UTF-8 **without BOM**, idempotent (`IF NOT EXISTS`, `CREATE OR REPLACE`), RLS enabled on every new table, permissions via `has_business_permission(uuid, text)`, and end each with an invariant `DO $$ ... $$` block that raises if the expected objects are missing.
3. Do not add fake success messages. A toast may only say "saved/created" after the database confirmed it. If a feature is not built, hide the control or show an honest "not available yet" state – never a fake success.
4. No developer/demo wording or controls visible to users.
5. Use the existing design system (colors, `GoogleFonts.inter`, spacing). No new packages unless unavoidable.
6. Do not change test files unless a test is demonstrably wrong; tell me if so.
7. Migrations `002` and `028` are missing from `supabase/migrations` (copies are in the user's `%TEMP%`). Do not recreate them from memory. Note that `028` is defective on a fresh DB (calls a 3-argument `has_business_permission`). Fix it as a **new** migration that supersedes it.

### Priority order
H-08 → H-01 → H-02 → H-04 → H-05 → H-03 → H-09 → H-10 → H-06 → H-07.

---

## H-01 Suppliers: "Add Supplier" does nothing, page opens on a random profile

**Error**
- Pressing **Add Supplier** shows only the toast "Add Supplier modal". No form opens (tests SUP-06, SUP-07).
- Clicking **Suppliers** in the sidebar opens a supplier *profile* instead of the partner directory, with a placeholder supplier name `'wfgwe'`.
- Blank-name "Add Partner" fails silently (no validation message).

**Why**
- `lib/features/suppliers/presentation/pages/suppliers_page.dart:222` – `onAddSupplier: () => _showFeedback('Add Supplier modal');` is a stub. The real dialog already exists in `partner_directory_view.dart`.
- `lib/app/shell/app_shell.dart` ~1003–1010 – the suppliers page is in directory mode only for two specific titles, otherwise profile mode; the literal `'wfgwe'` is passed as `supplierName`.

**Expected**
- Sidebar → Suppliers always lands on the directory list.
- **Add Supplier** opens the real form (name, contact, email, phone, terms…). Save writes to the database, list refreshes, success toast after confirmation.
- Empty name shows an inline "Name is required" message.

**Files**: `suppliers_page.dart`, `partner_directory_view.dart`, `app_shell.dart`, supplier repository.

**Fix**: wire `onAddSupplier` to the existing dialog; make directory the default mode; remove `'wfgwe'`; add blank-name validation.

**Verify**: SUP-01…SUP-09, LAY-*-Add Supplier dialog.
Note: SUP-08/SUP-09 (row "…" menu) need the next run's diagnostics; the row menu is not a plain `PopupMenuButton`. Confirm it opens Edit/Delete by hand.

---

## H-02 Duplicate names accepted (Suppliers, Collections)

**Error**: SUP-02 – two suppliers differing only in capitalization are both saved. COL-02 – the DB accepts duplicate collection names (warning).

**Why**: no case-insensitive unique constraint per business; UI does not check either.

**Expected**: second save is rejected with a readable message ("A supplier named X already exists"). Same for collections.

**Files**: supplier and collection repositories, add/edit dialogs, `supabase/migrations/` (new one).

**Fix**: new migration adding `CREATE UNIQUE INDEX IF NOT EXISTS ... ON suppliers (business_id, lower(btrim(name)))` and the same for collections. **Before creating the index, detect and handle existing duplicates** (the migration must not fail on real data – e.g. rename with a suffix or abort with a clear message). Map the unique-violation error (`23505`) to a friendly message in the repositories.

**Verify**: SUP-02, COL-02.

---

## H-04 Transfers page is mostly placeholder and the backend is missing

**Error**
- Header always says **"3 transfers active"** (`transfers_page.dart:380`), regardless of data.
- **Create Transfer** (`transfers_page.dart:~410`) only shows the toast "Create stock transfer workflow initialized." – no form.
- Empty state (`transfers_page.dart:~1187`) says "Add another location before creating an inter-location transfer" although 13 locations exist.
- In `new_stock_transfer_view.dart`: **Save Draft** shows a fake success toast; **Ship Transfer** is permanently disabled with developer wording.
- Database has no transfer tables deployed; migration `028` is missing from the folder and defective.

**Expected**
- Header shows the real count of in-flight transfers (0 when none).
- Create Transfer opens the New Transfer form: from-location, to-location (different), product lines with quantity ≤ available stock, notes.
- Save Draft persists a draft; Ship deducts stock at source (ledger entry), Receive adds stock at destination; all through RPCs with permission `transfers.manage`.
- Empty state only asks for another location when the business has fewer than 2 locations.

**Files**: `transfers_page.dart`, `new_stock_transfer_view.dart`, transfer repository (create if missing), `inventory_ledger_repository.dart`, new migration `03x_transfers.sql`.

**Fix**: create transfer tables (`stock_transfers`, `stock_transfer_lines`) with RLS, RPCs `create_stock_transfer`, `ship_stock_transfer`, `receive_stock_transfer` that write the append-only `inventory_ledger` atomically and reject insufficient stock. Replace every hard-coded/fake element above with real data. Remember the test project never had `028`, so your migration must work on a fresh DB.

**Verify**: TRF-01…TRF-09, LAY-*-New Transfer form. Stock totals must reconcile after a ship + receive.

---

## H-05 Purchasing: "Create PO" dead, demo control visible, table missing

**Error**
- **Create PO** (`purchasing_page.dart:~546`) only calls `_showFeedback('Create Purchase Order workflow')`.
- A **"Simulate Cashier Role"** button is visible to users (`purchasing_page.dart:~594`).
- The table `purchase_orders` does not exist.
- `create_purchase_order_view.dart` shows fake toasts ("Purchase Order created successfully.", "Draft saved.").

**Expected**
- Create PO opens the form: supplier (from Suppliers), destination location, lines (product, qty, unit cost), expected date. Save Draft / Create PO persist to DB; list shows real POs; receiving a PO adds stock via the ledger.
- No "simulate role" control anywhere in user UI.

**Files**: `purchasing_page.dart`, `create_purchase_order_view.dart`, purchasing repository, new migration.

**Fix**: new migration with `purchase_orders` and `purchase_order_lines` (RLS, permission `purchasing.manage`), RPCs for create/receive; wire the UI; remove the simulate button (and the `accessRestricted` mode trigger only if nothing else uses it). Replace fake toasts with real confirmation.

**Verify**: PUR-01…PUR-07, LAY-*-Create Purchase Order form.

---

## H-03 Team page is static sample data; managers cannot remove members

**Error**
- SCN-26: Team page lists 0 of the 10 real invited employees – it shows hard-coded sample people. The Settings roles screen lists roles that do not exist.
- SCN-16A: a Store Manager cannot remove employees.

**Why**: `team_access_view.dart` renders sample lists instead of calling `list_team_invitations` / the membership tables.

**Expected**
- Team shows real members and pending invitations with real roles (Owner, Store Manager, Cashier, Inventory Staff), status, and actions gated by permission.
- Settings shows only the four real roles.
- Decide and document the rule for SCN-16A: either managers may remove non-owner members (then fix RPC/RLS) or they may not (then the test expectation changes – tell me).

**Files**: `team_access_view.dart`, Settings roles screen, team/membership repository, `update_team_member_role`, `revoke_team_invitation` RPCs.

**Verify**: SCN-06, SCN-15…SCN-18, SCN-26.

---

## H-06 Overflow at supported window sizes

Window minimum is 1100×720, so these are real.

| Screen | Condition | Overflow | Location |
|---|---|---|---|
| Overview | 1440×900 | 25–56 px | `overview_page.dart:2002:14` |
| Overview | 1600×900 | 14 px | `overview_page.dart:2002:14` |
| Overview | 140% text | – | `overview_page.dart:1464:24` |
| Sales | 140% text | 167 px | `sales_page.dart:886:12`, `:1192:11` |
| Purchasing | 140% text | 88 px | `purchasing_page.dart:443:12` |
| Insights | 140% text | 153 px | `restock_recommendation_view.dart:90:12` |
| Team | 140% text | 7.6 px | `team_access_view.dart:1438:20` |

**Fix**: wrap the overflowing `Row`s in `Expanded`/`Flexible`/`Wrap`, allow text `maxLines` + ellipsis, or make the container scrollable. Do not shrink fonts globally.

**Verify**: layout suite (`LAY-*`), all sizes 1100×720 → 1920×1080 and 140% text must show zero overflow.

---

## H-08 Sales: crash "setState() after dispose" when leaving the New Sale screen (found in run 20261001_112739)

**Error**: opening/leaving Customers while a New Sale view is mounted throws `Failed assertion: '_lifecycleState != _ElementLifecycle.defunct'` at `new_sale_view.dart:768` (`_triggerTaxQuote`), called from `_persistActiveSession` (`new_sale_view.dart:633`). Test case `NAV-Customers`.

**Why**: `_persistActiveSession` ends with `_triggerTaxQuote()`, which calls `setState` when the cart is empty (and again after the debounced quote returns). It runs while the widget is being disposed or after it was disposed (dispose-time persist, or a late async quote response).

**Expected**: leaving the sale screen never throws. The quote request is cancelled on dispose and no `setState` runs on an unmounted state.

**Files**: `lib/features/sales/presentation/widgets/new_sale_view.dart` (`_persistActiveSession`, `_triggerTaxQuote`, `dispose`, the async quote callback), `ActiveSaleSession`.

**Fix**: guard every `setState` in the quote path with `if (!mounted) return;`; cancel `_quoteDebounceTimer` in `dispose()`; do not call `_triggerTaxQuote()` from a persist that is invoked by `dispose`. Keep the quote revision check so stale responses are ignored. Do not change totals, tax or payment logic.

**Verify**: `NAV-Customers` and every other NAV-* case pass with no "Unhandled framework exception"; make a sale and confirm totals are unchanged.

---

## H-09 No way to delete an account (test LIFE-06)

**Error**: there is no delete-account button on Profile or Settings, and no delete-account function in the database. Users cannot remove their account or their data.

**Expected**: Profile (or Settings) has a "Delete account" action behind a confirmation dialog that asks the user to type their email or password. It must:
- block the Owner of a business with other active members until they transfer ownership or delete the business (show a clear message);
- for a sole owner, offer "Delete account and business" and say what will be erased;
- remove the user's sign-in, and any membership rows, then sign out and return to the login screen;
- keep the append-only inventory ledger and sales intact for audit (anonymise the user reference rather than deleting history).

**Files**: `lib/features/profile/presentation/pages/profile_page.dart`, `lib/core/auth/auth_service.dart`, a new migration `03x_delete_account.sql`.

**Fix**: new `SECURITY DEFINER` function `delete_my_account()` that checks `auth.uid()`, applies the rules above, anonymises references, and deletes the auth user (Supabase requires a privileged function or an Edge Function with the service role for removing `auth.users`; **never put a service-role key in the Flutter app**). Name the function `delete_my_account` (the test probes this name; if you choose another, tell me). Add the UI with the confirmation flow, a loading state and readable errors. New migration only, UTF-8 without BOM, RLS intact, invariant `DO $$` block.

**Verify**: LIFE-06 (account can no longer sign in after deletion), plus manual: a member removed earlier cannot see business data.

---

## H-10 Database CPU saturation: a 1.5-hour test run overloads the Supabase project

**Error**: the test project (only 17 businesses) shows "high CPU usage, performance is affected". Requests fail with `PGRST003 Timed out acquiring connection from connection pool` and `PGRST002 Could not query the database for the schema cache` (run 20261001_112739 and the next one). One business with 10 employees, ~20 products and a few dozen sales should not do this.

**Why (to be proven, not assumed)**: likely candidates are (a) RLS policies calling `has_business_permission(...)` per row with no `STABLE`/caching (wrap in `(select ...)`), (b) missing indexes on `business_id`, `location_id`, `product_id`, `created_at` for `inventory_ledger`, `inventory_balances`, `sales`, `sale_items`, `team_members`, (c) the dashboard and list screens firing many parallel queries or re-querying on every rebuild, (d) realtime/polling timers that never stop, (e) views that aggregate the whole ledger on every call.

**Expected**: a normal session (open Overview, Inventory, Sales, make a sale) uses a handful of cheap indexed queries; the full automated run finishes without PGRST002/003 on a free-tier project.

**Files**: `supabase/migrations/` (policies, views, indexes), `lib/features/*/data/*_repository.dart`, `overview_page.dart`, `app_bootstrap_service.dart`, any `Timer.periodic` / realtime subscription.

**Fix**: use `pg_stat_statements` (the user will supply the top-queries result) and `EXPLAIN (ANALYZE, BUFFERS)` on the worst queries before changing anything. Then add indexes and rewrite RLS to use `(select auth.uid())` and an initplan-friendly permission check, in a NEW migration; reduce duplicate queries and cancel timers/subscriptions in `dispose`. Do not change query results, permissions or table shapes.

**Verify**: re-run `RUN_TESTS.bat`; no PGRST002/003, and the Supabase CPU chart stays below the warning level. Report before/after timings for the 3 worst queries.

---

## H-07 Still open from earlier prompts (see Run_130900 / Run_155726)

- No returns/refunds: `sales.refund` is granted but nothing implements it.
- G-01: `_triggerTaxQuote` unreferenced (`new_sale_view.dart:~719`), so tax quote is never requested.
- GST registration cannot be set in the UI.
- `AuthorizationService.can()` fails open when permissions are unknown – it should fail closed.
- 19 dead buttons (see the earlier brief).
- Fonts are not bundled and `textTheme` is unused – bundle Inter or set the theme.
- 70 failing unit tests.

---

## Test-side notes (for me, not for you)
- SUP-08/SUP-09 wait for the next report.
- Product images for SCN-03B will be uploaded by the user later.

## Definition of done
1. `flutter analyze` clean for touched files; unit tests ≥ 502 passing, none newly failing.
2. No fake toasts, no placeholder strings, no developer controls in any user flow above.
3. New migrations apply on a fresh database and on the current test project without error.
4. The user re-runs `RUN_TESTS.bat`: SUP, COL, TRF, PUR, SCN-16A/26 and all LAY cases pass, and nothing that passed before regresses.
5. Give me a short changelog: per item – files changed, migrations added, anything you decided differently and why.
