import os
import subprocess
import zipfile
import hashlib

BASE_DIR = r"D:\Threadstock5.0"
OUTPUT_DIR = os.path.join(BASE_DIR, "review_packages", "stock_counts", "stage6_tier_a")
os.makedirs(OUTPUT_DIR, exist_ok=True)

def run_cmd(cmd_list, log_path):
    print(f"Running: {' '.join(cmd_list)}")
    result = subprocess.run(cmd_list, cwd=BASE_DIR, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, shell=True)
    with open(log_path, "w", encoding="utf-8") as f:
        f.write(f"COMMAND: {' '.join(cmd_list)}\n")
        f.write(f"EXIT CODE: {result.returncode}\n")
        f.write("OUTPUT:\n")
        f.write(result.stdout)
    print(f"-> Exit code: {result.returncode}")
    return result.returncode

# 1. Run sequential commands
log_analyze = os.path.join(OUTPUT_DIR, "01_flutter_analyze_focused.log")
run_cmd(["flutter", "analyze", "lib/features/inventory/presentation/widgets/active_stock_count_view.dart", "test/stock_counts_stage6_tier_a_offline_ui_test.dart"], log_analyze)

log_stage6 = os.path.join(OUTPUT_DIR, "02_flutter_test_stage6_tier_a.log")
run_cmd(["flutter", "test", "test/stock_counts_stage6_tier_a_offline_ui_test.dart"], log_stage6)

log_stage1 = os.path.join(OUTPUT_DIR, "03_flutter_test_stage1_regression.log")
run_cmd(["flutter", "test", "test/stock_counts_stage1_contract_test.dart"], log_stage1)

log_stage3 = os.path.join(OUTPUT_DIR, "04_flutter_test_stage3_regression.log")
run_cmd(["flutter", "test", "test/stock_counts_stage3_correct_states_test.dart"], log_stage3)

log_stage4 = os.path.join(OUTPUT_DIR, "05_flutter_test_stage4_regression.log")
run_cmd(["flutter", "test", "test/stock_counts_stage4_persistence_test.dart"], log_stage4)

log_stage5 = os.path.join(OUTPUT_DIR, "06_flutter_test_stage5_regression.log")
run_cmd(["flutter", "test", "test/stock_counts_stage5_no_fake_success_test.dart"], log_stage5)

# 2. Extract git diff for active_stock_count_view.dart
diff_file = os.path.join(OUTPUT_DIR, "active_stock_count_view_diff.patch")
diff_res = subprocess.run(["git", "diff", "lib/features/inventory/presentation/widgets/active_stock_count_view.dart"], cwd=BASE_DIR, stdout=subprocess.PIPE, text=True, shell=True)
with open(diff_file, "w", encoding="utf-8") as f:
    f.write(diff_res.stdout)

print("All logs and diffs generated.")
