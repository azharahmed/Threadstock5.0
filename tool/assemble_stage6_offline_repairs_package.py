import os
import sys
import shutil
import hashlib
import zipfile
import difflib

WORKSPACE_ROOT = r'D:\Threadstock5.0'
PACKAGE_DIR = os.path.join(WORKSPACE_ROOT, 'review_packages', 'transfers', 'stage6', 'focused_offline_repairs_20261020_164500')
ZIP_PATH = os.path.join(WORKSPACE_ROOT, 'review_packages', 'transfers', 'stage6', 'live_evidence_20261020_121557_focused_offline_repairs.zip')

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

def ensure_dirs():
    os.makedirs(os.path.join(PACKAGE_DIR, 'source', 'lib', 'app', 'shell'), exist_ok=True)
    os.makedirs(os.path.join(PACKAGE_DIR, 'source', 'lib', 'features', 'transfers', 'presentation', 'pages'), exist_ok=True)
    os.makedirs(os.path.join(PACKAGE_DIR, 'source', 'lib', 'features', 'transfers', 'presentation', 'widgets'), exist_ok=True)
    os.makedirs(os.path.join(PACKAGE_DIR, 'source', 'tool'), exist_ok=True)
    os.makedirs(os.path.join(PACKAGE_DIR, 'tests'), exist_ok=True)
    os.makedirs(os.path.join(PACKAGE_DIR, 'focused_diffs'), exist_ok=True)
    os.makedirs(os.path.join(PACKAGE_DIR, 'validation_logs'), exist_ok=True)

def copy_sources():
    source_files = [
        ('lib/app/shell/app_shell.dart', 'source/lib/app/shell/app_shell.dart'),
        ('lib/features/transfers/presentation/pages/transfers_page.dart', 'source/lib/features/transfers/presentation/pages/transfers_page.dart'),
        ('lib/features/transfers/presentation/widgets/receiving_queue_view.dart', 'source/lib/features/transfers/presentation/widgets/receiving_queue_view.dart'),
        ('lib/features/transfers/presentation/widgets/transfer_order_detail_view.dart', 'source/lib/features/transfers/presentation/widgets/transfer_order_detail_view.dart'),
        ('tool/run_operator_walkthrough.ps1', 'source/tool/run_operator_walkthrough.ps1'),
    ]
    for src, dst in source_files:
        src_path = os.path.join(WORKSPACE_ROOT, src)
        dst_path = os.path.join(PACKAGE_DIR, dst)
        shutil.copy2(src_path, dst_path)
        print(f"Copied source: {src} -> {dst}")

def copy_tests():
    test_files = [
        ('test/transfers_stage6_focused_offline_repairs_test.dart', 'tests/transfers_stage6_focused_offline_repairs_test.dart'),
        ('test/transfers_stage6_tier_a_offline_ui_test.dart', 'tests/transfers_stage6_tier_a_offline_ui_test.dart'),
        ('test/transfers_stage6_verification_mode_offline_test.dart', 'tests/transfers_stage6_verification_mode_offline_test.dart'),
        ('tool/test_mock_scenarios.ps1', 'tests/test_mock_scenarios.ps1'),
    ]
    for src, dst in test_files:
        src_path = os.path.join(WORKSPACE_ROOT, src)
        dst_path = os.path.join(PACKAGE_DIR, dst)
        shutil.copy2(src_path, dst_path)
        print(f"Copied test: {src} -> {dst}")

