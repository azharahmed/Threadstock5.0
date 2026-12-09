# ThreadStock 5.0 — Stage 6 Verification-Build Execution Plan

> [!IMPORTANT]
> **Status: PREPARED FOR REVIEW ONLY / UNEXECUTED.**
> This document defines the exact, concrete execution plan for producing a verifiable, source-linked Release build of ThreadStock 5.0 Windows Desktop Native for Module 08 Stage 6 Tier B.
> **No build execution has been initiated. Existing binaries and archives remain strictly preserved.**

---

## 1. Archive Provenance & Distinction

To maintain strict auditability, previous packages and historical artifacts are distinctly tracked:

| Package / Artifact Name | SHA-256 Checksum | Classification & Truthful Status |
| :--- | :--- | :--- |
| `stock_counts_stage6_tier_b_readiness_package.zip` | `ec8e382df9bef9af754e0d85e4a632da186f84dd1db685c9d23b1d4507411994` | Historical readiness baseline package |
| `stock_counts_stage6_tier_b_revised_package.zip` | `276425e207ce4f2c74328b8763af9fbbf3fe832a523ce9fa4d4e62e46fba9034` | **Revision 1 package (NOT accepted)** |
| `stock_counts_stage6_tier_b_revised_v2_package.zip` | `e336faa62b4f7b751bff9fff229195a4cb88277bed43155dbde4cc672837d587` | **Revision 2 package (NOT accepted)** |
| `stock_counts_stage6_tier_b_revised_v3_package.zip` | `c67a9e5c7eef0df30ab11f9c9fa35561c8b01c01ef568f6db200b07a806638fd` | **Accepted Revision 3 package** (bounded offline corrections accepted; Stage 6 Tier B itself remains pending) |
| `stock_counts_stage6_tier_b_revised_v3_package.zip` (modified) | `f139eb1c416f92d68a2ffb7ceac3bb19d25271323f6b469674aaa9efbcb5ecf9` | Modified Revision 3 package (distinguished from c67a9e5c...; preserved) |
| `stock_counts_stage6_verification_build_preparation_package.zip` | `c16cc55ff06441786ef5e35d8cd629d4064806fbc4a7082eb16019d8109c1e6c` | Dedicated verification build preparation package |
| `stock_counts_stage6_build_runner_implementation_package.zip` | `dd860c7f8e528028b2bc1df88193687b9991e9771e22e8b27cee9eef73e356d9` | Build runner initial implementation package (preserved) |
| `stock_counts_stage6_build_runner_corrected_package.zip` | `84d7d423a5b12e365072a311ff51c6c77a8b941ba15ea7f26bbfa4229ba42b93` | Corrected build runner package with pre-build snapshot persistence (preserved) |
| **New Lifecycle-Connected Package:** `stock_counts_stage6_build_runner_lifecycle_connected_package.zip` | *(Computed upon creation)* | Authorized non-mock CLI branch connected to VerificationBuildRunner.run_lifecycle(), genuine injected stream read/write failure testing, and 18 unit tests |

The previously accepted v3 archive (`c67a9e5c...`) and the modified archive (`f139eb1c...`) are distinct and are NOT claimed to be identical. Revisions 1 and 2 were not accepted.

---

## 2. Complete Source Revision, Working-Tree Diff & Untracked Build Inputs

### 2.1 Git Commit Revision
- **Commit SHA:** `24b5c00e4b017495df8cc2b818d2eee5edc6914d`
- **Branch:** Working tree at `d:\Threadstock5.0`

### 2.2 Tracked Working-Tree Changes
- **Stat:** 46 files changed, 15,153 insertions(+), 3,204 deletions(-)
- **Artifact Destination:** `build_evidence/source_tracked_working_tree.patch`
- **Command:** `git diff HEAD > build_evidence/source_tracked_working_tree.patch`

### 2.3 Untracked Build-Input Files (Discovered & Captured)
`git diff HEAD` alone does not capture untracked files. In Flutter on Windows, untracked Dart source and configuration files residing under `lib/`, `config/`, `assets/`, or `windows/` are directly ingested by the Flutter toolchain into the compiled binary.

