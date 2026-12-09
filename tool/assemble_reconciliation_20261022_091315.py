import os
import shutil
import hashlib
import zipfile
import csv

BASE_DIR = r"D:\Threadstock5.0"
ATTEMPT_DIR = os.path.join(BASE_DIR, "review_packages", "transfers", "stage6", "live_evidence_20261022_091315")
PACKAGE_DIR = os.path.join(BASE_DIR, "review_packages", "transfers", "stage6", "walkthrough_reconciliation_20261022_091315")
ZIP_PATH = os.path.join(BASE_DIR, "review_packages", "transfers", "stage6", "walkthrough_reconciliation_20261022_091315.zip")

def sha256_file(filepath):
    h = hashlib.sha256()
    with open(filepath, "rb") as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest().upper()

def main():
    if os.path.exists(PACKAGE_DIR):
        shutil.rmtree(PACKAGE_DIR)
    os.makedirs(PACKAGE_DIR, exist_ok=True)

    # 1. Copy live evidence directory
    dest_attempt_dir = os.path.join(PACKAGE_DIR, "live_evidence_20261022_091315")
    shutil.copytree(ATTEMPT_DIR, dest_attempt_dir)

    # 2. Write STAGE6_WALKTHROUGH_RECONCILIATION_REPORT.md
    report_content = """# Stage 6 Operator Walkthrough Reconciliation Report
**Document ID:** `STAGE6_WALKTHROUGH_RECONCILIATION_20261022_091315`  
**Execution Timestamp:** 2026-10-22 11:23:30 UTC  
**Target Release Binary:** `D:\\Threadstock5.0\\build\\windows\\x64\\runner\\Release\\threadstock.exe`  
**Process Audited:** PID 40588 (Launched: 2026-10-22 09:13:16, Terminated: 2026-10-22 11:23:30)  
**Evidence Source:** `D:\\Threadstock5.0\\review_packages\\transfers\\stage6\\live_evidence_20261022_091315`  
**Launcher Status:** **FAILED (Evidence validation failed: 01_sign_in remained pending)**  
**Reconciliation Status:** **STAGE 6 PENDING INDEPENDENT REVIEW**  
**Platform Acceptance Gate Status:** 6/11 modules complete, 41/66 gates accepted; Stage 6 pending.

---

## 1. Executive Summary & Distinction of Launcher vs. Retrospective Reconciliation

- **Launcher Execution Outcome:**
  - The PowerShell launcher (`tool\\run_operator_walkthrough.ps1`) executed all pre-flight, startup, monitoring, and post-execution probes.
  - At teardown (Step 7/8), the launcher evaluated `operator_checklist.json`.
  - Because checklist step `01_sign_in` remained `"pending"`, the launcher **failed closed strictly per specification**, throwing:
    `Walkthrough evidence incomplete: Required step '01_sign_in' status is 'pending' (expected 'completed')`
  - In `process_metadata.txt`, the launcher accurately recorded `EvidenceComplete = False` and `WalkthroughResult = incomplete`.
- **Purpose of this Retrospective Reconciliation:**
  - To truthfully distinguish an automated script failure caused by an un-updated checklist JSON file from genuine functional defects.
  - To audit all 5 physical screenshot evidence files captured during the run.
  - To inspect the cryptographic match of the coordinated 800×600 compact viewport evidence.
  - To trace the sanitized execution log to determine the true authentication mechanism.
  - To evaluate database invariant preservation.
  - To compile a reconciled checklist noting fully supported items alongside items requiring Azhar's factual confirmation.

---

## 2. Screenshot Audits & Coordinated Compact Layout Validation

### 2.1 Physical Artifact Inventory
All five required screenshot files are present in `screenshots/` and non-empty:

| Screenshot Artifact | Resolution | Size (Bytes) | SHA-256 Checksum | Visual Content Summary |
| :--- | :---: | :---: | :--- | :--- |
| `01_transfers_overview_verified.png` | 1920×1032 | 564,976 | `027427948ED0752D96A5E1BD07E286D91A47CA09D3003C85069F1FA1BF868B7A` | Transfers table with 20 real records; row 1 is `TRF-20261018-0020` (Completed). Side card displays `Items (1)` with `Cashmere Knit Cardigan, SKU: CKC-CRM-M, Qty: 5`. Clean, un-truncated UI. |
| `02_receiving_queue_header_navigation.png` | 1920×1032 | 534,987 | `CD53B2928164F1AE0A8E71F13ECF11A583CF5025EF1DCC9FE891F26078CBB83E` | Receiving Queue reached via breadcrumbs `Transfers > Receiving > Inbound Logistics & Shipments > Central Warehouse (Bhiwandi)`. Metric cards display `17 Transfers` in transit; table lists 17 inbound shipments. |
| `03_target_transfer_227c7b48_detail.png` | 1920×1032 | 657,226 | `214CDC1AF6BF6A0D02468C9D8F256C1F3AABBBED4A981120E95EA48A855741A4` | Transfer `227c7b48` detail view. Audited Stock Recovery banner confirms: *"All units accounted for. Discrepancy fully closed."* Table confirms: Requested 5, Sent 5, Received 4, Recovered 1, Short 0. Mutative buttons absent. Viewport is completely unobscured. |
| `04_compact_layout_no_overflow.png` | 800×600 | 138,781 | `F1314CEC9E3EC2A0C0B1A57DFF1D69E8B00594542691C1D013F07595B3146A44` | Coordinated compact viewport capture at nominal 800×600 logical layout. No overflow banners, zero UI distortion, responsive layout intact. |
| `05_keyboard_focus_ring.png` | 1920×1032 | 656,501 | `9671AB3D23DA1D802DF612040D160FA8A13EBF9DC422E7FB5AA8DF8F12866405` | Target transfer detail screen capture. Image pixel values match `03_target_transfer_227c7b48_detail.png` within 1-2 color levels across identical frame; no visible high-contrast outline ring is distinguishable. |

### 2.2 Compact Viewport Evidence Validation
The launcher generated `compact_viewport_evidence.json` during execution via console key `C` coordination.
- **Recorded JSON Fields:**
  - `LogicalWidth`: 800
  - `LogicalHeight`: 600
  - `PhysicalWidth`: 800
  - `PhysicalHeight`: 600
  - `DpiValue`: 96
  - `ScaleFactor`: 1.0
  - `MeasurementStatus`: `"coordinated_capture_verified"`
  - `ScreenshotFilename`: `"04_compact_layout_no_overflow.png"`
  - `ScreenshotSha256`: `"f1314cec9e3ec2a0c0b1a57dff1d69e8b00594542691c1d013f07595b3146a44"`
- **Cryptographic Cross-Validation:**
  The SHA-256 hash of the saved physical file `screenshots/04_compact_layout_no_overflow.png` is:
  `F1314CEC9E3EC2A0C0B1A57DFF1D69E8B00594542691C1D013F07595B3146A44`
  **Result:** Exact byte-for-byte SHA-256 match. The compact layout evidence is cryptographically bound to the measurement record.

---

## 3. Sanitized Authentication Log Review

### 3.1 Initial Cached Session Evaluation
- At startup (`app_stdout.log` lines 10–18):
  ```text
  [AuthBootstrap] cachedSession=true
  [AuthBootstrap] tokenExpired=true
  [AuthBootstrap] validation=starting
  [AuthService] onAuthStateChange stream error: AuthRetryableFetchException(message: VERIFICATION AUTH GUARD: Token refresh is prohibited in verification mode., statusCode: null)
  [AuthBootstrap] validation=network_error
  [AppBootstrapService] Session validation blocked by network. Routing to connection error.
  [Router] destination=/connection-error
  ```
  The app opened with an expired cached session. Because token refresh is prohibited in verification mode, validation failed-closed, and the app routed to `/connection-error`.

### 3.2 Supported Sign-Out to Login
- At lines 79–87:
  ```text
  [AuthService] Error during Supabase signOut: AuthRetryableFetchException(message: VERIFICATION AUTH GUARD: Auth endpoint "/auth/v1/logout" is strictly prohibited in verification mode., statusCode: null)
  [NavigationTrace]
    source: ConnectionErrorPage._handleSignOut
    currentRoute: /login
    targetRoute: /login
    authState: unauthenticated
    onboardingStatus: in_progress
    timestamp: 2026-10-22T09:20:46.376619
  [AuthPage] build
  ```
  The operator clicked "Sign out and return to login". The prohibited remote logout call was safely caught in `finally`, local state was purged, and the router cleanly navigated to `/login`.

### 3.3 Fresh Password Login Evidenced via `SignInForm`
- At lines 90–136:
  ```text
  [AuthService] onAuthStateChange event: AuthChangeEvent.signedIn
  [AuthBootstrap] cachedSession=true
  [AuthBootstrap] tokenExpired=false
  [AuthBootstrap] validation=starting
  [AuthBootstrap] validation=valid
  [AppBootstrapService] Authenticated user active: b5859677-b28c-4154-8f10-444b2232770c
  ...
  [NavigationTrace]
    source: SignInForm._navigateAfterAuth
    currentRoute: /overview
    targetRoute: /overview
    authState: authenticated
    onboardingStatus: complete
    timestamp: 2026-10-22T09:20:57.968696
  ```
- **Conclusive Evidence of Password Login:**
  We do **not** infer password login from `AuthChangeEvent.signedIn` alone.
  Line 131 explicitly logs `source: SignInForm._navigateAfterAuth`.
  Inspection of `lib/features/auth/presentation/widgets/sign_in_form.dart` proves that `_navigateAfterAuth()` is exclusively invoked from line 152 within `_handlePasswordLogin()`, following a successful `AuthService.instance.signInWithPassword()` call.
  This conclusively proves that a **fresh password login** was executed.

---

## 4. Database Baseline vs. Post SQL Integrity Verification

- **Evidence Files:**
  - `baseline_sql_evidence.txt` (SHA-256: `A79A60AB6AE1BA485027AF70B78754CD33B8BE46DD616492AB98D27178397D12`, 8,503 bytes)
  - `post_sql_evidence.txt` (SHA-256: `A79A60AB6AE1BA485027AF70B78754CD33B8BE46DD616492AB98D27178397D12`, 8,503 bytes)
  - Both error logs (`baseline_sql_error.txt`, `post_sql_error.txt`) are empty (`0` bytes, exit code `0`).
- **Post-Probe Result:** `passed_exit_0`.
- **Comparison Result:** Identical byte-for-byte SHA-256 match (`zero_drift_confirmed`).
- **Explicit Scope Limitation:** Database conclusions are strictly limited to the 9 inspected probe scopes:
  1. Target transfer `227c7b48-b607-45cc-85f2-bacd0aff6311` (status: `received`, 5/4/1/0).
  2. Target transfer line `8f2954e4-2da2-42bb-aa6b-439d02cde206` (`Cashmere Knit Cardigan`, SKU `CKC-CRM-M`).
  3. Four immutable inventory ledger entries (1 `transfer_out` of -5, 2 partial `transfer_in` of +2 each, 1 recovery `transfer_in` of +1).
  4. Stock recovery audit record `6afa49b9-96f1-489e-a0c1-d68c4cb7a216` (`quantity = 1`, `recovery_reason = found_transit_recovery`).
  5. Stock balances across pilot locations (`22222222...` qty 20, `33333333...` qty 45).
  6. Isolation test variant `dddd9999-...` stock balance (95 available, 15 damaged).
  7. Pilot counts (20 transfers, 51 ledger transactions).
  8. Invariant transaction counts (22 purchase orders, 1 supplier, 1 sale, 1 customer, 1 return).
  9. Multi-tenant product/variant isolation counts (3 products, 3 variants per tenant).
  *Unqueried tables outside these 9 scopes are excluded from this statement.*

---

## 5. Reconciled Checklist & Requirement-to-Evidence Matrix

The original `operator_checklist.json` in the attempt folder remains preserved with its original entries. The reconciled status is:

| Step Key | Original JSON Entry | Reconciled Status | Evidence Source | Reconciliation Notes |
| :--- | :--- | :--- | :--- | :--- |
| `01_sign_in` | `pending` | **Supported (Log Evidenced)** | `app_stdout.log` line 131 (`SignInForm._navigateAfterAuth`) | Fresh password login conclusively evidenced. **Requires Azhar's factual confirmation of JSON update oversight.** |
| `02_transfers_overview` | `pending` | **Supported** | `screenshots/01_transfers_overview_verified.png` | Shows 20 real transfers; row 1 is `TRF-20261018-0020`. Side card renders `Items (1)` with Cashmere Cardigan. |
| `03_receiving_queue` | `pending` | **Supported** | `screenshots/02_receiving_queue_header_navigation.png` | Shows Receiving Queue arrived via breadcrumbs; displays 17 inbound transfers and metric cards. |
| `04_target_transfer_detail` | `pending` | **Supported** | `screenshots/03_target_transfer_227c7b48_detail.png` | Shows transfer `227c7b48` detail: Qty 5, Rec 4, Recov 1, Short 0. Audited Stock Recovery banner visible. Unobscured. |
| `05_compact_layout` | `pending` | **Supported** | `screenshots/04_compact_layout_no_overflow.png` & `compact_viewport_evidence.json` | Coordinated capture at 800×600 logical (DPI 96). Hashes match. Zero overflow banners. |
| `06_keyboard_focus` | `completed` | **Needs Confirmation** | `screenshots/05_keyboard_focus_ring.png` | Operator marked completed, but image is nearly identical to screenshot 03 with no visible outline ring. **Requires Azhar's factual confirmation.** |
| `07_teardown` | `completed` | **Supported** | `process_metadata.txt` (`ProcessExitCode = 0`, `ProcessClosureConfirmed = True`) | Normal exit code 0 confirmed; OS confirmed process closure. |

### Items Identified for Azhar's Factual Confirmation:
1. **`01_sign_in` Checklist Step:** Confirm that password login was completed via `SignInForm` as recorded in the logs, and that leaving `"01_sign_in": "pending"` in the JSON was an operator oversight.
2. **`06_keyboard_focus` Evidence Capture:** Confirm which widget or control received keyboard focus during capture of `05_keyboard_focus_ring.png`, as the screenshot captured the transfer detail view without a prominent focus ring outline.

---

## 6. Review Package Archive Details

All evidence files, metadata, original logs, reconciled documents, and SHA-256 manifests are packaged into:
`D:\\Threadstock5.0\\review_packages\\transfers\\stage6\\walkthrough_reconciliation_20261022_091315.zip`
"""
    with open(os.path.join(PACKAGE_DIR, "STAGE6_WALKTHROUGH_RECONCILIATION_REPORT.md"), "w", encoding="utf-8") as f:
        f.write(report_content)

    # 3. Write RECONCILED_OPERATOR_CHECKLIST.json
    reconciled_checklist_content = """{
    "operator": "Azhar",
    "timestamp": "20261022_091315",
    "original_launcher_failure": {
        "step_failed": "01_sign_in",
        "reason": "Required step '01_sign_in' status was 'pending' at launcher teardown validation",
        "launcher_evidence_complete": false
    },
    "reconciled_steps": {
        "01_sign_in": {
            "status": "supported_pending_factual_confirmation",
            "evidence": "app_stdout.log:131 (SignInForm._navigateAfterAuth)",
            "notes": "Fresh password login conclusively proven via log trace; requires operator confirmation of checklist oversight"
        },
        "02_transfers_overview": {
            "status": "completed",
            "evidence": "screenshots/01_transfers_overview_verified.png",
            "notes": "20 active transfers displayed with real data; Items (1) side card rendered"
        },
        "03_receiving_queue": {
            "status": "completed",
            "evidence": "screenshots/02_receiving_queue_header_navigation.png",
            "notes": "Receiving Queue reached via breadcrumbs; 17 inbound shipments displayed"
        },
        "04_target_transfer_detail": {
            "status": "completed",
            "evidence": "screenshots/03_target_transfer_227c7b48_detail.png",
            "notes": "Transfer 227c7b48 detail: Qty 5, Rec 4, Recov 1, Short 0; unobscured; mutating buttons absent"
        },
        "05_compact_layout": {
            "status": "completed",
            "evidence": "screenshots/04_compact_layout_no_overflow.png & compact_viewport_evidence.json",
            "notes": "Coordinated capture verified at exact 800x600 logical, DPI 96; matching SHA256; zero overflow"
        },
        "06_keyboard_focus": {
            "status": "needs_factual_confirmation",
            "evidence": "screenshots/05_keyboard_focus_ring.png",
            "notes": "Marked completed in operator checklist, but screenshot matches transfer detail without visible outline ring"
        },
        "07_teardown": {
            "status": "completed",
            "evidence": "process_metadata.txt (exit code 0, ProcessClosureConfirmed = True)",
            "notes": "Normal application process exit code 0 confirmed in OS"
        }
    },
    "reconciliation_summary": "6/7 requirements supported; 2 items (01 oversight, 06 focus target) identified for Azhar's factual confirmation"
}
"""
    with open(os.path.join(PACKAGE_DIR, "RECONCILED_OPERATOR_CHECKLIST.json"), "w", encoding="utf-8") as f:
        f.write(reconciled_checklist_content)

    # 4. Write REQUIREMENT_TO_EVIDENCE_MATRIX.md
    matrix_content = """# Stage 6 Requirement-to-Evidence Matrix
**Attempt Directory:** `live_evidence_20261022_091315`  
**Launcher Result:** Failed (operator checklist step 01 remained pending)  
**Reconciliation Status:** Audited for independent review

| Stage 6 Acceptance Requirement | Evidence Artifact | Technical Audit Verification | Verification Finding |
| :--- | :--- | :--- | :--- |
| **1. Fresh Owner Authentication** | `app_stdout.log` (lines 80–136) | Traces `ConnectionErrorPage._handleSignOut` -> `/login` -> `SignInForm._navigateAfterAuth`. | **VERIFIED (Fresh Password Login)**; checklist entry pending. |
| **2. Transfers Overview Real Data** | `screenshots/01_transfers_overview_verified.png` | 1920×1032 PNG; displays 20 active transfers; row 1 `TRF-20261018-0020`; side panel renders `Items (1)` and Cashmere Cardigan. | **VERIFIED** |
| **3. Receiving Queue Navigation** | `screenshots/02_receiving_queue_header_navigation.png` | 1920×1032 PNG; arrived via `Transfers > Receiving > Inbound Logistics & Shipments`; displays 17 transfers in transit. | **VERIFIED** |
| **4. Target Transfer 227c7b48 Detail** | `screenshots/03_target_transfer_227c7b48_detail.png` | 1920×1032 PNG; Completed status; Requested 5, Sent 5, Received 4, Recovered 1, Short 0; mutating buttons absent; completely unobscured. | **VERIFIED** |
| **5. Compact Viewport (800×600)** | `screenshots/04_compact_layout_no_overflow.png` & `compact_viewport_evidence.json` | 800×600 logical/physical; DPI 96; scale 1.0; SHA-256 match `F1314CEC9E3E...`; zero overflow banners or layout clipping. | **VERIFIED** |
| **6. Keyboard Focus Traversal** | `screenshots/05_keyboard_focus_ring.png` | 1920×1032 PNG; captured transfer detail view; does not show prominent focus outline ring. | **NEEDS CONFIRMATION** |
| **7. Clean Teardown & Process Closure** | `process_metadata.txt` & launcher logs | Exit code `0`; `ProcessClosureConfirmed = True`; `normal_exit`; zero running instances in OS. | **VERIFIED** |
| **8. Zero-Drift Database Invariants** | `baseline_sql_evidence.txt` & `post_sql_evidence.txt` | Identical SHA-256 `A79A60AB6AE1BA485027AF70B78754CD33B8BE46DD616492AB98D27178397D12`; 0 error bytes. | **VERIFIED (Inspected scopes)** |
"""
    with open(os.path.join(PACKAGE_DIR, "REQUIREMENT_TO_EVIDENCE_MATRIX.md"), "w", encoding="utf-8") as f:
        f.write(matrix_content)

    # 5. Build FILE_MANIFEST.csv and FILE_MANIFEST.sha256
    manifest_rows = []
    sha256_lines = []

    for root, dirs, files in os.walk(PACKAGE_DIR):
        dirs.sort()
        for file in sorted(files):
            if file in ["FILE_MANIFEST.csv", "FILE_MANIFEST.sha256"]:
                continue
            full_path = os.path.join(root, file)
            rel_path = os.path.relpath(full_path, PACKAGE_DIR).replace("\\", "/")
            size = os.path.getsize(full_path)
            file_hash = sha256_file(full_path)
            manifest_rows.append({"Path": rel_path, "SizeBytes": size, "SHA256": file_hash})
            sha256_lines.append(f"{file_hash}  {rel_path}\n")

    manifest_csv_path = os.path.join(PACKAGE_DIR, "FILE_MANIFEST.csv")
    with open(manifest_csv_path, "w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=["Path", "SizeBytes", "SHA256"])
        writer.writeheader()
        writer.writerows(manifest_rows)

    manifest_sha_path = os.path.join(PACKAGE_DIR, "FILE_MANIFEST.sha256")
    with open(manifest_sha_path, "w", encoding="utf-8") as f:
        f.writelines(sha256_lines)

    # 6. Create ZIP archive
    if os.path.exists(ZIP_PATH):
        os.remove(ZIP_PATH)

    with zipfile.ZipFile(ZIP_PATH, "w", zipfile.ZIP_DEFLATED) as zipf:
        for root, dirs, files in os.walk(PACKAGE_DIR):
            dirs.sort()
            for file in sorted(files):
                full_path = os.path.join(root, file)
                rel_path = os.path.relpath(full_path, os.path.dirname(PACKAGE_DIR))
                zipf.write(full_path, rel_path)

    zip_hash = sha256_file(ZIP_PATH)
    zip_size = os.path.getsize(ZIP_PATH)
    print(f"Package created: {PACKAGE_DIR}")
    print(f"ZIP created: {ZIP_PATH} ({zip_size} bytes, SHA-256: {zip_hash})")

if __name__ == "__main__":
    main()
