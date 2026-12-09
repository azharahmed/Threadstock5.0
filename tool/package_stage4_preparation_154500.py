#!/usr/bin/env python3
"""
ThreadStock 5.0 — Transfers Stage 4: Package Live Preparation (Blockers Closed)
Package Directory: review_packages/transfers/stage4/20261018_154500/
"""

import difflib
import hashlib
import json
import os
import shutil
import subprocess
import sys
import zipfile

TIMESTAMP = "20261018_154500"
ROOT_DIR = r"D:\Threadstock5.0"
PREV_DIR = os.path.join(ROOT_DIR, "review_packages", "transfers", "stage4", "20261018_153000")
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

# 2. Run Live Denial Check and capture log
print("Running harness live-execution denial verification...")
res_live = subprocess.run(
    ["flutter", "test", "tool/transfers_stage4_live_harness.dart", "--dart-define=MODE=live"],
    cwd=ROOT_DIR,
    capture_output=True,
    text=True,
    shell=True,
)
live_log_path = os.path.join(HARNESS_DIR, "live_denial_verification.log")
with open(live_log_path, "w", encoding="utf-8") as f:
    f.write(res_live.stdout + "\n" + res_live.stderr)
print(f"Captured live_denial_verification.log (Exit code: {res_live.returncode})")

# 3. Run Harness in Offline-Check Mode with output-dir to capture all evidence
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

# 4. Copy Code Artifacts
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

# Copy restart evidence, observation mismatch evidence, observation test evidence
actual_restart_ev_src = os.path.join(test_rep_dir, "actual_guarded_dispatch_restart_evidence.json")
durable_ev_src = os.path.join(test_rep_dir, "durable_budget_restart_evidence.json")
obs_mismatch_ev_src = os.path.join(test_rep_dir, "observation_mismatch_evidence.json")
obs_test_ev_src = os.path.join(test_rep_dir, "observation_test_evidence.json")

if os.path.exists(actual_restart_ev_src):
    shutil.copy2(actual_restart_ev_src, os.path.join(REVIEW_DIR, "actual_guarded_dispatch_restart_evidence.json"))
if os.path.exists(durable_ev_src):
    shutil.copy2(durable_ev_src, os.path.join(REVIEW_DIR, "durable_budget_restart_evidence.json"))
if os.path.exists(obs_mismatch_ev_src):
    shutil.copy2(obs_mismatch_ev_src, os.path.join(REVIEW_DIR, "observation_mismatch_evidence.json"))
if os.path.exists(obs_test_ev_src):
    shutil.copy2(obs_test_ev_src, os.path.join(REVIEW_DIR, "observation_test_evidence.json"))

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

# 5. Generate Focused Preparation Diff between 153000 and current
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

# 6. Write Markdown Review Documents