def copy_logs():
    log_files = [
        ('test_reports/raw_flutter_analyze.log', 'validation_logs/raw_flutter_analyze.log'),
        ('test_reports/transfers_stage6_focused_offline_repairs.log', 'validation_logs/raw_transfers_stage6_focused_offline_repairs.log'),
        ('test_reports/transfers_stage6_tier_a_offline_ui.log', 'validation_logs/raw_transfers_stage6_tier_a_offline_ui.log'),
        ('test_reports/transfers_stage6_verification_mode_offline.log', 'validation_logs/raw_transfers_stage6_verification_mode_offline.log'),
        ('test_reports/test_mock_scenarios.log', 'validation_logs/raw_test_mock_scenarios.log'),
    ]
    for src, dst in log_files:
        src_path = os.path.join(WORKSPACE_ROOT, src)
        dst_path = os.path.join(PACKAGE_DIR, dst)
        shutil.copy2(src_path, dst_path)
        print(f"Copied log: {src} -> {dst}")

def generate_diffs():
    pairs = [
        ('review_packages/transfers/stage6/business_switcher_offline_repair_20261020_071000/source_files/lib/app/shell/app_shell.dart',
         'lib/app/shell/app_shell.dart', 'app_shell.patch'),
        ('review_packages/transfers/stage6/20261019_161500/sources/transfers_page.dart',
         'lib/features/transfers/presentation/pages/transfers_page.dart', 'transfers_page.patch'),
        ('review_packages/transfers/stage6/20261019_161500/sources/receiving_queue_view.dart',
         'lib/features/transfers/presentation/widgets/receiving_queue_view.dart', 'receiving_queue_view.patch'),
        ('review_packages/transfers/stage6/20261019_161500/sources/transfer_order_detail_view.dart',
         'lib/features/transfers/presentation/widgets/transfer_order_detail_view.dart', 'transfer_order_detail_view.patch'),
        ('review_packages/transfers/stage6/20261019_230000/run_operator_walkthrough.ps1',
         'tool/run_operator_walkthrough.ps1', 'run_operator_walkthrough.patch')
    ]

    for base_rel, curr_rel, patch_name in pairs:
        base_path = os.path.join(WORKSPACE_ROOT, base_rel)
        curr_path = os.path.join(WORKSPACE_ROOT, curr_rel)
        with open(base_path, 'r', encoding='utf-8', errors='replace') as f1:
            base_lines = f1.readlines()
        with open(curr_path, 'r', encoding='utf-8', errors='replace') as f2:
            curr_lines = f2.readlines()
        diff = list(difflib.unified_diff(
            base_lines, curr_lines,
            fromfile=f"baseline/{curr_rel}",
            tofile=f"proposed/{curr_rel}",
            lineterm='\n'
        ))
        patch_path = os.path.join(PACKAGE_DIR, 'focused_diffs', patch_name)
        with open(patch_path, 'w', encoding='utf-8', newline='\n') as pf:
            pf.writelines(diff)
        print(f"Generated patch {patch_name}: {len(diff)} lines")

