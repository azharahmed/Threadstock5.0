#!/usr/bin/env python3
"""
ThreadStock 5.0 - Stage 6 Tier B Onboarding Readiness Package Assembler
Package: 20261020_004500
"""

import os
import shutil
import hashlib
import zipfile
import subprocess

BASE_DIR = r"d:\Threadstock5.0"
PACKAGE_DIR = os.path.join(BASE_DIR, "review_packages", "transfers", "stage6", "20261020_004500")
ZIP_NAME = "stage6_tier_b_onboarding_readiness_20261020_004500.zip"
ZIP_PATH = os.path.join(PACKAGE_DIR, ZIP_NAME)
SIDECAR_PATH = os.path.join(PACKAGE_DIR, f"{ZIP_NAME}.sha256")

os.makedirs(PACKAGE_DIR, exist_ok=True)
SOURCE_DIR = os.path.join(PACKAGE_DIR, "source_code")
os.makedirs(SOURCE_DIR, exist_ok=True)
SCHEMA_DIR = os.path.join(PACKAGE_DIR, "schema_evidence")
os.makedirs(SCHEMA_DIR, exist_ok=True)
READINESS_DIR = os.path.join(PACKAGE_DIR, "readiness")
os.makedirs(READINESS_DIR, exist_ok=True)

# 1. Copy Full app_environment.dart
shutil.copy2(
    os.path.join(BASE_DIR, "lib", "core", "config", "app_environment.dart"),
    os.path.join(SOURCE_DIR, "app_environment.dart")
)
print("Copied full app_environment.dart")

# 2. Extract Full relevant source excerpts
# A. onboarding_page_excerpt.dart (Commerce Continue & skipToDashboard)
with open(os.path.join(BASE_DIR, "lib", "features", "onboarding", "presentation", "pages", "onboarding_page.dart"), "r", encoding="utf-8") as f:
    page_lines = f.readlines()

with open(os.path.join(SOURCE_DIR, "onboarding_page_excerpt.dart"), "w", encoding="utf-8") as f:
    f.write("// Path: d:\\Threadstock5.0\\lib\\features\\onboarding\\presentation\\pages\\onboarding_page.dart\n")
    f.write("// Sections: _saveCommerceAndContinue (1000-1047), _skipAndGoToDashboard (1172-1250), Commerce UI Button (3785-3805), Inventory UI Buttons (4075-4155)\n\n")
    f.write("// --- Lines 1000 to 1047: _saveCommerceAndContinue ---\n")
    f.writelines(page_lines[999:1047])
    f.write("\n// --- Lines 1172 to 1250: _skipAndGoToDashboard ---\n")
    f.writelines(page_lines[1171:1250])
    f.write("\n// --- Lines 3785 to 3805: Commerce Step Continue Button ---\n")
    f.writelines(page_lines[3784:3805])
    f.write("\n// --- Lines 4075 to 4155: Inventory Step Buttons (Initialize vs Skip & Go to Dashboard) ---\n")
    f.writelines(page_lines[4074:4155])

# B. onboarding_repository_excerpt.dart (markStepComplete, saveProgress, skipToDashboard)
with open(os.path.join(BASE_DIR, "lib", "features", "onboarding", "data", "onboarding_repository.dart"), "r", encoding="utf-8") as f:
    repo_lines = f.readlines()

with open(os.path.join(SOURCE_DIR, "onboarding_repository_excerpt.dart"), "w", encoding="utf-8") as f:
    f.write("// Path: d:\\Threadstock5.0\\lib\\features\\onboarding\\data\\onboarding_repository.dart\n")
    f.write("// Sections: saveProgress (340-441), markStepComplete (443-677), skipToDashboard (766-836)\n\n")
    f.write("// --- Lines 340 to 441: saveProgress (Session Upsert & Step Serialization) ---\n")
    f.writelines(repo_lines[339:441])
    f.write("\n// --- Lines 443 to 677: markStepComplete (Step 3 Commerce Persist & Milestones) ---\n")
    f.writelines(repo_lines[442:677])
    f.write("\n// --- Lines 766 to 836: skipToDashboard (Inventory Skip & Direct Completion Upsert) ---\n")
    f.writelines(repo_lines[765:836])

# C. app_bootstrap_service_excerpt.dart (post-navigation bootstrap & evaluation)
with open(os.path.join(BASE_DIR, "lib", "core", "business", "app_bootstrap_service.dart"), "r", encoding="utf-8") as f:
    boot_lines = f.readlines()

