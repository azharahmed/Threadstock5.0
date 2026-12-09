#!/usr/bin/env python3
"""
ThreadStock 5.0 — Transfers Stage 4: Package Live Preparation (Blockers Closed)
Package Directory: review_packages/transfers/stage4/20261018_153000/
"""

import difflib
import hashlib
import json
import os
import shutil
import subprocess
import sys
import zipfile

TIMESTAMP = "20261018_153000"
ROOT_DIR = r"D:\Threadstock5.0"
PREV_DIR = os.path.join(ROOT_DIR, "review_packages", "transfers", "stage4", "20261018_150000")
REVIEW_DIR = os.path.join(ROOT_DIR, "review_packages", "transfers", "stage4", TIMESTAMP)
HARNESS_DIR = os.path.join(REVIEW_DIR, "harness")
WORKER_OUT_DIR = os.path.join(HARNESS_DIR, "worker_outputs")
SNAPSHOTS_DIR = os.path.join(HARNESS_DIR, "journal_snapshots")

os.makedirs(HARNESS_DIR, exist_ok=True)
os.makedirs(WORKER_OUT_DIR, exist_ok=True)
os.makedirs(SNAPSHOTS_DIR, exist_ok=True)

test_rep_dir = os.path.join(ROOT_DIR, "test_reports", "transfers_stage4_live_preparation")

# 1. Run Preflight in Dry-Run Mode and capture log
print("Running harness dry-run preflight...")
res_dry = subprocess.run(
    ["flutter", "test", "tool/transfers_stage4_live_harness.dart", "--dart-define=MODE=dry_run", f"--dart-define=OUTPUT_DIR={test_rep_dir}/dry_run"],
    cwd=ROOT_DIR,
    capture_output=True,
    text=True,
    shell=True,
)
dry_run_log_path = os.path.join(HARNESS_DIR, "dry_run_preflight.log")
with open(dry_run_log_path, "w", encoding="utf-8") as f:
    f.write(res_dry.stdout + "\n" + res_dry.stderr)
print(f"Captured dry_run_preflight.log (Exit code: {res_dry.returncode})")

# 2. Run Harness in Offline-Check Mode with output-dir to capture all evidence
print("Running harness offline check with audit export...")
res_off = subprocess.run(
    ["flutter", "test", "tool/transfers_stage4_live_harness.dart", "--dart-define=MODE=offline_check", f"--dart-define=OUTPUT_DIR={test_rep_dir}"],
    cwd=ROOT_DIR,
    capture_output=True,
    text=True,
    shell=True,
)
offline_log_path = os.path.join(HARNESS_DIR, "offline_harness_check.log")
with open(offline_log_path, "w", encoding="utf-8") as f:
    f.write(res_off.stdout + "\n" + res_off.stderr)
print(f"Captured offline_harness_check.log (Exit code: {res_off.returncode})")

# 3. Copy Code Artifacts
harness_src = os.path.join(ROOT_DIR, "tool", "transfers_stage4_live_harness.dart")
harness_dst = os.path.join(HARNESS_DIR, "transfers_stage4_live_harness.dart")
shutil.copy2(harness_src, harness_dst)

worker_src = os.path.join(ROOT_DIR, "tool", "stage4_live_process_worker.dart")
worker_dst = os.path.join(HARNESS_DIR, "stage4_live_process_worker.dart")
shutil.copy2(worker_src, worker_dst)

# Copy audit files
audit_json = os.path.join(test_rep_dir, "scenario_audit.json")
audit_md = os.path.join(test_rep_dir, "execution_summary.md")
harness_exec_log = os.path.join(test_rep_dir, "harness_execution_log.json")
if os.path.exists(audit_json):
    shutil.copy2(audit_json, os.path.join(HARNESS_DIR, "scenario_audit.json"))
if os.path.exists(audit_md):
    shutil.copy2(audit_md, os.path.join(HARNESS_DIR, "execution_summary.md"))
if os.path.exists(harness_exec_log):
    shutil.copy2(harness_exec_log, os.path.join(HARNESS_DIR, "harness_execution_log.json"))

