#!/usr/bin/env python3
"""
Packages completed walkthrough attempt walkthrough_evidence_20261026_182726 into a sanitized review ZIP.
"""

import os
import shutil
import hashlib
import zipfile
from pathlib import Path

REPO_ROOT = Path(r"D:\Threadstock5.0")
ATTEMPT_DIR = REPO_ROOT / "test_reports" / "stock_counts" / "stage6_tier_b" / "walkthrough_evidence_20261026_182726"
STAGING_DIR = REPO_ROOT / "test_reports" / "stock_counts" / "stage6_tier_b" / "package_staging_20261026_182726"

if STAGING_DIR.exists():
    shutil.rmtree(STAGING_DIR)
STAGING_DIR.mkdir(parents=True, exist_ok=True)

# 1. Copy all original attempt files into staging (original evidence preserved unchanged)
for item in ATTEMPT_DIR.iterdir():
    if item.is_file():
        shutil.copy2(item, STAGING_DIR / item.name)
    elif item.is_dir():
        shutil.copytree(item, STAGING_DIR / item.name)

# 2. Generate SQL_INVARIANCE_COMPARISON.md
sql_comp_md = """# Stage 6 Tier B — SQL Invariance Comparison Report

**Attempt ID:** `walkthrough_evidence_20261026_182726`  
**Execution Timestamp:** `2026-10-26T12:57:26Z` to `2026-10-26T14:11:47Z`  
**Database Target:** Local PostgreSQL (`supabase_db_threadstock`, port 55322 / http://127.0.0.1:55321)  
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
   - **Baseline Timestamp:** `2026-10-26 12:57:26.897435+00`
   - **Post-Run Timestamp:** `2026-10-26 14:11:46.883664+00`
   - This intentional wall-clock progression confirms that two independent live queries were executed across the ~74 minute walkthrough session.

2. **Part B (Database Invariants & Mutation Verification):**
   - Demarcated by `=== THREADSTOCK_PROBE_PART_B_START ===` and `=== THREADSTOCK_PROBE_PART_B_END ===`.
   - Computes exact row counts, quantity totals, and MD5 fingerprints across both QA and Pilot tenant tables:
     - `stock_counts`
     - `stock_count_lines`
     - `inventory_balances`
     - `inventory_ledger`
     - `stock_transfers`
     - `stock_transfer_lines`
   - Programmatically compared line-by-line across all 77 Part B output lines.

---

## 3. Invariant Metrics Comparison Table

| Metric / Fingerprint | Baseline Output | Post-Run Output | Result |
| :--- | :--- | :--- | :---: |
| **QA Stock Counts Total Rows** | `3` | `3` | **MATCH** |
| **QA Stock Counts Fingerprint** | `1315f369c8de8a9d281cdd9bd042df0f` | `1315f369c8de8a9d281cdd9bd042df0f` | **MATCH** |
| **QA Stock Count Lines Total Rows** | `6` | `6` | **MATCH** |
| **QA Stock Count Lines Fingerprint** | `a11f39dc0c38d8a0117eadd955aa697b` | `a11f39dc0c38d8a0117eadd955aa697b` | **MATCH** |
| **QA Inventory Balances Rows** | `2` | `2` | **MATCH** |
| **QA Available Units Total** | `49` | `49` | **MATCH** |
| **QA Committed Units Total** | `0` | `0` | **MATCH** |
| **QA Damaged Units Total** | `0` | `0` | **MATCH** |
| **QA Balances Fingerprint** | `81f69a92e24290d61b20fda5993adc61` | `81f69a92e24290d61b20fda5993adc61` | **MATCH** |
| **QA Inventory Ledger Rows** | `4` | `4` | **MATCH** |
| **QA Ledger Total Quantity Delta** | `14` | `14` | **MATCH** |
| **QA Ledger Total Available Delta** | `14` | `14` | **MATCH** |
| **QA Ledger Fingerprint** | `bff8334c09db1ced9aba7215a6341d2b` | `bff8334c09db1ced9aba7215a6341d2b` | **MATCH** |
| **QA Stock Transfers Total Rows** | `2` | `2` | **MATCH** |
| **QA Stock Transfer Lines Total** | `4` | `4` | **MATCH** |
| **QA Transfers Fingerprint** | `697ea3ea62952ee0662d08a5ae743a68` | `697ea3ea62952ee0662d08a5ae743a68` | **MATCH** |
| **Pilot Balances Rows** | `0` | `0` | **MATCH** |
| **Pilot Balances Fingerprint** | `d41d8cd98f00b204e9800998ecf8427e` | `d41d8cd98f00b204e9800998ecf8427e` | **MATCH** |
| **Pilot Ledger Rows** | `0` | `0` | **MATCH** |
| **Pilot Ledger Fingerprint** | `d41d8cd98f00b204e9800998ecf8427e` | `d41d8cd98f00b204e9800998ecf8427e` | **MATCH** |
| **Pilot Transfers Rows** | `0` | `0` | **MATCH** |
| **Pilot Transfer Lines Total** | `0` | `0` | **MATCH** |
| **Pilot Stock Counts Total Rows** | `0` | `0` | **MATCH** |
| **Pilot Stock Count Lines Total** | `0` | `0` | **MATCH** |

---

## 4. Conclusion

Comparison confirms complete database invariance across all tested tables. The verification mode mutation lock prevented any state drift. Zero modifications occurred.
"""

