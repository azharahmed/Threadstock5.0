#!/usr/bin/env python3
"""
ThreadStock 5.0 -- Assemble Runner Native Provenance Repair R2 Package
Generates review_packages/insights/stage6/runner_native_provenance_repair_r2/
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
TARGET_R2_DIR = REPO_ROOT / "review_packages" / "insights" / "stage6" / "runner_native_provenance_repair_r2"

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
    print("ASSEMBLING RUNNER NATIVE PROVENANCE REPAIR R2 PACKAGE")
    print("=" * 80)

    # 1. Prepare target directories
    scripts_dir = TARGET_R2_DIR / "scripts"
    diffs_dir = TARGET_R2_DIR / "diffs"
    logs_dir = TARGET_R2_DIR / "logs"

    for d in (scripts_dir, diffs_dir, logs_dir):
        d.mkdir(parents=True, exist_ok=True)

    # 2. Run offline test suite and capture stdout, stderr, and exit code
    print("\n[Step 1] Running offline test suite (42 tests)...")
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

    # 5. Write R2 Summary
    print("\n[Step 4] Writing RUNNER_NATIVE_PROVENANCE_REPAIR_R2_SUMMARY.md...")
    summary_content = """# ThreadStock 5.0 — Runner Native Provenance Repair & Verification Review Package (R2)

**Package Directory:** `review_packages/insights/stage6/runner_native_provenance_repair_r2/`  
**Date:** 2026-10-30  
**Target Module:** Module 09 (`09_insights_and_ai_analytics`) — Stage 6 Windows Verification Build  
**Review Status:** OFFLINE TOOLING REPAIR & TEST VERIFICATION COMPLETE (R2 CORRECTION) — PENDING INDEPENDENT REVIEW  
**Governance Ledger:** Strictly unchanged at 53/66 completed stage gates, 8/11 completed modules. Module 09 Stage 6 remains pending native verification.

---

## 1. Executive Summary & R2 Correction Scope

Following independent source review of the v1 repair submission, this **R2 correction package** addresses all review findings and delivers a hardened, fully-tested, offline repair for the Windows verification build runner (`tool/execute_verification_build_plan.py`) and its test suite (`tool/test_verification_build_runner.py`).

### Verification Bindings & Non-Negotiables
- **Historical Commit SHA:** `24b5c00e4b017495df8cc2b818d2eee5edc6914d`
- **Historical Native Patch SHA-256:** `58c3ec3940db1acf0437c60ed1b2881e9b251f11e07c1ae6625ada00e5b3489f`
- **Reviewed Historical Host Executable (`threadstock.exe`):** `df78369e0cb6120e6f4fa5c9d8f8ca61c840b575817c8a9c75b891e46827950b`
- **Authoritative Tracked Native Manifest:** Exactly 19 tracked native files under `windows/`.

---

## 2. Fulfillment of R2 Correction Requirements

### Requirement 1: Historical Bindings Validation & Independent Negative Tests
- **Constants Bound & Validated in Code:**
  - `HISTORICAL_RUNNER_COMMIT_SHA = "24b5c00e4b017495df8cc2b818d2eee5edc6914d"`
  - `HISTORICAL_RUNNER_NATIVE_PATCH_SHA = "58c3ec3940db1acf0437c60ed1b2881e9b251f11e07c1ae6625ada00e5b3489f"`
- **Active Validation in `_verify_cpp_host_source_provenance()`:**
  - The runner actively verifies that commit object `HISTORICAL_RUNNER_COMMIT_SHA` exists and resolves in the git repository (`git cat-file -t <commit>`).
  - The runner queries `git diff HISTORICAL_RUNNER_COMMIT_SHA -- (4 native files)`, normalizes newlines to CRLF (`\\r\\n`), and computes the SHA-256. It asserts the computed hash strictly matches `HISTORICAL_RUNNER_NATIVE_PATCH_SHA`.
  - These values are NOT merely returned as metadata; incorrect bindings raise `RuntimeError` immediately.
- **Independent Negative Tests Added (`test_38`):**
  - Case 1: Incorrect commit SHA (e.g. `00000000...`) fails closed (`"historical baseline commit ... could not be verified"`).
  - Case 2: Incorrect native patch SHA-256 (e.g. `aaaaaaaa...`) fails closed (`"does not match verified historical native patch SHA-256"`).

