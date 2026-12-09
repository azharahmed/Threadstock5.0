# ThreadStock — Fix Prompt from automated test run 2026-09-30 15:57

Source report: `test_reports/run_20260930_155726/report.html` (full run on a separate Supabase test project, including the new retail-chain scenario). Earlier documents (still valid for anything not repeated here): `ThreadStock_Fix_Brief.md` (TS-01 … TS-18) and `ThreadStock_Fix_Prompt_Run_130900.md` (F-01 … F-06).

---

## 0. What this run showed

| Area | Result |
|---|---|
| Startup, sign-up, onboarding (all steps) | All passed |
| Inventory import wizard (IMP-01 … IMP-13) | **13 of 13 passed** (was 10 of 13) |
| Database rules DB-01 … DB-23 | **23 of 23 passed** |
| Retail-chain scenario (10 stores, 20 products, 10 employees, 27 sales, holds, damage, stop-gap returns and replacement, deactivate / reactivate / remove / re-role employees, last-unit race, ledger reconciliation, app-screen checks) | 26 passed, 4 warnings (known gaps), **2 failed** (1 real gap, 1 test problem, see G-02 and G-06) |
| Screen crawl of every sidebar page (817 cases) | 402 working, 66 "no visible reaction", **0 failures, 0 framework exceptions** |

**Confirmed fixed since the previous prompt (leave alone):** F-01 import creates products/variants/stock, F-02 Review screen shows real numbers, F-03 import job is processed, F-04 Purchasing header error, F-05 Insights layout error, TS-15 idempotent sale retry, plus everything in the scenario that passed: role permissions, invitations, sales with all payment methods and discounts, holds, damage, deactivation/reactivation, owner removal, role change, revoked invitations, and the full ledger-versus-stock reconciliation.

**Do not touch these working areas:** sales and tax engine on the server, stock functions and ledger, stock counts, invitation and acceptance functions, permission checks (`has_business_permission`), the import wizard, onboarding, login and sign-up.

**Unit-test baseline measured today:** `flutter test` = 572 tests, **502 passing, 70 failing** (previous baseline 507 / 65: five more failures, in `inventory_three_dot_menu_permissions_test` (4, was 1) and `dashboard_cleanup_and_shortcut_tutorial_test` (2, new)). Names: `docs/antigravity/existing_test_failures.txt`. `flutter analyze` reports 11 issues.

---

## 1. THE PROMPT (copy everything in this box to Antigravity)

```text
You are working in the ThreadStock repository (Flutter Windows desktop app + Supabase/Postgres backend).
Read ./AI_AGENT.md and ./SKILL.md first and follow them. Then read the attached fix prompt
(docs/antigravity/ThreadStock_Fix_Prompt_Run_155726.md) completely. Older background:
docs/antigravity/ThreadStock_Fix_Brief.md and ThreadStock_Fix_Prompt_Run_130900.md.

Each finding (G-01 ... G-08) is written in this order: Error -> Why it happens -> How it should work ->
Files to look at -> What needs fixing -> How to verify. The prompt describes the PROBLEM and the DESIRED BEHAVIOUR.
YOU decide the implementation and record your reasoning. Where a finding says "needs decision", choose what best
matches AI_AGENT.md.

HARD RULES (do not break other functionality)
1. Change the minimum needed. No refactors, renames, reformatting or drive-by edits. Do not touch anything listed
   under "Do not touch these working areas" in section 0.
2. Backend: change Supabase/Postgres ONLY if the finding cannot be solved in Flutter. Never edit an existing
   migration; add a new one, numbered after the latest, idempotent, saved as UTF-8 WITHOUT a byte-order mark,
   ending with a DO $$ invariant block. Keep existing RPC names, argument shapes and return shapes unless you
   update every caller in the same change. Do not weaken RLS, permission checks, tenant isolation or the
   append-only inventory ledger. Stock quantities change only through the ledger functions.
3. Never add fake data, decorative AI, dead buttons or placeholder toasts (AI_AGENT.md section 2).
4. After each finding run `flutter analyze` (no new issues) and `flutter test` (baseline 502 passing / 70 failing;
   do not make it worse). Verify with the automated suite (RUN_TESTS.bat) using the test ids named in the finding.
   If a test is wrong, fix the TEST and say so; never weaken an assertion just to get green.
5. Work in the order in section 10. Commit nothing until I say so.

WHAT TO RETURN (one block per finding)
- Decision made and why (options rejected)
- Files changed (and any new migration file)
- What you deliberately did NOT change
- Tests run and results (name the test ids)
- Risks or follow-ups you noticed
```

---

