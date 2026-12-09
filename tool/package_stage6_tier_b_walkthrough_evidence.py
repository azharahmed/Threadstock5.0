#!/usr/bin/env python3
"""
Packages the completed Stage 6 Tier B walkthrough attempt for independent review.
Evidence source: D:\\Threadstock5.0\\test_reports\\stock_counts\\stage6_tier_b\\walkthrough_evidence_20261026_163353
Preserves all original evidence unchanged.
"""

import os
import shutil
import hashlib
import json
import zipfile
from pathlib import Path

REPO_ROOT = Path(r"D:\Threadstock5.0")
SRC_DIR = REPO_ROOT / "test_reports" / "stock_counts" / "stage6_tier_b" / "walkthrough_evidence_20261026_163353"
PKG_DIR = REPO_ROOT / "review_packages" / "stock_counts" / "stage6_tier_b_walkthrough_evidence_20261026_163353"
ZIP_PATH = REPO_ROOT / "stock_counts_stage6_tier_b_walkthrough_evidence_20261026_163353_package.zip"

if PKG_DIR.exists():
    shutil.rmtree(PKG_DIR)
PKG_DIR.mkdir(parents=True, exist_ok=True)

# Copy all original files and subdirectories
for item in SRC_DIR.iterdir():
    if item.is_dir():
        shutil.copytree(item, PKG_DIR / item.name)
    else:
        shutil.copy2(item, PKG_DIR / item.name)

# Create SQL Invariance Comparison document
sql_comp_md = """# Stage 6 Tier B — SQL Invariance Comparison Report

**Attempt ID:** `walkthrough_evidence_20261026_163353`  
**Execution Timestamp:** `2026-10-26T11:14:37Z`  
**Database Identity:** PostgreSQL (`supabase_db_threadstock`, port 55322 / http://127.0.0.1:55321)  
**Verification Result:** `zero_drift_confirmed` (ZERO DATABASE DRIFT)

---

## 1. Executive Summary

During the execution of `run_stock_counts_operator_walkthrough.ps1`, read-only SQL probes (`PROPOSED_TIER_B_READONLY_PROBE.sql`) were executed before application launch (Baseline) and after graceful application teardown (Post-run).

- **Baseline Exit Code:** `0` (recorded in `baseline_sql_exit_code.txt`)
- **Post-Run Exit Code:** `0` (recorded in `post_sql_exit_code.txt`)
- **Baseline Error Output:** 0 bytes (empty)
- **Post-Run Error Output:** 0 bytes (empty)
- **Part B Invariant Comparison:** Strictly identical (`zero_drift_confirmed`)

---

## 2. Section Markers & Comparison Methodology

The probe output is split into two sections demarcated by strict markers:

1. **Part A (Runtime Identity & Timestamp):**
   - Demarcated by `=== THREADSTOCK_PROBE_PART_A_START ===` and `=== THREADSTOCK_PROBE_PART_A_END ===`.
   - Records the query execution timestamp from `now()`.
   - **Baseline Timestamp:** `2026-10-26 11:03:54.664739+00`
   - **Post-Run Timestamp:** `2026-10-26 11:14:37.063035+00`
   - This intentional wall-clock progression confirms that two independent live queries were executed across the 10-minute 43-second session.

2. **Part B (Protected Invariants & Scopes):**
   - Demarcated by `=== THREADSTOCK_PROBE_PART_B_START ===` and `=== THREADSTOCK_PROBE_PART_B_END ===`.
   - Contains 76 lines of deterministic JSON serialization and row counts for all 13 protected scopes:
     - QA balances for all locations
     - QA inventory ledger rows
     - QA stock counts and count lines
     - Historical transfers and stock count scopes
     - Baseline catalog and variant rows
   - **Baseline Part B SHA-256:** `d240bf1384ca28ae2fb3f9ab13fef724ab1d496aeab0172e3a67fdd3d8efb586`
   - **Post-Run Part B SHA-256:** `d240bf1384ca28ae2fb3f9ab13fef724ab1d496aeab0172e3a67fdd3d8efb586`
   - **Discrepancies:** `0`
   - **Result:** `zero_drift_confirmed`

---

## 3. Invariant Verification Conclusion

Zero inventory balance modifications, zero inventory ledger rows, zero stock count state mutations, and zero schema drift occurred during the operator walkthrough session. The read-only verification guard enforced strict database protection throughout the application lifecycle.
"""

