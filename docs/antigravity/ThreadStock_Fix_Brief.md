# ThreadStock — Fix Brief for Antigravity

Prepared 2026-09-30 · Repository: `D:\Threadstock5.0` (Flutter desktop + Supabase) · Branch `main`, working tree has many uncommitted edits.

---

## 0. Read this first (honest scope statement)

* A full automated run (sign-up → onboarding → crawl of every screen → database rules) **has now been executed** against a separate Supabase test project (results in the section "Status of the automated run"; the real defects it found are TS-15, TS-16, TS-17).
* TS-01 to TS-14 come from **static review of the current source and migrations (verified against the working tree on 2026-09-30)** plus the **font audit**; TS-15 to TS-17 come from the automated run. Each item names the automated test that confirms the fix.
* The working tree has moved since the first review: several earlier problems were already fixed. Section 2 lists what is **fixed / partly fixed / open** so nothing is redone or re-broken.
* TS-10 tells you how to run the automated suite and treat **every failing case in its report as an additional work item** under the same rules.

---

## 1. THE PROMPT (copy everything in this box to Antigravity)

```text
You are working in the ThreadStock repository (Flutter Windows desktop app + Supabase/Postgres backend).
Read ./AI_AGENT.md and ./SKILL.md first and follow them. Then read the attached "ThreadStock Fix Brief"
(docs/antigravity/ThreadStock_Fix_Brief.md) completely before changing anything.

WHAT THE BRIEF CONTAINS
Each finding (TS-01 ... TS-18) is written in this order: Error -> Why it happens -> How it should work ->
Files to look at -> What needs fixing -> How to verify. The brief describes the PROBLEM and the DESIRED
BEHAVIOUR. It deliberately does not dictate the implementation: YOU decide the design. Where a finding is marked
"needs product decision", pick the option that best matches AI_AGENT.md and record your reasoning.

HARD RULES (do not break other functionality)
1. Change the minimum needed. Do not refactor, rename, reformat or "clean up" code that a finding does not require.
   Do not touch features that already work. No drive-by edits.
2. Backend: change Supabase/Postgres ONLY when a finding cannot be solved in the Flutter client.
   - Never edit an existing migration file. Add a new one, numbered after the latest (currently 029c), idempotent,
     with a final DO $$ invariant block like migration 022 has.
   - Keep every existing RPC name, argument shape and return shape that Dart code calls, unless you update every caller in the same change.
   - Do not weaken RLS, permission checks, tenant isolation, or the append-only inventory ledger.
3. Keep these contracts intact: complete_sale / hold_sale_with_session / quote_sale_tax_and_total / adjust_stock /
   record_damaged_stock / *_stock_count payloads; AuthorizationService permission codes; AppBootstrapService and the
   router guard; the onboarding flow; CurrentBusinessService.
4. Never add fake data, decorative AI, dead buttons or placeholder toasts (AI_AGENT.md section 2).
5. After each finding: run `flutter analyze`, `flutter test` (67 existing test files must stay green), and the smoke run
   `RUN_SMOKE_TEST.bat`. When a test in integration_test/ is wrong (not the app), fix the TEST and say so.
6. Work finding by finding, in the order given under "Priority order". Commit nothing until I say so.

WHAT TO RETURN (one block per finding)
- Decision made and why (and any option you rejected)
- Files changed (and any new migration file)
- What you deliberately did NOT change
- Tests run + results (name the integration_test case ids from the brief)
- Any risk or follow-up you noticed

START by running the full automated suite as described in TS-10 of the brief and adding every failing case
to your work list. If you cannot run it (no test Supabase project), say so and continue with the static findings.
```

---

## 2. Status of earlier findings (verified on the current tree)

| # | Earlier finding | Status now | Evidence |
|---|---|---|---|
| A | `complete_sale` inserted into a non-existent `stock_movements` table | **Fixed** | no `stock_movements` anywhere in `supabase/migrations`; migration 029b writes `inventory_ledger` |
| B | Migration 026 used columns that do not exist (`sales.sequence_number`, `held_by_name`, `customer_name`, `customer_phone`) | **Fixed** | 026 now joins `customers` / `profiles`; 026 ends with an invariant asserting those "ghost columns" do not exist |
| C | Sale numbers raced (`max()+1`, no lock) | **Fixed** | 029b/029c take `pg_advisory_xact_lock` and compute `max(...)+1` from the sale number text |
| D | Untracked products could never be sold; lock order could deadlock | **Fixed (needs runtime proof)** | 029a passes `track_stock_levels` per line; 029b gates stock check on it and uses `order by ib.variant_id for update` |
| E | Silent fake "completed" sale when no session | **Partly fixed** | `completeSale` now returns "You must be signed in…". Other methods still fall back to in-memory lists (see TS-07) |
| F | Cart sent pre-tax total; server requires tax-inclusive payment | **NOT fixed — wiring is incomplete** | see TS-01 (Critical) |
| G | 21 dead buttons | **Partly fixed** | old ones gone; **19 new/remaining** (TS-05) |
| H | Stock-count design flaws | **Open** | migration 022 unchanged (TS-02, TS-03) |
| I | No refund / return / void | **Open** | TS-04 |
| J | Fuzzy tax matching, silent fallback | **Open** | TS-11 |
| L | *(new)* Idempotent sale retry fails with a raw duplicate-key error | **Open** | TS-15 |
| M | *(new)* Flutter framework exceptions on Purchasing / Insights / others, cascading to later screens | **Open** | TS-16 |
| N | *(new)* GST registration cannot be set from the app, so tax is always 0 % | **Open** | TS-17 |
| O | *(new)* Import Inventory wizard only records a job; it never creates products or stock | **Open** | TS-18 |
| K | *(new)* `supabase db push` fails on an empty project (migration order of `002`, wrong function signature in `028`) | **Open** | TS-14 |

Baseline for regression checks (measured 2026-09-30): `flutter analyze` reports **6 issues** (all warnings/info; two are the unused tax-quote helpers in TS-01, two are unused variables in `test/catalog_manager_counts_and_collections_test.dart`). `flutter test` runs **572 tests: 507 pass, 65 fail** (TS-13; names in `docs/antigravity/existing_test_failures.txt`). Offline smoke run: 19 pass, 0 fail, 6 skipped.

---

## TS-01 — Tax quote is written but never called (CRITICAL)

**Error.** For a GST/VAT-registered business the sale cannot be completed. The cashier sees a pre-tax total, the payment is pre-tax, and the server rejects the sale with *"Total payments (X) must equal the sale total (Y)"*. The Tax row on the cart shows the wrong amount (₹0).

**Why it happens.** `new_sale_view.dart` now has the right building blocks (`_currentQuote`, `QuoteState`, `_executeTaxQuote()`, `_triggerTaxQuote()`, getters `_taxAmount`, `_totalAmount`, `_totalAmountMinor`) — but **`_triggerTaxQuote` and `_totalAmountMinor` are never referenced** (the analyzer reports both as unused). Nothing starts a quote when the cart, quantities, discount or customer change, so `_currentQuote` stays `null`, `_taxAmount` returns `0.0`, and payment amounts are still built from `(_totalAmount * 100).round()` (around lines 3900–3940) instead of the quoted `totalMinor`. Business default is `gst_registered = false` (0% tax), which hides the bug until a business is registered.