## G-01 — POS never asks the server for tax; GST businesses still cannot complete a sale (CRITICAL) — still open

**Error.** For a GST-registered business the cart shows a pre-tax total and pays a pre-tax amount, and the server rejects the sale ("Total payments (X) must equal the sale total (Y)"). The Tax row shows ₹0. The database tests pass (DB-09, DB-10, DB-12, DB-21) because they call the server directly; **nothing tests the POS screen**, so this stays hidden.

**Why it happens.** `lib/features/sales/presentation/widgets/new_sale_view.dart` contains the whole quote machinery (`_currentQuote`, `QuoteState`, `_executeTaxQuote()`, `_triggerTaxQuote()`, `_taxAmount`, `_totalAmount`, `_totalAmountMinor`) but **`_triggerTaxQuote` (line ~719) and `_totalAmountMinor` (line ~711) are never referenced** (the analyzer still reports both as unused). `_executeTaxQuote` is only called from `_triggerTaxQuote`, so no quote is ever requested; `_currentQuote` stays null, `_taxAmount` returns 0.0, and payments are still built from the client total.

**How it should work.** Every cart change (add/remove line, quantity, discount, customer, location) requests a debounced quote from `quote_sale_tax_and_total`; the UI shows loading / stale / error / valid; the Tax row, per-line tax and Total are the server's numbers; Pay is disabled unless the quote is valid; single and split payments are built from the quote's `totalMinor`; the receipt uses the quote's per-line tax; a server rejection is shown in readable rupees.

**Files to look at.** `new_sale_view.dart` (quote state, payment building around lines 3900–3960 and 4226, `_SplitPaymentDialog`), `lib/features/sales/data/sales_repository.dart` (`quoteSaleTaxAndTotal`, `completeSale`), `domain/models/sale_quote.dart`, `domain/models/cart_payment_state.dart`, `sale_complete_modal.dart`, `domain/models/invoice_data.dart`.

**What needs fixing.** Call `_triggerTaxQuote` from every cart mutation and from the payment step; derive payments from the quote; block payment while the quote is not valid. No backend change should be needed. Depends on G-04 (a business must be able to become GST-registered before this is visible).

**How to verify.** New widget test: a GST-registered business, add a 12 % product, the Tax row shows the tax and the payment equals the total. Automated: DB-09/10/12/21 keep passing. `flutter analyze` no longer reports `_triggerTaxQuote` / `_totalAmountMinor` as unused.

---

## G-02 — Team management: managers cannot remove people, and no screen manages the real team (HIGH) — test **SCN-16A FAILED** (SCN-26 to re-check)

**Error.** (a) A Store Manager (permission `team.manage`) cannot remove an employee: the attempt deletes nothing. Only the business owner can delete a member, through a direct table delete; there is no function for it. (b) The Settings screens do not manage the real team: the Roles & Permissions screen lists roles that do not exist ("Admin", "Sales Associate", "Warehouse Staff") with fixed counts such as "2 active"; the Team Directory shows fixed sample text (for example "24 STAFF"); nothing in the app calls the invitation functions.

**Why it happens.** The database has server functions for invitations (`create_team_invitation`, `accept_team_invitation`, `revoke_team_invitation`, `list_team_invitations`) and role changes (`update_team_member_role`), all permission-checked, but none for removing or deactivating a member. `team_members` and `memberships` can only be changed by the owner through row-level-security policies (`team_members_delete_business_owner`, `team_members_update_business_owner`). In the app, only `accept_invitation_page.dart` calls an invitation function; the Team and Roles screens are static. The real roles in the database are **Owner, Store Manager, Cashier and Inventory Staff** (created by `seed_business_system_roles`).

**How it should work.**
* A server function (for example `set_team_member_status` / `remove_team_member`) checks `team.manage`, lets managers deactivate, reactivate and remove members, and refuses dangerous cases: removing the owner, removing yourself, removing the last manager, or a manager removing someone senior (decide the hierarchy). Removal and deactivation take effect immediately (permission checks already read `team_members` / `memberships` status) and are audited.
* Settings › Team Directory lists the real members (name, role, store, status) from the database; owners and managers can invite (role + store), revoke, change role, deactivate/reactivate and remove, all through the server functions; a Cashier does not see these actions.
* Roles & Permissions shows the real roles and their real permission sets and real member counts.