The following untracked build-input files exist on disk and will be captured into `build_evidence/untracked_build_inputs.manifest` and `build_evidence/untracked_build_inputs.patch`:

| Untracked File Path | SHA-256 Checksum | Build Input Role |
| :--- | :--- | :--- |
| `config/brands_cache.json` | `979e53193f1a19d19648e5c040ffa3cd7bd84deed7f16587631123ac181af2a3` | Product brand catalog cache consumed by UI |
| `config/supabase.service.json` | `1085f3f54b375d385a53d4d7f7d53dd101c0a2defd4a4bb5d00e81e0a6601fed` | Local backend connectivity service configuration |
| `lib/core/network/verification_http_transport.dart` | `79e56a215d856a9ba8748982fc43e49a11b91041ea29cf3e283bcc661da949ef` | Verification-mode HTTP transport interceptor |
| `lib/features/purchasing/data/pending_purchase_order_receipt_store.dart` | `50e0bf2912b5088dadbba636541188b430cf4d8bf597daf443090b91325b315c` | Purchasing offline receipt storage |
| `lib/features/sales/data/pending_sale_operation_store.dart` | `f111cb2fd9db454c9762a3076030f58d9cbcab6b33bc7ea6558e731ea3eab40a` | Sales offline transaction storage |
| `lib/features/transfers/data/pending_transfer_operation_store.dart` | `68dc156be9f3544adea1f44e8b900f2cad07c8aca48c548334d5397e5c46d37a` | Transfers offline operation queue |

### 2.4 Key Tracked Source File SHA-256 Checksums
Recorded in `build_evidence/source_checksums.txt`:

| File Path | SHA-256 Checksum | Invariant / Guard Content |
| :--- | :--- | :--- |
| `lib/core/config/app_environment.dart` | `5594253b810a11c2d8b66c749b20e4dc2b3238931f61af9a4e7ac9c2faa04537` | Defines `isVerificationMode` (`THREADSTOCK_VERIFICATION_MODE`) and `allowSingleOwnerLogin`. |
| `lib/features/inventory/data/stock_count_repository.dart` | `9ec0ab46d5c8c371538c31155f37a780c1cf93460d786b1e5a8d5a95690984b7` | Contains `StockCountRepository` mutation lock guard blocking `startStockCount`, `submitStockCount`, `completeStockCount`, `cancelStockCount`. |
| `lib/features/inventory/presentation/pages/inventory_page.dart` | `21b7e4dc067b31c2d236e6269fd175c12cfefe750609f5c6cd9b08e68c35eb97` | Stock Counts UI navigation and stock registry button routing. |
| `lib/features/inventory/presentation/widgets/active_stock_count_view.dart` | `66416bed33e7bb9453b47b50757f6493c6ef8475963df0d92e25af2352bb0b51` | Active stock count screen, empty state prompt ("No Active Stock Count"), and table controls. |
| `lib/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart` | `9e2796fe54b0adf00a4f1c3aa42cc307f9b0a4e649f0f7bac525fd6f77fe0ded` | Reconciliation view, discrepancy filters, and submit workflow. |
| `windows/runner/main.cpp` | `86ee8140cb8f3012ee50221a53c65b3d707f7769fd6ee8e16a214e6795f6d3ae` | Emits exact verification banner `[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).`. |
| `windows/runner/win32_window.cpp` | `4e689a9605fa0a0fedf2c57200c742f0c650727f4ef3e362e9c77aac99175feb` | Win32 window creation, coordinate window sizing, and WM_CLOSE message pump. |
| `pubspec.yaml` | `6244e3991c06b00c3669b82c498fd632bf32f8fc264863b67f4eedd1a3a4ba6a` | Root project package manifest and dependencies. |

---

## 3. Complete Release Backup Outside build/, Verified Against RELEASE_BACKUP_MANIFEST.txt

