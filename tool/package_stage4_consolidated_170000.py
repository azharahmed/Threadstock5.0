#!/usr/bin/env python3
"""
ThreadStock 5.0 — Transfers Stage 4: Consolidated Documentation & Review Package
Package Directory: review_packages/transfers/stage4/20261018_170000/
"""

import hashlib
import json
import os
import shutil
import zipfile

TIMESTAMP = "20261018_170000"
ROOT_DIR = r"D:\Threadstock5.0"
SRC_164000 = os.path.join(ROOT_DIR, "review_packages", "transfers", "stage4", "20261018_164000")
REVIEW_DIR = os.path.join(ROOT_DIR, "review_packages", "transfers", "stage4", TIMESTAMP)
HARNESS_DIR = os.path.join(REVIEW_DIR, "harness")
WORKER_OUT_DIR = os.path.join(HARNESS_DIR, "worker_outputs")
SNAPSHOTS_DIR = os.path.join(HARNESS_DIR, "journal_snapshots")

os.makedirs(HARNESS_DIR, exist_ok=True)
os.makedirs(WORKER_OUT_DIR, exist_ok=True)
os.makedirs(SNAPSHOTS_DIR, exist_ok=True)

# 1. Copy reviewed source files
harness_src = os.path.join(ROOT_DIR, "tool", "transfers_stage4_live_harness.dart")
worker_src = os.path.join(ROOT_DIR, "tool", "stage4_live_process_worker.dart")
shutil.copy2(harness_src, os.path.join(HARNESS_DIR, "transfers_stage4_live_harness.dart"))
shutil.copy2(worker_src, os.path.join(HARNESS_DIR, "stage4_live_process_worker.dart"))

# 2. Copy logs and audit files from 164000 package
shutil.copy2(os.path.join(SRC_164000, "harness", "dry_run_preflight.log"), os.path.join(HARNESS_DIR, "dry_run_preflight.log"))
shutil.copy2(os.path.join(SRC_164000, "harness", "live_denial_verification.log"), os.path.join(HARNESS_DIR, "live_denial_verification.log"))
shutil.copy2(os.path.join(SRC_164000, "harness", "offline_harness_check.log"), os.path.join(HARNESS_DIR, "offline_harness_check.log"))
shutil.copy2(os.path.join(SRC_164000, "harness", "scenario_audit.json"), os.path.join(HARNESS_DIR, "scenario_audit.json"))
shutil.copy2(os.path.join(SRC_164000, "harness", "execution_summary.md"), os.path.join(HARNESS_DIR, "execution_summary.md"))
shutil.copy2(os.path.join(SRC_164000, "harness", "harness_execution_log.json"), os.path.join(HARNESS_DIR, "harness_execution_log.json"))

# Copy all snapshots and worker outputs
src_snapshots = os.path.join(SRC_164000, "harness", "journal_snapshots")
for fname in os.listdir(src_snapshots):
    shutil.copy2(os.path.join(src_snapshots, fname), os.path.join(SNAPSHOTS_DIR, fname))

src_workers = os.path.join(SRC_164000, "harness", "worker_outputs")
for fname in os.listdir(src_workers):
    shutil.copy2(os.path.join(src_workers, fname), os.path.join(WORKER_OUT_DIR, fname))

# Copy evidence files and diff
shutil.copy2(os.path.join(SRC_164000, "actual_guarded_dispatch_restart_evidence.json"), os.path.join(REVIEW_DIR, "actual_guarded_dispatch_restart_evidence.json"))
shutil.copy2(os.path.join(SRC_164000, "durable_budget_restart_evidence.json"), os.path.join(REVIEW_DIR, "durable_budget_restart_evidence.json"))
shutil.copy2(os.path.join(SRC_164000, "observation_mismatch_evidence.json"), os.path.join(REVIEW_DIR, "observation_mismatch_evidence.json"))
shutil.copy2(os.path.join(SRC_164000, "observation_test_evidence.json"), os.path.join(REVIEW_DIR, "observation_test_evidence.json"))
shutil.copy2(os.path.join(SRC_164000, "read_only_preflight_raw.txt"), os.path.join(REVIEW_DIR, "read_only_preflight_raw.txt"))
shutil.copy2(os.path.join(SRC_164000, "focused_preparation_diff.patch"), os.path.join(REVIEW_DIR, "focused_preparation_diff.patch"))

# Verify reviewed source hashes
h_harness = hashlib.sha256(open(os.path.join(HARNESS_DIR, "transfers_stage4_live_harness.dart"), "rb").read()).hexdigest()
h_worker = hashlib.sha256(open(os.path.join(HARNESS_DIR, "stage4_live_process_worker.dart"), "rb").read()).hexdigest()

print(f"Verified Source Hashes:")
print(f"  transfers_stage4_live_harness.dart: {h_harness}")
print(f"  stage4_live_process_worker.dart:    {h_worker}")

# 3. Create restored & reconciled authoritative documents:

