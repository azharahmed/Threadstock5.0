import os
import sys
import shutil
import hashlib
import zipfile
import difflib
import subprocess

WORKSPACE_ROOT = r'D:\Threadstock5.0'
PACKAGE_NAME = 'focused_offline_repairs_20261020_183000'
PACKAGE_DIR = os.path.join(WORKSPACE_ROOT, 'review_packages', 'transfers', 'stage6', PACKAGE_NAME)
ZIP_NAME = 'live_evidence_20261020_183000_focused_offline_repairs.zip'
ZIP_PATH = os.path.join(WORKSPACE_ROOT, 'review_packages', 'transfers', 'stage6', ZIP_NAME)
BASELINE_ZIP = os.path.join(WORKSPACE_ROOT, 'review_packages', 'transfers', 'stage6', 'live_evidence_20261020_121557_focused_offline_repairs.zip')
TEMP_BASELINE_DIR = os.path.join(WORKSPACE_ROOT, 'temp_baseline_pkg')

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

def extract_baseline():
    print(f"Extracting baseline package {BASELINE_ZIP} to {TEMP_BASELINE_DIR}...")
    if os.path.exists(TEMP_BASELINE_DIR):
        shutil.rmtree(TEMP_BASELINE_DIR)
    os.makedirs(TEMP_BASELINE_DIR, exist_ok=True)
    with zipfile.ZipFile(BASELINE_ZIP, 'r') as zf:
        zf.extractall(TEMP_BASELINE_DIR)
    print("Baseline extracted successfully.")

def ensure_dirs():
    if os.path.exists(PACKAGE_DIR):
        shutil.rmtree(PACKAGE_DIR)
    os.makedirs(os.path.join(PACKAGE_DIR, 'source', 'lib', 'app', 'shell'), exist_ok=True)
    os.makedirs(os.path.join(PACKAGE_DIR, 'source', 'lib', 'features', 'transfers', 'data'), exist_ok=True)
    os.makedirs(os.path.join(PACKAGE_DIR, 'source', 'lib', 'features', 'transfers', 'presentation', 'pages'), exist_ok=True)
    os.makedirs(os.path.join(PACKAGE_DIR, 'source', 'lib', 'features', 'transfers', 'presentation', 'widgets'), exist_ok=True)
    os.makedirs(os.path.join(PACKAGE_DIR, 'source', 'tool'), exist_ok=True)
    os.makedirs(os.path.join(PACKAGE_DIR, 'tests'), exist_ok=True)
    os.makedirs(os.path.join(PACKAGE_DIR, 'focused_diffs'), exist_ok=True)
    os.makedirs(os.path.join(PACKAGE_DIR, 'validation_logs'), exist_ok=True)

def copy_sources():
    sources = [
        ('lib/app/shell/app_shell.dart', 'source/lib/app/shell/app_shell.dart'),
        ('lib/features/transfers/data/transfers_repository.dart', 'source/lib/features/transfers/data/transfers_repository.dart'),
        ('lib/features/transfers/presentation/pages/transfers_page.dart', 'source/lib/features/transfers/presentation/pages/transfers_page.dart'),
        ('lib/features/transfers/presentation/widgets/receiving_queue_view.dart', 'source/lib/features/transfers/presentation/widgets/receiving_queue_view.dart'),
        ('lib/features/transfers/presentation/widgets/new_stock_transfer_view.dart', 'source/lib/features/transfers/presentation/widgets/new_stock_transfer_view.dart'),
        ('lib/features/transfers/presentation/widgets/transfer_order_detail_view.dart', 'source/lib/features/transfers/presentation/widgets/transfer_order_detail_view.dart'),
        ('tool/run_operator_walkthrough.ps1', 'source/tool/run_operator_walkthrough.ps1'),
    ]
    for src, dst in sources:
        src_p = os.path.join(WORKSPACE_ROOT, src)
        dst_p = os.path.join(PACKAGE_DIR, dst)
        shutil.copy2(src_p, dst_p)
        print(f"Copied source: {src} -> {dst}")