**How it should work.**
1. Whenever the cart, a quantity, the discount or the location changes, a debounced quote is requested (`quote_sale_tax_and_total`) and the UI shows *loading / stale / error / valid* states.
2. The Tax row, per-line tax and Total shown to the cashier are the **server's** numbers.
3. The Pay / Complete button is disabled while the quote is stale, loading or in error.
4. Payment amounts (single and split) are built from the quote's `totalMinor`; split allocations are re-validated when the quote changes.
5. The receipt / invoice uses the quote's per-line tax and rate snapshots, not client recomputation.
6. If the server rejects a sale, the message is readable in the business currency (never raw minor units).

**Files to look at.**
`lib/features/sales/presentation/widgets/new_sale_view.dart` (quote state, `_taxAmount`, `_totalAmount`, payment building near lines 3900–3960 and 4226, split dialog `_SplitPaymentDialog`), `lib/features/sales/data/sales_repository.dart` (`quoteSaleTaxAndTotal`, `completeSale`, `mapPostgrestError`), `lib/features/sales/domain/models/sale_quote.dart`, `lib/features/sales/domain/models/cart_payment_state.dart`, `lib/features/sales/presentation/widgets/sale_complete_modal.dart`, `lib/features/sales/domain/models/invoice_data.dart`, `supabase/migrations/20260929080000_026_*.sql` and `20260929210000_029a_*.sql` (server side, for reference only).

**What needs fixing.** Wire the quote into every cart mutation and into the payment step; make payments derive from the quote; block payment while the quote is not `valid`; keep the empty-cart shortcut. Antigravity decides whether to trigger from `setState` wrappers, a listener, or a small controller. No backend change should be necessary.

**Verify.** Full run: `DB-09`, `DB-10`, `DB-12`, `DB-21` (server side) plus manual/UI check with a GST-registered test business (`business_commerce_profiles.gst_registered = true` with a GSTIN). Add a widget test that a 12 % product shows tax and that the payment equals the total. `flutter analyze` must no longer report `_triggerTaxQuote` / `_totalAmountMinor` as unused.

---

## TS-02 — Stock counts cannot finish on a live shop, and recounts can re-add sold units (HIGH)

**Error.** (a) On a trading shop, a full count keeps producing "requires recount" lines and may never complete. (b) When a line is recounted, a sale that happened between the physical count and the click of *Submit* is silently reversed, so the system can show one unit more than the shelf holds. (c) `complete_stock_count` can fail with a raw database error (negative-stock check constraint) or deadlock with a concurrent sale.

**Why it happens.** `start_stock_count` snapshots `expected_qty` and the balance `version`. Every update of a balance bumps `version` (sales, adjustments, damage), so `submit_stock_count` flags any line whose version moved as `requires_recount`, even when the counted value is still valid. On the recount path the baseline is reset to the **live** balance at submit time and no staleness check runs, so movement after the physical count is folded into the variance. `complete_stock_count` reads balances in preflight **without** locks, then locks them in stage 2 (ordered by count-line id, while sales lock by variant id) and does not re-check negativity, so a sale committing in between violates `CHECK (available_qty >= 0)`. Nothing pauses sales at a location during a count.

**How it should work.** Movement during a count is expected and handled: the count records the quantity the counter physically saw at a moment in time, and the reconciliation applies only the difference between that count and the system quantity **at the same moment**, so sales before/after that moment are neither lost nor reversed. Lines are flagged only when a genuine conflict exists. `complete_stock_count` never surfaces a raw constraint error; it returns a clear conflict list and leaves balances untouched. Lock order is consistent with sales.

**Files to look at.**
`supabase/migrations/20260925070000_022_inventory_operations_foundation.sql` (`start_stock_count`, `submit_stock_count`, `complete_stock_count`, `trg_inventory_balances_version_increment`), `lib/features/inventory/data/stock_count_repository.dart`, `lib/features/inventory/presentation/widgets/active_stock_count_view.dart`, `stock_count_reconciliation_view.dart`, `lib/features/inventory/domain/models/stock_count.dart`, `stock_count_line.dart`.

**What needs fixing.** Antigravity to choose the approach (for example: derive expected quantity from ledger movement since a per-line count time; or allow selling during counts and compute variance against a timestamped ledger sum; or freeze selling for the location — a product decision, prefer the option that keeps sales possible). Must include: consistent lock order, re-check before applying, readable conflict response. New migration only; do not edit 022.

**Verify.** `DB-18`, `DB-19`, `DB-20` plus new cases you add: a sale between start and submit, a sale between count and completion, and two concurrent completions.

---

## TS-03 — Count permissions, approval and blind counting (HIGH)

**Error.** Anyone who may count stock may also approve their own count and change any stock quantity; the counting screen shows the system's expected quantity next to every line and pre-fills the counted value with it.

**Why it happens.** All count RPCs (`start`, `submit`, `complete`, `cancel`) and `adjust_stock` require the same permission `inventory.adjust` (`supabase/migrations/…020…` catalog: "Adjust Stock & Reconciliation"). `complete_stock_count` accepts `reconciled_qty` overrides with no reason, threshold or second person. `active_stock_count_view.dart` displays `Expected: N units` (around line 714) and defaults the counted value to `expectedQty` (around line 743).

**How it should work.** Counting and approving are separable rights. A counter cannot approve a count they entered when the variance is material (threshold configurable or fixed by design). Overrides need a reason. The counter does not see the expected quantity and must type a number for each line (blind count), while the reviewer sees expected vs counted.

**Files to look at.**
`supabase/migrations/20260924150225_020_*.sql` (permission catalogue, default roles), `20260924162924_021_*.sql` (permission enforcement), migration 022 count RPCs, `lib/core/auth/authorization_service.dart`, `lib/features/settings/presentation/widgets/roles_permissions_view.dart`, `team_access_view.dart`, `lib/features/inventory/presentation/widgets/active_stock_count_view.dart`, `stock_count_reconciliation_view.dart`.

**What needs fixing.** Decide the permission model (e.g. `inventory.count` and `inventory.count.approve`, migrating existing roles so nobody loses access they have today), enforce it server side, mirror it in `AuthorizationService` and the roles UI, and change the count screen to blind entry. Existing roles that hold `inventory.adjust` must keep working after the migration.

**Verify.** New DB cases for permission denial and self-approval; UI check that expected quantity is hidden from the counter.

---

## TS-04 — No refund, return or void flow (HIGH)

**Error.** A completed sale cannot be refunded, partially refunded, returned to stock or voided from the app, although a permission and statuses for it exist.

**Why it happens.** `sales.refund` exists in the permission catalogue (migration 020, default roles include it), the `sales.status` check allows `refunded` and `partially_refunded`, and `sale_payments.status` allows `refunded` — but there is no RPC that implements any of it, and no screen.

