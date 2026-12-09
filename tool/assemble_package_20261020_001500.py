#!/usr/bin/env python3
"""
ThreadStock 5.0 - Stage 6 Tier B Walkthrough Onboarding Blocker Review Package Assembler
Attempt: live_evidence_20261019_233234
Package: 20261020_001500
"""

import os
import shutil
import hashlib
import zipfile
import subprocess

BASE_DIR = r"d:\Threadstock5.0"
ATTEMPT_DIR = os.path.join(BASE_DIR, "review_packages", "transfers", "stage6", "live_evidence_20261019_233234")
PACKAGE_DIR = os.path.join(BASE_DIR, "review_packages", "transfers", "stage6", "20261020_001500")
ZIP_NAME = "stage6_tier_b_onboarding_blocker_20261020_001500.zip"
ZIP_PATH = os.path.join(PACKAGE_DIR, ZIP_NAME)
SIDECAR_PATH = os.path.join(PACKAGE_DIR, f"{ZIP_NAME}.sha256")

os.makedirs(PACKAGE_DIR, exist_ok=True)
EVIDENCE_DEST = os.path.join(PACKAGE_DIR, "evidence")
os.makedirs(EVIDENCE_DEST, exist_ok=True)
os.makedirs(os.path.join(EVIDENCE_DEST, "screenshots"), exist_ok=True)
SOURCE_DEST = os.path.join(PACKAGE_DIR, "source_excerpts")
os.makedirs(SOURCE_DEST, exist_ok=True)
SQL_DEST = os.path.join(PACKAGE_DIR, "diagnostic_sql")
os.makedirs(SQL_DEST, exist_ok=True)

# 1. Copy Attempt Evidence
files_to_copy = [
    "app_stdout.log",
    "app_stderr.log",
    "baseline_sql_evidence.txt",
    "baseline_sql_error.txt",
    "post_sql_evidence.txt",
    "post_sql_error.txt",
    "process_metadata.txt",
    "operator_checklist.json"
]

for fname in files_to_copy:
    src = os.path.join(ATTEMPT_DIR, fname)
    dst = os.path.join(EVIDENCE_DEST, fname)
    if os.path.exists(src):
        shutil.copy2(src, dst)
        print(f"Copied {fname} to evidence/")

# Copy Screenshot
src_ss = os.path.join(ATTEMPT_DIR, "screenshots", "01_onboarding_commerce_blocker.png")
dst_ss = os.path.join(EVIDENCE_DEST, "screenshots", "01_onboarding_commerce_blocker.png")
if os.path.exists(src_ss):
    shutil.copy2(src_ss, dst_ss)
    print("Copied 01_onboarding_commerce_blocker.png to evidence/screenshots/")

# 2. Write Diagnostic SQL & Capture Results
diag_sql = """-- ThreadStock 5.0 - Stage 6 Tier B Read-Only Diagnostic Probes
-- Investigating Onboarding Blocker for Pilot Business 11111111-1111-1111-1111-111111111111
BEGIN TRANSACTION READ ONLY;

-- 1. Pilot Business
SELECT id, legal_name, owner_user_id, business_type, created_at 
FROM businesses 
WHERE id = '11111111-1111-1111-1111-111111111111';

-- 2. Owner Membership
SELECT id, business_id, user_id, status, created_at 
FROM memberships 
WHERE business_id = '11111111-1111-1111-1111-111111111111' 
  AND user_id = 'b5859677-b28c-4154-8f10-444b2232770c';

-- 3. Locations
SELECT id, business_id, name, location_type, status 
FROM locations 
WHERE business_id = '11111111-1111-1111-1111-111111111111';

-- 4. Products (Product ID and Name Reconciliation)
SELECT id, business_id, name, created_at 
FROM products 
WHERE business_id = '11111111-1111-1111-1111-111111111111';

-- 5. Commerce Profiles (Step 4 prerequisite queried by OnboardingCompletionEvaluator)
SELECT count(*) AS commerce_profiles_count 
FROM business_commerce_profiles 
WHERE business_id = '11111111-1111-1111-1111-111111111111';

SELECT * 
FROM business_commerce_profiles 
WHERE business_id = '11111111-1111-1111-1111-111111111111';

-- 6. Onboarding Sessions (Step 6 / Final milestone queried by OnboardingCompletionEvaluator)
SELECT count(*) AS onboarding_sessions_count 
FROM onboarding_sessions 
WHERE business_id = '11111111-1111-1111-1111-111111111111';

SELECT * 
FROM onboarding_sessions 
WHERE business_id = '11111111-1111-1111-1111-111111111111';

COMMIT;
"""

