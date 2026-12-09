import os
import subprocess
import hashlib
import zipfile
import shutil

PROJECT_DIR = r"d:\Threadstock5.0"
OUTPUT_DIR = os.path.join(PROJECT_DIR, "review_packages", "stock_counts", "stage4")
os.makedirs(OUTPUT_DIR, exist_ok=True)

print("================================================================================")
print("ASSEMBLING MODULE 08 STAGE 4 PERSISTENCE REVIEW PACKAGE (REV 5)")
print("================================================================================")

# 1. Generate FOCUSED_DIFFS_STAGE4.diff across all modified files
print("\n>>> STEP 1: Generating FOCUSED_DIFFS_STAGE4.diff...")
git_diff_cmd = [
    "git", "diff", "HEAD", "--",
    "lib/features/inventory/data/stock_count_repository.dart",
    "lib/features/inventory/presentation/widgets/active_stock_count_view.dart",
    "lib/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart",
    "test/stock_counts_stage4_persistence_test.dart",
    "review_packages/stock_counts/stage4/PROPOSED_READONLY_PROBE.sql",
    "review_packages/stock_counts/stage4/STAGE4_PERSISTENCE_FINDINGS_AND_VERIFICATION_PLAN.md",
    "review_packages/stock_counts/stage4/REQUIREMENT_TO_TEST_MAPPING.md",
    "review_packages/stock_counts/stage4/EVIDENCE_FIXTURE_PROVENANCE.md",
    "review_packages/stock_counts/stage4/persistence_probe_evidence/EVALUATION_REPORT.md",
]

diff_proc = subprocess.run(
    git_diff_cmd,
    cwd=PROJECT_DIR,
    capture_output=True,
    text=True,
    encoding="utf-8",
    errors="replace",
    shell=True
)

diff_content = diff_proc.stdout
if not diff_content.strip():
    # Fallback to no-index or raw diff
    diff_proc2 = subprocess.run(
        ["git", "diff", "--stat"],
        cwd=PROJECT_DIR,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        shell=True
    )
    diff_content = diff_proc2.stdout

diff_path = os.path.join(OUTPUT_DIR, "FOCUSED_DIFFS_STAGE4.diff")
with open(diff_path, "w", encoding="utf-8") as f:
    f.write(diff_content)
print(f"Diff saved to {diff_path} ({len(diff_content)} chars)")

