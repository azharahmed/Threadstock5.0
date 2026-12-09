import os
import hashlib
import zipfile

WORKSPACE_ROOT = r"d:\Threadstock5.0"
OUTPUT_ZIP = os.path.join(WORKSPACE_ROOT, "stock_counts_stage6_tier_b_readiness_package.zip")
STAGE6_DIR = os.path.join(WORKSPACE_ROOT, "review_packages", "stock_counts", "stage6_tier_b")

files_to_pack = [
    # Source & Tests
    ("lib/features/inventory/data/stock_count_repository.dart", os.path.join(WORKSPACE_ROOT, "lib", "features", "inventory", "data", "stock_count_repository.dart")),
    ("test/stock_counts_stage6_verification_mode_offline_test.dart", os.path.join(WORKSPACE_ROOT, "test", "stock_counts_stage6_verification_mode_offline_test.dart")),
    ("test/stock_counts_stage6_tier_a_offline_ui_test.dart", os.path.join(WORKSPACE_ROOT, "test", "stock_counts_stage6_tier_a_offline_ui_test.dart")),
    ("test/stock_counts_stage1_contract_test.dart", os.path.join(WORKSPACE_ROOT, "test", "stock_counts_stage1_contract_test.dart")),
    ("test/stock_counts_stage3_correct_states_test.dart", os.path.join(WORKSPACE_ROOT, "test", "stock_counts_stage3_correct_states_test.dart")),
    ("test/stock_counts_stage4_persistence_test.dart", os.path.join(WORKSPACE_ROOT, "test", "stock_counts_stage4_persistence_test.dart")),
    ("test/stock_counts_stage5_no_fake_success_test.dart", os.path.join(WORKSPACE_ROOT, "test", "stock_counts_stage5_no_fake_success_test.dart")),
    
    # Patches
    ("patches/stock_count_repository_guard_diff.patch", os.path.join(STAGE6_DIR, "stock_count_repository_guard_diff.patch")),
    ("patches/stock_counts_stage6_verification_mode_test_diff.patch", os.path.join(STAGE6_DIR, "stock_counts_stage6_verification_mode_test_diff.patch")),
    
    # Documentation & Procedure
    ("TIER_B_READINESS_PROCEDURE.md", os.path.join(STAGE6_DIR, "TIER_B_READINESS_PROCEDURE.md")),
    ("EXECUTION_METADATA.md", os.path.join(STAGE6_DIR, "EXECUTION_METADATA.md")),
    ("EXECUTION_METADATA.json", os.path.join(STAGE6_DIR, "EXECUTION_METADATA.json")),
    
    # Raw execution logs
    ("logs/01_flutter_analyze_guard.log", os.path.join(STAGE6_DIR, "01_flutter_analyze_guard.log")),
    ("logs/02_flutter_test_guard_isolated.log", os.path.join(STAGE6_DIR, "02_flutter_test_guard_isolated.log")),
    ("logs/03_flutter_test_stage6_tier_a_regression.log", os.path.join(STAGE6_DIR, "03_flutter_test_stage6_tier_a_regression.log")),
    ("logs/04_flutter_test_stage1_regression.log", os.path.join(STAGE6_DIR, "04_flutter_test_stage1_regression.log")),
    ("logs/05_flutter_test_stage3_regression.log", os.path.join(STAGE6_DIR, "05_flutter_test_stage3_regression.log")),
    ("logs/06_flutter_test_stage4_regression.log", os.path.join(STAGE6_DIR, "06_flutter_test_stage4_regression.log")),
    ("logs/07_flutter_test_stage5_regression.log", os.path.join(STAGE6_DIR, "07_flutter_test_stage5_regression.log")),
]

# Generate internal checksums
checksums_lines = []
for arcname, filepath in files_to_pack:
    if not os.path.exists(filepath):
        raise FileNotFoundError(f"Missing file: {filepath}")
    with open(filepath, "rb") as f:
        sha = hashlib.sha256(f.read()).hexdigest()
    checksums_lines.append(f"{sha}  {arcname}")

checksums_content = "\n".join(checksums_lines) + "\n"
sha256sums_path = os.path.join(STAGE6_DIR, "SHA256SUMS.txt")
with open(sha256sums_path, "w", encoding="utf-8") as f:
    f.write(checksums_content)

files_to_pack.append(("SHA256SUMS.txt", sha256sums_path))

# Build ZIP
if os.path.exists(OUTPUT_ZIP):
    os.remove(OUTPUT_ZIP)

with zipfile.ZipFile(OUTPUT_ZIP, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
    for arcname, filepath in files_to_pack:
        zf.write(filepath, arcname)

# Compute ZIP checksum
with open(OUTPUT_ZIP, "rb") as f:
    zip_bytes = f.read()
    zip_sha = hashlib.sha256(zip_bytes).hexdigest()
    zip_size = len(zip_bytes)

print(f"Archive: {OUTPUT_ZIP}")
print(f"Size: {zip_size} bytes")
print(f"SHA-256: {zip_sha}")
print("\nContents and checksums:")
for line in checksums_lines:
    print("  " + line)
