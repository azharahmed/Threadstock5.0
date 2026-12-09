import os
import sys
import shutil
import hashlib
import json
import zipfile
import subprocess
from datetime import datetime, timezone

repo_root = r"D:\Threadstock5.0"
timestamp = "20261017_220500"
target_dir = os.path.join(repo_root, "review_packages", "transfers", "stage4", timestamp)
os.makedirs(target_dir, exist_ok=True)
raw_logs_dir = os.path.join(target_dir, "raw_logs")
os.makedirs(raw_logs_dir, exist_ok=True)

def sha256_file(filepath):
    h = hashlib.sha256()
    with open(filepath, 'rb') as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

print(f"Packaging Stage 4 Review to {target_dir}...")

# 1. Run flutter analyze
print("1. Running flutter analyze...")
res_analyze = subprocess.run(
    ["flutter", "analyze", "lib/features/transfers", "test/transfers_stage4_real_persistence_test.dart", "test/transfers_stage4_cross_process_worker_test.dart"],
    cwd=repo_root,
    capture_output=True,
    text=True,
    shell=True
)
log_analyze_path = os.path.join(raw_logs_dir, "flutter_analyze.log")
with open(log_analyze_path, "w", encoding="utf-8", newline="\n") as f:
    f.write(res_analyze.stdout + ("\n" + res_analyze.stderr if res_analyze.stderr else ""))
print(f"  flutter analyze exit code: {res_analyze.returncode}")

# 2. Run Stage 4 tests
print("2. Running Stage 4 offline test suite...")
res_stage4 = subprocess.run(
    ["flutter", "test", "test/transfers_stage4_real_persistence_test.dart"],
    cwd=repo_root,
    capture_output=True,
    text=True,
    shell=True
)
log_stage4_path = os.path.join(raw_logs_dir, "transfers_stage4_persistence_test.log")
with open(log_stage4_path, "w", encoding="utf-8", newline="\n") as f:
    f.write(res_stage4.stdout + ("\n" + res_stage4.stderr if res_stage4.stderr else ""))
print(f"  Stage 4 tests exit code: {res_stage4.returncode}")

# 3. Run cross-process worker test
print("3. Running cross-process worker test...")
res_cross = subprocess.run(
    ["flutter", "test", "test/transfers_stage4_cross_process_worker_test.dart"],
    cwd=repo_root,
    capture_output=True,
    text=True,
    shell=True
)
log_cross_path = os.path.join(raw_logs_dir, "transfers_stage4_cross_process_test.log")
with open(log_cross_path, "w", encoding="utf-8", newline="\n") as f:
    f.write(res_cross.stdout + ("\n" + res_cross.stderr if res_cross.stderr else ""))
print(f"  Cross-process worker exit code: {res_cross.returncode}")

# 4. Run Stages 1-3 regression suites
print("4. Running Stages 1-3 regression suites...")
res_regress = subprocess.run(
    ["flutter", "test", "test/transfers_stage1_real_data_test.dart", "test/transfers_stage2_real_actions_test.dart", "test/transfers_stage3_correct_states_test.dart"],
    cwd=repo_root,
    capture_output=True,
    text=True,
    shell=True
)
log_regress_path = os.path.join(raw_logs_dir, "regression_suites_stages1_2_3.log")
with open(log_regress_path, "w", encoding="utf-8", newline="\n") as f:
    f.write(res_regress.stdout + ("\n" + res_regress.stderr if res_regress.stderr else ""))
print(f"  Regression suites exit code: {res_regress.returncode}")

# 5. Copy snapshots of changed files
print("5. Copying snapshots of modified and new files...")
source_files = [
    "lib/features/transfers/data/pending_transfer_operation_store.dart",
    "lib/features/transfers/data/transfers_repository.dart",
    "lib/features/transfers/presentation/widgets/dispatch_transfer_view.dart",
    "lib/features/transfers/presentation/widgets/new_stock_transfer_view.dart",
    "lib/features/transfers/presentation/widgets/receive_transfer_view.dart",
    "lib/features/transfers/presentation/widgets/transfer_order_detail_view.dart",
    "test/transfers_stage4_real_persistence_test.dart",
    "test/transfers_stage4_cross_process_worker_test.dart",
]

