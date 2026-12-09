import os
import shutil
import subprocess
import hashlib
import zipfile

WORKSPACE = r"d:\Threadstock5.0"
BASELINE_DIR = os.path.join(WORKSPACE, "review_packages", "transfers", "stage6", "focused_offline_repairs_20261020_201500")
TARGET_DIR = os.path.join(WORKSPACE, "review_packages", "transfers", "stage6", "focused_offline_repairs_20261020_231500")
ZIP_PATH = os.path.join(WORKSPACE, "review_packages", "transfers", "stage6", "live_evidence_20261020_231500_focused_offline_repairs.zip")

if os.path.exists(TARGET_DIR):
    shutil.rmtree(TARGET_DIR)

os.makedirs(os.path.join(TARGET_DIR, "source", "lib", "app", "shell"), exist_ok=True)
os.makedirs(os.path.join(TARGET_DIR, "source", "lib", "features", "transfers", "data"), exist_ok=True)
os.makedirs(os.path.join(TARGET_DIR, "source", "lib", "features", "transfers", "presentation", "pages"), exist_ok=True)
os.makedirs(os.path.join(TARGET_DIR, "source", "lib", "features", "transfers", "presentation", "widgets"), exist_ok=True)
os.makedirs(os.path.join(TARGET_DIR, "source", "tool"), exist_ok=True)
os.makedirs(os.path.join(TARGET_DIR, "tests"), exist_ok=True)
os.makedirs(os.path.join(TARGET_DIR, "historical_provenance"), exist_ok=True)
os.makedirs(os.path.join(TARGET_DIR, "focused_revision_diffs"), exist_ok=True)
os.makedirs(os.path.join(TARGET_DIR, "validation_logs"), exist_ok=True)

# 1. Copy sources from workspace
source_files = [
    (r"lib\app\shell\app_shell.dart", r"source\lib\app\shell\app_shell.dart"),
    (r"lib\features\transfers\data\transfers_repository.dart", r"source\lib\features\transfers\data\transfers_repository.dart"),
    (r"lib\features\transfers\presentation\pages\transfers_page.dart", r"source\lib\features\transfers\presentation\pages\transfers_page.dart"),
    (r"lib\features\transfers\presentation\widgets\new_stock_transfer_view.dart", r"source\lib\features\transfers\presentation\widgets\new_stock_transfer_view.dart"),
    (r"lib\features\transfers\presentation\widgets\receiving_queue_view.dart", r"source\lib\features\transfers\presentation\widgets\receiving_queue_view.dart"),
    (r"lib\features\transfers\presentation\widgets\transfer_order_detail_view.dart", r"source\lib\features\transfers\presentation\widgets\transfer_order_detail_view.dart"),
    (r"tool\run_operator_walkthrough.ps1", r"source\tool\run_operator_walkthrough.ps1"),
]

for src_rel, dst_rel in source_files:
    src_abs = os.path.join(WORKSPACE, src_rel)
    dst_abs = os.path.join(TARGET_DIR, dst_rel)
    shutil.copy2(src_abs, dst_abs)

# 2. Copy test files
test_files = [
    (r"tool\test_mock_scenarios.ps1", r"tests\test_mock_scenarios.ps1"),
    (r"test\transfers_stage5_action_paths_test.dart", r"tests\transfers_stage5_action_paths_test.dart"),
    (r"test\transfers_stage5_no_fake_success_test.dart", r"tests\transfers_stage5_no_fake_success_test.dart"),
    (r"test\transfers_stage6_focused_offline_repairs_test.dart", r"tests\transfers_stage6_focused_offline_repairs_test.dart"),
    (r"test\transfers_stage6_tier_a_offline_ui_test.dart", r"tests\transfers_stage6_tier_a_offline_ui_test.dart"),
    (r"test\transfers_stage6_verification_mode_offline_test.dart", r"tests\transfers_stage6_verification_mode_offline_test.dart"),
]

for src_rel, dst_rel in test_files:
    src_abs = os.path.join(WORKSPACE, src_rel)
    dst_abs = os.path.join(TARGET_DIR, dst_rel)
    shutil.copy2(src_abs, dst_abs)

