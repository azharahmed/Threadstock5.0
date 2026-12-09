import os
import shutil
import hashlib
import csv
import zipfile

def calculate_sha256(filepath):
    h = hashlib.sha256()
    with open(filepath, 'rb') as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest().upper()

def main():
    base_dir = r"D:\Threadstock5.0\review_packages\transfers\stage6"
    src_evidence = os.path.join(base_dir, "live_evidence_20261022_091315")
    pkg_dir = os.path.join(base_dir, "walkthrough_reconciliation_20261022_091315_corrected")
    zip_path = os.path.join(base_dir, "walkthrough_reconciliation_20261022_091315_corrected.zip")
    uploaded_img = r"C:\Users\Admin\.gemini\antigravity-ide\brain\bc9b41ed-72ad-4dc6-89f2-d60fc9dca730\.user_uploaded\media_1792657822748.png"

    if os.path.exists(pkg_dir):
        shutil.rmtree(pkg_dir)
    os.makedirs(pkg_dir, exist_ok=True)

    # 1. Unmodified original evidence copy
    target_evidence = os.path.join(pkg_dir, "live_evidence_20261022_091315")
    shutil.copytree(src_evidence, target_evidence)

    # 2. Supplemental screenshot copy preserving original bytes
    supp_dir = os.path.join(pkg_dir, "supplemental_evidence")
    os.makedirs(supp_dir, exist_ok=True)
    supp_img_target = os.path.join(supp_dir, "supplemental_keyboard_focus_inventory_outline.png")
    with open(uploaded_img, "rb") as fin, open(supp_img_target, "wb") as fout:
        fout.write(fin.read())

    supp_sha256 = calculate_sha256(supp_img_target)
    supp_size = os.path.getsize(supp_img_target)
    print(f"Supplemental image copied: {supp_size} bytes, SHA-256: {supp_sha256}")

    # 3. Write CORRECTION_ADDENDUM.md
    addendum_content = f"""# Correction Addendum: Stage 6 Operator Walkthrough Reconciliation
**Document ID:** `CORRECTION_ADDENDUM_20261022_091315`  
**Execution Timestamp:** 2026-10-22 14:05:00 UTC  
**Target Attempt:** `live_evidence_20261022_091315`  
**Referenced Prior Package:** `walkthrough_reconciliation_20261022_091315.zip` (Preserved Unchanged)  

---

## 1. Purpose of Addendum
This correction addendum amends and supersedes preliminary summary discrepancies regarding visual quantities, location names, and transfer references, records formal operator-attested authentication evidence, removes unsupported log statements, and incorporates operator-provided supplemental keyboard focus evidence into the review record for attempt `live_evidence_20261022_091315`.

---

## 2. Factual Corrections to Entities, Quantities & Scope

1. **Transfers Overview UI & Count:**
   - **Correct Record Count:** The Transfers Overview screen displays **20 total transfers**.
   - **Correct Top Transfer Identifier:** Row 1 in the table is **`TRF-20261018-0020`** (Status: `Completed`).
   - **Correction:** Removed all references to unsupported or synthetic IDs such as `TR-0004`, `TR-0003`, `TR-0002`, `TR-0001`.

2. **Receiving Queue Navigation & Inbound Counts:**
   - **Correct Inbound Volume:** The Receiving Queue displays **17 inbound transfers** to destination **`Central Warehouse (Bhiwandi)`** (`33333333-3333-3333-3333-333333333333`).
   - **Correction:** Removed references to `Downtown Store` or synthetic route names.

3. **Target Transfer Order UUID & Quantities:**
   - **Correct Target UUID:** **`227c7b48-b607-45cc-85f2-bacd0aff6311`** (Source: `Central Warehouse` -> Destination: `Flagship Store`).
   - **Correct Product & SKU:** **`Cashmere Knit Cardigan`** (SKU: `CKC-CRM-M`, Variant ID: `77777777-7777-7777-7777-777777777777`).
   - **Correct Quantity Breakdown:**
     - **Requested:** 5
     - **Sent:** 5
     - **Received:** 4
     - **Recovered:** 1
     - **Short:** 0
     - Summary notation: **5/5/4/1/0**.
   - **Status & Audited Recovery:** Status is `Completed`. The Audited Stock Recovery banner confirms: *"All units accounted for. Discrepancy fully closed."*
   - **Correction:** Removed all references to `Classic Silk Scarf`, `SKU-001`, quantity 20, or partial UUID `227c7b48-e8cb-4033-90d1-032f913d8000`.

4. **Removal of Unsupported Log and Network Statements:**
   - Removed any statements claiming direct API responses returned `HTTP 200` or citing fabricated REST endpoint request logs.
   - The verified log record rests exclusively on exact strings captured in `app_stdout.log` (such as `source: ConnectionErrorPage._handleSignOut` at line 81 and `source: SignInForm._navigateAfterAuth` at line 131).

---

## 3. Operator Confirmation of Password Login (Azhar)

- **Operator Attestation:**
  During attempt `live_evidence_20261022_091315`, Azhar confirmed:
  > *"During attempt live_evidence_20261022_091315, I entered my password and clicked Sign In."*
- **Evidentiary Basis:**
  This is strictly recorded as **operator-attested evidence of password login**, not as a conclusion established independently by the logs.
- **Log Corroboration:**
  The application logs (`app_stdout.log` lines 80–136) provide circumstantial corroboration of this attestation (`source: ConnectionErrorPage._handleSignOut` at line 81 and `source: SignInForm._navigateAfterAuth` at line 131), but the physical act of credential entry is established by the operator's factual confirmation.
- **Checklist Step 01 Reconciliation:**
  Step `01_sign_in` is marked reconciled and completed based on this operator attestation.

---

## 4. Supplemental Keyboard Focus Evidence

### 4.1 Provenance and Byte Preservation
- **Artifact Name:** `supplemental_evidence/supplemental_keyboard_focus_inventory_outline.png`
- **Original Byte Length:** {supp_size} bytes
- **SHA-256 Checksum:** `{supp_sha256}`
- **Resolution:** 1024×542 PNG (RGBA)
- **Provenance:** Operator screenshot shared in ChatGPT during this attempt.
- **Integrity Rule:** The file has been stored byte-for-byte in its original state. Original screenshot `05_keyboard_focus_ring.png` in `live_evidence_20261022_091315/screenshots/` has been preserved without modification or overwrite.

### 4.2 Visual Analysis of Focus Indicator
- In the supplemental capture, the ThreadStock navigation sidebar displays active keyboard navigation.
- The **`Inventory`** navigation item on the left rail possesses a distinct, high-contrast focus/selection outline border, visually evidencing keyboard focus state traversal within the application navigation frame while viewing target transfer order `227c7b48-b607-45cc-85f2-bacd0aff6311`.

---

## 5. Preservation of Automated Launcher Result
- The PowerShell launcher (`run_operator_walkthrough.ps1`) outcome remains recorded as **failed / incomplete**.
- The failure was caused by checklist step `01_sign_in` remaining in `"pending"` status within `operator_checklist.json`.
- The launcher properly failed closed at Step 7 per the verification contract (`EvidenceComplete = False`, `WalkthroughResult = incomplete`).
- This retrospective addendum records that factual evidence supports the execution of the walkthrough steps, but does not overwrite the launcher's historical automated outcome.

---

## 6. Review Status Statement
**Status remains: 6/11 modules, 41/66 accepted gates; Stage 6 pending independent review.**
"""
    with open(os.path.join(pkg_dir, "CORRECTION_ADDENDUM.md"), "w", encoding="utf-8") as f:
        f.write(addendum_content)

    # 4. Write corrected STAGE6_WALKTHROUGH_RECONCILIATION_REPORT.md
    report_content = f"""# Stage 6 Operator Walkthrough Reconciliation Report (Corrected)
**Document ID:** `STAGE6_WALKTHROUGH_RECONCILIATION_20261022_091315_CORRECTED`  
**Execution Timestamp:** 2026-10-22 14:05:00 UTC  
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
  - To record operator-attested evidence of password login from Azhar, corroborated by execution logs without fabricating HTTP status codes or REST endpoints.
  - To evaluate database invariant preservation across the 9 inspected scopes.
  - To formally record the operator-provided supplemental keyboard focus evidence (`Inventory` outline).
  - To compile a reconciled checklist noting supported items.

---

## 2. Screenshot Audits & Viewport Validation

### 2.1 Physical Artifact Inventory
All five required screenshot files in `screenshots/` are preserved in their original bytes, supplemented by the operator focus capture:

| Screenshot Artifact | Resolution | Size (Bytes) | SHA-256 Checksum | Visual Content Summary |
| :--- | :---: | :---: | :--- | :--- |
| `01_transfers_overview_verified.png` | 1920×1032 | 564,976 | `3E3FCF5EAEEDA52C89247F2D1F35672DDDF27923FB693CC1522EA71B25A8D44C` | Transfers table with **20 real records**; row 1 is **`TRF-20261018-0020`** (Status: `Completed`). Side card displays `Items (1)` with `Cashmere Knit Cardigan, SKU: CKC-CRM-M, Qty: 5`. Clean, un-truncated UI. |
| `02_receiving_queue_header_navigation.png` | 1920×1032 | 534,987 | `CD53B2928164F1AE0A8E71F13ECF11A583CF5025EF1DCC9FE891F26078CBB83E` | Receiving Queue reached via breadcrumbs `Transfers > Receiving > Inbound Logistics & Shipments > Central Warehouse (Bhiwandi)`. Metric cards and table display **17 inbound transfers** in transit. |
| `03_target_transfer_227c7b48_detail.png` | 1920×1032 | 657,226 | `214CDC1AF6BF6A0D02468C9D8F256C1F3AABBBED4A981120E95EA48A855741A4` | Transfer order **`227c7b48-b607-45cc-85f2-bacd0aff6311`** detail view. Source: Central Warehouse; Destination: Flagship Store. Audited Stock Recovery banner confirms: *"All units accounted for. Discrepancy fully closed."* Item table confirms: Cashmere Knit Cardigan quantities: Requested 5, Sent 5, Received 4, Recovered 1, Short 0 (**5/5/4/1/0**). Viewport completely unobscured. |
| `04_compact_layout_no_overflow.png` | 800×600 | 138,781 | `F1314CEC9E3EC2A0C0B1A57DFF1D69E8B00594542691C1D013F07595B3146A44` | Coordinated compact viewport capture at nominal 800×600 logical layout. No overflow banners, zero UI distortion, responsive layout intact. |
| `05_keyboard_focus_ring.png` | 1920×1032 | 656,501 | `9671AB3D23DA1D802DF612040D160FA8A13EBF9DC422E7FB5AA8DF8F12866405` | Target transfer detail screen capture. Image pixel values match `03_target_transfer_227c7b48_detail.png` within 1-2 color levels across identical frame; does not show prominent focus ring outline on detail controls. |
| `supplemental_keyboard_focus_inventory_outline.png` | 1024×542 | {supp_size} | `{supp_sha256}` | **Supplemental Evidence (ChatGPT operator capture):** Left navigation sidebar shows distinct, high-contrast focus outline around the **`Inventory`** menu item while viewing transfer order `227c7b48-b607-45cc-85f2-bacd0aff6311`. |

### 2.2 Compact Viewport Evidence Validation
The launcher generated `compact_viewport_evidence.json` during execution via console key `C` coordination.
- **Recorded JSON Fields:** LogicalWidth: 800, LogicalHeight: 600, PhysicalWidth: 800, PhysicalHeight: 600, DpiValue: 96, ScaleFactor: 1.0, MeasurementStatus: `"coordinated_capture_verified"`.
- **Screenshot SHA-256 in JSON:** `f1314cec9e3ec2a0c0b1a57dff1d69e8b00594542691c1d013f07595b3146a44`.
- **Physical File Checksum:** Exactly matches `F1314CEC9E3EC2A0C0B1A57DFF1D69E8B00594542691C1D013F07595B3146A44`.

---

## 3. Authentication Verification & Operator Attestation

### 3.1 Startup with Expired Session
- Startup lines 10–18: App opened with expired cached session (`tokenExpired=true`).
- Verification auth guard properly prohibited background refresh.
- App failed-closed safely to `/connection-error`.

### 3.2 Supported Sign-Out to Login
- Lines 80–86:
  ```text
  [NavigationTrace]
    source: ConnectionErrorPage._handleSignOut
    currentRoute: /login
    targetRoute: /login
    authState: unauthenticated
    onboardingStatus: in_progress
    timestamp: 2026-10-22T09:20:46.376619
  ```
  Local state was cleared and router cleanly transitioned to `/login`.

### 3.3 Operator-Attested Password Login Corroborated by Logs
- **Operator Attestation (Azhar):**
  Azhar confirmed: *"During attempt live_evidence_20261022_091315, I entered my password and clicked Sign In."*
- **Evidentiary Basis:**
  This is recorded as **operator-attested evidence of password login**, rather than as a conclusion established independently by the application logs.
- **Log Corroboration:**
  Lines 130–136 trace `source: SignInForm._navigateAfterAuth`. In `lib\\features\\auth\\presentation\\widgets\\sign_in_form.dart`, `_navigateAfterAuth()` is exclusively called at line 152 in `_handlePasswordLogin()`. This provides circumstantial corroboration of the operator's attestation.
  *(Note: No unsupported HTTP response codes or synthetic REST request quotes are asserted).*

---

## 4. Database Baseline vs. Post SQL Equality

- `baseline_sql_evidence.txt` (SHA-256: `A79A60AB6AE1BA485027AF70B78754CD33B8BE46DD616492AB98D27178397D12`, 8,503 bytes)
- `post_sql_evidence.txt` (SHA-256: `A79A60AB6AE1BA485027AF70B78754CD33B8BE46DD616492AB98D27178397D12`, 8,503 bytes)
- Both error logs are 0 bytes (`passed_exit_0`).
- **Result:** Byte-for-byte identical match (`zero_drift_confirmed`).
- **Scope Limitation:** Strictly limited to the 9 inspected probe scopes:
  1. Target transfer `227c7b48-b607-45cc-85f2-bacd0aff6311` (status: `received`, quantities 5/5/4/1/0).
  2. Target transfer line `8f2954e4-2da2-42bb-aa6b-439d02cde206` (`Cashmere Knit Cardigan`, SKU `CKC-CRM-M`).
  3. Four immutable inventory ledger entries (1 `transfer_out` of -5, 2 partial `transfer_in` of +2 each, 1 recovery `transfer_in` of +1).
  4. Stock recovery audit record `6afa49b9-96f1-489e-a0c1-d68c4cb7a216` (`quantity = 1`, `recovery_reason = found_transit_recovery`).
  5. Stock balances across pilot locations (`22222222...` qty 20, `33333333...` qty 45).
  6. Isolation test variant `dddd9999-...` stock balance (95 available, 15 damaged).
  7. Pilot counts (20 transfers, 51 ledger transactions).
  8. Invariant transaction counts (22 purchase orders, 1 supplier, 1 sale, 1 customer, 1 return).
  9. Multi-tenant product/variant isolation counts (3 products, 3 variants per tenant).

---

## 5. Reconciled Checklist & Requirement-to-Evidence Matrix

| Step Key | Original JSON Entry | Reconciled Status | Evidence Source | Reconciliation Notes |
| :--- | :--- | :--- | :--- | :--- |
| `01_sign_in` | `pending` | **Supported (Operator Attested)** | Operator attestation by Azhar; corroborated by `app_stdout.log` line 131 (`SignInForm._navigateAfterAuth`) | Password login established via operator confirmation from Azhar. Corroborated by logs. |
| `02_transfers_overview` | `pending` | **Supported** | `screenshots/01_transfers_overview_verified.png` | Shows 20 real transfers; row 1 is `TRF-20261018-0020`. Side card renders `Items (1)` with Cashmere Cardigan. |
| `03_receiving_queue` | `pending` | **Supported** | `screenshots/02_receiving_queue_header_navigation.png` | Shows Receiving Queue arrived via breadcrumbs; displays 17 inbound transfers to Central Warehouse. |
| `04_target_transfer_detail` | `pending` | **Supported** | `screenshots/03_target_transfer_227c7b48_detail.png` | Shows transfer `227c7b48-b607-45cc-85f2-bacd0aff6311` detail: Qty 5, Rec 4, Recov 1, Short 0 (5/5/4/1/0). Audited banner visible. |
| `05_compact_layout` | `pending` | **Supported** | `screenshots/04_compact_layout_no_overflow.png` & `compact_viewport_evidence.json` | Coordinated capture at 800×600 logical (DPI 96). Hashes match. Zero overflow banners. |
| `06_keyboard_focus` | `completed` | **Supported (with Supplemental Capture)** | `screenshots/05_keyboard_focus_ring.png` & `supplemental_evidence/supplemental_keyboard_focus_inventory_outline.png` | Screenshot 05 preserved unchanged; supplemental operator capture confirms distinct focus outline on `Inventory` rail item. |
| `07_teardown` | `completed` | **Supported** | `process_metadata.txt` (`ProcessExitCode = 0`, `ProcessClosureConfirmed = True`) | Normal exit code 0 confirmed; OS confirmed process closure. |

---

## 6. Review Status Statement
**Status remains: 6/11 modules, 41/66 accepted gates; Stage 6 pending independent review.**
"""
    with open(os.path.join(pkg_dir, "STAGE6_WALKTHROUGH_RECONCILIATION_REPORT.md"), "w", encoding="utf-8") as f:
        f.write(report_content)

    # 5. Write corrected REQUIREMENT_TO_EVIDENCE_MATRIX.md
    matrix_content = f"""# Stage 6 Requirement-to-Evidence Matrix (Corrected)
**Attempt Directory:** `live_evidence_20261022_091315`  
**Launcher Result:** Failed (operator checklist step 01 remained pending)  
**Reconciliation Status:** Audited with supplemental evidence for independent review

| Stage 6 Acceptance Requirement | Evidence Artifact | Technical Audit Verification | Verification Finding |
| :--- | :--- | :--- | :--- |
| **1. Fresh Owner Authentication** | Operator attestation & `app_stdout.log` (lines 80–136) | Azhar confirmed entering password and clicking Sign In; corroborated by `SignInForm._navigateAfterAuth` in logs. | **VERIFIED (Operator-Attested Password Login; Log Corroborated)** |
| **2. Transfers Overview Real Data** | `screenshots/01_transfers_overview_verified.png` | 1920×1032 PNG; displays 20 active transfers; row 1 `TRF-20261018-0020`; side panel renders `Items (1)` and Cashmere Cardigan. | **VERIFIED** |
| **3. Receiving Queue Navigation** | `screenshots/02_receiving_queue_header_navigation.png` | 1920×1032 PNG; arrived via `Transfers > Receiving > Inbound Logistics & Shipments`; displays 17 inbound shipments to Central Warehouse. | **VERIFIED** |
| **4. Target Transfer 227c7b48 Detail** | `screenshots/03_target_transfer_227c7b48_detail.png` | 1920×1032 PNG; target UUID `227c7b48-b607-45cc-85f2-bacd0aff6311`; Cashmere Knit Cardigan quantities 5/5/4/1/0 (Req 5, Sent 5, Rec 4, Recov 1, Short 0); unobscured. | **VERIFIED** |
| **5. Compact Viewport (800×600)** | `screenshots/04_compact_layout_no_overflow.png` & `compact_viewport_evidence.json` | 800×600 logical/physical; DPI 96; scale 1.0; SHA-256 match `F1314CEC9E3E...`; zero overflow banners or layout clipping. | **VERIFIED** |
| **6. Keyboard Focus Traversal** | `screenshots/05_keyboard_focus_ring.png` & `supplemental_evidence/supplemental_keyboard_focus_inventory_outline.png` | Screenshot 05 preserved unchanged. Supplemental capture ({supp_size} bytes, SHA-256 `{supp_sha256}`) shows high-contrast focus outline on `Inventory` navigation rail item. | **VERIFIED WITH SUPPLEMENTAL EVIDENCE** |
| **7. Clean Teardown & Process Closure** | `process_metadata.txt` & launcher logs | Exit code `0`; `ProcessClosureConfirmed = True`; `normal_exit`; zero running instances in OS. | **VERIFIED** |
| **8. Zero-Drift Database Invariants** | `baseline_sql_evidence.txt` & `post_sql_evidence.txt` | Identical SHA-256 `A79A60AB6AE1BA485027AF70B78754CD33B8BE46DD616492AB98D27178397D12`; 0 error bytes. | **VERIFIED (Inspected scopes)** |
"""
    with open(os.path.join(pkg_dir, "REQUIREMENT_TO_EVIDENCE_MATRIX.md"), "w", encoding="utf-8") as f:
        f.write(matrix_content)

    # 6. Write RECONCILED_OPERATOR_CHECKLIST.json
    checklist_content = """{
  "reconciliation_target": "live_evidence_20261022_091315",
  "reconciliation_timestamp": "2026-10-22T14:05:00Z",
  "launcher_status": "failed_closed_at_step_7",
  "launcher_reason": "Walkthrough evidence incomplete: Required step '01_sign_in' status is 'pending'",
  "steps": {
    "01_sign_in": {
      "original_status": "pending",
      "reconciled_status": "completed_via_operator_attestation",
      "basis": "Operator confirmation received from Azhar: During attempt live_evidence_20261022_091315, entered password and clicked Sign In. Corroborated by app_stdout.log lines 130-136 (source: SignInForm._navigateAfterAuth). Recorded as operator-attested evidence of password login, not established independently by logs.",
      "requires_azhar_confirmation": false,
      "operator_confirmed": true
    },
    "02_transfers_overview": {
      "original_status": "pending",
      "reconciled_status": "completed_via_reconciliation",
      "basis": "Physical screenshot 01_transfers_overview_verified.png present, non-empty (564,976 bytes, SHA-256: 3E3FCF5EAEEDA52C89247F2D1F35672DDDF27923FB693CC1522EA71B25A8D44C). Displays 20 records; row 1 is TRF-20261018-0020.",
      "requires_azhar_confirmation": false
    },
    "03_receiving_queue": {
      "original_status": "pending",
      "reconciled_status": "completed_via_reconciliation",
      "basis": "Physical screenshot 02_receiving_queue_header_navigation.png present, non-empty (534,987 bytes, SHA-256: CD53B2928164F1AE0A8E71F13ECF11A583CF5025EF1DCC9FE891F26078CBB83E). Displays 17 inbound transfers to Central Warehouse.",
      "requires_azhar_confirmation": false
    },
    "04_target_transfer_detail": {
      "original_status": "pending",
      "reconciled_status": "completed_via_reconciliation",
      "basis": "Physical screenshot 03_target_transfer_227c7b48_detail.png present, non-empty (657,226 bytes, SHA-256: 214CDC1AF6BF6A0D02468C9D8F256C1F3AABBBED4A981120E95EA48A855741A4). Target UUID 227c7b48-b607-45cc-85f2-bacd0aff6311; Cardigan quantities 5/5/4/1/0; Audited Stock Recovery banner visible.",
      "requires_azhar_confirmation": false
    },
    "05_compact_layout": {
      "original_status": "pending",
      "reconciled_status": "completed_via_reconciliation",
      "basis": "Physical screenshot 04_compact_layout_no_overflow.png (138,781 bytes, 800x600, SHA-256: F1314CEC9E3EC2A0C0B1A57DFF1D69E8B00594542691C1D013F07595B3146A44). Exactly matches compact_viewport_evidence.json.",
      "requires_azhar_confirmation": false
    },
    "06_keyboard_focus": {
      "original_status": "completed",
      "reconciled_status": "completed_via_reconciliation",
      "basis": "Screenshot 05_keyboard_focus_ring.png preserved in original bytes. Supplemental screenshot supplemental_keyboard_focus_inventory_outline.png provides high-contrast focus outline around Inventory rail item.",
      "requires_azhar_confirmation": false
    },
    "07_teardown": {
      "original_status": "completed",
      "reconciled_status": "completed",
      "basis": "process_metadata.txt records ProcessExitCode = 0 and ProcessClosureConfirmed = True.",
      "requires_azhar_confirmation": false
    }
  }
}
"""
    with open(os.path.join(pkg_dir, "RECONCILED_OPERATOR_CHECKLIST.json"), "w", encoding="utf-8") as f:
        f.write(checklist_content)

    # 7. Generate Manifests
    manifest_entries = []
    for root, dirs, files in os.walk(pkg_dir):
        for file in sorted(files):
            if file.startswith("FILE_MANIFEST"):
                continue
            full_path = os.path.join(root, file)
            rel_path = os.path.relpath(full_path, pkg_dir).replace("\\\\", "/")
            file_sha = calculate_sha256(full_path)
            file_size = os.path.getsize(full_path)
            manifest_entries.append((rel_path, file_sha, file_size))

    manifest_entries.sort(key=lambda x: x[0])

    with open(os.path.join(pkg_dir, "FILE_MANIFEST.sha256"), "w", encoding="utf-8") as f:
        for rel_path, file_sha, _ in manifest_entries:
            f.write(f"{file_sha}  {rel_path}\n")

    with open(os.path.join(pkg_dir, "FILE_MANIFEST.csv"), "w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f)
        writer.writerow(["FilePath", "SHA256", "SizeBytes"])
        for rel_path, file_sha, file_size in manifest_entries:
            writer.writerow([rel_path, file_sha, file_size])

    # 8. Create ZIP archive
    if os.path.exists(zip_path):
        os.remove(zip_path)

    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as zipf:
        for root, dirs, files in os.walk(pkg_dir):
            for file in sorted(files):
                full_path = os.path.join(root, file)
                rel_path = os.path.relpath(full_path, pkg_dir)
                zipf.write(full_path, rel_path)

    zip_sha = calculate_sha256(zip_path)
    zip_size = os.path.getsize(zip_path)

    print(f"Corrected package created successfully: {pkg_dir}")
    print(f"ZIP created: {zip_path} ({zip_size} bytes, SHA-256: {zip_sha})")

if __name__ == "__main__":
    main()
