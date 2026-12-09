#!/usr/bin/env python3
"""
ThreadStock 5.0 -- Assemble Runner Native Provenance Repair R4 Package
Generates review_packages/insights/stage6/runner_native_provenance_repair_r4/
containing summary, manifest, full scripts, tests, logs, and unified diffs
against the accepted v4 baseline.
"""

import difflib
import hashlib
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path("D:/Threadstock5.0")
V4_BASE_DIR = REPO_ROOT / "review_packages" / "insights" / "stage6" / "verification_build_prep_v4" / "tool"
TARGET_R4_DIR = REPO_ROOT / "review_packages" / "insights" / "stage6" / "runner_native_provenance_repair_r4"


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
    print("ASSEMBLING RUNNER NATIVE PROVENANCE REPAIR R4 PACKAGE")
    print("=" * 80)

    # 1. Prepare target directories
    scripts_dir = TARGET_R4_DIR / "scripts"
    diffs_dir = TARGET_R4_DIR / "diffs"
    logs_dir = TARGET_R4_DIR / "logs"

    for d in (scripts_dir, diffs_dir, logs_dir):
        d.mkdir(parents=True, exist_ok=True)

    # 2. Run offline test suite and capture stdout, stderr, and exit code
    print("\n[Step 1] Running offline test suite (49 tests)...")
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

    # 5. Write R4 Summary
    print("\n[Step 4] Writing RUNNER_NATIVE_PROVENANCE_REPAIR_R4_SUMMARY.md...")
    summary_content = """# ThreadStock 5.0 — Runner Native Provenance Repair & Verification Review Package (R4)

**Package Directory:** `review_packages/insights/stage6/runner_native_provenance_repair_r4/`  
**Date:** 2026-10-30  
**Target Module:** Module 09 (`09_insights_and_ai_analytics`) — Stage 6 Windows Verification Build  
**Review Status:** OFFLINE TOOLING REPAIR & TEST VERIFICATION COMPLETE (R4 CORRECTION) — PENDING INDEPENDENT REVIEW  
**Governance Ledger:** Strictly unchanged at 53/66 completed stage gates, 8/11 completed modules. Module 09 Stage 6 remains pending native verification.

---

## 1. Executive Summary & R4 Scope

Following confirmation of the R3 review hashes, diffs, and 46-test result, `review_packages/insights/stage6/runner_native_provenance_repair_r3/` has been preserved byte-for-byte unchanged.

This narrowly scoped **R4 review package** tightens re-verification eligibility and trust bindings in `verify_existing_compiled_attempt()`:
1. **Real-Build Eligibility:**
   - Rejects `execution_type == "mock_execution"` (and any value other than `"flutter_release_build"`), as well as runner instances configured with `mock_build_cmd`.
   - Requires the real Flutter compilation classification (`"Real Flutter release compilation attempt."` or `"Real Flutter release compilation from local source."`).
   - Validates `build_command` as an explicit token list representing an actual `<flutter> build windows --release` invocation with exact required `--dart-define` tokens, rather than accepting substring matches.
2. **Mandatory Reviewed Hash Bindings:**
   - Requires explicit 64-character lowercase hexadecimal expected SHA-256 hashes (`expected_release_manifest_hash`, `expected_backup_manifest_hash`, `expected_evidence_manifest_hash`) for all three manifests used during real-attempt re-verification, whether passed via external paths or selected through defaults (`RELEASE_MANIFEST.txt`, `RELEASE_BACKUP_MANIFEST.txt`, `SHA256SUMS.txt`).
   - Rejects missing, malformed, or mismatched expected hashes before writing any addendum.
   - Binds the original `BUILD_RECORD.json` itself through the reviewed evidence manifest and rejects missing `BUILD_RECORD.json` entries or modified `BUILD_RECORD.json` bytes.
   - Enforces via `build_reviewed_manifest_binding()` that a manifest's review binding is never labeled `verified: True` when no expected hash was checked or when the hash check failed.
3. **Focused Negative Tests (Tests 47–49):**
   - `test_47_reverify_rejects_mock_execution_and_non_real_classification`
   - `test_48_reverify_rejects_invalid_build_command_tokens`
   - `test_49_reverify_requires_reviewed_manifest_hashes_and_binds_build_record`

All previously accepted native-host, backup, exclusive-write, and source-evidence behaviors remain unchanged.

---

## 2. Fulfillment of R4 Requirements

### 2.1 Real-Build Eligibility
- **Execution Type & Runner Guard:**
  - `verify_existing_compiled_attempt()` rejects `self.mock_build_cmd` and rejects `execution_type == "mock_execution"` with `RuntimeError("Original build record has execution_type 'mock_execution'; mock execution records are ineligible for real compiled-attempt re-verification.")`.
  - Requires `execution_type == "flutter_release_build"`.
- **Execution Classification:**
  - Requires `execution_classification` in `ALLOWED_REAL_EXECUTION_CLASSIFICATIONS`:
    - `"Real Flutter release compilation attempt."`
    - `"Real Flutter release compilation from local source."`
  - Rejects `"Mock execution test harness; not a real verified Flutter build."` or any unrecognized string.
- **Token-Level `build_command` Validation (`validate_real_flutter_build_command`):**
  - Requires `build_command` to be a `list` of non-empty string tokens without embedded whitespace (rejecting string commands).
  - Token `0`: Normalized path basename must be in `("flutter", "flutter.bat", "flutter.exe")` (rejecting substring matches like `"fake_flutter.bat"`).
  - Token `1`: Must equal `"build"`.
  - Token `2`: Must equal `"windows"`.
  - Token `3`: Must equal `"--release"`.
  - Tokens `4+`: Must contain every entry in `REQUIRED_DEFINES` (`--dart-define=THREADSTOCK_VERIFICATION_MODE=true` and `--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true`) as exact tokens, with no extra or duplicate arguments.

### 2.2 Mandatory Reviewed Hash Bindings
- **Explicit Hash Requirement (`validate_expected_manifest_hash`):**
  - Validates `expected_evidence_manifest_hash`, `expected_release_manifest_hash`, and `expected_backup_manifest_hash` before any addendum write.
  - Each must be a non-empty 64-character hexadecimal string matching `^[0-9a-f]{64}$` and must match the on-disk SHA-256 of the corresponding manifest (whether an external path was supplied or the default path was selected).
- **Binding `BUILD_RECORD.json` via Reviewed Evidence Manifest:**
  - Resolves `ev_manifest_path = expected_evidence_manifest_path or (self.evidence_dir / "SHA256SUMS.txt")`, verifies its SHA-256 against `expected_evidence_manifest_hash`, and parses its entries.
  - Requires `ev_manifest_entries` to contain a valid 64-character hex SHA-256 entry for `BUILD_RECORD.json` and verifies `sha256_bytes(original_record_bytes) == exp_record_sha.lower()`.
- **Truthful `verified` Flag (`build_reviewed_manifest_binding`):**
  - Computes `hash_checked` strictly from whether a valid 64-character hex expected SHA-256 was provided and matched `actual_sha256`.
  - Sets `verified = bool(hash_checked and content_verified)`, guaranteeing that a manifest binding is never marked `verified: True` when no expected hash was checked.

### 2.3 Focused Negative Tests Added
- **`test_47_reverify_rejects_mock_execution_and_non_real_classification`:**
  - Rejects `execution_type: "mock_execution"`, unrecognized `execution_type`, mock `execution_classification`, and runner instances initialized with `mock_build_cmd`.
- **`test_48_reverify_rejects_invalid_build_command_tokens`:**
  - Rejects string `build_command`, substring executable token (`fake_flutter.bat`), wrong subcommand token (`build_windows`), substring target token (`windows_desktop`), substring mode flag (`--release-fake`), modified define token (`--dart-define=THREADSTOCK_VERIFICATION_MODE=true_extra`), and unauthorized extra token (`--no-pub`).
- **`test_49_reverify_requires_reviewed_manifest_hashes_and_binds_build_record`:**
  - Rejects missing (`None`) and malformed expected hashes for `release_manifest`, `backup_manifest`, and `evidence_manifest` (when using default manifest paths).
  - Rejects mismatched expected hashes for `evidence_manifest` and `backup_manifest`.
  - Rejects a reviewed evidence manifest that omits `BUILD_RECORD.json`.
  - Rejects a modified `BUILD_RECORD.json` whose bytes do not match the hash bound in the reviewed evidence manifest.
  - Verifies `build_reviewed_manifest_binding` returns `hash_checked: False` and `verified: False` whenever `expected_sha256` is `None`, malformed, or mismatched.

---

## 3. Package File Inventory & Directory Structure

```
review_packages/insights/stage6/runner_native_provenance_repair_r4/
├── RUNNER_NATIVE_PROVENANCE_REPAIR_R4_SUMMARY.md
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
- **Total Tests:** 49
- **Passing Tests:** 49
- **Failing / Error Tests:** 0
- **Process Exit Code:** `0` (recorded in `logs/offline_tests_exit_code.txt`)

---

## 5. Commitments & Constraints
- Ledger remains strictly at **53/66 completed stage gates** and **8/11 completed modules**.
- Module 09 Stage 6 remains pending native verification.
- Prior packages (`verification_build_prep_v4`, `native_provenance_diagnosis`, `v1`, `r2`, `r3`), the failed build attempt, existing Release, and pre-build backup remain preserved byte-for-byte untouched.
- Zero real-Release re-verification commands executed in this phase (isolated test fixtures only).
- Zero Flutter compilation, zero application launches, zero logins, zero database operations, zero migrations, and zero ZIP creations.
"""
    (TARGET_R4_DIR / "RUNNER_NATIVE_PROVENANCE_REPAIR_R4_SUMMARY.md").write_text(summary_content, encoding="utf-8")

    # 6. Generate SHA256SUMS.txt
    print("\n[Step 5] Generating SHA256SUMS.txt...")
    lines = []
    for f in sorted(TARGET_R4_DIR.rglob("*")):
        if f.is_file() and f.name != "SHA256SUMS.txt":
            rel = f.relative_to(TARGET_R4_DIR).as_posix()
            lines.append(f"{sha256_file(f)}  {rel}")
    lines.sort(key=lambda x: x.split("  ")[1])
    (TARGET_R4_DIR / "SHA256SUMS.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")

    print("\nPackage assembled successfully:")
    for l in lines:
        print(f"  {l}")


if __name__ == "__main__":
    main()

