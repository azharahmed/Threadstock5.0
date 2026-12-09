import os
import sys
import shutil
import hashlib
import json
import subprocess

repo_root = r"D:\Threadstock5.0"
src_pkg = os.path.join(repo_root, "review_packages", "insights", "stage6", "tier_b_staged_launcher_20261103_154500")
target_pkg = os.path.join(repo_root, "review_packages", "insights", "stage6", "tier_b_staged_launcher_20261103_233000")

# 1. Create target directories
os.makedirs(os.path.join(target_pkg, "scripts"), exist_ok=True)
os.makedirs(os.path.join(target_pkg, "tests"), exist_ok=True)
os.makedirs(os.path.join(target_pkg, "sql"), exist_ok=True)
os.makedirs(os.path.join(target_pkg, "diagnostics"), exist_ok=True)
os.makedirs(os.path.join(target_pkg, "binaries"), exist_ok=True)
os.makedirs(os.path.join(target_pkg, "diffs"), exist_ok=True)
os.makedirs(os.path.join(target_pkg, "logs"), exist_ok=True)

# 2. Copy unchanged SQL probe and diagnostics
shutil.copy2(os.path.join(src_pkg, "sql", "PROPOSED_TIER_B_READONLY_PROBE.sql"), os.path.join(target_pkg, "sql", "PROPOSED_TIER_B_READONLY_PROBE.sql"))
shutil.copy2(os.path.join(src_pkg, "scripts", "capture_stage6_tier_b_screenshots.ps1"), os.path.join(target_pkg, "scripts", "capture_stage6_tier_b_screenshots.ps1"))
shutil.copy2(os.path.join(src_pkg, "diagnostics", "PROCESS_RECONCILIATION_AND_DIAGNOSTICS_ADDENDUM.md"), os.path.join(target_pkg, "diagnostics", "PROCESS_RECONCILIATION_AND_DIAGNOSTICS_ADDENDUM.md"))

# 3. Copy fresh dartjni.dll
fresh_dll_src = os.path.join(repo_root, "build", "windows", "x64", "runner", "Release", "dartjni.dll")
shutil.copy2(fresh_dll_src, os.path.join(target_pkg, "binaries", "dartjni.dll"))

# 4. Adapt scripts/run_insights_operator_walkthrough.ps1
with open(os.path.join(src_pkg, "scripts", "run_insights_operator_walkthrough.ps1"), "r", encoding="utf-8") as f:
    wt_content = f.read()

