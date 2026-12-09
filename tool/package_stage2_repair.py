import os
import sys
import subprocess
import hashlib
import zipfile
import shutil
import json

repo_root = r"d:\Threadstock5.0"
brain_dir = r"C:\Users\Admin\.gemini\antigravity-ide\brain\3b6611b6-4657-4696-8f12-f4d7edaea52c"

# 1. Run offline test suite and capture exact command, full output, and exit code
cmd_str = f"{sys.executable} -u test/offline_runner_and_controller_test.py"
print(f"COMMAND: {cmd_str}")

proc = subprocess.run(
    [sys.executable, "-u", "test/offline_runner_and_controller_test.py"],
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

# 2. Export catalog evidence
cat_cmd = [
    "docker", "exec", "supabase_db_threadstock",
    "psql", "-U", "postgres", "-d", "postgres", "-X", "-t", "-A", "-c",
    """
    SELECT json_build_object(
        'proname', p.proname,
        'args', pg_get_function_identity_arguments(p.oid),
        'result_type', pg_get_function_result(p.oid),
        'is_security_definer', p.prosecdef,
        'search_path_config', p.proconfig,
        'acl', p.proacl::text,
        'func_def', pg_get_functiondef(p.oid)
    )::text
    FROM pg_proc p
    JOIN pg_namespace n ON p.pronamespace = n.oid
    WHERE n.nspname = 'public' 
      AND p.proname IN ('check_caller_location_access', 'require_location_access', 'is_business_owner', 'has_business_permission')
    ORDER BY p.proname;
    """
]
cat_proc = subprocess.run(cat_cmd, capture_output=True, text=True)
catalog_path = os.path.join(repo_root, "catalog_helpers_evidence.json")
with open(catalog_path, "w", encoding="utf-8") as f:
    f.write(cat_proc.stdout)

# 3. File list for packaging
target_files = [
    "supabase/migrations/20261017160000_070_stock_transfers_stage2_helper_dependency_repair.sql",
    "tool/apply_migration_070_controlled.py",
    "test/offline_runner_and_controller_test.py",
    "tool/verify_transfers_stage2_evidence.py",
    "catalog_helpers_evidence.json",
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

manifest_path = os.path.join(repo_root, "SHA256SUMS_STAGE2_REPAIR.txt")
with open(manifest_path, "w", encoding="utf-8") as f:
    f.writelines(manifest_lines)

# 4. Create ZIP archive
zip_name = "stage2_helper_dependency_repair_review.zip"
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
        print(f"  {info.filename:75} {info.file_size:8} bytes -> {info.compress_size:8} bytes")
