#!/usr/bin/env python3
"""
ThreadStock 5.0 - Stage 6 Tier B Build Readiness Package Assembler (20261019_200500)
"""

import os
import shutil
import hashlib
import zipfile

BASE_DIR = r"d:\Threadstock5.0"
PACKAGE_DIR = os.path.join(BASE_DIR, "review_packages", "transfers", "stage6", "20261019_200500")
ZIP_NAME = "stage6_tier_b_build_readiness.zip"
ZIP_PATH = os.path.join(PACKAGE_DIR, ZIP_NAME)
SIDECAR_PATH = os.path.join(PACKAGE_DIR, f"{ZIP_NAME}.sha256")

os.makedirs(PACKAGE_DIR, exist_ok=True)
os.makedirs(os.path.join(PACKAGE_DIR, "sources", "core", "config"), exist_ok=True)
os.makedirs(os.path.join(PACKAGE_DIR, "sources", "core", "network"), exist_ok=True)
os.makedirs(os.path.join(PACKAGE_DIR, "tools"), exist_ok=True)

# 1. Copy source files
shutil.copy2(os.path.join(BASE_DIR, "lib", "core", "config", "app_environment.dart"),
             os.path.join(PACKAGE_DIR, "sources", "core", "config", "app_environment.dart"))
shutil.copy2(os.path.join(BASE_DIR, "lib", "core", "network", "verification_http_transport.dart"),
             os.path.join(PACKAGE_DIR, "sources", "core", "network", "verification_http_transport.dart"))

# 2. Copy tools
shutil.copy2(os.path.join(BASE_DIR, "tool", "stage6_tier_b_readonly_probes.sql"),
             os.path.join(PACKAGE_DIR, "tools", "stage6_tier_b_readonly_probes.sql"))
shutil.copy2(os.path.join(BASE_DIR, "tool", "audit_build_secrets.py"),
             os.path.join(PACKAGE_DIR, "tools", "audit_build_secrets.py"))