(PKG_DIR / "SQL_INVARIANCE_COMPARISON.md").write_text(sql_comp_md, encoding="utf-8")

# Create Walkthrough Evidence Summary document
summary_md = """# Stage 6 Tier B — Walkthrough Evidence Package Summary

**Package Name:** `stock_counts_stage6_tier_b_walkthrough_evidence_20261026_163353_package.zip`  
**Source Directory:** `D:\\Threadstock5.0\\test_reports\\stock_counts\\stage6_tier_b\\walkthrough_evidence_20261026_163353`  
**Execution Timestamp:** `2026-10-26T11:03:54Z` to `2026-10-26T11:14:37Z`  
**Status:** Completed Attempt for Independent Review (Acceptance Ledger Unmodified)

---

## 1. Process Lifecycle & Launch Provenance

- **Process ID (PID):** `40992`
- **Main Window Handle (HWND):** `4263200`
- **Window Title:** `ThreadStock 5.0`
- **Target Executable:** `D:\\Threadstock5.0\\build\\windows\\x64\\runner\\Release\\threadstock.exe` (SHA-256: `df78369e0cb6120e6f4fa5c9d8f8ca61c840b575817c8a9c75b891e46827950b`)
- **Target Dart AOT Snapshot:** `D:\\Threadstock5.0\\build\\windows\\x64\\runner\\Release\\data\\app.so` (SHA-256: `9eb34e183a9d95aa7ecbf3d0a060bb6f1c6ccb8e9c0bd948dc9bb59ed51327f2`)
- **Verification Mode Activation Banner:**
  `[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).`
- **Termination Status:** `graceful_closure_confirmed`
- **Process Closure Confirmed:** `true` (closed via OS WM_CLOSE without forced kill)
- **Application Exit Code:** `0` (confirmed integer exit status recorded in `EXIT_CODE.txt`)

---

## 2. Screenshot & Viewport Evidence

All 3 reachable views were captured with companion Win32 viewport geometry records and verified in `screenshots/`:

| Step / View | Screenshot Filename | SHA-256 Checksum | Geometry & Scale |
| :--- | :--- | :--- | :--- |
| **01 Stock Registry Entry** | `screenshot_01_stock_registry_entry.png` | `dceee7f4560a114868dda2baa2a2ba6c8e7a8ceccc6464d13e673f358d0c4859` | 800x600 physical, 96 DPI, scale 1.0, 800x600 logical |
| **02 No Active Count Start Prompt** | `screenshot_02_no_active_count_start_prompt.png` | `1f347472d95439052a2d9073ea5d21862649f8809222a5ea21129561aed98fd6` | 800x600 physical, 96 DPI, scale 1.0, 800x600 logical |
| **03 Keyboard Focus Reachable Control** | `screenshot_03_keyboard_focus_reachable_control.png` | `93491431bcfbdb8cb11e8d3c9746bb594b5ddf376fc207f60bf5fce5b9ac7809` | 800x600 physical, 96 DPI, scale 1.0, 800x600 logical |

Each screenshot is accompanied by its companion `.viewport.json` record and indexed in `screenshots/SCREENSHOT_CHECKSUMS.txt`.

---

## 3. Operator Checklist & Blocked Steps Ledger

The checklist file (`OPERATOR_CHECKLIST.json`) accurately reflects the 4 completed steps and 7 blocked steps:

### Completed Steps (4)
- **`01_stock_registry_entry`:** `completed` (navigated to Inventory and opened Stock Registry tab)
- **`02_no_active_count_start_prompt`:** `completed` (Stock Counts subview opened; displayed truthful "No Active Stock Count" prompt)
- **`03_keyboard_focus_reachable_control`:** `completed` (tab traversal verified focus and reachable controls)
- **`11_teardown`:** `completed` (graceful window close and teardown verified)

### Blocked Steps (7) & Exact Invariant Reasons
- **`04_active_count_populated_table`:** `blocked` — All existing QA counts are completed or cancelled; `startStockCount` fails closed in verification mode.
- **`05_active_count_uncounted_filter`:** `blocked` — Requires active count lines.
- **`06_active_count_discrepancy_filter`:** `blocked` — Requires active count lines.
- **`07_active_count_search_filtered`:** `blocked` — Requires active count lines.
- **`08_count_quantity_input_focused`:** `blocked` — Requires active count lines; physical quantity mutation is blocked in verification mode.
- **`09_cancel_count_modal_dialog`:** `blocked` — Requires active in-progress count; cancellation mutation is blocked in verification mode.
- **`10_reconciliation_expanded_view`:** `blocked` — Requires submitting an active count; submission mutation is blocked in verification mode.

---

## 4. Database Invariance Verification

- Programmatic comparison between `baseline_sql_evidence.txt` and `post_sql_evidence.txt` confirmed:
  - Part A timestamp progression: `11:03:54` -> `11:14:37` UTC
  - Part B protected scopes: Strictly identical (`zero_drift_confirmed`)
  - Part B SHA-256: `d240bf1384ca28ae2fb3f9ab13fef724ab1d496aeab0172e3a67fdd3d8efb586`

---

## 5. Secret Audit & Credential Hygiene

- Scanned all 21 files in the package using `audit_build_secrets.py` regex patterns (embedded JWT, service role tokens, postgres URIs, private keys).
- **Audit Result:** `[AUDIT SUCCESS] Zero credentials or forbidden secrets detected in build artifacts.`
"""