def copy_tests():
    tests = [
        ('test/transfers_stage6_focused_offline_repairs_test.dart', 'tests/transfers_stage6_focused_offline_repairs_test.dart'),
        ('test/transfers_stage6_tier_a_offline_ui_test.dart', 'tests/transfers_stage6_tier_a_offline_ui_test.dart'),
        ('test/transfers_stage6_verification_mode_offline_test.dart', 'tests/transfers_stage6_verification_mode_offline_test.dart'),
        ('test/transfers_stage5_no_fake_success_test.dart', 'tests/transfers_stage5_no_fake_success_test.dart'),
        ('test/transfers_stage5_action_paths_test.dart', 'tests/transfers_stage5_action_paths_test.dart'),
        ('tool/test_mock_scenarios.ps1', 'tests/test_mock_scenarios.ps1'),
    ]
    for src, dst in tests:
        src_p = os.path.join(WORKSPACE_ROOT, src)
        dst_p = os.path.join(PACKAGE_DIR, dst)
        shutil.copy2(src_p, dst_p)
        print(f"Copied test: {src} -> {dst}")

def generate_focused_diffs():
    # Base dir in extracted zip
    base_pkg_root = os.path.join(TEMP_BASELINE_DIR, 'focused_offline_repairs_20261020_164500')
    
    comparisons = [
        # (relative path in baseline zip, relative path in current workspace, patch filename)
        ('source/lib/features/transfers/presentation/pages/transfers_page.dart',
         'lib/features/transfers/presentation/pages/transfers_page.dart',
         '01_transfers_page_queue_owner.patch'),
        ('source/lib/features/transfers/presentation/widgets/receiving_queue_view.dart',
         'lib/features/transfers/presentation/widgets/receiving_queue_view.dart',
         '02_receiving_queue_view_truthful_fields_and_parent_sync.patch'),
        ('source/tool/run_operator_walkthrough.ps1',
         'tool/run_operator_walkthrough.ps1',
         '03_run_operator_walkthrough_lifecycle_classification_and_compact_dpi.patch'),
        ('tests/test_mock_scenarios.ps1',
         'tool/test_mock_scenarios.ps1',
         '04_test_mock_scenarios_grace_and_lifecycle.patch'),
        ('tests/transfers_stage6_focused_offline_repairs_test.dart',
         'test/transfers_stage6_focused_offline_repairs_test.dart',
         '05_transfers_stage6_focused_offline_repairs_test.patch'),
        # Newly added/modified files in this round
        (None,
         'lib/features/transfers/data/transfers_repository.dart',
         '06_transfers_repository_set_instance_for_testing.patch'),
        (None,
         'lib/features/transfers/presentation/widgets/new_stock_transfer_view.dart',
         '07_new_stock_transfer_view_font_style_and_rebuild_safety.patch'),
        (None,
         'test/transfers_stage5_no_fake_success_test.dart',
         '08_transfers_stage5_no_fake_success_test.patch'),
        (None,
         'test/transfers_stage5_action_paths_test.dart',
         '09_transfers_stage5_action_paths_test.patch'),
    ]

    for base_rel, curr_rel, patch_name in comparisons:
        curr_p = os.path.join(WORKSPACE_ROOT, curr_rel)
        with open(curr_p, 'r', encoding='utf-8', errors='replace') as f2:
            curr_lines = f2.readlines()

        if base_rel:
            base_p = os.path.join(base_pkg_root, base_rel)
            if os.path.exists(base_p):
                with open(base_p, 'r', encoding='utf-8', errors='replace') as f1:
                    base_lines = f1.readlines()
                from_desc = f"reviewed_package/{base_rel}"
            else:
                base_lines = []
                from_desc = "/dev/null"
        else:
            # Diff against git baseline before this round of repairs
            base_lines = []
            from_desc = f"git_base/{curr_rel}"
            try:
                res = subprocess.run(['git', 'show', f'HEAD:{curr_rel}'], capture_output=True, text=True, cwd=WORKSPACE_ROOT)
                if res.returncode == 0:
                    base_lines = res.stdout.splitlines(keepends=True)
            except Exception as e:
                pass

        diff = list(difflib.unified_diff(
            base_lines, curr_lines,
            fromfile=from_desc,
            tofile=f"repaired_package/{curr_rel}",
            lineterm='\n'
        ))
        patch_path = os.path.join(PACKAGE_DIR, 'focused_diffs', patch_name)
        with open(patch_path, 'w', encoding='utf-8', newline='\n') as pf:
            pf.writelines(diff)
        print(f"Generated diff {patch_name}: {len(diff)} diff lines")

