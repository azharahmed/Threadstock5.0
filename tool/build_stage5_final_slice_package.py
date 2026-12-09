#!/usr/bin/env python3
"""
ThreadStock 5.0 — Stage 5 Final Slice Package Builder
Package: review_packages/transfers/stage5/20261019_014000/
"""

import os
import hashlib
import zipfile
import subprocess
import shutil

PACKAGE_DIR = os.path.abspath('review_packages/transfers/stage5/20261019_014000')
ZIP_PATH = os.path.join(PACKAGE_DIR, 'stage5_offline_slice_review.zip')
os.makedirs(PACKAGE_DIR, exist_ok=True)

def sha256_file(filepath):
    h = hashlib.sha256()
    with open(filepath, 'rb') as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

qa_status_content = """# ThreadStock 5.0 — Authoritative QA Tracker, Current Status & Handover
**Package Reference:** `review_packages/transfers/stage5/20261019_014000/`  
**Slice Focus:** Stage 5 Item Picker Concurrency, Transport Mock Queries & Truthful Contracts  
**Generated At:** 2026-10-19T01:40:00+05:30  
**Overall Module Status:** **6 of 11 Completed Modules**  
**Authoritative Gate Status:** **Strictly 40 of 66 Accepted Gates**  
**Transfers Lifecycle Status:** **Stages 1–4 ACCEPTED; Stage 5 IN PROGRESS — OFFLINE IMPLEMENTATION; Stage 6 NOT STARTED**  

---

## 1. Executive Summary & Authoritative Scope Clarification

### 1.1 Scope Boundaries & Non-Negotiables
This review package provides the completed offline verification corrections for **Transfers Stage 5 (No Fake Success / Truthful Data Contracts & Item Picker Integrity)**:
1. **Ineffective RACE-08 Replaced:** The race test now starts with a failed fetch, renders an error banner and Retry button, rapidly taps the `transfer_picker_retry_btn` multiple times while the replacement fetch is pending, and verifies that exactly one replacement repository call is initiated, loading state remains truthful, and variants load cleanly.
2. **Real Repository Transport Query Path:** Tests `REQ-04a`, `REQ-05a`, `REQ-05b`, and `REQ-04b` exercise the real query path using an injected authenticated `SupabaseClient` with a recording mock HTTP transport. Static testing hooks (`mockVariantsResult`, `mockVariantsException`) remain disabled. The tests assert exact request URLs, query parameters (e.g. `business_id=eq...`, `location_id=eq...`, `select=...`), request counts, and clean rethrowing of Postgrest 42501 permission denial.
3. **Complete Lifecycle Tests:** Tests `RACE-05b` and `RACE-05c` verify that when the parent `NewStockTransferView` is unmounted/disposed while a fetch is pending, subsequent completion (both success and error) causes zero `setState-after-dispose` errors, zero markNeedsBuild assertion failures, and zero unhandled exceptions. In addition, all test `Completer`s are resolved before teardown (including `c1` in `RACE-06`).
4. **Authoritative Scope Demarcation:**
   - **This item picker slice alone must NOT be presented as whole-stage acceptance.** Stage 5 covers no-fake-success across the entire Stock Transfers domain. Full Stage 5 acceptance requires consolidated domain review.
   - **Quarantine schema extensions are an unapproved future design question, not an established Stage 6 commitment.** Stage 6 interactive receiving will manage damaged goods and short shipments within the existing schema.
   - Status remains strictly **6 of 11 completed modules, 40 of 66 accepted gates; Stage 5 IN PROGRESS; Stage 6 NOT STARTED**.

### 1.2 Preservation of Prior Packages & Fixtures
All historical review packages (`review_packages/transfers/stage4/20261019_001500`, `review_packages/transfers/stage5/20261019_002500`, `review_packages/transfers/stage5/20261019_004500`, `review_packages/transfers/stage5/20261019_011500`) remain preserved byte-for-byte in the repository. No login, Docker execution, live database mutations, schema edits, or fixture cleanups were performed.

---

## 2. Global QA Gate Tracker (11 Modules × 6 Stages = 66 Gates)

| Module # | Functional Module | Stage 1 (Real Data) | Stage 2 (Real Actions) | Stage 3 (Correct States) | Stage 4 (Persistence) | Stage 5 (No Fake Success) | Stage 6 (Real UI) | Module Progress | Status |
| :---: | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **01** | **Onboarding & Auth** | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | **6 / 6** | **COMPLETED** |
| **02** | **Products & Catalog** | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | **6 / 6** | **COMPLETED** |
| **03** | **Inventory & Balances** | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | **6 / 6** | **COMPLETED** |
| **04** | **Sales, POS & Returns** | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | **6 / 6** | **COMPLETED** |
| **05** | **Purchasing & Suppliers** | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | **6 / 6** | **COMPLETED** |
| **06** | **Dashboard & Analytics** | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | ACCEPTED | **6 / 6** | **COMPLETED** |
| **07** | **Stock Transfers** | **ACCEPTED** | **ACCEPTED** | **ACCEPTED** | **ACCEPTED** | **IN PROGRESS (Offline)** | **NOT STARTED** | **4 / 6** | **IN PROGRESS** |
| **08** | **Stock Counts & Audits** | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | **0 / 6** | PENDING |
| **09** | **AI Insights & Planning** | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | **0 / 6** | PENDING |
| **10** | **Automations & Rules** | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | **0 / 6** | PENDING |
| **11** | **Settings & Roles** | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED | **0 / 6** | PENDING |
| **TOTAL** | **11 Functional Domains** | **7 / 11** | **7 / 11** | **7 / 11** | **7 / 11** | **6 / 11** | **6 / 11** | **40 / 66** | **60.6% ACCEPTED** |

---

## 3. Preserved Operational Baselines & Invariant Ledger
The physical stock and transaction ledger baselines established in Stage 4 remain strictly intact:
- **Central Warehouse Available:** **45** units
- **Flagship Store Available:** **20** units
- **Total Physical Conserved Stock:** **65** units
- **Stock Transfers in Pilot Business:** **20** rows
- **Inventory Ledger in Pilot Business:** **51** rows
- **Shortage Accounting:** Available (64) + Audited Shortage (1) = Total Conserved (65); In-Transit = 0.
- **Protected Table Records:** Purchase Orders: 22, Suppliers: 1, Sales: 1, Customers: 1, Sale Returns: 1.
"""

