#!/usr/bin/env python3
"""
Assemble Stage 6 Focused Offline Repairs Package
Review Package: live_evidence_20261020_194500_focused_offline_repairs.zip
Baseline Reference: live_evidence_20261020_183000_focused_offline_repairs.zip
SHA-256 Baseline: 601fd26e11c0d745e0c3b5125aff527fa458edc7bba1c82cb692f1d3c8406738
"""

import os
import shutil
import hashlib
import difflib
import zipfile
from datetime import datetime

TIMESTAMP = "20261020_194500"
PACKAGE_DIR_NAME = f"focused_offline_repairs_{TIMESTAMP}"
ZIP_NAME = f"live_evidence_{TIMESTAMP}_focused_offline_repairs.zip"
BASE_DIR = os.path.abspath(r"d:\Threadstock5.0")
STAGING_DIR = os.path.join(BASE_DIR, "review_packages", "transfers", "stage6", PACKAGE_DIR_NAME)
OUTPUT_ZIP = os.path.join(BASE_DIR, "review_packages", "transfers", "stage6", ZIP_NAME)
BASELINE_DIR = os.path.join(BASE_DIR, "build", "baseline_183000", "focused_offline_repairs_20261020_183000")

def sha256_file(filepath):
    h = hashlib.sha256()
    with open(filepath, "rb") as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

def make_diff(file_a, file_b, label_a, label_b):
    with open(file_a, "r", encoding="utf-8", errors="replace") as fa:
        lines_a = fa.readlines()
    with open(file_b, "r", encoding="utf-8", errors="replace") as fb:
        lines_b = fb.readlines()
    return "".join(difflib.unified_diff(lines_a, lines_b, fromfile=label_a, tofile=label_b))