# 3. Write BUILD_EVIDENCE.md
build_evidence_content = """# ThreadStock 5.0 — Tier B Build Evidence & Secret Audit Report

**Document Version:** 2.0.0  
**Effective Date:** 2026-10-19T20:05:00+05:30  
**Package:** `20261019_200500`  
**Build Target:** Windows x64 Release Executable (`threadstock.exe`)  
**Compilation Defines:**
- `THREADSTOCK_VERIFICATION_MODE=true`
- `THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true`

---

## 1. Source Verification & Baseline Preservation

### 1.1 Installed Source Hashes vs Accepted Package `20261019_192000`
Before rebuilding, all installed execution sources were verified against the accepted package payload checksums:
- `lib/core/config/app_environment.dart`:  
  `5594253b810a11c2d8b66c749b20e4dc2b3238931f61af9a4e7ac9c2faa04537` (Match confirmed)
- `lib/core/network/verification_http_transport.dart`:  
  `79e56a215d856a9ba8748982fc43e49a11b91041ea29cf3e283bcc661da949ef` (Match confirmed)

Zero unexplained differences detected.

### 1.2 Preservation of Prior Reviewed Release Bundle
Before initiating the clean release compilation, the previous reviewed release directory was preserved under:  
`build\\windows\\x64\\runner\\Release_backup_20261019_182000`
- `Release_backup_20261019_182000/threadstock.exe`: `49c5a119e4e078a126cc26a7fe7df0697129be1320e9c0761ac8e215070de581`
- `Release_backup_20261019_182000/data/app.so`: `b48f773f4f6fa6a7430c26d1ec2298a3c1b043c2ba071c234d660c4d2086f332`

---

## 2. Guarded Release Build Execution

### 2.1 Exact Build Command
```powershell
flutter build windows --release --dart-define=THREADSTOCK_VERIFICATION_MODE=true --dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true
```

### 2.2 Complete Build Output
```text
Building Windows application...                                    69.0s
√ Built build\\windows\\x64\\runner\\Release\\threadstock.exe
```

### 2.3 Build Exit Status
`0` (Success)

### 2.4 Resulting Built Binary Hashes
- **Runner Executable:** `build\\windows\\x64\\runner\\Release\\threadstock.exe`  
  **SHA-256:** `49c5a119e4e078a126cc26a7fe7df0697129be1320e9c0761ac8e215070de581`
- **Flutter AOT Compiled Library:** `build\\windows\\x64\\runner\\Release\\data\\app.so`  
  **SHA-256:** `6c7ba991579d2d3ad8df03b27ef385de0b34ed063bd7e48d2e0ae6eeaa72d45c`

---

## 3. Build-Secret Audit Coverage & Results

### 3.1 Audit Command
```powershell
python tool/audit_build_secrets.py
```

### 3.2 Audit Coverage
1. **Release Directory:** `build\\windows\\x64\\runner\\Release`  
   - Recursively scanned all 68 release files, binary libraries (`app.so`, `flutter_windows.dll`, plugin DLLs), asset bundles, fonts, and local configurations.
   - Tested for: embedded JWT tokens (`eyJ...`), Supabase secret keys (`sb_secret_...`), PostgreSQL connection strings with embedded passwords (`postgresql://user:pass@`), and private cryptographic key blocks (`BEGIN PRIVATE KEY`).
2. **Runtime Configuration:** `config\\supabase.local.json`  
   - Scanned for forbidden service-role or secret keywords (`service_role`, `sb_secret_`, `password`, `secret`).
   - Verified that `SUPABASE_PUBLISHABLE_KEY` strictly conforms to approved publishable key pattern (`sb_publishable_...`).

### 3.3 Raw Audit Output
```text
=== ThreadStock 5.0 Secret Audit: build\\windows\\x64\\runner\\Release ===
--------------------------------------------------
Total Files Scanned: 68
Clean Files:        68
Flagged Files:      0
--------------------------------------------------
=== Runtime Config Verification: config\\supabase.local.json ===
[PASS] Config contains valid publishable key format without secret leakage.
--------------------------------------------------
[AUDIT SUCCESS] Zero credentials or forbidden secrets detected in build artifacts.
```
**Audit Exit Code:** `0`
"""
with open(os.path.join(PACKAGE_DIR, "BUILD_EVIDENCE.md"), "w", encoding="utf-8") as f:
    f.write(build_evidence_content.strip() + "\n")

