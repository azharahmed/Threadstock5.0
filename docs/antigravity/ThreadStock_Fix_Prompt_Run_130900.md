# ThreadStock — Fix Prompt from automated test run 2026-09-30 13:09

Source report: `test_reports/run_20260930_130900/report.html` (full run against a separate Supabase test project). Companion document: `docs/antigravity/ThreadStock_Fix_Brief.md` (older, wider brief: TS-01 to TS-18). This prompt covers **only what this run proves**.

---

## 0. What this run showed

| Area | Result |
|---|---|
| Startup, sign-up form, onboarding (all steps) | **All passed** |
| Database business rules DB-01 … DB-23 (sales, tax quote, discounts, idempotent retry, hold/complete, stock adjust, damaged stock, stock counts, GST sale, signed-out access, cross-business access) | **23 of 23 passed** |
| Inventory import wizard (IMP-01 … IMP-13) | 10 passed, **2 failed, 1 warning** → real bugs (F-01, F-02, F-03) |
| Screen crawl of every sidebar page and its controls (624 cases in this run) | 268 working, **4 failed** (2 real bugs, F-04 and F-05), **82 "no visible reaction"** (F-06), 218 skipped |

Compared with the previous run: the idempotent-retry failure (old TS-15) and the GST/second-user database checks now pass; the cascade of framework errors after Insights and the "deactivated widget" errors did not reproduce. **Do not touch anything in the "working" rows.**

---

## 1. THE PROMPT (copy everything in this box to Antigravity)

```text
You are working in the ThreadStock repository (Flutter Windows desktop app + Supabase/Postgres backend).
Read ./AI_AGENT.md and ./SKILL.md first and follow them. Then read the attached fix prompt
(docs/antigravity/ThreadStock_Fix_Prompt_Run_130900.md) completely. For background you may also skim
docs/antigravity/ThreadStock_Fix_Brief.md (TS-18 describes the import wizard in more detail).

Each finding (F-01 ... F-06) is written in this order: Error -> Why it happens -> How it should work ->
Files to look at -> What needs fixing -> How to verify. The prompt describes the PROBLEM and the DESIRED BEHAVIOUR.
YOU decide the implementation; record your reasoning. Where a finding says "needs decision", choose what best
matches AI_AGENT.md.

HARD RULES (do not break other functionality)
1. Change the minimum needed. No refactors, renames, reformatting or drive-by edits. Do not touch code that a
   finding does not require. Leave every "working" area in section 0 alone (sales, tax, stock, stock counts,
   permissions, onboarding, login, sign-up).
2. Backend: change Supabase/Postgres ONLY if the finding cannot be solved in Flutter. Never edit an existing
   migration; add a new one, numbered after the latest, idempotent, saved as UTF-8 WITHOUT a byte-order mark,
   ending with a DO $$ invariant block. Keep existing RPC names, argument shapes and return shapes unless you
   update every caller in the same change. Do not weaken RLS, permission checks, tenant isolation or the
   append-only inventory ledger. Stock quantities must only change through the ledger functions.
3. Never add fake data, decorative AI, dead buttons or placeholder toasts (AI_AGENT.md section 2).
4. After each finding run `flutter analyze` (no new issues) and `flutter test` (the current baseline is
   507 passing / 65 failing, see docs/antigravity/existing_test_failures.txt; do not make it worse).
5. Verify with the automated suite where the finding names test ids. If a test is wrong (not the app), fix the
   TEST and say so. Do not weaken an assertion just to get a green run.
6. Work in the order in section 8. Commit nothing until I say so.

WHAT TO RETURN (one block per finding)
- Decision made and why (and options rejected)
- Files changed (and any new migration file)
- What you deliberately did NOT change
- Tests run and results (name the test ids)
- Risks or follow-ups you noticed
```

---

## F-01 — Import Inventory creates no products, variants or stock (HIGH) — test **IMP-08 FAILED**

**Error.** Importing the sample file (118 rows, 14 products) finishes with a success message, yet the database contains **0 of 14 products, 0 of 118 variants and 0 of 2,203 units** afterwards. The Inventory screen stays empty.

**Why it happens.** `_handleImport` in `review_import_view.dart` (about lines 791–900) only inserts one row into `inventory_import_jobs` (`status: 'pending_review'`, `accepted_rows: 0`, `rejected_rows: 0`, plus the column mapping). It never stores the rows (`inventory_import_rows` is unused in `lib/`), never calls a function that creates products, and no migration processes a `pending_review` job. The success text says "Confirm sync after review", but no such step exists in the app.