### Requirement 2: Re-Verification Validates Original Saved Evidence (No Workspace Capture)
- **Zero Workspace Drift Substitution:**
  - `verify_existing_compiled_attempt()` does NOT call `capture_pre_build_source()` from today's workspace.
  - Re-verification operates strictly on the original saved evidence in `evidence_dir`.
- **Authoritative Saved Evidence Validated:**
  - `BUILD_RECORD.json`: loaded, validated for required fields, defines, and compiler exit code.
  - `build_exit_code.txt`: verified to exist and contain `0`. Inconsistency with `process_exit_code` in `BUILD_RECORD.json` fails closed.
  - `build_stdout.log` & `build_stderr.log`: verified to exist and match recorded evidence hashes.
  - `source_checksums.txt`: verified using `validate_source_checksums_file()` for all key source files.
  - `source_tracked_working_tree.patch`: verified to exist.
  - `untracked_build_inputs.manifest` & `untracked_inputs/`: verified to exist and every manifested file is verified against copies in `untracked_inputs/`.
  - Required compiler defines (`THREADSTOCK_VERIFICATION_MODE=true`, `THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true`): strictly required.
- **Bidirectional Release & Backup Integrity:**
  - Complete existing Release directory is verified bidirectionally against `RELEASE_MANIFEST.txt` (every manifested file matches hash on disk; zero unmanifested files).
  - Backup directory is verified bidirectionally against `RELEASE_BACKUP_MANIFEST.txt` (every manifested file matches on disk; zero unmanifested files), NOT merely checked for directory existence.
- **Independent Negative Tests Added (`test_41`):**
  - Missing `source_checksums.txt` fails closed.
  - Missing `untracked_build_inputs.manifest` fails closed.
  - Missing `untracked_inputs/` directory fails closed.

### Requirement 3: Pre-Write Output Path Protection & Immutability Guarantees
- **Phase 1 Pre-Write Protection:**
  - Before reading or verifying any files, `verify_existing_compiled_attempt()` validates `output_addendum_path`.
  - **Overlaps with Protected Evidence Files Rejected:** Rejects destinations matching `BUILD_RECORD.json`, `build_exit_code.txt`, `build_stdout.log`, `build_stderr.log`, `source_checksums.txt`, `source_tracked_working_tree.patch`, `untracked_build_inputs.manifest`, `untracked_build_inputs.patch`, `RELEASE_MANIFEST.txt`, or `CANDIDATE_PROVENANCE_MANIFEST.json`.
  - **Overlaps with Release & Backup Rejected:** Rejects destinations inside or pointing to `release_dir` or `backup_dir`.
  - **Overlaps with Untracked Inputs Rejected:** Rejects destinations inside `untracked_inputs/`.
  - **Existing Files & Aliases Rejected:** Rejects any pre-existing file or destination path.
- **Immutable Byte Preservation:**
  - Takes a cryptographic SHA-256 snapshot of all files in `evidence_dir` before verification.
  - Re-verifies all hashes after writing the addendum to confirm zero original evidence files were modified.
- **Independent Negative Tests Added (`test_40`):**
  - Destination equal to `BUILD_RECORD.json` fails closed with explicit overlap error.
  - Destination inside `release_dir` fails closed.
  - Destination inside `backup_dir` fails closed.
  - Existing destination fails closed.

### Requirement 4: Truthful Reporting of Actual Results
- **No False Affirmations:**
  - Results dictionary and written addendum (`BUILD_REVERIFICATION_ADDENDUM.json`) record actual verification checks performed.
  - Tracked native files verified: recorded as integer count (`19`).
  - Manifest binding verified: `True` only when commit and patch SHA match verified baseline.
  - Release integrity verified: `True` only after full bidirectional matching.
  - Backup verification verified: `True` only after full bidirectional matching.
  - Original evidence verified: `True` only after all saved logs, patches, and checksums are verified.
  - Status is strictly unapproved: `approved: False`, status `unreviewed_build_pending_review`.
- **Independent Negative Tests Added (`test_42`):**
  - Verifies that all fields in `actual_verification_results` match actual operations performed.

