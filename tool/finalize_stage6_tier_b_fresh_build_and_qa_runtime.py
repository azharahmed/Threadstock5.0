import os
import sys
import shutil
import hashlib
import zipfile
import json

repo_root = r"D:\Threadstock5.0"
ts_suffix = "20261103_230000"

fresh_evidence_dir = os.path.join(repo_root, "review_packages", "insights", "stage6", f"tier_b_fresh_build_evidence_{ts_suffix}")
fresh_evidence_zip = os.path.join(repo_root, "review_packages", "insights", "stage6", f"tier_b_fresh_build_evidence_{ts_suffix}.zip")

qa_runtime_dir = os.path.join(repo_root, "build_runtime", f"qa_runtime_bundle_{ts_suffix}")
qa_evidence_dir = os.path.join(repo_root, "review_packages", "insights", "stage6", f"tier_b_qa_runtime_evidence_{ts_suffix}")
qa_evidence_zip = os.path.join(repo_root, "review_packages", "insights", "stage6", f"tier_b_qa_runtime_evidence_{ts_suffix}.zip")

latest_build_evidence = r"D:\Threadstock5.0\build_evidence\build_stage6_tier_b_20261103_171102_300786ec"
latest_build_backup = r"D:\Threadstock5.0\build_preservation\release_pre_stage6_tier_b_20261103_171102_300786ec"
release_dir = r"D:\Threadstock5.0\build\windows\x64\runner\Release"