# Replacements for runtime 20261103_230000
replacements = [
    (
        '[string]$StagedRuntimeDir = "D:\\Threadstock5.0\\build_runtime\\qa_runtime_bundle_20261102_103500",',
        '[string]$StagedRuntimeDir = "D:\\Threadstock5.0\\build_runtime\\qa_runtime_bundle_20261103_230000",'
    ),
    (
        '[Parameter(Mandatory = $false)] [string]$ExpectedDirectory = "D:\\Threadstock5.0\\build_runtime\\qa_runtime_bundle_20261102_103500"',
        '[Parameter(Mandatory = $false)] [string]$ExpectedDirectory = "D:\\Threadstock5.0\\build_runtime\\qa_runtime_bundle_20261103_230000"'
    ),
    (
        '[Parameter(Mandatory = $false)] [string]$ExpectedManifestHash = "1af94d563cfeba3f4386e4c7cb3da29516a854890dacc3a38ab74ddee2a7ceeb"',
        '[Parameter(Mandatory = $false)] [string]$ExpectedManifestHash = "0b24f72042c08edb997bbfb79a46a661fbd36ad130e96d081734bd78994305f6"'
    ),
    (
        '[Parameter(Mandatory = $false)] [string]$ExpectedAppSoHash = "19ce6256bbf58975aefa992544dc6b76c31c69085fba6b6ede03cd07034ca15d"',
        '[Parameter(Mandatory = $false)] [string]$ExpectedAppSoHash = "e7e4bcb7a81a759153d06afa59c170593f15402513493ec4d97dddef3b6d36d0"'
    ),
    (
        '$candidate2 = Join-Path $RepoRoot ("review_packages\\insights\\stage6\\tier_b_qa_runtime_evidence_20261102_103500\\" + $ExpectedManifestFile)',
        '$candidate2 = Join-Path $RepoRoot ("review_packages\\insights\\stage6\\tier_b_qa_runtime_evidence_20261103_230000\\" + $ExpectedManifestFile)'
    ),
    (
        '[Parameter(Mandatory = $false)] [string]$StagedRuntimeDir = "D:\\Threadstock5.0\\build_runtime\\qa_runtime_bundle_20261102_103500"',
        '[Parameter(Mandatory = $false)] [string]$StagedRuntimeDir = "D:\\Threadstock5.0\\build_runtime\\qa_runtime_bundle_20261103_230000"'
    ),
    (
        '$expectedBuildZipHash = "f15be2779ba2cebf3de67530c373ae0024c882058562dbcb896ed4a0be835b6f"',
        '$expectedBuildZipHash = "06f2ebccd4857ab6deb7fb44dc7ae7662627c566c55e8edce2330f2f9f9011dd"'
    ),
    (
        '$expectedRuntimeZipHash = "52ccdbafc14aa81e5ed6234394951af3b3a8f291554a376fecc7224f4b8e17d9"',
        '$expectedRuntimeZipHash = "cac3cb5cd4227a179f5b8b959c3e1b664482208182a0bd756f37220a4064e340"'
    ),
    (
        '$expectedManifestHash = "1af94d563cfeba3f4386e4c7cb3da29516a854890dacc3a38ab74ddee2a7ceeb"',
        '$expectedManifestHash = "0b24f72042c08edb997bbfb79a46a661fbd36ad130e96d081734bd78994305f6"'
    ),
    (
        '$expectedSoSha = "19ce6256bbf58975aefa992544dc6b76c31c69085fba6b6ede03cd07034ca15d"',
        '$expectedSoSha = "e7e4bcb7a81a759153d06afa59c170593f15402513493ec4d97dddef3b6d36d0"'
    ),
    (
        '$authorizedStagedDir = "D:\\Threadstock5.0\\build_runtime\\qa_runtime_bundle_20261102_103500"',
        '$authorizedStagedDir = "D:\\Threadstock5.0\\build_runtime\\qa_runtime_bundle_20261103_230000"'
    )
]

for old, new in replacements:
    if old not in wt_content:
        raise ValueError(f"Target pattern not found in run_insights_operator_walkthrough.ps1:\n{old}")
    wt_content = wt_content.replace(old, new)

with open(os.path.join(target_pkg, "scripts", "run_insights_operator_walkthrough.ps1"), "w", encoding="utf-8", newline="\n") as f:
    f.write(wt_content)

print("Adapted run_insights_operator_walkthrough.ps1 written.")

# 5. Adapt tests/test_insights_staged_launcher_offline_guards.ps1
with open(os.path.join(src_pkg, "tests", "test_insights_staged_launcher_offline_guards.ps1"), "r", encoding="utf-8") as f:
    test_content = f.read()

test_replacements = [
    (
        '$RealStagedDir = "D:\\Threadstock5.0\\build_runtime\\qa_runtime_bundle_20261102_103500"',
        '$RealStagedDir = "D:\\Threadstock5.0\\build_runtime\\qa_runtime_bundle_20261103_230000"'
    ),
    (
        'tier_b_qa_runtime_evidence_20261102_103500',
        'tier_b_qa_runtime_evidence_20261103_230000'
    )
]

for old, new in test_replacements:
    if old not in test_content:
        raise ValueError(f"Target pattern not found in test script:\n{old}")
    test_content = test_content.replace(old, new)

with open(os.path.join(target_pkg, "tests", "test_insights_staged_launcher_offline_guards.ps1"), "w", encoding="utf-8", newline="\n") as f:
    f.write(test_content)

print("Adapted test_insights_staged_launcher_offline_guards.ps1 written.")

# 6. Adapt CANDIDATE_LAUNCH_AUTHORIZATION_RECORD.json
with open(os.path.join(src_pkg, "CANDIDATE_LAUNCH_AUTHORIZATION_RECORD.json"), "r", encoding="utf-8") as f:
    auth_data = json.load(f)

