import os
import zipfile
import hashlib

BASE_DIR = r"D:\Threadstock5.0"
ZIP_NAME = "stock_counts_stage6_tier_a_rev2_review_package.zip"
ZIP_PATH = os.path.join(BASE_DIR, ZIP_NAME)

files_to_pack = [
    # Source
    "lib/features/inventory/presentation/widgets/active_stock_count_view.dart",
    "lib/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart",
    "lib/features/inventory/presentation/pages/inventory_page.dart",
    # Tests
    "test/stock_counts_stage6_tier_a_offline_ui_test.dart",
    "test/stock_counts_stage1_contract_test.dart",
    "test/stock_counts_stage3_correct_states_test.dart",
    "test/stock_counts_stage4_persistence_test.dart",
    "test/stock_counts_stage5_no_fake_success_test.dart",
    # Focused Diffs
    "review_packages/stock_counts/stage6_tier_a/active_stock_count_view_diff.patch",
    # Direct Logs
    "review_packages/stock_counts/stage6_tier_a/01_flutter_analyze_focused.log",
    "review_packages/stock_counts/stage6_tier_a/02_flutter_test_stage6_tier_a.log",
    "review_packages/stock_counts/stage6_tier_a/03_flutter_test_stage1_regression.log",
    "review_packages/stock_counts/stage6_tier_a/04_flutter_test_stage3_regression.log",
    "review_packages/stock_counts/stage6_tier_a/05_flutter_test_stage4_regression.log",
    "review_packages/stock_counts/stage6_tier_a/06_flutter_test_stage5_regression.log",
    # Documentation
    "review_packages/stock_counts/stage6_tier_a/REQUIREMENT_MAPPING.md",
    "review_packages/stock_counts/stage6_tier_a/TIER_B_SCREENSHOT_REACHABILITY.md",
]

# Calculate individual file checksums
checksum_lines = []
for rel_path in files_to_pack:
    abs_path = os.path.join(BASE_DIR, rel_path.replace("/", os.sep))
    if not os.path.exists(abs_path):
        raise FileNotFoundError(f"Missing file to package: {abs_path}")
    with open(abs_path, "rb") as f:
        file_hash = hashlib.sha256(f.read()).hexdigest()
    checksum_lines.append(f"{file_hash}  {rel_path}")

sums_path = os.path.join(BASE_DIR, "review_packages", "stock_counts", "stage6_tier_a", "SHA256SUMS.txt")
with open(sums_path, "w", encoding="utf-8") as f:
    f.write("\n".join(checksum_lines) + "\n")

files_to_pack.append("review_packages/stock_counts/stage6_tier_a/SHA256SUMS.txt")

# Create ZIP
with zipfile.ZipFile(ZIP_PATH, "w", zipfile.ZIP_DEFLATED) as z:
    for rel_path in files_to_pack:
        abs_path = os.path.join(BASE_DIR, rel_path.replace("/", os.sep))
        z.write(abs_path, arcname=rel_path)

with open(ZIP_PATH, "rb") as f:
    zip_hash = hashlib.sha256(f.read()).hexdigest()

print(f"Successfully created: {ZIP_NAME}")
print(f"ZIP Path: {ZIP_PATH}")
print(f"ZIP SHA-256: {zip_hash}")
print(f"Files included: {len(files_to_pack)}")