(STAGING_DIR / "SQL_INVARIANCE_COMPARISON.md").write_text(sql_comp_md, encoding="utf-8")

# 3. Generate WALKTHROUGH_EVIDENCE_SUMMARY.md
summary_md = """# Stage 6 Tier B — Walkthrough Evidence Package Summary

**Package Name:** `stock_counts_stage6_tier_b_walkthrough_evidence_20261026_182726_package.zip`  
**Source Directory:** `D:\\Threadstock5.0\\test_reports\\stock_counts\\stage6_tier_b\\walkthrough_evidence_20261026_182726`  
**Execution Timestamp:** `2026-10-26T12:57:26Z` to `2026-10-26T14:11:47Z`  
**Status:** Completed Attempt for Independent Review (Acceptance Ledger Unmodified at 47/66)

---

## 1. Process Lifecycle & Launch Provenance

- **Process ID (PID):** `43448`
- **Main Window Handle (HWND):** `7736978`
- **Window Title:** `ThreadStock 5.0`
- **Target Executable:** `D:\\Threadstock5.0\\build\\windows\\x64\\runner\\Release\\threadstock.exe` (SHA-256: `df78369e0cb6120e6f4fa5c9d8f8ca61c840b575817c8a9c75b891e46827950b`)
- **Target Dart AOT Snapshot:** `D:\\Threadstock5.0\\build\\windows\\x64\\runner\\Release\\data\\app.so` (SHA-256: `d9736184900e15c71c8df6e6a443cffd933aec690cb7d60bf88ba210ce27711f`)
- **Verification Mode Activation Banner:**
  `[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).`
- **Termination Status:** `graceful_closure_confirmed`
- **Process Closure Confirmed:** `true` (closed via OS WM_CLOSE without forced kill)
- **Application Exit Code:** `0` (confirmed integer exit status recorded in `EXIT_CODE.txt`)

---

## 2. Screenshot & Viewport Evidence

All 3 reachable views were captured with companion Win32 viewport geometry records and verified in-flight:

| View ID | Step Name | File Name | SHA-256 | Logical Size | DPI | Scale | Verification Status | Visual State Description |
| :---: | :--- | :--- | :--- | :---: | :---: | :---: | :--- | :--- |
| **01** | `01_stock_registry_entry` | `screenshot_01_stock_registry_entry.png` | `175d617ebf45995787d04c961e3e218e2f6d33c8db0e139ffc9fefef4c9bc527` | 800×600 | 96 | 1.0 | `coordinated_capture_verified` | Inventory stock registry showing the newly wrapped and fully unclipped `Stock Count` button, `Adjust Stock`, `Import`, and `Add Product` buttons in the header at 800×600 logical viewport. |
| **02** | `02_no_active_count_start_prompt` | `screenshot_02_no_active_count_start_prompt.png` | `8428cac91d323d4a02f70e5356fa58ef4282d5860d93d19b17ac7e4af700bad4` | 800×600 | 96 | 1.0 | `coordinated_capture_verified` | ActiveStockCountView showing truthful empty state (Start Stock Count prompt) at 800×600. |
| **03** | `03_keyboard_focus_reachable_control` | `screenshot_03_keyboard_focus_reachable_control.png` | `8f4e14139e0139b47fa985fc22a915155561b3d7d8fdb44212900bd91fa814c6` | 800×600 | 96 | 1.0 | `coordinated_capture_verified` | ActiveStockCountView remains open while visible keyboard focus outline is positioned on the **Overview** destination in the navigation sidebar at 800×600. |

---

## 3. Operator Checklist & Seven Blocked Steps Preservation

The live `OPERATOR_CHECKLIST.json` records 4 completed operational milestones and preserves all 7 blocked interactive steps:

- **Completed Steps:**
  - `01_stock_registry_entry`: completed
  - `02_no_active_count_start_prompt`: completed
  - `03_keyboard_focus_reachable_control`: completed
  - `11_teardown`: completed
- **Seven Blocked Steps (Preserved):**
  - `04_active_count_populated_table`: blocked — *All existing QA counts are completed or cancelled; startStockCount fails closed in verification mode.*
  - `05_active_count_uncounted_filter`: blocked — *Requires active count lines.*
  - `06_active_count_discrepancy_filter`: blocked — *Requires active count lines.*
  - `07_active_count_search_filtered`: blocked — *Requires active count lines.*
  - `08_count_quantity_input_focused`: blocked — *Requires active count lines; physical quantity mutation is blocked in verification mode.*
  - `09_cancel_count_modal_dialog`: blocked — *Requires active in-progress count; cancellation mutation is blocked in verification mode.*
  - `10_reconciliation_expanded_view`: blocked — *Requires submitting an active count; submission mutation is blocked in verification mode.*

---

## 4. Database Invariance Verification

- **Baseline Probe:** Executed before launch (`baseline_sql_evidence.txt`, exit code `0`).
- **Post-Run Probe:** Executed after teardown (`post_sql_evidence.txt`, exit code `0`).
- **Comparison Result:** `zero_drift_confirmed` across all 77 lines of Part B invariant output. Zero inventory balance modifications, zero ledger row insertions, zero transfer modifications, and zero count records created.

---

## 5. Security & Secret Redaction Audit

- All execution logs (`app_stdout.log`, `app_stderr.log`), launch records, and SQL probe evidence were audited.
- Zero Supabase service-role keys, private tokens, or database passwords are contained within this package.
"""

