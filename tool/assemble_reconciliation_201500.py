import os
import shutil
import subprocess
import hashlib
import zipfile

WORKSPACE = r"d:\Threadstock5.0"
BASELINE_DIR = os.path.join(WORKSPACE, "review_packages", "transfers", "stage6", "focused_offline_repairs_20261020_194500")
TARGET_DIR = os.path.join(WORKSPACE, "review_packages", "transfers", "stage6", "focused_offline_repairs_20261020_201500")
ZIP_PATH = os.path.join(WORKSPACE, "review_packages", "transfers", "stage6", "live_evidence_20261020_201500_focused_offline_repairs.zip")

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

# 3. Copy historical provenance from 194500 unchanged
hist_src = os.path.join(BASELINE_DIR, "historical_provenance")
hist_dst = os.path.join(TARGET_DIR, "historical_provenance")
for fname in os.listdir(hist_src):
    shutil.copy2(os.path.join(hist_src, fname), os.path.join(hist_dst, fname))

# 4. Generate focused diffs strictly against baseline package 194500
diff_mappings = [
    (
        os.path.join(BASELINE_DIR, "source", "lib", "features", "transfers", "data", "transfers_repository.dart"),
        os.path.join(TARGET_DIR, "source", "lib", "features", "transfers", "data", "transfers_repository.dart"),
        os.path.join(TARGET_DIR, "focused_revision_diffs", "01_transfers_repository_receiving_scope_separation.patch")
    ),
    (
        os.path.join(BASELINE_DIR, "source", "lib", "features", "transfers", "presentation", "widgets", "receiving_queue_view.dart"),
        os.path.join(TARGET_DIR, "source", "lib", "features", "transfers", "presentation", "widgets", "receiving_queue_view.dart"),
        os.path.join(TARGET_DIR, "focused_revision_diffs", "02_receiving_queue_view_missing_destination_exclusion.patch")
    ),
    (
        os.path.join(BASELINE_DIR, "source", "lib", "features", "transfers", "presentation", "pages", "transfers_page.dart"),
        os.path.join(TARGET_DIR, "source", "lib", "features", "transfers", "presentation", "pages", "transfers_page.dart"),
        os.path.join(TARGET_DIR, "focused_revision_diffs", "03_transfers_page_explicit_destination_filter.patch")
    ),
    (
        os.path.join(BASELINE_DIR, "source", "tool", "run_operator_walkthrough.ps1"),
        os.path.join(TARGET_DIR, "source", "tool", "run_operator_walkthrough.ps1"),
        os.path.join(TARGET_DIR, "focused_revision_diffs", "04_run_operator_walkthrough_process_windows_and_coordinated_compact_evidence.patch")
    ),
    (
        os.path.join(BASELINE_DIR, "tests", "test_mock_scenarios.ps1"),
        os.path.join(TARGET_DIR, "tests", "test_mock_scenarios.ps1"),
        os.path.join(TARGET_DIR, "focused_revision_diffs", "05_test_mock_scenarios_helpers_and_compact_evidence_tests.patch")
    ),
    (
        os.path.join(BASELINE_DIR, "tests", "transfers_stage6_focused_offline_repairs_test.dart"),
        os.path.join(TARGET_DIR, "tests", "transfers_stage6_focused_offline_repairs_test.dart"),
        os.path.join(TARGET_DIR, "focused_revision_diffs", "06_transfers_stage6_focused_offline_repairs_test_destination_scope_and_race.patch")
    )
]

for base_file, target_file, patch_file in diff_mappings:
    cmd = ["git", "diff", "--no-index", "--", base_file, target_file]
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, encoding="utf-8")
    with open(patch_file, "w", encoding="utf-8") as pf:
        pf.write(p.stdout)
    print(f"Generated patch against 194500: {os.path.basename(patch_file)} ({len(p.stdout)} bytes)")

print("Assembly phase 1 completed.")