### 3.1 Pre-Build Invariant
Before running any compiler command that modifies `build/windows/x64/runner/Release`, the existing release directory (which currently hosts the preserved historical Module 07 Transfers build) must be backed up to a dedicated location outside the `build/` directory tree.

### 3.2 Backup Procedure
1. **Target Directory:** `build_preservation/release_pre_stage6_tier_b_<TIMESTAMP>/`
2. **Copy Operation:** Recursive copy of all files from `build\windows\x64\runner\Release` into the preservation folder.
3. **Validator-Supported Manifest Filename:** Write `RELEASE_BACKUP_MANIFEST.txt` (the exact filename required and verified by `Test-PreservedReleaseBundle`), recording SHA-256 and relative paths for every preserved file:
   ```
   df78369e0cb6120e6f4fa5c9d8f8ca61c840b575817c8a9c75b891e46827950b  threadstock.exe
   2fd0b52554c2cba203cc650d845094f22fdecc8d4a498f10878db8c6af09eb18  data/app.so
   ...
   ```
4. **Bi-Directional Manifest Verification:** Execute `Test-PreservedReleaseBundle`:
   - Enforces manifest exists and is named `RELEASE_BACKUP_MANIFEST.txt`.
   - Every file listed in manifest exists and matches its recorded SHA-256.
   - No unmanifested extra files exist in the backup directory.
   - Backup directory resides strictly outside `build/`.

---

## 4. Exact Build Command Using Both Supported Verification Defines

```powershell
flutter build windows --release `
  --dart-define=THREADSTOCK_VERIFICATION_MODE=true `
  --dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true
```

- `--dart-define=THREADSTOCK_VERIFICATION_MODE=true`: Activates runtime guard in `AppEnvironment`, engages the `StockCountRepository` mutation lock, and triggers the native verification banner.
- `--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true`: Authorizes single-owner local QA execution without external SaaS/cloud authentication dependencies.

---

## 5. Direct Stdout/Stderr Capture & Actual Build Exit-Code Recording

To prevent log interleaving and OS pipe deadlocks:
1. `StandardOutput` and `StandardError` streams are drained concurrently using asynchronous byte-level copying (`CopyToAsync`) directly into separate unmerged files:
   - `build_evidence/build_stdout.log` (stdout bytes only)
   - `build_evidence/build_stderr.log` (stderr bytes only)
2. Process return code is captured and saved directly:
   - `build_evidence/build_exit_code.txt` (integer exit code, e.g. `0`)
3. A non-zero return code halts the pipeline immediately; partial or failed builds cannot proceed to manifest generation or record creation.

---

## 6. Binary Compilation Invariants & Release Manifest

### 6.1 Binary Invariants
1. **Dart AOT Machine Code Snapshot (`data/app.so`):**
   - Path: `build/windows/x64/runner/Release/data/app.so`
   - MUST be compiled from the current Dart source (containing the Module 08 `StockCountRepository` guard).
   - Its computed SHA-256 hash MUST be recorded in `BUILD_RECORD.json`.
   - Its computed SHA-256 hash MUST NOT match the historical Transfers `app.so` hash `2fd0b52554c2cba203cc650d845094f22fdecc8d4a498f10878db8c6af09eb18`.
2. **Host C++ Runner Executable (`threadstock.exe`):**
   - Path: `build/windows/x64/runner/Release/threadstock.exe`
   - In Flutter desktop, `threadstock.exe` is the native C++ wrapper host. Because native C++ runner code is NOT being altered for Module 08, **`threadstock.exe` is NOT required to change hash**.
   - Current-source compilation is authoritatively verified through:
     1. Build execution logs (`build_stdout.log`, `build_stderr.log`, exit code `0`).
     2. Source diff (`source_tracked_working_tree.patch`) and untracked inputs (`untracked_build_inputs.manifest`).
     3. `data/app.so` provenance and new binary hash.
   - Native C++ source is not artificially altered merely to force a hash change on the host runner.
3. **Release Output Manifest:**
   - Write `build_evidence/RELEASE_MANIFEST.txt` listing SHA-256 and relative paths for every file produced in `build/windows/x64/runner/Release/`.