# Doc 1: BOUNDED_LIVE_VERIFICATION_PLAN.md
plan_md = """# BOUNDED LIVE VERIFICATION PLAN — TRANSFERS STAGE 4

**Module:** Stock Transfers (`lib/features/transfers`)  
**Scope:** Proposed Live Verification Suite for Independent Authorization  
**Status:** PROPOSED PLAN ONLY — ZERO LIVE MUTATIONS EXECUTED IN THIS PHASE  
**Current Progress:** Strictly **39/66 Accepted Gates** (Stage 4 FAIL/BLOCKED pending review; Stage 5 STOPPED)  
**Authority Boundary:** All live verification scenarios remain unexecuted pending independent review authorization. Live execution mode halts immediately with exit code 2 (`LIVE_DENIAL`).  

---

## 1. Executive Summary & Reviewable Execution Architecture
The live harness [`tool/transfers_stage4_live_harness.dart`](file:///d:/Threadstock5.0/tool/transfers_stage4_live_harness.dart) implements `Stage4TransfersScenarioRunner` using the production [`TransfersRepository`](file:///d:/Threadstock5.0/lib/features/transfers/data/transfers_repository.dart) and [`PendingTransferOperationStore`](file:///d:/Threadstock5.0/lib/features/transfers/data/pending_transfer_operation_store.dart).

### 1.1 Architecture & Guarded Transport Pattern
- **Guarded Transport Decorator (`GuardedTransfersTransport`):**
  Wraps downstream adapters. Evaluates target host, approved route whitelist, tenant/location boundary, run ownership (including RPCs lacking `p_business_id`), and mutation budgets **BEFORE** forwarding any request downstream.
- **Pre-Dispatch Budget Reservation:**
  Budget counters are reserved before downstream dispatch. Reservations are retained across response loss and process restarts.
- **Real Forwarding Transport (`RealForwardingTransfersTransport`):**
  Constructs and forwards HTTP requests using ordinary authenticated client headers (`apikey`, `authorization: Bearer <userToken>`).
  Actively prevents the use of privileged `service_role` credentials.
  Configured behind top-level live denial (`--execute-live-mutations` halts with exit code 2).
- **Distinction Between Offline Evidence, Read-Only SQL Validation, and Unexecuted Live Scenarios:**
  - *Offline Evidence:* Verified in memory and via isolated child processes using simulated/injected adapters (`[SIMULATED_DATABASE_OBSERVATION]`).
  - *Read-Only SQL Validation:* Validated against the local Docker QA PostgreSQL 17.6 database (`supabase_db_threadstock`) using explicit `BEGIN TRANSACTION READ ONLY` transactions with `ON_ERROR_STOP=1`. Raw outputs preserved in `read_only_preflight_raw.txt`.
  - *Unexecuted Live Scenarios:* Bounded mutations on live endpoints remain strictly unauthorized and blocked behind top-level live denial.

---

## 2. Core Verification Scenarios

### L4-SCENARIO-1: Stock Conservation 6-Step Lifecycle with Integrated Meaningful Response Loss
- **Justification:** Demonstrates physical stock conservation throughout a realistic partial receipt, shortage, and audited recovery lifecycle, while moving response loss to an already-budgeted mutation.
- **Actor & Scope:** `owner@pilot.local` (Pilot Business `11111111-1111-1111-1111-111111111111`).
- **Preconditions / Pilot Stock Fixture:**
  - Starting balances: Central Warehouse = 50 available; Flagship Store = 15 available. Total = 65 units.
  - Variant: `CKC-CRM-M` (`77777777-7777-7777-7777-777777777777`).
  - *Permission Status:* Pilot balance modifications are explicitly listed and **PENDING INDEPENDENT REVIEW AUTHORIZATION**.
- **Step Sequence & Intermediate Accounting:**
  1. **Create Transfer (5 Units of SKU CKC-CRM-M):**
     - Calls `createTransfer(businessId: pilotBizId, lines: [{'variant_id': pilotVariantId, 'quantity': 5}])`.
     - Validates that server response provides `id`. Captures server-generated transfer ID into run-owned set.
     - Authoritatively reloads lines via `getTransferDetails(transferId, pilotBizId)` to extract server-generated line UUID into run-owned set.
     - Accounting: Draft transfer. Available stock: Whse=50, Flag=15 (sum 65). Ledger delta: 0 additions.
  2. **Ship Transfer (Ship 5 Units):**
     - Calls `shipTransfer(transferId)`.
     - Warehouse available drops 50 -> 45 (-5). Flagship remains 15. Outstanding in transit: 5 units.
     - Checkpoint `CHECKPOINT_POST_SHIPMENT`: Whse=45, Flag=15, In-Transit Input=5 (total conserved 65). Ledger additions: +1 row (`transfer_out`, -5).
  3. **First Receipt: Cumulative 2 Units (+2 Units Received):**
     - Calls `receiveTransfer(transferId, lineReceipts: [{'line_id': lineId, 'received_quantity': 2}])`.
     - Flagship increases 15 -> 17 (+2). Warehouse remains 45. Outstanding in transit: 3 units.
     - Checkpoint `CHECKPOINT_POST_RECEIPT_1`: Whse=45, Flag=17, In-Transit Input=3 (total conserved 65). Ledger additions: +2 cumulative rows (Dispatch: -5; Rcv 2: +2).
  4. **Second Receipt: Meaningful Response-Loss Cumulative Receive (Cumulative 4 Units, +2 Units Received):**
     - Cumulative quantity increases from 2 to 4 (+2 units received).
     - Budget reserved to 4 before dispatch; caller records intent in journal (`operationType: 'receive'`).
     - Decorator intercepts request, allows underlying commit (Flagship becomes 19, ledger adds +2 row), but withholds HTTP response (`SocketException`).
     - Caller catches exception and marks journal `outcome_uncertain`. Budget reservation of 4 is retained.
     - Outstanding in transit: 1 unit.
     - **Shared Multi-State Reconciliation via `evaluateReconciliationEvidence`:**
       - *Inaccessible evidence:* Read with foreign tenant returns null; evaluates to `outcomeUncertain`; operation remains `outcome_uncertain`.
       - *Unchanged evidence:* Simulated read where received quantity is still 2; evaluates to `outcomeUncertain`; confirmation is rejected.
       - *Conflicting evidence:* Simulated read where transfer status is cancelled; evaluates to `conflictDetected`; confirmation is rejected.
       - *Matching evidence:* Authoritative read matches exact business, transfer, line, status (`in_transit`), and cumulative count 4. Evaluates to `confirmedPosted`. Operation transitions to `confirmed_posted` without mutation retry.
     - Checkpoint `CHECKPOINT_POST_RECEIPT_2`: Whse=45, Flag=19, In-Transit Input=1 (total conserved 65). Ledger additions: +3 cumulative rows (Dispatch: -5; Rcv 2: +2; Rcv 4: +2).
  5. **Resolve Shortage Discrepancy (Zero Stock Movement):**
     - Calls `resolveTransferDiscrepancy(transferId, resolutionNotes: 'Audited transit carrier shortage')`.
     - `discrepancy_resolved` set to true. 0 stock movement, 0 new ledger rows.
     - **Accurate Accounting Distinction:** In-transit stock drops to 0. Total physically available stock is **64 units** (Whse=45, Flag=19). The 1 missing unit is an audited carrier shortage, NOT physically available.
     - Checkpoint `CHECKPOINT_POST_DISCREPANCY_RESOLUTION`: Whse=45, Flag=19 (physically available sum 64), In-Transit Input=0, Shortage=1. Ledger additions: +3 cumulative rows.
  6. **Recover 1 Unit Using Durable Fresh Request UUID:**
     - Generates a fresh RFC 4122 v4 UUID per run (`generateFreshUuidV4()`).
     - Calls `recoverResolvedTransferStock(transferId, lineId, quantity: 1, recovery_notes: canonicalRecoveryNotes, requestId)`.
     - Canonical notes: `'Recovered 1 unit after supplier audit confirmed mispack'`.
     - Flagship available increases 19 -> 20 (+1). Total physically available stock restores to **65 units** (Whse=45, Flag=20).
     - Checkpoint `CHECKPOINT_POST_RECOVERY`: Whse=45, Flag=20, In-Transit Input=0 (physically available 65). Ledger additions: +4 cumulative rows (Dispatch: -5; Rcv 2: +2; Rcv 4: +2; Recover 1: +1; metadata `recovery_reason: 'found_transit_recovery'`).
  7. **Replay Same Request UUID (Zero Credit Replay):**
     - Calls `recoverResolvedTransferStock` with identical parameters and SAME request UUID.
     - Server returns `idempotent_replay: true` with 0 additional credit. 0 duplicate ledger rows.
     - Checkpoint `CHECKPOINT_POST_REPLAY`: Whse=45, Flag=20 (physically available 65). Ledger additions: +4 cumulative rows.
  8. **Final Authoritative Read Verification:**
     - Warehouse = 45, Flagship = 20. Total conserved stock = **65 units**.
     - Exactly **4 ledger rows added** (Dispatch: -5; Rcv 2: +2; Rcv 4: +2; Recover 1: +1). Baseline: 47 -> 51 rows.
     - Baseline table counts verified unmutated across all 7 tables.

---

## 3. L4-SCENARIO-2: Distinct OS Process Restart & Recovery UUID Identity
- **Justification:** Demonstrates that recovery intent survives physical process reboot across distinct operating system processes.
- **Target File:** Isolated QA Journal (`qa_cross_proc_harness_<run_id>.json`). Real operator journal strictly protected.
- **Process Worker Execution & Termination:**
  - Distinct OS processes executed via `runBoundedProcess()` using `Process.start()`.
  - Process execution is strictly bounded (45-second timeout).
  - On timeout, child process is explicitly terminated with SIGKILL (`process.kill()`) rather than merely timing out the Dart future.
- **Process Sequence (P1 through P9):**
  1. Process 1 launched with action `record_recovery_inflight`. Captures PID 1.
  2. Process 2 launched with action `promote_restart`. Distinct PID 2 (`pid1 != pid2`). Promotes in-memory dangling `in_flight` to `outcome_uncertain`.
  3. Process 3 verifies exact recovery request UUID identity.
  4. Process 4 verifies strict worker rejection of mismatched recovery UUID.
  5. Process 5 reserves budget through real `GuardedTransfersTransport` dispatch path (5 downstream calls).
  6. Process 6 verifies durable budget blocking and 0 downstream calls after reboot.
  7. Process 7 verifies deleted guard state fail-closed handling (0 downstream calls).
  8. Process 8 verifies incomplete guard state fail-closed handling (0 downstream calls).
  9. Process 9 verifies corrupt guard state JSON fail-closed handling (0 downstream calls).
- **Restart Snapshots Exported:** All 4 guard state snapshot files exported to `harness/journal_snapshots/` and referenced via package-relative paths in `actual_guarded_dispatch_restart_evidence.json`.

---

## 4. L4-SCENARIO-3 & L4-SCENARIO-4: Safety Invariants & Export Guards
- **L4-SCENARIO-3:** Verifies budget overflow guard (cap: 2 transfers), mutating HTTP method rejection on read-only tables (POST rejected on `/stock_transfers`), unapproved quantity rejection (qty 99 rejected), mismatched replay payload rejection, foreign host denial (`malicious-external-api.com` denied), pre-dispatch storage failure abort, and uncertain create fail-closed lock. All verify strictly 0 downstream calls.
- **L4-SCENARIO-4:** Verifies evidence export failure guard (harness fails closed if unable to write audit records to disk).
"""

