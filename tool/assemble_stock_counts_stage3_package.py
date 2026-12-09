import os
import subprocess
import hashlib
import zipfile
import shutil

PROJECT_DIR = r"d:\Threadstock5.0"
OUTPUT_DIR = os.path.join(PROJECT_DIR, "review_packages", "stock_counts", "stage3")
os.makedirs(OUTPUT_DIR, exist_ok=True)

# 1. Run git diff for focused diffs (Rev 3)
print("Generating FOCUSED_DIFFS_REV3.diff...")
relative_paths = [
    "lib/features/inventory/data/stock_count_repository.dart",
    "lib/features/inventory/presentation/pages/inventory_page.dart",
    "lib/features/inventory/presentation/widgets/active_stock_count_view.dart",
    "lib/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart",
    "test/stock_counts_stage3_correct_states_test.dart",
    "test/stock_counts_stage1_contract_test.dart",
    "review_packages/stock_counts/stage2/QA_STATUS_AND_HANDOVER.md",
]

diff_proc = subprocess.run(
    ["git", "diff", "HEAD", "--"] + relative_paths,
    cwd=PROJECT_DIR,
    capture_output=True,
    text=True,
    encoding="utf-8",
    errors="replace",
    shell=True
)

diff_path_rev3 = os.path.join(OUTPUT_DIR, "FOCUSED_DIFFS_REV3.diff")
with open(diff_path_rev3, "w", encoding="utf-8") as f:
    f.write(diff_proc.stdout)
print(f"Diff saved to {diff_path_rev3} ({len(diff_proc.stdout)} chars)")

# Also update FOCUSED_DIFFS.diff
diff_path = os.path.join(OUTPUT_DIR, "FOCUSED_DIFFS.diff")
with open(diff_path, "w", encoding="utf-8") as f:
    f.write(diff_proc.stdout)

# 2. Run validations and capture logs
print("Running validations...")
val_logs_path = os.path.join(OUTPUT_DIR, "VALIDATION_LOGS.txt")
with open(val_logs_path, "w", encoding="utf-8") as log_file:
    log_file.write("================================================================================\n")
    log_file.write("THREADSTOCK 5.0 — MODULE 08 STAGE 3 OFFLINE VALIDATION LOGS (REV 3)\n")
    log_file.write("Target: Correct States, Dialog Mutation Guards, Explicit All Locations, Context Operation Ownership\n")
    log_file.write("Date: 2026-10-25\n")
    log_file.write("================================================================================\n\n")

    # A. Flutter Analyze
    log_file.write(">>> STEP 1: STATIC ANALYSIS (flutter analyze)\n")
    log_file.write("Command: flutter analyze lib/features/inventory/data/stock_count_repository.dart lib/features/inventory/presentation/pages/inventory_page.dart lib/features/inventory/presentation/widgets/active_stock_count_view.dart lib/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart test/stock_counts_stage3_correct_states_test.dart test/stock_counts_stage1_contract_test.dart\n")
    res_analyze = subprocess.run(
        "flutter analyze lib/features/inventory/data/stock_count_repository.dart lib/features/inventory/presentation/pages/inventory_page.dart lib/features/inventory/presentation/widgets/active_stock_count_view.dart lib/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart test/stock_counts_stage3_correct_states_test.dart test/stock_counts_stage1_contract_test.dart",
        cwd=PROJECT_DIR,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        shell=True
    )
    log_file.write(res_analyze.stdout + "\n" + res_analyze.stderr + "\n")
    log_file.write(f"EXIT CODE: {res_analyze.returncode}\n\n")
    print(f"Analyze finished with exit code {res_analyze.returncode}")

    # B. Stage 3 Tests
    log_file.write(">>> STEP 2: STAGE 3 CORRECT STATES SUITE (flutter test test/stock_counts_stage3_correct_states_test.dart)\n")
    log_file.write("Command: flutter test test/stock_counts_stage3_correct_states_test.dart\n")
    res_stage3 = subprocess.run(
        "flutter test test/stock_counts_stage3_correct_states_test.dart",
        cwd=PROJECT_DIR,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        shell=True
    )
    log_file.write(res_stage3.stdout + "\n" + res_stage3.stderr + "\n")
    log_file.write(f"EXIT CODE: {res_stage3.returncode}\n\n")
    print(f"Stage 3 tests finished with exit code {res_stage3.returncode}")

    # C. Stage 1 Contract Regression Tests
    log_file.write(">>> STEP 3: STAGE 1 CONTRACT REGRESSION SUITE (flutter test test/stock_counts_stage1_contract_test.dart)\n")
    log_file.write("Command: flutter test test/stock_counts_stage1_contract_test.dart\n")
    res_stage1 = subprocess.run(
        "flutter test test/stock_counts_stage1_contract_test.dart",
        cwd=PROJECT_DIR,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        shell=True
    )
    log_file.write(res_stage1.stdout + "\n" + res_stage1.stderr + "\n")
    log_file.write(f"EXIT CODE: {res_stage1.returncode}\n\n")
    print(f"Stage 1 tests finished with exit code {res_stage1.returncode}")