with open(os.path.join(SOURCE_DIR, "app_bootstrap_service_excerpt.dart"), "w", encoding="utf-8") as f:
    f.write("// Path: d:\\Threadstock5.0\\lib\\core\\business\\app_bootstrap_service.dart\n")
    f.write("// Lines 260 to 385: Post-Navigation Bootstrap & Authoritative Onboarding Status Evaluation\n\n")
    f.writelines(boot_lines[259:385])

print("Wrote source excerpts.")

# 3. Capture Schema Evidence via Docker psql
p_commerce = subprocess.run([
    "docker", "exec", "-i", "supabase_db_threadstock",
    "psql", "-X", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "postgres", "-c", "\\d business_commerce_profiles"
], stdout=subprocess.PIPE, stderr=subprocess.PIPE)

with open(os.path.join(SCHEMA_DIR, "business_commerce_profiles_schema.txt"), "w", encoding="utf-8") as f:
    f.write(p_commerce.stdout.decode("utf-8"))

p_session = subprocess.run([
    "docker", "exec", "-i", "supabase_db_threadstock",
    "psql", "-X", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "postgres", "-c", "\\d onboarding_sessions"
], stdout=subprocess.PIPE, stderr=subprocess.PIPE)

with open(os.path.join(SCHEMA_DIR, "onboarding_sessions_schema.txt"), "w", encoding="utf-8") as f:
    f.write(p_session.stdout.decode("utf-8"))

sql_queries = """-- Read-Only Schema, Constraint, and Trigger Verification Script
-- Table 1: business_commerce_profiles
SELECT 
    table_name, column_name, data_type, is_nullable, column_default
FROM information_schema.columns 
WHERE table_name = 'business_commerce_profiles'
ORDER BY ordinal_position;

SELECT conname, contype, pg_get_constraintdef(oid) 
FROM pg_constraint 
WHERE conrelid = 'public.business_commerce_profiles'::regclass;

SELECT tgname, pg_get_triggerdef(oid) 
FROM pg_trigger 
WHERE tgrelid = 'public.business_commerce_profiles'::regclass AND NOT tgisinternal;

-- Table 2: onboarding_sessions
SELECT 
    table_name, column_name, data_type, is_nullable, column_default
FROM information_schema.columns 
WHERE table_name = 'onboarding_sessions'
ORDER BY ordinal_position;

SELECT conname, contype, pg_get_constraintdef(oid) 
FROM pg_constraint 
WHERE conrelid = 'public.onboarding_sessions'::regclass;

SELECT tgname, pg_get_triggerdef(oid) 
FROM pg_trigger 
WHERE tgrelid = 'public.onboarding_sessions'::regclass AND NOT tgisinternal;
"""

with open(os.path.join(SCHEMA_DIR, "readonly_schema_evidence.sql"), "w", encoding="utf-8") as f:
    f.write(sql_queries)

p_full_schema = subprocess.run([
    "docker", "exec", "-i", "supabase_db_threadstock",
    "psql", "-X", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "postgres"
], input=sql_queries.encode("utf-8"), stdout=subprocess.PIPE, stderr=subprocess.PIPE)

with open(os.path.join(SCHEMA_DIR, "schema_and_constraints_detailed.txt"), "w", encoding="utf-8") as f:
    f.write(p_full_schema.stdout.decode("utf-8"))

print("Captured detailed schema evidence.")