with open(os.path.join(SQL_DEST, "readonly_diagnostic_probes.sql"), "w", encoding="utf-8") as f:
    f.write(diag_sql)

# Run SQL via docker to capture exact output
res = subprocess.run([
    "docker", "exec", "-i", "supabase_db_threadstock",
    "psql", "-X", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "postgres"
], input=diag_sql.encode("utf-8"), stdout=subprocess.PIPE, stderr=subprocess.PIPE)

with open(os.path.join(SQL_DEST, "readonly_diagnostic_results.txt"), "w", encoding="utf-8") as f:
    f.write(res.stdout.decode("utf-8"))

print("Captured readonly_diagnostic_results.txt")

# 3. Write Source Excerpts with Exact Paths and Line Numbers
excerpts = [
    {
        "file": "app_bootstrap_service_excerpt.dart",
        "header": "// Path: d:\\Threadstock5.0\\lib\\core\\business\\app_bootstrap_service.dart\n// Lines 324-380: Authoritative Onboarding Status Evaluation and Step Routing\n\n",
        "src_path": os.path.join(BASE_DIR, "lib", "core", "business", "app_bootstrap_service.dart"),
        "start": 324,
        "end": 381
    },
    {
        "file": "onboarding_completion_evaluator_excerpt.dart",
        "header": "// Path: d:\\Threadstock5.0\\lib\\features\\onboarding\\domain\\onboarding_completion_evaluator.dart\n// Lines 278-303, 334-375: Commerce Profile (Step 4) & Team/Session Status Verification\n\n",
        "src_path": os.path.join(BASE_DIR, "lib", "features", "onboarding", "domain", "onboarding_completion_evaluator.dart"),
        "ranges": [(278, 303), (334, 375)]
    },
    {
        "file": "app_router_excerpt.dart",
        "header": "// Path: d:\\Threadstock5.0\\lib\\app\\router\\app_router.dart\n// Lines 174-210: Bootstrap Guard and Active Business Progress Resolution\n\n",
        "src_path": os.path.join(BASE_DIR, "lib", "app", "router", "app_router.dart"),
        "start": 174,
        "end": 211
    },
    {
        "file": "verification_http_transport_excerpt.dart",
        "header": "// Path: d:\\Threadstock5.0\\lib\\core\\network\\verification_http_transport.dart\n// Lines 77-180: Verification Transport Guards (Allowlist for GET, Prohibiting Mutating RPCs and REST Table Writes)\n\n",
        "src_path": os.path.join(BASE_DIR, "lib", "core", "network", "verification_http_transport.dart"),
        "start": 77,
        "end": 181
    }
]

for exc in excerpts:
    out_file = os.path.join(SOURCE_DEST, exc["file"])
    with open(exc["src_path"], "r", encoding="utf-8") as sf:
        lines = sf.readlines()
    
    with open(out_file, "w", encoding="utf-8") as df:
        df.write(exc["header"])
        if "ranges" in exc:
            for r_start, r_end in exc["ranges"]:
                df.write(f"// --- Lines {r_start} to {r_end} ---\n")
                df.writelines(lines[r_start-1:r_end])
                df.write("\n")
        else:
            df.writelines(lines[exc["start"]-1:exc["end"]-1])
    print(f"Wrote source excerpt: {exc['file']}")