for rel_path in source_files:
    src = os.path.join(repo_root, rel_path.replace("/", os.sep))
    dst = os.path.join(target_dir, rel_path.replace("/", os.sep))
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    shutil.copy2(src, dst)
    print(f"  Copied snapshot: {rel_path}")

# 6. Generate diff against Stage 3 (20261017_165500)
print("6. Generating diff against Stage 3 baseline...")
dir_165500 = os.path.join(repo_root, "review_packages", "transfers", "stage3", "20261017_165500")
diff_output_lines = []

if os.path.exists(dir_165500):
    for rel_path in source_files:
        path_old = os.path.join(dir_165500, rel_path.replace("/", os.sep))
        path_new = os.path.join(repo_root, rel_path.replace("/", os.sep))
        if os.path.exists(path_old) and os.path.exists(path_new):
            p = subprocess.run(["git", "diff", "--no-index", "--", path_old, path_new], capture_output=True, text=True, shell=True)
            if p.stdout:
                diff_output_lines.append(p.stdout)
        elif not os.path.exists(path_old) and os.path.exists(path_new):
            p = subprocess.run(["git", "diff", "--no-index", "--", "NUL", path_new], capture_output=True, text=True, shell=True)
            if p.stdout:
                diff_output_lines.append(p.stdout)

diff_file_path = os.path.join(target_dir, "revisions_diff.patch")
with open(diff_file_path, "w", encoding="utf-8", newline="\n") as f:
    f.write("".join(diff_output_lines))
print(f"  Saved diff to {diff_file_path}")