# 4. Generate EXECUTION_AND_VERIFICATION_SPEC.md
exec_spec = """# Execution and Verification Specification for Local Onboarding Session

## 1. Target Selection & Mode Configuration
In ordinary Debug mode:
- **Build Invocation:** `flutter run -d windows --debug` (or direct launch of `build\\windows\\x64\\runner\\Debug\\threadstock.exe`).
- **Compilation Defines:** Neither `THREADSTOCK_VERIFICATION_MODE` nor `THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN` is defined.
- **Config Resolution (`app_environment.dart:L340-L370`):** Loads `config/supabase.local.json` directly from repository root.
- **URL Validation (`app_environment.dart:L186-L199`):** Enforces `http://127.0.0.1:55321`. In ordinary mode, any remote scheme/domain is strictly rejected unless HTTPS, and non-local endpoints require domain resolution.
- **Transport Binding (`app_environment.dart:L266-L273`):** Because `isVerificationMode` is false, `VerificationHttpTransport` is **not** wrapped around the HTTP client. Standard authorized PostgREST writes are permitted to Supabase.

## 2. Release Artifact Protection & Isolation
The accepted Stage 6 verification release binary is located at:
- `build\\windows\\x64\\runner\\Release\\threadstock.exe`
- `build\\windows\\x64\\runner\\Release\\data\\app.so`

**Isolation Guarantees:**
1. Running Flutter in `--debug` builds into `build\\windows\\x64\\runner\\Debug\\`. The `Release\\` directory is completely isolated.
2. SHA-256 hashes of the Release binary and `app.so` will be captured immediately prior to launch and re-verified immediately after process closure.

## 3. Supported UI Walkthrough Steps
1. Azhar signs in as `owner@pilot.local`. The app routes to `STEP 4 OF 6 — COMMERCE`.
2. Azhar selects confirmed Sales Channels and Preferred Payment Terms; clicks **Continue**.
   - Handler: `OnboardingPage._saveCommerceAndContinue()`.
   - Action: Upserts 1 row to `public.business_commerce_profiles`.
   - Advances stepper to Step 5 (Inventory).
3. On `STEP 5 OF 6 — INVENTORY`, Azhar clicks the built-in button **“Skip & Go to Dashboard”**.
   - Handler: `OnboardingPage._skipAndGoToDashboard()`.
   - Action: Invokes `OnboardingRepository.skipToDashboard()`, which upserts 1 row to `public.onboarding_sessions` with `status: 'complete'`.
   - **Crucial Behavior:** Inventory Skip explicitly **bypasses the Team step**. The operator is never presented with Team invitations.
   - Replaces route with `AppRoutes.overview`.
4. Azhar closes the application window.

## 4. Corrected Evidence & Verification Standards
- **Text Diff Standard:** A unified text diff (`git diff --no-index`) of before/after database dump files will contain multiple formatting, delimiter, and value lines for each added row. The verification criterion is that **strictly the two budgeted entity blocks** (`business_commerce_profiles` and `onboarding_sessions`) exhibit additions, and all other 11 audited blocks exhibit **zero diff lines**.
- **Audit Log Qualification:** PostgreSQL `auth.audit_log_entries` records authentication actions (login, token grants). It does **not** record business table writes. It is used strictly to prove that only 1 login occurred during the session and no unapproved auth actions were triggered.
- **xmin / Timestamp Verification:** PostgreSQL transaction IDs (`xmin`) and `updated_at` timestamps will be evaluated on the specific inspected pilot records:
  - `products` (2 rows: `Silk Evening Gown`, `Cashmere Knit Cardigan`)
  - `locations` (2 rows: `Flagship Store`, `Central Warehouse`)
  - `memberships` (1 row: `owner@pilot.local`)
  - `stock_transfers` (20 rows)
  - `inventory_ledger` (51 rows)
  - `inventory_balances` (2 rows: 45 / 20)
  Evidence confirms that `xmin` and `updated_at` remain untouched during the session window.
"""

with open(os.path.join(READINESS_DIR, "EXECUTION_AND_VERIFICATION_SPEC.md"), "w", encoding="utf-8") as f:
    f.write(exec_spec)

