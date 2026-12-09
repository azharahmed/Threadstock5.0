import os
import sys
import shutil
import hashlib
import zipfile

repo_root = r"d:\Threadstock5.0"
pkg_name = "tier_b_fresh_build_evidence_20261102_004000"
target_dir = os.path.join(repo_root, "review_packages", "insights", "stage6", pkg_name)
zip_path = os.path.join(repo_root, "review_packages", "insights", "stage6", f"{pkg_name}.zip")

evidence_src = r"D:\Threadstock5.0\build_evidence\build_stage6_tier_b_20261101_190702_a61797c1"
backup_src = r"D:\Threadstock5.0\build_preservation\release_pre_stage6_tier_b_20261101_190702_a61797c1"

os.makedirs(target_dir, exist_ok=True)
bld_ev_dest = os.path.join(target_dir, "build_evidence")
bld_pres_dest = os.path.join(target_dir, "build_preservation")

if os.path.exists(bld_ev_dest):
    shutil.rmtree(bld_ev_dest)
shutil.copytree(evidence_src, bld_ev_dest)

if os.path.exists(bld_pres_dest):
    shutil.rmtree(bld_pres_dest)
shutil.copytree(backup_src, bld_pres_dest)

# Root convenience copies of critical logs and metadata
for f in ["BUILD_RECORD.json", "build_stdout.log", "build_stderr.log", "build_exit_code.txt", "RELEASE_MANIFEST.txt", "CANDIDATE_PROVENANCE_MANIFEST.json"]:
    src_f = os.path.join(evidence_src, f)
    if os.path.exists(src_f):
        shutil.copy2(src_f, os.path.join(target_dir, f))

report_md = """# Module 09 (Insights & AI Analytics) Stage 6 Tier B
## Fresh Windows Verification Build & Provenance Report

**Package Directory:** `review_packages/insights/stage6/tier_b_fresh_build_evidence_20261102_004000/`  
**Generated At (UTC):** 2026-11-01T19:08:08Z  
**Build Tool Invoked:** `tool/execute_verification_build_plan.py --authorize-live-execution`  
**Build Exit Code:** `0` (Success)  
**Governance Ledger Progress:** 53/66 stage gates completed (8/11 completed modules) — **Strictly Preserved**  
**Approval Status:** Module 09 Stage 6 Pending Native Acceptance (`approved: false`)  
**Execution Scope:** Compilation only without launching the application, executing tests, running logins, modifying database state, or advancing the ledger.

---

### 1. Executive Summary & Compilation Outcome

Following successful independent review of the scoped offline repairs in Revision 002500 (`tier_b_offline_repairs_20261102_002500.zip`), a fresh Windows Release compilation was executed using the repository's authoritative verification build runner (`tool/execute_verification_build_plan.py`).

1. **Clean Zero-Exit Compilation:**
   - Flutter release compilation executed in 58.8 seconds.
   - Actual exit code: `0` (Recorded in `build_exit_code.txt`).
   - Clean compiler stdout: `Built build\\windows\\x64\\runner\\Release\\threadstock.exe`.
   - Zero stderr emissions (`build_stderr.log` is 0 bytes).
2. **Fresh Dart AOT Snapshot Provenance:**
   - Pre-build `app.so` SHA-256: `a81fa362e69cb71b934a182467d1c23972cd7ebf612496dfe0d843a26c8a212f`
   - Post-build `app.so` SHA-256: `19ce6256bbf58975aefa992544dc6b76c31c69085fba6b6ede03cd07034ca15d`
   - Distinct from pre-build snapshot; verified fresh compilation from current local source.
   - Prohibited historical snapshots checked and rejected (`2fd0b525...`, `9eb34e18...`, `d9736184...`).
3. **C++ Host Source Provenance & Trusted Binary Reuse:**
   - Host executable `threadstock.exe` SHA-256: `df78369e0cb6120e6f4fa5c9d8f8ca61c840b575817c8a9c75b891e46827950b`
   - Matches the reviewed historical host binary. Permitted because all 19 version-controlled native files under `windows/` match the reviewed historical native manifest without modification.
4. **Bi-Directional Release Backup Preservation:**
   - Pre-existing Release bundle backed up outside `build/` to:
     `build_preservation/release_pre_stage6_tier_b_20261101_190702_a61797c1/`
   - Bi-directionally verified against `RELEASE_BACKUP_MANIFEST.txt` (68 files match 1:1 with zero unmanifested files).
5. **No Source Drift:**
   - Verified zero source drift between pre-build capture and build completion across all tracked and untracked inputs.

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
| **Build Duration** | 58.8 seconds |
| **Process Exit Code** | `0` |

---

### 3. Release Bundle Binaries & Key Manifest Entries

**Release Directory:** `build/windows/x64/runner/Release/`  
**Total Release Files:** 68 files (cataloged in `RELEASE_MANIFEST.txt`)

| File Relative Path | Size (Bytes) | SHA-256 Digest | Provenance Status |
|---|---|---|---|
| `threadstock.exe` | 97,280 | `df78369e0cb6120e6f4fa5c9d8f8ca61c840b575817c8a9c75b891e46827950b` | Trusted historical reuse (C++ sources verified unchanged) |
| `data/app.so` | 19,022,736 | `19ce6256bbf58975aefa992544dc6b76c31c69085fba6b6ede03cd07034ca15d` | **Freshly compiled Dart AOT snapshot** |
| `flutter_windows.dll` | 21,284,352 | `011e87e890b7bfbac89f63c763341ffb8393d2b4a617dd836c471a0cdaa1346f` | Flutter Windows engine |
| `config/supabase.local.json` | 149 | `ef9d6de2a1e8d56d15dc03646e5ff4e7779e55205a1f1a13474e3c87966ba847` | QA local configuration (Verification mode) |

---

### 4. Preservation & Evidence Directories

1. **Build Evidence Directory:**
   `D:\\Threadstock5.0\\build_evidence\\build_stage6_tier_b_20261101_190702_a61797c1\\`
2. **Pre-Build Preservation Backup Directory:**
   `D:\\Threadstock5.0\\build_preservation\\release_pre_stage6_tier_b_20261101_190702_a61797c1\\`
3. **Candidate Provenance Manifest:**
   `D:\\Threadstock5.0\\build_evidence\\build_stage6_tier_b_20261101_190702_a61797c1\\CANDIDATE_PROVENANCE_MANIFEST.json`
4. **Post-Build Release Manifest:**
   `D:\\Threadstock5.0\\build_evidence\\build_stage6_tier_b_20261101_190702_a61797c1\\RELEASE_MANIFEST.txt`

---

### 5. Checksum Manifest Notice

All files in this review package are cryptographically cataloged in the external manifest:
`review_packages/insights/stage6/tier_b_fresh_build_evidence_20261102_004000/SHA256SUMS.txt`
"""