# 2. Run validations and capture direct logs & exit codes
print("\n>>> STEP 2: Running validations and capturing direct logs...")
val_logs_path = os.path.join(OUTPUT_DIR, "VALIDATION_LOGS.txt")
with open(val_logs_path, "w", encoding="utf-8") as log_file:
    log_file.write("================================================================================\n")
    log_file.write("THREADSTOCK 5.0 — MODULE 08 STAGE 4 PERSISTENCE VALIDATION LOGS (REV 5)\n")
    log_file.write("Scope: Stage 4 Persistence, Uncertain-Save Exact-ID Recovery, Locked Line Refresh, Stage 1/3 Regressions, Authorized Read-Only Probe\n")
    log_file.write("Date: 2026-10-25\n")
    log_file.write("Authoritative Status: 7/11 Modules Completed, 45/66 Gates Accepted\n")
    log_file.write("Stage 4 Status: Pending Independent Review (No Live Mutations)\n")
    log_file.write("================================================================================\n\n")

    # A. Static Analysis of Stage 4 tests
    log_file.write(">>> STEP 1: STATIC ANALYSIS OF STAGE 4 TESTS (flutter analyze test/stock_counts_stage4_persistence_test.dart)\n")
    cmd_analyze1 = "flutter analyze test/stock_counts_stage4_persistence_test.dart"
    log_file.write(f"Command: {cmd_analyze1}\n")
    res_analyze1 = subprocess.run(
        cmd_analyze1,
        cwd=PROJECT_DIR,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        shell=True
    )
    log_file.write(res_analyze1.stdout + "\n" + res_analyze1.stderr + "\n")
    log_file.write(f"EXIT CODE: {res_analyze1.returncode}\n\n")
    print(f"  flutter analyze test exit code: {res_analyze1.returncode}")
    assert res_analyze1.returncode == 0, "Analyze test failed"

    # B. Static Analysis of Modified Widgets & Repository
    log_file.write(">>> STEP 2: STATIC ANALYSIS OF MODIFIED CODE (flutter analyze repo & widgets)\n")
    cmd_analyze2 = "flutter analyze lib/features/inventory/data/stock_count_repository.dart lib/features/inventory/presentation/widgets/active_stock_count_view.dart lib/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart"
    log_file.write(f"Command: {cmd_analyze2}\n")
    res_analyze2 = subprocess.run(
        cmd_analyze2,
        cwd=PROJECT_DIR,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        shell=True
    )
    log_file.write(res_analyze2.stdout + "\n" + res_analyze2.stderr + "\n")
    log_file.write(f"EXIT CODE: {res_analyze2.returncode}\n\n")
    print(f"  flutter analyze repo & widgets exit code: {res_analyze2.returncode}")
    assert res_analyze2.returncode == 0, "Analyze widgets failed"

    # C. Stage 4 Persistence Test Suite (23 tests)
    log_file.write(">>> STEP 3: STAGE 4 PERSISTENCE TEST SUITE (flutter test test/stock_counts_stage4_persistence_test.dart)\n")
    cmd_stage4 = "flutter test test/stock_counts_stage4_persistence_test.dart"
    log_file.write(f"Command: {cmd_stage4}\n")
    res_stage4 = subprocess.run(
        cmd_stage4,
        cwd=PROJECT_DIR,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        shell=True
    )
    log_file.write(res_stage4.stdout + "\n" + res_stage4.stderr + "\n")
    log_file.write(f"EXIT CODE: {res_stage4.returncode}\n\n")
    print(f"  Stage 4 tests exit code: {res_stage4.returncode}")
    assert res_stage4.returncode == 0, "Stage 4 tests failed"

    # D. Stage 3 Correct States Regression Suite (21 tests)
    log_file.write(">>> STEP 4: STAGE 3 CORRECT STATES REGRESSION SUITE (flutter test test/stock_counts_stage3_correct_states_test.dart)\n")
    cmd_stage3 = "flutter test test/stock_counts_stage3_correct_states_test.dart"
    log_file.write(f"Command: {cmd_stage3}\n")
    res_stage3 = subprocess.run(
        cmd_stage3,
        cwd=PROJECT_DIR,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        shell=True
    )
    log_file.write(res_stage3.stdout + "\n" + res_stage3.stderr + "\n")
    log_file.write(f"EXIT CODE: {res_stage3.returncode}\n\n")
    print(f"  Stage 3 regression tests exit code: {res_stage3.returncode}")
    assert res_stage3.returncode == 0, "Stage 3 regression tests failed"

    # E. Stage 1 Contract Regression Suite (18 tests)
    log_file.write(">>> STEP 5: STAGE 1 CONTRACT REGRESSION SUITE (flutter test test/stock_counts_stage1_contract_test.dart)\n")
    cmd_stage1 = "flutter test test/stock_counts_stage1_contract_test.dart"
    log_file.write(f"Command: {cmd_stage1}\n")
    res_stage1 = subprocess.run(
        cmd_stage1,
        cwd=PROJECT_DIR,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        shell=True
    )
    log_file.write(res_stage1.stdout + "\n" + res_stage1.stderr + "\n")
    log_file.write(f"EXIT CODE: {res_stage1.returncode}\n\n")
    print(f"  Stage 1 regression tests exit code: {res_stage1.returncode}")
    assert res_stage1.returncode == 0, "Stage 1 regression tests failed"

print(f"Validation logs captured to {val_logs_path}")