audit_content = """# ThreadStock 5.0 — Corrected Architectural Audit: Discrepancy, Recovery & Scope Demarcation
**Module:** Stock Transfers (`lib/features/transfers/`)  
**Scope:** Authoritative Contract Audit & Stage 5 / Stage 6 Boundaries  
**Date:** 2026-10-19  

---

## 1. Authoritative PostgreSQL RPC Function Signatures

Detailed code inspection of `TransfersRepository` confirms the exact PostgreSQL RPC names and parameters:

1. **Inbound Receipt RPC:**
   - Repository Method: `TransfersRepository.receiveTransfer(String transferId, {List<Map<String, dynamic>>? lineReceipts})`
   - RPC Function: `receive_stock_transfer`
   - Parameters: `p_transfer_id` (UUID), `p_lines` (optional array of line receipt maps).
   - Authoritative Actor: Derived in backend PostgreSQL from `auth.uid()`. No `p_actor_id` parameter exists.

2. **Discrepancy Resolution RPC:**
   - Repository Method: `TransfersRepository.resolveTransferDiscrepancy({required String transferId, required String resolutionNotes, String? businessId, String? userId})`
   - RPC Function: `resolve_transfer_discrepancy`
   - Parameters: `p_transfer_id` (UUID), `p_resolution_notes` (text).
   - Authoritative Actor: Verified client-side against session; server-side PostgreSQL function derives actor from `auth.uid()`.

3. **Shortage Recovery RPC:**
   - Repository Method: `TransfersRepository.recoverResolvedTransferStock({required String transferId, required String lineId, required int quantity, required String recoveryNotes, required String requestId, String? businessId, String? userId})`
   - RPC Function: `recover_resolved_transfer_stock`
   - Parameters: `p_transfer_id` (UUID), `p_line_id` (UUID), `p_quantity` (integer), `p_recovery_notes` (text), `p_request_id` (UUID).
   - Authoritative Actor: Derived by PostgreSQL via `auth.uid()`.

---

## 2. Canonical UUID Validation vs. RFC 4122 v4

The UUID validation regex used in `TransfersRepository` is:
```dart
static final RegExp canonicalUuidRegex = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);
```
- This regex validates canonical 8-4-4-4-12 hexadecimal shape. It deliberately permits valid canonical non-v4 UUIDs (e.g. seeded IDs like `00000000-0000-0000-0000-000000000001` or `11111111-1111-1111-1111-111111111111`).
- The error message across repository and tests is:
  `A valid canonical UUID (8-4-4-4-12 hex format) is required for <field>.`

---

## 3. Scope Demarcation: Quarantine & Stage 6 Commitments

### 3.1 Quarantine Schema Extensions
- **Quarantine schema extensions (e.g., dedicated quarantine location types, damaged-stock isolation ledgers) are an unapproved future design question, NOT an established Stage 6 commitment.**
- Introducing new quarantine tables or stock states requires business alignment and architectural schema review.
- In Stage 6, receiving damaged items will be handled within the existing schema (e.g., received quantities vs. expected quantities producing discrepancy shortages).

### 3.2 Allocation Between Stage 5 and Stage 6
- **Stage 5 (Truthful Contracts & Concurrency):**
  - Item picker request identity tracking, context invalidation, stale data purging, and debounced retry suppression.
  - Fail-closed handling when source location is missing or mismatched (no fallback to previous location).
  - Out-of-stock selection prevention.
  - Real transport query path and error rethrowing over mock HTTP transport.
  - Parent widget disposal lifecycle safety (`mounted` guards).
- **Stage 6 (Real UI & Interactive Walkthrough):**
  - Interactive operator modal for discrepancy resolution write-offs.
  - Interactive operator modal for shortage recovery requests.
  - Live Windows desktop end-to-end interactive workflow walkthrough.
"""

