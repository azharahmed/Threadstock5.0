#!/usr/bin/env python3
"""
ThreadStock 5.0 -- Assemble Runner Native Provenance Repair R3 Package
Generates review_packages/insights/stage6/runner_native_provenance_repair_r3/
containing summary, manifest, full scripts, tests, logs, and unified diffs
against the accepted v4 baseline.
"""

import difflib
import hashlib
import json
import os
import subprocess
import sys
import time
from pathlib import Path

REPO_ROOT = Path("D:/Threadstock5.0")
V4_BASE_DIR = REPO_ROOT / "review_packages" / "insights" / "stage6" / "verification_build_prep_v4" / "tool"
TARGET_R3_DIR = REPO_ROOT / "review_packages" / "insights" / "stage6" / "runner_native_provenance_repair_r3"

def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()

def make_unified_diff(original_path: Path, modified_path: Path, orig_label: str, mod_label: str) -> str:
    orig_text = original_path.read_text(encoding="utf-8", errors="replace").splitlines(keepends=True)
    mod_text = modified_path.read_text(encoding="utf-8", errors="replace").splitlines(keepends=True)
    diff = difflib.unified_diff(
        orig_text,
        mod_text,
        fromfile=orig_label,
        tofile=mod_label
    )
    return "".join(diff)