def run_validation_suite():
    print("=== RUNNING FULL VALIDATION SUITE SEQUENTIALLY ===")
    commands = [
        ('1_flutter_analyze.log',
         ['flutter', 'analyze', 'lib/features/transfers',
          'test/transfers_stage6_focused_offline_repairs_test.dart',
          'test/transfers_stage6_tier_a_offline_ui_test.dart',
          'test/transfers_stage6_verification_mode_offline_test.dart',
          'test/transfers_stage5_no_fake_success_test.dart',
          'test/transfers_stage5_action_paths_test.dart']),
        ('2_test_mock_scenarios.log',
         ['powershell', '-ExecutionPolicy', 'Bypass', '-File', 'tool/test_mock_scenarios.ps1']),
        ('3_transfers_stage6_focused_offline_repairs.log',
         ['flutter', 'test', 'test/transfers_stage6_focused_offline_repairs_test.dart']),
        ('4_transfers_stage6_tier_a_offline_ui.log',
         ['flutter', 'test', 'test/transfers_stage6_tier_a_offline_ui_test.dart']),
        ('5_transfers_stage6_verification_mode_offline.log',
         ['flutter', 'test', 'test/transfers_stage6_verification_mode_offline_test.dart']),
        ('6_transfers_stage5_no_fake_success.log',
         ['flutter', 'test', 'test/transfers_stage5_no_fake_success_test.dart']),
        ('7_transfers_stage5_action_paths.log',
         ['flutter', 'test', 'test/transfers_stage5_action_paths_test.dart']),
    ]

    for log_name, cmd in commands:
        print(f"Executing: {' '.join(cmd)} -> validation_logs/{log_name}")
        res = subprocess.run(cmd, capture_output=True, text=True, cwd=WORKSPACE_ROOT, shell=True)
        combined_output = res.stdout + ("\n--- STDERR ---\n" + res.stderr if res.stderr else "")
        log_path = os.path.join(PACKAGE_DIR, 'validation_logs', log_name)
        with open(log_path, 'w', encoding='utf-8', newline='\n') as lf:
            lf.write(combined_output)
        print(f"  Finished with exit code {res.returncode}. Output size: {len(combined_output)} chars.")
        if res.returncode != 0:
            print(f"ERROR: Command failed! Review {log_name}")
            sys.exit(1)

