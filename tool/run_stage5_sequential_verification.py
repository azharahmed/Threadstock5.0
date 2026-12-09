#!/usr/bin/env python3
import os
import subprocess
import sys
from datetime import datetime, timezone

COMMANDS = [
    (
        "01_flutter_analyze",
        [
            "flutter",
            "analyze",
            "lib/features/inventory/data/stock_count_repository.dart",
            "lib/features/inventory/presentation/widgets/active_stock_count_view.dart",
            "lib/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart",
            "test/stock_counts_stage5_no_fake_success_test.dart",
        ],
    ),
    (
        "02_stage5_no_fake_success_tests",
        ["flutter", "test", "test/stock_counts_stage5_no_fake_success_test.dart"],
    ),
    (
        "03_stage1_contract_regression_tests",
        ["flutter", "test", "test/stock_counts_stage1_contract_test.dart"],
    ),
    (
        "04_stage3_correct_states_regression_tests",
        ["flutter", "test", "test/stock_counts_stage3_correct_states_test.dart"],
    ),
    (
        "05_stage4_persistence_regression_tests",
        ["flutter", "test", "test/stock_counts_stage4_persistence_test.dart"],
    ),
]

def main():
    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    evidence_dir = os.path.join(repo_root, "review_packages", "stock_counts", "stage5", "evidence")
    os.makedirs(evidence_dir, exist_ok=True)

    summary_lines = []
    summary_lines.append("================================================================================")
    summary_lines.append("Module 08 Stage 5: No Fake Success - Sequential Verification Suite")
    summary_lines.append(f"Started at: {datetime.now(timezone.utc).isoformat()}")
    summary_lines.append("================================================================================\n")

    overall_success = True

    for name, cmd in COMMANDS:
        cmd_str = " ".join(cmd)
        print(f"Running: {cmd_str}...")
        start_time = datetime.now(timezone.utc)
        
        proc = subprocess.run(
            cmd,
            cwd=repo_root,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            encoding="utf-8",
            errors="replace",
            shell=True,
        )
        end_time = datetime.now(timezone.utc)
        duration = (end_time - start_time).total_seconds()
        
        log_file = os.path.join(evidence_dir, f"{name}.log")
        with open(log_file, "w", encoding="utf-8") as f:
            f.write(f"Command: {cmd_str}\n")
            f.write(f"Working Directory: {repo_root}\n")
            f.write(f"Start Time: {start_time.isoformat()}Z\n")
            f.write(f"End Time: {end_time.isoformat()}Z\n")
            f.write(f"Duration: {duration:.2f}s\n")
            f.write(f"Exit Code: {proc.returncode}\n")
            f.write("--------------------------------------------------------------------------------\n")
            f.write(proc.stdout)

        status_str = "PASSED" if proc.returncode == 0 else f"FAILED (exit code {proc.returncode})"
        summary_line = f"[{status_str}] {name} ({duration:.2f}s) -> exit code {proc.returncode}"
        print(summary_line)
        summary_lines.append(summary_line)
        
        if proc.returncode != 0:
            overall_success = False

    summary_lines.append("\n================================================================================")
    summary_lines.append(f"Final Status: {'ALL PASSED (0 failures)' if overall_success else 'FAILURES DETECTED'}")
    summary_lines.append(f"Finished at: {datetime.now(timezone.utc).isoformat()}")
    summary_lines.append("================================================================================\n")

    summary_path = os.path.join(evidence_dir, "SUMMARY_EXECUTION_LOG.txt")
    with open(summary_path, "w", encoding="utf-8") as f:
        f.write("\n".join(summary_lines))

    print("\n" + "\n".join(summary_lines))
    if not overall_success:
        sys.exit(1)

if __name__ == "__main__":
    main()