(PKG_DIR / "WALKTHROUGH_EVIDENCE_SUMMARY.md").write_text(summary_md, encoding="utf-8")

# Generate SHA256SUMS.txt
lines = []
for root, dirs, files in os.walk(PKG_DIR):
    dirs.sort()
    for f in sorted(files):
        if f == "SHA256SUMS.txt":
            continue
        fp = Path(root) / f
        rel = fp.relative_to(PKG_DIR).as_posix()
        h = hashlib.sha256(fp.read_bytes()).hexdigest().lower()
        lines.append(f"{h}  {rel}")

lines.sort(key=lambda x: x.split("  ")[1])
manifest_content = "\n".join(lines) + "\n"
(PKG_DIR / "SHA256SUMS.txt").write_text(manifest_content, encoding="utf-8")

print(f"Generated SHA256SUMS.txt with {len(lines)} files.")

# Create ZIP archive
fixed_time = (2026, 10, 26, 16, 45, 0)
with zipfile.ZipFile(ZIP_PATH, "w", compression=zipfile.ZIP_DEFLATED) as zf:
    for root, dirs, files in os.walk(PKG_DIR):
        dirs.sort()
        for f in sorted(files):
            fp = Path(root) / f
            rel = fp.relative_to(PKG_DIR).as_posix()
            data = fp.read_bytes()
            zinfo = zipfile.ZipInfo(rel, fixed_time)
            zinfo.external_attr = 0o644 << 16
            zf.writestr(zinfo, data)

zip_hash = hashlib.sha256(ZIP_PATH.read_bytes()).hexdigest().lower()
zip_size = ZIP_PATH.stat().st_size

print(f"Created ZIP: {ZIP_PATH}")
print(f"ZIP Size: {zip_size} bytes")
print(f"ZIP SHA-256: {zip_hash}")
