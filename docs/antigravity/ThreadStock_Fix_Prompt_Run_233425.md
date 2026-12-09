# ThreadStock – Fix Prompt for Test Run 20261001_233425

Source report: `test_reports/run_20261001_233425/report.html`
Result: 879 cases – 600 passed, 7 failed, 74 warnings, 198 skipped.
Good news: the run reached the end for the first time. All 155 layout/overflow cases passed, Suppliers duplicates and Add Supplier work, Team lists the employees, a Store Manager can remove members, `delete_my_account` exists and correctly refuses an owner who still has active members, NAV-Customers no longer crashes.
Of the 7 failures, 4 were test mistakes (already fixed on the test side). What remains for you is below.

---

## 0. PROMPT TO PASTE INTO ANTIGRAVITY

You are continuing work on **ThreadStock** (Flutter Windows desktop + Supabase) at `D:\Threadstock5.0`. A new automated run proved the remaining problems below. For each: error → why → expected → files → fix → verify. You make the final design decision.

### Guardrails (non-negotiable)
1. Do not break working features. Run `flutter analyze` and the unit tests before and after (baseline 502 passing / 70 failing; never add failures).
2. Backend changes only when needed. **Never edit an existing migration.** New numbered migrations only, UTF-8 without BOM, idempotent, RLS on every new table, permissions through `has_business_permission(uuid, text)`, ending with an invariant `DO $$ ... $$` block.
3. No fake success toasts, no placeholder text, no developer wording shown to users. A control either works or is hidden / honestly disabled with a user-friendly reason.
4. Keep the existing design system. No new packages unless unavoidable.
5. Do not edit test files; if you think a test is wrong, tell me.

### Priority order
H-17 → H-11 → H-13 → H-14 → H-15 → H-16. (H-12 is fixed: no overflow in run 20261002_014851.)

---

## H-11 Purchase order can be confirmed with 0 line items (PUR-04)

**Error**: on Purchasing → Create PO, with no items added, pressing **Create PO** opens the dialog "Send PO for 0 items (0 subtotal) to Indigo Mills. Estimated Total: ₹13,908" and offers **Create PO**. The total is made of freight and taxes only.

**Why**: the submit handler does not validate that at least one line exists, and shipping/tax are computed on an empty cart.

**Expected**: Create PO and Save Draft are refused with an inline message ("Add at least one item") when there are no lines. Quantity must be > 0 and unit cost ≥ 0. Freight and taxes are not charged on an empty order. A confirmed PO is saved to `purchase_orders` + lines and appears in the Purchasing list.

**Files**: `lib/features/purchasing/presentation/widgets/create_purchase_order_view.dart`, the purchasing repository, `purchase_orders` migration / RPC.

**Fix**: add validation before the confirm dialog; disable the buttons (with tooltip) until a line exists; make the totals show ₹0 while empty. Also validate server-side in the create RPC.

**Verify**: PUR-04, PUR-05.

---

## H-12 Overflow: product row in Inventory

**Error**: `A RenderFlex overflowed by 12 pixels on the right` at `lib/features/inventory/presentation/widgets/inventory_products_view.dart:3674:18` (a product card, e.g. "Cotton Boxer Pack 179").

**Fix**: wrap the Row's long children in `Expanded`/`Flexible`, add `maxLines` + `TextOverflow.ellipsis`, or use `Wrap`. Do not shrink fonts globally.

**Verify**: layout suite (LAY-*), Inventory with real product names at 1100×720.

---

## H-13 Supplier row menu: "Create Purchase Order" not reachable (SUP-08, SUP-09)

**Error**: in Suppliers → directory, the "…" menu of a supplier row does not offer "Create Purchase Order"; the supplier profile has no "Purchase Orders" tab (SUP-09 warning).

**Expected**: each supplier row has a visible actions menu with at least View profile, Edit, Create Purchase Order (pre-selects that supplier in the PO form), Deactivate. The profile shows a Purchase Orders tab listing that supplier's POs.

**Files**: `partner_directory_view.dart`, `suppliers_page.dart`, `supplier_profile_*` views, purchasing navigation.

**Verify**: SUP-08, SUP-09. Please tell me the exact label/icon used so the test can find it.

---

## H-14 Stock transfers: create / receive flow missing (SCN-05, TRF-07)

**Error**: transfer tables and `ship_stock_transfer` exist, but there is no `create_stock_transfer` / `receive_stock_transfer`, and the Transfers screens are not connected to them. The New Transfer form opens and the manifest works, but a transfer cannot complete end-to-end.