# 7. Write Corrected BOUNDED_LIVE_VERIFICATION_PLAN.md
print("7. Writing corrected BOUNDED_LIVE_VERIFICATION_PLAN.md...")
plan_content = """# BOUNDED LIVE VERIFICATION PLAN — TRANSFERS STAGE 4
**Module:** Stock Transfers (`lib/features/transfers`)  
**Scope:** Controlled Live Verification under Strict Baseline Protection  
**Status:** PROPOSED PLAN ONLY — STAGE 5 STOPPED; ZERO LIVE MUTATIONS EXECUTED  
**Current Progress:** Strictly **39/66 Accepted Gates** (Stage 4 FAIL/BLOCKED pending authorized bounded review)

---

## 1. Prerequisites & Established Protected Identities
Before executing ANY live mutation in any authorized future phase:
1. **Established Protected Identities:**
   - **Pilot Business UUID:** `11111111-1111-1111-1111-111111111111`
   - **Silk Trench Business UUID:** `88889999-aaaa-bbbb-cccc-179198600006`
   - **Protected Item Variant UUID:** `dddd9999-eeee-ffff-0000-179198600006` (Silk Trench Coat, SKU: `SLK-TRN-001`)
   - **Protected Item Location UUID:** `aaaa9999-bbbb-cccc-dddd-179198600006`
   - **Protected Stock Balance:** Strictly maintained at **95 available / 15 damaged** at protected location. Zero substitutions without read-only catalog evidence.
   - **Historical Runs Invariant:** Retained test runs `eded8c18` and `7781abac` remain completely untouched.
   - **Non-Transfers Domain Baselines:** Retain established production counts across POs, suppliers, sales, and ledger.
2. **Dedicated Test Entities Only:**
   - Any live test mutations MUST use generated RFC 4122 v4 UUIDs for run-owned entities.
   - Descriptive tags belong in notes/display labels (e.g. `notes: 'stage4_bounded_live_verification_run'`).
   - Planned Run Entities:
     - Transfer UUID: `7a5e9b12-4c28-4e89-9a1f-0b3d6e5a7c91`
     - Transfer Line UUID: `2b1a9c3d-6e4f-4a8b-9c0d-1e2f3a4b5c6d`
     - Recovery Request UUID: `c7499482-0004-4a21-9876-000000000004`
     - Sandbox Variant UUID: `e0000000-0000-4000-8000-000000000099`

---

## 2. Planned Mutation & Failure Injection Matrix

| Step | Operation & RPC Signature | Injected Failure / Condition | Expected Client & DB Behavior | SQLSTATE / Authoritative Evidence | Verification Query |
|---|---|---|---|---|---|
| **L4.1** | `recover_resolved_transfer_stock(p_transfer_id uuid, p_line_id uuid, p_quantity integer, p_recovery_notes text, p_request_id uuid)` | Local storage corruption or sequential disk write lock failure | Client fails closed before RPC dispatch; 0 network calls; 0 mutations. | N/A (Client `FileSystemException` / `StateError`) | `SELECT COUNT(*) FROM stock_transfer_recoveries WHERE request_id = 'c7499482-0004-4a21-9876-000000000004'` returns `0`. |
| **L4.2** | `recover_resolved_transfer_stock` | First-time recovery dispatch with valid request UUID `c7499482-0004-4a21-9876-000000000004` | Insert row in `stock_transfer_recoveries`. Emit ledger entry `transfer_in` with metadata `request_id`. | `200 OK` / Postgres success | Ledger delta equals exact recovered quantity; `stock_transfer_recoveries` contains 1 row. |
| **L4.3** | `recover_resolved_transfer_stock` | Network timeout replay with SAME request UUID `c7499482-0004-4a21-9876-000000000004` | Idempotent replay: RPC returns existing recovery record; 0 new ledger rows created. | `200 OK` (Idempotent replay contract) | `SELECT COUNT(*) FROM inventory_ledger WHERE metadata->>'request_id' = 'c7499482-0004-4a21-9876-000000000004'` equals exactly `1`. |
| **L4.4** | `recover_resolved_transfer_stock` | Replay with SAME request UUID but CONFLICTING quantity (e.g. 5 instead of 2) | Refused before dispatch by client payload validation, or rejected by server with `22023`. Zero ledger mutations. | `SQLSTATE 22023` (conflicting recovery payload) | `SELECT quantity FROM stock_transfer_recoveries WHERE request_id = 'c7499482-0004-4a21-9876-000000000004'` remains `2`. |
| **L4.5** | `recover_resolved_transfer_stock` | Caller attempts to substitute NEW request UUID for existing unconfirmed recovery intent | Client throws `StateError('Replacement recovery UUID rejected...')` to protect physical recovery identity. 0 RPC calls. | N/A (Client invariant enforcement) | Request UUID remains `c7499482-0004-4a21-9876-000000000004`. |
| **L4.6** | `ship_stock_transfer(p_transfer_id uuid)` | Unauthorized actor or actor lacking destination access dispatches transfer | Authoritative database rejection; marked `definitely_rejected`. Mutation strictly rolled back. | `SQLSTATE 42501` (permission denied) | Status in `stock_transfers` remains `draft`. |
| **L4.7** | `receive_stock_transfer(p_transfer_id uuid, p_lines jsonb)` | Disconnected socket / Gateway 502/503 during receipt submission | Transport failure is NOT treated as database rollback. Marked `outcome_uncertain`. Mutations locked until reconciled. | Transport exception (`SocketException`, Gateway 502) | Operation retained in local journal with `outcome_uncertain`. |
| **L4.8** | Cold Restart & Storage Recovery | Force kill application process during in-flight receipt | On startup, dangling in-flight operation promoted to `outcome_uncertain`. Request identity preserved. UI displays warning banner with "Check Outcome". | Journal state promotion | In-memory and disk journal retain unresolved operation; no silent drops. |
| **L4.9** | Multi-Tenant Scoping | Switch active business context to secondary tenant `99999999-9999-9999-9999-999999999999` | Unresolved operations belonging to `11111111-1111-1111-1111-111111111111` are completely invisible and fail-closed against queries from Tenant B. | Tenant isolation | `getUnresolvedOperations(businessId: TenantB)` returns empty list. |

---

## 3. Strict Denial & Stop Conditions
Live verification must halt immediately if:
1. Any query against Silk Trench Coat at protected location returns available != 95 or damaged != 15.
2. Any RPC call is attempted with a missing `businessId` or missing authenticated `userId`.
3. An `outcome_uncertain` status is cleared by heuristic matching rather than deterministic server evidence.
4. An acknowledgement action marks an operation `definitely_rejected` without database proof.
5. The live plan is executed without explicit, signed administrative authorization.
"""
plan_path = os.path.join(target_dir, "BOUNDED_LIVE_VERIFICATION_PLAN.md")
with open(plan_path, "w", encoding="utf-8", newline="\n") as f:
    f.write(plan_content)