def main():
    if os.path.exists(STAGING_DIR):
        shutil.rmtree(STAGING_DIR)
    os.makedirs(STAGING_DIR, exist_ok=True)

    focused_diffs_dir = os.path.join(STAGING_DIR, "focused_revision_diffs")
    historical_dir = os.path.join(STAGING_DIR, "historical_provenance")
    source_dir = os.path.join(STAGING_DIR, "source")
    tests_dir = os.path.join(STAGING_DIR, "tests")
    logs_dir = os.path.join(STAGING_DIR, "validation_logs")

    os.makedirs(focused_diffs_dir, exist_ok=True)
    os.makedirs(historical_dir, exist_ok=True)
    os.makedirs(source_dir, exist_ok=True)
    os.makedirs(tests_dir, exist_ok=True)
    os.makedirs(logs_dir, exist_ok=True)

    # 1. Copy source files
    source_files = [
        ("lib/app/shell/app_shell.dart", "lib/app/shell/app_shell.dart"),
        ("lib/features/transfers/data/transfers_repository.dart", "lib/features/transfers/data/transfers_repository.dart"),
        ("lib/features/transfers/presentation/pages/transfers_page.dart", "lib/features/transfers/presentation/pages/transfers_page.dart"),
        ("lib/features/transfers/presentation/widgets/new_stock_transfer_view.dart", "lib/features/transfers/presentation/widgets/new_stock_transfer_view.dart"),
        ("lib/features/transfers/presentation/widgets/receiving_queue_view.dart", "lib/features/transfers/presentation/widgets/receiving_queue_view.dart"),
        ("lib/features/transfers/presentation/widgets/transfer_order_detail_view.dart", "lib/features/transfers/presentation/widgets/transfer_order_detail_view.dart"),
        ("tool/run_operator_walkthrough.ps1", "tool/run_operator_walkthrough.ps1"),
    ]
    for rel_src, rel_dest in source_files:
        src_path = os.path.join(BASE_DIR, rel_src)
        dst_path = os.path.join(source_dir, rel_dest)
        os.makedirs(os.path.dirname(dst_path), exist_ok=True)
        shutil.copy2(src_path, dst_path)

    # 2. Copy test files
    test_files = [
        ("tool/test_mock_scenarios.ps1", "test_mock_scenarios.ps1"),
        ("test/transfers_stage6_focused_offline_repairs_test.dart", "transfers_stage6_focused_offline_repairs_test.dart"),
        ("test/transfers_stage6_tier_a_offline_ui_test.dart", "transfers_stage6_tier_a_offline_ui_test.dart"),
        ("test/transfers_stage6_verification_mode_offline_test.dart", "transfers_stage6_verification_mode_offline_test.dart"),
        ("test/transfers_stage5_no_fake_success_test.dart", "transfers_stage5_no_fake_success_test.dart"),
        ("test/transfers_stage5_action_paths_test.dart", "transfers_stage5_action_paths_test.dart"),
    ]
    for rel_src, dest_name in test_files:
        src_path = os.path.join(BASE_DIR, rel_src)
        dst_path = os.path.join(tests_dir, dest_name)
        shutil.copy2(src_path, dst_path)

    # 3. Copy validation logs
    raw_logs = [
        ("test_reports/stage6_focused_offline_repairs/01_flutter_analyze.txt", "1_flutter_analyze.log"),
        ("test_reports/stage6_focused_offline_repairs/07_launcher_mock_scenarios.txt", "2_test_mock_scenarios.log"),
        ("test_reports/stage6_focused_offline_repairs/02_focused_offline_repairs_test.txt", "3_transfers_stage6_focused_offline_repairs.log"),
        ("test_reports/stage6_focused_offline_repairs/03_stage6_tier_a_test.txt", "4_transfers_stage6_tier_a_offline_ui.log"),
        ("test_reports/stage6_focused_offline_repairs/04_verification_mode_offline_test.txt", "5_transfers_stage6_verification_mode_offline.log"),
        ("test_reports/stage6_focused_offline_repairs/05_stage5_no_fake_success_test.txt", "6_transfers_stage5_no_fake_success.log"),
        ("test_reports/stage6_focused_offline_repairs/06_stage5_action_paths_test.txt", "7_transfers_stage5_action_paths.log"),
    ]
    for rel_src, log_name in raw_logs:
        src_path = os.path.join(BASE_DIR, rel_src)
        dst_path = os.path.join(logs_dir, log_name)
        shutil.copy2(src_path, dst_path)

    # 4. Generate focused revision diffs directly against baseline package
    revision_diffs = [
        ("01_transfers_repository_location_scope.patch",
         os.path.join(BASELINE_DIR, "source", "lib", "features", "transfers", "data", "transfers_repository.dart"),
         os.path.join(BASE_DIR, "lib", "features", "transfers", "data", "transfers_repository.dart"),
         "baseline_183000/source/lib/features/transfers/data/transfers_repository.dart",
         "current_194500/lib/features/transfers/data/transfers_repository.dart"),

        ("02_transfers_page_authoritative_queue_owner_and_scope.patch",
         os.path.join(BASELINE_DIR, "source", "lib", "features", "transfers", "presentation", "pages", "transfers_page.dart"),
         os.path.join(BASE_DIR, "lib", "features", "transfers", "presentation", "pages", "transfers_page.dart"),
         "baseline_183000/source/lib/features/transfers/presentation/pages/transfers_page.dart",
         "current_194500/lib/features/transfers/presentation/pages/transfers_page.dart"),

        ("03_receiving_queue_view_single_loading_owner_and_half_open_dates.patch",
         os.path.join(BASELINE_DIR, "source", "lib", "features", "transfers", "presentation", "widgets", "receiving_queue_view.dart"),
         os.path.join(BASE_DIR, "lib", "features", "transfers", "presentation", "widgets", "receiving_queue_view.dart"),
         "baseline_183000/source/lib/features/transfers/presentation/widgets/receiving_queue_view.dart",
         "current_194500/lib/features/transfers/presentation/widgets/receiving_queue_view.dart"),

        ("04_run_operator_walkthrough_window_classification_and_coordinated_viewport.patch",
         os.path.join(BASELINE_DIR, "source", "tool", "run_operator_walkthrough.ps1"),
         os.path.join(BASE_DIR, "tool", "run_operator_walkthrough.ps1"),
         "baseline_183000/source/tool/run_operator_walkthrough.ps1",
         "current_194500/tool/run_operator_walkthrough.ps1"),

        ("05_test_mock_scenarios_lifecycle_transitions.patch",
         os.path.join(BASELINE_DIR, "tests", "test_mock_scenarios.ps1"),
         os.path.join(BASE_DIR, "tool", "test_mock_scenarios.ps1"),
         "baseline_183000/tests/test_mock_scenarios.ps1",
         "current_194500/tool/test_mock_scenarios.ps1"),

        ("06_transfers_stage6_focused_offline_repairs_test.patch",
         os.path.join(BASELINE_DIR, "tests", "transfers_stage6_focused_offline_repairs_test.dart"),
         os.path.join(BASE_DIR, "test", "transfers_stage6_focused_offline_repairs_test.dart"),
         "baseline_183000/tests/transfers_stage6_focused_offline_repairs_test.dart",
         "current_194500/test/transfers_stage6_focused_offline_repairs_test.dart"),
    ]
    for patch_name, base_file, curr_file, label_a, label_b in revision_diffs:
        diff_text = make_diff(base_file, curr_file, label_a, label_b)
        patch_path = os.path.join(focused_diffs_dir, patch_name)
        with open(patch_path, "w", encoding="utf-8") as f:
            f.write(diff_text)
        print(f"Generated focused revision patch: {patch_name} ({len(diff_text.splitlines())} lines)")

    # 5. Copy historical diffs from baseline package and label them explicitly
    historical_patches = [
        "06_transfers_repository_set_instance_for_testing.patch",
        "07_new_stock_transfer_view_font_style_and_rebuild_safety.patch",
        "08_transfers_stage5_no_fake_success_test.patch",
        "09_transfers_stage5_action_paths_test.patch"
    ]
    for hp in historical_patches:
        src_hp = os.path.join(BASELINE_DIR, "focused_diffs", hp)
        if os.path.exists(src_hp):
            dst_hp = os.path.join(historical_dir, f"historical_{hp}")
            shutil.copy2(src_hp, dst_hp)

    print("Staging prepared successfully.")

if __name__ == "__main__":
    main()