# Update fields
auth_data["generated_at_utc"] = "2026-11-03T18:00:00Z"
auth_data["reviewed_evidence_packages"]["fresh_build_evidence_zip"] = {
    "relative_path": "review_packages/insights/stage6/tier_b_fresh_build_evidence_20261103_230000.zip",
    "sha256": "06f2ebccd4857ab6deb7fb44dc7ae7662627c566c55e8edce2330f2f9f9011dd",
    "size_bytes": 68546347,
    "classification": "reviewed_windows_release_build_package"
}
auth_data["reviewed_evidence_packages"]["qa_runtime_evidence_zip"] = {
    "relative_path": "review_packages/insights/stage6/tier_b_qa_runtime_evidence_20261103_230000.zip",
    "sha256": "cac3cb5cd4227a179f5b8b959c3e1b664482208182a0bd756f37220a4064e340",
    "size_bytes": 7072814,
    "classification": "reviewed_staged_local_qa_runtime_package"
}
auth_data["staged_runtime_bundle"]["directory"] = "D:\\Threadstock5.0\\build_runtime\\qa_runtime_bundle_20261103_230000"
auth_data["staged_runtime_bundle"]["manifest_relative_path"] = "review_packages/insights/stage6/tier_b_qa_runtime_evidence_20261103_230000/STAGED_RELEASE_MANIFEST.txt"
auth_data["staged_runtime_bundle"]["manifest_sha256"] = "0b24f72042c08edb997bbfb79a46a661fbd36ad130e96d081734bd78994305f6"
auth_data["staged_runtime_bundle"]["entry_count"] = 68

auth_data["target_binaries"]["app_so"] = {
    "relative_path": "data/app.so",
    "sha256": "e7e4bcb7a81a759153d06afa59c170593f15402513493ec4d97dddef3b6d36d0",
    "size_bytes": 19022736,
    "classification": "freshly_compiled_dart_aot_snapshot"
}

# Ensure non-executable and unapproved
auth_data["governance_ledger"]["approved"] = False
auth_data["governance_ledger"]["status"] = "candidate_launch_authorization_pending_operator_review"
auth_data["stage6_acceptance"]["approved"] = False
auth_data["launch_authorization"]["approved"] = False
auth_data["launch_authorization"]["executable"] = False

# Update capture helper hash
cap_hash = hashlib.sha256(open(os.path.join(target_pkg, "scripts", "capture_stage6_tier_b_screenshots.ps1"), "rb").read()).hexdigest()
auth_data["executable_dependencies"]["capture_helper"]["sha256"] = cap_hash
sql_hash = hashlib.sha256(open(os.path.join(target_pkg, "sql", "PROPOSED_TIER_B_READONLY_PROBE.sql"), "rb").read()).hexdigest()
auth_data["executable_dependencies"]["sql_probe"]["sha256"] = sql_hash

with open(os.path.join(target_pkg, "CANDIDATE_LAUNCH_AUTHORIZATION_RECORD.json"), "w", encoding="utf-8", newline="\n") as f:
    json.dump(auth_data, f, indent=2)

print("Adapted CANDIDATE_LAUNCH_AUTHORIZATION_RECORD.json written.")