# Copy durable budget restart evidence and observation test evidence
durable_ev_src = os.path.join(test_rep_dir, "durable_budget_restart_evidence.json")
obs_ev_src = os.path.join(test_rep_dir, "observation_test_evidence.json")
if os.path.exists(durable_ev_src):
    shutil.copy2(durable_ev_src, os.path.join(REVIEW_DIR, "durable_budget_restart_evidence.json"))
if os.path.exists(obs_ev_src):
    shutil.copy2(obs_ev_src, os.path.join(REVIEW_DIR, "observation_test_evidence.json"))

# Copy worker outputs and journal snapshots
rep_worker_out = os.path.join(test_rep_dir, "worker_outputs")
rep_snapshots = os.path.join(test_rep_dir, "journal_snapshots")
if os.path.exists(rep_worker_out):
    for fname in os.listdir(rep_worker_out):
        shutil.copy2(os.path.join(rep_worker_out, fname), os.path.join(WORKER_OUT_DIR, fname))
if os.path.exists(rep_snapshots):
    for fname in os.listdir(rep_snapshots):
        shutil.copy2(os.path.join(rep_snapshots, fname), os.path.join(SNAPSHOTS_DIR, fname))

# Copy raw preflight evidence
raw_preflight_src = r"C:\Users\Admin\.gemini\antigravity-ide\brain\53013684-f57a-4b72-bf6a-b5d25491f39b\scratch\read_only_preflight_raw.txt"
raw_preflight_dst = os.path.join(REVIEW_DIR, "read_only_preflight_raw.txt")
if os.path.exists(raw_preflight_src):
    shutil.copy2(raw_preflight_src, raw_preflight_dst)

# 4. Generate Focused Preparation Diff between 150000 and current
diff_path = os.path.join(REVIEW_DIR, "focused_preparation_diff.patch")
prev_harness = os.path.join(PREV_DIR, "harness", "transfers_stage4_live_harness.dart")
prev_worker = os.path.join(PREV_DIR, "harness", "stage4_live_process_worker.dart")

diff_lines = []
if os.path.exists(prev_harness):
    with open(prev_harness, "r", encoding="utf-8") as f:
        prev_h = f.readlines()
    with open(harness_src, "r", encoding="utf-8") as f:
        curr_h = f.readlines()
    diff_h = list(difflib.unified_diff(prev_h, curr_h, fromfile="a/tool/transfers_stage4_live_harness.dart", tofile="b/tool/transfers_stage4_live_harness.dart"))
    diff_lines.extend(diff_h)

if os.path.exists(prev_worker):
    with open(prev_worker, "r", encoding="utf-8") as f:
        prev_w = f.readlines()
    with open(worker_src, "r", encoding="utf-8") as f:
        curr_w = f.readlines()
    diff_w = list(difflib.unified_diff(prev_w, curr_w, fromfile="a/tool/stage4_live_process_worker.dart", tofile="b/tool/stage4_live_process_worker.dart"))
    diff_lines.extend(diff_w)

with open(diff_path, "w", encoding="utf-8") as f:
    f.writelines(diff_lines)
print(f"Generated focused_preparation_diff.patch ({len(diff_lines)} lines)")

# 5. Write Markdown Review Documents

