#!/usr/bin/env python3
"""
ThreadStock 5.0 — Stage 5 Planning Package Builder
Builds:
  - QA_STATUS_AND_HANDOVER.md
  - STAGE5_NO_FAKE_SUCCESS_PLAN.md
  - REVIEW_PACKAGE_MANIFEST.md
  - SHA256SUMS.txt
  - stage5_planning_review.zip
"""

import os
import hashlib
import zipfile

PACKAGE_DIR = os.path.abspath('review_packages/transfers/stage5/20261019_002500')
ZIP_PATH = os.path.join(PACKAGE_DIR, 'stage5_planning_review.zip')

def sha256_file(filepath):
    h = hashlib.sha256()
    with open(filepath, 'rb') as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

qa_status_content = """# ThreadStock 5.0 — Authoritative QA Tracker, Current Status & Handover
**Package Reference:** `review_packages/transfers/stage5/20261019_002500/`  
**Decision Reference:** `DEC-20261019-TRANSFERS-STAGE4-ACCEPTANCE`  
**Generated At:** 2026-10-19T00:25:00+05:30  
**Overall Module Status:** **6 of 11 Completed Modules**  
**Authoritative Gate Status:** **Strictly 40 of 66 Accepted Gates**  
**Transfers Lifecycle Status:** **Stages 1–4 ACCEPTED; Stage 5 PLANNING ONLY; Stage 6 NOT STARTED**  

---

## 1. Executive Summary & Authoritative Decision Record

### 1.1 Decision: Transfers Stage 4 Accepted
Independent review is **COMPLETE**. Transfers Stage 4 (Real Persistence & Cold Restart Recovery) is formally **ACCEPTED** for the bounded local QA scope.

- **Acceptance Evidence Archive:** `review_packages/transfers/stage4/20261019_001500/stage4_live_execution_review.zip`
- **Archive SHA-256:** `b69f402f73b22644470151772116219278cf298dad2df9d26d6d4edb1c869ef6`
- **Reconciliation Authority:** Read-only PostgreSQL 17.6 transaction (`BEGIN TRANSACTION READ ONLY`) executed against container `supabase_db_threadstock` with exit status `0`.
- **Verified Run Artifacts:** `test_reports/transfers_stage4_live_execution_20261019_000625/` (Harness PID `44056`, Transfer `227c7b48-b607-45cc-85f2-bacd0aff6311`, Line `8f2954e4-2da2-42bb-aa6b-439d02cde206`, Recovery Request `ed017f83-78d7-43a9-8a0c-be21175ba304`).
- **Core Invariants Verified:**
  1. Full 6-step transfer lifecycle: create $\\to$ dispatch $\\to$ partial receive (2 units) $\\to$ lost-response receipt (cumulative 4 units) $\\to$ shortage discrepancy resolution $\\to$ audited recovery (1 unit) $\\to$ idempotent replay (0 extra ledger movements).
  2. Zero double-crediting across client transport drops.
  3. Stable journal persistence and recovery with zero orphaned in-flight operations.
  4. Exact physical conservation: Warehouse Available 45, Flagship Available 20, Total Conserved Stock = 65 units.

### 1.2 Preservation of Historical Records
In accordance with §3.1 and §4 of `AGENTS.md`, this acceptance is recorded as a new decision. All prior test reports, failure analyses, review packages, and forensic logs are preserved byte-for-byte in their historical directories. No prior evidence has been retroactively modified or overwritten.

---

## 2. Global QA Gate Tracker (11 Modules × 6 Stages = 66 Gates)

| Module # | Functional Module | Stage 1 (Real Data) | Stage 2 (Real Actions) | Stage 3 (Correct States) | Stage 4 (Persistence) | Stage 5 (No Fake Success) | Stage 6 (Real UI) | Module Progress | Status |
| :---: | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **01** | **Onboarding & Auth** | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | **6 / 6** | **COMPLETED** |
| **02** | **Products & Catalog** | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | **6 / 6** | **COMPLETED** |
| **03** | **Inventory & Balances** | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | **6 / 6** | **COMPLETED** |
| **04** | **Sales, POS & Returns** | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | **6 / 6** | **COMPLETED** |
| **05** | **Purchasing & Suppliers** | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | **6 / 6** | **COMPLETED** |
| **06** | **Dashboard & Analytics** | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | **6 / 6** | **COMPLETED** |
| **07** | **Stock Transfers** | **ACCEPTED** | **ACCEPTED** | **ACCEPTED** | **ACCEPTED** | **PLANNING ONLY** | **NOT STARTED** | **4 / 6** | **IN PROGRESS** |
| **08** | **Stock Counts & Audits** | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | **0 / 6** | PENDING |
| **09** | **AI Insights & Planning** | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | **0 / 6** | PENDING |
| **10** | **Automations & Rules** | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | **0 / 6** | PENDING |
| **11** | **Settings & Roles** | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | **0 / 6** | PENDING |
| **TOTAL** | **11 Functional Domains** | **7 / 11** | **7 / 11** | **7 / 11** | **7 / 11** | **6 / 11** | **6 / 11** | **40 / 66** | **60.6% ACCEPTED** |

---

## 3. Preserved Operational Baselines & Invariant Ledger

The completed Stage 4 live run resulted in intentional, verified state changes to the local QA database. These values constitute the new **authoritative baseline** and must be strictly preserved:

### 3.1 Pilot Business Entity (`11111111-1111-1111-1111-111111111111`)
- **Accepted Stage 4 Transfer Record:**
  - `id`: `227c7b48-b607-45cc-85f2-bacd0aff6311` (status: `received`)
  - `source_location_id`: `33333333-3333-3333-3333-333333333333` (Central Warehouse)
  - `destination_location_id`: `22222222-2222-2222-2222-222222222222` (Flagship Store)
  - `lines`: Exactly 1 line (`id`: `8f2954e4-2da2-42bb-aa6b-439d02cde206`, `variant_id`: `77777777-7777-7777-7777-777777777777`, `product_name`: `'Cashmere Knit Cardigan'`, `sku`: `'CKC-CRM-M'`, `quantity`: 5, `received_quantity`: 4, `recovered_quantity`: 1).
  - `recovery`: Exactly 1 recovery record (`id`: `6afa49b9-96f1-489e-a0c1-d68c4cb7a216`, `request_id`: `ed017f83-78d7-43a9-8a0c-be21175ba304`, `quantity`: 1).
- **Physical Inventory Balances (Conserved Sum = 65 units):**
  - Warehouse (`33333333-3333-3333-3333-333333333333`): **45 available**, 0 damaged.
  - Flagship (`22222222-2222-2222-2222-222222222222`): **20 available**, 0 damaged.
- **Pilot Table Row Counts:**
  - `stock_transfers`: **20** (19 historical baseline + 1 Stage 4 transfer).
  - `inventory_ledger`: **51** (47 historical baseline + 4 Stage 4 ledger rows: -5, +2, +2, +1).

### 3.2 Protected Module Baselines (22 / 1 / 1 / 1 / 1)
- `purchase_orders`: **22** rows (exact unchanged baseline).
- `suppliers`: **1** row (exact unchanged baseline).
- `sales`: **1** row (exact unchanged baseline).
- `customers`: **1** row (exact unchanged baseline).
- `sale_returns`: **1** row (exact unchanged baseline).

### 3.3 Protected Silk Trench & Fixture Baselines
- Silk Trench (`dddd9999-eeee-ffff-0000-179198600006` at Location `aaaa9999-bbbb-cccc-dddd-179198600006`): **95 available**, **15 damaged** (exact unchanged baseline).
- Retained fixtures: `eded8c18_products` (3), `7781abac_products` (3), `eded8c18_variants` (3), `7781abac_variants` (3).

---

## 4. Handover & Governance Contract

1. **Strict Authority Bounds:**
   - Transfers Stage 4 is ACCEPTED.
   - Transfers Stage 5 is in **PLANNING ONLY**; zero execution has started.
   - Progress is frozen at strictly **40 / 66 Gates**.
2. **Operational Safeguards Active:**
   - **Zero Login:** No authenticated session or JWT acquisition is authorized.
   - **Zero Live Execution:** No background test runners, PowerShell scripts, or launcher invocations.
   - **Zero Database Mutations:** Zero DDL, zero DML, zero migrations, zero fixture resets.
   - **Code Freeze:** Zero edits to production Flutter codebase under `lib/` during planning.
3. **Smallest Next Action:**
   - Review and accept the Stage 5 Plan (`STAGE5_NO_FAKE_SUCCESS_PLAN.md`).
   - Authorize bounded, hermetic offline unit/widget test authoring (`test/transfers_stage5_no_fake_success_test.dart`) without database connection.
"""