**Files to look at.** `supabase/migrations/20260924150225_020_*.sql` (roles seeding, invitation and acceptance functions, `has_business_permission`), `20260924162924_021_*.sql` (`create_team_invitation`, `update_team_member_role`, `revoke_team_invitation`, `list_team_invitations`), `20260924134931_baseline_after_phase_1a.sql` (`team_members`, `memberships`, their policies and status check constraints: team_members `active/inactive/pending/removed`, memberships `active/pending/inactive/revoked`), `lib/features/settings/presentation/widgets/team_access_view.dart`, `roles_permissions_view.dart`, `system_settings_view.dart` (group "PEOPLE & ACCESS", item "Team Directory"), `lib/features/settings/presentation/pages/settings_page.dart`, `lib/app/shell/app_shell.dart` ("Team & Access"), `lib/core/auth/authorization_service.dart`, `lib/features/auth/presentation/pages/accept_invitation_page.dart` (the only caller today).

**What needs fixing.** Needs decision: the management hierarchy, and whether "remove" means setting the status to `removed`/`revoked` or deleting the row (keep history if possible). Add a new migration with the function(s) (do not weaken the owner-only table policies); connect the Team screens to real data and functions; replace the static role list. Keep the existing invitation functions unchanged.

**How to verify.** Automated: `SCN-16A` must pass (a Store Manager can remove an employee) while `SCN-16B`, `SCN-15`, `SCN-17`, `SCN-18` keep passing; `SCN-26` must find the invited employees (it now expands the "PEOPLE & ACCESS" group first). Add cases: manager cannot remove the owner, cannot remove themselves, cashier cannot remove anyone.

---

## G-03 — No returns, refunds or exchanges, although the screens and permission exist (HIGH) — test **SCN-13A warning**

**Error.** A customer return, refund or exchange cannot be processed. The Sales screen has "Returns" and "Exchanges" tabs (visible when the user has `sales.refund`) and a `return_exchange_view.dart` screen, but it only lists sales; nothing records a return. The scenario had to imitate returns with plain stock adjustments (SCN-13B, SCN-14), which do not touch the sale, its payments or its tax.

**Why it happens.** The database allows `refunded` / `partially_refunded` statuses and the permission `sales.refund` is granted to roles, but no function implements a return, and `SalesRepository` has no return or refund method (checked: `process_sale_return`, `create_sale_return`, `refund_sale`, `return_sale`, `void_sale`, `cancel_sale`, `create_exchange` do not exist).

**How it should work.** From a completed sale a permitted user selects lines and quantities to return (never more than sold), a reason, and how the money goes back (original method / cash / store credit; needs decision), and chooses what happens to the goods (back to sellable stock at a chosen store, or into damaged stock). The system records the return, reverses tax and totals in proportion using the sale's tax snapshots, writes append-only ledger entries, updates the sale status (`partially_refunded` / `refunded`), and prevents a second refund of the same quantity. An exchange is a return plus a new sale in one flow (or a zero-value replacement sale when the item was damaged), linked to the original sale.

**Files to look at.** `lib/features/sales/presentation/widgets/return_exchange_view.dart` (919 lines), `sale_detail_view.dart`, `lib/features/sales/presentation/pages/sales_page.dart` (tabs around line 1353), `lib/features/sales/data/sales_repository.dart`, `lib/features/sales/domain/models/sale.dart`, `sale_item.dart`, `sale_payment.dart`, baseline migration (`sales`, `sale_items`, `sale_payments`, status checks), migrations 022 and 029b (ledger event types incl. `return`, sale line handling), `lib/core/auth/authorization_service.dart`.

**What needs fixing.** New migration with the server function(s) and the screen wired to them. Do not change the existing sale, tax or ledger functions beyond what a return strictly needs.

**How to verify.** Add cases to the scenario suite (replace the stop-gaps in SCN-13B / SCN-14): return within limits succeeds; over-return is rejected; stock goes back once; a cashier without `sales.refund` is refused; tax and totals reverse proportionally; the ledger reconciliation (SCN-19) still passes.

---

## G-04 — GST registration cannot be switched on from the app, so tax is always 0 % (HIGH) — still open (`TS-17`)

**Error.** No screen or code sets `business_commerce_profiles.gst_registered` or `gstin` (checked again: nothing outside the sales read path touches them). Every business created through the app is unregistered, so the tax engine charges 0 % and G-01 is invisible. Only a direct database edit turns GST on (the database tests do that with an UPDATE and pass).

**How it should work.** The owner can declare GST registration and enter a format-validated GSTIN during onboarding (commerce step, "TAX INTELLIGENCE") or in Settings › Taxes & Currency; it saves to `business_commerce_profiles` (the table already requires a GSTIN when registered) and the POS then shows and charges tax (G-01).