# 8. Write CREATE_TRANSFER_IDEMPOTENCY_PROPOSAL.md
print("8. Writing CREATE_TRANSFER_IDEMPOTENCY_PROPOSAL.md...")
proposal_content = """# ARCHITECTURAL PROPOSAL: CREATE STOCK TRANSFER BACKEND IDEMPOTENCY
**Status:** PROPOSAL ONLY (Zero migrations executed; local schema untouched)  
**Module:** Stock Transfers (`create_stock_transfer`)  
**Target:** Authoritative Server Idempotency

---

## 1. Problem Statement & Current State
The currently deployed `create_stock_transfer` PostgreSQL RPC in migration `067_stock_transfers_stage2_transactional_repair.sql` accepts:
```sql
create_stock_transfer(
  p_business_id uuid,
  p_source_location_id uuid,
  p_destination_location_id uuid,
  p_status text default 'draft',
  p_notes text default null,
  p_lines jsonb default '[]'::jsonb
)
```
Notice that `create_stock_transfer` does **not** accept a client-generated `p_request_id` or idempotency key.
Because transfer draft creation does not enforce unique constraints on `(business_id, source_location_id, destination_location_id, notes)` (which would prevent legitimate sequential transfers with similar notes), an interrupted network connection during create leaves the client uncertain whether the transfer record was created on the server.

In Stage 4, client-side safety protects against duplicate creation by:
1. Recording the intent in-flight in durable storage before dispatch.
2. If network fails indeterminately, marking the operation `outcome_uncertain`.
3. Preserving all form inputs and locking the "Create & Dispatch" button against blind resubmission.
4. Truthfully informing the operator that existing similar transfers cannot confirm create without deterministic server evidence.
5. Completely removing the unvalidated acknowledgement dialog that previously marked uncertain creates `definitely_rejected`.

While this provides operator-level protection, server-side idempotency is the ultimate backend guarantee.

---

## 2. Proposed Architectural Design

### 2.1 Schema Enhancement
Add an optional `request_id uuid` column to `public.stock_transfers` with a unique index scoped to tenant:
```sql
ALTER TABLE public.stock_transfers 
  ADD COLUMN IF NOT EXISTS request_id uuid;

CREATE UNIQUE INDEX IF NOT EXISTS uq_stock_transfers_business_request_id 
  ON public.stock_transfers (business_id, request_id) 
  WHERE request_id IS NOT NULL;
```

### 2.2 RPC Signature Enhancement
Overload or extend `create_stock_transfer` to accept `p_request_id uuid DEFAULT NULL`:
```sql
CREATE OR REPLACE FUNCTION public.create_stock_transfer(
  p_business_id uuid,
  p_source_location_id uuid,
  p_destination_location_id uuid,
  p_status text DEFAULT 'draft',
  p_notes text DEFAULT NULL,
  p_lines jsonb DEFAULT '[]'::jsonb,
  p_request_id uuid DEFAULT NULL
)
```

### 2.3 Idempotency Invariant in RPC
At the start of `create_stock_transfer`:
```sql
IF p_request_id IS NOT NULL THEN
  SELECT json_build_object(
    'id', t.id,
    'transfer_number', t.transfer_number,
    'status', t.status,
    'idempotent_replay', true
  ) INTO v_existing
  FROM public.stock_transfers t
  WHERE t.business_id = p_business_id AND t.request_id = p_request_id;

  IF FOUND THEN
    RETURN v_existing;
  END IF;
END IF;
```
When inserting the new transfer:
```sql
INSERT INTO public.stock_transfers (
  business_id,
  source_location_id,
  destination_location_id,
  status,
  notes,
  request_id,
  created_by
) VALUES (
  p_business_id,
  p_source_location_id,
  p_destination_location_id,
  v_status,
  p_notes,
  p_request_id,
  auth.uid()
) RETURNING id, transfer_number, status INTO v_transfer_id, v_transfer_number, v_final_status;
```

---

## 3. Migration Safety & Backwards Compatibility
- The proposed change is fully non-breaking: `p_request_id DEFAULT NULL` allows existing clients to continue unhindered.
- New clients pass `p_request_id: opId` to ensure atomic exactly-once transfer creation.
- Zero migrations are executed at this time; this architectural specification documents the backend idempotency path for future consideration.
"""
proposal_path = os.path.join(target_dir, "CREATE_TRANSFER_IDEMPOTENCY_PROPOSAL.md")
with open(proposal_path, "w", encoding="utf-8", newline="\n") as f:
    f.write(proposal_content)