stage5_plan_content = """# ThreadStock 5.0 — Stock Transfers Stage 5 Plan: No Fake Success, Truthful Error Handling & Transaction Confirmation
**Target Module:** Stock Transfers (`lib/features/transfers/`)  
**Document Reference:** `review_packages/transfers/stage5/20261019_002500/STAGE5_NO_FAKE_SUCCESS_PLAN.md`  
**Current Authority:** **PLANNING ONLY** (6/11 Modules, 40/66 Gates Accepted; Stage 5 Execution NOT STARTED)  
**Date:** 2026-10-19  

---

## 1. Exact Requirements & Source Traceability

Stage 5 ("No Fake Success, Truthful Error Handling & Transaction Confirmation") ensures that every user-visible transfer action, repository query, and state transition accurately reflects authoritative backend truth. No optimistic phantom states, no masked errors, no synthetic fallbacks, and no untracked stock movements are permitted.

### 1.1 Traceability Matrix to Canonical Standards

| Requirement ID | Canonical Source | Mandatory Requirement Specification |
|---|---|---|
| **REQ-S5-01** | `AGENTS.md` §3.2, §5 | **Zero Fake Success & Phantom Completions:** No action may show a success toast, confirmation card, or updated balance without authoritative PostgreSQL confirmation. Failed RPCs must surface exact error reasons. |
| **REQ-S5-02** | `AGENTS.md` §3.2 | **Ledger-Driven Inventory:** Every transfer movement must flow through an immutable `inventory_ledger` row (`transfer_out` for dispatch, `transfer_in` for receipt/recovery). Balances must never be mutated directly. |
| **REQ-S5-03** | `engineering/threadstock-5.0/docs/04-BUSINESS-LOGIC.md` (INV-09, INV-10) | **Physical Stock Conservation Invariant:** $SourceAvailable + InTransit + DestinationAvailable = ConservedTotal$. Dispatched items decrease source available; destination available does not increase prematurely until physical receipt. |
| **REQ-S5-04** | `Documents/TESTING_STRATEGY.md` §1, §3 | **Repository Error Propagation:** Repositories must rethrow typed exceptions or `PostgrestException` upon failure. Swallowing errors or returning fake empty lists (`[]`) or fake booleans (`true`) on unauthenticated or failed queries is strictly prohibited. |
| **REQ-S5-05** | `AGENTS.md` §3.3 | **Strict Multi-Tenancy & Location Scoping:** All operations must enforce `business_id` scoping. Cross-tenant reads must return `null` or 42501; cross-tenant writes must fail closed. Source and destination must belong to caller's tenant. |
| **REQ-S5-06** | `Documents/TESTING_STRATEGY.md` §4 | **Over-Receipt & Over-Shipment Fail-Closed:** Receipts exceeding remaining shipped quantity must be rejected transactionally by PostgreSQL. Over-shipments exceeding source available stock must be rejected. |
| **REQ-S5-07** | `AGENTS.md` §3.2 | **Human Authorization for Consequential Discrepancies:** Transit shortages and recovery actions require explicit operator confirmation, detailed audit notes, and a mandatory client-generated request UUID. AI or background processes must never autonomously adjust physical stock. |
| **REQ-S5-08** | Precedents (`SALES_STAGE5_REPORT.md`, `PURCHASING_STAGE5_REPORT.md`) | **Definitive 5-State Transaction Outcome Classification:** Every durable transfer operation must transition through: (1) `in_flight`, (2) `confirmed_posted`, (3) `definitely_rejected`, (4) `outcome_uncertain`, (5) `reconciled_without_mutation`. |

---

## 2. Existing Implementation & Reusable Assets

A significant portion of the transfer infrastructure was implemented and hardened during Stages 1–4:

1. **`TransfersRepository` (`lib/features/transfers/data/transfers_repository.dart`):**
   - Implements `getTransfers`, `createTransfer`, `getTransferDetails`, `shipTransfer`, `receiveTransfer`, `resolveTransferDiscrepancy`, `recoverResolvedTransferStock`, `cancelTransfer`, and `getTransferPickableVariants`.
   - Propagates SQLSTATE `42501` without fallback.
   - Enforces context and identity equality checks before RPC execution.
2. **`PendingTransferOperationStore` (`lib/features/transfers/data/pending_transfer_operation_store.dart`):**
   - Full atomic write-ahead disk journaling (`pending_transfer_operations.json`).
   - Categorizes database rejections (`isRecognizedDatabaseRejection`) for codes `42501`, `23502`, `23503`, `23514`, `P0001`, etc.
   - Evaluates read-only server evidence (`evaluateReconciliationEvidence`) to resolve response-loss scenarios without duplicate mutations.
3. **Verified Evidence from Stage 4:**
   - Package `review_packages/transfers/stage4/20261019_001500/stage4_live_execution_review.zip` proved the live lifecycle against PostgreSQL 17.6 with zero double-crediting on replay.
4. **Existing Offline Test Suites:**
   - `test/transfers_repository_error_handling_test.dart`: Proves 42501 immediate rethrow and fallback isolation.
   - `test/transfers_stage3_correct_states_test.dart`: Proves view lifecycles, dirty state discard dialogs, and double-click busy locks.
   - `test/transfers_stage4_real_persistence_test.dart`: Proves 13 specific crash-recovery and journal persistence invariants.

---

## 3. Exhaustive Gap Analysis Across System Slices

An audit of the existing codebase identified the following concrete gaps that Stage 5 must address and verify:

### 3.1 Repository & Data Layer Gaps
- **GAP-S5-01 (Error Swallowing in `getTransferPickableVariants`):**
  In `TransfersRepository.dart:750`:
  ```dart
  if (sb != null && sb.auth.currentUser != null) { ... }
  return const [];
  ```
  When the client is unauthenticated or null, `getTransferPickableVariants` silently returns `const []` instead of throwing `StateError('Authentication required')`. This masks missing authentication as an empty catalog.
- **GAP-S5-02 (Silent Balance Fallback on Missing Location):**
  If `sourceLocationId` is invalid or empty, `inventory_balances` returns zero balances without warning. It should validate that `sourceLocationId` is a valid 36-char UUID.

### 3.2 Presentation / UI Layer Gaps
- **GAP-S5-03 (Missing Discrepancy Resolution & Shortage Recovery UI Triggers):**
  While `TransfersRepository` has `resolveTransferDiscrepancy` and `recoverResolvedTransferStock`, neither `TransferOrderDetailView` nor `ReceiveTransferView` provides user-accessible buttons or dialogs for an operator to resolve a transit discrepancy or record a recovery. `TransferOrderDetailView` only renders action buttons for `draft` (Dispatch, Cancel) and `in_transit` (Receive, Locked Cancel). When status is `received` with `has_discrepancy = true`, no resolution button is exposed to managers.
- **GAP-S5-04 (Picker Error State vs Empty State):**
  In `NewStockTransferView`, if `getTransferPickableVariants()` throws an error, the product picker modal should render an explicit retry banner rather than presenting an empty list of products.
- **GAP-S5-05 (Truthful Damaged Restock Warning during Receiving):**
  In `ReceiveTransferView`, marking an item as `Damaged` does not credit available inventory, but the UI must explicitly inform the operator: *"Damaged items are recorded for audit and quarantined; not credited to sellable stock."*

### 3.3 Durable Operation & Reconciliation Gaps
- **GAP-S5-06 (Rejection Cleanup Invariant):**
  Ensure that when an operation is marked `definitely_rejected`, any UI view waiting on `_unresolvedOp` immediately clears the in-flight banner and restores interactive form controls without requiring a page refresh.

---

## 4. Relevant Cross-Module Regression Invariants

Stage 5 verification must ensure zero regression across previously accepted modules:

| Protected Module | Authoritative Baseline | Regression Check |
|---|---|---|
| **Inventory & Stock** | Pilot Conserved Total: **65 units** (Warehouse 45, Flagship 20) | Sum of available stock across Warehouse and Flagship must equal 65. Zero negative balances. |
| **Inventory Ledger** | Pilot Ledger Rows: **51 rows** | Strictly zero un-audited ledger insertions. Delta tracking matches movement exactly. |
| **Stock Transfers** | Pilot Transfer Count: **20 transfers** | Existing 20 transfers preserved; no orphaned line rows. |
| **Purchasing** | `purchase_orders`: **22 rows**, `suppliers`: **1 row** | Zero purchasing mutations during transfer tests. |
| **Sales & POS** | `sales`: **1 row**, `customers`: **1 row**, `sale_returns`: **1 row** | Zero sales or customer mutations. |
| **Silk Trench** | Variant `dddd9999...`: **95 available**, **15 damaged** | Zero balance drift. |
| **Retained Fixtures** | 3/3/3/3 products and variants | All 12 fixture rows intact. |

---

## 5. Proposed Automated Test Suite (`test/transfers_stage5_no_fake_success_test.dart`)

Stage 5 will implement an inspectable, hermetic, offline Flutter test suite:

### 5.1 Test Inventory & Assertions (16 Dedicated Test Cases)

| # | Test Scenario | Screen / Repository | Trigger / Handler | Simulated Backend Result | Asserted Outcome & Feedback |
|:---:|---|---|---|---|---|
| **1** | Unauthenticated `getTransfers` throws `StateError` | `TransfersRepository` | `getTransfers()` | Supabase client unauthenticated | Throws `StateError('Authentication required')`; zero cached fallback returned. |
| **2** | SQLSTATE 42501 in `getTransfers` rethrows without fallback | `TransfersRepository` | `getTransfers()` | RPC throws PostgrestException 42501 | Rethrows 42501; `fallbackTransportCallCount == 0`. |
| **3** | Unauthenticated `getTransferPickableVariants` throws `StateError` | `TransfersRepository` | `getTransferPickableVariants()` | Unauthenticated client | Throws `StateError('Authentication required')`; zero silent empty list returned. |
| **4** | Stock balance query failure in picker surfaces truthful error | `TransfersRepository` | `getTransferPickableVariants()` | PostgrestException 500 on balances | Error rethrown; modal surfaces error card with retry button. |
| **5** | Cross-tenant `getTransferDetails` returns null | `TransfersRepository` | `getTransferDetails()` | Query for foreign tenant ID | Returns `null`; prevents data disclosure across tenant boundary. |
| **6** | Create transfer blocks empty lines with zero network dispatch | `NewStockTransferView` | Save Draft / Ship button | Empty item manifest | Button click shows Red SnackBar `'Add at least one item'`; 0 RPC calls. |
| **7** | Create transfer blocks identical source and destination | `NewStockTransferView` | Location selection | Source == Destination | UI highlights collision; submission blocked; 0 RPC calls. |
| **8** | Create transfer blocks quantity exceeding available stock | `NewStockTransferView` | Quantity edit / submit | Requested > Available | Row shows attention warning; blocks ship action; 0 RPC calls. |
| **9** | Rapid double-click on Dispatch button blocked by busy guard | `DispatchTransferView` | `_handleDispatch` | Rapid sequential taps | In-flight flag locks button; exactly 1 `shipTransfer` RPC dispatched. |
| **10** | Rapid double-click on Receive button blocked by busy guard | `ReceiveTransferView` | `_handleReceive` | Rapid sequential taps | In-flight flag locks button; exactly 1 `receiveTransfer` RPC dispatched. |
| **11** | Over-receipt exceeding shipped quantity rejected transactionally | `TransfersRepository` | `receiveTransfer()` | PostgreSQL throws `P0001: over-receipt` | Rethrows typed error; 0 balance increases; 0 duplicate ledger rows. |
| **12** | Database constraint rejection marks op `definitely_rejected` | `PendingTransferOperationStore` | `receiveTransfer()` | Check constraint `23514` | Operation status set to `definitely_rejected`; form editable; no orphaned op. |
| **13** | Transport drop marks op `outcome_uncertain` and preserves UUID | `PendingTransferOperationStore` | `receiveTransfer()` | Transport / SocketException | Status set to `outcome_uncertain`; stable journal UUID saved to disk. |
| **14** | Replay of uncertain receipt with existing count adds zero credit | `PendingTransferOperationStore` | `evaluateReconciliationEvidence()` | Read returns server count == requested | Promoted to `confirmed_posted` without re-dispatching mutation; 0 added ledger rows. |
| **15** | Replacement recovery UUID rejected for unresolved recovery intent | `TransfersRepository` | `recoverResolvedTransferStock()` | New UUID supplied for line with pending op | Throws `StateError('Replacement recovery UUID rejected')`; fails closed. |
| **16** | Mismatched actor context during recovery aborts dispatch | `TransfersRepository` | `recoverResolvedTransferStock()` | Session actor changed during journal await | Throws `StateError('Active actor changed... dispatch cancelled')`; 0 RPC calls. |

---

## 6. Operational Boundaries, Budgets & Stop Conditions

### 6.1 Phase Distinction: Offline Testing vs. Proposed Mutation Execution

| Operational Dimension | Stage 5 Planning (Current) | Stage 5 Offline Test Suite | Future Stage 5 Live QA (If Authorized) |
|---|---|---|---|
| **Network Access** | **ZERO (Offline)** | **ZERO (Hermetic harness)** | Local Docker QA only (`127.0.0.1:55321`) |
| **Authentication** | **ZERO (No login/JWT)** | **Fakes / Mocks only** | Single controlled `owner@pilot.local` session |
| **Database Mutations** | **ZERO (Strictly read-only)** | **ZERO (In-memory doubles)** | Strict bounded mutation budget |
| **Production Code** | **FROZEN** | **Surgical gap repairs only** | FROZEN |
| **Gate Status** | **40 / 66 Accepted** | **40 / 66 Accepted** | Max 41 / 66 upon formal acceptance |

### 6.2 Proposed Future Live Mutation Budget & Data Scope (For Review)
If a future prompt authorizes a bounded live verification run for Stage 5:
- **Maximum New Transfers:** Exactly **1** (`draft` $\to$ `in_transit` $\to$ `received`).
- **Maximum Lines:** Exactly **1** line.
- **Maximum Item Quantity:** Exactly **5** units of Cashmere Cardigan (`77777777-7777-7777-7777-777777777777`).
- **Maximum Ledger Movements:** Exactly **4** rows (-5 dispatch, +2 partial, +2 reconciled receipt, +1 shortage recovery).
- **Physical Stock Conservation:** Conserved sum must remain strictly **65 units** at all times.
- **Stop Conditions:**
  1. Any unexpected SQL exception, RLS rejection, or non-zero exit code.
  2. Any stock balance drift away from conserved 65 units.
  3. Any mutation against protected tables (`purchase_orders != 22`, `suppliers != 1`, `sales != 1`, `customers != 1`, `sale_returns != 1`).
  4. Any mutation against Silk Trench (`95 available`, `15 damaged`).
  5. Any missing or orphaned journal entry.

---

## 7. Concrete Blockers & Smallest Next Action

### 7.1 Concrete Blockers
1. **Planning Authorization Boundary:** Current prompt strictly restricts work to planning only; execution of Stage 5 tests or code fixes is blocked until review.
2. **Implementation Gaps:**
   - `TransfersRepository.getTransferPickableVariants` error-swallowing on unauthenticated access requires repair.
   - UI discrepancy resolution and shortage recovery triggers require widget design and integration.

### 7.2 Smallest Next Action
1. Submit this Stage 5 Planning Package (`review_packages/transfers/stage5/20261019_002500/stage5_planning_review.zip`) for independent review.
2. Upon approval, implement the surgical fixes for `GAP-S5-01` and `GAP-S5-03` under strict offline review.
3. Author and execute the hermetic test suite `test/transfers_stage5_no_fake_success_test.dart` offline to verify all 16 test cases.
"""