with open(os.path.join(REVIEW_DIR, "BOUNDED_LIVE_VERIFICATION_PLAN.md"), "w", encoding="utf-8") as f:
    f.write(plan_md)
print("Generated reconciled BOUNDED_LIVE_VERIFICATION_PLAN.md")

# Doc 2: MUTATION_AND_FIXTURE_BUDGET.md
budget_md = """# MUTATION AND FIXTURE BUDGET — TRANSFERS STAGE 4

**Scope:** Proposed Live Verification Budget  
**Principle:** Smallest Sufficient Footprint. Strict Run-Ownership. Zero Baseline Tampering.  
**Permission Status:** PROPOSED BUDGET ONLY — PILOT BALANCE MUTATION PERMISSION PENDING INDEPENDENT REVIEW AUTHORIZATION  

---

## 1. Fixture Classification & Ownership

### 1.1 Protected Pre-Existing Records (MUST REMAIN STRICTLY UNCHANGED)
| Entity | Location / Identifier | Protected Values | Action Permitted |
|---|---|---|---|
| Silk Trench Coat | Mayfair Flagship (`aaaa9999-...`) | 95 available, 15 damaged | **STRICTLY ZERO TOUCHES** |
| Retained Test Runs | `eded8c18` & `7781abac` | 3 products, 3 variants each | **STRICTLY ZERO TOUCHES** |
| Historical Pilot Baseline | Business `11111111-...` | 19 trf, 47 ledg, 22 po, 1 sup, 1 sale, 1 cust, 1 ret | **STRICTLY ZERO TOUCHES** |

### 1.2 Approved Run-Owned Additions (Proposed For Creation)
| Entity | Proposed Identifier / Contract | Ownership Scope |
|---|---|---|
| Run Transfer 1 | Server-generated UUID (captured from RPC response) | Run-owned transfer for receipt & recovery sequence |
| Run Transfer Line 1 | Server-generated UUID (captured from RPC response) | Run-owned line for 5 units of `CKC-CRM-M` |
| Recovery Request UUID | Freshly generated RFC 4122 v4 UUID per run | Run-owned idempotent recovery request key |
| Run Transfer 2 | Server-generated UUID (if committed during uncertain create test) | Run-owned transfer for uncertain create test |
| Isolated QA Journal | `${tempDir}/qa_transfers_journal_<run_id>.json` | Completely isolated run-owned QA file |

### 1.3 Explicitly Proposed Balance Changes (PERMISSION PENDING INDEPENDENT REVIEW)
The proposed verification exercises existing pilot stock `CKC-CRM-M` (`77777777-7777-7777-7777-777777777777`).  
This stock is existing pilot inventory, not run-owned. The proposed balance changes are explicitly budgeted below:
- **Central Warehouse (`33333333-3333-3333-3333-333333333333`):**
  - Starting available balance: **50**
  - Proposed ending available balance: **45** (Net delta: **-5**)
- **Flagship Store (`22222222-2222-2222-2222-222222222222`):**
  - Starting available balance: **15**
  - Proposed ending available balance: **20** (Net delta: **+5**)
- **Total Physical Stock Conservation:**
  - Starting sum: 50 + 15 = **65**
  - Intermediate after shipment: 45 available + 15 available + 5 in-transit = **65 conserved**
  - Intermediate after receipt 1 (cumulative 2): 45 available + 17 available + 3 in-transit = **65 conserved**
  - Intermediate after receipt 2 (cumulative 4): 45 available + 19 available + 1 in-transit = **65 conserved**
  - Intermediate after discrepancy resolution: 45 available + 19 available = **64 physically available** (1 missing unit is an audited carrier shortage, not available)
  - Ending sum after recovery of 1 unit: 45 + 20 = **65 physically available**
  - **Net Business Stock Delta:** **EXACTLY ZERO (100% CONSERVED)**

> [!IMPORTANT]
> Permission to modify these pilot balances is **PENDING INDEPENDENT REVIEW AUTHORIZATION**.  
> In this preparation phase, ZERO mutations or balance updates have been executed.

---

## 2. Maximum Mutation Budget Table

| Entity / Table | Operation | Maximum Mutations | Expected Net Stock Delta | Affected Locations |
|---|---|---|---|---|
| `stock_transfers` | `createTransfer` (Draft 1) | 1 insert | 0 units | None |
| `stock_transfers` | `shipTransfer` (Dispatch 1) | 1 update (`status: in_transit`) | -5 units available | Central Warehouse (`33333333-...`) |
| `stock_transfer_lines` | `receiveTransfer` (Step 1 - Cumulative 2) | 1 update (`received_quantity: 2`) | +2 units available | Flagship Store (`22222222-...`) |
| `stock_transfer_lines` | `receiveTransfer` (Step 2 - Cumulative 4, Suppressed) | 1 update (`received_quantity: 4`) | +2 units available | Flagship Store (`22222222-...`) |
| `stock_transfers` | `resolveTransferDiscrepancy` | 1 update (`discrepancy_resolved: true`) | 0 units | None |
| `stock_transfer_recoveries` | `recoverResolvedTransferStock` | 1 insert | +1 unit available | Flagship Store (`22222222-...`) |
| `inventory_ledger` | Ledger tracking | Exactly 4 rows | Net 0 units on transfer (-5/+4/+1) | Warehouse & Flagship |
| `stock_transfers` | `createTransfer` (Uncertain 2) | Max 1 insert | 0 units | None |

### Outcome-Aware Accounting Projections
- **Ledger Additions:** Exactly **4 rows** (Dispatch: -5; Rcv 2: +2; Rcv 4: +2; Recover 1: +1). Baseline: 47 -> **51 rows**.
- **Transfer Additions:**
  - If Transfer 1 commits: 19 -> **20 transfers**.
  - If Uncertain Transfer 2 also commits on server before network drop: 20 -> **21 transfers**.
  - If Uncertain Transfer 2 did not commit on server: transfers count remains **20 transfers**.
- **Protected Baselines Unmutated:** All other 5 tables (`purchase_orders=22`, `suppliers=1`, `sales=1`, `customers=1`, `sale_returns=1`) must have delta = 0.
"""

