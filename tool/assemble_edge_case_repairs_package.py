#!/usr/bin/env python3
"""
Assemble Edge Case Repairs Review Bundle for Module 09 Stage 1.
Copies changed source, test files, runner script, validation logs,
computes git diff for focused changes, and generates SHA256SUMS.txt.
"""

import os
import shutil
import hashlib
import subprocess

BASE_DIR = os.path.abspath(r"d:\Threadstock5.0")
BUNDLE_DIR = os.path.join(BASE_DIR, "scratch", "module09_stage1_edge_case_repairs_review_bundle")
LOGS_SRC_DIR = os.path.join(BASE_DIR, "scratch", "attempt_edge_case_repairs")

FILES_TO_COPY = [
    os.path.join("lib", "features", "insights", "domain", "models", "insights_models.dart"),
    os.path.join("lib", "features", "insights", "presentation", "widgets", "weekly_sales_summary_view.dart"),
    os.path.join("lib", "features", "insights", "presentation", "widgets", "profitability_analysis_view.dart"),
    os.path.join("lib", "features", "insights", "data", "insights_repository.dart"),
    os.path.join("test", "insights_stage1_real_data_test.dart"),
    os.path.join("tool", "run_attempt_edge_case_verification.ps1"),
]

LOG_FILES = [
    "analysis_stage1.log",
    "insights_stage1_suite.log",
    "demand_forecast.log",
    "sales_offline.log",
    "verification_exit_codes.log",
]

def sha256_file(filepath):
    h = hashlib.sha256()
    with open(filepath, "rb") as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

def main():
    if os.path.exists(BUNDLE_DIR):
        shutil.rmtree(BUNDLE_DIR)
    os.makedirs(BUNDLE_DIR, exist_ok=True)

    # 1. Copy source and test files
    for rel_path in FILES_TO_COPY:
        src = os.path.join(BASE_DIR, rel_path)
        dst_name = os.path.basename(rel_path)
        dst = os.path.join(BUNDLE_DIR, dst_name)
        if os.path.exists(src):
            shutil.copy2(src, dst)
            print(f"Copied {rel_path} -> {dst_name}")
        else:
            print(f"WARNING: Missing file {src}")

    # 2. Copy log files
    for log_name in LOG_FILES:
        src = os.path.join(LOGS_SRC_DIR, log_name)
        dst = os.path.join(BUNDLE_DIR, log_name)
        if os.path.exists(src):
            shutil.copy2(src, dst)
            print(f"Copied log {log_name}")
        else:
            print(f"WARNING: Missing log {src}")

    # 3. Generate focused git diff
    diff_path = os.path.join(BUNDLE_DIR, "focused_edge_case_repairs.diff")
    diff_args = [
        "git", "diff",
        "lib/features/insights/domain/models/insights_models.dart",
        "lib/features/insights/presentation/widgets/weekly_sales_summary_view.dart",
        "lib/features/insights/presentation/widgets/profitability_analysis_view.dart",
        "lib/features/insights/data/insights_repository.dart",
        "test/insights_stage1_real_data_test.dart",
    ]
    try:
        diff_out = subprocess.check_output(diff_args, cwd=BASE_DIR, text=True, errors="replace")
        with open(diff_path, "w", encoding="utf-8") as f:
            f.write(diff_out)
        print(f"Wrote git diff ({len(diff_out)} bytes)")
    except Exception as e:
        print(f"Error computing git diff: {e}")

    # 4. Generate SHA256SUMS.txt
    manifest_path = os.path.join(BUNDLE_DIR, "SHA256SUMS.txt")
    lines = []
    for item in sorted(os.listdir(BUNDLE_DIR)):
        if item == "SHA256SUMS.txt":
            continue
        item_path = os.path.join(BUNDLE_DIR, item)
        if os.path.isfile(item_path):
            digest = sha256_file(item_path)
            lines.append(f"{digest} *{item}\n")

    with open(manifest_path, "w", encoding="utf-8") as f:
        f.writelines(lines)
    print(f"Generated SHA256SUMS.txt with {len(lines)} entries.")

if __name__ == "__main__":
    main()