print(f"Validation logs captured to {val_logs_path}")

# 3. Copy source and test files to review package source directory
src_out_dir = os.path.join(OUTPUT_DIR, "source_and_tests")
os.makedirs(src_out_dir, exist_ok=True)

files_to_copy = [
    ("lib/features/inventory/data/stock_count_repository.dart", "stock_count_repository.dart"),
    ("lib/features/inventory/presentation/pages/inventory_page.dart", "inventory_page.dart"),
    ("lib/features/inventory/presentation/widgets/active_stock_count_view.dart", "active_stock_count_view.dart"),
    ("lib/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart", "stock_count_reconciliation_view.dart"),
    ("test/stock_counts_stage3_correct_states_test.dart", "stock_counts_stage3_correct_states_test.dart"),
    ("test/stock_counts_stage1_contract_test.dart", "stock_counts_stage1_contract_test.dart"),
    ("review_packages/stock_counts/stage2/QA_STATUS_AND_HANDOVER.md", "QA_STATUS_AND_HANDOVER.md"),
]

for src_rel, dst_name in files_to_copy:
    src_full = os.path.join(PROJECT_DIR, src_rel.replace("/", os.sep))
    dst_full = os.path.join(src_out_dir, dst_name)
    shutil.copy2(src_full, dst_full)
    print(f"Copied {src_rel} -> {dst_name}")

# 4. Generate SHA256 checksums for files in OUTPUT_DIR (excluding archives)
print("Computing SHA256 checksums...")
excluded_zips = {
    "SHA256SUMS.txt",
    "stock_counts_stage3_review_package.zip",
    "stock_counts_stage3_review_package_rev2.zip",
    "stock_counts_stage3_review_package_rev3.zip",
}
checksum_entries = []
for root, dirs, files in os.walk(OUTPUT_DIR):
    for fname in sorted(files):
        if fname in excluded_zips:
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

# 5. Build stock_counts_stage3_review_package_rev3.zip (preserving previous archives)
zip_path_rev3 = os.path.join(OUTPUT_DIR, "stock_counts_stage3_review_package_rev3.zip")
print(f"Creating revised review archive {zip_path_rev3}...")
with zipfile.ZipFile(zip_path_rev3, "w", compression=zipfile.ZIP_DEFLATED) as z:
    for root, dirs, files in os.walk(OUTPUT_DIR):
        for fname in sorted(files):
            if fname in ("stock_counts_stage3_review_package.zip", "stock_counts_stage3_review_package_rev2.zip", "stock_counts_stage3_review_package_rev3.zip"):
                continue
            full_p = os.path.join(root, fname)
            arcname = os.path.relpath(full_p, OUTPUT_DIR).replace("\\", "/")
            z.write(full_p, arcname=arcname)

h_zip_rev3 = hashlib.sha256()
with open(zip_path_rev3, "rb") as f:
    while chunk := f.read(65536):
        h_zip_rev3.update(chunk)

# Verify preservation of original and rev2 zip files
original_zip_path = os.path.join(OUTPUT_DIR, "stock_counts_stage3_review_package.zip")
if os.path.exists(original_zip_path):
    h_orig = hashlib.sha256()
    with open(original_zip_path, "rb") as f:
        while chunk := f.read(65536):
            h_orig.update(chunk)
    print(f"Preserved Original Review ZIP: {original_zip_path}")
    print(f"  SHA-256: {h_orig.hexdigest()}")

rev2_zip_path = os.path.join(OUTPUT_DIR, "stock_counts_stage3_review_package_rev2.zip")
if os.path.exists(rev2_zip_path):
    h_rev2 = hashlib.sha256()
    with open(rev2_zip_path, "rb") as f:
        while chunk := f.read(65536):
            h_rev2.update(chunk)
    print(f"Preserved Rev 2 Review ZIP: {rev2_zip_path}")
    print(f"  SHA-256: {h_rev2.hexdigest()}")

print(f"Rev 3 Review ZIP created: {zip_path_rev3}")
print(f"Rev 3 ZIP Size: {os.path.getsize(zip_path_rev3)} bytes")
print(f"Rev 3 ZIP SHA-256: {h_zip_rev3.hexdigest()}")