# 4. Generate STAGE6_ONBOARDING_BLOCKER_REPORT.md
report_md = """# Stage 6 Tier B Walkthrough - Onboarding Blocker Findings Report

**Document Version:** 1.0.0  
**Timestamp:** 2026-10-20T00:15:00+05:30  
**Attempt ID:** `live_evidence_20261019_233234`  
**Package:** `review_packages/transfers/stage6/20261020_001500`  
**Accounting Status:** Maintained strictly at **6/11 completed modules** and **41/66 accepted gates**; Stage 6 acceptance remains **pending**.

---

## 1. Executive Summary & Outcome Disclosure

During the authorized manual Stage 6 native walkthrough attempt (`233234`), operator Azhar successfully completed owner authentication (`owner@pilot.local`) on the visible native window (PID `63204`, HWND `4984626`). 

However, instead of navigating to the expected destination (`/overview` -> `/transfers`), the production application routed to:
```text
Setting up: Pilot Boutique Ltd
STEP 4 OF 6 — COMMERCE
Configure how you sell
Route: /onboarding/commerce
```

### 1.1 Checklist & Process Closure Disclosure
- In `process_metadata.txt`, the launcher recorded `TerminationType: normal_exit`, `ProcessClosureConfirmed: True`, and `EvidenceComplete: False` (because the 5 transfers screenshots were pending).
- Following instructions not to interact with onboarding controls or bypass guards, Azhar closed the native window normally (exit code 0).
- Post-attempt SQL capture executed automatically and verified identical database invariants before and after the run (`git diff` returned exit code 0; SHA-256 matches byte-for-byte).
- Azhar updated `operator_checklist.json` after the launcher process had finished, recording:
  - `01_sign_in`: `"completed"`
  - `02_transfers_overview`: `"blocked"`
  - `03_receiving_queue`: `"blocked"`
  - `04_target_transfer_detail`: `"blocked"`
  - `05_compact_layout`: `"blocked"`
  - `06_keyboard_focus`: `"blocked"`
  - `07_teardown`: `"completed"`
  - `notes`: Recorded blocker at Step 4 Commerce.
- Historical launcher output is preserved unchanged; teardown completion status is disclosed as recorded post-exit.

---

## 2. Verified Cause & Supporting Evidence

### 2.1 Proven Facts (Supported by Log, Source, and Database Evidence)
1. **Production Bootstrap Sequence (`lib/core/business/app_bootstrap_service.dart:L324-355`):**
   - User `b5859677-b28c-4154-8f10-444b2232770c` is authenticated with active Owner membership in `11111111-1111-1111-1111-111111111111`.
   - Bootstrap invokes `OnboardingCompletionEvaluator.evaluateOnboardingState(resolvedBizId)`.
   - Step 1 (Auth): Valid.
   - Step 2 (Business): Valid (`businesses` row exists with `legal_name = 'Pilot Boutique Ltd'`).
   - Step 3 (Locations): Valid (2 active locations exist: `Flagship Store`, `Central Warehouse`).
   - Step 4 (Commerce): **Fails**. Evaluator queries `business_commerce_profiles` for `business_id = '11111111-1111-1111-1111-111111111111'`. Exactly **0 rows** exist in the database.
   - Evaluator determines `canEnterDashboard = false`, `firstIncompleteStep = 4`.
   - Bootstrap debug log confirms ([`app_stdout.log:L130-131`](file:///d:/Threadstock5.0/review_packages/transfers/stage6/20261020_001500/evidence/app_stdout.log#L130-L131)):
     ```text
     [AppBootstrapService] Business 11111111-1111-1111-1111-111111111111 onboarding IN-PROGRESS -> Step 4 (/onboarding/commerce).
     [Router] destination=/onboarding/commerce
     ```
2. **Verification HTTP Transport Behavior (`lib/core/network/verification_http_transport.dart:L166-180`):**
   - Table reads (`GET /rest/v1/*`) are explicitly permitted without interception or mock conversion.
   - Read queries against `businesses`, `locations`, `products`, `business_commerce_profiles`, and `onboarding_sessions` all completed successfully with HTTP 200, returning authentic database records.
   - The verification transport did NOT deny reads, did NOT fail, and did NOT fabricate or default data. The database genuinely lacks rows in `business_commerce_profiles` and `onboarding_sessions` for the pilot business.
3. **Write Integrity & Safety Qualification:**
   - Comparing `baseline_sql_evidence.txt` and `post_sql_evidence.txt` confirms **zero committed database mutations** across all 11 audited scopes (SHA-256 `A79A60AB6AE1BA485027AF70B78754CD33B8BE46DD616492AB98D27178397D12` identical).
   - *Write-safety qualification:* Unchanged row counts demonstrate zero committed writes, but do not by themselves establish that zero writes were attempted.
   - *Log evidence:* In `app_stdout.log`, any mutating RPC or REST table write (`POST`, `PATCH`, `PUT`, `DELETE` on `/rest/v1/*`) is configured to throw a fatal `VerificationWriteBlockedException`. **Zero** `VerificationWriteBlockedException` errors occurred for table or business writes. The only blocked network request was the expected `/auth/v1/logout` when Azhar clicked "Sign out and return to login" on the connection error page.
   - Audit log entries in PostgreSQL (`auth.audit_log_entries`) demonstrate exactly 1 action during the entire run: a valid `login` at `2026-10-19 18:15:43 UTC`.
   - Together, the logs and SQL demonstrate that **no business-write requests were attempted or committed** during sign-in, bootstrap, or routing.

---

## 3. Product Name & ID Reconciliation

In the initial exploratory diagnosis, the products for `11111111-1111-1111-1111-111111111111` were colloquially referred to as "Silk Evening Dress / Tailored Linen Blazer". 

A strictly scoped read-only SQL query against `products` and verification against `baseline_sql_evidence.txt` (lines 61-65) reconciles the definitive truth:
```sql
SELECT id, business_id, name, created_at 
FROM products 
WHERE business_id = '11111111-1111-1111-1111-111111111111';
```
**Authoritative Result:**
| Product ID | Business ID | Product Name | Created At |
|---|---|---|---|
| `44444444-4444-4444-4444-444444444444` | `11111111-1111-1111-1111-111111111111` | **Silk Evening Gown** | 2026-10-13 07:34:34.926448+00 |
| `66666666-6666-6666-6666-666666666666` | `11111111-1111-1111-1111-111111111111` | **Cashmere Knit Cardigan** | 2026-10-13 07:34:34.926448+00 |

The accepted pilot baseline and database definitively contain **Silk Evening Gown** and **Cashmere Knit Cardigan**. The earlier reference was an informal misnomer. Zero product records have been modified.

---

## 4. Unknowns & Non-Assumptions

1. **Historical Fixture Omission:** It is proven that `business_commerce_profiles` and `onboarding_sessions` contain 0 rows for `11111111-1111-1111-1111-111111111111`. However, it is unknown whether earlier test suites (Stages 1–5) intentionally bypassed the full UI onboarding route guards using headless/unit test fixtures, or whether a prior seed migration inadvertently dropped or omitted the Module 1 milestone records for Pilot Boutique Ltd.
2. **Non-Assumption on Onboarding Bypass:** We do NOT assume that onboarding should be bypassed in code, disabled via flags, or skipped with route overrides. The route guard correctly enforces ThreadStock's business invariants.

---

## 5. Smallest Evidence-Backed Prerequisite Correction (For Review Only)

### 5.1 Context & Architecture Rationale
In ThreadStock 5.0, `Pilot Boutique Ltd` is the canonical reference tenant. It has 2 active locations, 2 active products, 22 purchase orders, 1 completed sale, 1 return, 20 stock transfers, and 51 immutable inventory ledger rows. By every operational measure, it is a fully functioning commerce business.

However, Module 1 (Auth & Onboarding) requires two milestone table rows to confirm that a business has completed setup:
1. `business_commerce_profiles`: Specifies channels and payment terms.
2. `onboarding_sessions`: Tracks onboarding milestone completion with `status = 'complete'` and `team_setup_status = 'completed'`.

Because `run_operator_walkthrough.ps1` runs in verification mode, table writes (`POST /rest/v1/*`) are blocked at the transport layer. Therefore, an operator cannot and must not complete onboarding live in the app during a Transfers verification walkthrough.

### 5.2 Proposed Prerequisite (For Review Only - Not Executed)
Rather than applying arbitrary default settings or hacking route guards, the evidence-backed solution is a targeted, auditable baseline fixture seed (or migration) for `11111111-1111-1111-1111-111111111111` that reflects its actual operational profile:

```sql
BEGIN;

-- 1. Insert authentic commerce profile for Pilot Boutique Ltd matching its locations (retail & warehouse)
INSERT INTO public.business_commerce_profiles (
    business_id,
    sales_channels,
    preferred_payment_terms,
    tax_system,
    gst_registered,
    gstin,
    created_at,
    updated_at
) VALUES (
    '11111111-1111-1111-1111-111111111111',
    ARRAY['retail_store'],
    'net_30',
    'GST — India',
    false,
    '',
    '2026-10-13 07:34:34.926448+00',
    '2026-10-13 07:34:34.926448+00'
) ON CONFLICT (business_id) DO NOTHING;

-- 2. Insert completed onboarding session matching the business's creation timestamp
INSERT INTO public.onboarding_sessions (
    id,
    business_id,
    user_id,
    current_step,
    status,
    started_at,
    completed_at,
    created_at,
    updated_at,
    team_setup_status,
    team_setup_completed_at
) VALUES (
    '11111111-1111-1111-1111-111111111112',
    '11111111-1111-1111-1111-111111111111',
    'b5859677-b28c-4154-8f10-444b2232770c',
    6,
    'complete',
    '2026-10-13 07:34:34.926448+00',
    '2026-10-13 07:34:35.000000+00',
    '2026-10-13 07:34:34.926448+00',
    '2026-10-13 07:34:35.000000+00',
    'completed',
    '2026-10-13 07:34:35.000000+00'
) ON CONFLICT (business_id) DO NOTHING;

COMMIT;
```

### 5.3 Cross-Module Implications
- **Module 1 (Auth & Onboarding):** Satisfies authoritative invariants in `OnboardingCompletionEvaluator` without touching application code or bypassing production route guards.
- **Modules 2–7 (Inventory, Sales, Purchasing, Transfers):** Allows the verified owner session to route cleanly to `/overview` upon native startup, enabling the operator walkthrough for Transfers to reach `/transfers` and complete the five visual checks.
- **Verification Guard Integrity:** Preserves the verification transport's write protections without needing exceptions.

---

## 6. Walkthrough Status & Decision

1. **Attempt `233234` Result:** Formally closed as **BLOCKED** due to missing onboarding milestone fixtures in the backend database.
2. **Current Repository Accounting:** Maintained at **6/11 completed modules** and **41/66 accepted gates**; Stage 6 pending review.
"""

