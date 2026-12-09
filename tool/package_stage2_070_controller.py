import os
import sys
import subprocess
import hashlib
import zipfile
import shutil

repo_root = r"d:\Threadstock5.0"
brain_dir = r"C:\Users\Admin\.gemini\antigravity-ide\brain\3b6611b6-4657-4696-8f12-f4d7edaea52c"

# 1. Run offline test suite and capture exact command, full output, and exit code
cmd = [sys.executable, "-u", "test/offline_runner_and_controller_test.py"]
cmd_str = " ".join(cmd)
print(f"COMMAND: {cmd_str}")

proc = subprocess.run(
    cmd,
    cwd=repo_root,
    stdout=subprocess.PIPE,
    stderr=subprocess.STDOUT,
    text=True
)

test_output = proc.stdout
exit_code = proc.returncode

print(f"EXIT CODE: {exit_code}")

log_path = os.path.join(repo_root, "offline_test_execution.log")
with open(log_path, "w", encoding="utf-8") as f:
    f.write(test_output)

# 2. File list for packaging
target_files = [
    "supabase/migrations/20261017160000_070_stock_transfers_stage2_helper_dependency_repair.sql",
    "tool/apply_migration_070_controlled.py",
    "test/offline_runner_and_controller_test.py",
    "tool/apply_migration_069_controlled.py",
    "supabase/migrations/20261017140000_069_stock_transfers_stage2_corrective_cumulative_receipt.sql",
    "tool/verify_transfers_stage2_evidence.py",
    "offline_test_execution.log"
]

# Compute fresh SHA-256 hashes
manifest_lines = []
print("\nFRESH SHA-256 DIGESTS:")
for rel_path in target_files:
    full_path = os.path.join(repo_root, rel_path)
    with open(full_path, "rb") as f:
        digest = hashlib.sha256(f.read()).hexdigest()
    manifest_lines.append(f"{digest}  {rel_path}\n")
    print(f"  {digest}  {rel_path}")

manifest_path = os.path.join(repo_root, "SHA256SUMS_070_CONTROLLER.txt")
with open(manifest_path, "w", encoding="utf-8") as f:
    f.writelines(manifest_lines)

# 3. Create ZIP archive
zip_name = "stage2_migration_070_controller_repair.zip"
zip_repo_path = os.path.join(repo_root, zip_name)
zip_brain_path = os.path.join(brain_dir, zip_name)

with zipfile.ZipFile(zip_repo_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
    for rel_path in target_files:
        full_path = os.path.join(repo_root, rel_path)
        zf.write(full_path, arcname=rel_path)
    zf.write(manifest_path, arcname="SHA256SUMS.txt")

shutil.copy2(zip_repo_path, zip_brain_path)

print(f"\nCreated {zip_repo_path} ({os.path.getsize(zip_repo_path)} bytes)")
print(f"Copied to {zip_brain_path} ({os.path.getsize(zip_brain_path)} bytes)")

# Verify ZIP contents
print("\nZIP ARCHIVE CONTENTS:")
with zipfile.ZipFile(zip_repo_path, "r") as zf:
    for info in zf.infolist():
        print(f"  {info.filename:85} {info.file_size:8} bytes -> {info.compress_size:8} bytes")