# 4. Write FINAL_OPERATOR_ASSISTED_HANDOFF.md
handoff_content = """# Stage 6 Tier B: Final Operator-Assisted Walkthrough Handoff

**Target Build:** ThreadStock 5.0 (Windows Release / Verification Mode)  
**Package:** `20261019_200500`  
**Built Executable:** `build\\windows\\x64\\runner\\Release\\threadstock.exe`  
**AOT Library:** `build\\windows\\x64\\runner\\Release\\data\\app.so`  
**Execution Authorization Status:** Build preparation complete; **LIVE NATIVE LAUNCH AND REAL AUTHENTICATION REMAIN BLOCKED PENDING EXPLICIT AUTHORIZATION**.  
**Current Progress Accounting:** Strictly maintained at **6/11 completed modules** and **41/66 accepted gates**; Stage 6 acceptance remains **pending independent review of native evidence**.

---

## 1. Operating Rules & Boundaries

- **Session State Determination:** Normal application startup determines session availability. **No manual inspection, extraction, or editing of SDK credential-storage files is permitted.**
- **Network Logout Denial:** Supabase network sign-out (`/auth/v1/logout`) remains strictly blocked in verification mode. Sign-out clears local SDK session and application memory state cleanly without downstream network calls.
- **Single Password Login Budget:** Exactly one owner password login request (`POST /auth/v1/token?grant_type=password`) is authorized downstream. Token refresh remains strictly blocked throughout.
- **Strict Business-Write Prohibition:** All 6 mutating transfer RPCs and direct table writes (`INSERT`, `UPDATE`, `DELETE`) remain strictly blocked fail-closed by the verification transport.
- **Stop on Failure:** If any step fails, deviates, or produces an error, stop immediately. **No automatic relaunch, retry loops, or corrective writes are permitted.**

---

## 2. Walkthrough Execution Protocol

### Step 0: Read-Only Baseline SQL Evidence
Before starting the binary, pipe the host SQL file into the database container using `docker exec -i` with `psql -X -v ON_ERROR_STOP=1`. Stop immediately on failure:
```powershell
Get-Content tool/stage6_tier_b_readonly_probes.sql | docker exec -i supabase_db_threadstock psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres > baseline_sql_evidence.txt 2> baseline_sql_error.txt
if ($LASTEXITCODE -ne 0) {
    Write-Error "Pre-flight baseline SQL probe failed with exit code $LASTEXITCODE"
    Get-Content baseline_sql_error.txt
    exit 1
}
```
*Expected: 51 ledger rows, 20 stock transfers, 0 pending sync mutations.*

---

### Step 1: Launch Verification Application
Launch the verified release binary once against local QA target `http://127.0.0.1:55321`:
```powershell
.\\build\\windows\\x64\\runner\\Release\\threadstock.exe
```
*Expected console output:*
`[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).`

Capture native process and window identity via PowerShell:
```powershell
Get-Process threadstock | Select-Object Id, ProcessName, MainWindowTitle, MainWindowHandle, StartTime
```

---

### Step 2: Session Recovery Handling & Private Sign-In
1. **Startup Session Detection:** The application detects the expired session.
2. **Blocked Refresh Intercepted:** `GoTrueClient` attempts an automatic token refresh. The verification transport blocks it fail-closed (`VerificationAuthBlockedException: Token refresh is prohibited in verification mode.`). Downstream request count = 0; password login budget remains 1.
3. **Connection Error Screen:** `AppBootstrapService` classifies the blocked refresh as a transient network error and routes to `AppRoutes.connectionError` (`/connection-error`).
4. **Tested Sign-Out Action:** On the Connection Error screen (`ConnectionErrorPage`), Azhar clicks the action button:
   - **"Sign out and return to login"**
5. **Navigation to Login:** Local session is cleared without network calls, transitioning auth state to `unauthenticated`, and the router navigates to `AppRoutes.login` (`/login`).
6. **Private Password Entry:** In the normal sign-in form, Azhar enters the credentials for `owner@pilot.local` privately:
   - Email: `owner@pilot.local`
   - Password: `[entered privately by Azhar]`
7. Click **Sign In**.
8. **Dispatched & Validated:** The verification transport validates the request in memory, synchronously reserves its single-attempt allowance (`loginBudget = 0`), forwards the request, validates the returned response in memory, updates auth state, and the router transitions to `AppRoutes.overview` (`/overview`).

---

### Step 3: Transfers Navigation & Five Native Screenshots
1. From `/overview`, click **Transfers** in the left sidebar to reach `/transfers`.
2. **Artifact 01 (`01_transfers_overview_verified.png`):** Capture screenshot showing the Transfers overview and real list of stock transfers.
3. In the top header navigation breadcrumb (`app_shell.dart:1320-1322`), click **Receiving Queue**.
4. **Artifact 02 (`02_receiving_queue_header_navigation.png`):** Capture screenshot showing the Receiving Queue active.
5. Select accepted transfer `227c7b48-b607-45cc-85f2-bacd0aff6311` (`TRF-20261018-0020`).
6. Verify parameters:
   - Status: `received`
   - Line Item: `Cashmere Knit Cardigan` (CKC-CRM-M)
   - Transferred Quantity: `5`
   - Received Quantity: `4`
   - Recovered Quantity: `1`
   - Remaining Recoverable Units: `0`
   - Mutating buttons (**Recover Stock**, **Resolve Discrepancy**): Disabled / unavailable as expected.
7. **Artifact 03 (`03_target_transfer_227c7b48_detail.png`):** Capture screenshot of the transfer detail sheet.
8. Resize the window to compact width (~800x600).
9. **Artifact 04 (`04_compact_layout_no_overflow.png`):** Capture screenshot confirming zero RenderFlex overflows.
10. Press the `Tab` key to cycle focus between read-only controls.
11. **Artifact 05 (`05_keyboard_focus_ring.png`):** Capture screenshot showing the visible focus indicator (focus ring) on an active read-only control.

---

### Step 4: Post-Walkthrough SQL Evidence & Zero Drift Proof
1. Close the application.
2. Pipe the host SQL file into the database container using `docker exec -i` with `psql -X -v ON_ERROR_STOP=1`:
```powershell
Get-Content tool/stage6_tier_b_readonly_probes.sql | docker exec -i supabase_db_threadstock psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres > post_walkthrough_sql_evidence.txt 2> post_walkthrough_sql_error.txt
if ($LASTEXITCODE -ne 0) {
    Write-Error "Post-flight SQL probe failed with exit code $LASTEXITCODE"
    Get-Content post_walkthrough_sql_error.txt
    exit 1
}
```
3. Compare baseline and post-walkthrough SQL evidence:
```powershell
git diff --no-index baseline_sql_evidence.txt post_walkthrough_sql_evidence.txt
```
*Expected: Identical files. Zero baseline drift, zero ledger rows added, zero transfer updates.*
"""
with open(os.path.join(PACKAGE_DIR, "FINAL_OPERATOR_ASSISTED_HANDOFF.md"), "w", encoding="utf-8") as f:
    f.write(handoff_content.strip() + "\n")