# -------------------------------------------------------------
# 1. WRITE PROVENANCE_REPORT.md IN FRESH BUILD EVIDENCE PACKAGE
# -------------------------------------------------------------
prov_report = f"""# Module 09 (Insights & AI Analytics) Stage 6 Tier B
## Fresh Windows Verification Build & Provenance Report

**Package Directory:** `review_packages/insights/stage6/tier_b_fresh_build_evidence_{ts_suffix}/`  
**Generated At (UTC):** 2026-11-03T17:15:00Z  
**Build Tool Invoked:** `tool/execute_verification_build_plan.py --authorize-live-execution`  
**Build Exit Code:** `0` (Success)  
**Governance Ledger Progress:** 53/66 stage gates completed (8/11 completed modules) — **Strictly Preserved**  
**Approval Status:** Module 09 Stage 6 Pending Native Acceptance (`approved: false`)  
**Execution Scope:** Compilation and evidence packaging only without launching the application, executing tests, running logins, modifying database state, or advancing the ledger.

---

### 1. Executive Summary & Compilation Outcome

Following successful independent review of the scoped offline repair package Revision 223000, a fresh Windows Release compilation was executed using the repository's authoritative verification build runner (`tool/execute_verification_build_plan.py`).

1. **Clean Zero-Exit Compilation:**
   - Flutter release compilation executed in 65.6 seconds.
   - Actual exit code: `0` (Recorded in `build_exit_code.txt`).
   - Clean compiler stdout: `Built build\\windows\\x64\\runner\\Release\\threadstock.exe`.
   - Zero stderr emissions (`build_stderr.log` is 0 bytes).
2. **Fresh Dart AOT Snapshot Provenance:**
   - Pre-build `app.so` SHA-256: `19ce6256bbf58975aefa992544dc6b76c31c69085fba6b6ede03cd07034ca15d`
   - Post-build `app.so` SHA-256: `e7e4bcb7a81a759153d06afa59c170593f15402513493ec4d97dddef3b6d36d0`
   - Size: 19,022,736 bytes.
   - Distinct from pre-build snapshot; verified fresh compilation from current local source.
   - Prohibited historical snapshots checked and rejected (`2fd0b525...`, `9eb34e18...`, `d9736184...`).
3. **C++ Host Source Provenance & Trusted Binary Reuse:**
   - Host executable `threadstock.exe` SHA-256: `df78369e0cb6120e6f4fa5c9d8f8ca61c840b575817c8a9c75b891e46827950b`
   - Matches the reviewed historical host binary. Permitted because all 19 version-controlled native files under `windows/` match the reviewed historical native manifest without modification.
4. **Bi-Directional Release Backup Preservation:**
   - Pre-existing Release bundle backed up outside `build/` to:
     `build_preservation/release_pre_stage6_tier_b_20261103_171102_300786ec/`
   - Bi-directionally verified against `RELEASE_BACKUP_MANIFEST.txt` (68 files match 1:1 with zero unmanifested files).
5. **No Source Drift:**
   - Verified zero source drift between pre-build capture and build completion across all tracked and untracked inputs.
6. **Corrected LF Diffs Verification:**
   - Diffs generated with pure LF (`\\n`, 0 carriage returns).
   - Verified bidirectional application (`git apply --check` and `git apply --reverse --check`) against untouched Revision 002500 baselines and reviewed snapshots, confirming exact byte-for-byte fidelity without altering Dart source bytes.

---

### 2. Build & Environment Parameters

| Parameter | Recorded Value |
|---|---|
| **Build Command** | `C:\\flutter\\bin\\flutter.bat build windows --release --dart-define=THREADSTOCK_VERIFICATION_MODE=true --dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true` |
| **Compiler Defines** | `THREADSTOCK_VERIFICATION_MODE=true`, `THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true` |
| **Flutter Version** | Flutter 3.44.2 (channel stable, revision `c9a6c48423`, Tools Dart 3.12.2) |
| **Git Commit (HEAD)** | `24b5c00e4b017495df8cc2b818d2eee5edc6914d` |
| **Working Tree State** | `dirty_documented` (tracked changes preserved, 10 untracked build-input files cataloged) |
| **Target Architecture** | Windows x64 Release (`build/windows/x64/runner/Release`) |
| **Build Duration** | 65.6 seconds |
| **Process Exit Code** | `0` |

---

### 3. Source Verification Checksums

Before compilation, workspace source snapshots were verified to match the reviewed Revision 223000 snapshots:

| Source File | Expected & Verified SHA-256 Digest | Status |
|---|---|---|
| `lib/features/insights/presentation/widgets/schedule_automated_report_dialog.dart` | `2303ae562286ff484802910bd05217e650d0cc66a55420e77ff8e85267c7ac7b` | **Exact Match** |
| `test/insights_stage6_tier_b_navigation_repair_test.dart` | `4fab45ee5eefa05b02c271274233cc99bf1e4ddad83f1c2eb51ae00af1d9a59f` | **Exact Match** |
| `source_checksums.txt` (all 21 key files) | `adfb5d5ba70972c69573020ce1bf5a1cf6f92fe899620aa2d7d478bbc3fde930` | **Exact Match** |

---

### 4. Release Bundle Binaries & Key Manifest Entries

**Release Directory:** `build/windows/x64/runner/Release/`  
**Total Release Files:** 68 files (cataloged in `RELEASE_MANIFEST.txt`, SHA-256 `c2eae2483190ae4b3ca23d1b926ab511b7c742577d536929d638ee6c7de65de5`)

| File Relative Path | Size (Bytes) | SHA-256 Digest | Provenance Status |
|---|---|---|---|
| `threadstock.exe` | 97,280 | `df78369e0cb6120e6f4fa5c9d8f8ca61c840b575817c8a9c75b891e46827950b` | Trusted historical reuse (C++ sources verified unchanged) |
| `data/app.so` | 19,022,736 | `e7e4bcb7a81a759153d06afa59c170593f15402513493ec4d97dddef3b6d36d0` | **Freshly compiled Dart AOT snapshot** |
| `flutter_windows.dll` | 21,284,352 | `011e87e890b7bfbac89f63c763341ffb8393d2b4a617dd836c471a0cdaa1346f` | Flutter Windows engine |
| `config/supabase.local.json` | 149 | `ef9d6de2a1e8d56d15dc03646e5ff4e7779e55205a1f1a13474e3c87966ba847` | QA local configuration (Verification mode) |

---

### 5. Preservation & Evidence Directories

1. **Build Evidence Directory:**
   `D:\\Threadstock5.0\\build_evidence\\build_stage6_tier_b_20261103_171102_300786ec\\`
2. **Pre-Build Preservation Backup Directory:**
   `D:\\Threadstock5.0\\build_preservation\\release_pre_stage6_tier_b_20261103_171102_300786ec\\`
3. **Candidate Provenance Manifest:**
   `D:\\Threadstock5.0\\build_evidence\\build_stage6_tier_b_20261103_171102_300786ec\\CANDIDATE_PROVENANCE_MANIFEST.json`
4. **Post-Build Release Manifest:**
   `D:\\Threadstock5.0\\build_evidence\\build_stage6_tier_b_20261103_171102_300786ec\\RELEASE_MANIFEST.txt`

---

### 6. Corrected LF Diff Files Summary

The `diffs/` folder contains pure LF diff files verified forward and backward:
- `diffs/source_offline_repairs.diff`: Combined diff for dialog and test repairs.
- `diffs/schedule_automated_report_dialog_footer.diff`: Focused diff for the Schedule footer layout.
- `diffs/insights_stage6_tier_b_navigation_repair_test.diff`: Focused diff for 800x600 layout regression tests.

---

### 7. Checksum Manifest Notice

All files in this review package are cryptographically cataloged in the external manifest:
`review_packages/insights/stage6/tier_b_fresh_build_evidence_{ts_suffix}/SHA256SUMS.txt`
"""