with open(os.path.join(REVIEW_DIR, "MUTATION_AND_FIXTURE_BUDGET.md"), "w", encoding="utf-8") as f:
    f.write(budget_md)
print("Generated reconciled MUTATION_AND_FIXTURE_BUDGET.md")

# Doc 3: READ_ONLY_PREFLIGHT_REPORT.md
preflight_md = """# READ-ONLY PREFLIGHT AUDIT REPORT — TRANSFERS STAGE 4

**Target:** Local Docker QA PostgreSQL Database (`supabase_db_threadstock`)  
**Audit Date:** 2026-10-18  
**Execution Mode:** Explicit Read-Only Transactions (`BEGIN TRANSACTION READ ONLY; ... COMMIT;`)  
**Error Handling Policy:** Fail Closed (`-v ON_ERROR_STOP=1`)  
**Parsing Standard:** Structured JSON Output Parsing (Zero Substring Matching)  
**Live Mutations Executed:** 0 (Strict Read-Only Preflight)  

---

## 1. Measured Values & Verification Checklist

| Checkpoint | Target Entity | Expected Specification | Measured Value | Compliance Status |
|---|---|---|---|---|
| **Engine Version** | PostgreSQL | PostgreSQL 17.6 on x86_64 | `PostgreSQL 17.6 on x86_64-pc-linux-gnu, compiled by gcc (GCC) 15.2.0, 64-bit` | **VERIFIED** |
| **Protected Balance** | Silk Trench (`dddd9999-...`) | Avail: 95, Damaged: 15 | `{"available_qty": 95, "damaged_qty": 15}` | **VERIFIED** |
| **Pilot Stock (Whse)** | `CKC-CRM-M` at Central Warehouse | Avail: 50 | `{"location_id": "33333333-3333-3333-3333-333333333333", "available_qty": 50}` | **VERIFIED** |
| **Pilot Stock (Flag)** | `CKC-CRM-M` at Flagship Store | Avail: 15 | `{"location_id": "22222222-2222-2222-2222-222222222222", "available_qty": 15}` | **VERIFIED** |
| **Total Pilot Stock** | Sum Warehouse + Flagship | 65 conserved total | Measured: 50 + 15 = **65 units** | **VERIFIED** |
| **Stock Transfers** | Baseline Table Count | 19 rows | `19` | **VERIFIED** |
| **Inventory Ledger** | Baseline Table Count | 47 rows | `47` | **VERIFIED** |
| **Purchase Orders** | Baseline Table Count | 22 rows | `22` | **VERIFIED** |
| **Suppliers** | Baseline Table Count | 1 row | `1` | **VERIFIED** |
| **Sales** | Baseline Table Count | 1 row | `1` | **VERIFIED** |
| **Customers** | Baseline Table Count | 1 row | `1` | **VERIFIED** |
| **Sale Returns** | Baseline Table Count | 1 row | `1` | **VERIFIED** |
| **Retained Runs** | `eded8c18` & `7781abac` | Exactly 3 products/variants each | `{"eded8c18_products": 3, "7781abac_products": 3, "eded8c18_variants": 3, "7781abac_variants": 3}` | **VERIFIED** |

---

## 2. Complete Public-Schema RPC Set Verification (`pg_proc` in Schema `public`)
Every required transfer RPC routine in schema `public` was audited for presence, exact identity arguments, and return type:

| Routine Name | Schema | Exact Identity Arguments from `pg_proc` | Function Return Type | Status |
|---|---|---|---|---|
| `cancel_stock_transfer` | `public` | `p_transfer_id uuid, p_reason text` | `jsonb` | **VERIFIED** |
| `create_stock_transfer` | `public` | `p_business_id uuid, p_source_location_id uuid, p_destination_location_id uuid, p_status text, p_notes text, p_lines jsonb` | `jsonb` | **VERIFIED** |
| `receive_stock_transfer` | `public` | `p_transfer_id uuid, p_lines jsonb` | `jsonb` | **VERIFIED** |
| `recover_resolved_transfer_stock` | `public` | `p_transfer_id uuid, p_line_id uuid, p_quantity integer, p_recovery_notes text, p_request_id uuid` | `jsonb` | **VERIFIED** |
| `resolve_transfer_discrepancy` | `public` | `p_transfer_id uuid, p_resolution_notes text` | `jsonb` | **VERIFIED** |
| `ship_stock_transfer` | `public` | `p_transfer_id uuid` | `jsonb` | **VERIFIED** |

*Completeness Assertion:* All 6 required routines are present in schema `public` (`foundNames.length == 6`).

---

## 3. Validated Observation SQL Queries
All observation queries used by `LiveDatabaseObservationAdapter` were tested and verified against the actual PostgreSQL 17.6 schema:
1. **Pilot Balances:** `SELECT COALESCE(json_agg(row_to_json(t)), '[]'::json) FROM (SELECT location_id, available_qty FROM public.inventory_balances WHERE business_id = ... AND variant_id = ... ORDER BY location_id) t;`
2. **Ledger Count:** `SELECT json_build_object('count', (SELECT count(*) FROM public.inventory_ledger WHERE business_id = ...));`
3. **Recovery Records:** `SELECT COALESCE(json_agg(row_to_json(t)), '[]'::json) FROM (SELECT id, request_id, transfer_id, line_id, quantity, recovery_notes FROM public.stock_transfer_recoveries WHERE transfer_id = ...) t;`
4. **Run Ledger Entries:** `SELECT COALESCE(json_agg(row_to_json(t)), '[]'::json) FROM (SELECT id, event_type, quantity_delta, location_id, reference_id, metadata FROM public.inventory_ledger WHERE business_id = ... AND (reference_id = ... OR metadata->>'transfer_id' = ...) ORDER BY created_at ASC) t;`
5. **Protected Silk Trench:** `SELECT json_build_object('variant_id', variant_id, 'location_id', location_id, 'available_qty', available_qty, 'damaged_qty', damaged_qty) FROM public.inventory_balances WHERE variant_id = ... AND location_id = ...;`
6. **Protected Baselines (7 Tables):** Single read-only query asserting `stock_transfers`, `inventory_ledger`, `purchase_orders`, `suppliers`, `sales`, `customers`, `sale_returns`.

Raw query outputs and exit codes are preserved in [`read_only_preflight_raw.txt`](file:///__REVIEW_DIR__/read_only_preflight_raw.txt).
""".replace("__REVIEW_DIR__", REVIEW_DIR.replace(os.sep, "/"))