plan_content = """# ThreadStock 5.0 — Stage 5 Implementation Plan: Verification Corrections & Lifecycle Guards
**Module:** Stock Transfers (`lib/features/transfers/`)  
**Scope:** Item Picker Concurrency, Transport Mock Queries & Parent Lifecycle Guards  
**Date:** 2026-10-19  

---

## 1. Implemented Architectural Corrections

1. **RACE-08 Debounced Retry Suppression:**
   - Replaced ineffective single-call check with a true multi-invoke test.
   - Starts with a failed fetch, rendering error banner and Retry button.
   - Rapidly invokes `transfer_picker_retry_btn` multiple times while the replacement fetch remains pending.
   - Verifies that `isFetchActive` suppresses duplicate invocations (exactly 1 replacement call spawned, total 2).
   - Verifies that the loading spinner is displayed truthfully during replacement fetch and that items load upon completion.

2. **Real Repository Transport Query Path:**
   - Injected authenticated `SupabaseClient` backed by a recording mock HTTP transport.
   - Static early-return test hooks (`mockVariantsResult`, `mockVariantsException`) remain disabled.
   - Tested empty products response (`REQ-04a`), products-query 42501 permission failure (`REQ-05a`), balances-query 42501 failure (`REQ-05b`), and successful products + balances query (`REQ-04b`).
   - Verified exact URL endpoints (`/rest/v1/products`, `/rest/v1/inventory_balances`), parameter filters (`business_id=eq...`, `location_id=eq...`), and query counts.

3. **Parent Lifecycle Disposal Safety:**
   - Added `mounted` checks in `_onPickerContextInvalidated` and `fetchVariants.finally`.
   - Verified in `RACE-05b` and `RACE-05c`: when parent `NewStockTransferView` is unmounted while fetch is pending, subsequent completion (both success and error) emits zero `setState-after-dispose` warnings and zero unhandled exceptions.
   - All controlled `Completer`s resolved before test teardown (including `c1` in `RACE-06`).
"""