**Files to look at.** `lib/features/onboarding/data/onboarding_repository.dart` (commerce upsert), `lib/features/onboarding/presentation/pages/onboarding_page.dart`, `lib/features/settings/presentation/widgets/taxes_currency_view.dart`, `lib/features/settings/data/business_profile_repository.dart`, baseline migration (`business_commerce_profiles`, constraint `commerce_gstin_required_when_registered`), `lib/features/sales/data/sales_repository.dart` (`loadInvoiceData`).

**What needs fixing.** Needs decision on where the switch lives and the GSTIN validation rule. Use an UPDATE/upsert that includes the NOT NULL columns (`preferred_payment_terms` is NOT NULL).

**How to verify.** New UI case: register GST in Settings, then a POS sale shows tax (with G-01). Automated `DB-21` keeps passing.

---

## G-05 — Stock transfers between stores are not available, and two migrations are missing from the folder (HIGH) — test **SCN-05 warning**

**Error.** The database has no stock-transfer tables and the Transfers screens are not connected to any transfer function, so shipping stock between stores (create → ship → receive) is impossible; the scenario had to move stock with paired adjustments. Separately, `supabase/migrations/` currently lacks `002_add_username_phone_to_profiles.sql` (shown as deleted in git) and `20260929130000_028_stock_transfers_backend.sql`; both copies are still in the Windows temp folder from the test-project set-up.

**Why it happens.** Migration 028 cannot apply on a fresh database (it calls `has_business_permission(business_id, user_id, code)` with three arguments; only the two-argument form exists), and even where it applies it only provides `ship_stock_transfer(p_transfer_id)`; nothing creates or receives a transfer, and `lib/features/transfers/**` uses only the location and product repositories. Migration 002 (username and phone columns needed by the sign-up form) sorts before the baseline, so it fails on an empty project.

**How it should work.** `supabase db push` on an empty project applies every migration in order with no manual steps, sign-up with username and phone works, and transfers work end to end: a manager with `transfers.manage` creates a transfer (source, destination, lines), ships it (stock leaves the source through the ledger, in transit), the destination receives it (stock arrives through the ledger; partial receipts and shortages handled); permissions are enforced on the server; the Transfers screens show real transfers and counts.

**Files to look at.** `supabase/migrations/20260929130000_028_stock_transfers_backend.sql` (copy in the Windows temp folder; restore it), `002_add_username_phone_to_profiles.sql` (same), `20260924150225_020_*.sql` (permission catalogue: `transfers.view`, `transfers.manage`; the two-argument `has_business_permission`), `20260925070000_022_*.sql` (ledger event types `transfer_in` / `transfer_out`), `lib/features/transfers/presentation/**` (`new_stock_transfer_view.dart`, `dispatch_transfer_view.dart`, `receive_transfer_view.dart`, `receiving_queue_view.dart`, `transfer_order_detail_view.dart`), `lib/app/shell/app_shell.dart`.

**What needs fixing.** First restore the two files into the migrations folder without renaming any migration the live project already applied (check `supabase migration list` on the live project); fix the ordering and the function signature with **new** migrations; then add the missing create/receive functions and wire the screens. Needs decision on partial receipts and in-transit stock accounting.

**How to verify.** `supabase db push` on a new empty project succeeds; add scenario cases for create → ship → receive between two stores (replace the paired-adjustment workaround in SCN-04), including permission denial for a cashier; the ledger reconciliation (SCN-19) still passes.

---

## G-06 — Overview shows one location only and its "Get started" checklist ignores real data (MEDIUM, needs decision) — test **SCN-23** (now switches store first)

**Error.** After 34 products and 27 sales exist, the Overview screen shows "Viewing inventory for: QA Test Name", "Stock: (QA Test Name) 0", "Sales: ₹0", and its "Get started" checklist still lists "Add stock" and "Make your first sale" as pending (2 of 4 ready). The sales happened at other stores, so the figures are correct for that one location, but a new visitor sees an empty business.

**Why it happens.** The dashboard is scoped to the currently selected location (`dashboard_repository.dart`, `currentLocationId`), which defaults to the first location; the checklist and the summary strip use that same scope.

**How it should work.** The checklist reflects the business (any product / stock / sale in any location), the summary strip labels its scope clearly and lets the owner see "All locations" (default for owners with several locations, or a visible toggle).

**Files to look at.** `lib/features/overview/data/dashboard_repository.dart`, `lib/features/overview/presentation/pages/overview_page.dart`, `lib/core/business/current_business_service.dart` (`currentLocationId`), `test/dashboard_*_test.dart` (two of them fail today).

**What needs fixing.** Needs decision on the default scope. Keep per-location views working.

**How to verify.** `SCN-23` passes (it selects Store 01, where employee 1 sold). Add a check that the checklist marks "Make your first sale" done when any sale exists.

---