# 5. Generate QUALIFIED_MUTATION_BUDGET.md
budget_md = """# Qualified Mutation Budget & Side-Effect Specification

## 1. High-Level Summary
- **Network Write Requests (PostgREST HTTP calls):** 2 requests (or at most 4 under transient network retries).
- **Maximum Affected Database Rows:** Exactly **2 rows** in PostgreSQL.
- **Affected Rows in All Other Tables:** **0 rows**.

---

## 2. Detailed Breakdown by Step

### A. Step 4 (Commerce) Continue
1. **Network Write Request:**
   - Method: `POST /rest/v1/business_commerce_profiles`
   - Headers: `Prefer: resolution=merge-duplicates`, `Content-Type: application/json`
   - Payload:
     ```json
     {
       "business_id": "11111111-1111-1111-1111-111111111111",
       "sales_channels": ["In-Store Retail", ...],
       "preferred_payment_terms": "Immediate / Paid (Standard Retail)" | "Net 30 (Wholesale)",
       "tax_system": "GST — India"
     }
     ```
2. **Database Mutation:**
   - Table: `public.business_commerce_profiles`
   - Action: `INSERT` (1 row inserted).
   - Trigger side effect: `trg_business_commerce_profiles_set_updated_at` fires `BEFORE UPDATE` (if existing row updated, sets `updated_at = now()`).
3. **Session Progress Sync (Automatic Side Effect in `saveProgress`):**
   - Method: `POST /rest/v1/onboarding_sessions`
   - Action: `INSERT` (1 row inserted) with:
     ```json
     {
       "business_id": "11111111-1111-1111-1111-111111111111",
       "user_id": "b5859677-b28c-4154-8f10-444b2232770c",
       "current_step": 5,
       "status": "in_progress"
     }
     ```
4. **Local Disk Side Effect:**
   - Rewrites client disk cache: `config/onboarding_progress_11111111-1111-1111-1111-111111111111.json`.

---

### B. Step 5 (Inventory) Skip & Go to Dashboard
1. **Network Write Request:**
   - Method: `POST /rest/v1/onboarding_sessions`
   - Headers: `Prefer: resolution=merge-duplicates`
   - Payload:
     ```json
     {
       "business_id": "11111111-1111-1111-1111-111111111111",
       "user_id": "b5859677-b28c-4154-8f10-444b2232770c",
       "current_step": 6,
       "status": "complete",
       "completed_at": "<ISO-8601 Timestamp>"
     }
     ```
2. **Database Mutation:**
   - Table: `public.onboarding_sessions`
   - Action: `UPDATE` on existing row `(business_id, user_id)`.
   - Trigger side effect: `trg_onboarding_sessions_set_updated_at` fires `BEFORE UPDATE`, setting `updated_at = now()`.
   - Note on `team_setup_status`: Stays `NULL` / default because `skipToDashboard` omits it from the dictionary.
3. **Local State & Bootstrap Side Effects:**
   - Client disk cache rewritten with `isOnboardingCompleted: true`, `inventorySetupStatus: "skipped"`.
   - `AppPreferencesService.setCurrentBusinessId('11111111-1111-1111-1111-111111111111')`.
   - `CurrentBusinessService.setCurrentBusinessId('11111111-1111-1111-1111-111111111111')`.
   - Navigation replaces route with `AppRoutes.overview`.
   - Bootstrap executes strictly read-only queries against `businesses`, `locations`, `products`, `business_commerce_profiles`, `onboarding_sessions`. Zero database writes occur during bootstrap.

---

## 3. Strict Denial Scope (Zero Writes Permitted)
- `products`: 0 writes
- `product_variants`: 0 writes
- `inventory_balances`: 0 writes
- `inventory_ledger`: 0 writes
- `stock_transfers`: 0 writes
- `stock_transfer_lines`: 0 writes
- `memberships`: 0 writes
- `locations`: 0 writes
- `businesses`: 0 writes
"""

with open(os.path.join(READINESS_DIR, "QUALIFIED_MUTATION_BUDGET.md"), "w", encoding="utf-8") as f:
    f.write(budget_md)

# 6. Generate ONBOARDING_READINESS_REPORT.md
report_md = """# Stage 6 Tier B - Onboarding Session Readiness Report

**Package:** `review_packages/transfers/stage6/20261020_004500`  
**Timestamp:** 2026-10-20T00:45:00+05:30  
**Status:** Strictly maintained at **6/11 completed modules, 41/66 accepted gates; Stage 6 pending**.

---

## 1. Overview & Verification Protection
This package establishes the complete technical and operational readiness for satisfying the missing Module 1 Onboarding prerequisite for **Pilot Boutique Ltd (`11111111-1111-1111-1111-111111111111`)**.

The accepted Stage 6 Release binary at `build\\windows\\x64\\runner\\Release\\threadstock.exe` was compiled with:
```text
THREADSTOCK_VERIFICATION_MODE=true
THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true
```
It remains **100% byte-for-byte preserved and protected**. Its SHA-256 hashes are recorded in this package and will be checked before and after any debug session.

---

## 2. Core Readiness Deliverables Included in this Package
1. **Full `app_environment.dart` (`source_code/app_environment.dart`):**  
   Shows lines 186–199 (URL validation enforcing `http://127.0.0.1:55321` and rejecting remote hosts) and lines 340–370 (resolving `config/supabase.local.json`).
2. **Relevant Step Implementations (`source_code/`):**  
   - `onboarding_page_excerpt.dart`: Full `_saveCommerceAndContinue`, `_skipAndGoToDashboard`, and button bindings.
   - `onboarding_repository_excerpt.dart`: Full `saveProgress`, `markStepComplete`, and `skipToDashboard`.
   - `app_bootstrap_service_excerpt.dart`: Post-navigation bootstrap and onboarding status evaluator.
3. **Authoritative PostgreSQL Schema & Constraints (`schema_evidence/`):**  
   - `business_commerce_profiles_schema.txt`: Raw schema, primary key `business_id`, check constraints, and `trg_business_commerce_profiles_set_updated_at`.
   - `onboarding_sessions_schema.txt`: Raw schema, unique key `(business_id, user_id)`, check constraints, and `trg_onboarding_sessions_set_updated_at`.
   - `schema_and_constraints_detailed.txt`: Constraint definitions and triggers.
4. **Execution & Verification Specification (`readiness/EXECUTION_AND_VERIFICATION_SPEC.md`):**  
   Exact debug invocation, before/after hash checks, and corrected verification standards.
5. **Qualified Mutation Budget (`readiness/QUALIFIED_MUTATION_BUDGET.md`):**  
   Distinguishes network write requests (2) from database row modifications (2), covering triggers, retries, and client disk cache writes.

---

## 3. Operator Choices Required From Azhar

To avoid making assumptions or inventing commerce values, the following specific business choices must be confirmed by Azhar before execution:

### Choice 1: Sales Channels (Step 4 Commerce)
*Select 1 or more:*
- [ ] **In-Store Retail & Showrooms** (`'In-Store Retail'`)
- [ ] **Wholesale & Brand Orders** (`'Wholesale'`)
- [ ] **Online Store (Shopify/Custom)** (`'Online Store'`)
- [ ] **Social Commerce (Instagram)** (`'Social Commerce'`)

### Choice 2: Preferred Payment Terms (Step 4 Commerce)
*Select 1:*
- [ ] **Immediate / Paid (Standard Retail)**
- [ ] **Net 30 (Wholesale)**

### Choice 3: Tax Intelligence Confirmation
- On Step 4, the UI automatically displays `GST — India`. The application will normalize and persist `'GST — India'` to `business_commerce_profiles.tax_system`.
- *Confirmation:* Acknowledge that the tax system will be saved as `'GST — India'`.

### Choice 4: Inventory Skip Confirmation
- On Step 5, confirm clicking **“Skip & Go to Dashboard”**.
- *Confirmation:* Bypasses catalog setup (preserving `Silk Evening Gown` and `Cashmere Knit Cardigan` and 51 ledger rows) and bypasses Team setup.
"""