---

## 7. Build Record Linking Artifacts to Captured Source and Defines

The execution script will generate `build_evidence/BUILD_RECORD.json`:

```json
{
  "build_id": "threadstock_win64_release_stage6_tier_b_<TIMESTAMP>",
  "timestamp": "<ISO-8601-TIMESTAMP>",
  "status": "unreviewed_build_pending_review",
  "review_approval": {
    "approved": false,
    "reviewed_by": null,
    "review_timestamp": null,
    "notes": "Build record remains unapproved until resulting evidence and binary hashes are explicitly reviewed."
  },
  "source_linkage": {
    "commit_sha": "24b5c00e4b017495df8cc2b818d2eee5edc6914d",
    "tracked_working_tree_diff": "build_evidence/source_tracked_working_tree.patch",
    "tracked_working_tree_diff_sha256": "<DIFF_PATCH_SHA256>",
    "untracked_build_inputs_manifest": "build_evidence/untracked_build_inputs.manifest",
    "untracked_build_inputs_manifest_sha256": "<UNTRACKED_MANIFEST_SHA256>",
    "source_checksums_manifest": "build_evidence/source_checksums.txt",
    "source_checksums_sha256": "<SOURCE_CHECKSUMS_SHA256>"
  },
  "build_command": {
    "executable": "flutter",
    "arguments": [
      "build",
      "windows",
      "--release",
      "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
      "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
    ],
    "required_defines": [
      "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
      "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
    ]
  },
  "build_execution": {
    "exit_code": 0,
    "exit_code_file": "build_evidence/build_exit_code.txt",
    "stdout_file": "build_evidence/build_stdout.log",
    "stdout_sha256": "<STDOUT_SHA256>",
    "stderr_file": "build_evidence/build_stderr.log",
    "stderr_sha256": "<STDERR_SHA256>"
  },
  "release_manifest": {
    "manifest_file": "build_evidence/RELEASE_MANIFEST.txt",
    "manifest_sha256": "<RELEASE_MANIFEST_SHA256>"
  },
  "expected_binaries": {
    "threadstock.exe": {
      "path": "build/windows/x64/runner/Release/threadstock.exe",
      "sha256": "<POST_BUILD_EXE_SHA256>"
    },
    "app.so": {
      "path": "build/windows/x64/runner/Release/data/app.so",
      "sha256": "<POST_BUILD_APP_SO_SHA256>"
    }
  }
}
```

- **Unapproved Status Policy:** The build record's `status` field is set strictly to `"unreviewed_build_pending_review"` and `approved` is set strictly to `false`. It requires manual operator and security review before any approval.

---

## 8. Build Runner Implementation & Offline Corrections (`tool/execute_verification_build_plan.py`)

The verification build runner is implemented in `tool/execute_verification_build_plan.py` as `VerificationBuildRunner` with the following authoritative safeguards:
1. **Explicitly Authorized CLI Branch & Non-Executing Default:**
   - Live compilation is guarded behind `--authorize-live-execution`. Default CLI invocation without flags is strictly non-executing and exits with code 1.
   - Supports `--mock-build-cmd` for testing CLI argument dispatch against an injected mock process without real compilation.
2. **Fail-Closed Git & Source Validation:**
   - Validates Git commit identity strictly as a 40-character hexadecimal string; fails closed on any Git failure or invalid identity.
   - Key source files are validated against `KEY_SOURCE_FILES`, raising `FileNotFoundError` if missing.
   - Fixture fallbacks are strictly test-only. Real temporary Git repositories (`git init`, `add`, `commit`) are used in source-capture tests.
3. **Pre-Build Source Snapshot Persistence & Failed-Attempt Metadata:**
   - The source snapshot (tracked patch, untracked manifest/patch, key source checksums, and exact byte copies in `untracked_inputs/`) is persisted to `evidence_dir` BEFORE starting build execution.
   - Preserved across build failure, process interruption, or source drift.
   - On build failure, generates a structured `BUILD_RECORD.json` with `status: "failed_build_attempt"`, documenting the failure stage, error details, and process exit code, alongside successful unapproved records (`status: "unreviewed_build_pending_review"`).
