# tool/assemble_module09_stage2_review_bundle.py
import hashlib
import os
import shutil
import subprocess

BUNDLE_DIR = r"d:\Threadstock5.0\scratch\module09_stage2_independent_review_bundle"
ATTEMPT_DIR = r"d:\Threadstock5.0\scratch\attempt_stage2_real_actions"
REPO_ROOT = r"d:\Threadstock5.0"

os.makedirs(BUNDLE_DIR, exist_ok=True)

# 1. Source and test files to copy
FILES_TO_COPY = [
    (r"lib\features\insights\domain\models\insights_models.dart", "insights_models.dart"),
    (r"lib\features\insights\presentation\widgets\location_comparison_view.dart", "location_comparison_view.dart"),
    (r"lib\features\insights\presentation\widgets\dead_stock_view.dart", "dead_stock_view.dart"),
    (r"lib\features\insights\data\insights_repository.dart", "insights_repository.dart"),
    (r"lib\features\inventory\data\stock_ageing_repository.dart", "stock_ageing_repository.dart"),
    (r"lib\features\ai_studio\data\demand_forecast_repository.dart", "demand_forecast_repository.dart"),
    (r"lib\features\ai_studio\presentation\widgets\demand_forecast_view.dart", "demand_forecast_view.dart"),
    (r"test\insights_stage2_real_actions_test.dart", "insights_stage2_real_actions_test.dart"),
    (r"tool\run_attempt_stage2_real_actions.ps1", "run_attempt_stage2_real_actions.ps1"),
]

for rel_src, dst_name in FILES_TO_COPY:
    src_path = os.path.join(REPO_ROOT, rel_src)
    dst_path = os.path.join(BUNDLE_DIR, dst_name)
    shutil.copy2(src_path, dst_path)
    print(f"Copied {dst_name}")

# 2. Existing verification logs and execution summary from attempt dir
LOG_FILES = [
    "01_flutter_analyze.log",
    "02_stage2_real_actions_tests.log",
    "03_stage1_regression_tests.log",
    "04_demand_forecast_regression_tests.log",
    "05_canonical_sales_regression_tests.log",
    "EXECUTION_SUMMARY.txt",
]

for log_name in LOG_FILES:
    src_path = os.path.join(ATTEMPT_DIR, log_name)
    dst_path = os.path.join(BUNDLE_DIR, log_name)
    shutil.copy2(src_path, dst_path)
    print(f"Copied {log_name}")

# 3. Generate focused Git diff for Stage 2 files
DIFF_TARGET_FILES = [
    "lib/features/insights/domain/models/insights_models.dart",
    "lib/features/insights/presentation/widgets/location_comparison_view.dart",
    "lib/features/insights/presentation/widgets/dead_stock_view.dart",
    "lib/features/insights/data/insights_repository.dart",
    "lib/features/inventory/data/stock_ageing_repository.dart",
    "lib/features/ai_studio/data/demand_forecast_repository.dart",
    "lib/features/ai_studio/presentation/widgets/demand_forecast_view.dart",
    "test/insights_stage2_real_actions_test.dart",
    "tool/run_attempt_stage2_real_actions.ps1",
]

diff_path = os.path.join(BUNDLE_DIR, "stage2_changes.diff")
git_cmd = ["git", "diff", "HEAD", "--"] + DIFF_TARGET_FILES
# For untracked files, we can also include them via git diff if added, or show diff against empty
res = subprocess.run(git_cmd, cwd=REPO_ROOT, capture_output=True, text=True)
diff_content = res.stdout

# Include untracked new files diff if git diff didn't catch them
for untracked in ["test/insights_stage2_real_actions_test.dart", "tool/run_attempt_stage2_real_actions.ps1"]:
    untracked_path = os.path.join(REPO_ROOT, untracked)
    if os.path.exists(untracked_path) and untracked not in diff_content:
        with open(untracked_path, "r", encoding="utf-8", errors="replace") as f:
            lines = f.readlines()
        diff_content += f"\n--- /dev/null\n+++ b/{untracked}\n@@ -0,0 +1,{len(lines)} @@\n"
        for line in lines:
            diff_content += f"+{line}"

with open(diff_path, "w", encoding="utf-8") as f:
    f.write(diff_content)
print(f"Generated focused git diff: stage2_changes.diff ({len(diff_content)} bytes)")

# 4. Generate SHA256SUMS.txt for all payload files (excluding SHA256SUMS.txt itself)
manifest_path = os.path.join(BUNDLE_DIR, "SHA256SUMS.txt")
manifest_entries = []

all_files = sorted(os.listdir(BUNDLE_DIR))
for fname in all_files:
    if fname == "SHA256SUMS.txt":
        continue
    fpath = os.path.join(BUNDLE_DIR, fname)
    if os.path.isfile(fpath):
        with open(fpath, "rb") as f:
            digest = hashlib.sha256(f.read()).hexdigest()
        manifest_entries.append(f"{digest}  {fname}")

with open(manifest_path, "w", encoding="utf-8") as f:
    f.write("\n".join(manifest_entries) + "\n")

print(f"Generated SHA256SUMS.txt with {len(manifest_entries)} entries")

# 5. Verify integrity against originals
print("\n--- Integrity Verification ---")
for rel_src, dst_name in FILES_TO_COPY:
    src_path = os.path.join(REPO_ROOT, rel_src)
    dst_path = os.path.join(BUNDLE_DIR, dst_name)
    with open(src_path, "rb") as f1, open(dst_path, "rb") as f2:
        h1 = hashlib.sha256(f1.read()).hexdigest()
        h2 = hashlib.sha256(f2.read()).hexdigest()
    assert h1 == h2, f"Hash mismatch for {dst_name}"
    print(f"OK: {dst_name} ({h1[:12]}...)")

for log_name in LOG_FILES:
    src_path = os.path.join(ATTEMPT_DIR, log_name)
    dst_path = os.path.join(BUNDLE_DIR, log_name)
    with open(src_path, "rb") as f1, open(dst_path, "rb") as f2:
        h1 = hashlib.sha256(f1.read()).hexdigest()
        h2 = hashlib.sha256(f2.read()).hexdigest()
    assert h1 == h2, f"Hash mismatch for {log_name}"
    print(f"OK: {log_name} ({h1[:12]}...)")

print("All copies strictly verified identical.")