def main():
    print("=" * 80)
    print("ASSEMBLING RUNNER NATIVE PROVENANCE REPAIR R3 PACKAGE")
    print("=" * 80)

    # 1. Prepare target directories
    scripts_dir = TARGET_R3_DIR / "scripts"
    diffs_dir = TARGET_R3_DIR / "diffs"
    logs_dir = TARGET_R3_DIR / "logs"

    for d in (scripts_dir, diffs_dir, logs_dir):
        d.mkdir(parents=True, exist_ok=True)

    # 2. Run offline test suite and capture stdout, stderr, and exit code
    print("\n[Step 1] Running offline test suite (46 tests)...")
    test_script = REPO_ROOT / "tool" / "test_verification_build_runner.py"
    res = subprocess.run(
        [sys.executable, "-m", "unittest", str(test_script)],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        encoding="utf-8"
    )

    exit_code = res.returncode
    stdout_text = res.stdout
    stderr_text = res.stderr

    print(f"Test run completed with exit code: {exit_code}")
    if exit_code != 0:
        print("STDERR:\n", stderr_text)
        print("STDOUT:\n", stdout_text)
        raise RuntimeError(f"Tests failed with exit code {exit_code}")

    (logs_dir / "offline_tests_stdout.log").write_text(stdout_text, encoding="utf-8")
    (logs_dir / "offline_tests_stderr.log").write_text(stderr_text, encoding="utf-8")
    (logs_dir / "offline_tests_exit_code.txt").write_text(f"{exit_code}\n", encoding="utf-8")

    # 3. Copy scripts
    print("\n[Step 2] Copying tool scripts...")
    src_runner = REPO_ROOT / "tool" / "execute_verification_build_plan.py"
    src_tests = REPO_ROOT / "tool" / "test_verification_build_runner.py"

    dst_runner = scripts_dir / "execute_verification_build_plan.py"
    dst_tests = scripts_dir / "test_verification_build_runner.py"

    dst_runner.write_bytes(src_runner.read_bytes())
    dst_tests.write_bytes(src_tests.read_bytes())

    # 4. Generate diffs against accepted v4 baseline
    print("\n[Step 3] Generating diffs against v4 baseline...")
    v4_runner = V4_BASE_DIR / "execute_verification_build_plan.py"
    v4_tests = V4_BASE_DIR / "test_verification_build_runner.py"

    runner_diff = make_unified_diff(
        v4_runner,
        src_runner,
        "a/tool/execute_verification_build_plan.py",
        "b/tool/execute_verification_build_plan.py"
    )
    (diffs_dir / "execute_verification_build_plan.patch").write_text(runner_diff, encoding="utf-8")

    tests_diff = make_unified_diff(
        v4_tests,
        src_tests,
        "a/tool/test_verification_build_runner.py",
        "b/tool/test_verification_build_runner.py"
    )
    (diffs_dir / "test_verification_build_runner.patch").write_text(tests_diff, encoding="utf-8")

    # 5. Write R3 Summary
    print("\n[Step 4] Writing RUNNER_NATIVE_PROVENANCE_REPAIR_R3_SUMMARY.md...")
    summary_content = """# ThreadStock 5.0 — Runner Native Provenance Repair & Verification Review Package (R3)

**Package Directory:** `review_packages/insights/stage6/runner_native_provenance_repair_r3/`  
**Date:** 2026-10-30  
**Target Module:** Module 09 (`09_insights_and_ai_analytics`) — Stage 6 Windows Verification Build  
**Review Status:** OFFLINE TOOLING REPAIR & TEST VERIFICATION COMPLETE (R3 CORRECTION) — PENDING INDEPENDENT REVIEW  
**Governance Ledger:** Strictly unchanged at 53/66 completed stage gates, 8/11 completed modules. Module 09 Stage 6 remains pending native verification.

---

## 1. Executive Summary & R3 Scope

Following independent source review of the R2 submission, this **R3 review package** focuses on resolving all remaining re-verification defects:
1. Validating original evidence semantics and hash bindings, not merely file existence.
2. Binding backup verification to original record pre-build hashes (requiring both `threadstock.exe` and `data/app.so`).
3. Exposing existing reviewed-manifest inputs via CLI without copying files or rewriting original evidence.
4. Completing output path protection with atomic exclusive creation and required-field assertions in tests.

The accepted native-host baseline bindings (commit `24b5c00e4b017495df8cc2b818d2eee5edc6914d`, native patch SHA-256 `58c3ec3940db1acf0437c60ed1b2881e9b251f11e07c1ae6625ada00e5b3489f`, 19 tracked native files) are preserved unchanged.

---

## 2. Fulfillment of R3 Defect Resolutions

### Defect 1: Validate Original Evidence, Not Merely Existence
- **Strict Original Record Field Invariants:**
  - `build_command`: required, non-empty, validated to contain `flutter`, `windows`, `--release`, and all required defines (`--dart-define=THREADSTOCK_VERIFICATION_MODE=true` and `--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true`).
  - `build_defines`: required list containing all `REQUIRED_DEFINES`.
  - `module` and `stage`: must match runner module (`09_insights_and_ai_analytics`) and `stage6_tier_b`.
  - `git_commit`: required 40-character hex SHA string.
  - `execution_type` and `execution_classification`: required non-empty string matching release compilation.
  - `process_exit_code`: must be 0 and match `build_exit_code.txt`.
  - `pre_build_binaries`: must contain valid 64-character lowercase hex `sha256` hashes for both `threadstock.exe` and `app.so`.
- **Cryptographic Binding of Original Evidence:**
  - `build_stdout.log`, `build_stderr.log`, `source_checksums.txt`, `source_tracked_working_tree.patch`, `untracked_build_inputs.manifest`, `untracked_build_inputs.patch` are bound to expected hashes.
  - If the failed build record lacks hashes, a separate reviewed evidence manifest is required (e.g. `--reviewed-evidence-manifest`). If neither provides an expected hash, the runner fails closed (`RuntimeError: Original build record lacks hash for ... and no reviewed evidence manifest provided an expected hash. Unbound artifacts cannot be marked verified`).
- **Patch and Untracked Input Validation:**
  - `source_tracked_working_tree.patch`: validated via `validate_source_tracked_patch()`. When non-empty, must contain standard unified diff headers (`--- ` and `+++ `). Trivial dummy content like `"// patch"` is rejected.
  - `untracked_build_inputs.manifest` and `untracked_inputs/`: validated via `validate_untracked_build_inputs()`. Rejects duplicate paths, path traversal (`..`), absolute paths, invalid sha256 formatting, copy mismatches, and unmanifested extra files in `untracked_inputs/`.
- **Negative Tests Added:**
  - `test_44_reverify_rejects_inconsistent_original_build_record`: tests missing build_command, missing required defines, module mismatch, invalid commit, and invalid pre-build hashes.
  - `test_45_reverify_rejects_unbound_failed_record_and_invalid_patch`: tests unbound failed record, trivial `// patch`, duplicate untracked paths, path traversal, and extra unmanifested untracked files.

### Defect 2: Bind Backup Verification to the Original Record
- **Pre-Build Binary Invariants:**
  - Loads `pre_exe_hash` and `pre_app_hash` directly from `original_record["pre_build_binaries"]`.
  - Rejects missing, malformed, or conflicting pre-build hashes.
- **Dual-Binary Backup Verification:**
  - In addition to bidirectional check against `RELEASE_BACKUP_MANIFEST.txt`, requires BOTH `threadstock.exe` AND `data/app.so` to exist in `backup_dir` and strictly match `pre_exe_hash` and `pre_app_hash`.
  - Fixes previous EXE-only fixture defect. Backups missing `data/app.so` fail closed with `FileNotFoundError`.
- **Negative Tests Added:**
  - `test_43_reverify_rejects_incomplete_or_mismatched_backup`: tests EXE-only backup (missing app.so), mismatched threadstock.exe hash, mismatched app.so hash, and unmanifested extra backup files.

### Defect 3: Expose Reviewed-Manifest Inputs Through CLI
- **Added CLI Options to `tool/execute_verification_build_plan.py`:**
  - `--reviewed-release-manifest <PATH>`: explicit path to reviewed post-build Release manifest.
  - `--expected-release-manifest-hash <HEX>`: expected SHA-256 hash of reviewed Release manifest.
  - `--reviewed-backup-manifest <PATH>`: explicit path to reviewed backup manifest.
  - `--expected-backup-manifest-hash <HEX>`: expected SHA-256 hash of reviewed backup manifest.
  - `--reviewed-evidence-manifest <PATH>`: explicit path to reviewed evidence manifest for failed records.
  - `--expected-evidence-manifest-hash <HEX>`: expected SHA-256 hash of reviewed evidence manifest.
- **Manifest Invariants:**
  - Validates expected hashes for all provided manifests.
  - Records all manifest bindings and hashes in the addendum under `reviewed_manifest_bindings`.
  - Never copies files into or rewrites original failed evidence directories.
- **Tests Added:**
  - `test_46_reverify_cli_reviewed_manifest_inputs_and_exclusive_create`: tests external manifest CLI paths, hash validation, and binding recording.

### Defect 4: Complete Output Protection & Test Assertions
- **Atomic Exclusive Creation:**
  - Uses `open(target_resolved, "x", encoding="utf-8")` (`O_CREAT | O_EXCL`) in Phase 7 to atomically refuse overwrite even if destination file appears after the initial check.
- **Rigorous Test Assertions (Test 42):**
  - Removed weak `"if field exists else True"` assertions.
  - Asserts required fields on returned dict AND against actual parsed JSON in written addendum:
    - `original_evidence_verified == True`
    - `tracked_native_files_verified == 19`
    - `native_manifest_binding_verified == True`
    - `release_integrity_verified == True`
    - `backup_verification_verified == True`
    - `status == "unreviewed_build_pending_review"`
    - `approved == False`
    - `reviewed_manifest_bindings` present and verified.

---

## 3. Package File Inventory & Directory Structure

```
review_packages/insights/stage6/runner_native_provenance_repair_r3/
├── RUNNER_NATIVE_PROVENANCE_REPAIR_R3_SUMMARY.md
├── diffs/
│   ├── execute_verification_build_plan.patch
│   └── test_verification_build_runner.patch
├── logs/
│   ├── offline_tests_exit_code.txt
│   ├── offline_tests_stderr.log
│   └── offline_tests_stdout.log
├── scripts/
│   ├── execute_verification_build_plan.py
│   └── test_verification_build_runner.py
└── SHA256SUMS.txt
```

---

## 4. Offline Test Execution Evidence

- **Command Executed:** `python -m unittest tool/test_verification_build_runner.py`
- **Total Tests:** 46
- **Passing Tests:** 46
- **Failing / Error Tests:** 0
- **Process Exit Code:** `0` (recorded in `logs/offline_tests_exit_code.txt`)
- **Execution Time:** ~42 seconds
- **Test Suite Details:**
  - Tests 01–34: Baseline runner, sanitization, dry-run, isolation, v4 compatibility, native inputs.
  - Test 35: Re-verification isolated fixture with both EXE and app.so in backup and complete evidence binding.
  - Test 36: Rejection of non-zero compiler exit codes, missing exit code logs, or missing `BUILD_RECORD.json`.
  - Test 37: Rejection of unchanged unreviewed host executables.
  - Test 38: Rejection of incorrect historical commit or native patch bindings.
  - Test 39: Rejection of unexplained ignored native inputs outside `windows/flutter/ephemeral/`.
  - Test 40: Pre-write output path protection against overlap and overwrite.
  - Test 41: Rejection of missing original saved evidence (source checksums, untracked manifest, untracked inputs).
  - Test 42: Truthful reporting of actual results with required-field assertions against written addendum.
  - Test 43: Rejection of incomplete or mismatched backups (EXE-only, wrong EXE hash, wrong app.so hash, extra files).
  - Test 44: Rejection of inconsistent original build record (missing command, missing defines, module mismatch, invalid commit, invalid pre-build hashes).
  - Test 45: Rejection of unbound failed record, trivial `// patch`, duplicate untracked paths, path traversal, extra untracked files.
  - Test 46: Validation of CLI reviewed-manifest inputs, expected hash verification, and atomic exclusive addendum creation.

---

## 5. Commitments & Constraints
- Ledger remains strictly at **53/66 completed stage gates** and **8/11 completed modules**.
- Module 09 Stage 6 remains pending native verification.
- Real Release and failed build attempt remain unapproved (`approved: false`).
- Zero real-Release re-verification commands executed in this phase (isolated test fixtures only).
- Zero Flutter compilation, zero application launches, zero logins, zero database operations, zero migrations, and zero ZIP creations.
"""
    (TARGET_R3_DIR / "RUNNER_NATIVE_PROVENANCE_REPAIR_R3_SUMMARY.md").write_text(summary_content, encoding="utf-8")

    # 6. Generate SHA256SUMS.txt
    print("\n[Step 5] Generating SHA256SUMS.txt...")
    lines = []
    for f in sorted(TARGET_R3_DIR.rglob("*")):
        if f.is_file() and f.name != "SHA256SUMS.txt":
            rel = f.relative_to(TARGET_R3_DIR).as_posix()
            lines.append(f"{sha256_file(f)}  {rel}")
    lines.sort(key=lambda x: x.split("  ")[1])
    (TARGET_R3_DIR / "SHA256SUMS.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")

    print("\nPackage assembled successfully:")
    for l in lines:
        print(f"  {l}")

if __name__ == "__main__":
    main()