with open(os.path.join(PACKAGE_DIR, "STAGE6_ONBOARDING_BLOCKER_REPORT.md"), "w", encoding="utf-8") as f:
    f.write(report_md)

# 5. Generate REVIEW_PACKAGE_MANIFEST.md
manifest_md = """# Stage 6 Tier B Review Package Manifest (20261020_001500)

## Package Overview
- **Package ID:** `20261020_001500`
- **Attempt Referenced:** `live_evidence_20261019_233234`
- **Scope:** Credential-free evidence, source excerpts, diagnostic SQL, and findings report for the Onboarding Commerce Step blocker encountered during Stage 6 native walkthrough.
- **Process Closure:** Confirmed clean exit (code 0) for PID `63204`. Database invariants verified unchanged.

## Payload Contents
1. `STAGE6_ONBOARDING_BLOCKER_REPORT.md`: Comprehensive findings report detailing verified causes, write qualification, product reconciliation, and proposed prerequisite correction.
2. `evidence/`:
   - `screenshots/01_onboarding_commerce_blocker.png`: Captured screenshot of the native application blocked at Step 4 Commerce.
   - `operator_checklist.json`: Preserved checklist showing sign-in completed, 5 visual checks blocked, and teardown completed after exit.
   - `process_metadata.txt`: Process launch and termination metadata recorded by launcher.
   - `app_stdout.log`: Raw runtime stdout showing sign-in, business resolution, onboarding evaluation, and route redirection to `/onboarding/commerce`.
   - `app_stderr.log`: Raw runtime stderr (0 bytes).
   - `baseline_sql_evidence.txt`: Pre-attempt database invariant capture.
   - `post_sql_evidence.txt`: Post-attempt database invariant capture (byte-for-byte identical to baseline).
   - `baseline_sql_error.txt`, `post_sql_error.txt`: SQL stderr captures (0 bytes).
3. `source_excerpts/`:
   - `app_bootstrap_service_excerpt.dart`: Lines 324-380 showing evaluation and routing to `routeForStep(effectiveStep)`.
   - `onboarding_completion_evaluator_excerpt.dart`: Lines checking `business_commerce_profiles` and `onboarding_sessions`.
   - `app_router_excerpt.dart`: Lines 174-210 showing bootstrap guard and active business progress check.
   - `verification_http_transport_excerpt.dart`: Lines 77-180 showing read allowlist and write blocking.
4. `diagnostic_sql/`:
   - `readonly_diagnostic_probes.sql`: Read-only queries inspecting businesses, memberships, locations, products, commerce profiles, and onboarding sessions.
   - `readonly_diagnostic_results.txt`: Captured PostgreSQL output confirming 0 rows in `business_commerce_profiles` and `onboarding_sessions`.
"""

