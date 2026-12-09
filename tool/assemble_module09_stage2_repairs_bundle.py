import os
import shutil
import hashlib
import subprocess

BUNDLE_DIR = r"d:\Threadstock5.0\scratch\module09_stage2_repairs_review_bundle"
os.makedirs(BUNDLE_DIR, exist_ok=True)

# 1. Source and test files to copy
FILES_TO_COPY = [
    (r"d:\Threadstock5.0\lib\features\insights\domain\models\insights_models.dart", "insights_models.dart"),
    (r"d:\Threadstock5.0\lib\features\insights\presentation\widgets\location_comparison_view.dart", "location_comparison_view.dart"),
    (r"d:\Threadstock5.0\lib\features\insights\presentation\widgets\dead_stock_view.dart", "dead_stock_view.dart"),
    (r"d:\Threadstock5.0\lib\features\insights\data\insights_repository.dart", "insights_repository.dart"),
    (r"d:\Threadstock5.0\lib\features\inventory\data\stock_ageing_repository.dart", "stock_ageing_repository.dart"),
    (r"d:\Threadstock5.0\lib\features\ai_studio\data\demand_forecast_repository.dart", "demand_forecast_repository.dart"),
    (r"d:\Threadstock5.0\lib\features\ai_studio\presentation\widgets\demand_forecast_view.dart", "demand_forecast_view.dart"),
    (r"d:\Threadstock5.0\test\insights_stage2_real_actions_test.dart", "insights_stage2_real_actions_test.dart"),
    (r"d:\Threadstock5.0\test\stock_ageing_variant_identity_test.dart", "stock_ageing_variant_identity_test.dart"),
    (r"d:\Threadstock5.0\tool\run_attempt_stage2_repairs.ps1", "run_attempt_stage2_repairs.ps1"),
    (r"d:\Threadstock5.0\scratch\attempt_stage2_repairs\01_flutter_analyze.log", "01_flutter_analyze.log"),
    (r"d:\Threadstock5.0\scratch\attempt_stage2_repairs\02_stage2_real_actions_tests.log", "02_stage2_real_actions_tests.log"),
    (r"d:\Threadstock5.0\scratch\attempt_stage2_repairs\03_stage1_regression_tests.log", "03_stage1_regression_tests.log"),
    (r"d:\Threadstock5.0\scratch\attempt_stage2_repairs\04_demand_forecast_regression_tests.log", "04_demand_forecast_regression_tests.log"),
    (r"d:\Threadstock5.0\scratch\attempt_stage2_repairs\05_canonical_sales_regression_tests.log", "05_canonical_sales_regression_tests.log"),
    (r"d:\Threadstock5.0\scratch\attempt_stage2_repairs\06_inventory_ageing_regression_tests.log", "06_inventory_ageing_regression_tests.log"),
    (r"d:\Threadstock5.0\scratch\attempt_stage2_repairs\EXECUTION_SUMMARY.txt", "EXECUTION_SUMMARY.txt"),
]

for src, dst_name in FILES_TO_COPY:
    dst_path = os.path.join(BUNDLE_DIR, dst_name)
    shutil.copy2(src, dst_path)
    print(f"Copied {dst_name}")

# 2. Generate focused git diff
diff_target = os.path.join(BUNDLE_DIR, "stage2_repairs.diff")
diff_files = [
    "lib/features/insights/domain/models/insights_models.dart",
    "lib/features/insights/presentation/widgets/location_comparison_view.dart",
    "lib/features/insights/presentation/widgets/dead_stock_view.dart",
    "lib/features/insights/data/insights_repository.dart",
    "lib/features/inventory/data/stock_ageing_repository.dart",
    "lib/features/ai_studio/data/demand_forecast_repository.dart",
    "lib/features/ai_studio/presentation/widgets/demand_forecast_view.dart",
    "test/insights_stage2_real_actions_test.dart",
    "test/stock_ageing_variant_identity_test.dart",
    "test/inventory_stage1_reporting_accuracy_test.dart",
    "test/inventory_stage3_correct_states_test.dart",
]

result = subprocess.run(
    ["git", "diff", "--"] + diff_files,
    cwd=r"d:\Threadstock5.0",
    capture_output=True,
    text=True,
    encoding="utf-8"
)

with open(diff_target, "w", encoding="utf-8", newline="\n") as f:
    f.write(result.stdout)
print(f"Generated focused git diff: {diff_target} ({len(result.stdout)} bytes)")

# 3. Generate SHA256SUMS.txt for all files in BUNDLE_DIR except SHA256SUMS.txt
manifest_path = os.path.join(BUNDLE_DIR, "SHA256SUMS.txt")
hashes = []

for fname in sorted(os.listdir(BUNDLE_DIR)):
    if fname == "SHA256SUMS.txt":
        continue
    fpath = os.path.join(BUNDLE_DIR, fname)
    if os.path.isfile(fpath):
        hasher = hashlib.sha256()
        with open(fpath, "rb") as f:
            while chunk := f.read(65536):
                hasher.update(chunk)
        digest = hasher.hexdigest().lower()
        hashes.append(f"{digest}  {fname}")

with open(manifest_path, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(hashes) + "\n")

print(f"Generated manifest at: {manifest_path} ({len(hashes)} files)")