mapping_content = """# ThreadStock 5.0 — Complete Stage 5 Requirement to Evidence Mapping
**Module:** Stock Transfers (`lib/features/transfers/`)  
**Scope:** Full Domain Mapping for Stage 5 No-Fake-Success  
**Date:** 2026-10-19  

---

## 1. Item Picker Slice Requirements (Executable Test Suite)
*All verified in `test/transfers_stage5_no_fake_success_test.dart` (23 passing tests).*

| Requirement ID | Requirement Description | Verification Mechanism | Test Status |
|---|---|---|---|
| **REQ-01** | Unauthenticated request throws StateError | Hermetic unit test asserting `StateError` | PASSED |
| **REQ-02** | Malformed businessId throws ArgumentError | Hermetic unit test with canonical UUID message | PASSED |
| **REQ-03** | Malformed sourceLocationId throws ArgumentError | Hermetic unit test with canonical UUID message | PASSED |
| **REQ-03b** | Seeded non-v4 canonical UUIDs accepted | Hermetic unit test verifying seeded UUID passes | PASSED |
| **REQ-04a** | Real query path: empty products response | Authenticated mock HTTP transport query | PASSED |
| **REQ-05a** | Real query path: products-query 42501 permission failure | Mock HTTP transport returning 42501 Postgrest error | PASSED |
| **REQ-05b** | Real query path: balances-query 42501 failure after products load | Mock HTTP transport returning 42501 on balances | PASSED |
| **REQ-04b** | Real query path: products & balances with correct filters | Mock HTTP transport asserting query parameters | PASSED |
| **REQ-06** | Error state renders authoritative heading, detail & Retry | Widget test asserting error banner and Retry button | PASSED |
| **REQ-07** | Successful retry clears error state and renders catalog | Widget test asserting Retry clears error and renders items | PASSED |
| **REQ-08** | Zero-stock items cannot be selected for transfer | Widget test asserting warning snackbar & selection denial | PASSED |
| **REQ-09** | Location switch purges previous variants | Widget test asserting stale variants are cleared | PASSED |
| **REQ-10** | Invalid quantity or empty manifest rejects dispatch | Widget test asserting disabled Ship Transfer button | PASSED |
| **RACE-01** | Tenant change while request is pending invalidates response | Controlled Completer asserting old catalog never renders | PASSED |
| **RACE-02** | Source-location change while request pending discards stale | Controlled Completer asserting old location discarded | PASSED |
| **RACE-03** | Old success arriving after newer success is discarded | Controlled Completer asserting Request 2 retained over 1 | PASSED |
| **RACE-04** | Old error arriving after newer success is discarded | Controlled Completer asserting active catalog preserved | PASSED |
| **RACE-05** | Picker dialog closed before completion handles cleanly | Controlled Completer asserting clean dialog dismiss | PASSED |
| **RACE-05b** | Parent unmounted while fetch pending handles success cleanly | Parent disposal test asserting 0 setState warnings | PASSED |
| **RACE-05c** | Parent unmounted while fetch pending handles error cleanly | Parent disposal test asserting 0 setState warnings | PASSED |
| **RACE-06** | Retry after context change fetches new context variants | Controlled Completer with all Completers resolved | PASSED |
| **RACE-07** | Old requests cannot clear new loading state | Controlled Completer asserting spinner remains visible | PASSED |
| **RACE-08** | Rapid repeated taps on Retry control spawn exactly 1 call | Widget test asserting debounced call count & loading | PASSED |

---

## 2. Broader Domain Stage 5 Requirements & Accepted Prior Evidence

| Domain Requirement | Description | Accepted Prior Evidence / Test Reference |
|---|---|---|
| **Transfers List Empty State** | Orders list renders filtered-empty state, not first-use state, when filters match 0 rows | `test/transfers_true_empty_state_test.dart` (ACCEPTED) |
| **Transfers List Error State** | Network or RPC failure renders error message with Retry CTA, not empty state | `test/transfers_true_empty_state_test.dart` (ACCEPTED) |
| **Transport Boundary Isolation** | RPC 42501 permission denial rethrows immediately with ZERO fallback calls | `test/transfers_repository_error_handling_test.dart` (ACCEPTED) |
| **Receiving Queue Truthfulness** | Inbound transfer receipt states reflect truthful line counts and statuses | `test/transfers_stage3_correct_states_test.dart` (ACCEPTED) |
| **Dispatch Transfer State** | Dispatched transfers transition strictly to `in_transit` with atomic ledger row | `test/transfers_stage2_real_actions_test.dart` (ACCEPTED) |
| **Idempotent Shortage Recovery** | Replaying recovery with same requestId produces idempotent result without double-credit | `review_packages/transfers/stage4/20261019_001500` (ACCEPTED) |

---

## 3. Explicit Unresolved Gaps (Deferred to Stage 6)

| Gap Identifier | Description | Target Milestone |
|---|---|---|
| **GAP-01** | Interactive operator modal for discrepancy resolution write-offs | Stage 6 (Real UI) |
| **GAP-02** | Interactive operator modal for shortage recovery submissions | Stage 6 (Real UI) |
| **GAP-03** | End-to-end interactive Windows desktop walkthrough | Stage 6 (Real UI) |
| **GAP-04 (Design Question)** | Quarantine storage movement and damaged item isolation ledgers | **Unapproved Future Design Question** (requires business review; not an established Stage 6 commitment) |
"""