with open(os.path.join(target_dir, "PROVENANCE_REPORT.md"), "w", encoding="utf-8", newline="\n") as f:
    f.write(report_md)

# Compute SHA256SUMS.txt for the package
manifest_lines = []
for root, dirs, files in os.walk(target_dir):
    for fname in sorted(files):
        if fname == "SHA256SUMS.txt":
            continue
        full_p = os.path.join(root, fname)
        rel_p = os.path.relpath(full_p, target_dir).replace("/", "\\")
        h = hashlib.sha256(open(full_p, "rb").read()).hexdigest()
        manifest_lines.append(f"{h}  {rel_p}\n")

manifest_lines.sort(key=lambda x: x.split("  ")[1])
with open(os.path.join(target_dir, "SHA256SUMS.txt"), "w", encoding="utf-8", newline="\n") as f:
    f.writelines(manifest_lines)

print(f"Generated {os.path.join(target_dir, 'SHA256SUMS.txt')} with {len(manifest_lines)} entries.")

# Create ZIP archive
if os.path.exists(zip_path):
    os.remove(zip_path)

with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as zf:
    for root, dirs, files in os.walk(target_dir):
        for fname in sorted(files):
            full_p = os.path.join(root, fname)
            arc_name = os.path.relpath(full_p, os.path.dirname(target_dir))
            zf.write(full_p, arc_name)

zip_size = os.path.getsize(zip_path)
zip_hash = hashlib.sha256(open(zip_path, "rb").read()).hexdigest()

print("=" * 60)
print(f"ZIP Archive: {zip_path}")
print(f"Size: {zip_size} bytes")
print(f"SHA-256: {zip_hash}")
print("=" * 60)