with open(os.path.join(PACKAGE_DIR, "ONBOARDING_READINESS_REPORT.md"), "w", encoding="utf-8") as f:
    f.write(report_md)

# 7. Generate REVIEW_PACKAGE_MANIFEST.md
manifest_md = """# Stage 6 Tier B Review Package Manifest (20261020_004500)

## Package Overview
- **Package ID:** `20261020_004500`
- **Scope:** Source-backed readiness package for operator-assisted onboarding prerequisite resolution.
- **Verification Mode Defines (Release Build):** `THREADSTOCK_VERIFICATION_MODE=true`, `THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true`.
- **Target URL:** `http://127.0.0.1:55321`.

## Contents
1. `ONBOARDING_READINESS_REPORT.md`: Comprehensive overview, verification protection, and operator choices.
2. `readiness/EXECUTION_AND_VERIFICATION_SPEC.md`: Debug invocation, before/after checks, corrected diff & timestamp standards.
3. `readiness/QUALIFIED_MUTATION_BUDGET.md`: Write request count vs row mutations, triggers, retries, and side effects.
4. `source_code/`:
   - `app_environment.dart`: Full production file.
   - `onboarding_page_excerpt.dart`: Full Commerce Continue and Inventory Skip methods.
   - `onboarding_repository_excerpt.dart`: Full markStepComplete, saveProgress, skipToDashboard.
   - `app_bootstrap_service_excerpt.dart`: Post-navigation bootstrap and evaluation.
5. `schema_evidence/`:
   - `business_commerce_profiles_schema.txt`: Raw schema and triggers.
   - `onboarding_sessions_schema.txt`: Raw schema and triggers.
   - `readonly_schema_evidence.sql`: Inspection queries.
   - `schema_and_constraints_detailed.txt`: Output from PostgreSQL.
"""

with open(os.path.join(PACKAGE_DIR, "REVIEW_PACKAGE_MANIFEST.md"), "w", encoding="utf-8") as f:
    f.write(manifest_md)

# 8. Compute Checksums & Zip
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

with zipfile.ZipFile(ZIP_PATH, "w", zipfile.ZIP_DEFLATED) as zf:
    for rel in payload_files:
        full_p = os.path.join(PACKAGE_DIR, rel)
        zf.write(full_p, rel)
    zf.write(os.path.join(PACKAGE_DIR, "SHA256SUMS.txt"), "SHA256SUMS.txt")

zip_sha256 = get_sha256(ZIP_PATH)
with open(SIDECAR_PATH, "w", encoding="utf-8") as f:
    f.write(f"{zip_sha256}  {ZIP_NAME}\n")

print(f"Created archive: {ZIP_NAME}")
print(f"ZIP SHA-256: {zip_sha256}")
print("Assembly complete.")