manifest_content = """# Review Package Manifest: Transfers Stage 5 Planning & Status Handover
**Package Directory:** `review_packages/transfers/stage5/20261019_002500/`  
**Generated At:** 2026-10-19T00:25:00+05:30  
**Authority Invariant:** 6/11 modules, 40/66 gates; Transfers Stage 4 ACCEPTED; Stage 5 PLANNING ONLY; Stage 6 NOT STARTED.  

---

## 1. Package File Inventory & Roles

| Relative File Path | Role / Description |
|---|---|
| `QA_STATUS_AND_HANDOVER.md` | Authoritative QA status tracker, recording Stage 4 acceptance, global 40/66 gate status, and preserved baselines. |
| `STAGE5_NO_FAKE_SUCCESS_PLAN.md` | Inspectable Stage 5 plan detailing requirements, existing code, gap analysis, 16 proposed tests, budgets, and stop conditions. |
| `REVIEW_PACKAGE_MANIFEST.md` | This package manifest and audit trail. |
| `SHA256SUMS.txt` | Standalone SHA-256 checksums for all planning files. |

---

## 2. Preserved Baselines & State Invariants

- **Accepted Stage 4 Transfer ID:** `227c7b48-b607-45cc-85f2-bacd0aff6311`
- **Accepted Stage 4 Line ID:** `8f2954e4-2da2-42bb-aa6b-439d02cde206`
- **Accepted Stage 4 Recovery Request:** `ed017f83-78d7-43a9-8a0c-be21175ba304`
- **Warehouse Available Balance:** 45 units
- **Flagship Available Balance:** 20 units
- **Conserved Total Stock:** 65 units
- **Pilot Transfers Total:** 20
- **Pilot Ledger Total:** 51
- **Protected Table Counts:** 22 purchase_orders, 1 supplier, 1 sale, 1 customer, 1 sale_return (22/1/1/1/1)
- **Protected Silk Trench Balance:** 95 available, 15 damaged
- **Retained Fixtures:** 3/3/3/3

---

## 3. Authority Statement

This review package is delivered strictly for **PLANNING ONLY**. Zero login, zero live mutations, zero migrations, zero fixture resets, and zero production-code modifications were performed. Progress metric is strictly maintained at **40 / 66 Accepted Gates**.
"""