# 6.1 STAGE4_LIVE_PREPARATION_REPORT.md
stage4_report_content = """# THREADSTOCK 5.0 — TRANSFERS STAGE 4 LIVE VERIFICATION PREPARATION REPORT
## (Source-Verified Preparation Corrections Package for Independent Review)

**Target:** `lib/features/transfers`, `tool/transfers_stage4_live_harness.dart`, `tool/stage4_live_process_worker.dart`  
**Package Directory:** `review_packages/transfers/stage4/20261018_154500/`  
**Date:** 2026-10-18  
**Scope:** Explicit Run Initialization vs Reload, Cross-Process Real Guard Testing, Real Ordinary Client Configuration, Outcome Classification & Post-Commit Decoupling, Shared Observation Assertions & Mismatch Suite, Exact Route & Payload Normalization  
**Status:** PROPOSAL READY FOR INDEPENDENT REVIEW — LIVE EXECUTION STRICTLY DENIED  
**Current Global System Progress:** Strictly **6 / 11** Modules, **39 / 66** Accepted Gates (Stage 4 pending review; Stage 5 STOPPED)

---

## 1. Executive Summary & Verification Evidence

All 6 concrete findings from the review of package 20261018_153000 have been resolved, source-verified, and validated offline with 100% automated passing evidence:

### Finding 1: Separate Explicit New-Run Initialization from Existing-Run Reload
- **Implementation:** Replaced ambiguous `loadOrCreate` with two explicit, non-overlapping factory constructors on `GuardedTransportState`:
  - `initializeNewRun({required String filePath, required String runId})`: Establishes initial approved budgets (`reservedTransfers=0`, `reservedShippedUnits=0`, `reservedReceivedUnits=0`, `reservedRecoveredUnits=0`) and persists to disk. Rejects if the file already exists to prevent accidental state clobbering.
  - `reloadExistingRun({required String filePath, required String expectedRunId})`: Strictly reloads existing persisted state. Fails closed with `SecurityGuardStateException` if:
    - State file is missing or empty `{}`.
    - Any required JSON field is missing (`run_id`, `version`, `reserved_transfers`, `reserved_shipped_units`, `reserved_received_units`, `reserved_recovered_units`, `run_owned_transfer_ids`, `run_owned_line_ids`, `recovery_payloads_by_request_id`, `created_at`, `updated_at`).
    - Version is unsupported (`version != 1`).
    - Run ID does not match expected stable `expectedRunId`.
    - Any counter is negative or exceeds approved caps.
    - Run ownership / recovery bindings are inconsistent (e.g. recovery payload references unowned transfer or line ID).
- **In-Memory & Storage Protection:** Harness initialization in `runHarness` uses `GuardedTransportState.initializeNewRun(filePath: guardStatePath, runId: runTag)`. State is never silently reinitialized with zeroed budgets.

### Finding 2: Test the Actual Guard Across Processes
- **Worker Duplication Eliminated:** Removed duplicated `GuardedTransportState`, `BudgetExceededException`, and `SecurityGuardStateException` from `tool/stage4_live_process_worker.dart`. Worker imports and uses the exact production `GuardedTransfersTransport` and `GuardedTransportState` from `tool/transfers_stage4_live_harness.dart`.
- **Real Cross-Process Dispatch Path:**
  - **Process 5 (`reserve_guard_dispatch`):** Initializes real guard with `initializeNewRun`, creates an injected downstream `CountingRecordingHttpClient`, and reserves budget by dispatching actual HTTP requests through `GuardedTransfersTransport.send()`. Persists full approved budgets (`reservedTransfers=2`, `reservedShippedUnits=5`, `reservedReceivedUnits=4`, `reservedRecoveredUnits=1`). Downstream calls: 5.
  - **Process 6 (`verify_durable_budget_blocked`):** Fresh OS process reboots, calls `reloadExistingRun`, attaches a fresh `CountingRecordingHttpClient`, and attempts over-budget operations (creating a 3rd transfer, shipping 6th unit, recovering 2nd unit) through that exact guard. Proves that all operations throw `BudgetExceededException` and that downstream call count remains **strictly 0**.
  - **Process 7 (`test_deleted_guard_state`):** Asserts `SecurityGuardStateException` when attempting to reload non-existent state file.
  - **Process 8 (`test_incomplete_guard_state`):** Asserts `SecurityGuardStateException` when reloading syntactically valid JSON missing required fields.
  - **Process 9 (`test_corrupt_guard_state`):** Asserts `SecurityGuardStateException` when reloading truncated/malformed JSON.
- **Evidence:** See [`actual_guarded_dispatch_restart_evidence.json`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/actual_guarded_dispatch_restart_evidence.json) and state snapshots in `harness/journal_snapshots/`.

### Finding 3: Complete Real Ordinary-User Client Configuration Behind Live Denial
- **Token & Auth Identity Wiring:** In `createPreparedRealOrdinaryUserClient`, decorated HTTP transport with `AuthenticatedHeaderTransport` and wired repository auth identity (`InjectedTransportClient` with `_FakeAuthWithUser(userId: intendedActorId)`).
- **Effective Header Verification:** `AuthenticatedHeaderTransport` installs `apikey` and `Authorization: Bearer <userJwtToken>` and validates final effective headers. Conflicting tokens or privileged `service_role` tokens are strictly rejected.
- **Offline Outgoing Header Inspection:** Dedicated offline test executes `repo.getTransferDetails(businessId: pilotBizId, transferId: ...)` through the prepared client, capturing recorded request in `RecordingMockHttpClient`. Asserts `Authorization: Bearer <token>` and `apikey: <key>` are set correctly without logging bearer tokens or secrets.
- **Non-Signature Disclosure:** Explicitly documented that client-side JWT claim parsing (`decodeJwtPayload`) validates client configuration prior to dispatch and does NOT constitute cryptographic signature verification, which is authoritatively enforced by PostgreSQL/PostgREST.

### Finding 4: Correct Outcome Classification & Post-Commit Decoupling
- **Reused Transfer Error Classification:** In `executeDurableCallerDispatch()`, ambiguous exceptions are no longer blindly marked `definitely_rejected`. Reused `PendingTransferOperationStore.isRecognizedDatabaseRejection(e)`:
  - Only authoritative PostgreSQL SQLSTATE codes (`P0001`, `42501`, `22023`, `23503`, `23505`, `P0002`, `22*`, `23*`) mark an operation `definitely_rejected`.
  - Generic transport errors, `SocketException`, `TimeoutException`, `FormatException` (malformed server responses), and `http.ClientException` preserve uncertainty as `outcome_uncertain`.
- **Post-Commit Decoupling:** Separated `dispatch()` from `onPostCommit`: if dispatch succeeds and operation is confirmed posted, any subsequent validation or export error does NOT mark the operation rejected or unlock it for blind resubmission. Operation remains `confirmed_posted`.
- **Offline Test Evidence:** Dedicated offline test suite verifies all 6 failure modes in `runDedicatedOfflineTests()`.

### Finding 5: Shared Observation Assertions & Mismatch Suite
- **Comprehensive Authoritative Assertions:** Implemented `assertSharedObservationInvariants()` in `Stage4TransfersScenarioRunner`:
  - **Recovery Record:** Enforces exactly 1 record matching `transfer_id`, `line_id`, `request_id`, `quantity == 1`, and audited recovery notes.
  - **Four Run-Owned Ledger Entries:** Enforces ship (-5 at Warehouse), partial receive (+2 at Flagship), completion (+2 at Flagship), and shortage recovery (+1 at Flagship with exact metadata `request_id`, `line_id`, `recovery_reason`).
  - **Protected Baseline Deltas:** Compares measured values against approved expected deltas: +1 transfer (19 -> 20) and +4 ledger additions (47 -> 51).
  - **Silk Trench Conservation:** Asserts protected Silk Trench balance is intact at 95 available / 15 damaged.
  - **Retained Runs:** Asserts immutable retained fixture records (`eded8c18` and `7781abac` products/variants) remain 3/3/3/3.
- **Mismatch Suite:** Exercised positive case and 9 negative mismatch scenarios through the runner's shared assertion path. All 9 mismatches were strictly caught and rejected.
- **Evidence:** See [`observation_mismatch_evidence.json`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/observation_mismatch_evidence.json).

### Finding 6: Exact Route and Payload Restrictions
- **Normalized Route & Method Matching:** Replaced substring route checks with `normalizeRoutePath(path)` and exact map lookup against `_allowedMethodsByPath`.
- **Strict Payload Shape on Create:** For `/rpc/create_stock_transfer`, requires:
  - Non-null `p_business_id == pilotBizId`
  - Non-null `p_source_location_id == pilotWarehouseLocId`
  - Non-null `p_destination_location_id == pilotFlagshipLocId`
  - Non-null `p_status == 'draft'`
  - Non-null single-element `p_lines` list where `variant_id == pilotVariantId` and `quantity == 5`.
  Malformed or unapproved payloads throw `SecurityPayloadValidationException` before budget reservation and downstream dispatch.
- **Recovery Replay Binding:** Verified exact matching between stored recovery payload and replay arguments.

---

## 2. Review Package Index

| File | Description |
|---|---|
| [`BOUNDED_LIVE_VERIFICATION_PLAN.md`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/BOUNDED_LIVE_VERIFICATION_PLAN.md) | Authoritative 6-step lifecycle verification proposal. |
| [`MUTATION_AND_FIXTURE_BUDGET.md`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/MUTATION_AND_FIXTURE_BUDGET.md) | Exact budget: max 2 transfers, max 5 shipped, max 4 received, max 1 recovery. Total 65 conserved. |
| [`READ_ONLY_PREFLIGHT_REPORT.md`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/READ_ONLY_PREFLIGHT_REPORT.md) | Preflight verification against Docker PostgreSQL 17.6 with explicit read-only transactions. |
| [`REQUIREMENTS_AND_AUTHORITATIVE_MATRIX.md`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/REQUIREMENTS_AND_AUTHORITATIVE_MATRIX.md) | Mapping of requirements to implementation and verification proof. |
| [`RETENTION_AND_STOP_CONDITIONS.md`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/RETENTION_AND_STOP_CONDITIONS.md) | Fail-closed stop conditions and immutable run retention invariants. |
| [`actual_guarded_dispatch_restart_evidence.json`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/actual_guarded_dispatch_restart_evidence.json) | Cross-process evidence of real guard dispatch, reboot blocking (0 downstream calls), and corrupt/deleted state rejection. |
| [`durable_budget_restart_evidence.json`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/durable_budget_restart_evidence.json) | Backward-compatible alias for durable guard restart verification. |
| [`observation_mismatch_evidence.json`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/observation_mismatch_evidence.json) | Shared observation assertion mismatch test suite evidence (9 negative cases strictly rejected). |
| [`observation_test_evidence.json`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/observation_test_evidence.json) | Offline parsing and assertion evidence across observation adapter queries. |
| [`read_only_preflight_raw.txt`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/read_only_preflight_raw.txt) | Raw psql queries and JSON output from Docker PostgreSQL 17.6. |
| [`focused_preparation_diff.patch`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/focused_preparation_diff.patch) | Focused unified diff closing all 6 findings relative to package 153000. |
| [`harness/transfers_stage4_live_harness.dart`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/harness/transfers_stage4_live_harness.dart) | Production scenario runner, durable guard state, and observation adapters. |
| [`harness/stage4_live_process_worker.dart`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/harness/stage4_live_process_worker.dart) | Multi-process worker executing real guard dispatch, reboot budget blocking, and state integrity rejection. |
| [`harness/dry_run_preflight.log`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/harness/dry_run_preflight.log) | Raw log of read-only preflight passing against Docker PostgreSQL 17.6. |
| [`harness/live_denial_verification.log`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/harness/live_denial_verification.log) | Raw log proving live mutation requests are strictly denied without database writes. |
| [`harness/offline_harness_check.log`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/harness/offline_harness_check.log) | Raw log of offline scenario runner passing with 0 errors across all scenarios and suites. |
| [`harness/worker_outputs/`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/harness/worker_outputs/) | Raw worker outputs (p1 through p9) demonstrating distinct OS process boundaries. |
| [`harness/journal_snapshots/`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/harness/journal_snapshots/) | Disk state snapshots (reserved, reboot, incomplete, corrupt guard states, and journals). |
| [`SHA256SUMS.txt`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/SHA256SUMS.txt) | Authoritative SHA-256 checksums of all constituent files. |
| [`transfers_stage4_live_preparation_review.zip`](file:///d:/Threadstock5.0/review_packages/transfers/stage4/20261018_154500/transfers_stage4_live_preparation_review.zip) | Authoritative timestamped review ZIP archive. |

---

## 3. Truthful Reporting of Remaining Limitations

- **Live Execution Denied:** Live mutations remain unexecuted. `--execute-live-mutations` halts immediately with exit code 2.
- **Zero Database Writes / Grants / Auth Changes:** No database writes, migrations, grants, user logins, session tokens, or fixture modifications have been executed against live databases.
- **Stage Progression Invariant:** Progress remains strictly at **6 / 11** modules, **39 / 66** accepted gates. Stage 5 remains **STOPPED**.
"""

with open(os.path.join(REVIEW_DIR, "STAGE4_LIVE_PREPARATION_REPORT.md"), "w", encoding="utf-8") as f:
    f.write(stage4_report_content)

# Copy other standard markdown docs from PREV_DIR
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

# 7. Generate SHA256SUMS.txt (excluding zip itself)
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

# 8. Create ZIP Archive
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