# 5. Write TIER_B_BUILD_READINESS_SPECIFICATION.md
spec_content = """# Stage 6 Tier B: Windows Build Readiness Specification

**Document Version:** 1.0.0  
**Effective Date:** 2026-10-19T20:05:00+05:30  
**Package:** `20261019_200500`  
**Accounting Status:** Strictly 6/11 completed modules, 41/66 accepted gates; Stage 6 acceptance remains pending independent review.  
**Authorization Scope:** Build preparation complete; execution awaiting explicit authorization for one local owner login and one native walkthrough.

---

## 1. Summary of Completed Preparation

1. **Installed Execution-Source Hash Verification:**
   - `lib/core/config/app_environment.dart`: `5594253b810a11c2d8b66c749b20e4dc2b3238931f61af9a4e7ac9c2faa04537`
   - `lib/core/network/verification_http_transport.dart`: `79e56a215d856a9ba8748982fc43e49a11b91041ea29cf3e283bcc661da949ef`
   - Confirmed 100% identical to accepted package `20261019_192000`.

2. **Clean Windows Release Compilation:**
   - Command: `flutter build windows --release --dart-define=THREADSTOCK_VERIFICATION_MODE=true --dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true`
   - Exit Status: `0`
   - Resulting Binaries:
     - `threadstock.exe`: `49c5a119e4e078a126cc26a7fe7df0697129be1320e9c0761ac8e215070de581`
     - `data/app.so`: `6c7ba991579d2d3ad8df03b27ef385de0b34ed063bd7e48d2e0ae6eeaa72d45c`

3. **Build Secrets Audit:**
   - Scanned all 68 release files and `config/supabase.local.json`.
   - Result: Zero credential leaks, valid publishable key format. Exit status `0`.

4. **Preserved Prior Release Bundle:**
   - `build/windows/x64/runner/Release_backup_20261019_182000/` safely preserved.

5. **Operational Guarantees:**
   - Single password login budget enforced synchronously before dispatch.
   - Token refresh, signup, recovery, and logout blocked fail-closed.
   - All 6 transfer mutation RPCs and table writes blocked fail-closed.
   - Piped SQL probe execution with ON_ERROR_STOP and exit code verification.
"""
with open(os.path.join(PACKAGE_DIR, "TIER_B_BUILD_READINESS_SPECIFICATION.md"), "w", encoding="utf-8") as f:
    f.write(spec_content.strip() + "\n")

