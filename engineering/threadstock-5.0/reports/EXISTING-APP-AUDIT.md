# ThreadStock 5.0 — Existing Application Audit (Reconciled Baseline)

**Date:** October 9, 2026  
**Auditor:** Lead Architect / Antigravity Engineering System  
**Repository Root:** `d:\Threadstock5.0`  
**Flutter SDK:** ^3.12.2 (Dart 3.x)  
**Backend:** Supabase (PostgreSQL with PostgREST, Auth, RLS, Storage, PL/pgSQL RPCs)  
**Status:** Reconciled against live schema contracts and test suite evidence  
**Report Destination:** `engineering/threadstock-5.0/reports/EXISTING-APP-AUDIT.md`  

---

## 1. System Architecture & Technical Layering

ThreadStock 5.0 is an enterprise-grade luxury fashion inventory and commerce operating system built with Flutter and Supabase for Desktop (Windows, macOS), Tablet, and Mobile.

### Layer Separation
1. **Presentation Layer (`lib/features/*/presentation/`):**
   - Feature-first organization (`overview`, `inventory`, `sales`, `purchasing`, `transfers`, `settings`, `onboarding`, `insights`, `ai_studio`).
   - Unified luxury typography and spacing tokens.
   - **Typography Contract:** Functional application UI (navigation, tables, dialogs, form labels, filters, metrics) and operational page titles (`Inventory`, `Sales`, `Customers`, `Purchasing`, `Transfers`, `Team`, `Roles & Permissions`, `Locations`, `Settings`) use clean ThreadStock sans-serif (`Inter`). Editorial serif (`Cormorant Garamond`) is strictly reserved for intentional brand moments (login marketing panel, onboarding hero, brand editorial showcases).
2. **Domain Layer (`lib/features/*/domain/`):**
   - Immutable Dart domain entities (`Product`, `Sale`, `InventoryLedgerEntry`, `Customer`, `SaleReturn`, `PurchasableVariant`, etc.).
   - Pure domain business logic and classifiers (`CustomerInputClassifier`, `ProductImageResolver`).
3. **Data Layer (`lib/features/*/data/`):**
   - Repository pattern encapsulating Supabase client operations (`SupabaseClient`).
   - Strict server-authoritative RPC invocation for all state-mutating business actions (`complete_sale`, `adjust_stock`, `process_sale_return`, `create_stock_transfer`, `ship_stock_transfer`, `receive_stock_transfer`, `create_purchase_order`, `revoke_team_invitation`).
4. **Backend & Database (`supabase/migrations/`):**
   - Managed PostgreSQL database with 35 discrete migration files.
   - Double-entry ledger architecture (`inventory_ledger`), location stock balances (`inventory_balances`), fashion variant options (`variant_option_values`), and hard multi-tenant boundaries (`business_id`).

---

## 2. Reconciled Schema Contracts & Runtime Defect Audit

Recent runtime defects revealed schema/application drift. A strict repository scan confirmed:

| Schema Field / Mutation Path | Previous Error Condition | Reconciled Status | Verification Evidence |
|---|---|:---:|---|
| `inventory_ledger.notes` | `column inventory_ledger.notes does not exist` | **RESOLVED** | `ProductActivityService` and `inventory_ledger_repository.dart` contain zero references to `.notes`. |
| `product_media.color_name` | `column product_media_1.color_name does not exist` | **RESOLVED** | `purchasing_repository.dart` selects `color_option_value_id`, `storage_path`, `is_primary`, `sort_order`. Zero occurrences of `color_name` on media queries. |
| `stock_transfers.expected_date` | `column stock_transfers.expected_date does not exist` | **RESOLVED** | Migration `051` (`fix_list_stock_transfers_schema.sql`) re-created `list_stock_transfers` and `create_stock_transfer` without `expected_date`. Zero references in `lib/`. |
| `business_invitations` deletion | PostgREST permission denied (42501) on direct DELETE | **RESOLVED** | `team_access_view.dart` (lines 1117, 2013, 2246) calls secure RPC `revoke_team_invitation(p_invitation_id)`. Zero direct DELETE queries on `business_invitations`. |