# 3. Copy historical provenance from 201500 unchanged
hist_src = os.path.join(BASELINE_DIR, "historical_provenance")
hist_dst = os.path.join(TARGET_DIR, "historical_provenance")
for fname in os.listdir(hist_src):
    shutil.copy2(os.path.join(hist_src, fname), os.path.join(hist_dst, fname))

# Also copy previous revision diffs to historical provenance
prev_diffs_src = os.path.join(BASELINE_DIR, "focused_revision_diffs")
for fname in os.listdir(prev_diffs_src):
    shutil.copy2(os.path.join(prev_diffs_src, fname), os.path.join(hist_dst, f"package_201500_{fname}"))

# 4. Generate focused diffs strictly against baseline package 201500
diff_mappings = [
    (
        os.path.join(BASELINE_DIR, "source", "tool", "run_operator_walkthrough.ps1"),
        os.path.join(TARGET_DIR, "source", "tool", "run_operator_walkthrough.ps1"),
        os.path.join(TARGET_DIR, "focused_revision_diffs", "01_run_operator_walkthrough_compact_validator_correction.patch"),
        "baseline_201500/source/tool/run_operator_walkthrough.ps1",
        "current_231500/source/tool/run_operator_walkthrough.ps1"
    ),
    (
        os.path.join(BASELINE_DIR, "tests", "test_mock_scenarios.ps1"),
        os.path.join(TARGET_DIR, "tests", "test_mock_scenarios.ps1"),
        os.path.join(TARGET_DIR, "focused_revision_diffs", "02_test_mock_scenarios_negative_compact_validator_tests.patch"),
        "baseline_201500/tests/test_mock_scenarios.ps1",
        "current_231500/tests/test_mock_scenarios.ps1"
    ),
]

for base_file, target_file, patch_file, label_a, label_b in diff_mappings:
    cmd = ["git", "diff", "--no-index", f"--src-prefix={label_a}/", f"--dst-prefix={label_b}/", "--", base_file, target_file]
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, encoding="utf-8")
    with open(patch_file, "w", encoding="utf-8") as pf:
        pf.write(p.stdout)
    print(f"Generated patch against 201500: {os.path.basename(patch_file)} ({len(p.stdout)} bytes)")

# 5. Capture fresh validation log
log_cmd = ["powershell.exe", "-ExecutionPolicy", "Bypass", "-File", r"tool\test_mock_scenarios.ps1"]
p_log = subprocess.run(log_cmd, cwd=WORKSPACE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, encoding="utf-8")
combined_log = p_log.stdout + "\n" + p_log.stderr
log_dst = os.path.join(TARGET_DIR, "validation_logs", "mock_scenarios_validation_231500.log")
with open(log_dst, "w", encoding="utf-8") as f:
    f.write(f"=== TEST RUN EXIT CODE: {p_log.returncode} ===\n")
    f.write(combined_log)
print(f"Captured validation log (Exit code: {p_log.returncode}, {len(combined_log)} chars)")

# 6. Copy and update documentation
doc_files = [
    "DEFECT_ANALYSIS_AND_PROPOSED_PROCEDURE.md",
    "REQUIREMENT_TO_TEST_MAPPING.md",
    "PROVENANCE_AND_BASELINE_SUMMARY.md",
]

for doc in doc_files:
    src_doc = os.path.join(BASELINE_DIR, doc)
    dst_doc = os.path.join(TARGET_DIR, doc)
    with open(src_doc, "r", encoding="utf-8") as f:
        content = f.read()
    # Update baseline references in docs
    content = content.replace("live_evidence_20261020_201500_focused_offline_repairs.zip", "live_evidence_20261020_231500_focused_offline_repairs.zip")
    content = content.replace("20261020_201500", "20261020_231500")
    with open(dst_doc, "w", encoding="utf-8") as f:
        f.write(content)