**Expected**: Save Draft writes a `stock_transfers` row with lines; Ship deducts at the source (ledger entry); Receive adds at the destination (ledger entry); cancel returns reserved stock; the list/tabs/header counts come from the database. A Cashier is refused (`transfers.manage`). Over-shipping beyond available stock is rejected.

**Files**: `transfers_page.dart`, `new_stock_transfer_view.dart`, a transfer repository, a new migration with the RPCs.

**Verify**: TRF-05, TRF-06, TRF-07, SCN-05 (stock totals reconcile after ship + receive).

---

## H-15 Returns / refunds / exchanges still do not exist (SCN-13A, PUR-06)

**Error**: no return/refund/exchange function exists in the database (the test tried `process_sale_return`, `create_sale_return`, `refund_sale`, `return_sale`, `void_sale`, `cancel_sale`, …). `sales.refund` is granted to roles but nothing implements it. Purchasing has no "Return to Supplier" entry (PUR-06).

**Expected**: from a completed sale, a user with `sales.refund` can return items (partial or full): restock to available or to damaged, refund the right amount (and tax) to the original payment method, write ledger entries, link to the original sale, and prevent returning more than was sold. Exchanges = return + new sale. "Return to Supplier" reduces stock and records a supplier credit.

**Files**: `sales_page.dart` / a returns view, sale repository, new migration (`sale_returns`, `sale_return_items`, RPC `process_sale_return`), purchasing.

**Verify**: SCN-13A and a new return scenario I will add once the function exists. Tell me the function name you choose.

---

## H-16 Dead-button candidates to verify by hand

The crawler pressed these and saw no visible reaction. Decide for each: implement, hide, or confirm it is intentionally passive (e.g. a selected tab):
- Overview: notification bell, All Logs, My Tasks, Mentions, 30D, 90D, close.
- Inventory: Stock History, Damaged Stock, Filters → Reset All, an icon button next to a product.
- Sales → New Sale: Clear All, Select Variant. Customers: Refresh, row "more" menu, customer row.
- Purchasing: status tabs (All / Awaiting Approval / Ordered / Received), Scan Item. Transfers: status tabs. Suppliers: All / Active / Preferred tabs. AI Studio: 7 Days.
- Login: "Sign In" tab and "Keep me signed in" label (cosmetic only).

Note: tabs that are already selected may be fine; the others should react (filter, navigate, or show a message).

---

## H-17 Delete account fails on a foreign key (LIFE-06, run 20261002_014851)

**Error**: after every member was removed, `delete_my_account()` for the sole owner fails with: `update or delete on table "profiles" violates foreign key constraint "memberships_invited_by_fkey" on table "memberships"`.

**Why**: `memberships.invited_by` references the owner's profile. Removed members' membership rows (status `revoked`) still point at the owner as inviter, so the profile cannot be deleted. Other "created_by / invited_by / performed_by" references (ledger, sales, invitations, audit) likely have the same problem.

**Expected**: a sole owner can delete their account. History is kept: inviter / actor references are set to NULL (or to an anonymised placeholder), not deleted. The whole delete runs in one transaction, so a failure leaves nothing half-deleted.

**Files**: the `delete_my_account` migration, a NEW migration.

**Fix**: in a new migration either change these FKs to `ON DELETE SET NULL` (drop and re-add the constraint with the same name; make the column nullable), or have `delete_my_account` null them out before deleting the profile. List every FK that references `profiles(id)` / `auth.users(id)` (`select conrelid::regclass, conname from pg_constraint where confrelid in ('public.profiles'::regclass, 'auth.users'::regclass)`) and handle each one. Keep the "owner with active members is refused" rule (LIFE-04B passes today).

**Verify**: LIFE-06 – the account no longer signs in after deletion; LIFE-04B still passes.

---

## Still waiting on the test side (no action for you)
- Product images (SCN-03B): the user will add `test_assets/product_images/01_…` to `20_…`.
- Next run will re-check LIFE-* (sign out/in for every employee, removal, delete account) with fixed test logic.

## Definition of done
1. `flutter analyze` clean for touched files; unit tests ≥ 502 passing, none newly failing.
2. No fake toasts, placeholder text or developer wording in the flows above.
3. New migrations apply on a fresh database and on the current test project.
4. The user re-runs `RUN_TESTS.bat`: PUR-04, TRF-05/06/07, SUP-08/09, SCN-13A pass; nothing that passed before regresses.
5. Send me a short changelog: files changed, migrations added, any decision that differs from the above and why.