**How it should work.** After the user confirms, every valid row becomes real inventory in one auditable operation: rows are grouped into products by Product Name; each SKU becomes a variant (Color and Size from the row); category, supplier and location are matched by name and created or mapped when missing; cost and retail price are stored in minor units; opening quantity per location is written **through the inventory ledger** (a `stock_in`-style entry), never by writing balances directly; rows with errors are skipped and reported; the job records real `accepted_rows` / `rejected_rows` and row-level errors; importing the same file twice does not create duplicates (decide: update or skip existing SKUs); the `inventory.import` permission is enforced on the server.

**Files to look at.** `lib/features/inventory/presentation/widgets/review_import_view.dart`, `validate_rows_view.dart`, `map_validate_view.dart`, `upload_file_view.dart`, `lib/features/inventory/presentation/pages/inventory_page.dart`, `lib/features/inventory/data/inventory_file_parser.dart` and `domain/models/inventory_import_draft.dart` (parser and column mapper: working, leave them), `lib/features/inventory/data/product_repository.dart` (how products and variants are created today), `supabase/migrations/20260924134931_baseline_after_phase_1a.sql` (`inventory_import_jobs`, `inventory_import_rows`), `20260924162924_021_*.sql` (import policies, `inventory.import`), `20260925070000_022_*.sql` (ledger and balance rules to reuse).

**What needs fixing.** Needs decision: a single database function that processes a job atomically (recommended for consistency and permission checks) versus a client-side loop; how to match/create categories, suppliers and locations; duplicate-SKU policy. Keep the wizard steps and the parser as they are.

**How to verify.** Automated: `IMP-08` must pass (14 products, 118 variants, 2,203 units) and `IMP-07` must show accepted rows = 118. Manual: import `docs/sample_data/ThreadStock_Sample_Inventory_Import.xlsx` into a fresh business; the Inventory list should show 14 products / 118 variants; stock value **₹26,58,970 at cost**, **₹68,47,297 at retail**; Main Store 1,549 units (82 rows), Central Warehouse 654 units (36 rows); importing it again must not duplicate anything; a file with a bad row (missing SKU) must reject only that row.

---

## F-02 — The Review & Import screen shows made-up numbers (HIGH) — test **IMP-05 FAILED**

**Error.** On the last wizard step the summary always reads: source file "ThreadStock_Inventory_Jan2027.xlsx", target location "Primary Facility (Zone A)", "Total Rows in File 2,456", "Valid Rows 2,315", "Rows with Warnings 98", "Invalid Rows (Skipped) 43", "Mapped Columns 10 of 11", whatever file was uploaded. The progress line during import also shows a fixed "… / 2,315 rows". The real file was `ThreadStock_Sample_Inventory_Import.xlsx` with 118 valid rows.

**Why it happens.** Hard-coded strings in `review_import_view.dart` (summary rows around lines 236–262; progress text around line 654) instead of values from `widget.draft` and the validation result.

**How it should work.** Every number and name on that screen comes from the uploaded file and the validation step: real file name, real total rows, valid / warning / invalid counts from the same rules as the Validate Rows step, "mapped columns N of M" from the actual mapping, the real target location, and progress counts based on the real rows.

**Files to look at.** `lib/features/inventory/presentation/widgets/review_import_view.dart`; the counting rules in `validate_rows_view.dart` (`_buildRowsFromDraft`) so both screens agree, preferably by sharing one function.

**What needs fixing.** Replace every literal with real values; if the wizard needs the validation counts, pass them forward from the previous step or recompute with a shared helper. Remove the fixed "2,315" from the progress text.

**How to verify.** `IMP-05` must pass (shows `ThreadStock_Sample_Inventory_Import.xlsx` and 118 rows, and none of the made-up values). Also import the CSV with bad rows (see `IMP-10`) and check the Review counts (1 valid, 1 warning, 3 errors).

---

## F-03 — An import job is recorded but never processed (MEDIUM) — test **IMP-07 warning**

**Error.** The job row is created with the right `total_rows` (118), but `accepted_rows = 0`, `rejected_rows = 0` and status `pending_review` stays forever.

**Why it happens.** Same cause as F-01; nothing consumes the job.

**How it should work.** The job moves through real states (for example `pending_review → processing → completed / completed_with_errors / failed`) with real counts, and the user can see the result (and history) in the "Previous Imports" area of the Upload step.

**Files to look at.** Baseline migration (`inventory_import_jobs` status check constraint), `upload_file_view.dart` ("Previous Imports History" section), `review_import_view.dart`.

**What needs fixing.** Solve together with F-01. Keep the status values inside the existing check constraint or add a migration that extends it.