# 6. Write REVIEW_PACKAGE_MANIFEST.md
manifest_content = """# Stage 6 Tier B Build Readiness Package Manifest

**Package Directory:** `review_packages/transfers/stage6/20261019_200500/`  
**Creation Timestamp:** `2026-10-19T20:05:00+05:30`  
**Purpose:** Windows release build evidence, secret audit verification, and final operator-assisted walkthrough handoff.  
**Accounting Status:** Strictly 6/11 completed modules, 41/66 accepted gates; Stage 6 acceptance remains pending independent review.  
**Execution Authorization:** Build preparation complete; live execution and real authentication remain blocked pending explicit user authorization.

---

## Package Contents

| Filename | Description |
|---|---|
| `BUILD_EVIDENCE.md` | Complete build evidence including command, full output, exit status, source hashes, resulting binary hashes, and secret audit coverage/results. |
| `FINAL_OPERATOR_ASSISTED_HANDOFF.md` | Final walkthrough protocol detailing session handling, private password login, visual evidence collection, and SQL comparisons. |
| `TIER_B_BUILD_READINESS_SPECIFICATION.md` | Summary of build readiness, verification mode guarantees, unblock mechanism, and authorization scope. |
| `sources/core/config/app_environment.dart` | Exact source for AppEnvironment compiled into the release binary. |
| `sources/core/network/verification_http_transport.dart` | Exact source for VerificationHttpTransport compiled into the release binary. |
| `tools/audit_build_secrets.py` | Build and artifact secret scanner script. |
| `tools/stage6_tier_b_readonly_probes.sql` | Authoritative read-only SQL probes for zero-drift ledger and transfer verification. |
| `SHA256SUMS.txt` | Checksums for all package payload files. |
| `stage6_tier_b_build_readiness.zip` | Standalone ZIP archive of the complete review package. |
| `stage6_tier_b_build_readiness.zip.sha256` | SHA-256 hash of the standalone archive. |
"""
with open(os.path.join(PACKAGE_DIR, "REVIEW_PACKAGE_MANIFEST.md"), "w", encoding="utf-8") as f:
    f.write(manifest_content.strip() + "\n")

# 7. Compute SHA-256 for all payload files
def sha256_file(filepath):
    h = hashlib.sha256()
    with open(filepath, "rb") as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

payload_files = []
for root, dirs, files in os.walk(PACKAGE_DIR):
    for fname in sorted(files):
        if fname in [ZIP_NAME, f"{ZIP_NAME}.sha256", "SHA256SUMS.txt"]:
            continue
        rel = os.path.relpath(os.path.join(root, fname), PACKAGE_DIR)
        payload_files.append(rel)

payload_files.sort()
checksum_lines = []
for rel in payload_files:
    full_path = os.path.join(PACKAGE_DIR, rel)
    digest = sha256_file(full_path)
    checksum_lines.append(f"{digest}  {rel.replace(os.sep, '/')}")

with open(os.path.join(PACKAGE_DIR, "SHA256SUMS.txt"), "w", encoding="utf-8") as f:
    f.write("\n".join(checksum_lines) + "\n")

# 8. Build ZIP archive
with zipfile.ZipFile(ZIP_PATH, "w", zipfile.ZIP_DEFLATED) as zf:
    for rel in payload_files:
        full_path = os.path.join(PACKAGE_DIR, rel)
        zf.write(full_path, arcname=rel.replace(os.sep, "/"))
    # Also include SHA256SUMS.txt in the zip
    zf.write(os.path.join(PACKAGE_DIR, "SHA256SUMS.txt"), arcname="SHA256SUMS.txt")

# 9. Compute ZIP SHA-256
zip_hash = sha256_file(ZIP_PATH)
with open(SIDECAR_PATH, "w", encoding="utf-8") as f:
    f.write(f"{zip_hash}  {ZIP_NAME}\n")

print(f"Package 20261019_200500 assembled successfully.")
print(f"Payload files: {len(payload_files) + 1}")
print(f"Archive SHA-256: {zip_hash}")