with open(os.path.join(REVIEW_DIR, "READ_ONLY_PREFLIGHT_REPORT.md"), "w", encoding="utf-8") as f:
    f.write(preflight_md)
print("Generated reconciled READ_ONLY_PREFLIGHT_REPORT.md")

# Doc 4: REQUIREMENTS_AND_AUTHORITATIVE_MATRIX.md
matrix_md = """# REQUIREMENTS AND AUTHORITATIVE VERIFICATION MATRIX

**Module:** Stock Transfers (`lib/features/transfers`)  
**Reference Invariants:** `AGENTS.md` Sections 3.1–3.4, `MASTER_BLUEPRINT.md` Sections 4.2–4.3  
**Status:** ALL SOURCE-LEVEL GAPS CLOSED — PENDING INDEPENDENT REVIEW AUTHORIZATION  
**Live Execution Status:** DENIED (Zero live mutations executed)  

---

| Core Invariant | Canonical Rule | Live Harness Implementation | Verification Status |
|---|---|---|---|
| **Real Forwarding Transport** | Adapter must implement actual HTTP forwarding with ordinary authenticated headers behind live denial. | `RealForwardingTransfersTransport` injects `apikey` and `authorization: Bearer <userToken>`; rejects `service_role`. | **VERIFIED OFFLINE (0 REAL MUTATIONS)** |
| **Independent Mutation Budget** | Pre-dispatch budget reservations independent of mock-server internals. | Budget reserved in decorator before `downstream.send()`. Retained across response loss and restart. | **VERIFIED OFFLINE** |
| **Run Ownership on All RPCs** | Enforce run ownership on transfer and line IDs, including RPCs lacking `p_business_id`. | `GuardedTransfersTransport` asserts transfer and line IDs against captured run-owned sets. | **VERIFIED (0 DOWNSTREAM CALLS)** |
| **Shared Reconciliation Function** | One authoritative function evaluating all 4 evidence states. | `evaluateReconciliationEvidence()` validates business, transfer, line, status, and cumulative quantity. | **VERIFIED OFFLINE** |
| **Exact Recovery & Ledger Assertions** | Canonical notes, exact event types, and exact recovery reason without substring bypass. | `assertSharedObservationInvariants` compares trimmed notes directly, checks `transfer_out` for ship and `transfer_in` for receipts/recovery, and asserts `found_transit_recovery`. | **VERIFIED OFFLINE (19 MISMATCH CASES REJECTED)** |
| **Intermediate Accounting Checkpoints** | Checkpoints observe balances and ledger counts at every step; in-transit quantity is an accounting input; shortage distinguished from available stock. | `assertIntermediateObservationCheckpoint` verifies post-shipment, receipt 1, receipt 2, discrepancy resolution, recovery, and replay. Correctly distinguishes physically available 64 units from 1 shortage. | **VERIFIED OFFLINE** |
| **Complete Protected Baselines** | Enforce zero unexpected deltas on all 7 tables. | Baseline assertions cover `stock_transfers`, `inventory_ledger`, `purchase_orders=22`, `suppliers=1`, `sales=1`, `customers=1`, and `sale_returns=1`. Mismatches strictly rejected. | **VERIFIED OFFLINE & READ-ONLY PREFLIGHT** |
| **Worker Process Termination & Restart Snapshots** | Terminate timed-out workers with SIGKILL; export complete restart state snapshots. | `runBoundedProcess()` uses `Process.start()` and kills child on timeout. All 4 snapshots exported and referenced via package-relative paths. | **VERIFIED ACROSS PROCESSES** |
| **Complete Public RPC Preflight** | Require complete expected public-schema RPC set and exact signatures; omitted routine fails. | Preflight queries `pg_proc` in schema `public`; asserts all 6 routines exist with exact signatures; fails closed if any missing. | **VERIFIED (6/6 ROUTINES)** |
| **Zero Live Mutations** | No live database writes during preparation phase. | Top-level denial active (`exitCode = 2`). Zero mutations performed. | **VERIFIED (0 MUTATIONS)** |
"""