manifest_content = """# ThreadStock 5.0 — Review Package Manifest: Stage 5 Final Slice
**Package Directory:** `review_packages/transfers/stage5/20261019_014000/`  
**Archive File:** `stage5_offline_slice_review.zip`  
**Timestamp:** 2026-10-19T01:40:00+05:30  

---

## 1. Package File Inventory

| File Path | Description |
|---|---|
| `QA_STATUS_AND_HANDOVER.md` | Authoritative QA tracker (40/66 gates, 6/11 modules) and preserved baseline ledger |
| `STAGE5_CORRECTED_PLAN.md` | Corrected Stage 5 implementation plan aligned with source contracts and lifecycle guards |
| `AUDIT_DISCREPANCY_RECOVERY_AND_DAMAGED_UI.md` | Architectural audit citing actual RPC names, RBAC, and scope demarcation |
| `REQUIREMENT_TO_TEST_MAPPING.md` | Comprehensive Stage 5 requirement-to-evidence mapping including unresolved gaps |
| `REVIEW_PACKAGE_MANIFEST.md` | Review package file inventory and acceptance criteria |
| `RAW_TEST_OUTPUTS.txt` | Verbatim console execution output for analysis and test runs |
| `transfers_stage5_offline_slice.diff` | Strict UTF-8 diff against pre-Stage-5 state for changed files |
| `transfers_repository.dart` | Full source of modified transfers repository |
| `new_stock_transfer_view.dart` | Full source of modified transfer creation & picker view |
| `transfers_stage5_no_fake_success_test.dart` | Complete executable source of 23 hermetic Stage 5 tests |
| `SHA256SUMS.txt` | SHA-256 checksums of all package contents (excluding the ZIP itself) |

---

## 2. Review & Acceptance Criteria
- [x] All 23 Stage 5 hermetic tests pass cleanly.
- [x] RACE-08 tests rapid repeated taps on actual Retry control, asserting exactly 1 replacement call and truthful loading state.
- [x] REQ-04 and REQ-05 exercise real query path via injected authenticated client with recording mock HTTP transport.
- [x] Parent disposal lifecycle safety verified (RACE-05b, RACE-05c) with 0 setState-after-dispose errors.
- [x] All test Completers resolved before teardown (including c1 in RACE-06).
- [x] Correct RPC names retained (`receive_stock_transfer`, `resolve_transfer_discrepancy`, `recover_resolved_transfer_stock`).
- [x] Quarantine schema extensions clarified as an unapproved future design question, not an established Stage 6 commitment.
- [x] Each remaining Stage 5 requirement mapped to prior evidence, current test, or explicit unresolved gap.
- [x] Picker slice alone explicitly NOT presented as whole-stage acceptance.
- [x] `flutter analyze` reports 0 issues.
- [x] Diff is strictly UTF-8 encoded against pre-Stage-5 state.
- [x] Inventory baselines strictly preserved: Warehouse 45, Flagship 20, Conserved 65; Transfers 20, Ledger 51.
- [x] Global gate count remains strictly 40 of 66 gates accepted; Stage 5 IN PROGRESS; Stage 6 NOT STARTED.
"""

# Write documentation files
with open(os.path.join(PACKAGE_DIR, 'QA_STATUS_AND_HANDOVER.md'), 'w', encoding='utf-8') as f:
    f.write(qa_status_content.strip() + '\n')

with open(os.path.join(PACKAGE_DIR, 'STAGE5_CORRECTED_PLAN.md'), 'w', encoding='utf-8') as f:
    f.write(plan_content.strip() + '\n')

with open(os.path.join(PACKAGE_DIR, 'AUDIT_DISCREPANCY_RECOVERY_AND_DAMAGED_UI.md'), 'w', encoding='utf-8') as f:
    f.write(audit_content.strip() + '\n')

with open(os.path.join(PACKAGE_DIR, 'REQUIREMENT_TO_TEST_MAPPING.md'), 'w', encoding='utf-8') as f:
    f.write(mapping_content.strip() + '\n')

with open(os.path.join(PACKAGE_DIR, 'REVIEW_PACKAGE_MANIFEST.md'), 'w', encoding='utf-8') as f:
    f.write(manifest_content.strip() + '\n')