**How it should work.** A permitted user can open a completed sale, choose lines and quantities to return, choose refund method(s), and the system: records the refund, reverses tax and totals proportionally (using the sale's tax snapshots), optionally returns stock to a chosen location via an append-only ledger row (`return` event type already allowed), updates the sale status, and prevents refunding more than was sold or paid. It is fully audited and idempotent.

**Files to look at.**
`supabase/migrations/20260924134931_baseline_after_phase_1a.sql` (`sales`, `sale_items`, `sale_payments`, status checks), migration 020 (permissions), 021, 022 (ledger `return` event), `lib/features/sales/data/sales_repository.dart`, `lib/features/sales/presentation/pages/sales_page.dart`, `sale_complete_modal.dart`, `customers_view.dart` (has a dead "history" button, TS-05), `lib/features/sales/domain/models/sale.dart`, `sale_item.dart`, `sale_payment.dart`, `lib/core/auth/authorization_service.dart`.

**What needs fixing.** Needs product decision on scope: full refund only, or partial; restock choice; whether refunds need approval. Implement the smallest complete version (server RPC + UI entry on the sale detail + permission check + ledger row + invoice/credit-note handling if the app issues GST invoices). New migration only.

**Verify.** New DB cases: refund within limits, over-refund rejected, stock returned once, permission denied for a role without `sales.refund`.

---

## TS-05 — Buttons that do nothing (MEDIUM)

**Error.** 19 controls have an empty handler (`onPressed: () {}` / `onTap: () {}`). The user taps and nothing happens.

**Why it happens.** UI was built ahead of the feature and never wired or removed.

**How it should work.** Every control either performs its action, opens its dialog/page, or is not shown (or is visibly disabled with a reason when the feature is genuinely unavailable to that role).

**Files to look at (all 19).** Confirm intent by reading the surrounding widget before deciding.

| File:line | Control | Likely intent |
|---|---|---|
| `lib/app/shell/app_shell.dart:3075` | chevron-down icon | expand / workspace or account menu |
| `lib/app/shell/app_shell.dart:4901` | dark-mode icon | theme toggle (app is `ThemeMode.system` today, so a toggle needs a small theme controller) |
| `lib/features/inventory/presentation/widgets/locations_view.dart:1468` | `+` icon | map zoom in / stepper |
| `lib/features/inventory/presentation/widgets/locations_view.dart:1487` | `−` icon | map zoom out / stepper |
| `lib/features/inventory/presentation/widgets/map_validate_view.dart:718` | auto-awesome icon | AI/auto column mapping |
| `lib/features/inventory/presentation/widgets/map_validate_view.dart:975` | "View All" | list all issues |
| `lib/features/inventory/presentation/widgets/validate_rows_view.dart:450` | download icon | download error report |
| `lib/features/onboarding/presentation/pages/onboarding_page.dart:1729` | help icon | help / support |
| `lib/features/purchasing/presentation/widgets/create_purchase_order_view.dart:584` | QR icon | scan barcode |
| `lib/features/purchasing/presentation/widgets/po_10482_detail_view.dart:220` | "Export PDF" | export purchase order |
| `lib/features/purchasing/presentation/widgets/po_10482_detail_view.dart:226` | "Email Supplier" | email order |
| `lib/features/purchasing/presentation/widgets/po_10482_detail_view.dart:232` | more icon | overflow menu |
| `lib/features/sales/presentation/widgets/customers_view.dart:732` | more icon | customer row actions |
| `lib/features/sales/presentation/widgets/customers_view.dart:919` | history icon | customer purchase history |
| `lib/features/settings/presentation/pages/settings_page.dart:2527` | "Submit Request" | submit support / change request |
| `lib/features/settings/presentation/pages/settings_page.dart:2631` | "View All" | list all |
| `lib/features/settings/presentation/pages/settings_page.dart:3652` | "View All" | list all |
| `lib/features/settings/presentation/pages/settings_page.dart:3824` | "View All" | list all |
| `lib/features/transfers/presentation/widgets/transfer_order_detail_view.dart:1273` | more icon | row actions |

Related: some of these sit on screens that show sample data (TS-06) — resolve that first for the purchasing and transfer items, because implementing a button on a fake screen is wasted work.

**What needs fixing.** For each: implement, or remove/disable-with-reason. Antigravity decides per control and lists the decision.

**Verify.** Full run: the crawl records buttons with "No visible reaction" as *Check*; that list must shrink to only legitimate cases. `grep -rnE "onPressed: *\(\) *\{ *\}|onTap: *\(\) *\{ *\}" lib` must return nothing unintentional.

---

## TS-06 — Screens that are static mock-ups, and a transfers backend that is not connected (HIGH — needs product decision)

**Error.** Several sections show hard-coded content (amounts such as "₹2.1L in valuation", a fixed purchase order "PO-8902" / "PO-10482", example automation runs) rather than the user's data. Stock transfers have a backend (`supabase/migrations/…028_stock_transfers_backend.sql`, e.g. `ship_stock_transfer`) but the transfer screens only use `LocationRepository` and `ProductRepository`; nothing calls the transfer functions.

**Why it happens.** UI was prototyped first. Purchasing, Insights, Automations and Suppliers presentation folders have no data layer (0 repository imports in insights, purchasing; literal amounts: insights 19, automations 6, purchasing 3, transfers 2).

**How it should work.** Per AI_AGENT.md: production screens are bound to persistent data, or are hidden / clearly marked unavailable until they are. Transfers use the 028 backend end-to-end (create → ship → receive) with human approval.

**Files to look at.** `lib/features/purchasing/presentation/**`, `lib/features/insights/presentation/**`, `lib/features/automations/presentation/**`, `lib/features/suppliers/presentation/**`, `lib/features/transfers/presentation/**`, `supabase/migrations/20260929130000_028_stock_transfers_backend.sql`, `lib/app/shell/app_shell.dart` (navigation entries).

**What needs fixing.** **Needs product decision.** Options: (1) connect to real data now; (2) hide the nav entry and show a truthful "coming soon" state; (3) keep behind an explicit `demo_mode` flag. Do not leave fake numbers visible in normal mode. Prioritise Transfers (backend already exists) and Purchasing.

**Verify.** Full run on a brand-new account: those pages must show empty states, not populated sample numbers. The crawl report will list any raw literal amounts; add a check for known sample strings (e.g. "PO-8902").

---

## TS-07 — Remaining in-memory fallbacks inside `SalesRepository` (MEDIUM)

**Error.** When there is no session or no client, read methods return data from static in-memory lists instead of failing: `getSales`, `getSaleWithDetails`, held-sale methods, customer search and `createCustomer` (which creates an id like `cust-local-<timestamp>`, not a UUID), and `loadInvoiceData` (reads GST registration from a local map and defaults to *not registered*).

**Why it happens.** The repository was written for tests and offline development; only `completeSale` has been hardened.

**How it should work.** Production code never invents results. Without a session the caller gets a clear error/empty-and-signed-out state. Test doubles live in tests, not in `lib/`.

**Files to look at.** `lib/features/sales/data/sales_repository.dart` (`_localSales`, `_localHeldSales`, `_localCustomers`, `_localCommerceProfiles`, and every `if (sb != null && sb.auth.currentUser != null)` block), and every test that relies on the fallback: `test/real_sales_workflow_test.dart`, `sale_complete_modal_close_test.dart`, `sales_customer_directory_persistence_test.dart`, `sales_post_sale_invoice_test.dart`, `sales_unified_split_payment_test.dart`, `sales_discount_calculation_test.dart`.

**What needs fixing.** Introduce an injectable repository interface (or a test-only client) so existing tests keep working, and remove silent fallbacks from release paths. Keep every existing test green.

**Verify.** `flutter test`; full run: signed-out actions must show a sign-in message, never a fake success.

---

## TS-08 — Money and currency handling (MEDIUM)

**Error.** 137 places print a hard-coded `₹`, even when the business currency is not INR; several repositories default `currencySymbol = '₹'` (`dashboard_repository.dart`); amounts move from UI to server as `double * 100` rounded; the empty-cart quote hard-codes `'INR'`.

**Why it happens.** The app started INR-only; currency support (`businesses.currency_code`, `CountryCurrencyReference`) was added later without a shared formatter.

**How it should work.** One money formatter, driven by the business currency (symbol, decimals, grouping), used everywhere. Amounts are held as integer minor units end to end; conversion from user text to minor units is done once, with decimal-safe parsing.

**Files to look at.** `lib/core/reference/country_currency_reference.dart`, `lib/features/overview/data/dashboard_repository.dart`, `lib/features/inventory/data/stock_ageing_repository.dart` (`_formatCurrency`), `lib/features/sales/**` (cart, invoice, `invoice_pdf_service.dart`, `test/invoice_rupee_symbol_and_formatting_test.dart`), and the files with literal `'₹`: `grep -rln "'₹" lib`.

**What needs fixing.** Add the shared formatter and migrate call sites screen by screen, starting with sales, invoices and the dashboard. Do not change stored values. Keep `invoice_rupee_symbol_and_formatting_test.dart` passing.

**Verify.** Create a test business in another currency (for example AED or USD) and confirm no `₹` appears on sales, inventory, dashboard, invoices.

---

## TS-09 — Font consistency (MEDIUM) — audit completed

The audit scanned all of `lib/` (181 Dart files). Numbers are counts of occurrences.

| Aspect | What was found | Why it matters |
|---|---|---|
| Families | Inter **4,285** (body/UI), Cormorant Garamond **169** (headings on auth, onboarding, settings, some sales/overview), plus single-use families: Montserrat 2, JetBrains Mono 1, Space Mono 1, Source Code Pro 1 | 3 different monospace fonts and 2 Montserrat spots for the same roles look accidental |
| Delivery | Inter / Cormorant / others come from `google_fonts` **at runtime** (network). Only `NotoSans` (for invoice PDFs) is bundled in `Assets/fonts/`. There is no `fonts:` section in `pubspec.yaml` and no `GoogleFonts.config.allowRuntimeFetching` setting | First launch, offline use or a blocked network shows the system fallback font (different metrics, layout shifts), so the same screen can look different per machine |
| Theme unused | `app_theme.dart` defines a full text scale (headline 32, title 23, body 14.5, label 12 …) but **`Theme.of(context).textTheme` is used 0 times outside the theme** and **4,251 inline `GoogleFonts.inter(...)` styles** bypass it | Changing typography today means editing thousands of places; light/dark and future scaling cannot be centralised |
| Size scale | **40 distinct font sizes**, including half-steps (10.5, 11.5, 12.5, 13.5, 14.5, 15.5, 16.5, 17.5, 18.5), an odd 11.8, and **32 uses below 10 px** (7–9.5). Most used: 13 (1,124), 12 (676), 12.5 (583), 11.5 (330), 11 (304), 13.5 (304) | Visual rhythm is uneven; sub-10 px text is hard to read (accessibility) |
| Weights | w600 ×1,445, w700 ×803, w400 ×659, w500 ×654, w800 ×25, w900 ×7, `bold` ×24, `normal` ×7, w300 ×1 | Mixed heavy weights (w800/w900/bold) and `bold` vs `w700` inconsistency |
| Raw styles | 105 `TextStyle(` without `GoogleFonts`; `profile_page.dart:235` sets `fontFamily: 'Inter'` as a string (works only if Inter is registered, which it is not as an asset) | Depends on theme inheritance; that one string can silently fall back |
| Letter spacing | `letterSpacing` set in 315 places | Ad-hoc tracking; hard to keep uniform |
| Heading family | Cormorant Garamond is the theme's heading face (headlineLarge/Medium/titleLarge) but pages set headings by hand, so some page titles are Inter and some Cormorant | Inconsistent identity between sections (auth/onboarding elegant serif vs. dashboard sans) |
| Bright spots | Theme text scale is well defined; invoice PDF loads the bundled NotoSans first and only falls back to the network |  |

**Error.** Typography is inconsistent across screens and machines.

**Why it happens.** Style values are written inline per widget instead of through theme tokens, and fonts are not bundled.

**How it should work.** One type system: a small set of named styles (for example display / heading / title / body / label / caption / mono) defined once in the theme, a short size scale with no half-pixels and a sensible minimum, a controlled set of weights, one monospace family, and **fonts bundled with the app** so rendering is identical online and offline. Widgets ask the theme for a style and only override colour or emphasis.

**Files to look at.** `lib/app/theme/app_theme.dart`, `pubspec.yaml`, `Assets/fonts/`, `lib/features/profile/presentation/pages/profile_page.dart:235`, the single-use font sites: `lib/app/shell/app_shell.dart:1248` (Montserrat), `lib/features/settings/presentation/widgets/document_settings_view.dart:872` (Montserrat), `lib/features/automations/presentation/widgets/run_detail_view.dart:975` (JetBrains Mono), `lib/features/inventory/presentation/widgets/barcode_labels_view.dart:994` (Space Mono), `lib/features/settings/presentation/widgets/api_webhooks_view.dart:655` (Source Code Pro), and the heaviest files: `settings_page.dart`, `new_sale_view.dart`, `create_new_product_view.dart`, `onboarding_page.dart`, `app_shell.dart`.

**What needs fixing.** Antigravity decides the scale. Suggested order: (1) bundle the fonts and set `allowRuntimeFetching` deliberately; (2) define theme tokens and a single mono family; (3) fix the outliers and the profile string font; (4) migrate screens gradually (auth, onboarding, shell, sales first) with a mechanical mapping from today's sizes to the nearest token — **avoid visible redesign**, keep layouts from overflowing (the automated crawl flags overflow as *Check*); (5) leave a lint or test that flags new raw `GoogleFonts.inter(` or sub-10 px sizes outside the theme if practical.

**Verify.** Run the full suite before and after: the number of *UI overflow* warnings must not increase. Manually compare login, dashboard, POS and settings in light and dark. Confirm an offline launch looks identical to an online one. Existing `test/threadstock_tooltip_test.dart`, `login_layout_finite_constraints_test.dart` must stay green.

---

## TS-10 — Run the automated tests and treat the report as work items

Everything is already in the repo.

* **Quick check (offline, safe):** double-click `RUN_SMOKE_TEST.bat`. Last result: 19 passed, 0 failed, 6 skipped.
* **Full run:** create a **separate empty Supabase project**, apply `supabase/migrations/*.sql` in order, turn **off** *Authentication → Email → Confirm email*, then double-click `RUN_TESTS.bat`. First time it creates `integration_test/test_settings.json` — paste that project's URL and `sb_publishable_…` key and run again. The runner swaps `config/supabase.local.json` for the run and restores it; it refuses to run against your normal project.
* **Output:** `test_reports/latest/report.html` (Working / Not working / Check / Skipped, screenshots for failures), plus `results.json` and `run.log`.
* **Case ids to know:** `BOOT-*` startup; `LOGIN-*`, `SIGNUP-*`, `FORGOT-*` auth screens; `SIGNUP-10`, `ONB-*` account creation and onboarding; `NAV-*` and `<Page>/field/*`, `<Page>/button/*` the screen crawl; `DB-01…DB-23` business rules (sales, tax, stock, counts, security).

**Instructions for Antigravity.**
1. Run the full suite. For every case that is **Not working**, decide whether it is an app defect or a test-harness limitation (the onboarding driver in `integration_test/suites/onboarding_suite.dart` was written without a live backend and may need small tweaks; fix the test, not the app, when the app behaves correctly).
2. App defects become work items with the same rules as above (minimal change, no unrelated edits, backend only if required, new migration only).
3. Every **Check** with "No visible reaction" is either a real dead control (fix under TS-05) or a legitimate no-op (leave it; note it).
4. `Raw technical error` messages shown to users (Postgres text, exception names) are always defects: map them to plain language.

---

## TS-11 — Tax rule lookup can silently pick the wrong rate (MEDIUM)

**Error.** A product whose tax category text does not match a tax rule exactly can be charged a different rate than intended without any warning: a category like "Luxury Coat" can match "Standard" (12 %), a misspelled category falls back to the generic `standard` rule, and a category with no rule at all is charged 0 % while the business is marked as registered. Re-running the seed can also create duplicate rules.

**Why it happens.** `resolve_product_tax_rate` (migration 026) tries an exact / case-insensitive match, then a *fuzzy* match (`ILIKE '%…%'` in both directions, then `'standard'`), then returns "Zero Tax" with `is_registered = true`. `tax_rules` has no unique constraint on (country, system, category, effective_from), so `INSERT … ON CONFLICT DO NOTHING` never conflicts. The US `standard` rule is seeded at 0 % as a placeholder. The rate actually applied and which rule matched are snapshotted on the sale line, but a fallback is not recorded as such.

**How it should work.** The rate comes from an explicit, unambiguous rule. If no rule matches for a registered business the sale is either blocked with a clear message ("Tax category X has no rate for <country>") or clearly flagged, never silently taxed at a guessed rate. Rules are unique per effective date. The tax category chosen on a product is a controlled list, not free text.

**Files to look at.** `supabase/migrations/20260929080000_026_server_authoritative_sales_tax_engine.sql` (`tax_rules`, seed rows, `resolve_product_tax_rate`, `resolve_sale_taxes`), `20260929210000_029a_*.sql` (its `resolve_sale_taxes` version), `lib/features/inventory/presentation/widgets/create_new_product_view.dart` (tax category dropdown near line 1666), `lib/features/settings/presentation/widgets/taxes_currency_view.dart`, `supabase/functions/tax-monitor/index.ts`, `lib/features/sales/domain/models/sale_quote.dart`.

**What needs fixing.** New migration: add a unique constraint (deduplicate first), decide the behaviour for "no matching rule" (block vs flag — needs a small product decision) and remove or restrict the fuzzy match. Keep existing rates working for the seeded categories ("Apparel Standard (12% GST)", "Luxury Apparel (18% GST)", "Export Zero-Rated (0% GST)", `standard`, …). Do not change how rounding works.

**Verify.** New DB cases: exact category → correct rate; unknown category for a registered business → defined behaviour; duplicate seed does not create duplicates; unregistered business → 0 % (unchanged). Existing `DB-09`, `DB-21` still pass.

---

## TS-12 — Permission check fails open (MEDIUM)

**Error.** `AuthorizationService.can(code)` answers **true** for every permission when there is no Supabase client or no signed-in user. The existing test `test/phase2b_real_auth_and_rbac_test.dart`, case "10. Suspended or inactive member receives zero permissions", fails for this reason (`can('sales.create')` returns true after `clear()`).

**Why it happens.** In `lib/core/auth/authorization_service.dart`, method `can`, after the test-override and signed-in branches the last line is `return true;` (a convenience for tests and local development). It also applies whenever the client cannot be resolved.

**How it should work.** Permission checks fail **closed**: an unknown, cleared, suspended or unauthenticated context has no permissions (owners get the full catalogue only once ownership is established). Server-side checks (`has_business_permission`) already enforce access, so this is about not showing actions to users who should not see them, and about defence in depth.

**Files to look at.** `lib/core/auth/authorization_service.dart`; its callers (`grep -rn "AuthorizationService.instance.can" lib`); `test/phase2b_real_auth_and_rbac_test.dart` and any other test that relies on the permissive default (run the whole suite after changing it).

**What needs fixing.** Make the default deny. Give tests an explicit way to grant permissions (`_testExplicitlyConfigured` already exists). Confirm no production screen depends on the permissive default while a session is loading (avoid flashing "access restricted" during bootstrap; use the existing `isLoading` state).

**Verify.** `flutter test test/phase2b_real_auth_and_rbac_test.dart`; full run: a role without a permission sees no such actions; the signed-out state exposes none.

---

## TS-13 — 65 of the 572 existing unit/widget tests fail (HIGH for release confidence)

**Error.** `flutter test` on the current tree: **507 passed, 65 failed**. The full list of failing test names is in `docs/antigravity/existing_test_failures.txt`.

**Why it happens (grouped by likely cause; confirm each, do not assume).**

| Group | Tests | Likely cause |
|---|---|---|
| Sales flow tests: `sales_post_sale_invoice_test` 17, `real_sales_workflow_test` 10, `sales_customer_directory_persistence_test` 2, `sales_location_contract_test` 1, `sales_unified_split_payment_test` 1 | 31 | They call `completeSale` with no session and relied on the in-memory fallback. `completeSale` now correctly returns "You must be signed in…" (`success == false`); 13 of them also hit "Null check operator used on a null value". Needs an injectable or fake repository (see TS-07), not a change to the production guard |
| Permission default: `phase2b_real_auth_and_rbac_test` | 2 | One is the confirmed real defect in TS-12; triage the second |
| Duplicate brand: `business_auth_and_brand_root_test` #6 | 1 | The test expects `createBrand` to throw `StateError('A brand with this name already exists.')` for a duplicate name in the same business, but it returned a Brand. **Possible real defect** (duplicate brands). Check `BrandRepository.createBrand` and whether the database enforces uniqueness |
| Onboarding widget tests: `onboarding_step1_continue` 2, `onboarding_inventory_step4` 3, `onboarding_manual_publish_auto_team` 3, `onboarding_country_aware_location` 1, `onboarding_team_step5` 1, `business_setup_save_and_reentry` 1, `dashboard_header_and_onboarding_completion` 1 | 12 | Generic "Test failed. See exception logs above": the UI or flow changed after the tests were written (layout overflow, new required fields, changed labels). Triage one by one |
| Inventory / product widget tests: `product_variant_management` 3, `inventory_row_ux_and_variant_management` 3, `add_stock_flow_and_breadcrumb` 2, `product_imagery_pricing_inventory` 2, `product_save_draft_and_publish` 2, `inventory_location_switcher` 1, `inventory_row_overlay` 1, `inventory_three_dot_menu_permissions` 1, `import_inventory_back_navigation` 1, `category_creation_and_back_navigation` 1 | 17 | Same as above; some may relate to TS-12 or to the recent product-attribute work (migration 027) |
| Misc: `stabilization_phase1` 1, `widget_test` 1 | 2 | Triage |

(The groups add up to 65.)

**How it should work.** The existing suite is green, or each remaining failure is a documented, intentional exception. A red baseline hides regressions from every other fix in this brief.

**Files to look at.** `docs/antigravity/existing_test_failures.txt`, the test files named above, and the production files each test exercises. For each failing test decide: (a) the app changed intentionally, so update the test; (b) the app regressed, so fix the app minimally; (c) the test depends on a fake fallback that should not exist, so fix it through TS-07.

**What needs fixing.** Triage all 65; fix the app only for real regressions. Do not weaken assertions just to make tests pass.

**Verify.** `flutter test` shows 0 failures (or a list of accepted exceptions with reasons), and `flutter analyze` has no new issues.

---

## TS-14 — A fresh Supabase project cannot be built from the migration files (HIGH)

**Error.** Running `supabase db push` on an empty project fails in three places, so a new environment (test, staging, disaster recovery, a new developer) cannot be created from the repository:
1. `supabase/migrations/002_add_username_phone_to_profiles.sql` is listed **first** and does `ALTER TABLE public.profiles`, but `profiles` is only created by the baseline migration. The file's header also says "PREPARED — DO NOT DEPLOY without explicit review".
2. `supabase/migrations/20260929130000_028_stock_transfers_backend.sql` fails with `function public.has_business_permission(uuid, uuid, unknown) does not exist`.
3. `20260929210000_029a`, `029b` and `029c` began with a hidden UTF-8 byte-order mark (bytes EF BB BF, written by Windows PowerShell's UTF-8 option), which made `supabase db push` fail with `syntax error at or near ""` at statement 0. The three bytes were removed on 2026-09-30 in the working tree; make sure future migrations are saved as UTF-8 **without** BOM and consider a check that rejects a BOM.

**Why it happens.**
1. `002` has no timestamp prefix like the others, so the CLI sorts it before `20260924134931_baseline…`. The baseline's `profiles` table has **no `username` or `phone` columns** (nor the `username_format` / `phone_e164_format` constraints), yet the sign-up form sends both, so the columns are needed on a fresh install — but only after the baseline.
2. `028` calls a **three-argument** `has_business_permission(business_id, user_id, 'transfers.view')` (lines 74, 84 and 118; the same pattern likely appears elsewhere in the file), but the only function defined (migration 020) takes **two** arguments: `(p_business_id uuid, p_permission_code text)`, using `auth.uid()` internally. The transfer RPCs therefore also cannot work as written. This suggests `028` was never applied to a clean database, or the live database has drifted from the files.

**How it should work.** Applying `supabase/migrations/*` in order to an empty project succeeds with no manual steps and produces a schema in which sign-up (with username and phone) works and the transfer functions exist and are callable. The live project's migration history stays consistent.

**Files to look at.** `supabase/migrations/002_add_username_phone_to_profiles.sql`, `20260924134931_baseline_after_phase_1a.sql` (`profiles` table, `handle_new_user`-style triggers), `20260924150225_020_auth_membership_role_foundation.sql` (definition of `has_business_permission(uuid, text)` and the `transfers.view` / `transfers.manage` permission codes), `20260929130000_028_stock_transfers_backend.sql`, `supabase/legacy_migrations/`, `supabase/backups/`.

**What needs fixing.** Antigravity decides, but must be careful about the live database: first find out which migrations the live project has actually recorded (`supabase migration list`) and whether the live database has a three-argument `has_business_permission`. Then choose a safe route, for example: give the username/phone columns a correctly ordered, idempotent migration (`ADD COLUMN IF NOT EXISTS`, constraints guarded), and correct the permission calls in the transfer code to the two-argument form (or add a deliberate three-argument overload). Do not rename or rewrite a migration the live project has already applied; add a new one instead.

**Verify.** On an empty Supabase project: `supabase db push` completes with no manual steps; sign-up with username and phone succeeds; a user with `transfers.manage` can call the transfer functions and a user without it cannot. Then run `RUN_TESTS.bat`.

---

## TS-15 — Retrying a sale with the same idempotency key fails with a raw database error (HIGH) — *found by the automated run (DB-11)*

**Error.** Calling `complete_sale` twice with the same `idempotency_key` does not return the original sale. The second call fails with `duplicate key value violates unique constraint "idx_sales_business_idempotency"`. In the app this means: a payment that times out on the network and is retried shows an error even though the sale was recorded.

**Why it happens.** In `complete_sale` (migration 029b lines ~42–50, and the earlier copy in 026) the replay check is written as `select * into v_existing_sale …; if v_existing_sale is not null and v_existing_sale.status = 'completed' then return … replay …`. In PL/pgSQL a **record is "NOT NULL" only when every column in it is non-null**. A `sales` row normally has NULL columns (`customer_id`, `note`, `held_at`, …), so the condition is false, the replay branch is skipped, and the function goes on to `INSERT`, which the unique index rejects. No second sale or second stock deduction happens (the index protects that); the client just gets an error instead of the original result.

**How it should work.** Same business + same idempotency key → return the original sale (`success: true`, `is_idempotent_replay: true`, same `sale_id` and `sale_number`) without inserting anything or touching stock. Define what happens if the earlier row is not `completed` (for example `held`).

**Files to look at.** `supabase/migrations/20260929210001_029b_complete_sale.sql` (lines ~42–50), `20260929080000_026_server_authoritative_sales_tax_engine.sql` (earlier copy), `20260929210002_029c_hold_funcs_grants.sql` (search for the same `record is not null` pattern in the hold functions), `lib/features/sales/data/sales_repository.dart` and `lib/features/sales/presentation/widgets/new_sale_view.dart` (how the idempotency key is created and whether it is reused on retry).

**What needs fixing.** New migration (do not edit 029b): use `FOUND` after the `SELECT … INTO`, or test `v_existing_sale.id IS NOT NULL`. Search every function in the migrations for the same `<record> is not null` mistake. Confirm the client generates one key per checkout attempt and re-sends the same key on retry.

**Verify.** Integration case `DB-11`.

---

## TS-16 — Framework exceptions when using several screens; some screens then break each other (HIGH) — *found by the automated screen crawl*

**Error.** The crawl of every sidebar page and its controls raised these Flutter errors (87 failing cases, but only about 9 distinct problems):
1. **"Incorrect use of ParentDataWidget"** on the **Purchasing** page (opening it from the sidebar or the Overview shortcut).
2. **"RenderFlex children have non-zero flex but incoming width constraints are unbounded"** on **Insights › Inventory Health** (after pressing "Stock Count" from Insights).
3. **`!semantics.parentDataDirty` assertion** (`object.dart:5705`) repeating on every screen visited afterwards: AI Studio, Automations, Catalog Manager, Collections, Brands, Attributes, Settings. It looks like a follow-on of (2): once a layout error occurs the render/semantics tree stays broken until the view is rebuilt. Because of this, those later screens **were not reliably tested in that run**.
4. **"Looking up a deactivated widget's ancestor is unsafe"** (about 20 cases) on Attributes, Collections, Brands, AI Studio, Insights, Settings and Automations navigation, i.e. code uses a `BuildContext` after its widget was removed.
5. Related (Purchasing): `PurchasingPage._loadOrders` fails with `PostgrestException … Could not find the table 'public.purchase_orders' (PGRST205)`. No migration creates that table.

**Why it happens.** (1) an `Expanded`/`Flexible`/`Positioned` placed under a parent that does not accept it; (2) a `Row`/`Column` with an `Expanded`/`Flexible` child inside a horizontally unbounded parent (for example a horizontal scroll view or an unconstrained Row); (4) probably `Theme.of` / `ScaffoldMessenger.of` / `Navigator.of` / a tooltip overlay used in an async callback after `dispose`; (5) the Purchasing UI was built ahead of its backend (see TS-06).

**How it should work.** No framework exception on any screen, including when the user switches pages quickly. Screens whose backend does not exist show an honest empty/"coming soon" state instead of querying a missing table.

**Files to look at.** `lib/features/purchasing/presentation/**` (esp. `purchasing_page.dart` and its widgets), `lib/features/insights/presentation/**` (Inventory Health view and the "Stock Count" link), `lib/features/catalog/presentation/**`, `lib/features/settings/presentation/pages/settings_page.dart`, `lib/features/ai_studio/presentation/**`, `lib/features/automations/presentation/**`, `lib/core/widgets/threadstock_tooltip.dart` (overlay/tooltip code is a common source of "deactivated widget" lookups), `lib/app/shell/app_shell.dart`. **The next full run's report now prints the exact `[at lib/…:line]` for each exception**, so use it to jump straight to the code; you can also open each screen in a debug build and read the console.

**What needs fixing.** Fix the parent/constraint mistakes, guard async work with `mounted`, and stop the Purchasing page from querying a table that does not exist (product decision, see TS-06). Do not hide the errors by catching them.

**Verify.** Full suite: the "Not working" list contains no "Unhandled framework exception" groups, and the screens after Insights (AI Studio, Automations, Catalog Manager, Collections, Brands, Attributes, Settings) are actually exercised.

---

## TS-17 — GST registration cannot be turned on from the app (HIGH, product gap) — *found by DB-21*

**Error.** Nothing in the app sets `business_commerce_profiles.gst_registered` or `gstin`. A business created through the app is therefore always "not registered", and the server tax engine (migration 026) charges **0 % tax on every sale**. Only editing the database by hand can enable GST.

**Why it happens.** The onboarding commerce step writes sales channels, payment terms and tax system only (`onboarding_repository.dart`, commerce upsert). The Settings screens mention GSTIN in text but have no field that saves it. The tax engine correctly refuses to charge tax for unregistered businesses, so the missing UI silently disables tax.

**How it should work.** An owner can declare the business GST-registered and enter a valid GSTIN (format-validated) during onboarding or in Settings → Taxes & Currency; the value is saved to `business_commerce_profiles` (the table already enforces `gstin` when `gst_registered` is true) and sales then show and charge tax (see TS-01).

**Files to look at.** `lib/features/onboarding/data/onboarding_repository.dart` (commerce step), `lib/features/onboarding/presentation/pages/onboarding_page.dart` (commerce step UI, "TAX INTELLIGENCE"), `lib/features/settings/presentation/widgets/taxes_currency_view.dart`, `lib/features/settings/data/business_profile_repository.dart`, `supabase/migrations/20260924134931_baseline_after_phase_1a.sql` (table and `commerce_gstin_required_when_registered` constraint), `lib/features/sales/data/sales_repository.dart` (`loadInvoiceData` reads the flag).

**What needs fixing.** Needs a product decision on where the switch lives and how it is validated. Note for testers: when writing to this table, `preferred_payment_terms` is NOT NULL, so use an `UPDATE` (the automated test now does).

**Verify.** Integration case `DB-21` runs the GST checks once a business can be registered (the test switches it with an UPDATE if row-level security allows it).

---

## Status of the automated run (as of 2026-09-30 08:15)

* The full end-to-end run now works: sign-up, all onboarding steps, dashboard, crawl of every sidebar page (557 cases in ~20 minutes) and the 23 database checks.
* **Database checks: 20 passed, 1 failed (DB-11 → TS-15), 2 inconclusive because of test setup (DB-21 → TS-17, DB-23 cross-business check now fixed and will run next time).** This includes the tax quote, sale completion with ledger row, oversell, untracked product, sale numbers, discounts, hold-and-complete, stock counts and the signed-out access checks: all passed.
* **Screen crawl: 211 working, 42 to check, 87 failing (~9 distinct problems, TS-16), 217 skipped** (mostly "control disappeared after the screen changed", which the test now retries).
* The screen crawl now restarts the app view after a framework error, so one broken screen no longer hides the ones after it. Re-run to get a clean picture of the screens after Insights.

### Controls that showed no reaction (verify by hand; some are legitimate no-ops)
Overview: notifications bell, "All Logs", "My Tasks", "Mentions", "Mark all as read", "Brands" shortcut · Inventory: "Bulk Update", icon buttons in the toolbar, "Adjustments", "Import Inventory" links · Inventory › Damaged Stock: "Trigger Markdown Plan" · Inventory › Collections: two icon buttons and "Collections" · Sales › New Sale: "Clear All" · Transfers: status tabs "All / In Transit / Pending / Draft" (may be fine with zero data) · Suppliers: "Purchase Orders", "Documents", "Compliance", "Activity Log" tabs · Settings: "Business Profile", "Team Directory", a location row, and the Roles & Permissions tabs and role cards ("Permissions", "Users", "Locations", "Activity Log", Owner / Admin / Store Manager / Sales Associate / Warehouse Staff).

---

## TS-18 — The Import Inventory wizard never creates products or stock (HIGH)

**Error.** A user uploads a valid CSV/XLSX, maps the columns, validates the rows and presses Import. The app shows "Import job created for <file> (N rows). Confirm sync after review." — but **no products, variants, prices or stock appear** in Inventory, and there is nothing in the app that can "confirm the sync". The progress line under the button also shows a hard-coded "… / 2,315 rows" that has nothing to do with the file. The **Review & Import screen itself is fake**: `review_import_view.dart` (around lines 236–262) always shows source file "ThreadStock_Inventory_Jan2027.xlsx", target location "Primary Facility (Zone A)", "Total Rows in File 2,456", "Mapped Columns 10 of 11", "Valid Rows 2,315", "Rows with Warnings 98" and "Invalid Rows (Skipped) 43", whatever file was uploaded.

**Why it happens.** `review_import_view.dart` `_handleImport` (around lines 791–900) only inserts one header row into `inventory_import_jobs` (`status: 'pending_review'`, `accepted_rows: 0`, `rejected_rows: 0`, plus the column mapping). It never writes the rows (`inventory_import_rows` is never used anywhere in `lib/`), never calls any function that creates products, and no database function or migration processes a `pending_review` job. The progress text `'${(_importProgress * 2315).toInt()} / 2,315 rows'` is a fixed number (about line 654), which also breaks the "no fake data" rule.

**How it should work.** After the user confirms, every valid row is turned into real inventory, atomically and auditable:
* rows are grouped into products by Product Name; each SKU becomes a variant (Color / Size from the row); category, brand/supplier and location are matched by name and created or mapped when missing (or the user is asked);
* cost and retail price are stored in minor units; opening quantity per location is recorded through the inventory ledger (an append-only `stock_in`-style event), never by writing balances directly;
* rows with errors are skipped and listed; the job records real `accepted_rows` / `rejected_rows` and the row-level errors (`inventory_import_rows`);
* re-running the same file does not duplicate products (SKU already exists → update or skip, a decision to make);
* the progress bar and counts reflect the real file; the permission `inventory.import` is enforced server-side; the import is a single database function (or a batched, resumable job) rather than many client inserts.

**Files to look at.** `lib/features/inventory/presentation/widgets/review_import_view.dart`, `validate_rows_view.dart` (row rules), `map_validate_view.dart`, `upload_file_view.dart`, `lib/features/inventory/presentation/pages/inventory_page.dart` (wizard wiring), `lib/features/inventory/data/inventory_file_parser.dart` and `lib/features/inventory/domain/models/inventory_import_draft.dart` (parser and column mapper, working), `lib/features/inventory/data/product_repository.dart` (`publishProduct` / `createVariant` show how products are created today), `supabase/migrations/20260924134931_baseline_after_phase_1a.sql` (`inventory_import_jobs`, `inventory_import_rows`), `20260924162924_021_granular_permission_enforcement.sql` (import policies and the `inventory.import` permission), `20260925070000_022_inventory_operations_foundation.sql` (ledger and balance rules to reuse).

**What needs fixing.** Antigravity decides the design (server function versus client loop, how to match/create categories, suppliers and locations, duplicate-SKU policy). Keep the wizard's steps and the parser as they are (they work). Do not touch the sales, tax or stock-count code.

**Acceptance test data (already in the repo).** `docs/sample_data/ThreadStock_Sample_Inventory_Import.xlsx` (and an identical `.csv`): 118 variant rows, 14 products, 9 categories, 2 locations ("Main Store", "Central Warehouse"), 10 suppliers, **2,203 units**, stock value **₹26,58,970 at cost** and **₹68,47,297 at retail**, 24 rows with quantity 4 or less (5 of them with quantity 0); Main Store holds 1,549 units in 82 rows and Central Warehouse 654 units in 36 rows. Both files pass the app's own parser and validation with **118 valid rows, 0 errors, 0 warnings, 13 of 13 columns auto-mapped**. After a correct import the Inventory screen should show 14 products / 118 variants and the totals above (per location as assigned in the file).

**Automated tests.** `integration_test/suites/import_suite.dart` (cases IMP-01 to IMP-13) drives the real wizard with the sample file (a stand-in file picker, no Windows dialog): IMP-01 sample parses; IMP-02 to IMP-04 upload, mapping and validation with 118 rows; **IMP-05 fails today** (fake numbers on the Review screen); IMP-06 Start Import; IMP-07 job row recorded; **IMP-08 fails today** (no products/variants/stock created); IMP-09 CSV twin; IMP-10 bad rows are flagged; IMP-11 to IMP-13 empty / unsupported / corrupt files show a clear message. When TS-18 is fixed, IMP-05 and IMP-08 must pass.

**Verify.** Import the sample file in a fresh test business; check the counts and totals above; import it again and confirm no duplicates; import a file with a bad row (missing SKU, negative quantity) and confirm only that row is rejected and reported; confirm the ledger has one entry per row with stock and that the progress display shows the real row count.

---

## Priority order

1. **TS-01** tax quote wiring together with **TS-17** (without a way to register for GST, TS-01 has no visible effect), **TS-15** idempotent retry, **TS-16** framework exceptions, and **TS-14** fresh-install migrations (a new environment cannot be created at all today)
2. **TS-13** triage the 65 failing existing tests (a red baseline hides regressions), **TS-12** fail-closed permissions, then **TS-10** run the full suite and triage anything Not working (may add Critical items)
3. **TS-18** import wizard that creates nothing (a core feature; test file in `docs/sample_data/`), **TS-06** fake screens and unconnected transfers (product decision needed first)
4. **TS-02**, **TS-03**, **TS-04**, **TS-11** stock-count correctness, permissions, refunds, tax-rule lookup (each needs a small design decision and a new migration)
5. **TS-05** dead buttons (after TS-06 so you do not wire fake screens)
6. **TS-07**, **TS-08** repository fallbacks and currency
7. **TS-09** fonts (broad, low risk if done mechanically; do last to avoid merge pain)
8. Optional maintainability: the largest files (`new_sale_view.dart` 6.5k lines, `app_shell.dart` 5.4k, `create_new_product_view.dart` 5.3k, `onboarding_page.dart` 4.9k, `settings_page.dart` 4.3k) — split only when a fix above forces you to touch them; do not refactor for its own sake.

## Left alone (so nobody "fixes" them by accident)

* Login, sign-up, forgot-password and OTP screens passed every automated check; do not change them.
* Tax engine rounding (half-up per line, discount before tax) and discount allocation (largest remainder) are correct as designed.
* The append-only inventory ledger, RLS policies, tenant isolation and permission checks are working as designed; only extend them.
* Sale numbering (advisory lock + max of existing numbers) is now correct; do not rewrite it.

## Definition of done

* `flutter analyze` has no new issues (and the two unused tax helpers are gone because they are used).
* `flutter test` is fully green (or every remaining failure is a documented, accepted exception).
* `RUN_SMOKE_TEST.bat` stays 19/19 (or higher) with 0 failures.
* The full suite report has 0 **Not working**; each remaining **Check** is explained.
* A new migration (if any) applies cleanly on top of 029c on an empty project and on a copy of real data, and ends with an invariant block that passes.
* Antigravity's return message lists, per finding: decision, files, what was left alone, tests run.