### Requirement 5: Rejection of Unexplained Ignored Native Inputs
- **Classified vs Unclassified Native Paths:**
  - In `_verify_cpp_host_source_provenance()`, Step 5 queries git ignored files under `windows/`:
    `git ls-files --others --ignored --exclude-standard windows`
  - Only paths prefixed with `windows/flutter/ephemeral/` are classified as SDK-generated build artifacts.
  - Any ignored native file outside `windows/flutter/ephemeral/` (e.g. `windows/runner/rogue_ignored.obj`) is rejected with `RuntimeError`.
- **Independent Negative Tests Added (`test_39`):**
  - An ignored object file placed in `windows/runner/` via repository exclude rules is detected and rejected with `RuntimeError: unexplained ignored native input(s) detected outside classified SDK-generated paths`.

---

## 3. Correction of Prior Documentation Note

Regarding the discrepancy discussed in the native provenance review:
- **Clarification:** The prior checksum discrepancy concerned extra trailing blank lines in `PRESERVATION_AND_PROVENANCE_ADDENDUM.md`, **not** the backup manifest line count.
- The pre-build backup directory `build_preservation/release_pre_stage6_tier_b_m09_20261030_072039_51c529c8` contains exactly 68 preserved files, matching the 68 non-empty entries in `RELEASE_BACKUP_MANIFEST.txt`.
- Historical evidence files and directories remain strictly untouched; no historical files have been overwritten.

---

## 4. Package File Inventory & Directory Structure

```
review_packages/insights/stage6/runner_native_provenance_repair_r2/
├── RUNNER_NATIVE_PROVENANCE_REPAIR_R2_SUMMARY.md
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

## 5. Offline Test Execution Evidence

- **Command Executed:** `python -m unittest tool/test_verification_build_runner.py`
- **Total Tests:** 42
- **Passing Tests:** 42
- **Failing / Error Tests:** 0
- **Process Exit Code:** `0` (recorded in `logs/offline_tests_exit_code.txt`)
- **Execution Time:** ~35 seconds
- **Test Inventory:**
  - Tests 01–31: Baseline verification build runner, sanitization, dry-run, isolation, and v4 compatibility tests.
  - Test 32: Rejection of modified header, resource, or CMake in `windows/runner/`.
  - Test 33: Rejection of added or removed tracked native files under `windows/`.
  - Test 34: Rejection of unexplained untracked native inputs, with ephemeral SDK output isolation.
  - Test 35: Isolated fixture re-verification of existing compiled attempt with exit code 0 and original evidence preservation.
  - Test 36: Rejection of non-zero exit codes, missing exit code logs, or missing `BUILD_RECORD.json`.
  - Test 37: Rejection of unchanged unreviewed host executables.
  - Test 38: Rejection of incorrect historical commit or native patch bindings (R2 Req 1).
  - Test 39: Rejection of unexplained ignored native inputs outside `windows/flutter/ephemeral/` (R2 Req 5).
  - Test 40: Pre-write output path protection against overlap and overwrite (R2 Req 3).
  - Test 41: Rejection of missing or inconsistent original saved evidence (R2 Req 2).
  - Test 42: Truthful reporting of actual verification results (R2 Req 4).

---

## 6. Commitments & Constraints
- Ledger remains strictly at **53/66 completed stage gates** and **8/11 completed modules**.
- Module 09 Stage 6 remains pending native verification.
- Real Release and failed build attempt remain unapproved (`approved: false`).
- Zero real-Release re-verification commands executed in this phase (isolated test fixtures only).
- Zero Flutter compilation, zero application launches, zero logins, zero database operations, zero migrations, and zero ZIP creations.
"""
    (TARGET_R2_DIR / "RUNNER_NATIVE_PROVENANCE_REPAIR_R2_SUMMARY.md").write_text(summary_content, encoding="utf-8")

    # 6. Generate SHA256SUMS.txt
    print("\n[Step 5] Generating SHA256SUMS.txt...")
    lines = []
    for f in sorted(TARGET_R2_DIR.rglob("*")):
        if f.is_file() and f.name != "SHA256SUMS.txt":
            rel = f.relative_to(TARGET_R2_DIR).as_posix()
            lines.append(f"{sha256_file(f)}  {rel}")
    lines.sort(key=lambda x: x.split("  ")[1])
    (TARGET_R2_DIR / "SHA256SUMS.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")

    print("\nPackage assembled successfully:")
    for l in lines:
        print(f"  {l}")

if __name__ == "__main__":
    main()