# Copy full source files
shutil.copy2(r'd:\Threadstock5.0\lib\features\transfers\data\transfers_repository.dart', os.path.join(PACKAGE_DIR, 'transfers_repository.dart'))
shutil.copy2(r'd:\Threadstock5.0\lib\features\transfers\presentation\widgets\new_stock_transfer_view.dart', os.path.join(PACKAGE_DIR, 'new_stock_transfer_view.dart'))
shutil.copy2(r'd:\Threadstock5.0\test\transfers_stage5_no_fake_success_test.dart', os.path.join(PACKAGE_DIR, 'transfers_stage5_no_fake_success_test.dart'))

# Generate UTF-8 diff against pre-Stage-5 state
diff_cmd = ['git', 'diff', 'lib/features/transfers/data/transfers_repository.dart', 'lib/features/transfers/presentation/widgets/new_stock_transfer_view.dart']
diff_bytes = subprocess.check_output(diff_cmd, cwd=r'd:\Threadstock5.0')
diff_text = diff_bytes.decode('utf-8', errors='replace')
diff_path = os.path.join(PACKAGE_DIR, 'transfers_stage5_offline_slice.diff')
with open(diff_path, 'w', encoding='utf-8', newline='\n') as f:
    f.write(diff_text)

# Generate RAW_TEST_OUTPUTS.txt
print("Capturing raw test outputs...")
test_cmds = [
    ('flutter analyze lib/features/transfers test/transfers_stage5_no_fake_success_test.dart', 'flutter analyze lib/features/transfers test/transfers_stage5_no_fake_success_test.dart'),
    ('flutter test test/transfers_stage5_no_fake_success_test.dart', 'flutter test test/transfers_stage5_no_fake_success_test.dart'),
    ('flutter test test/transfers_repository_error_handling_test.dart test/transfer_item_picker_real_data_test.dart', 'flutter test test/transfers_repository_error_handling_test.dart test/transfer_item_picker_real_data_test.dart'),
    ('flutter test test/transfers_true_empty_state_test.dart', 'flutter test test/transfers_true_empty_state_test.dart'),
]

raw_logs = []
for label, cmd_str in test_cmds:
    print(f"Running: {label}")
    raw_logs.append(f"================================================================================\nCOMMAND: {label}\n================================================================================")
    proc = subprocess.run(cmd_str, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, shell=True, cwd=r'd:\Threadstock5.0')
    raw_logs.append(proc.stdout)
    raw_logs.append(f"Exit Code: {proc.returncode}\n")

with open(os.path.join(PACKAGE_DIR, 'RAW_TEST_OUTPUTS.txt'), 'w', encoding='utf-8') as f:
    f.write('\n'.join(raw_logs) + '\n')

# Generate SHA256SUMS.txt (excluding the zip itself)
package_files = [
    'QA_STATUS_AND_HANDOVER.md',
    'STAGE5_CORRECTED_PLAN.md',
    'AUDIT_DISCREPANCY_RECOVERY_AND_DAMAGED_UI.md',
    'REQUIREMENT_TO_TEST_MAPPING.md',
    'REVIEW_PACKAGE_MANIFEST.md',
    'RAW_TEST_OUTPUTS.txt',
    'transfers_stage5_offline_slice.diff',
    'transfers_repository.dart',
    'new_stock_transfer_view.dart',
    'transfers_stage5_no_fake_success_test.dart',
]

checksum_lines = []
for fname in sorted(package_files):
    fpath = os.path.join(PACKAGE_DIR, fname)
    if os.path.exists(fpath):
        checksum_lines.append(f"{sha256_file(fpath)}  {fname}")

checksum_path = os.path.join(PACKAGE_DIR, 'SHA256SUMS.txt')
with open(checksum_path, 'w', encoding='utf-8', newline='\n') as f:
    f.write('\n'.join(checksum_lines) + '\n')

# Create stage5_offline_slice_review.zip
with zipfile.ZipFile(ZIP_PATH, 'w', compression=zipfile.ZIP_DEFLATED) as zipf:
    for fname in sorted(package_files + ['SHA256SUMS.txt']):
        fpath = os.path.join(PACKAGE_DIR, fname)
        if os.path.exists(fpath):
            zipf.write(fpath, arcname=fname)

zip_hash = sha256_file(ZIP_PATH)
print(f"Review Package built successfully at: {PACKAGE_DIR}")
print(f"ZIP Archive: {ZIP_PATH}")
print(f"ZIP SHA-256: {zip_hash}")