with open(os.path.join(fresh_evidence_dir, "PROVENANCE_REPORT.md"), "w", encoding="utf-8", newline="\n") as f:
    f.write(prov_report)

# -------------------------------------------------------------
# 2. WRITE QA_RUNTIME_REPORT.md IN QA RUNTIME EVIDENCE PACKAGE
# -------------------------------------------------------------
qa_report = f"""# Module 09 (Insights & AI Analytics) Stage 6 Tier B
## Local QA Runtime Bundle Preparation & Verification Report

**Staged Runtime Directory:** `{qa_runtime_dir}`  
**Evidence Package Directory:** `review_packages/insights/stage6/tier_b_qa_runtime_evidence_{ts_suffix}/`  
**Generated At (UTC):** 2026-11-03T17:15:00Z  
**Governance Ledger Progress:** 53/66 stage gates completed (8/11 completed modules) — **Strictly Preserved**  
**Approval Status:** Module 09 Stage 6 Pending Native Acceptance (`approved: false`)  
**Execution Scope:** Staging and configuration of local QA runtime bundle only. No application launch, login, database operation, migration, or ledger modification.

---

### 1. Executive Summary

Following successful build verification of the freshly compiled Windows Release bundle (`data/app.so`: `e7e4bcb7a81a759153d06afa59c170593f15402513493ec4d97dddef3b6d36d0`), this package establishes a dedicated, versioned **QA runtime bundle** staged exclusively for the authorized local QA target.

1. **Resolution of Configuration Blocker:**
   - The compiled Release bundle in `build/windows/x64/runner/Release/` contained a historical copy of `config/supabase.local.json` pointing to cloud Supabase (`https://ahxyembxddwdtvvkdjeh.supabase.co`, SHA-256 `ef9d6de2a1e8d56d15dc03646e5ff4e7779e55205a1f1a13474e3c87966ba847`).
   - ThreadStock's verification mode (`THREADSTOCK_VERIFICATION_MODE=true` and `THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true`) authoritatively validates and enforces that the backend target is strictly `http://127.0.0.1:55321`. Any cloud Supabase URL is hard-rejected at runtime startup by `AppEnvironment.validateTargetUrl(...)`.
   - The staged QA runtime bundle explicitly applies the repository's authorized local QA client configuration (`config/supabase.local.json`, SHA-256 `14d10b553bfa6390cfec58a061afaf09ef0e79b08fae77c45478670658c28ecd`), targeting `http://127.0.0.1:55321` with the authorized anon publishable client key.
2. **Preservation Invariant:**
   - The original compiled `Release` directory (`build/windows/x64/runner/Release/`), previous staged runtime (`build_runtime/qa_runtime_bundle_20261102_103500`), all reviewed ZIPs, and historical manifests remain completely untouched.
3. **Bi-Directional Bundle Verification:**
   - All 68 files in the staged bundle were verified against the post-build `RELEASE_MANIFEST.txt`.
   - Exactly 67 files match 1:1 with byte-identical hashes.
   - The single documented difference is `config/supabase.local.json` (cloud target -> local QA target).
   - Freshly compiled Dart AOT snapshot `data/app.so` matches `e7e4bcb7a81a759153d06afa59c170593f15402513493ec4d97dddef3b6d36d0` exactly.
4. **Secret Boundary Compliance:**
   - Zero service-role keys or credentials are included in this bundle or package. Only the authorized local publishable/anon client key is used.

---

### 2. Runtime Target & Sanitized Configuration Metadata

| Configuration Property | Value / Status |
|---|---|
| **Staged Runtime Path** | `{qa_runtime_dir}` |
| **Backend Target URL** | `http://127.0.0.1:55321` |
| **Backend Target Database Port** | `55322` (`postgres`) |
| **Authentication Mode** | Local QA Single Owner (`THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true`) |
| **Verification Mode Guard** | Active (`THREADSTOCK_VERIFICATION_MODE=true`) |
| **Expected Startup Banner** | `[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).` |
| **Config File Path** | `config/supabase.local.json` |
| **Config File Size** | 127 bytes |
| **Config File SHA-256** | `14d10b553bfa6390cfec58a061afaf09ef0e79b08fae77c45478670658c28ecd` |
| **Credential Safety** | Public anon/publishable key only (`sb_publishable_...`). Service-role key: strictly absent. |

---

### 3. Verification Against Post-Build Release Manifest

| File | Post-Build Hash (`RELEASE_MANIFEST.txt`) | Staged QA Runtime Hash | Status / Note |
|---|---|---|---|
| `threadstock.exe` | `df78369e0cb6120e6f4fa5c9d8f8ca61c840b575817c8a9c75b891e46827950b` | `df78369e0cb6120e6f4fa5c9d8f8ca61c840b575817c8a9c75b891e46827950b` | **Identical** (Trusted historical host reuse) |
| `data/app.so` | `e7e4bcb7a81a759153d06afa59c170593f15402513493ec4d97dddef3b6d36d0` | `e7e4bcb7a81a759153d06afa59c170593f15402513493ec4d97dddef3b6d36d0` | **Identical** (Fresh Dart AOT snapshot) |
| `flutter_windows.dll` | `011e87e890b7bfbac89f63c763341ffb8393d2b4a617dd836c471a0cdaa1346f` | `011e87e890b7bfbac89f63c763341ffb8393d2b4a617dd836c471a0cdaa1346f` | **Identical** |
| `config/supabase.local.json` | `ef9d6de2a1e8d56d15dc03646e5ff4e7779e55205a1f1a13474e3c87966ba847` | `14d10b553bfa6390cfec58a061afaf09ef0e79b08fae77c45478670658c28ecd` | **Intentional difference** (Cloud URL -> Local QA URL) |
| *(Remaining 64 assets/dlls)* | *(Matches `RELEASE_MANIFEST.txt`)* | *(Matches `STAGED_RELEASE_MANIFEST.txt`)* | **Identical (100% Byte Match)** |

---

### 4. Package Checksum Manifest

All files in this review package are cryptographically cataloged in the external manifest:
`review_packages/insights/stage6/tier_b_qa_runtime_evidence_{ts_suffix}/SHA256SUMS.txt`
"""