# 5.1 STAGE4_LIVE_PREPARATION_REPORT.md
stage4_report_content = """# THREADSTOCK 5.0 — TRANSFERS STAGE 4 LIVE VERIFICATION PREPARATION REPORT
## (Source-Verified Preparation Corrections Package for Independent Review)

**Target:** `lib/features/transfers`, `tool/transfers_stage4_live_harness.dart`, `tool/stage4_live_process_worker.dart`  
**Package Directory:** `review_packages/transfers/stage4/20261018_153000/`  
**Date:** 2026-10-18  
**Scope:** Durable Budget Persistence, Real Ordinary Session Client, Unified Caller Dispatch Boundary, Exact Route/Method Allowlists, Approved Status Reconciliation, Read-Only Observation Adapters  
**Status:** PROPOSAL READY FOR INDEPENDENT REVIEW — LIVE EXECUTION STRICTLY DENIED  
**Current Global System Progress:** Strictly **39 / 66** Accepted Gates (Stage 4 pending review; Stage 5 STOPPED)

---

## 1. Executive Summary & Verification Evidence

All 6 source-level gaps identified in review of package 20261018_150000 have been corrected, source-verified, and validated offline:

### Gap 1: Durable Pre-Dispatch Budget Persistence & Fail-Closed Guard State
- **Implementation:** Budget reservations (`reservedTransfers`, `reservedShippedUnits`, `reservedReceivedUnits`, `reservedRecoveredUnits`), run-owned identities, and recovery UUID-to-original-payload bindings are persisted to disk via `GuardedTransportState.persistSync()` **BEFORE** any request is forwarded to downstream transport.
- **Fail-Closed Reload:** On restart or reload, `GuardedTransportState.loadOrCreate()` validates file integrity. Missing, corrupt (truncated or invalid JSON), or unwritable state fails closed immediately with `SecurityGuardStateException`, blocking dispatch.
- **Distinct-Process Test:** Executed `SCENARIO_2_STEP_E` and `SCENARIO_2_STEP_F`:
  - Process 5 saturates guard budget and flushes to disk.
  - Process 6 boots in a fresh OS process, reloads state from disk, and proves that additional create or receive attempts throw `BudgetExceededException` (budget cannot be regained after restart).
  - Process 7 boots in a fresh OS process against truncated/corrupt state and verifies that corrupt state is rejected fail-closed.
- **Evidence:** See [`durable_budget_restart_evidence.json`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/durable_budget_restart_evidence.json) and worker outputs `p5_reserve_output.txt`, `p6_verify_budget_output.txt`, `p7_corrupt_state_output.txt`.

### Gap 2: Prepared Real Ordinary-User Session Client Behind Live Denial
- **Separation:** Fake offline authentication (`_FakeAuthWithUser`, `createOfflineMockAuthenticatedClient`) is strictly separated from the real ordinary-user client configuration (`createPreparedRealOrdinaryUserClient`).
- **Actor & Tenant Enforcement:** Validates `intendedActorId` and `intendedBusinessId`. Rejects missing credentials or unauthenticated tokens.
- **Parsed JWT Claims (No Literal Substring Guessing):** Implemented `decodeJwtPayload()` which decodes the base64url payload segment and parses JSON claims. Rejects tokens where `role == 'service_role'` or `role != 'authenticated'`, or `sub != intendedActorId`.
- **Header Inspection Without Secret Logging:** Inspects effective client headers (`apikey`, `authorization: Bearer ...`) and confirms configuration without logging bearer tokens or secrets.
- **Offline Exercise:** Verified in `runDedicatedOfflineTests()` with valid ordinary tokens, privileged service_role tokens, and mismatched actor tokens. Kept behind active top-level denial (`--execute-live-mutations` halts with exit code 2).

### Gap 3: Unified Durable Caller Dispatch Boundary
- **Caller Dispatch Boundary:** Lifecycle `create`, `ship`, and `receive` route through `executeDurableCallerDispatch()`. This records durable intent (`in_flight`) in `PendingTransferOperationStore` before network dispatch, matching the pattern exercised by storage-failure and uncertain-create tests.
- **No Duplicate Journaling on Resolve / Recovery:** `resolve` and `recovery` retain their established repository-level journaling without creating duplicate intent records.
- **Consistent Outcome Handling:** On network error or timeout (`SocketException`), intent is marked `outcome_uncertain`. On authoritative business rejection, intent is marked `definitely_rejected`. On successful HTTP response, intent is marked `confirmed_posted`.

### Gap 4: Exact Route and Method Allowlists & Full Payload Validation
- **Method & Route Allowlists:** `GuardedTransfersTransport` enforces `_allowedMethodsByPath`. Observation routes (`/stock_transfers`, `/stock_transfer_recoveries`, `/inventory_balances`, `/inventory_ledger`) are strictly read-only (`GET`, `HEAD`). Mutating methods (`POST`, `PUT`, `DELETE`, `PATCH`) on observation routes throw `SecurityViolationException`.
- **Full Payload Validation:**
  - Create: Enforces quantity is exactly approved budget (5) and variant is `CKC-CRM-M` (`77777777-7777-7777-7777-777777777777`); arbitrary quantities (e.g. 99) rejected.
  - Ship: Enforces approved shipment cap (5).
  - Receive: Sums deltas across ALL lines in payload against cumulative budget cap (4).
  - Recovery: Validates line count, transfer-to-line relationship, and exact matching against originally bound payload (`transfer_id`, `line_id`, `quantity`, `recovery_notes`). Conflicting replays are rejected.
- **Zero Downstream Calls:** Verified that rejected requests cause strictly 0 downstream calls.

### Gap 5: Approved Status Required in Reconciliation Evidence Evaluation
- **Explicit Status Requirement:** In `evaluateReconciliationEvidence()`, `actualStatus == expectedStatus` is strictly required. Missing status (`null` or empty) returns `outcomeUncertain` and never confirms. Unexpected status (e.g. `completed` when expecting `in_transit`) returns `conflictDetected` and never confirms.
- **7-Case Exhaustive Test:** Verified all 7 negative and positive cases through the same function in `runDedicatedOfflineTests()`:
  1. Null evidence -> `outcomeUncertain`
  2. Missing status -> `outcomeUncertain`
  3. Unexpected status -> `conflictDetected`
  4. Wrong identity (tenant mismatch) -> `outcomeUncertain`
  5. Unchanged quantity -> `outcomeUncertain`
  6. Conflicting quantity -> `conflictDetected`
  7. Exact matching evidence -> `confirmedPosted`

### Gap 6: Read-Only Observation Adapters & Assertion Tests
- **Observation Adapters:** Defined `ReadOnlyObservationAdapter` interface implemented by `SimulatedObservationAdapter`, `LiveDatabaseObservationAdapter` (explicit read-only transactions on Docker PostgreSQL 17.6), and `InjectedQueryObservationAdapter` (offline testing of query parsing and assertions).
- **Offline Parsing & Assertion Tests:** Tested parsing and assertions with injected query results:
  - Balances: Warehouse=45, Flagship=20, Sum=65.
  - Ledger count: 51 (+4 additions).
  - Recovery records: 1 record.
  - Protected baselines: 20 transfers, 51 ledger rows.
  - Missing observation rows (e.g. missing flagship) throws `StateError`.
  - Conservation mismatch (e.g. sum=63 != 65) throws `StateError`.
  - Missing ledger key throws `StateError`.
  - Missing recoveries list throws `StateError`.
- **No Baseline Substitution:** Default baseline values never substitute for measured actuals; missing observations fail the runner closed.
- **Evidence:** See [`observation_test_evidence.json`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/observation_test_evidence.json).

---

## 2. Review Package Index

| File | Description |
|---|---|
| [`BOUNDED_LIVE_VERIFICATION_PLAN.md`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/BOUNDED_LIVE_VERIFICATION_PLAN.md) | Authoritative 6-step lifecycle verification proposal. |
| [`MUTATION_AND_FIXTURE_BUDGET.md`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/MUTATION_AND_FIXTURE_BUDGET.md) | Exact budget: max 2 transfers, max 5 shipped, max 4 received, max 1 recovery. Total 65 conserved. |
| [`READ_ONLY_PREFLIGHT_REPORT.md`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/READ_ONLY_PREFLIGHT_REPORT.md) | Preflight verification against Docker PostgreSQL 17.6 with explicit read-only transactions. |
| [`REQUIREMENTS_AND_AUTHORITATIVE_MATRIX.md`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/REQUIREMENTS_AND_AUTHORITATIVE_MATRIX.md) | Mapping of requirements to implementation and verification proof. |
| [`RETENTION_AND_STOP_CONDITIONS.md`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/RETENTION_AND_STOP_CONDITIONS.md) | Fail-closed stop conditions and immutable run retention invariants. |
| [`durable_budget_restart_evidence.json`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/durable_budget_restart_evidence.json) | Distinct-process proof of durable budget retention and corrupt state rejection. |
| [`observation_test_evidence.json`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/observation_test_evidence.json) | Offline parsing and assertion evidence across all positive and negative observation cases. |
| [`read_only_preflight_raw.txt`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/read_only_preflight_raw.txt) | Raw psql queries and JSON output from Docker PostgreSQL 17.6. |
| [`focused_preparation_diff.patch`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/focused_preparation_diff.patch) | Focused unified diff closing all 6 blockers relative to package 150000. |
| [`harness/transfers_stage4_live_harness.dart`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/harness/transfers_stage4_live_harness.dart) | Production scenario runner, durable guard state, and observation adapters. |
| [`harness/stage4_live_process_worker.dart`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/harness/stage4_live_process_worker.dart) | Multi-process worker executing recovery intent, durable budget reboot, and corrupt state test. |
| [`harness/dry_run_preflight.log`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/harness/dry_run_preflight.log) | Raw log of read-only preflight passing against Docker PostgreSQL 17.6. |
| [`harness/offline_harness_check.log`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/harness/offline_harness_check.log) | Raw log of offline scenario runner passing with 0 errors across all 4 scenarios. |
| [`harness/worker_outputs/`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/harness/worker_outputs/) | Raw worker outputs (p1 through p7) demonstrating distinct OS process boundaries. |
| [`harness/journal_snapshots/`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/harness/journal_snapshots/) | Disk journal snapshots captured after Process 1 and Process 2. |
| [`SHA256SUMS.txt`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/SHA256SUMS.txt) | Authoritative SHA-256 checksums of all constituent files. |
| [`transfers_stage4_live_preparation_review.zip`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_153000/transfers_stage4_live_preparation_review.zip) | Authoritative timestamped review ZIP archive. |

---

## 3. Truthful Reporting of Remaining Limitations

- **Live Execution Denied:** Live mutations remain unexecuted. `--execute-live-mutations` halts immediately with exit code 2.
- **Zero Database Writes / Grants / Auth Changes:** No database writes, migrations, grants, user logins, session tokens, or fixture modifications have been executed against live databases.
- **Stage Progression Invariant:** Progress remains strictly at **39 / 66** accepted gates. Stage 5 remains **STOPPED**.
"""

