import os
import zipfile
import hashlib

WORKSPACE = r"d:\Threadstock5.0"
STAGE6_DIR = os.path.join(WORKSPACE, "review_packages", "stock_counts", "stage6_tier_a")
ZIP_OUTPUT = os.path.join(WORKSPACE, "stock_counts_stage6_tier_a_rev3_review_package.zip")

FILES_TO_PACKAGE = [
    # Source & Tests
    ("lib/features/inventory/presentation/widgets/active_stock_count_view.dart",
     os.path.join(WORKSPACE, "lib", "features", "inventory", "presentation", "widgets", "active_stock_count_view.dart")),
    ("test/stock_counts_stage6_tier_a_offline_ui_test.dart",
     os.path.join(WORKSPACE, "test", "stock_counts_stage6_tier_a_offline_ui_test.dart")),
    ("test/stock_counts_stage1_contract_test.dart",
     os.path.join(WORKSPACE, "test", "stock_counts_stage1_contract_test.dart")),
    ("test/stock_counts_stage3_correct_states_test.dart",
     os.path.join(WORKSPACE, "test", "stock_counts_stage3_correct_states_test.dart")),
    ("test/stock_counts_stage4_persistence_test.dart",
     os.path.join(WORKSPACE, "test", "stock_counts_stage4_persistence_test.dart")),
    ("test/stock_counts_stage5_no_fake_success_test.dart",
     os.path.join(WORKSPACE, "test", "stock_counts_stage5_no_fake_success_test.dart")),

    # Diffs & Evidence
    ("review_packages/stock_counts/stage6_tier_a/active_stock_count_view_diff.patch",
     os.path.join(STAGE6_DIR, "active_stock_count_view_diff.patch")),
    ("review_packages/stock_counts/stage6_tier_a/stock_counts_stage6_tier_a_test_diff.patch",
     os.path.join(STAGE6_DIR, "stock_counts_stage6_tier_a_test_diff.patch")),
    ("review_packages/stock_counts/stage6_tier_a/REQUIREMENT_MAPPING.md",
     os.path.join(STAGE6_DIR, "REQUIREMENT_MAPPING.md")),
    ("review_packages/stock_counts/stage6_tier_a/TIER_B_SCREENSHOT_REACHABILITY.md",
     os.path.join(STAGE6_DIR, "TIER_B_SCREENSHOT_REACHABILITY.md")),
    ("review_packages/stock_counts/stage6_tier_a/EXECUTION_METADATA.md",
     os.path.join(STAGE6_DIR, "EXECUTION_METADATA.md")),
    ("review_packages/stock_counts/stage6_tier_a/EXECUTION_METADATA.json",
     os.path.join(STAGE6_DIR, "EXECUTION_METADATA.json")),

    # Raw Sequential Execution Logs
    ("review_packages/stock_counts/stage6_tier_a/01_flutter_analyze_focused.log",
     os.path.join(STAGE6_DIR, "01_flutter_analyze_focused.log")),
    ("review_packages/stock_counts/stage6_tier_a/02_flutter_test_stage6_tier_a.log",
     os.path.join(STAGE6_DIR, "02_flutter_test_stage6_tier_a.log")),
    ("review_packages/stock_counts/stage6_tier_a/03_flutter_test_stage1_regression.log",
     os.path.join(STAGE6_DIR, "03_flutter_test_stage1_regression.log")),
    ("review_packages/stock_counts/stage6_tier_a/04_flutter_test_stage3_regression.log",
     os.path.join(STAGE6_DIR, "04_flutter_test_stage3_regression.log")),
    ("review_packages/stock_counts/stage6_tier_a/05_flutter_test_stage4_regression.log",
     os.path.join(STAGE6_DIR, "05_flutter_test_stage4_regression.log")),
    ("review_packages/stock_counts/stage6_tier_a/06_flutter_test_stage5_regression.log",
     os.path.join(STAGE6_DIR, "06_flutter_test_stage5_regression.log")),
]

def sha256_file(filepath):
    h = hashlib.sha256()
    with open(filepath, "rb") as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

def main():
    print("Computing SHA-256 for all package files...")
    sums = []
    for arcname, realpath in FILES_TO_PACKAGE:
        if not os.path.exists(realpath):
            raise FileNotFoundError(f"Missing required file: {realpath}")
        file_hash = sha256_file(realpath)
        sums.append((arcname, file_hash))
        print(f"  {file_hash}  {arcname}")

    # Write SHA256SUMS.txt
    sums_file = os.path.join(STAGE6_DIR, "SHA256SUMS.txt")
    with open(sums_file, "w", encoding="utf-8") as f:
        for arcname, file_hash in sums:
            f.write(f"{file_hash}  {arcname}\n")

    print(f"\nWritten {sums_file}")

    # Build ZIP archive
    print(f"\nAssembling {ZIP_OUTPUT}...")
    with zipfile.ZipFile(ZIP_OUTPUT, "w", zipfile.ZIP_DEFLATED) as zf:
        for arcname, realpath in FILES_TO_PACKAGE:
            zf.write(realpath, arcname)
        # Also write the checksums file into the ZIP
        zf.write(sums_file, "review_packages/stock_counts/stage6_tier_a/SHA256SUMS.txt")

    zip_size = os.path.getsize(ZIP_OUTPUT)
    zip_hash = sha256_file(ZIP_OUTPUT)

    print(f"Package created successfully!")
    print(f"  Archive: {ZIP_OUTPUT}")
    print(f"  Size: {zip_size} bytes")
    print(f"  SHA-256: {zip_hash}")

if __name__ == "__main__":
    main()