with open(os.path.join(qa_evidence_dir, "QA_RUNTIME_REPORT.md"), "w", encoding="utf-8", newline="\n") as f:
    f.write(qa_report)

# -------------------------------------------------------------
# 3. GENERATE SHA256SUMS.txt FOR BOTH PACKAGES
# -------------------------------------------------------------
for pkg_dir in [fresh_evidence_dir, qa_evidence_dir]:
    pkg_manifest_lines = []
    for root, dirs, files in os.walk(pkg_dir):
        for fname in sorted(files):
            if fname == "SHA256SUMS.txt":
                continue
            full_p = os.path.join(root, fname)
            rel_p = os.path.relpath(full_p, pkg_dir).replace("/", "\\")
            h = hashlib.sha256(open(full_p, "rb").read()).hexdigest()
            pkg_manifest_lines.append(f"{h}  {rel_p}\n")
    pkg_manifest_lines.sort(key=lambda x: x.split("  ")[1])
    pkg_manifest_path = os.path.join(pkg_dir, "SHA256SUMS.txt")
    with open(pkg_manifest_path, "w", encoding="utf-8", newline="\n") as f:
        f.writelines(pkg_manifest_lines)
    print(f"Generated {pkg_manifest_path} with {len(pkg_manifest_lines)} entries.")

# -------------------------------------------------------------
# 4. CREATE ZIP ARCHIVES
# -------------------------------------------------------------
for pkg_dir, zip_p in [(fresh_evidence_dir, fresh_evidence_zip), (qa_evidence_dir, qa_evidence_zip)]:
    if os.path.exists(zip_p):
        os.remove(zip_p)
    with zipfile.ZipFile(zip_p, "w", zipfile.ZIP_DEFLATED) as zf:
        for root, dirs, files in os.walk(pkg_dir):
            for fname in sorted(files):
                full_p = os.path.join(root, fname)
                arc_name = os.path.relpath(full_p, os.path.dirname(pkg_dir))
                zf.write(full_p, arc_name)
    z_size = os.path.getsize(zip_p)
    z_hash = hashlib.sha256(open(zip_p, "rb").read()).hexdigest()
    print("=" * 75)
    print(f"Archive: {zip_p}")
    print(f"Size: {z_size} bytes")
    print(f"SHA-256: {z_hash}")
print("=" * 75)

