import os
import shutil
import hashlib
import zipfile
import csv

BASE_DIR = r"D:\Threadstock5.0"
ATTEMPT_DIR = os.path.join(BASE_DIR, "review_packages", "transfers", "stage6", "live_evidence_20261021_234246")
PACKAGE_DIR = os.path.join(BASE_DIR, "review_packages", "transfers", "stage6", "walkthrough_reconciliation_20261021_234246")
ZIP_PATH = os.path.join(BASE_DIR, "review_packages", "transfers", "stage6", "walkthrough_reconciliation_20261021_234246.zip")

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
    dest_attempt_dir = os.path.join(PACKAGE_DIR, "live_evidence_20261021_234246")
    shutil.copytree(ATTEMPT_DIR, dest_attempt_dir)

    # 2. Write STAGE6_WALKTHROUGH_RECONCILIATION_REPORT.md
    report_content = """# Stage 6 Operator Walkthrough Reconciliation & Diagnostic Report
**Document ID:** `STAGE6_WALKTHROUGH_RECONCILIATION_20261021_234246`  
**Execution Timestamp:** 2026-10-22 00:38:34 UTC  
**Target Release Binary:** `D:\\Threadstock5.0\\build\\windows\\x64\\runner\\Release\\threadstock.exe`  
**Process Audited:** PID 11468 (Launched: 2026-10-21 23:42:46, Closed: 2026-10-22 00:38:34)  
**Evidence Source:** `D:\\Threadstock5.0\\review_packages\\transfers\\stage6\\live_evidence_20261021_234246`  
**Overall Acceptance Gate:** **STAGE 6 NOT ACCEPTED (PENDING)**  
**Platform Status:** 6/11 modules complete, 41/66 gates accepted.

---

## 1. Process Closure, Launcher Metadata & Database Integrity Verification

### 1.1 Process Lifecycle & Launcher Metadata
- **Process Status:** Process PID 11468 terminated normally with exit code `0`.
- **Termination Classification:** `normal_exit` (`TerminationAttempted = False`, `TerminationAttemptType = none`, `TerminationResult = none`, `ProcessClosureConfirmed = True`).
- **Main Window Handle:** `2362970` (Title: `ThreadStock`, `IsWindowVisible = True`).
- **Startup Metrics:** Physical: 1424x861, DPI: 96, Scale: 1, Logical: 1424x861.
- **Compact Metrics:** `Unavailable` (not captured during this run).
- **Post-Probe Execution:** `passed_exit_0`. The PowerShell launcher executed post-execution read-only probes cleanly after process exit.
- **Walkthrough Result:** `incomplete` (missing screenshots; walkthrough interrupted by auth blocker).
- **OS Process State:** Confirmed via OS query that PID 11468 is completely terminated and no orphaned ThreadStock instances remain.

### 1.2 Baseline vs. Post SQL Integrity Verification
- **Evidence Files:**
  - `baseline_sql_evidence.txt` (SHA-256: `A79A60AB6AE1BA485027AF70B78754CD33B8BE46DD616492AB98D27178397D12`, 8,503 bytes)
  - `post_sql_evidence.txt` (SHA-256: `A79A60AB6AE1BA485027AF70B78754CD33B8BE46DD616492AB98D27178397D12`, 8,503 bytes)
  - `baseline_sql_error.txt` & `post_sql_error.txt` (0 bytes, exit code clean `0`).
- **Comparison Result:** Identical byte-for-byte SHA-256 match (`zero_drift_confirmed`).
- **Inspected Database Scopes:**
  1. Target transfer `227c7b48-b607-45cc-85f2-bacd0aff6311` (Status: `received`, 1 line item, 5 requested/sent, 4 received, 1 recovered, 0 short).
  2. Target transfer line `8f2954e4-2da2-42bb-aa6b-439d02cde206` (`Cashmere Knit Cardigan`, SKU `CKC-CRM-M`).
  3. Target inventory ledger rows (4 immutable ledger rows: 1 `transfer_out` of -5 units, 2 partial `transfer_in` of +2 units each, 1 transit recovery `transfer_in` of +1 unit).
  4. Target stock recovery audit record `6afa49b9-96f1-489e-a0c1-d68c4cb7a216` (`quantity = 1`, `recovery_reason = found_transit_recovery`).
  5. Stock balances across pilot locations (`22222222-...` available 20, damaged 0; `33333333-...` available 45, damaged 0).
  6. Pilot isolated test variant `dddd9999-...` stock balance (95 available, 15 damaged).
  7. Pilot transfer counts (20 transfers, 51 ledger transactions).
  8. Invariant transaction counts (22 purchase orders, 1 supplier, 1 sale, 1 customer, 1 sale return).
  9. Multi-tenant catalog isolation (3 products and 3 variants in pilot business `11111111-...`; 3 products and 3 variants in isolation tenant).
- **Scope Limitation:** Database zero-drift is attested **strictly and exclusively** within the 9 inspected probe query scopes defined above. Non-probed tables or schema elements are outside this conclusion.

---

## 2. Screenshot Inventory & Cross-System Search

### 2.1 Attempt Directory Screenshot Inventory
All 5 required walkthrough screenshots were **missing** from `live_evidence_20261021_234246\\screenshots`:
| Required Artifact Filename | Description | Status in Attempt Folder |
| :--- | :--- | :--- |
| `01_transfers_overview_verified.png` | Transfers overview list with real data | **MISSING** (0 bytes / absent) |
| `02_receiving_queue_header_navigation.png` | Receiving Queue reached via breadcrumbs | **MISSING** (0 bytes / absent) |
| `03_target_transfer_227c7b48_detail.png` | Detail view of transfer `227c7b48-...` | **MISSING** (0 bytes / absent) |
| `04_compact_layout_no_overflow.png` | Compact window 800x600 layout | **MISSING** (0 bytes / absent) |
| `05_keyboard_focus_ring.png` | Accessible focus outline on navigation/controls | **MISSING** (0 bytes / absent) |

### 2.2 Investigation of External Locations
- **Search Scope:** Recursively scanned `D:\\Threadstock5.0`, `C:\\Users\\Admin\\Pictures\\Screenshots`, `C:\\Users\\Admin\\Desktop`, `C:\\Users\\Admin\\Downloads`, and `%TEMP%`.
- **Findings:**
  - **No walkthrough screenshots** from this attempt were saved to alternate local directories.
  - An ephemeral system temp image (`C:\\Users\\Admin\\AppData\\Local\\Temp\\87b7f96f-efb3-449b-b32d-5cad5aeca95e.png`, 28,554 bytes, written at 12:38:42 AM after process exit) was inspected and determined to be an unrelated temporary file.
  - Historical screenshots from prior attempts (e.g. `live_evidence_20261021_143736`) were located in their historical archives, but in accordance with verification principles, **no historical screenshots were moved, overwritten, deleted, or substituted as current evidence**.

---

## 3. Root-Cause Analysis: Receiving Queue Auth Blocker

### 3.1 Startup Authentication Flow
Inspection of `app_stdout.log` (lines 10–15) reveals:
```text
[AuthService] onAuthStateChange event: AuthChangeEvent.initialSession
[AuthBootstrap] cachedSession=true
[AuthBootstrap] tokenExpired=false
[AuthBootstrap] validation=starting
[AuthBootstrap] validation=valid
[AppBootstrapService] Authenticated user active: b5859677-b28c-4154-8f10-444b2232770c
```
- **Distinction:** At startup, **no password login was executed**. The application successfully restored an existing, unexpired session from persistent disk cache (`cachedSession=true`, `tokenExpired=false`).
- Under verification rules, `allowSingleOwnerLogin = true` allows exactly one `/auth/v1/token?grant_type=password` request. Because the session was restored from disk, this password login allowance was **not consumed** at startup.

### 3.2 Elapsed Duration and Token Expiry
- The application process ran from `23:42:46` to `00:38:34`—an elapsed execution time of **55 minutes and 48 seconds**.
- Standard Supabase/GoTrue access tokens have a time-to-live (TTL) of 3,600 seconds (1 hour). Furthermore, because the session was restored from cache, the token's lifetime had already been partially elapsed before the app started.
- As the token's `expires_at` timestamp approached, the GoTrue client's automated refresh timer (`GoTrueClient._refreshAccessToken`) initiated an automatic refresh to ensure uninterrupted API access.
- At line 98 of `app_stdout.log`, the auth stream began reporting repeated errors:
```text
[AuthService] onAuthStateChange stream error: AuthRetryableFetchException(message: VERIFICATION AUTH GUARD: Token refresh is prohibited in verification mode., statusCode: null)
```

### 3.3 Receiving Queue Navigation Blocker
When the operator transitioned to Receiving Queue (`_TransfersPageState._transitionToMode` -> `_loadTransfers` -> `TransfersRepository.getTransfers` -> `TransfersRepository.fetchDirectTransfers`), Postgrest evaluated the session token for HTTP Authorization headers:
```text
[TransfersRepository] list_stock_transfers RPC error: AuthRetryableFetchException(message: VERIFICATION AUTH GUARD: Token refresh is prohibited in verification mode., statusCode: null)
[TransfersRepository] direct table query error: AuthRetryableFetchException(message: VERIFICATION AUTH GUARD: Token refresh is prohibited in verification mode., statusCode: null)
#0      GotrueFetch._handleRequest (package:gotrue/src/fetch.dart:190)
#1      GotrueFetch.request (package:gotrue/src/fetch.dart:141)
#2      GoTrueClient._refreshAccessToken.<anonymous closure> (package:gotrue/src/gotrue_client.dart:1405)
#3      RetryOptions.retry (package:supabase_common/src/retry.dart:52)
#4      GoTrueClient._refreshAccessToken (package:gotrue/src/gotrue_client.dart:1395)
#5      GoTrueClient._doRefresh (package:gotrue/src/gotrue_client.dart:1596)
#6      GoTrueClient._callRefreshToken.<anonymous closure> (package:gotrue/src/gotrue_client.dart:1571)
...
#0      PostgrestBuilder.then (package:postgrest/src/postgrest_builder.dart:694)
#1      TransfersRepository.fetchDirectTransfers (package:threadstock/features/transfers/data/transfers_repository.dart:150)
#2      TransfersRepository.getTransfers (package:threadstock/features/transfers/data/transfers_repository.dart:229)
#3      _TransfersPageState._loadTransfers (package:threadstock/features/transfers/presentation/pages/transfers_page.dart:249)
#4      _TransfersPageState._transitionToMode (package:threadstock/features/transfers/presentation/pages/transfers_page.dart:194)
[TransfersPage] Failed to load transfers: AuthRetryableFetchException(message: VERIFICATION AUTH GUARD: Token refresh is prohibited in verification mode., statusCode: null)
```

### 3.4 Verification Guard Enforcement
In `lib/core/network/verification_http_transport.dart` (lines 237–246):
```dart
if (grantParams.first != 'password') {
  if (grantParams.first == 'refresh_token') {
    throw const VerificationAuthBlockedException(
      'VERIFICATION AUTH GUARD: Token refresh is prohibited in verification mode.',
    );
  }
  throw VerificationAuthBlockedException(
    'VERIFICATION AUTH GUARD: Unsupported grant_type "${grantParams.first}". Only "password" is permitted.',
  );
}
```
- **Confirmed Expiry vs. Other Triggers:**
  The trigger was **genuine session token expiration** resulting from the passage of time on an aged/restored token during a ~56-minute execution window. It was NOT an unhandled navigation route, NOT an unauthorized RPC, and NOT a malformed query.
- The verification guard functioned exactly as specified: it prohibited unattended token refresh via `grant_type=refresh_token`. Because no token refresh is permitted, all subsequent authenticated network calls failed with `AuthRetryableFetchException`.

---

## 4. Operator Checklist Evidenced Reconciliation

The original `operator_checklist.json` in the attempt directory is preserved with its original entries. The authoritative reconciled status based on verified execution logs is as follows:

| Step Key | Original Checklist Entry | Evidenced Execution Result | Reconciliation Notes |
| :--- | :--- | :--- | :--- |
| `01_sign_in` | `pending` | **Session Restored** | App restored cached session; no fresh sign-in performed. |
| `02_transfers_overview` | `pending` | **Pending / Unperformed** | Not evidenced in logs or screenshots. |
| `03_receiving_queue` | `pending` | **BLOCKED** | Operator reached navigation transition; blocked by auth guard token refresh prohibition. |
| `04_target_transfer_detail` | `pending` | **Pending / Unperformed** | Blocked downstream of step 03; unevidenced. |
| `05_compact_layout` | `pending` | **Pending / Unperformed** | Compact metrics unavailable; unevidenced. |
| `06_keyboard_focus` | `pending` | **Pending / Unperformed** | Focus testing unevidenced. |
| `07_teardown` | `completed` | **COMPLETED** | Verified via OS exit code `0` and confirmed process termination. |

---

## 5. Smallest Next-Attempt Procedure (Unchanged Verification Guards)

The verification guard is working correctly and will **not** be modified. The next attempt will use existing supported authentication behavior:

### Why It Failed & How to Ensure Sufficient Session Time
1. **The Core Issue:** Restoring a stale/aged session from disk leaves inadequate token validity time before the 1-hour expiration triggers gotrue's auto-refresh, which the guard intentionally rejects.
2. **The Supported Mechanism:** `VerificationHttpTransport` explicitly permits **one fresh password login** (`grant_type=password`) for `owner@pilot.local`. A fresh password login issues a brand-new JWT valid for a full 3,600 seconds (60 minutes).
3. **The Protocol:**
   - At the beginning of the next attempt, if the application opens into an existing restored session, the operator should click **"Sign out and return to login"** (or use the sign-out action).
   - Enter `owner@pilot.local` credentials and sign in.
   - This fresh login establishes a full 60-minute token window, completely eliminating the need for token refresh during the walkthrough.
   - Complete the walkthrough promptly (standard walkthrough takes 5–10 minutes).

### Saving Evidence into the Correct Attempt Directory
1. When `tool\\run_operator_walkthrough.ps1` starts, it creates a unique folder:
   `review_packages\\transfers\\stage6\\live_evidence_<timestamp>`
   and an empty `screenshots\\` subdirectory.
2. The launcher displays the exact absolute path in the console:
   `Target folder: D:\\Threadstock5.0\\review_packages\\transfers\\stage6\\live_evidence_<timestamp>\\screenshots`
3. The operator must save the 5 screenshots directly into that printed directory before closing the application:
   - `01_transfers_overview_verified.png`
   - `02_receiving_queue_header_navigation.png`
   - `03_target_transfer_227c7b48_detail.png`
   - `04_compact_layout_no_overflow.png` (press console key `C` or create trigger file)
   - `05_keyboard_focus_ring.png`
4. Update `operator_checklist.json` in the attempt directory, setting completed steps to `"completed"`.
5. Close the ThreadStock window normally to trigger clean teardown verification.

---

## 6. Package Checksums & Review Manifest

All reconciliation assets, original logs, evidence files, and manifests are compiled into:
`D:\\Threadstock5.0\\review_packages\\transfers\\stage6\\walkthrough_reconciliation_20261021_234246.zip`
"""
    with open(os.path.join(PACKAGE_DIR, "STAGE6_WALKTHROUGH_RECONCILIATION_REPORT.md"), "w", encoding="utf-8") as f:
        f.write(report_content)

    # 3. Write SCREENSHOT_INVENTORY.md
    inventory_content = """# Stage 6 Screenshot Inventory & Audit
**Attempt Directory:** `live_evidence_20261021_234246`  
**Inspected Date:** 2026-10-22 00:38:34 UTC  
**Launcher Requirement:** 5 mandatory non-empty PNG screenshots in `screenshots/`

| Filename | Mandatory Walkthrough Subject | Found in Attempt Dir | Found in External Dirs | Audit Finding & Disposition |
| :--- | :--- | :--- | :--- | :--- |
| `01_transfers_overview_verified.png` | Transfers overview table showing 20 active transfers with real data | NO (0 bytes) | NO | **MISSING:** Not captured before walkthrough interruption. |
| `02_receiving_queue_header_navigation.png` | Receiving Queue arrived via breadcrumbs, showing 17 inbound transfers | NO (0 bytes) | NO | **MISSING:** Walkthrough blocked by auth guard upon entering Receiving Queue. |
| `03_target_transfer_227c7b48_detail.png` | Detail view of target transfer `227c7b48-...` showing items, 5 sent, 4 received, 1 recovered, 0 short | NO (0 bytes) | NO | **MISSING:** Downstream check not reached due to auth blocker. |
| `04_compact_layout_no_overflow.png` | Native compact layout at 800x600 without overflow errors | NO (0 bytes) | NO | **MISSING:** Compact capture trigger not initiated. |
| `05_keyboard_focus_ring.png` | High-contrast focus outline ring on keyboard tab navigation | NO (0 bytes) | NO | **MISSING:** Keyboard focus traversal check unperformed. |

### Historical Screenshot Non-Reuse Policy
- Screenshots from previous attempt `live_evidence_20261021_143736` exist on disk, but in accordance with verification policy:
  - No historical screenshots have been copied, renamed, or reused in this attempt.
  - The `screenshots/` folder for `live_evidence_20261021_234246` remains truthfully empty.
"""
    with open(os.path.join(PACKAGE_DIR, "SCREENSHOT_INVENTORY.md"), "w", encoding="utf-8") as f:
        f.write(inventory_content)

    # 4. Write NEXT_ATTEMPT_PROCEDURE.md
    procedure_content = """# Stage 6 Smallest Next-Attempt Procedure
**Target Gate:** Stage 6 Tier B Operator Walkthrough  
**Target Binary:** `build\\windows\\x64\\runner\\Release\\threadstock.exe`  
**Guards Status:** Unchanged verification guards (`VerificationHttpTransport` remains active and strictly enforced).

---

## 1. Prerequisites & Clean State
1. Confirm Supabase local Docker container is running (`docker ps | grep supabase_db_threadstock`).
2. Ensure no leftover ThreadStock process instances are running in Windows (`Get-Process threadstock -ErrorAction SilentlyContinue`).
3. Note that the verification transport prohibits `refresh_token` requests. Therefore, testing requires a fresh access token with sufficient validity time.

---

## 2. Launch Walkthrough Script
Open a clean PowerShell console and execute:
```powershell
powershell.exe -ExecutionPolicy Bypass -File tool\\run_operator_walkthrough.ps1
```
The script will:
- Check for existing instances (must be clean).
- Create a new attempt folder: `review_packages\\transfers\\stage6\\live_evidence_<timestamp>\\`.
- Run read-only baseline SQL probes.
- Launch `threadstock.exe` in verification mode and verify window visibility (`IsWindowVisible = True`).

---

## 3. Fresh Authentication (Guaranteeing 60-Minute Validity)
To prevent the token refresh prohibition from blocking navigation:
1. When the ThreadStock window opens:
   - If the application automatically restores a previously cached session, click **"Sign out and return to login"**.
   - If the application opens directly to the Login screen, proceed immediately.
2. In the Login screen:
   - Enter email: `owner@pilot.local`
   - Enter password: `<pilot_owner_password>`
   - Click Sign In.
3. **Why this works:** The verification guard allows exactly **ONE** `grant_type=password` request to `/auth/v1/token`. Performing a fresh password login issues a brand-new JWT valid for 3,600 seconds (60 minutes). This guarantees that GoTrue will not attempt any prohibited token refreshes during the walkthrough.

---

## 4. Perform Walkthrough & Capture 5 Evidence Screenshots
Immediately after signing in (navigated to `/overview`):

### Step A: Transfers Overview
1. Navigate to **Transfers** in the left sidebar.
2. Confirm the transfers table displays real records (20 pilot transfers, row 1 is `TRF-20261018-0020`).
3. Capture full window screenshot and save as:
   `01_transfers_overview_verified.png`
   directly into the attempt's `screenshots\\` directory.

### Step B: Receiving Queue via Header Navigation
1. Click the header breadcrumb **"Receiving"** (or Receiving tab in Transfers header).
2. Confirm Receiving Queue loads with inbound shipments (17 inbound transfers, cards showing In Transit).
3. Capture full window screenshot and save as:
   `02_receiving_queue_header_navigation.png`
   directly into the attempt's `screenshots\\` directory.

### Step C: Target Transfer Detail
1. Locate and click target transfer `227c7b48-b607-45cc-85f2-bacd0aff6311` (`TRF-20261018-0020`).
2. Confirm detail cards: Requested 5, Sent 5, Received 4, Recovered 1, Short 0.
3. Confirm mutative action buttons ("Add Items", "Receive", etc.) are absent or disabled for this completed transfer.
4. Ensure no external desktop windows overlap or obscure the viewport.
5. Capture full window screenshot and save as:
   `03_target_transfer_227c7b48_detail.png`
   directly into the attempt's `screenshots\\` directory.

### Step D: Compact Layout Verification
1. Press console key **`C`** in the running PowerShell console (or create an empty file `trigger_compact_capture.txt` inside the `screenshots\\` folder).
2. The launcher script will coordinate capture of:
   `04_compact_layout_no_overflow.png`
   and record compact viewport measurements.

### Step E: Keyboard Focus Ring
1. Press `Tab` repeatedly to cycle focus across navigation elements.
2. Verify that focused controls render the visible outline ring (`navFocusBorderColor`).
3. Capture screenshot displaying the active focus ring and save as:
   `05_keyboard_focus_ring.png`
   directly into the attempt's `screenshots\\` directory.

---

## 5. Update Operator Checklist & Clean Teardown
1. Open `operator_checklist.json` in the current `live_evidence_<timestamp>\\` directory.
2. Update steps `01_sign_in` through `06_keyboard_focus` from `"pending"` to `"completed"`.
   (Leave `07_teardown` as `"pending"`—the launcher automatically updates it to `"completed"` upon confirmed process exit).
3. Close the ThreadStock application window normally (click the window close `X` button).
4. Observe the PowerShell console:
   - Confirms process exit with code `0`.
   - Validates all 5 screenshot files are present and non-empty.
   - Validates `operator_checklist.json`.
   - Runs post-execution SQL probes and confirms zero-drift (`zero_drift_confirmed`).
   - Reports successful walkthrough completion.
"""
    with open(os.path.join(PACKAGE_DIR, "NEXT_ATTEMPT_PROCEDURE.md"), "w", encoding="utf-8") as f:
        f.write(procedure_content)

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