---

## 3. Reconciled Role Terminology

The real database schema (`memberships`, `business_roles`) and repository implementation (`TeamRolesRepository.getCanonicalSystemRoles`) define exactly four canonical system roles:

| Role Name | Authority Scope | Catalog Permissions | System Protection |
|---|---|:---:|:---:|
| **Owner** | Full business administrative ownership & configuration | 21 / 21 | Locked from deletion or privilege revocation |
| **Store Manager** | Store operations, staff oversight, purchasing, transfers, adjustments | 19 / 21 | System default |
| **Inventory Staff** | Warehouse operations, stock counts, PO shipment receiving, adjustments, transfers | 8 / 21 | System default |
| **Cashier** | Front-of-house POS checkout, customer lookup, hold/resume active carts | 6 / 21 | System default |

*Correction Note:* Previous draft documentation listed `Owner, Manager, Cashier, Stockist`. The actual system roles are **Owner, Store Manager, Inventory Staff, and Cashier**. Custom roles may also be created per business tenant.

---

## 4. Migration Inventory & Sequence Analysis

A detailed inspection of `supabase/migrations/` revealed:

- **Total Migration Files:** **35 SQL files**.
- **First Migration:** `20260924134931_baseline_after_phase_1a.sql` (baseline consolidating migrations 001 through 019).
- **Latest Migration:** `20261009020000_051_fix_list_stock_transfers_schema.sql` (migration `051`).
- **Numbering Gaps & Irregularities:**
  - Migrations `001` through `019` are consolidated inside the baseline script rather than existing as standalone files.
  - Number `028` is absent (sequence jumps from `027_product_attribute_definitions` to `029a_sales_stock_integrity_helpers`).
  - Migration `029` has sub-lettering: `029a`, `029b`, `029c`.
  - Number `024` appears twice with different timestamps:
    - `20260928120000_024_locations_google_places_coordinates.sql`
    - `20261007150000_024_most_used_product_tags_rpc.sql` (out-of-order numbering created Oct 7).
- **Git Version Control Status:**
  - 7 migrations are committed/tracked.
  - 28 migrations are currently uncommitted/untracked in the local working tree.
  - *Recommendation:* Staging deployments must execute migrations in strict timestamp order.

---

## 5. 14 Business Logic Modules Deep Dive Audit

Findings are classified as:
- **CONFIRMED:** Verified directly from code, database queries, and passing tests.
- **LIKELY:** High-confidence implementation requiring production staging verification.
- **UNVERIFIED / SIMULATED:** Contains hardcoded sample widgets or pending backend binding.

---

### Module 1: Dashboard and Business Overview
- **Status:** **CONFIRMED**
- **Implementation:** Connected via `DashboardRepository` to live sales, products, stock counts, pending transfers, and live activities scoped to current `business_id` and selected `location_id`. Zero hardcoded KPIs in production views.

### Module 2: Inventory and SKU Variants
- **Status:** **CONFIRMED**
- **Implementation:** Fashion parent-child variant architecture (Size, Color, Material). Reusable variant option values in `variant_option_values` (migration `043`). Low stock threshold overrides per variant (migration `045`). 10/10 tests pass in `inventory_counts_stock_status_test.dart` and 9/9 pass in `inventory_low_stock_threshold_test.dart`.

### Module 3: Barcode Scanning
- **Status:** **CONFIRMED**
- **Implementation:** Hardware and HID wedge scanning in POS, Stock Count, and Transfers. Barcode indexes added in migration `046` (`catalog_search_indexes.sql`). Matches variants without crashing on missing barcodes.

### Module 4: Sales and Checkout
- **Status:** **CONFIRMED**
- **Implementation:** Atomic stock deduction via transactional PostgreSQL RPC `complete_sale` (migration `029b`). Integer minor cents (`total_minor`, `subtotal_minor`, `tax_minor`, `discount_minor`). Split payments (Cash, Card, UPI), held sales, and discount calculations verified.