**How to verify.** After F-01, `IMP-07` reports no warning (accepted rows = 118).

---

## F-04 — Purchasing page raises "Incorrect use of ParentDataWidget" (HIGH) — tests **Overview › Purchasing, NAV-Purchasing, Purchasing/field/Search PO… FAILED** (root cause located)

**Error.** Opening Purchasing (sidebar or Overview shortcut) throws a Flutter framework exception ("Incorrect use of ParentDataWidget", repeated dozens of times) and the page keeps re-raising it while it is visible.

**Why it happens.** In `lib/features/purchasing/presentation/pages/purchasing_page.dart`, `_buildTh` (lines ~1246–1280) creates the header label as a `Flexible`, then for the headers "PO Number", "Supplier", "Destination", "ETA" and "Status" **wraps that `Flexible` inside a `ThreadStockTooltip`** and places the result in a `Row`. A `Flexible` must be a *direct* child of the `Row`/`Column`; here its parent is the tooltip widget, so Flutter reports the ParentData error (the table header is built at lines ~905–911).
Related but separate: the page also queries a table that does not exist: `PurchasingPage._loadOrders` fails with `PostgrestException … Could not find the table 'public.purchase_orders' (PGRST205)`.

**How it should work.** The header row lays out without any framework exception, tooltips still work, and the Purchasing page either shows real purchase orders from an existing table or an honest empty state (see `TS-06` in the older brief: Purchasing is a prototype without a backend).

**Files to look at.** `lib/features/purchasing/presentation/pages/purchasing_page.dart` (`_buildTh`, header row ~905–911, `_loadOrders`), `lib/core/widgets/threadstock_tooltip.dart` (`ThreadStockTooltip.fromKey`), `lib/features/purchasing/presentation/widgets/po_10482_detail_view.dart` (lines ~966 and ~1027 also return `Expanded` from helper methods: check where they are placed), `lib/app/shell/app_shell.dart` (creates `PurchasingPage`, ~line 753). Search the rest of `lib/` for the same pattern (a tooltip or other wrapper around `Expanded` / `Flexible` inside a `Row` or `Column`).

**What needs fixing.** Put the tooltip around the `Text` (inside the `Flexible`), not around the `Flexible`; check the other helpers named above; decide what the page shows while no `purchase_orders` table exists (empty state versus creating the table: needs decision, do not invent orders).

**How to verify.** Automated: the three Purchasing cases pass and the run report has no "Unhandled framework exception" groups. Manual: open Purchasing in a debug build and watch the console: no exception.

---

## F-05 — Insights › Report Studio table throws a layout exception (HIGH) — test **Insights › Inventory Health / Stock Count FAILED** (file and line from the run)

**Error.** Pressing the "Stock Count" shortcut in Insights (which opens the Report Studio table) throws "RenderFlex children have non-zero flex but incoming width constraints are unbounded", followed by "RenderBox was not laid out…" errors, at `lib/features/insights/presentation/widgets/report_studio_view.dart:1014:32` and `:1001:23`.

**Why it happens.** Around lines 988–1030 the table sits in a `SingleChildScrollView(scrollDirection: Axis.horizontal)` whose child is a `ConstrainedBox` that sets **only `minWidth`** (`max(constraints.maxWidth, 860)`). A horizontal scroll view gives unbounded width, `minWidth` does not bound it, and the `Column` below contains a header `Row` made of `Expanded(flex: …)` children, which need a bounded width.

**How it should work.** The table is at least 860 px wide, scrolls horizontally when the window is narrower, and lays out without exceptions.

**Files to look at.** `lib/features/insights/presentation/widgets/report_studio_view.dart` (~lines 985–1100). The same "horizontal scroll + minWidth-only ConstrainedBox" structure exists in: `forecast_accuracy_view.dart`, `lib/features/inventory/presentation/pages/inventory_page.dart`, `lib/features/sales/presentation/pages/sales_page.dart` (3 places), `lib/features/sales/presentation/widgets/customers_view.dart`, `lib/features/settings/presentation/widgets/system_integration_sync_view.dart`. These did not fail in this run, but check whether they contain `Expanded`/`Flexible` rows in the same position.

**What needs fixing.** Give the scrolled content a definite width (for example a `SizedBox(width: max(constraints.maxWidth, 860))` instead of a min-only constraint) and re-check the other six files for the same mistake. Change nothing else in those screens.

**How to verify.** Automated: `Insights › Inventory Health/tappable/Stock Count` passes; no "non-zero flex" group in the report. Manual: open Insights, press the shortcut, shrink and widen the window.

---

## F-06 — Controls that show no reaction when pressed (MEDIUM, needs triage) — 82 warnings