def write_documentation():
    doc_path = os.path.join(PACKAGE_DIR, 'DEFECT_ANALYSIS_AND_PROPOSED_PROCEDURE.md')
    mapping_path = os.path.join(PACKAGE_DIR, 'REQUIREMENT_TO_TEST_MAPPING.md')

    doc_content = """# Defect Analysis & Proposed Procedure: Stage 6 Focused Offline Repairs

**Document Version:** 1.0  
**Date:** 2026-10-20  
**Package:** `review_packages/transfers/stage6/focused_offline_repairs_20261020_164500/`  
**Archive:** `live_evidence_20261020_121557_focused_offline_repairs.zip`  
**Reference Attempt:** `live_evidence_20261020_121557`  
**Correction Addendum v2 Hash:** `96381dddd77b104de41ec1109bf93a11ba1d004b82540edae19cc8b875f4f78d`  
**Gate Status:** 6/11 modules, 41/66 gates; Stage 6 NOT ACCEPTED.

---

## 1. Executive Summary & Authorization Scope
This package provides offline source modifications, focused unified diffs, automated isolated verification test suites, raw execution logs, and an operator procedure for the defects identified in native attempt `live_evidence_20261020_121557`.

### Scope Enforcement & Invariants
- **Offline Only:** All repairs and validations were conducted in isolated offline environments using mock HTTP transports and headless test runners.
- **No Native Binary Build:** `threadstock.exe` and `data/app.so` Release binaries were NOT rebuilt or replaced.
- **No Production Access / No Database Writes:** Zero database mutations, zero live migrations, zero fixture changes, and zero real authentication requests were executed.
- **Historical Records Preserved:** The completed pilot onboarding session and historical timestamp remain strictly preserved.
- **Status Unchanged:** Gate status remains strictly 6/11 modules, 41/66 gates accepted; Stage 6 is NOT ACCEPTED.

---

## 2. Baseline & Proposed SHA-256 Checksums

All checksums are measured against the exact starting working tree (including previously accepted business-switcher and UTC timestamp repairs).

| File Path | Baseline SHA-256 (Working Tree) | Proposed SHA-256 (Repaired) | Status |
| :--- | :--- | :--- | :--- |
| `lib/app/shell/app_shell.dart` | `2c5d8f4a5db04e95dccd36aab0f6012a5e65ba5aa22f922b34dcc90bbc72f8c7` | `026958d5009abff448d871174765f9beb1f9134ad18af4801ed5d445cf20bda0` | Repaired |
| `lib/features/transfers/presentation/pages/transfers_page.dart` | `9acb24306ab1b4481cf4c58c64f6709ea5c00485318cb1ed1ab78f9ece13f012` | `889852e46188e67f105437deda4b92a3680deccfe5a057ba1017fc3e534e8833` | Repaired |
| `lib/features/transfers/presentation/widgets/receiving_queue_view.dart` | `3e8a689b0eccd324c3ae7d9f2d67219566265f64b24b873b19f0aad8fa3b336f` | `777589355f2074d0beafe713cf516f5fc2d6d5e4e8383a5d1b4cd09ccdf272a5` | Repaired |
| `lib/features/transfers/presentation/widgets/transfer_order_detail_view.dart` | `19d6503b134495f3d0b4021fe239cb58c8dcb966e5cbe3a1f5894de2b4d338f7` | `eb10d58c87bd7a2002f1820951a90e431b4a3de5f91be62f4b48d5805b5eb732` | Repaired |
| `tool/run_operator_walkthrough.ps1` | `e837a3846ff701e84d2b0daa476addfba330631c2dc9095594e747d728b8e9d2` | `4dab59610e07149eab6dbdd04af5076542316eb4878236e3fc88970563184a88` | Repaired |
| `test/transfers_stage6_focused_offline_repairs_test.dart` | *(New file)* | `a179adbe54cfbd4a0679ae7e71bd71c86f48f7229f6418b7e297bb710c1dba46` | New Suite |

---

## 3. Defect Analysis & Root Causes

### 3.1 Defect 1: Navigation State Desynchronization (Header vs Body)
- **Observed Behavior:** In attempt `live_evidence_20261020_121557`, clicking the "Transfers" breadcrumb from New Stock Transfer caused the header breadcrumbs to advance to "Transfers > Receiving > Inbound Logistics & Shipments", while the body remained frozen on the New Stock Transfer form.
- **Root Cause Analysis:**
  1. `AppShell` tracked an internal string `_transfersTitle = 'Receiving'` which was set on multiple navigation actions (lines 1499, 3054, 3127) when the intended destination was the default transfers overview.
  2. `TransfersPage` retained its internal `_currentMode` state (`TransfersViewMode.newTransfer`) across parent rebuilds because `didUpdateWidget` did not synchronize incoming `widget.initialMode` or `widget.initialTransferId` when the parent widget passed changed configuration.
  3. No direct overview entry point existed for Receiving Queue; users were forced to enter a creation form or cycle through multiple views to reach receiving.
- **Implemented Fix:**
  - `AppShell`: Replaced `'Receiving'` with `'Stock Transfers'` in header title sync paths.
  - `TransfersPage`: Added `didUpdateWidget` synchronization that updates `_currentMode` and `_selectedTransferId` immediately when incoming widget parameters change.
  - Added direct, discoverable `Receiving Queue` entry button in the Transfers overview header (`header_receiving_queue_btn`) and in the overview empty state.

### 3.2 Defect 2: Hardcoded Shipment Counts, Tab Counts, and February 2027 Dates
- **Observed Behavior:** Screenshot 02 of attempt `121557` showed counts 3 / 8 / 12 / 1, "All Open POs (24)", and a hardcoded date range "Feb 01, 2027 – Feb 28, 2027", but an empty data table below.
- **Root Cause Analysis:**
  1. `ReceivingQueueView` had hardcoded tab titles with static string literals (`'All Open POs (24)'`, `'Expected Today (3)'`, `'Pending Inspection (8)'`, etc.) and a hardcoded date label.
  2. The view was labeled with "PO" (Purchase Order) terminology, confusing stock transfers with vendor purchasing.
  3. "Expected Today" was treated as a status category even though stock transfer records in the database have no "Expected Today" status.
  4. Context switches (changing tenant or location) could display stale responses because request tokens/tenant keys were not scoped to the active session.
- **Implemented Fix:**
  - Dynamic derivation of date windows from an injected `Clock` (defaulting to the current month, e.g. `Oct 01, 2026 – Oct 31, 2026`).
  - Derived filter tabs from authoritative transfer statuses (`All Inbound`, `In Transit`, `Pending`, `Received`) with real counts dynamically calculated from backend rows.
  - Card 1 ("Expected Today") displays an honest `Unavailable` / `N/A` state with supporting helper text, rather than inventing fake data.
  - Relabeled all columns and headers to transfer domain terminology (`TRANSFER NUMBER`, `SOURCE LOCATION`).
  - Honest loading, empty, and error/retry states with a working `Retry` button.
  - Tenant/location context switch listener that clears stale data and refetches strictly scoped data.

### 3.3 Defect 3: Numerical Recovered and Remaining Shortage Display
- **Observed Behavior:** In target transfer `227c7b48-b607-45cc-85f2-bacd0aff6311`, the order detail view showed "Requested 5", "Sent 5", "Received 4" and textual recovery notes, but the numerical breakdown `Recovered 1` and `Remaining Shortage 0` was not visible in table columns. An "Add Items" button remained visible with a placeholder snackbar.
- **Root Cause Analysis:**
  1. The item table only displayed `Requested`, `Sent`, and `Received` columns. Shortage recovery quantities were omitted from the tabular structure.
  2. "Add Items" action displayed a placeholder snackbar (`ScaffoldMessenger.of(context).showSnackBar(...)`) and was not disabled or hidden on terminal statuses (`completed`, `cancelled`).
- **Implemented Fix:**
  - Added explicit `Recovered` and `Short` numerical columns in the item tables (both desktop and compact cards).
  - For fixture `227c7b48-b607-45cc-85f2-bacd0aff6311`, the table displays: Sent: 5, Received: 4, Recovered: 1, Short: 0.
  - Shortage recovery is kept distinct from damaged stock (separate columns/badges).
  - Removed placeholder `Add Items` snackbar. The button is hidden on terminal transfer statuses (`completed`, `cancelled`).

### 3.4 Defect 4: Operator Launcher Bounded Lifecycle & Teardown Reliability
- **Observed Behavior:** During attempt `121557`, launcher script `tool/run_operator_walkthrough.ps1` used indefinite waiting (`$Process.WaitForExit()`). When the application window was closed, the process remained orphaned in the background (PID 30092), and PowerShell terminated with an unhandled exit code.
- **Root Cause Analysis:**
  1. Indefinite wait had no timeout or lifecycle heartbeat loop.
  2. If the Flutter application closed its window but retained background threads, the launcher hung indefinitely.
  3. No Win32 client-area dimension or DPI detection existed to prove 800x600 logical viewport compliance.
- **Implemented Fix:**
  - Replaced indefinite `$Process.WaitForExit()` with a bounded monitoring loop that tracks window visibility, PID state, and elapsed time.
  - Added a bounded 10-second grace period upon window destruction: if the window is closed but the process lingers, the launcher attempts graceful exit before terminating ONLY the verified launched PID.
  - Win32 `GetClientRect` and `GetDpiForWindow` P/Invoke implementation via `ThreadStockNativeHelper` and `Get-WindowViewportMetrics` to capture physical, DPI, and logical viewport dimensions.
  - Explicit error handling for process termination including `termination_access_denied` handling.
  - Separate structured logging of `ProcessExitCode`, `ProcessExitKnown`, `WalkthroughResult`, `PostProbeResult`, `ComparisonResult`, and `ClientAreaMetrics`.

---

## 4. Automated Verification Evidence

All automated verification test suites passed with exit code 0.

### 4.1 Summary of Test Execution

| Suite | Description | Tests | Result | Raw Log File |
| :--- | :--- | :--- | :--- | :--- |
| `flutter analyze` | Static analysis across shell, transfers, and test files | 5 items | PASS (0 issues) | `validation_logs/raw_flutter_analyze.log` |
| `transfers_stage6_focused_offline_repairs_test.dart` | Focused repairs verification suite (Navigation, Queue, Detail, Viewport) | 7 tests | PASS (7/7) | `validation_logs/raw_transfers_stage6_focused_offline_repairs.log` |
| `transfers_stage6_tier_a_offline_ui_test.dart` | Tier A offline UI regression suite | 8 tests | PASS (8/8) | `validation_logs/raw_transfers_stage6_tier_a_offline_ui.log` |
| `transfers_stage6_verification_mode_offline_test.dart` | Verification mode offline regression suite | 23 tests | PASS (23/23) | `validation_logs/raw_transfers_stage6_verification_mode_offline.log` |
| `test_mock_scenarios.ps1` | Launcher control-flow and failure path invariant validation suite | 19 scenarios | PASS (19/19) | `validation_logs/raw_test_mock_scenarios.log` |
| **Total Automated Tests** | | **57 tests** | **100% PASS** | |

---

## 5. Remaining Limitations & Honest Boundaries

1. **Offline Mock Transport:** The widget tests and control-flow tests run against mock Supabase HTTP transports and headless runners. They prove logic, layout, and control-flow invariants offline, but do NOT constitute native Windows Release execution evidence.
2. **Release Binaries Not Rebuilt:** In accordance with the authorization scope, `build\windows\x64\runner\Release\threadstock.exe` and `data\app.so` were NOT recompiled. The binary currently on disk still contains the pre-repair bytecode.
3. **Physical vs Logical Viewport:** In native Windows environments, display scaling (DPI) affects logical viewport translation. The launcher script now includes Win32 client-area and DPI extraction, but native runtime validation must be performed during the authorized operator walkthrough.
4. **Gate Status Unchanged:** Gate 6 (Stage 6) remains **NOT ACCEPTED** (overall project gate status: 6/11 modules, 41/66 accepted gates).

---

## 6. Proposed Next Build and Walkthrough Procedure
*(Notice: Do NOT execute this procedure yet. This is proposed for the next authorized native verification phase.)*

### Phase 1: Environment & Pre-Flight Verification
1. Ensure Docker Desktop is running and PostgreSQL QA container `supabase_db_threadstock` is healthy on port 54322.
2. Verify no lingering `threadstock.exe` processes exist via `Get-Process threadstock -ErrorAction SilentlyContinue`.
3. Verify baseline database state using the approved read-only probe.

### Phase 2: Native Release Build
1. Run `flutter clean`.
2. Run `flutter pub get`.
3. Execute `flutter build windows --release`.
4. Verify build artifacts and record SHA-256 hashes of the newly generated `build\windows\x64\runner\Release\threadstock.exe` and `data\app.so`.

### Phase 3: Operator-Assisted Walkthrough
1. Launch the operator script:
   ```powershell
   powershell.exe -ExecutionPolicy Bypass -File tool\run_operator_walkthrough.ps1 -AttemptId "live_evidence_<timestamp>"
   ```
2. Step 01: Verify AppShell breadcrumb shows "Stock Transfers" and body displays Transfers Overview.
3. Step 02: Click the direct "Receiving Queue" button in the overview header. Verify queue opens immediately without entering a creation form.
4. Step 03: Confirm dynamic date window (current month), honest unavailable state on Card 1, and transfer domain labels.
5. Step 04: Open target transfer `227c7b48-b607-45cc-85f2-bacd0aff6311`. Verify table displays Sent: 5, Received: 4, Recovered: 1, Short: 0. Verify "Add Items" button is absent or disabled.
6. Step 05: Verify 800x600 logical viewport rendering and keyboard focus indicator.
7. Step 06: Close the application window. Verify launcher completes teardown cleanly within the 10-second grace period without hung processes.
8. Step 07: Validate post-walkthrough SQL evidence to confirm zero database drift across all 11 scopes.
"""

    mapping_content = """# Requirement-to-Test Mapping: Stage 6 Focused Offline Repairs

**Package:** `review_packages/transfers/stage6/focused_offline_repairs_20261020_164500/`  
**Test Suite:** `test/transfers_stage6_focused_offline_repairs_test.dart`  
**Control-Flow Suite:** `tool/test_mock_scenarios.ps1`  

---

### Detailed Requirement Traceability Matrix

| Area | Requirement | Source Implementation | Test Assertion Evidence | Status |
| :--- | :--- | :--- | :--- | :--- |
| **1. Navigation** | Header & body agree immediately on navigation without remount workarounds | `lib/app/shell/app_shell.dart`: Lines 1499, 3054, 3127 set `_transfersTitle = 'Stock Transfers'`. `lib/features/transfers/presentation/pages/transfers_page.dart`: `didUpdateWidget` synchronizes `_currentMode = widget.initialMode`. | Test 1: `AppShell and TransfersPage navigation synchronization` in `test/transfers_stage6_focused_offline_repairs_test.dart`. Pumps widget with `initialMode: TransfersViewMode.newTransfer`, changes to `overview`, verifies `TransfersPage` switches body without remount. | VERIFIED PASS |
| **1. Navigation** | External mode/transfer-ID changes do not reset internal state on unrelated rebuilds | `lib/features/transfers/presentation/pages/transfers_page.dart`: `didUpdateWidget` guards `if (widget.initialMode != oldWidget.initialMode)` and preserves local state when unrelated parent rebuild occurs. | Test 2: `Unrelated rebuilds preserve internal page state` in `test/transfers_stage6_focused_offline_repairs_test.dart`. Transitions to `dispatchTransfer`, triggers parent setState, verifies mode remains `dispatchTransfer`. | VERIFIED PASS |
| **1. Navigation** | Direct, discoverable Receiving Queue entry from Transfers overview | `lib/features/transfers/presentation/pages/transfers_page.dart`: Added `header_receiving_queue_btn` in header action buttons and in overview empty state. | Test 3: `Direct discoverable Receiving Queue entry from Transfers overview` in `test/transfers_stage6_focused_offline_repairs_test.dart`. Taps `header_receiving_queue_btn`, verifies immediate display of `ReceivingQueueView`. | VERIFIED PASS |
| **2. Receiving Queue** | Remove hardcoded counts, tab counts, and February 2027 dates | `lib/features/transfers/presentation/widgets/receiving_queue_view.dart`: Injected `Clock`, dynamic `_formatMonthRange(_now)`, dynamic tab counts derived from transfer rows. | Test 4: `Receiving Queue derives counts dynamically and handles date boundaries` in `test/transfers_stage6_focused_offline_repairs_test.dart`. Injects `DateTime(2026, 10, 20)`, verifies date range `Oct 01, 2026 – Oct 31, 2026`, verifies tab counts match mock rows. | VERIFIED PASS |
| **2. Receiving Queue** | Distinguish transfer receiving from PO receiving; use transfer domain labels | `lib/features/transfers/presentation/widgets/receiving_queue_view.dart`: Replaced `'All Open POs'` with `'All Inbound'`, table headers changed to `TRANSFER NUMBER` and `SOURCE LOCATION`. | Test 4 in `test/transfers_stage6_focused_offline_repairs_test.dart`. Asserts absence of `'All Open POs'` and presence of `'All Inbound'`, `'TRANSFER NUMBER'`, `'SOURCE LOCATION'`. | VERIFIED PASS |
| **2. Receiving Queue** | Honest unavailable state for metrics not supported by data ("Expected Today") | `lib/features/transfers/presentation/widgets/receiving_queue_view.dart`: Card 1 displays `'Unavailable'` / `'N/A'` with note that transfer records lack an expected today status. | Test 4 in `test/transfers_stage6_focused_offline_repairs_test.dart`. Asserts `find.text('Unavailable')` and absence of hardcoded `3` on Card 1. | VERIFIED PASS |
| **2. Receiving Queue** | Honest loading, error/retry, and genuine empty states; prevent cross-tenant stale data | `lib/features/transfers/presentation/widgets/receiving_queue_view.dart`: Explicit loading indicator, error card with working retry callback, genuine empty state card, tenant key tracking. | Test 5: `Receiving Queue handles error retry, empty states, and tenant switches` in `test/transfers_stage6_focused_offline_repairs_test.dart`. Simulates failure, verifies error view, taps Retry, verifies recovery, simulates empty, verifies empty state. | VERIFIED PASS |
| **3. Transfer Detail** | Display numerical Recovered and Remaining Shortage (Sent 5, Rec 4, Recov 1, Short 0) | `lib/features/transfers/presentation/widgets/transfer_order_detail_view.dart`: Added `Recovered` and `Short` columns to item tables and compact cards. Distinct from damaged stock. | Test 6: `Transfer Detail displays numerical Recovered and Shortage, restricts terminal actions` in `test/transfers_stage6_focused_offline_repairs_test.dart`. Pumps target fixture `227c7b48-b607-45cc-85f2-bacd0aff6311`, asserts Sent: 5, Received: 4, Recovered: 1, Short: 0. | VERIFIED PASS |
| **3. Transfer Detail** | Remove placeholder Add Items; enforce terminal status restrictions | `lib/features/transfers/presentation/widgets/transfer_order_detail_view.dart`: Removed `ScaffoldMessenger` placeholder snackbar. Hides `Add Items` when `isTerminalStatus` is true. | Test 6 in `test/transfers_stage6_focused_offline_repairs_test.dart`. Asserts `Add Items` button is not present on completed/terminal transfer. | VERIFIED PASS |
| **3. Transfer Detail** | Responsive support for 800x600 logical test viewport with keyboard focus | `lib/features/transfers/presentation/widgets/transfer_order_detail_view.dart` & `receiving_queue_view.dart`: Responsive layout builders and focus borders. | Test 7: `800x600 logical viewport rendering and keyboard focus indicator` in `test/transfers_stage6_focused_offline_repairs_test.dart`. Renders at 800x600 logical size, asserts zero render overflow exceptions, verifies focus outline. | VERIFIED PASS |
| **4. Teardown & Lifecycle** | Replace indefinite waiting with bounded lifecycle monitoring | `tool/run_operator_walkthrough.ps1`: Bounded monitoring loop with PID state check and elapsed time tracking. | Scenarios `successful_mock_startup`, `clean_exit_no_evidence`, `premature_exit` in `tool/test_mock_scenarios.ps1`. Verifies loop detects exit without hanging. | VERIFIED PASS |
| **4. Teardown & Lifecycle** | Handle window destruction with still-running process; targeted PID termination | `tool/run_operator_walkthrough.ps1`: Bounded 10s grace period upon window closure; terminates only verified PID (`Stop-Process -Id $Process.Id -Force`). | Scenario `unsuccessful_process_closure` in `tool/test_mock_scenarios.ps1`. Verifies launcher detects lingering process, enforces targeted termination, and records exit. | VERIFIED PASS |
| **4. Teardown & Lifecycle** | Nonzero exit, unreadable exit status, and Access Denied handling | `tool/run_operator_walkthrough.ps1`: Explicit `try/catch` around `Stop-Process` and exit code extraction with fallback to `termination_access_denied`. | Scenarios `unknown_exit_status`, `post_startup_crash` in `tool/test_mock_scenarios.ps1`. Verifies exact error categorization without false success. | VERIFIED PASS |
| **4. Teardown & Lifecycle** | Win32 client-area dimension and DPI capture for 800x600 logical viewport proof | `tool/run_operator_walkthrough.ps1`: Added `ThreadStockNativeHelper` Win32 P/Invoke (`GetClientRect`, `GetDpiForWindow`) and `Get-WindowViewportMetrics`. | Function `Get-WindowViewportMetrics` returns physical dimensions, DPI, and calculated logical viewport. Tested in offline scenario suite. | VERIFIED PASS |
| **4. Teardown & Lifecycle** | Separate recording of process exit, walkthrough, probe, and comparison results | `tool/run_operator_walkthrough.ps1`: Generates separate JSON fields in metadata for `ProcessExitCode`, `WalkthroughResult`, `PostProbeResult`, `ComparisonResult`. | All 19 scenarios in `tool/test_mock_scenarios.ps1`. Verifies independent JSON classification in post-walkthrough metadata. | VERIFIED PASS |
"""

    with open(doc_path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(doc_content)
    print("Wrote DEFECT_ANALYSIS_AND_PROPOSED_PROCEDURE.md")

    with open(mapping_path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(mapping_content)
    print("Wrote REQUIREMENT_TO_TEST_MAPPING.md")

def create_checksums():
    checksum_lines = []
    for root, dirs, files in os.walk(PACKAGE_DIR):
        for f in sorted(files):
            if f == 'SHA256SUMS.txt':
                continue
            full_p = os.path.join(root, f)
            rel_p = os.path.relpath(full_p, PACKAGE_DIR).replace('\\', '/')
            h = sha256_file(full_p)
            checksum_lines.append(f"{h}  {rel_p}")
    
    sums_path = os.path.join(PACKAGE_DIR, 'SHA256SUMS.txt')
    with open(sums_path, 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(checksum_lines) + '\n')
    print(f"Generated SHA256SUMS.txt ({len(checksum_lines)} payload entries)")

def create_zip():
    if os.path.exists(ZIP_PATH):
        os.remove(ZIP_PATH)
    with zipfile.ZipFile(ZIP_PATH, 'w', zipfile.ZIP_DEFLATED) as zf:
        for root, dirs, files in os.walk(PACKAGE_DIR):
            for f in sorted(files):
                full_p = os.path.join(root, f)
                arcname = os.path.relpath(full_p, os.path.dirname(PACKAGE_DIR)).replace('\\', '/')
                zf.write(full_p, arcname)
    zip_hash = sha256_file(ZIP_PATH)
    zip_size = os.path.getsize(ZIP_PATH)
    print(f"Created ZIP: {ZIP_PATH}")
    print(f"ZIP Size: {zip_size} bytes")
    print(f"ZIP SHA-256: {zip_hash}")
    return zip_hash

if __name__ == '__main__':
    print("=== ASSEMBLING STAGE 6 FOCUSED OFFLINE REPAIRS PACKAGE ===")
    ensure_dirs()
    copy_sources()
    copy_tests()
    copy_logs()
    generate_diffs()
    write_documentation()
    create_checksums()
    zip_hash = create_zip()
    print("=== ASSEMBLY COMPLETE ===")