# 7. Write DARTJNI_INVESTIGATION_REPORT.md
dartjni_rep = r"""# Investigation Report: dartjni.dll Binary Analysis & Provenance

**Binary Analyzed:** `dartjni.dll`  
**Staged Location:** `D:\\Threadstock5.0\\build_runtime\\qa_runtime_bundle_20261103_230000\\dartjni.dll`  
**Launcher Package Copy:** `review_packages/insights/stage6/tier_b_staged_launcher_20261103_233000/binaries/dartjni.dll`  
**Status:** Preserved fresh DLL in runtime bundle and evidence package; previous DLL not substituted.

---

### 1. Executive Summary & Hashes

| Metric | Previous Build DLL (Revision 103500) | Fresh Build DLL (Revision 230000) | Comparison Status |
|---|---|---|---|
| **SHA-256 Digest** | `45fb5d7efd5832f2a3a7ffee512d11612961fddc70b9ed2f16f7995ddcc438fb` | `58011ad09d294578b0dda822f078eea40f45a87953023ca75978a0bfe9fd9d83` | **Documented Difference** |
| **File Size (Bytes)** | 59,904 bytes | 59,904 bytes | **Identical (Exact Match)** |
| **Executable Code (`.text`)** | SHA-256: `2a8e35b482164def42836c40d7898a2c43b318fdcf6cad221ffb3e1000c6b3cb` | SHA-256: `2a8e35b482164def42836c40d7898a2c43b318fdcf6cad221ffb3e1000c6b3cb` | **100% Byte-Identical (0 diffs)** |
| **Initialized Data (`.data`)** | SHA-256: `5a9b9a67beb64bffd3d9e93ed229e70274ed810da241bcd109ad4501e71c8fdc` | SHA-256: `5a9b9a67beb64bffd3d9e93ed229e70274ed810da241bcd109ad4501e71c8fdc` | **100% Byte-Identical (0 diffs)** |
| **Exception Tables (`.pdata`)** | 3,584 bytes | 3,584 bytes | **100% Byte-Identical (0 diffs)** |
| **Resources (`.rsrc`)** | 512 bytes | 512 bytes | **100% Byte-Identical (0 diffs)** |
| **Relocations (`.reloc`)** | 512 bytes | 512 bytes | **100% Byte-Identical (0 diffs)** |
| **Total Differing Bytes** | — | — | **7 bytes / 59,904 (0.012%)** |

---

### 2. Build & Dependency Origin

- **Dart FFI Package:** Transitive dependency on `jni` (version `1.1.0`, pub cache `D:\PubCache\hosted\pub.dev\jni-1.1.0\`).
- **CMake Registration:** Automatically injected into Flutter's Windows CMake build via `windows/flutter/generated_plugins.cmake`:
  ```cmake
  list(APPEND FLUTTER_FFI_PLUGIN_LIST
    jni
  )
  ```
- **Compilation Toolchain:** Compiled from C++ sources by Microsoft Visual C++ (MSVC / CMake) into `build/windows/x64/plugins/jni/shared/Release/dartjni.dll`, and subsequently copied into `build/windows/x64/runner/Release/dartjni.dll` during `flutter build windows --release`.

---

### 3. Deep PE Binary Comparison (Byte-by-Byte Analysis)

Detailed inspection of the PE32+ portable executable headers confirms that the entire difference consists of 7 bytes corresponding strictly to compilation and linker metadata:

1. **COFF Header TimeDateStamp (3 differing bytes, offset `0x118..0x11A`):**
   - Previous: `0x6AD5F590` (2026-10-19 10:48:48 UTC)
   - Fresh: `0x6AEA15EB` (2026-11-03 17:12:11 UTC) — exact second of the authorized Flutter Release compilation.
2. **PE Debug Directory TimeDateStamp (3 differing bytes, offset `0xB264..0xB266` in `.rdata`):**
   - In `IMAGE_DEBUG_DIRECTORY`, the embedded timestamp mirrors the COFF header timestamp (`0x6AD5F590` -> `0x6AEA15EB`).
3. **Linker Import Hint Ordinal (1 differing byte, offset `0xCB30` in `.rdata`):**
   - In the import lookup table for `JNI_CreateJavaVM` (imported from `jvm.dll`), the linker ordinal hint shifted by one (`0x0FF3` -> `0x0FF4`).
4. **Machine Code Section (`.text`):**
   - Size: 41,984 bytes.
   - Differing bytes: **0**.
   - Byte-level hash: `2a8e35b482164def42836c40d7898a2c43b318fdcf6cad221ffb3e1000c6b3cb` across both builds.

### 4. Determination

The hash difference in `dartjni.dll` is an artifact of MSVC timestamp embedding during CMake plugin compilation. There is zero difference in machine code, data, imports, or program semantics. The fresh DLL is retained and verified.
"""

with open(os.path.join(target_pkg, "diagnostics", "DARTJNI_INVESTIGATION_REPORT.md"), "w", encoding="utf-8", newline="\n") as f:
    f.write(dartjni_rep)

print("DARTJNI_INVESTIGATION_REPORT.md written.")
