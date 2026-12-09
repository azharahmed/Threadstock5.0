import os
import sys
import subprocess
import time
import json
import hashlib
from datetime import datetime

WORKSPACE = r"d:\Threadstock5.0"
OUTPUT_DIR = os.path.join(WORKSPACE, "review_packages", "stock_counts", "stage6_tier_b")

COMMANDS = [
    {
        "step": 1,
        "name": "Focused Static Analysis (StockCountRepository Guard & Test)",
        "command": ["flutter", "analyze", "lib/features/inventory/data/stock_count_repository.dart", "test/stock_counts_stage6_verification_mode_offline_test.dart"],
        "log_name": "01_flutter_analyze_guard.log"
    },
    {
        "step": 2,
        "name": "Isolated StockCountRepository Verification Guard Tests",
        "command": ["flutter", "test", "test/stock_counts_stage6_verification_mode_offline_test.dart"],
        "log_name": "02_flutter_test_guard_isolated.log"
    },
    {
        "step": 3,
        "name": "Stage 6 Tier A Offline UI Regression",
        "command": ["flutter", "test", "test/stock_counts_stage6_tier_a_offline_ui_test.dart"],
        "log_name": "03_flutter_test_stage6_tier_a_regression.log"
    },
    {
        "step": 4,
        "name": "Stage 1 Contract Regression",
        "command": ["flutter", "test", "test/stock_counts_stage1_contract_test.dart"],
        "log_name": "04_flutter_test_stage1_regression.log"
    },
    {
        "step": 5,
        "name": "Stage 3 Correct States Regression",
        "command": ["flutter", "test", "test/stock_counts_stage3_correct_states_test.dart"],
        "log_name": "05_flutter_test_stage3_regression.log"
    },
    {
        "step": 6,
        "name": "Stage 4 Persistence Regression",
        "command": ["flutter", "test", "test/stock_counts_stage4_persistence_test.dart"],
        "log_name": "06_flutter_test_stage4_regression.log"
    },
    {
        "step": 7,
        "name": "Stage 5 No Fake Success Regression",
        "command": ["flutter", "test", "test/stock_counts_stage5_no_fake_success_test.dart"],
        "log_name": "07_flutter_test_stage5_regression.log"
    }
]

def sha256_file(filepath):
    h = hashlib.sha256()
    with open(filepath, "rb") as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

def main():
    os.makedirs(OUTPUT_DIR, exist_ok=True)
    execution_metadata = []

    print("=== Starting Module 08 Stage 6 Guard & Regression Verification ===")
    overall_start = time.time()

    for item in COMMANDS:
        step = item["step"]
        name = item["name"]
        cmd = item["command"]
        log_path = os.path.join(OUTPUT_DIR, item["log_name"])

        cmd_str = " ".join(cmd)
        print(f"\n[{step}/{len(COMMANDS)}] Running: {name}")
        print(f"Command: {cmd_str}")

        start_time_iso = datetime.now().isoformat()
        t0 = time.time()

        with open(log_path, "wb") as log_file:
            proc = subprocess.Popen(
                cmd_str,
                shell=True,
                cwd=WORKSPACE,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT
            )
            for line in proc.stdout:
                sys.stdout.buffer.write(line)
                sys.stdout.buffer.flush()
                log_file.write(line)
                log_file.flush()

            proc.wait()

        actual_exit_code = proc.returncode
        t1 = time.time()
        end_time_iso = datetime.now().isoformat()
        duration = round(t1 - t0, 2)
        log_hash = sha256_file(log_path)

        print(f"[{step}/{len(COMMANDS)}] Finished in {duration}s with actual exit code: {actual_exit_code}")

        meta = {
            "step_number": step,
            "step_name": name,
            "command": cmd_str,
            "cwd": WORKSPACE,
            "start_time": start_time_iso,
            "end_time": end_time_iso,
            "duration_seconds": duration,
            "actual_exit_code": actual_exit_code,
            "status": "PASSED" if actual_exit_code == 0 else "FAILED",
            "raw_log_file": item["log_name"],
            "raw_log_sha256": log_hash
        }
        execution_metadata.append(meta)

        # Write execution metadata immediately upon completion of each command
        json_meta_path = os.path.join(OUTPUT_DIR, "EXECUTION_METADATA.json")
        with open(json_meta_path, "w", encoding="utf-8") as f:
            json.dump({
                "suite": "Module 08 Stage 6 Guard & Regression Sequential Verification",
                "timestamp": datetime.now().isoformat(),
                "total_steps": len(COMMANDS),
                "steps_completed": len(execution_metadata),
                "all_passed": all(m["actual_exit_code"] == 0 for m in execution_metadata),
                "executions": execution_metadata
            }, f, indent=2)

        md_meta_path = os.path.join(OUTPUT_DIR, "EXECUTION_METADATA.md")
        with open(md_meta_path, "w", encoding="utf-8") as f:
            f.write("# Module 08 Stage 6: Command Execution Metadata\n\n")
            f.write(f"**Execution Timestamp:** {datetime.now().isoformat()}  \n")
            f.write(f"**Working Directory:** `{WORKSPACE}`  \n")
            f.write(f"**Verification Policy:** Sequential, unpadded raw output logs, exit code recorded immediately upon completion.\n\n")
            f.write("## Command Execution Ledger\n\n")
            f.write("| Step | Command | Start | End | Duration | Exit Code | Status | Raw Log File | SHA-256 |\n")
            f.write("| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |\n")
            for m in execution_metadata:
                f.write(f"| **{m['step_number']}** | `{m['command']}` | {m['start_time'].split('T')[1][:8]} | {m['end_time'].split('T')[1][:8]} | {m['duration_seconds']}s | **`{m['actual_exit_code']}`** | **{m['status']}** | [`{m['raw_log_file']}`](./{m['raw_log_file']}) | `{m['raw_log_sha256'][:16]}...` |\n")
            f.write("\n---\n")

        if actual_exit_code != 0:
            print(f"ABORTING: Command failed with exit code {actual_exit_code}")
            sys.exit(actual_exit_code)

    overall_duration = round(time.time() - overall_start, 2)
    print(f"\n=== All {len(COMMANDS)} commands completed successfully in {overall_duration}s ===")

if __name__ == "__main__":
    main()