with open(os.path.join(PACKAGE_DIR, "REVIEW_PACKAGE_MANIFEST.md"), "w", encoding="utf-8") as f:
    f.write(manifest_md)

# 6. Compute Checksums & Manifest
def get_sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

payload_files = []
for root, dirs, files in os.walk(PACKAGE_DIR):
    for f in files:
        if f.endswith(".zip") or f.endswith(".sha256") or f == "SHA256SUMS.txt":
            continue
        rel = os.path.relpath(os.path.join(root, f), PACKAGE_DIR)
        payload_files.append(rel)

payload_files.sort()

sums_lines = []
for rel in payload_files:
    full_p = os.path.join(PACKAGE_DIR, rel)
    digest = get_sha256(full_p)
    sums_lines.append(f"{digest}  {rel.replace(os.sep, '/')}\n")

with open(os.path.join(PACKAGE_DIR, "SHA256SUMS.txt"), "w", encoding="utf-8") as f:
    f.writelines(sums_lines)

print("Generated SHA256SUMS.txt")

# 7. Create Zip Archive
with zipfile.ZipFile(ZIP_PATH, "w", zipfile.ZIP_DEFLATED) as zf:
    for rel in payload_files:
        full_p = os.path.join(PACKAGE_DIR, rel)
        zf.write(full_p, rel)
    zf.write(os.path.join(PACKAGE_DIR, "SHA256SUMS.txt"), "SHA256SUMS.txt")

print(f"Created archive: {ZIP_NAME}")

# 8. Compute Archive Sidecar SHA-256
zip_sha256 = get_sha256(ZIP_PATH)
with open(SIDECAR_PATH, "w", encoding="utf-8") as f:
    f.write(f"{zip_sha256}  {ZIP_NAME}\n")

print(f"ZIP SHA-256: {zip_sha256}")
print("Assembly complete.")