## G-07 — Controls that show no reaction (MEDIUM, triage) — 66 warnings, list updated

Read each handler; wire it, disable it with a reason, or remove it (no placeholder toasts). Several are legitimate (filters over empty data).

| Screen | Controls with no visible reaction | Probably |
|---|---|---|
| Settings › Roles & Permissions | "Permissions", "Users", "Locations", "Activity Log" tabs; role cards Owner / Admin / Store Manager / Sales Associate / Warehouse Staff | check; part of G-02 |
| Transfers (empty) | status tabs "All / In Transit / Pending / Draft / Completed" | fine with no data; part of G-05 |
| Catalog Manager, Collections, Brands, Attributes (shared header) | "Categories", "Collections", two icon buttons (icon codes f792, f7c4) | check: repeated on every catalog page |
| AI Studio | "7 / 30 / 60 / 90 Days" | probably fine without data; confirm they change the request |
| Inventory | a toolbar icon (e158), product rows for "Cotton Boxer Pack" and "Silk Tie" (open a detail?), "Import Inventory", Damaged Stock "Trigger Markdown Plan", "Adjustments" | check |
| Sales | first two sales rows (TS-2026-000030, TS-2026-000020) and pager "1", "Analytics", "Refresh" on Customers and Return | check: rows should open the sale detail |
| Suppliers | "All Suppliers / 13", "Active / 13", "Preferred Network / 0" | fine with data-driven filters; confirm |
| Overview | notification bell, "All Logs" | check |
| Automations | "Archived / 1", "Suggest", "Save Draft" | check |
| Settings | "Business Profile", "Team Directory" (in search results), a location row | check |
| Sales › New Sale | "Clear All" (cart was empty) | fine |

Also still present: the 19 empty-handler buttons from the earlier list (`onPressed: () {}` / `onTap: () {}`; see `ThreadStock_Fix_Prompt_Run_130900.md`, F-06 and `ThreadStock_Fix_Brief.md`, TS-05).

**How to verify.** Re-run; the "no visible reaction" list shrinks to legitimately inert controls, which you list in your reply.

---

## G-08 — Items from the older brief that this run did not exercise but are still open (verified in code today)

| Item | Evidence today |
|---|---|
| TS-12 permission check fails open | `AuthorizationService.can()` still ends with `return true;` for no client / no user |
| TS-13 existing unit tests | 70 of 572 fail (baseline above); five more than last time |
| TS-05 dead buttons | 19 empty handlers remain |
| TS-09 fonts | no bundled Inter/Cormorant (`pubspec.yaml` `fonts:` still commented out), `Theme.of(context).textTheme` used 0 times outside the theme |
| TS-02 / TS-03 stock counts | migration 022 unchanged (stale-count and permission issues); DB-18 to DB-20 pass, but only the happy path is tested |
| TS-11 tax rule lookup | `resolve_product_tax_rate` still has the fuzzy fallback and `tax_rules` has no unique constraint |
| TS-07 / TS-08 | in-memory fallbacks in `SalesRepository` and hard-coded `₹` remain |

Decide with the owner whether these are in scope for this round; do not start them without confirmation.

---

## 9. Coverage notes

* Product pictures: the scenario supports `test_assets/product_images/01_… 20_…`; the folder was empty in this run (SCN-03B warning), so picture upload to the `product-media` bucket is **not yet verified**.
* 289 of 817 crawl cases were skipped because the control disappeared after the screen changed (typical inside dialogs and multi-step panels); 45 read-only fields; 13 controls deliberately not pressed (sign out, upload, print, export, share).
* The crawl proves "nothing crashed and something happened", not correctness; exact values are asserted only by the DB, IMP and SCN suites.
* The POS screen is not covered by any automated test (this is why G-01 is invisible); add one when fixing G-01.

## 10. Priority order

1. **G-01 with G-04** (tax on the POS and a way to register for GST: a Critical gap in the main workflow)
2. **G-02** (team management and the real roles) and **G-05** (restore the two migrations, fix fresh-install ordering, then transfers)
3. **G-03** (returns / refunds / exchanges)
4. **G-06**, then **G-07**, then confirm scope for **G-08**

## 11. Definition of done

* SCN-16A, SCN-23, SCN-26 pass; every IMP-*, DB-* and other SCN-* case keeps passing; the crawl has no "Unhandled framework exception".
* `flutter analyze` shows no new issues; `flutter test` is no worse than 502 passing / 70 failing (and the unused tax helpers are gone because they are used).
* `supabase db push` succeeds on a new empty project; any new migration ends with an invariant block that passes and has no byte-order mark.
* Your reply lists, per finding: decision, files, what was left alone, tests run.