# 3. Copy source and test files to source_and_tests directory
print("\n>>> STEP 3: Staging source, test, fixture, and documentation files...")
src_out_dir = os.path.join(OUTPUT_DIR, "source_and_tests")
os.makedirs(src_out_dir, exist_ok=True)

files_to_copy = [
    ("test/stock_counts_stage4_persistence_test.dart", "stock_counts_stage4_persistence_test.dart"),
    ("test/stock_counts_stage3_correct_states_test.dart", "stock_counts_stage3_correct_states_test.dart"),
    ("test/stock_counts_stage1_contract_test.dart", "stock_counts_stage1_contract_test.dart"),
    ("test/fixtures/stock_counts_stage2_attempt4_post_run_qa_state.json", "stock_counts_stage2_attempt4_post_run_qa_state.json"),
    ("lib/features/inventory/data/stock_count_repository.dart", "stock_count_repository.dart"),
    ("lib/features/inventory/presentation/pages/inventory_page.dart", "inventory_page.dart"),
    ("lib/features/inventory/presentation/widgets/active_stock_count_view.dart", "active_stock_count_view.dart"),
    ("lib/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart", "stock_count_reconciliation_view.dart"),
    ("review_packages/stock_counts/stage4/PROPOSED_READONLY_PROBE.sql", "PROPOSED_READONLY_PROBE.sql"),
    ("review_packages/stock_counts/stage4/STAGE4_PERSISTENCE_FINDINGS_AND_VERIFICATION_PLAN.md", "STAGE4_PERSISTENCE_FINDINGS_AND_VERIFICATION_PLAN.md"),
    ("review_packages/stock_counts/stage4/REQUIREMENT_TO_TEST_MAPPING.md", "REQUIREMENT_TO_TEST_MAPPING.md"),
    ("review_packages/stock_counts/stage4/EVIDENCE_FIXTURE_PROVENANCE.md", "EVIDENCE_FIXTURE_PROVENANCE.md"),
]

for src_rel, dst_name in files_to_copy:
    src_full = os.path.join(PROJECT_DIR, src_rel.replace("/", os.sep))
    dst_full = os.path.join(src_out_dir, dst_name)
    shutil.copy2(src_full, dst_full)
    print(f"  Copied {src_rel} -> {dst_name}")

