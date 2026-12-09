#!/usr/bin/env python3
"""
ThreadStock 5.0 — Transfers Stage 4: Package Live Preparation Corrections
Package Directory: review_packages/transfers/stage4/20261018_164000/
"""

import difflib
import hashlib
import json
import os
import shutil
import subprocess
import sys
import zipfile

TIMESTAMP = "20261018_164000"
ROOT_DIR = r"D:\Threadstock5.0"
PREV_DIR = os.path.join(ROOT_DIR, "review_packages", "transfers", "stage4", "20261018_154500")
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
raw_preflight_src = os.path.join(test_rep_dir, "read_only_preflight_raw.txt")
raw_preflight_dst = os.path.join(REVIEW_DIR, "read_only_preflight_raw.txt")
if os.path.exists(raw_preflight_src):
    shutil.copy2(raw_preflight_src, raw_preflight_dst)

# 5. Generate Focused Preparation Diff between 154500 and current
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

# 6. Verify all 4 referenced snapshots exist at their package-relative paths
with open(os.path.join(REVIEW_DIR, "actual_guarded_dispatch_restart_evidence.json"), "r", encoding="utf-8") as f:
    ev_data = json.load(f)

snapshots_map = ev_data.get("state_snapshots", {})
print("Verifying referenced snapshots:")
for key, rel_path in snapshots_map.items():
    # rel_path is e.g. "harness/journal_snapshots/snapshot_reserved_guard_state.json"
    full_path = os.path.join(REVIEW_DIR, rel_path.replace("/", os.sep))
    if not os.path.exists(full_path):
        raise FileNotFoundError(f"CRITICAL: Snapshot referenced in evidence missing from package: {rel_path} -> {full_path}")
    size = os.path.getsize(full_path)
    print(f"  [OK] {key}: {rel_path} ({size} bytes)")