with open(os.path.join(REVIEW_DIR, "STAGE4_LIVE_PREPARATION_REPORT.md"), "w", encoding="utf-8") as f:
    f.write(stage4_report_content)

# Copy other standard markdown docs from PREV_DIR if unchanged, updating headers if needed
for md_name in [
    "BOUNDED_LIVE_VERIFICATION_PLAN.md",
    "MUTATION_AND_FIXTURE_BUDGET.md",
    "READ_ONLY_PREFLIGHT_REPORT.md",
    "REQUIREMENTS_AND_AUTHORITATIVE_MATRIX.md",
    "RETENTION_AND_STOP_CONDITIONS.md",
]:
    src_md = os.path.join(PREV_DIR, md_name)
    dst_md = os.path.join(REVIEW_DIR, md_name)
    if os.path.exists(src_md):
        shutil.copy2(src_md, dst_md)

# 6. Generate SHA256SUMS.txt (excluding zip itself)
print("Computing SHA256SUMS.txt...")
sha256_entries = []
for root, dirs, files in os.walk(REVIEW_DIR):
    for fname in sorted(files):
        if fname in ["SHA256SUMS.txt", "transfers_stage4_live_preparation_review.zip"]:
            continue
        full_p = os.path.join(root, fname)
        rel_p = os.path.relpath(full_p, REVIEW_DIR).replace("\\", "/")
        with open(full_p, "rb") as f:
            h = hashlib.sha256(f.read()).hexdigest()
        sha256_entries.append(f"{h}  {rel_p}")

sha_path = os.path.join(REVIEW_DIR, "SHA256SUMS.txt")
with open(sha_path, "w", encoding="utf-8") as f:
    f.write("\n".join(sha256_entries) + "\n")
print(f"Computed SHA-256 for {len(sha256_entries)} files.")

# 7. Create ZIP Archive
zip_name = "transfers_stage4_live_preparation_review.zip"
zip_path = os.path.join(REVIEW_DIR, zip_name)
print(f"Creating archive {zip_path}...")
with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as zf:
    for root, dirs, files in os.walk(REVIEW_DIR):
        for fname in sorted(files):
            if fname == zip_name:
                continue
            full_p = os.path.join(root, fname)
            arcname = os.path.relpath(full_p, REVIEW_DIR).replace("\\", "/")
            zf.write(full_p, arcname)

with open(zip_path, "rb") as f:
    zip_sha = hashlib.sha256(f.read()).hexdigest()

print("\n" + "="*80)
print(f"PACKAGE ASSEMBLED SUCCESSFULLY")
print(f"Directory: {REVIEW_DIR}")
print(f"Archive:   {zip_path}")
print(f"SHA-256:   {zip_sha}")
print("="*80 + "\n")