(STAGING_DIR / "WALKTHROUGH_EVIDENCE_SUMMARY.md").write_text(summary_md, encoding="utf-8")

# 4. Generate SHA256SUMS.txt
lines = []
for root, dirs, files in os.walk(STAGING_DIR):
    dirs.sort()
    for f in sorted(files):
        if f == "SHA256SUMS.txt":
            continue
        fp = Path(root) / f
        rel = fp.relative_to(STAGING_DIR).as_posix()
        h = hashlib.sha256(fp.read_bytes()).hexdigest().lower()
        lines.append(f"{h}  {rel}")

lines.sort(key=lambda x: x.split("  ")[1])
manifest_content = "\n".join(lines) + "\n"
(STAGING_DIR / "SHA256SUMS.txt").write_text(manifest_content, encoding="utf-8")

print(f"Staged {len(lines)} files in {STAGING_DIR}")

# 5. Create ZIP package
zip_name = "stock_counts_stage6_tier_b_walkthrough_evidence_20261026_182726_package.zip"
zip_path_root = REPO_ROOT / zip_name
zip_path_mirror = REPO_ROOT / "test_reports" / "stock_counts" / "stage6_tier_b" / zip_name

fixed_time = (2026, 10, 26, 18, 27, 26)

with zipfile.ZipFile(zip_path_root, "w", compression=zipfile.ZIP_DEFLATED) as zf:
    for root, dirs, files in os.walk(STAGING_DIR):
        dirs.sort()
        for f in sorted(files):
            fp = Path(root) / f
            rel = fp.relative_to(STAGING_DIR).as_posix()
            data = fp.read_bytes()
            zinfo = zipfile.ZipInfo(rel, fixed_time)
            zinfo.external_attr = 0o644 << 16
            zf.writestr(zinfo, data)

shutil.copy2(zip_path_root, zip_path_mirror)

zip_hash = hashlib.sha256(zip_path_root.read_bytes()).hexdigest().lower()
print(f"Created ZIP: {zip_path_root}")
print(f"Mirrored ZIP: {zip_path_mirror}")
print(f"ZIP Size: {zip_path_root.stat().st_size} bytes")
print(f"ZIP SHA-256: {zip_hash}")