def main():
    qa_status_path = os.path.join(PACKAGE_DIR, 'QA_STATUS_AND_HANDOVER.md')
    stage5_plan_path = os.path.join(PACKAGE_DIR, 'STAGE5_NO_FAKE_SUCCESS_PLAN.md')
    manifest_path = os.path.join(PACKAGE_DIR, 'REVIEW_PACKAGE_MANIFEST.md')
    sha256sums_path = os.path.join(PACKAGE_DIR, 'SHA256SUMS.txt')

    with open(qa_status_path, 'w', encoding='utf-8') as f:
        f.write(qa_status_content)
    with open(stage5_plan_path, 'w', encoding='utf-8') as f:
        f.write(stage5_plan_content)
    with open(manifest_path, 'w', encoding='utf-8') as f:
        f.write(manifest_content)

    # Compute checksums
    files_to_hash = [
        'QA_STATUS_AND_HANDOVER.md',
        'STAGE5_NO_FAKE_SUCCESS_PLAN.md',
        'REVIEW_PACKAGE_MANIFEST.md'
    ]

    sha_lines = []
    for fname in files_to_hash:
        fpath = os.path.join(PACKAGE_DIR, fname)
        csum = sha256_file(fpath)
        sha_lines.append(f"{csum}  {fname}")

    with open(sha256sums_path, 'w', encoding='utf-8') as f:
        f.write('\n'.join(sha_lines) + '\n')

    # Create zip
    all_files = files_to_hash + ['SHA256SUMS.txt']
    with zipfile.ZipFile(ZIP_PATH, 'w', zipfile.ZIP_DEFLATED) as zf:
        for fname in all_files:
            fpath = os.path.join(PACKAGE_DIR, fname)
            zf.write(fpath, arcname=fname)

    zip_csum = sha256_file(ZIP_PATH)
    print(f"Package built successfully at: {PACKAGE_DIR}")
    print(f"ZIP Archive: {ZIP_PATH}")
    print(f"ZIP SHA-256: {zip_csum}")
    for line in sha_lines:
        print(f"  {line}")

if __name__ == '__main__':
    main()