# Update PROVENANCE_AND_BASELINE_SUMMARY.md with exact details
summary_path = os.path.join(TARGET_DIR, "PROVENANCE_AND_BASELINE_SUMMARY.md")
with open(summary_path, "w", encoding="utf-8") as f:
    f.write("""# PROVENANCE AND BASELINE SUMMARY

**Package:** `live_evidence_20261020_231500_focused_offline_repairs.zip`  
**Immediate Baseline Archive:** `live_evidence_20261020_201500_focused_offline_repairs.zip`  
**Immediate Baseline SHA-256:** `d852a65c75b3904b3a57523393120b882fdc4ed89bb9ab1d8a0536d889b7b7b8`  
**Prior Baseline Context:** `live_evidence_20261020_194500_focused_offline_repairs.zip` (SHA-256: `5807041c4e58e63aea2b5b1fcaf7b7b202b84f4c778044c4c3bcdef666fb0412`), `live_evidence_20261020_183000_focused_offline_repairs.zip`.  
**Project Progress Status:** 6/11 completed modules, 41/66 gates; Stage 6 NOT ACCEPTED.  
**Timestamp:** `2026-10-20T23:15:00Z`

---

## 1. Provenance Architecture

To maintain rigorous traceability across targeted offline repairs:
1. **Immediate Pre-Edit Baseline:** Package `201500` (`d852a65c75b3904b3a57523393120b882fdc4ed89bb9ab1d8a0536d889b7b7b8`).
2. **Focused Revision Changes (Package 231500):** Exact modifications made directly against `201500` to resolve:
   - Corrected `Test-CoordinatedCompactEvidenceRecord` validation condition: eliminated loose `(-not $rec.Verified -and $rec.MeasurementStatus -ne "coordinated_capture_verified")` check.
   - Enforced strict two-part validation: `Verified` MUST be explicitly boolean `$true`, AND `MeasurementStatus` MUST equal `"coordinated_capture_verified"`.
   - Rejection of missing, false, non-boolean, string-valued, or contradictory verification states (`unverified_capture`).
   - Dimension and DPI integrity validation: ensures positive measurements and internally consistent metrics (`Physical / ScaleFactor ≈ Logical` within ±2px tolerance).
   - Added PID/HWND ownership check to `Capture-CoordinatedCompactEvidence` to verify that `$hWnd` belongs to target `$ProcessId`.
   - Added 5 focused negative unit tests in `test_mock_scenarios.ps1` (contradictory state, string-valued boolean, inconsistent dimensions, non-positive dimensions, non-positive DPI).
3. **Focused Revision Patches:** All patches in `focused_revision_diffs/` are generated strictly against package `201500`.
4. **Historical Provenance Diffs:** Pre-existing review diffs preserved in `historical_provenance/` for continuity.

---

## 2. File-by-File Status Against Immediate Baseline `201500`

| File Path | Status | Baseline SHA-256 (`201500`) | Current SHA-256 (`231500`) | Focused Revision Patch |
| :--- | :--- | :--- | :--- | :--- |
| `tool/run_operator_walkthrough.ps1` | **Modified** | `b45ee5a106b8e5c9f1e1d4762837fc4735ef37fcd3fcf8eedb62f78649700316` | [See SHA256SUMS.txt] | `focused_revision_diffs/01_run_operator_walkthrough_compact_validator_correction.patch` |
| `tool/test_mock_scenarios.ps1` | **Modified** | `cdbc2e1de9ebc3370a51a185ffb1b1f4791a951f461121722be9106b344ac00c` | [See SHA256SUMS.txt] | `focused_revision_diffs/02_test_mock_scenarios_negative_compact_validator_tests.patch` |
| `lib/features/transfers/data/transfers_repository.dart` | **Unchanged** | `41465c012cd63ee8c469ded4337f6afd29f3db682cf412cda0327c4764479cf9` | `41465c012cd63ee8c469ded4337f6afd29f3db682cf412cda0327c4764479cf9` | Preserved from 201500 |
| `lib/features/transfers/presentation/widgets/receiving_queue_view.dart` | **Unchanged** | `3b0ac8b4f87385b84fe7fef37f88cc5db4a7cf01bc0a794f0c9944fedf2a6a1f` | `3b0ac8b4f87385b84fe7fef37f88cc5db4a7cf01bc0a794f0c9944fedf2a6a1f` | Preserved from 201500 |
| `lib/features/transfers/presentation/pages/transfers_page.dart` | **Unchanged** | `a94fd07dca988c516ef2615f3935d23c040300aa032be46c573a35e57615160a` | `a94fd07dca988c516ef2615f3935d23c040300aa032be46c573a35e57615160a` | Preserved from 201500 |
| `test/transfers_stage6_focused_offline_repairs_test.dart` | **Unchanged** | `1096afa08d09a7357fb20980ffdf9f9b5408d0db3d16404b8f4806e26b931f66` | `1096afa08d09a7357fb20980ffdf9f9b5408d0db3d16404b8f4806e26b931f66` | Preserved from 201500 |
| `lib/features/transfers/presentation/widgets/new_stock_transfer_view.dart` | **Unchanged** | `ac1e526d9a0cfea95ae3c09cf350706c0848af143480876ddbd67be11be0812f` | `ac1e526d9a0cfea95ae3c09cf350706c0848af143480876ddbd67be11be0812f` | Preserved from 201500 |
| `lib/features/transfers/presentation/widgets/transfer_order_detail_view.dart` | **Unchanged** | `eb10d58c87bd7a2002f1820951a90e431b4a3de5f91be62f4b48d5805b5eb732` | `eb10d58c87bd7a2002f1820951a90e431b4a3de5f91be62f4b48d5805b5eb732` | Preserved from 201500 |
| `lib/app/shell/app_shell.dart` | **Unchanged** | `026958d5009abff448d871174765f9beb1f9134ad18af4801ed5d445cf20bda0` | `026958d5009abff448d871174765f9beb1f9134ad18af4801ed5d445cf20bda0` | Preserved from 201500 |
| `test/transfers_stage5_no_fake_success_test.dart` | **Unchanged** | `746f6af81a2f9829bc28d562d6dcd1b29205c94c81511a1f8c408d6a362e24ed` | `746f6af81a2f9829bc28d562d6dcd1b29205c94c81511a1f8c408d6a362e24ed` | Preserved from 201500 |
| `test/transfers_stage5_action_paths_test.dart` | **Unchanged** | `11cbc19035c7107dcb1a6d6d12e70d76bdb2306497244b37c0812eb0d3b4d7ad` | `11cbc19035c7107dcb1a6d6d12e70d76bdb2306497244b37c0812eb0d3b4d7ad` | Preserved from 201500 |
| `test/transfers_stage6_tier_a_offline_ui_test.dart` | **Unchanged** | `818ac89f94328c3ea1807f7276f5fe8d9071c4292bdee05cd0c7e4dfcaf9c6e1` | `818ac89f94328c3ea1807f7276f5fe8d9071c4292bdee05cd0c7e4dfcaf9c6e1` | Preserved from 201500 |
| `test/transfers_stage6_verification_mode_offline_test.dart` | **Unchanged** | `382ca26e33bdee7e214e6ddadee3c0dbfc729169ca04909a4314fe8e20eaafb2` | `382ca26e33bdee7e214e6ddadee3c0dbfc729169ca04909a4314fe8e20eaafb2` | Preserved from 201500 |
""")