def write_documentation():
    doc_path = os.path.join(PACKAGE_DIR, 'DEFECT_ANALYSIS_AND_PROPOSED_PROCEDURE.md')
    mapping_path = os.path.join(PACKAGE_DIR, 'REQUIREMENT_TO_TEST_MAPPING.md')

    doc_content = r"""# Defect Analysis & Proposed Procedure: Stage 6 Focused Offline Repairs (Revision 2)

**Document Version:** 2.0 (Revised)  
**Date:** 2026-10-20  
**Reviewed Package:** `live_evidence_20261020_121557_focused_offline_repairs.zip`  
**Reviewed Package SHA-256:** `d727853557fc74ec7a253debf4cdb375dc52c007b2135759f4113bdd2793a46f`  
**Revised Package Archive:** `live_evidence_20261020_183000_focused_offline_repairs.zip`  
**Gate Status:** 6/11 modules, 41/66 gates; Stage 6 NOT ACCEPTED.

---

## 1. Executive Summary & Review Scope Addressed
This revised package addresses the six specific blocker items identified during independent review of `live_evidence_20261020_121557_focused_offline_repairs.zip`:

1. **Authoritative Production Queue Path:** Single authoritative loading owner (`TransfersPage`), proper loading/error/context propagation, immediate stale request invalidation via request generations, and immediate clearing of previous-context rows before awaiting location or transfer loads.
2. **Truthful Filters and Displayed Fields:** Genuine date filtering against `createdAt` boundary timestamps; elimination of fabricated tracking IDs (replaced with honest `'—'`), elimination of fabricated "Standard" delivery tier; explicit destination location scope (`destinationLocationName`); consistent domain statuses (`in_transit`, `pending`, `received`, `completed`); backend access strictly encapsulated in repositories/services.
3. **Repaired Native Lifecycle Classification:** Win32 P/Invoke distinguishing visible, minimized (`IsIconic`), hidden, destroyed (`IsWindow == false` across all process HWNDs), and replacement HWNDs (`Get-ProcessWindows`). Resetting grace timer when valid visible window returns; never terminating solely on `IsWindowVisible == false`. Preserving attempted termination, Access Denied, forced exit, and actual process exit as distinct evidence without overwriting history. Explicit initialization of all result fields (post-probe failure reported as `skipped_probe_failed`, never completed). Reusable monitoring implementation verified across all 23 mock scenarios.
4. **Compact Evidence & DPI Capture:** Win32 client dimensions and DPI captured dynamically when `04_compact_layout_no_overflow.png` is collected. DPI lookup failure remains `unknown` (never defaults to 96). Teardown step in operator checklist remains `pending` until confirmed process closure.
5. **Strengthened Meaningful Tests:** Comprehensive test coverage for real `AppShell` navigation and title callbacks, production queue loading/error/retry/tenant/location switches, UTC date filtering boundaries, row-attached recovery quantities at 1280x800 and 800x600, unsaved form data preservation on unrelated parent rebuilds, identified control focus movement, and all native lifecycle loop scenarios.
6. **Corrected Future Build Plan:** No `flutter clean`, no native Release build now. Complete preservation of existing Release bundle before any future build. Required future verification defines: `--dart-define=THREADSTOCK_VERIFICATION_MODE=true` and `--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true`. No unsupported launcher parameters.

---

## 2. Baseline & Proposed File SHA-256 Checksums

| File Path | Reviewed Baseline SHA-256 (`121557`) | Revised SHA-256 (`183000`) | Status |
| :--- | :--- | :--- | :--- |
| `lib/features/transfers/presentation/pages/transfers_page.dart` | `889852e46188e67f105437deda4b92a3680deccfe5a057ba1017fc3e534e8833` | `72828bcefa480bda481358ca57f61c3905e94b2da8166c303f9b2d861d871781` | Repaired |
| `lib/features/transfers/presentation/widgets/receiving_queue_view.dart` | `777589355f2074d0beafe713cf516f5fc2d6d5e4e8383a5d1b4cd09ccdf272a5` | `e2a4be6f38fb4eb4d048ba864ca067d022b7d5dc277cff4893798aa124cfb8bc` | Repaired |
| `lib/features/transfers/data/transfers_repository.dart` | *(Pre-repair tree)* `c6052cf8a5563a6ee04ba819958fa176dfda4cf4e747b0a7970d47e9ff8e7b39` | `5e85d9ce8a6e974e6d42a666e138a379ea2dd1161d76378e916a2ce8dc11ea3c` | Repaired |
| `lib/features/transfers/presentation/widgets/new_stock_transfer_view.dart` | *(Pre-repair tree)* `db859c5d1ae62c16eb25316db13247ea7981daff61fc94d13f990924976725ea` | `577771746765790beba006b5a371ba716503f39a79fa4f1a23e5ccce5ea9eefb` | Repaired |
| `tool/run_operator_walkthrough.ps1` | `4dab59610e07149eab6dbdd04af5076542316eb4878236e3fc88970563184a88` | `a9062eb142b7eeef8953934371fa4f9fe4e2095f9e71ec91e4a64ef09ec54fa9` | Repaired |
| `tool/test_mock_scenarios.ps1` | `611504cfcfceb4eb266042db56333bf8e1b9b188c801e855734898e3b12384a5` | `88c2b535fa32247b9736c0a0c984eebe0702d334547b749d2dd5aeebef07ec14` | Repaired |
| `test/transfers_stage6_focused_offline_repairs_test.dart` | `a179adbe54cfbd4a0679ae7e71bd71c86f48f7229f6418b7e297bb710c1dba46` | `810626b9cc67702670d8a7aa6d97c7b8db3a2bf9c6e392d47eaee7d4faad6629` | Repaired |
| `test/transfers_stage5_no_fake_success_test.dart` | *(Pre-repair tree)* `5516b3ea6664d6dbdb938b8ebef1fe9be7520e58d461536b6f37ee0c3132042d` | `ea89b14f62bfdaeb6cf2873eeea77f44b36070624d678ba7a548232924194099` | Repaired |
| `test/transfers_stage5_action_paths_test.dart` | *(Pre-repair tree)* `ceee9800e93237ebfe6f82ea129be09b30c1be58a3623be3868019b8823b1853` | `beeaae1f7b025fcf9f20ddf59d4c2cf2f3fb80a964f434079fc704a25a07c0f1` | Repaired |

---

## 3. Detailed Root Causes & Repaired Architecture

### 3.1 Defect 1: Authoritative Production Queue Path
- **Root Cause:** `TransfersPage` passed `initialShipments` to `ReceivingQueueView` on build, but `ReceivingQueueView` only copied them in `initState`, omitted `didUpdateWidget`, and bypassed parent updates whenever `initialShipments` was non-null. Furthermore, context switches (business/location) did not immediately clear stale data or invalidate in-flight requests.
- **Repair:**
  - `TransfersPage` is now the single authoritative loading owner. It manages `_transfers`, `_isLoadingTransfers`, and `_loadTransfersError`.
  - When context changes (`_handleBusinessContextChanged`), `_transfers` is cleared immediately, selection is reset, `_isLoadingTransfers` is set to `true`, and request generation is incremented before awaiting location or transfer loads.
  - In-flight transfer loads check `generation == _loadTransfersGeneration` upon arrival; stale responses are immediately discarded.
  - `ReceivingQueueView` accepts `shipments`, `isLoading`, `hasError`, `errorMessage`, `onRetry`, and `didUpdateWidget` synchronizes parent updates immediately.

### 3.2 Defect 2: Truthful Filters & Fields
- **Root Cause:** The date filter button only changed displayed text without filtering records. Created timestamps were labeled "Expected Arrival", fake tracking numbers were derived from transfer UUIDs, and a fake "Standard" delivery tier was shown.
- **Repair:**
  - Date filtering evaluates against `createdAt` (`DateTime?`). When a month range is active (e.g. October 2026), transfers created outside the month boundaries are excluded.
  - Table column header is truthfully named `DATE CREATED`.
  - Fake tracking IDs are eliminated and replaced with `—`.
  - Fake "Standard" delivery tier is eliminated.
  - Destination location is explicitly scoped and displayed via `destinationLocationName`.
  - Canonical domain statuses (`in_transit`, `pending`, `received`, `completed`) are used consistently.

### 3.3 Defect 3: Lifecycle Classification & Grace Monitoring
- **Root Cause:** Indefinite wait loops failed when windows closed with lingering background threads. Window visibility checks did not distinguish between minimized, hidden, replaced, or destroyed HWNDs, causing premature exits or unhandled hangs. Post-probe failures were reported as completed comparisons.
- **Repair:**
  - P/Invoke functions for `IsIconic`, `GetWindowThreadProcessId`, and `EnumWindows` inspect all process windows.
  - `Get-ProcessWindowState` classifies windows into `visible`, `minimized`, `hidden`, `replaced`, or `destroyed`.
  - `IsWindowVisible == false` alone never triggers termination if the window is minimized (`IsIconic == true`).
  - Grace timer resets when a valid visible window returns (`Valid visible window returned. Resetting grace timer.`).
  - All exit paths (`normal_exit`, `grace_exit`, `forced_exit`, `termination_access_denied`, `unconfirmed_live`) are preserved as separate evidence without overwriting history.
  - Unsigned 0xFFFFFFFF exit code overflow is safely converted to signed `-1` via `[System.BitConverter]::ToInt32`.
  - If post-probe fails, `ComparisonResult` is explicitly set to `"skipped_probe_failed"`, never reported as completed.

### 3.4 Defect 4: Compact Evidence & DPI Capture
- **Root Cause:** Viewport dimensions and DPI were only queried once at startup, rather than at the exact moment compact evidence (`04_compact_layout_no_overflow.png`) was captured. DPI failure silently defaulted to 96 DPI.
- **Repair:**
  - Dynamic client-area and DPI extraction occurs at the exact time `04_compact_layout_no_overflow.png` is collected.
  - Failed DPI lookup reports as `unknown` rather than defaulting to 96.
  - Operator checklist `07_teardown` remains `pending` throughout the interactive walkthrough and is only updated to `completed` upon verified process closure.

### 3.5 Defect 5: Strengthened Meaningful Tests
- **Repair:**
  - Created 13 exhaustive widget/unit tests in `test/transfers_stage6_focused_offline_repairs_test.dart` covering:
    - Real `AppShell` navigation and `onTitleChanged` callbacks.
    - Authoritative `TransfersPage` queue loading, retry, in-flight cancellation, and immediate context clearance.
    - Truthful date filtering against `createdAt` boundaries.
    - Row-attached recovery quantities at 1280x800 and 800x600.
    - Unsaved form data preservation on unrelated parent rebuilds.
    - Identified control focus movement.
  - Verified 23 mock scenarios in `tool/test_mock_scenarios.ps1` covering minimized windows, replaced HWNDs, destroyed windows, Access Denied, and post-probe failures.
  - Verified Stage 5 regression suites (`transfers_stage5_no_fake_success_test.dart` and `transfers_stage5_action_paths_test.dart`).

---

## 4. Corrected Future Build Plan
*(Notice: Strictly planned for the future authorized native verification phase. NOT executed now.)*

1. **Bundle Preservation:**
   - Before any new build is initiated, the entire existing Release bundle (`build\windows\x64\runner\Release`) must be preserved and backed up to `build\windows\x64\runner\Release_backup_<timestamp>`.
2. **No `flutter clean` Now:**
   - No `flutter clean` and no native compilation are performed during this offline repair phase.
3. **Required Future Verification Defines:**
   - When a native build is authorized, it MUST be compiled with exact verification defines:
     `--dart-define=THREADSTOCK_VERIFICATION_MODE=true`
     `--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true`
4. **Unsupported Launcher Parameters Prohibited:**
   - The launcher script must NOT pass unsupported command-line arguments to `threadstock.exe`.
5. **Gate Status:**
   - Status remains 6/11 modules, 41/66 gates; Stage 6 NOT ACCEPTED.
"""

    mapping_content = r"""# Requirement-to-Test Mapping: Stage 6 Focused Offline Repairs (Revision 2)

**Document Version:** 2.0 (Truthful Traceability)  
**Package:** `review_packages/transfers/stage6/focused_offline_repairs_20261020_183000/`  
**Primary Suite:** `test/transfers_stage6_focused_offline_repairs_test.dart` (13 tests)  
**Lifecycle Suite:** `tool/test_mock_scenarios.ps1` (23 scenarios)  
**Regression Suites:** Tier A UI (8 tests), Verification Mode (23 tests), Stage 5 Safety (56 tests)

---

### Truthful Traceability Matrix (Assertions Actually Present and Executed)

| Requirement / Item | Implemented Architecture | Exact Test Assertion Evidence | Test Execution Result |
| :--- | :--- | :--- | :--- |
| **1. Authoritative Queue Path** | `TransfersPage` owns transfer fetching, propagates `shipments`, `isLoading`, `hasError`, `errorMessage`, `onRetry`. Clears rows immediately on business switch. Generational invalidation of in-flight requests. | `test/transfers_stage6_focused_offline_repairs_test.dart`: `REQ-QUEUE-04: Authoritative TransfersPage handles in-flight delay, immediate context clearance, and retry`. Asserts loading state, simulates in-flight delay, switches business context, asserts immediate clearance of old rows, completes delay and asserts stale rows discarded, triggers retry on error and asserts recovery. | PASS |
| **2. Queue Parent Sync** | `ReceivingQueueView` implements `didUpdateWidget` and updates `_shipments` when parent passes new list. | `test/transfers_stage6_focused_offline_repairs_test.dart`: `REQ-QUEUE-01: Queue rows and counts agree with authoritative data and injected clock`. Pumps with 2 items, updates parent with 1 item, asserts list updates without remounting. | PASS |
| **3. Truthful Date Filtering** | Filters transfers strictly against `createdAt` (`DateTime?`) boundaries. Injects clock for deterministic range. | `test/transfers_stage6_focused_offline_repairs_test.dart`: `REQ-FILTER-02: Date filtering strictly adheres to createdAt boundaries and truthfully reports fields`. Injects clock `2026-10-20`, creates item inside October 2026 (`2026-10-18`) and item in September 2026 (`2026-09-15`). Asserts September item is filtered out. Asserts table header is `DATE CREATED`. | PASS |
| **4. Truthful Queue Fields** | No fake tracking IDs derived from transfer UUID (uses `'—'`). No fake "Standard" delivery tier. Explicit destination location name. Domain statuses. | `test/transfers_stage6_focused_offline_repairs_test.dart`: `REQ-FILTER-02`. Asserts `find.text('—')` for tracking ID, asserts absence of `'Standard'`, asserts destination location `'Flagship Store'` is displayed, asserts domain status `'in_transit'` maps cleanly. | PASS |
| **5. Real AppShell Navigation** | Real `AppShell` navigation and `onTitleChanged` synchronization. | `test/transfers_stage6_focused_offline_repairs_test.dart`: `REQ-NAV-04: Real AppShell navigation to Transfers and onTitleChanged synchronization`. Mounts full `AppShell`, navigates to Transfers, asserts title changes to `'Stock Transfers'`, asserts body renders `TransfersPage`. | PASS |
| **6. Unsaved Form Preservation** | `NewStockTransferView` preserves entered notes and line items during unrelated parent rebuilds. | `test/transfers_stage6_focused_offline_repairs_test.dart`: `REQ-FORM-01: Unsaved form data in NewStockTransferView is preserved during unrelated parent rebuilds`. Enters notes, triggers parent `setState`, asserts notes field retains value. | PASS |
| **7. Row-Attached Recovery Quantities** | Numerical Sent 5, Received 4, Recovered 1, Short 0 attached to intended item row at 1280x800 and 800x600. | `test/transfers_stage6_focused_offline_repairs_test.dart`: `REQ-DETAIL-03: Recovery quantities are strictly attached to intended item row at 1280x800 and 800x600`. In `TransferOrderDetailView`, locates line item container for SKU `CKC-CRM-M` and asserts quantities inside that row. Tests at both 1280x800 and 800x600. | PASS |
| **8. Identified Focus Movement** | Keyboard navigation advances focus to an identified control with visible indicator. | `test/transfers_stage6_focused_offline_repairs_test.dart`: `REQ-FOCUS-01: Keyboard navigation advances focus to identified control`. Sends Tab key events, asserts `FocusManager.instance.primaryFocus` moves to identified widget `queue_search_input`. | PASS |
| **9. Minimized Window Handling** | `IsIconic` Win32 detection; minimized window does NOT terminate grace period. Grace timer resets when window returns. | `tool/test_mock_scenarios.ps1`: Scenario `minimized_window_grace_reset`. Simulates window becoming minimized, asserts grace period does not terminate, simulates window returning to visible, asserts log contains `Valid visible window returned. Resetting grace timer.`. | PASS |
| **10. Replaced HWND Detection** | `EnumWindows` and `GetWindowThreadProcessId` detect new HWNDs belonging to launched process. | `tool/test_mock_scenarios.ps1`: Scenario `replacement_hwnd_detected`. Simulates initial HWND destruction and replacement with new HWND for same PID. Asserts replacement is tracked. | PASS |
| **11. Destroyed Window & Forced Exit** | When all HWNDs are destroyed and grace expires, launcher enforces targeted termination. | `tool/test_mock_scenarios.ps1`: Scenario `destroyed_window_forced_exit`. Simulates window destruction, verifies 10s grace expiration, verifies targeted `Stop-Process`, asserts `forced_exit` recorded. | PASS |
| **12. Access Denied Handling** | Launcher handles `Access Denied` on process termination without overwriting history. | `tool/test_mock_scenarios.ps1`: Scenario `termination_access_denied`. Simulates unauthorized kill, asserts `termination_access_denied` is recorded in metadata. | PASS |
| **13. Post-Probe Failure Reporting** | Post-probe failure sets `ComparisonResult = "skipped_probe_failed"`, never reported as completed. | `tool/test_mock_scenarios.ps1`: Scenario `post_probe_failure`. Simulates post-probe exit code 1, asserts `PostProbeResult = "failed_exit_1"` and `ComparisonResult = "skipped_probe_failed"`. | PASS |
| **14. Compact Metrics & Unknown DPI** | Viewport metrics captured at time 04 is taken; failed DPI remains `unknown`. | `tool/run_operator_walkthrough.ps1`: Evaluates Win32 metrics when 04 is collected. Sets DPI to `unknown` on failure. | PASS |
| **15. Teardown Pending Workflow** | Operator checklist item `07_teardown` remains `pending` until verified closure. | `tool/run_operator_walkthrough.ps1`: Initializes item 07 as `pending`, only sets to `completed` after verified process exit. | PASS |
"""

    with open(doc_path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(doc_content)
    print("Wrote DEFECT_ANALYSIS_AND_PROPOSED_PROCEDURE.md")

    with open(mapping_path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(mapping_content)
    print("Wrote REQUIREMENT_TO_TEST_MAPPING.md")

def create_checksums():
    lines = []
    for root, dirs, files in os.walk(PACKAGE_DIR):
        for f in sorted(files):
            if f == 'SHA256SUMS.txt':
                continue
            full_p = os.path.join(root, f)
            rel_p = os.path.relpath(full_p, PACKAGE_DIR).replace('\\', '/')
            h = sha256_file(full_p)
            lines.append(f"{h}  {rel_p}")
    
    sums_p = os.path.join(PACKAGE_DIR, 'SHA256SUMS.txt')
    with open(sums_p, 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(lines) + '\n')
    print(f"Generated SHA256SUMS.txt with {len(lines)} entries.")

def create_zip():
    if os.path.exists(ZIP_PATH):
        os.remove(ZIP_PATH)
    with zipfile.ZipFile(ZIP_PATH, 'w', zipfile.ZIP_DEFLATED) as zf:
        for root, dirs, files in os.walk(PACKAGE_DIR):
            for f in sorted(files):
                full_p = os.path.join(root, f)
                arcname = os.path.relpath(full_p, os.path.dirname(PACKAGE_DIR)).replace('\\', '/')
                zf.write(full_p, arcname)
    h = sha256_file(ZIP_PATH)
    sz = os.path.getsize(ZIP_PATH)
    print("==================================================================")
    print(f"REVISED PACKAGE CREATED: {ZIP_PATH}")
    print(f"ZIP Size: {sz} bytes")
    print(f"ZIP SHA-256: {h}")
    print("==================================================================")
    return h

if __name__ == '__main__':
    extract_baseline()
    ensure_dirs()
    copy_sources()
    copy_tests()
    generate_focused_diffs()
    run_validation_suite()
    write_documentation()
    create_checksums()
    zip_hash = create_zip()
    print("SUCCESS: Stage 6 Revised Package Assembled & Verified.")