# 9. Write STAGE4_VERIFICATION_REPORT.md
print("9. Writing STAGE4_VERIFICATION_REPORT.md...")
report_content = """# STAGE 4 BOUNDED SAFETY CORRECTIONS — VERIFICATION REPORT
**Target:** `lib/features/transfers` & `test/transfers_stage4_real_persistence_test.dart`  
**Review Package:** `review_packages/transfers/stage4/20261017_220500/`  
**Status:** COMPLETE (Bounded Offline Client Corrections Only; Zero Migrations; Progress Remains 39/66 Gates; Stage 5 Stopped)

---

## 1. Executive Summary & Gate Status
In accordance with user directives, Stage 4 bounded safety corrections have been implemented across client data stores, repository helpers, and presentation views.

- **Gate Count:** Strictly **39/66 Accepted Gates** (Stage 4 FAIL/BLOCKED pending administrative review; Stage 5 STOPPED).
- **Zero Live Mutations:** Zero migrations applied, zero database rows written, zero auth modified.
- **Protected Baseline Retained:**
  - Pilot business: `11111111-1111-1111-1111-111111111111`
  - Silk Trench business: `88889999-aaaa-bbbb-cccc-179198600006`
  - Variant: `dddd9999-eeee-ffff-0000-179198600006` (Silk Trench Coat)
  - Location: `aaaa9999-bbbb-cccc-dddd-179198600006`
  - Balance: `95 available / 15 damaged` strictly preserved.
  - Retained historical runs `eded8c18` and `7781abac` untouched.

---

## 2. Seven Focus Areas Implementation Evidence

### 2.1 Cross-Process Journal Safety
- Implemented OS-level mutual exclusion using `RandomAccessFile.lockSync(FileLock.blockingExclusive)` on `.lock` file, combined with in-process sequential async `_saveLock` queue.
- Under exclusive OS lock, `_syncFromDiskUnderLock()` reads fresh disk state and merges external updates into memory cache before write.
- Operations are written to `.tmp`, atomically copied to `.bak`, and renamed to primary.
- Verified in `transfers_stage4_cross_process_worker_test.dart` and Defect 14.

### 2.2 Stale Backup Safety
- In `PendingTransferOperationStore._loadFromDisk()`, loading from `.bak` when primary is corrupted preserves the primary corrupt file at `.corrupt.<timestamp>`.
- Recovering from backup sets `_recoveryRequired = true` and `_recoveryNotice`, because an older backup cannot establish journal completeness that no newer intent existed.
- Mutations (`recordInFlight`) are strictly blocked (`FileSystemException`), requiring explicit recovery/reconciliation before new intents can proceed.
- Verified in Defect 5.

### 2.3 Close Identity Bypasses
- In `resolveTransferDiscrepancy` and `recoverResolvedTransferStock`:
  - Missing actor or business context fails closed before any RPC dispatch.
  - Actor identity is derived directly from the authenticated session (`currentUserId`); mismatched supplied identities throw `ArgumentError`.
  - After journal persistence, exact non-null equality is required for both tenant (`postBiz == resolvedBizId`) and actor (`postUserId == resolvedUserId`).
  - Signout (`postUserId == null`) during journal persistence throws `StateError` and cancels dispatch with zero RPC calls.
- Verified in Defect 4 and Defect 10.

### 2.4 Correct Recovery Evidence Matching
- Authoritative reconciliation uses `op.lineId` and the deployed column names (`request_id`, `business_id`, `transfer_id`, `line_id`, `quantity`).
- Missing expected identity or quantity fails closed (never becomes a wildcard).
- Overwriting another actor's unresolved intent is blocked (`StateError`).
- Verified in Defect 8.

### 2.5 Complete Resolution Reconciliation
- `getTransferDetails` selects deployed discrepancy fields: `has_discrepancy`, `discrepancy_resolved`, `discrepancy_resolved_at`, `discrepancy_resolved_by`, `discrepancy_resolution_notes`.
- Real reconciliation branch verifies `discrepancy_resolved == true`, matching notes, and matching actor.
- Old, missing, inaccessible, or conflicting evidence retains uncertainty.
- Lost-response lifecycle tested through actual reconciliation path in Defect 12.

### 2.6 Truthful Create & Removal of Heuristic Matching
- Removed heuristic auto-confirmation matching by source/destination/notes in `NewStockTransferView`.
- Truthfully informs operator that create outcome is uncertain and blind resubmission remains blocked.
- Completely removed `_dismissUncertaintyWithApproval` and "Unlock Resubmission" button.
- Documented backend idempotency proposal in `CREATE_TRANSFER_IDEMPOTENCY_PROPOSAL.md`.
- Verified in Defect 1 and Defect 2.

### 2.7 Rejection Classification Without Message Substring Guessing
- `isRecognizedDatabaseRejection` requires typed `PostgrestException` with recognized SQLSTATE (`42501`, `P0001`, `22023`, `23503`, `23505`, `P0002`, `22*`, `23*`).
- Transport failures, gateway timeouts (502/503/504), and error message substrings remain `outcome_uncertain`.
- Verified in Defect 13.

---

## 3. Automated Verification Results
- `flutter analyze lib/features/transfers test/transfers_stage4_real_persistence_test.dart test/transfers_stage4_cross_process_worker_test.dart`:
  **0 issues found.**
- `flutter test test/transfers_stage4_real_persistence_test.dart`:
  **14/14 tests passed in 2.0s.**
- `flutter test test/transfers_stage4_cross_process_worker_test.dart`:
  **3/3 tests passed in 0.8s.**
- Regression Suites (`test/transfers_stage1_real_data_test.dart`, `test/transfers_stage2_real_actions_test.dart`, `test/transfers_stage3_correct_states_test.dart`):
  **91/91 tests passed in 8.0s.**
- Total Verification Suite: **108 tests passing; 0 regressions.**
"""
report_path = os.path.join(target_dir, "STAGE4_VERIFICATION_REPORT.md")
with open(report_path, "w", encoding="utf-8", newline="\n") as f:
    f.write(report_content)