# 7. Compute SHA256SUMS.txt for all files in TARGET_DIR (excluding SHA256SUMS.txt itself)
sums_file = os.path.join(TARGET_DIR, "SHA256SUMS.txt")
file_hashes = []

for root, dirs, files in sorted(os.walk(TARGET_DIR)):
    for fname in sorted(files):
        if fname == "SHA256SUMS.txt":
            continue
        fpath = os.path.join(root, fname)
        relpath = os.path.relpath(fpath, TARGET_DIR).replace("\\", "/")
        with open(fpath, "rb") as f:
            h = hashlib.sha256(f.read()).hexdigest()
        file_hashes.append(f"{h}  {relpath}")

with open(sums_file, "w", encoding="utf-8") as f:
    f.write("\n".join(file_hashes) + "\n")
print(f"Generated SHA256SUMS.txt with {len(file_hashes)} entries.")

# 8. Create ZIP archive with directory prefix
if os.path.exists(ZIP_PATH):
    os.remove(ZIP_PATH)

prefix = "focused_offline_repairs_20261020_231500"
with zipfile.ZipFile(ZIP_PATH, "w", zipfile.ZIP_DEFLATED) as zf:
    for root, dirs, files in sorted(os.walk(TARGET_DIR)):
        for fname in sorted(files):
            fpath = os.path.join(root, fname)
            arcname = os.path.join(prefix, os.path.relpath(fpath, TARGET_DIR)).replace("\\", "/")
            zf.write(fpath, arcname)

with open(ZIP_PATH, "rb") as f:
    zip_hash = hashlib.sha256(f.read()).hexdigest()

print(f"Successfully assembled review package: {ZIP_PATH}")
print(f"ZIP SHA-256: {zip_hash}")