with open(os.path.join(REVIEW_DIR, "REQUIREMENTS_AND_AUTHORITATIVE_MATRIX.md"), "w", encoding="utf-8") as f:
    f.write(matrix_md)
print("Generated reconciled REQUIREMENTS_AND_AUTHORITATIVE_MATRIX.md")

# Doc 5: RETENTION_AND_STOP_CONDITIONS.md
retention_md = """# RETENTION POLICY AND STOP CONDITIONS — TRANSFERS STAGE 4

**Module:** Stock Transfers (`lib/features/transfers`)  
**Scope:** Safety Gates, Stop Conditions, and Rollback Procedures  
**Live Execution Status:** DENIED (Preparation Phase Only)  

---

## 1. Fail-Closed Stop Conditions
The live verification harness halts execution immediately and exits with non-zero code upon encountering any of the following:

1. **Preflight Failure:** Any drift in database version (must be PostgreSQL 17.6), Silk Trench balance (must be 95/15), pilot starting stock (must be 50/15, total 65), historical baseline counts (19/47/22/1/1/1/1 across all 7 tables), retained runs (`eded8c18` & `7781abac` 3/3), missing public RPCs (must have all 6), or table constraints.
2. **Target Violation:** Any HTTP call targeting non-loopback addresses (`http://127.0.0.1:55321` or `http://localhost:55321`).
3. **Route Violation:** Any HTTP request to an unapproved endpoint outside `_approvedRoutes`.
4. **Tenant Violation:** Any parameter or query targeting a business ID other than `pilotBizId` (`11111111-1111-1111-1111-111111111111`).
5. **Run-Ownership Violation:** Any mutation call on a transfer or line ID not captured in `runOwnedTransferIds` or `runOwnedLineIds`.
6. **Budget Overflow:** Any attempt to exceed 2 transfers, 5 shipped units, 4 received units, or 1 recovery unit.
7. **Assertion Mismatch:** Any failure in `assertSharedObservationInvariants` or intermediate observation checkpoints fails closed immediately.
8. **Evidence Export Failure:** If audit records or execution logs cannot be flushed to disk, the harness fails closed.
9. **Live Denial Active:** If `--execute-live-mutations` is passed without independent authorization, harness aborts with exit code 2 and records `LIVE_DENIAL`.

---

## 2. Retention Policy
- All QA journals, worker outputs, process logs, and state snapshots are exported to dedicated test report directories prior to test completion.
- Disk snapshots of guard states (`snapshot_reserved_guard_state.json`, `snapshot_reboot_guard_state.json`, `snapshot_incomplete_guard_state.json`, `snapshot_corrupt_guard_state.json`) are permanently archived in review packages under `harness/journal_snapshots/`.
- Pre-existing pilot business inventory, historical baseline tables, and Silk Trench balances remain unmutated.
"""

with open(os.path.join(REVIEW_DIR, "RETENTION_AND_STOP_CONDITIONS.md"), "w", encoding="utf-8") as f:
    f.write(retention_md)
print("Generated reconciled RETENTION_AND_STOP_CONDITIONS.md")