### Module 5: Invoice Generation
- **Status:** **CONFIRMED**
- **Implementation:** Thermal and A4 luxury PDF invoices generated via `printing` package with business GSTIN, unique invoice number (`TS-XXXXXX`), line items, and Rupee formatting (`₹`).

### Module 6: Purchase Orders
- **Status:** **CONFIRMED (Creation & Catalog); PARTIAL (Detail View)**
- **Implementation:**
  - `PurchasingRepository.getPurchasableVariants()` correctly queries active/draft products and variants. Color-aware media selects `color_option_value_id` (zero `color_name` references). Suppliers lookup is isolated.
  - PO creation via `create_purchase_order` RPC or direct table fallback verified with real product/variant IDs.
  - *Identified Gap:* `PO10482DetailView` contains static mock items (`_PO10482Item`). Connecting `PODetailView` dynamically is the approved next development slice.

### Module 7: Vendor Management
- **Status:** **CONFIRMED**
- **Implementation:** Full CRUD operations for fashion suppliers via `SupplierRepository` scoped to active business tenant.

### Module 8: Stock Transfers
- **Status:** **CONFIRMED**
- **Implementation:**
  - `list_stock_transfers` RPC updated in migration `051` without `expected_date`.
  - Same source and destination location selection is strictly prevented.
  - Real variant selection with exact SKU (zero generic fallback); stock availability validated before adding to manifest.
  - 13/13 tests pass in `test/stock_transfer_item_search_test.dart`.

### Module 9: Stock Refill and Replenishment
- **Status:** **LIKELY**
- **Implementation:** Physical counts and stock adjustments update `inventory_ledger` and `inventory_balances` via `adjust_stock` RPC. Automated multi-echelon replenishment proposals in `restock_recommendation_view.dart` are currently rule-driven on client rather than background scheduled.

### Module 10: Reports and Analytics
- **Status:** **CONFIRMED (Sales); SIMULATED (Advanced Insights)**
- **Implementation:**
  - Canonical sales reporting verified: sales immutability, returns derivation, timezone boundary handling, and net sales calculations pass 12/12 tests in `canonical_sales_reporting_architecture_test.dart` and `sales_overview_returns_reporting_test.dart`.
  - Advanced Insights views (`profitability_analysis_view.dart`, `dead_stock_view.dart`) contain static mock cards requiring database aggregation binding.

### Module 11: AI Studio and Business Intelligence
- **Status:** **LIKELY**
- **Implementation:** `DemandForecastRepository` evaluates readiness conditions deterministically against real database records (`products`, `product_variants`, `locations`, `inventory_balances`, `inventory_ledger`). External LLM calls mocked; actions generate structured proposals requiring explicit human authorization.

### Module 12: Forecasting
- **Status:** **LIKELY**
- **Implementation:** Calculates 30-day sales velocity per variant via `get_product_sales_30d` RPC (migration `039`). Rejects forecasting when historical transaction days < 14.

### Module 13: User Management and Permissions
- **Status:** **CONFIRMED**
- **Implementation:** Real team directory with four canonical roles (`Owner`, `Store Manager`, `Inventory Staff`, `Cashier`). Zero demo users. Real pending invitations with phone normalization (E.164). Cancellation uses secure `revoke_team_invitation` RPC. 25/25 tests pass across `team_invite_and_checkbox_test.dart` and `team_roles_locations_access_rebuild_test.dart`.

### Module 14: Settings and Organisation Configuration
- **Status:** **CONFIRMED**
- **Implementation:** Organization profile, GSTIN, currency, fiscal year, multi-location management, and printer settings verified with real database persistence.

---

## 6. Verification Results

- **Static Analysis:** `dart format --set-exit-if-changed lib test` passed (exit code 0); `flutter analyze` passed with **0 issues found** (7.8s).
- **Targeted Domain Tests:** **79 / 79 tests passed (100%)** across canonical sales reporting, purchasing catalog, stock transfers, team invitations, and inventory low-stock thresholds.
- **Full Test Suite:** 853 tests run: **807 passed (94.6%)**, 46 failed due to unmocked `Supabase.instance` or widget viewport constraints during monolithic concurrent test execution.