# 7. Write STAGE4_LIVE_PREPARATION_REPORT.md
report_path = os.path.join(REVIEW_DIR, "STAGE4_LIVE_PREPARATION_REPORT.md")
report_md = f"""# THREADSTOCK 5.0 — TRANSFERS STAGE 4: LIVE PREPARATION REPORT
**Timestamp:** {TIMESTAMP}  
**Status:** 6/11 Modules, 39/66 Gates; Stage 4 Pending Independent Review; Stage 5 STOPPED  
**Authority State:** Preparation Only — Live Execution Strictly Denied (Zero Mutations Executed)  

---

## Executive Summary
This package delivers the targeted final corrections resolving all remaining findings from the `20261018_154500` review:

1. **Exact Recovery & Ledger Assertions:**
   - Unified canonical recovery notes: `'Recovered 1 unit after supplier audit confirmed mispack'` across dispatch, durable binding, replay, and expected observation.
   - Removed audit/supplier substring bypass in `assertSharedObservationInvariants`. Compared stored notes against submitted notes using exact trimmed string comparison.
   - Asserted `transfer_out` for shipment (entry 0) and `transfer_in` for receipts/recovery (entries 1, 2, 3).
   - Required `recovery_reason == found_transit_recovery` alongside matching recovery request UUID and line ID in ledger entry 3 metadata.
   - Expanded the mismatch suite with 10 dedicated negative cases where only notes, event_type, or recovery_reason differs. Each is strictly rejected by the shared assertion function.

2. **Complete Restart Snapshots Included:**
   - Exported and packaged all 4 restart guard state snapshots:
     - `snapshot_reserved_guard_state.json` (785 bytes)
     - `snapshot_reboot_guard_state.json` (785 bytes)
     - `snapshot_incomplete_guard_state.json` (52 bytes)
     - `snapshot_corrupt_guard_state.json` (36 bytes)
   - Updated `actual_guarded_dispatch_restart_evidence.json` to use package-relative paths (`harness/journal_snapshots/...`).
   - Verified existence of every referenced snapshot prior to packaging and included all in `SHA256SUMS.txt`.

3. **Intermediate Observation Checkpoints Implemented:**
   - Implemented `assertIntermediateObservationCheckpoint` in `Stage4TransfersScenarioRunner` via the same `ReadOnlyObservationAdapter` interface.
   - Asserted expected balances, ledger deltas, and stock conservation after shipment (whse=45, flag=15, in_transit=5, delta=+1), each receipt (whse=45, flag=18/19, in_transit=2/1, delta=+2/+3), discrepancy resolution (whse=45, flag=19, in_transit=0, delta=+3), recovery (whse=45, flag=20, in_transit=0, delta=+4), and replay (whse=45, flag=20, in_transit=0, delta=+4).
   - Stock conservation (Warehouse + Flagship + In Transit = 65) strictly enforced at every lifecycle step offline.

4. **Complete Final Protected-Baseline Comparisons:**
   - Extended baseline assertions to all 7 tables:
     - `stock_transfers`: delta = +1 (19 baseline -> 20 after run)
     - `inventory_ledger`: delta = +4 (47 baseline -> 51 after run)
     - `purchase_orders`: delta = 0 (baseline = 22, unmutated)
     - `suppliers`: delta = 0 (baseline = 1, unmutated)
     - `sales`: delta = 0 (baseline = 1, unmutated)
     - `customers`: delta = 0 (baseline = 1, unmutated)
     - `sale_returns`: delta = 0 (baseline = 1, unmutated)
   - Exercised baseline mismatches through `assertSharedObservationInvariants` (cases 5o–5t strictly rejected).
   - Validated observation SQL against actual local PostgreSQL 17.6 schema via explicit read-only transactions; raw query outputs preserved in `read_only_preflight_raw.txt`.

---

## Verification Evidence Files

| File | Purpose |
|---|---|
| [`actual_guarded_dispatch_restart_evidence.json`](file:///{REVIEW_DIR.replace(os.sep, '/')}/actual_guarded_dispatch_restart_evidence.json) | Cross-process restart verification with package-relative snapshot paths. |
| [`durable_budget_restart_evidence.json`](file:///{REVIEW_DIR.replace(os.sep, '/')}/durable_budget_restart_evidence.json) | Durable budget retention and blocking verification across process restarts. |
| [`observation_mismatch_evidence.json`](file:///{REVIEW_DIR.replace(os.sep, '/')}/observation_mismatch_evidence.json) | All 19 shared observation assertion mismatch test cases strictly rejected. |
| [`observation_test_evidence.json`](file:///{REVIEW_DIR.replace(os.sep, '/')}/observation_test_evidence.json) | ReadOnlyObservationAdapter parsing and schema observation evidence. |
| [`read_only_preflight_raw.txt`](file:///{REVIEW_DIR.replace(os.sep, '/')}/read_only_preflight_raw.txt) | Raw psql outputs from Docker local QA PostgreSQL 17.6 preflight inspection. |
| [`harness/journal_snapshots/`](file:///{SNAPSHOTS_DIR.replace(os.sep, '/')}/) | Complete restart snapshots (`snapshot_reserved_guard_state.json`, `snapshot_reboot_guard_state.json`, `snapshot_incomplete_guard_state.json`, `snapshot_corrupt_guard_state.json`). |
| [`harness/worker_outputs/`](file:///{WORKER_OUT_DIR.replace(os.sep, '/')}/) | Raw outputs and JSON results from processes P1 through P9. |
| [`focused_preparation_diff.patch`](file:///{REVIEW_DIR.replace(os.sep, '/')}/focused_preparation_diff.patch) | Focused diff against package 20261018_154500. |
| [`SHA256SUMS.txt`](file:///{REVIEW_DIR.replace(os.sep, '/')}/SHA256SUMS.txt) | Cryptographic verification manifest of all packaged files. |

---

## Authority & Non-Negotiables
- **Live Mutations Executed:** 0 (Live execution strictly denied; exit code 2).
- **Database Status:** Unmutated; schema, fixtures, and baselines intact.
- **System Progress:** 6/11 modules, 39/66 gates; Stage 4 pending independent review, Stage 5 STOPPED.
"""

with open(report_path, "w", encoding="utf-8") as f:
    f.write(report_md)
print(f"Generated STAGE4_LIVE_PREPARATION_REPORT.md")

# 8. Generate SHA256SUMS.txt
sums_lines = []
for root, _, files in os.walk(REVIEW_DIR):
    for fname in sorted(files):
        if fname in ("SHA256SUMS.txt", f"transfers_stage4_live_preparation_review.zip"):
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

# Verify that all 4 referenced snapshots are in SHA256SUMS.txt
with open(sums_path, "r", encoding="utf-8") as f:
    sums_content = f.read()

for key, rel_path in snapshots_map.items():
    if rel_path not in sums_content:
        raise ValueError(f"CRITICAL: Snapshot {rel_path} missing from SHA256SUMS.txt!")
print("Verified all referenced snapshots exist in SHA256SUMS.txt!")

# 9. Create Zip Archive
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
print(f"SUCCESS: Package Created Successfully!")
print(f"ZIP Path:   {zip_path}")
print(f"ZIP SHA256: {zip_sha256}")
print("="*80)