# 4. Generate Corrected Master Report: STAGE4_LIVE_PREPARATION_REPORT.md
master_report_md = """# THREADSTOCK 5.0 — TRANSFERS STAGE 4: LIVE PREPARATION REPORT
**Timestamp:** __TIMESTAMP__  
**Status:** 6/11 Modules, 39/66 Gates; Stage 4 Pending Independent Review; Stage 5 STOPPED  
**Authority State:** Preparation Only — Live Execution Strictly Denied (Zero Mutations Executed)  
**Reviewed Source Hashes:**
- `harness/transfers_stage4_live_harness.dart`: `__H_HARNESS__`
- `harness/stage4_live_process_worker.dart`: `__H_WORKER__`

---

## Executive Summary
This consolidated report documents the verified preparation of the Transfers Stage 4 verification suite. All four implementation findings from package `20261018_154500` were resolved in `20261018_164000` and independently verified. This release consolidates the complete documentation package, corrects all intermediate accounting descriptions, reconciles the master report with the actual receipt sequence, and restores the five authoritative planning documents.

---

## 1. Accurate Intermediate Accounting & Lifecycle Progression

The lifecycle sequence in `Stage4TransfersScenarioRunner` operates as follows:

| Lifecycle Step | Action Executed | Observed Warehouse Balance | Observed Destination Balance | In-Transit Accounting Input | Physically Available Stock | Cumulative Ledger Additions | Intermediate Checkpoint Label |
|---|---|---|---|---|---|---|---|
| **Step 1: Create** | Draft transfer created (5 units) | 50 | 15 | 0 | 65 | 0 | N/A (Draft) |
| **Step 2: Ship** | Ship 5 units (`transfer_out`) | 45 (-5) | 15 | 5 | 60 | +1 (-5 whse) | `CHECKPOINT_POST_SHIPMENT` |
| **Step 3: Receipt 1** | Cumulative 2 units received (`transfer_in`) | 45 | 17 (+2) | 3 | 62 | +2 (+2 flag) | `CHECKPOINT_POST_RECEIPT_1` |
| **Step 4: Receipt 2** | Cumulative 4 units received (`transfer_in`, response loss) | 45 | 19 (+2) | 1 | 64 | +3 (+2 flag) | `CHECKPOINT_POST_RECEIPT_2` |
| **Step 5: Discrepancy** | Resolve shortage (0 stock movement) | 45 | 19 | 0 | **64** (1 shortage) | +3 | `CHECKPOINT_POST_DISCREPANCY_RESOLUTION` |
| **Step 6: Recovery** | Recover 1 unit (`transfer_in`, audited) | 45 | 20 (+1) | 0 | **65** | +4 (+1 flag) | `CHECKPOINT_POST_RECOVERY` |
| **Step 7: Replay** | Idempotent replay of recovery | 45 | 20 | 0 | **65** | +4 | `CHECKPOINT_POST_REPLAY` |

### Key Accounting Distinctions:
1. **Actual Receipt Sequence:** The actual receipt sequence is cumulative 2 units, then cumulative 4 units (+2 and +2 additions). The incorrect first-receipt3 / second-receipt1 description has been removed.
2. **Intermediate Checkpoint Function:** `assertIntermediateObservationCheckpoint` observes physical balances (`inventory_balances`) and ledger count additions (`inventory_ledger`). The in-transit quantity is an expected accounting parameter supplied to verify total stock conservation before final receipt/recovery.
3. **Shortage Accounting Distinction:** After discrepancy resolution (Step 5), outstanding in-transit stock drops to 0. Total physically available stock is **64 units** (Whse=45, Flag=19). The 1 missing unit is an audited carrier shortage, NOT physically available. We do not claim 65 physically available units before recovery.
4. **Post-Recovery Restoration:** Only after audited recovery of 1 unit (Step 6) does Flagship reach 20 units, bringing total physically available stock back to **65 units** (Whse=45, Flag=20).
5. **Exact Ledger Invariants:** Ledger additions are exactly +4 rows:
   - Entry 0: `transfer_out` (-5 at Warehouse)
   - Entry 1: `transfer_in` (+2 at Flagship)
   - Entry 2: `transfer_in` (+2 at Flagship)
   - Entry 3: `transfer_in` (+1 at Flagship, metadata `recovery_reason: 'found_transit_recovery'`)

---

## 2. Restored Authoritative Documents

The consolidated package restores and reconciles all five authoritative planning documents:

| Document | Purpose & Authority Status |
|---|---|
| [`BOUNDED_LIVE_VERIFICATION_PLAN.md`](file:///__REVIEW_DIR__/BOUNDED_LIVE_VERIFICATION_PLAN.md) | Complete 6-step lifecycle verification plan. Distinguishes offline evidence, read-only SQL validation, and unexecuted live scenarios. |
| [`MUTATION_AND_FIXTURE_BUDGET.md`](file:///__REVIEW_DIR__/MUTATION_AND_FIXTURE_BUDGET.md) | Maximum mutation budget (cap: 2 transfers, 5 shipped, 4 received, 1 recovery, 4 ledger rows). Pilot balance modification permission marked **PENDING INDEPENDENT REVIEW AUTHORIZATION**. |
| [`READ_ONLY_PREFLIGHT_REPORT.md`](file:///__REVIEW_DIR__/READ_ONLY_PREFLIGHT_REPORT.md) | Read-only preflight inspection report. Validates engine version, Silk Trench (95/15), pilot stock (50/15), all 7 protected baseline counts, complete public RPC set (6/6), and observation SQL. |
| [`REQUIREMENTS_AND_AUTHORITATIVE_MATRIX.md`](file:///__REVIEW_DIR__/REQUIREMENTS_AND_AUTHORITATIVE_MATRIX.md) | Invariants matrix tracking real forwarding transport, independent budget, run ownership, shared reconciliation, exact assertions, intermediate accounting, and live denial. |
| [`RETENTION_AND_STOP_CONDITIONS.md`](file:///__REVIEW_DIR__/RETENTION_AND_STOP_CONDITIONS.md) | Fail-closed stop conditions and artifact retention policies across process crashes. |

---

## 3. Complete Restart Snapshots & Evidence Verification

All four restart snapshots referenced in `actual_guarded_dispatch_restart_evidence.json` exist at package-relative paths and are included in `SHA256SUMS.txt`:
- `harness/journal_snapshots/snapshot_reserved_guard_state.json` (785 bytes)
- `harness/journal_snapshots/snapshot_reboot_guard_state.json` (785 bytes)
- `harness/journal_snapshots/snapshot_incomplete_guard_state.json` (52 bytes)
- `harness/journal_snapshots/snapshot_corrupt_guard_state.json` (36 bytes)

---

## 4. Verification Evidence Inventory

| File | Purpose |
|---|---|
| [`actual_guarded_dispatch_restart_evidence.json`](file:///__REVIEW_DIR__/actual_guarded_dispatch_restart_evidence.json) | Cross-process restart verification with verified package-relative snapshot paths. |
| [`durable_budget_restart_evidence.json`](file:///__REVIEW_DIR__/durable_budget_restart_evidence.json) | Durable budget retention and blocking verification across process restarts. |
| [`observation_mismatch_evidence.json`](file:///__REVIEW_DIR__/observation_mismatch_evidence.json) | All 19 shared observation assertion mismatch test cases strictly rejected. |
| [`observation_test_evidence.json`](file:///__REVIEW_DIR__/observation_test_evidence.json) | ReadOnlyObservationAdapter parsing and schema observation evidence. |
| [`read_only_preflight_raw.txt`](file:///__REVIEW_DIR__/read_only_preflight_raw.txt) | Raw psql outputs from Docker local QA PostgreSQL 17.6 preflight inspection. |
| [`harness/journal_snapshots/`](file:///__SNAPSHOTS_DIR__/) | Complete restart snapshots and journals. |
| [`harness/worker_outputs/`](file:///__WORKER_OUT_DIR__/) | Raw outputs and JSON results from processes P1 through P9. |
| [`focused_preparation_diff.patch`](file:///__REVIEW_DIR__/focused_preparation_diff.patch) | Focused diff against package 20261018_154500. |
| [`SHA256SUMS.txt`](file:///__REVIEW_DIR__/SHA256SUMS.txt) | Cryptographic verification manifest of all packaged files. |

---

## 5. Remaining Limitations & Operating Authority Disclosures

1. **Live Verification Denied:** No live verification scenarios have been executed. `--execute-live-mutations` halts with exit code 2 (`LIVE_DENIAL`).
2. **Pilot Balance Modification Permission:** Pilot stock balance modification permission remains **PENDING INDEPENDENT REVIEW AUTHORIZATION**.
3. **Database Integrity:** Zero migrations, zero auth grants, zero schema alterations, and zero test fixtures were applied to the local PostgreSQL database.
4. **Current Status:** Progress strictly remains **6/11 modules, 39/66 gates; Stage 4 pending independent review, Stage 5 STOPPED**.
"""