**Error.** The crawler pressed each control and saw nothing change (no new text, dialog, menu, route or snackbar). Some are legitimate (filters over empty data), some look genuinely dead. Nothing crashed.

**Why it happens.** Unknown per control: missing handler, handler that does nothing visible, feature not built, or a filter with no data. Some overlap the older dead-button list (`TS-05`).

**How it should work.** Every control either does something the user can see, is disabled with a reason, or is removed (AI_AGENT.md section 2).

**Triage list (from the report; verify each by reading the handler):**

| Screen | Controls with no visible reaction | Probably |
|---|---|---|
| Overview | notifications bell, "All Logs", "My Tasks", "Mentions", "Mark all as read" (`lib/app/widgets/activity_drawer.dart`) | check, maybe dead |
| Suppliers | tabs "Purchase Orders", "Documents", "Compliance", "Activity Log" | check, likely unbuilt |
| Suppliers (empty) | "All Suppliers / 0", "Active / 0", "Inactive / 0", "Preferred Network / 0", pager "1", "2" | probably fine with no data |
| Transfers (empty) | status tabs "All / In Transit / Pending / Draft / Completed" | probably fine with no data |
| Catalog Manager, Collections, Brands, Attributes (shared header) | "Categories", "Collections", two icon buttons (icon codes f792, f7c4) | check: these repeat on every catalog page |
| Sales | tabs "All Sales", "Returns", "Exchanges" | "Returns/Exchanges" tie to the missing refund flow (`TS-04`) |
| AI Studio | "7 Days", "30 Days", "60 Days", "90 Days" | probably fine without data; confirm they change the request |
| Inventory | "Bulk Update", toolbar icon (icon code e158), "Adjustments", "Import Inventory" sub-links, Damaged Stock "Trigger Markdown Plan", Collections tab icons | check |
| Automations | "Edit Flow", "Save Draft" | check, likely dead |
| Settings | "Business Profile", "Team Directory / 24 STAFF" (a fixed "24 STAFF" also looks like sample data), the location row, Roles & Permissions tabs "Permissions / Users / Locations / Activity Log" and the role cards (Owner / Admin / Store Manager / Sales Associate / Warehouse Staff, with fixed counts such as "2 active", "3 active") | check; the fixed counts look like sample data |
| Sales › New Sale | "Clear All" (cart is empty in the test) | probably fine |

**Files to look at.** Search the label text in `lib/`; the shell is `lib/app/shell/app_shell.dart`, the drawer `lib/app/widgets/activity_drawer.dart`, Suppliers `lib/features/suppliers/presentation/**`, Settings `lib/features/settings/presentation/**`, Automations `lib/features/automations/presentation/**`.

**What needs fixing.** For each control decide: wire it up, disable it visibly with a reason, or remove it. Do not add placeholder toasts. If a label shows a hard-coded count ("24 STAFF", "2 active"), replace it with real data or remove it.

**How to verify.** Re-run: the "no visible reaction" list should shrink to controls that are legitimately inert (filters over empty data), which you list in your reply.

---

## 7. Coverage notes (so nobody over-trusts a green run)

* 218 crawl cases were skipped: 168 because the control was gone after a previous press changed the screen (typical inside dialogs and multi-step panels such as "Inventory › Filters", "Settings › Integrations", "Overview › Add Product"), 39 read-only fields, 12 controls deliberately not pressed (sign out, upload, print, export, share).
* Buttons that trigger Windows dialogs, printing or e-mail are not exercised.
* The crawl proves "no crash and something happened", not "correct outcome"; only the database (DB-*) and import (IMP-*) suites assert exact values.
* Not covered by any test yet: refunds/returns (none exist), GST registration screen (none exists), Purchasing and Transfers data (no backend wired).

## 8. Priority order

1. **F-01, F-02, F-03** (import wizard; one feature, fix together; `IMP-05`, `IMP-07`, `IMP-08` are the acceptance tests)
2. **F-04, F-05** (framework exceptions; small, precisely located)
3. **F-06** (triage of inert controls; do after F-04 so Purchasing is not judged while broken)

## 9. Definition of done

* `IMP-01 … IMP-13`, `DB-01 … DB-23` and all crawl cases pass; the crawl report has no "Unhandled framework exception" and its remaining "no visible reaction" items are explained.
* `flutter analyze` shows no new issues; `flutter test` is no worse than 507 passing / 65 failing.
* Any new migration applies cleanly on an empty project and on a copy of real data and ends with an invariant block that passes; saved without a byte-order mark.
* Your reply lists, per finding: decision, files, what was left alone, tests run.
