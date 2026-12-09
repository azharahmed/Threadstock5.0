import os
import hashlib
import shutil
import subprocess

BUNDLE_DIR = r"d:\Threadstock5.0\review_packages\insights\stage6\tier_a_review_bundle"
CHANGED_SOURCES_DIR = os.path.join(BUNDLE_DIR, "changed_sources_and_tests")

os.makedirs(CHANGED_SOURCES_DIR, exist_ok=True)

# 1. Copy changed sources and test file
files_to_copy = [
    (r"d:\Threadstock5.0\lib\features\insights\presentation\widgets\weekly_sales_summary_view.dart", "weekly_sales_summary_view.dart"),
    (r"d:\Threadstock5.0\lib\features\insights\presentation\widgets\report_studio_view.dart", "report_studio_view.dart"),
    (r"d:\Threadstock5.0\lib\features\insights\presentation\widgets\dead_stock_view.dart", "dead_stock_view.dart"),
    (r"d:\Threadstock5.0\lib\features\ai_studio\presentation\widgets\demand_forecast_view.dart", "demand_forecast_view.dart"),
    (r"d:\Threadstock5.0\lib\features\ai_studio\presentation\widgets\proposal_detail_view.dart", "proposal_detail_view.dart"),
    (r"d:\Threadstock5.0\test\insights_stage6_tier_a_offline_ui_test.dart", "insights_stage6_tier_a_offline_ui_test.dart"),
]

for src, dst_name in files_to_copy:
    dst = os.path.join(CHANGED_SOURCES_DIR, dst_name)
    shutil.copy2(src, dst)
    print(f"Copied {src} -> {dst}")

# 2. Generate focused diff patch
diff_targets = [
    r"lib/features/insights/presentation/widgets/weekly_sales_summary_view.dart",
    r"lib/features/insights/presentation/widgets/report_studio_view.dart",
    r"lib/features/insights/presentation/widgets/dead_stock_view.dart",
    r"lib/features/ai_studio/presentation/widgets/demand_forecast_view.dart",
    r"lib/features/ai_studio/presentation/widgets/proposal_detail_view.dart",
]
patch_path = os.path.join(BUNDLE_DIR, "FOCUSED_DIFF.patch")
with open(patch_path, "w", encoding="utf-8") as f:
    res = subprocess.run(["git", "diff", "--"] + diff_targets, cwd=r"d:\Threadstock5.0", stdout=subprocess.PIPE, text=True, encoding="utf-8")
    f.write(res.stdout)
print(f"Generated {patch_path}")

print("Assembly base completed.")