4. **Truthful Binary Identity & Mock Identification:**
   - Pre-build and post-build binary presence and SHA-256 hashes are recorded truthfully.
   - A different historical hash alone does not prove fresh compilation.
   - Clearly identifies mock execution in records (`execution_type: "mock_execution"`), never describing mock output as a real verified Flutter build.
5. **Concurrent Stream Draining, Error Propagation & Exit Code Preservation:**
   - Process stdout and stderr are drained concurrently to unmerged `build_stdout.log` and `build_stderr.log` binary files.
   - Drain and file-write errors are tracked and propagated to the final result, while preserving the actual process exit code separately from evidence failures.
6. **Overlapping Path Rejection & Placement Guards:**
   - Validates paths before any writes: rejects placement of backup or evidence directories inside `build/`.
   - Rejects overlapping paths among Release, backup, and evidence directories.
   - Enforces overwrite refusal on non-empty directories.
7. **Pre-Build Release Backup & Bi-Directional Verification:**
   - Backs up all files from `build/windows/x64/runner/Release` to the unique preservation directory outside `build/`.
   - Writes `RELEASE_BACKUP_MANIFEST.txt` (the filename required by `Test-PreservedReleaseBundle`).
   - Verifies bi-directionally before build invocation: checks that every source file exists in the backup with matching SHA-256, no unmanifested extra files exist, and manifest entries match.
8. **Source Drift Detection:**
   - Re-checks all source inputs upon build process completion; fails closed if any tracked or untracked file was modified, created, or deleted during build execution.
9. **Post-Build Binary Provenance Check:**
   - Checks `threadstock.exe` and `data/app.so`.
   - `data/app.so` must be newly compiled and MUST NOT match historical Transfers hash (`2fd0b525...`).
   - Unchanged historical `threadstock.exe` (`df78369e...`) is permitted when matching the reviewed build record, because native C++ host runner code in `windows/` was not modified.
10. **Manifest & Record Generation:**
    - Writes `RELEASE_MANIFEST.txt` and unapproved `BUILD_RECORD.json` (`status: "unreviewed_build_pending_review"`, `approved: false`).

---

## 9. Launcher Provenance Validation Updates & Test Verification

`Test-ProvenanceManifest` in `scripts/run_stock_counts_operator_walkthrough.ps1` has been updated and verified:
1. **Unchanged Historical Runner Permitted with Reviewed Record:** `threadstock.exe` matching historical Transfers hash is permitted when it matches the approved expected hash in the current source build record, recognizing that Flutter Windows native host runner code is unchanged when only Dart source is modified.
2. **Historical app.so Strictly Blocked:** `data/app.so` matching historical Transfers hash is strictly prohibited under all circumstances, failing closed even if an approved build record is claimed.
3. **Required Defines Verification:** Validates that `build_defines` specifically contains both `--dart-define=THREADSTOCK_VERIFICATION_MODE=true` and `--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true`.
4. **Linked Evidence On-Disk Verification:** Resolves each file in `source_links` on disk, computes actual SHA-256, and validates an exact match.
5. **Automated Test Results:**
   - **PowerShell Test Suite:** `tests/test_stock_counts_tier_b_offline_guards.ps1`
     - **Result:** **69 / 69 PASSED (0 FAILED)**, exit code `0`.
     - **Direct Log:** `logs/01_offline_guard_unit_tests.log`
   - **Python Build Runner Test Suite:** `tool/test_verification_build_runner.py`
     - **Result:** **18 / 18 PASSED (0 FAILED)**, exit code `0`.
     - **Direct Log:** `logs/02_python_build_runner_tests.log`
   - **Python Build Runner Dry-Run:** `tool/execute_verification_build_plan.py --dry-run`
     - **Result:** Exit code `0`.
     - **Direct Log:** `logs/03_build_runner_dry_run.log`