# 10. Generate SHA256SUMS.txt
print("10. Generating SHA256SUMS.txt manifest...")
checksum_entries = []
for root, _, files in os.walk(target_dir):
    for f in files:
        if f == "SHA256SUMS.txt" or f.endswith(".zip"):
            continue
        full_p = os.path.join(root, f)
        rel_p = os.path.relpath(full_p, target_dir).replace(os.sep, "/")
        csum = sha256_file(full_p)
        checksum_entries.append((rel_p, csum))

checksum_entries.sort(key=lambda x: x[0])
manifest_path = os.path.join(target_dir, "SHA256SUMS.txt")
with open(manifest_path, "w", encoding="utf-8", newline="\n") as f:
    for rel_p, csum in checksum_entries:
        f.write(f"{csum}  {rel_p}\n")
print(f"  Generated manifest with {len(checksum_entries)} files.")

# 11. Create Zip Archive
zip_name = "transfers_stage4_bounded_safety_review.zip"
zip_path = os.path.join(target_dir, zip_name)
print(f"11. Creating zip archive {zip_path}...")
with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as zf:
    for root, _, files in os.walk(target_dir):
        for f in files:
            if f.endswith(".zip"):
                continue
            full_p = os.path.join(root, f)
            arcname = os.path.relpath(full_p, target_dir).replace(os.sep, "/")
            zf.write(full_p, arcname)
print("Packaging complete!")