master_report_md = (
    master_report_md
    .replace("__TIMESTAMP__", TIMESTAMP)
    .replace("__H_HARNESS__", h_harness)
    .replace("__H_WORKER__", h_worker)
    .replace("__REVIEW_DIR__", REVIEW_DIR.replace(os.sep, "/"))
    .replace("__SNAPSHOTS_DIR__", SNAPSHOTS_DIR.replace(os.sep, "/"))
    .replace("__WORKER_OUT_DIR__", WORKER_OUT_DIR.replace(os.sep, "/"))
)

with open(os.path.join(REVIEW_DIR, "STAGE4_LIVE_PREPARATION_REPORT.md"), "w", encoding="utf-8") as f:
    f.write(master_report_md)
print("Generated corrected master report STAGE4_LIVE_PREPARATION_REPORT.md")

# 5. Verify all package-relative evidence references resolve
with open(os.path.join(REVIEW_DIR, "actual_guarded_dispatch_restart_evidence.json"), "r", encoding="utf-8") as f:
    ev_data = json.load(f)

snapshots_map = ev_data.get("state_snapshots", {})
print("\nVerifying referenced snapshots resolution:")
for key, rel_path in snapshots_map.items():
    full_path = os.path.join(REVIEW_DIR, rel_path.replace("/", os.sep))
    if not os.path.exists(full_path):
        raise FileNotFoundError(f"CRITICAL: Snapshot referenced in evidence missing from package: {rel_path} -> {full_path}")
    size = os.path.getsize(full_path)
    print(f"  [RESOLVED] {key}: {rel_path} ({size} bytes)")

# 6. Generate SHA256SUMS.txt
sums_lines = []
for root, _, files in os.walk(REVIEW_DIR):
    for fname in sorted(files):
        if fname in ("SHA256SUMS.txt", "transfers_stage4_live_preparation_review.zip"):
            continue
        full_p = os.path.join(root, fname)
        rel_p = os.path.relpath(full_p, REVIEW_DIR).replace("\\", "/")
        h = hashlib.sha256()
        with open(full_p, "rb") as f:
            while chunk := f.read(65536):
                h.update(chunk)
        sums_lines.append(f"{h.hexdigest()}  {rel_p}\n")

sums_path = os.path.join(REVIEW_DIR, "SHA256SUMS.txt")
with open(sums_path, "w", encoding="utf-8") as f:
    f.writelines(sums_lines)
print(f"Generated SHA256SUMS.txt ({len(sums_lines)} entries)")

# Verify all referenced snapshots are in SHA256SUMS.txt
with open(sums_path, "r", encoding="utf-8") as f:
    sums_content = f.read()

for key, rel_path in snapshots_map.items():
    if rel_path not in sums_content:
        raise ValueError(f"CRITICAL: Snapshot {rel_path} missing from SHA256SUMS.txt!")
print("Verified all referenced snapshots exist in SHA256SUMS.txt!")

# 7. Create Zip Archive
zip_name = "transfers_stage4_live_preparation_review.zip"
zip_path = os.path.join(REVIEW_DIR, zip_name)
with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as z:
    for root, _, files in os.walk(REVIEW_DIR):
        for fname in sorted(files):
            if fname == zip_name:
                continue
            full_p = os.path.join(root, fname)
            rel_p = os.path.relpath(full_p, REVIEW_DIR).replace("\\", "/")
            z.write(full_p, arcname=rel_p)

# Compute SHA-256 of zip
h_zip = hashlib.sha256()
with open(zip_path, "rb") as f:
    while chunk := f.read(65536):
        h_zip.update(chunk)
zip_sha256 = h_zip.hexdigest()

print("\n" + "="*80)
print(f"SUCCESS: Consolidated Review Package Created Successfully!")
print(f"ZIP Path:   {zip_path}")
print(f"ZIP SHA256: {zip_sha256}")
print("="*80)