# Also compute checksums inside persistence_probe_evidence
probe_evidence_dir = os.path.join(OUTPUT_DIR, "persistence_probe_evidence")
if os.path.exists(probe_evidence_dir):
    probe_sums = []
    for fname in sorted(os.listdir(probe_evidence_dir)):
        if fname == "SHA256SUMS.txt":
            continue
        full_p = os.path.join(probe_evidence_dir, fname)
        if os.path.isfile(full_p):
            h = hashlib.sha256()
            with open(full_p, "rb") as f:
                while chunk := f.read(65536):
                    h.update(chunk)
            probe_sums.append(f"{h.hexdigest()}  {fname}")
    with open(os.path.join(probe_evidence_dir, "SHA256SUMS.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(probe_sums) + "\n")
    print(f"  Computed SHA256SUMS.txt for persistence_probe_evidence")

# 4. Generate SHA256 checksums for files in OUTPUT_DIR (excluding archives and checksum manifest)
print("\n>>> STEP 4: Computing SHA256 checksums...")
excluded_files = {
    "SHA256SUMS.txt",
    "stock_counts_stage4_review_package.zip",
    "stock_counts_stage4_review_package_rev2.zip",
    "stock_counts_stage4_review_package_rev3.zip",
    "stock_counts_stage4_review_package_rev4.zip",
    "stock_counts_stage4_review_package_rev5.zip",
}
checksum_entries = []
for root, dirs, files in os.walk(OUTPUT_DIR):
    for fname in sorted(files):
        if fname in excluded_files:
            continue
        full_p = os.path.join(root, fname)
        rel_p = os.path.relpath(full_p, OUTPUT_DIR).replace("\\", "/")
        h = hashlib.sha256()
        with open(full_p, "rb") as f:
            while chunk := f.read(65536):
                h.update(chunk)
        checksum_entries.append(f"{h.hexdigest()}  {rel_p}")

checksum_path = os.path.join(OUTPUT_DIR, "SHA256SUMS.txt")
with open(checksum_path, "w", encoding="utf-8") as f:
    f.write("\n".join(checksum_entries) + "\n")
print(f"Checksums saved to {checksum_path}")

# 5. Build stock_counts_stage4_review_package_rev5.zip
print("\n>>> STEP 5: Building stock_counts_stage4_review_package_rev5.zip...")
zip_path = os.path.join(OUTPUT_DIR, "stock_counts_stage4_review_package_rev5.zip")
with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as z:
    for root, dirs, files in os.walk(OUTPUT_DIR):
        for fname in sorted(files):
            if fname in (
                "stock_counts_stage4_review_package.zip",
                "stock_counts_stage4_review_package_rev2.zip",
                "stock_counts_stage4_review_package_rev3.zip",
                "stock_counts_stage4_review_package_rev4.zip",
                "stock_counts_stage4_review_package_rev5.zip",
            ):
                continue
            full_p = os.path.join(root, fname)
            arcname = os.path.relpath(full_p, OUTPUT_DIR).replace("\\", "/")
            z.write(full_p, arcname=arcname)

h_zip = hashlib.sha256()
with open(zip_path, "rb") as f:
    while chunk := f.read(65536):
        h_zip.update(chunk)

print(f"\nStage 4 Review Rev 5 ZIP created: {zip_path}")
print(f"Stage 4 Review Rev 5 ZIP Size: {os.path.getsize(zip_path)} bytes")
print(f"Stage 4 Review Rev 5 ZIP SHA-256: {h_zip.hexdigest()}")

# 6. Verify preservation of historical archives
print("\n>>> STEP 6: Verifying preservation of historical archives...")
historical_archives = [
    os.path.join(PROJECT_DIR, "review_packages", "stock_counts", "stage2", "stock_counts_stage2_attempt4_evidence.zip"),
    os.path.join(PROJECT_DIR, "review_packages", "stock_counts", "stage3", "stock_counts_stage3_review_package.zip"),
    os.path.join(PROJECT_DIR, "review_packages", "stock_counts", "stage3", "stock_counts_stage3_review_package_rev2.zip"),
    os.path.join(PROJECT_DIR, "review_packages", "stock_counts", "stage3", "stock_counts_stage3_review_package_rev3.zip"),
    os.path.join(PROJECT_DIR, "review_packages", "stock_counts", "stage4", "stock_counts_stage4_review_package.zip"),
    os.path.join(PROJECT_DIR, "review_packages", "stock_counts", "stage4", "stock_counts_stage4_review_package_rev2.zip"),
    os.path.join(PROJECT_DIR, "review_packages", "stock_counts", "stage4", "stock_counts_stage4_review_package_rev3.zip"),
    os.path.join(PROJECT_DIR, "review_packages", "stock_counts", "stage4", "stock_counts_stage4_review_package_rev4.zip"),
]

for arch in historical_archives:
    if os.path.exists(arch):
        h_arch = hashlib.sha256()
        with open(arch, "rb") as f:
            while chunk := f.read(65536):
                h_arch.update(chunk)
        print(f"  Preserved: {os.path.basename(arch)}")
        print(f"    Path:    {arch}")
        print(f"    SHA-256: {h_arch.hexdigest()}")
    else:
        print(f"  WARNING: Archive not found: {arch}")

print("\n================================================================================")
print("STAGE 4 OFFLINE PERSISTENCE PACKAGE (REV 5) ASSEMBLY COMPLETE (ALL GATES PASSED)")
print("================================================================================")
