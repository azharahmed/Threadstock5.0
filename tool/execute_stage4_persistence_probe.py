import os
import sys
import subprocess
import hashlib
import json
from datetime import datetime, timezone

PROJECT_DIR = r"d:\Threadstock5.0"
PROBE_PATH = os.path.join(PROJECT_DIR, "review_packages", "stock_counts", "stage4", "PROPOSED_READONLY_PROBE.sql")
EVIDENCE_DIR = os.path.join(PROJECT_DIR, "review_packages", "stock_counts", "stage4", "persistence_probe_evidence")
os.makedirs(EVIDENCE_DIR, exist_ok=True)

EXPECTED_PROBE_SHA256 = "fbad2284514652d57af217d97985d91731eb08718355854c024f4da9353b60f8"
CONTAINER_NAME = "supabase_db_threadstock"

print("================================================================================")
print("EXECUTING STAGE 4 BOUNDED READ-ONLY PERSISTENCE PROBE")
print("================================================================================")

# 1. Verify Probe SHA-256
with open(PROBE_PATH, "rb") as f:
    probe_bytes = f.read()

probe_hash = hashlib.sha256(probe_bytes).hexdigest()
print(f"PROPOSED_READONLY_PROBE.sql SHA-256: {probe_hash}")
if probe_hash != EXPECTED_PROBE_SHA256:
    print(f"ERROR: SHA-256 mismatch! Expected {EXPECTED_PROBE_SHA256}, got {probe_hash}")
    sys.exit(1)
print("  Probe SHA-256 verification: PASSED")

# 2. Confirm Container Identity
inspect_cmd = ["docker", "inspect", CONTAINER_NAME, "--format", "{{json .}}"]
inspect_proc = subprocess.run(inspect_cmd, capture_output=True, text=True, encoding="utf-8")
if inspect_proc.returncode != 0:
    print(f"ERROR: Container {CONTAINER_NAME} inspection failed: {inspect_proc.stderr}")
    sys.exit(1)

container_info = json.loads(inspect_proc.stdout)
container_id = container_info.get("Id")
container_image = container_info.get("Config", {}).get("Image")
container_status = container_info.get("State", {}).get("Status")
container_started = container_info.get("State", {}).get("StartedAt")

print(f"Container Identity:")
print(f"  Name:    {CONTAINER_NAME}")
print(f"  ID:      {container_id}")
print(f"  Image:   {container_image}")
print(f"  Status:  {container_status}")
print(f"  Started: {container_started}")

if container_status != "running":
    print(f"ERROR: Container {CONTAINER_NAME} is not running (status: {container_status})")
    sys.exit(1)

# 3. Execute Probe via docker exec with psql -X -v ON_ERROR_STOP=1
exec_cmd = [
    "docker", "exec", "-i", CONTAINER_NAME,
    "psql", "-U", "postgres", "-d", "postgres", "-X", "-v", "ON_ERROR_STOP=1"
]

start_time = datetime.now(timezone.utc).isoformat()
print(f"\nExecution Start Time: {start_time}")
print(f"Command: {' '.join(exec_cmd)}")

proc = subprocess.run(
    exec_cmd,
    input=probe_bytes,
    capture_output=True
)
end_time = datetime.now(timezone.utc).isoformat()
exit_code = proc.returncode

print(f"Execution End Time:   {end_time}")
print(f"Exit Code:            {exit_code}")

# 4. Save Raw Captures
stdout_path = os.path.join(EVIDENCE_DIR, "probe_stdout.txt")
with open(stdout_path, "wb") as f:
    f.write(proc.stdout)

stderr_path = os.path.join(EVIDENCE_DIR, "probe_stderr.txt")
with open(stderr_path, "wb") as f:
    f.write(proc.stderr)

probe_copy_path = os.path.join(EVIDENCE_DIR, "PROPOSED_READONLY_PROBE.sql")
with open(probe_copy_path, "wb") as f:
    f.write(probe_bytes)

metadata = {
    "module": "08_stock_counts",
    "stage": "stage4_persistence",
    "probe_file": "PROPOSED_READONLY_PROBE.sql",
    "probe_sha256": probe_hash,
    "container_name": CONTAINER_NAME,
    "container_id": container_id,
    "container_image": container_image,
    "command": exec_cmd,
    "start_time_utc": start_time,
    "end_time_utc": end_time,
    "exit_code": exit_code,
    "stdout_byte_length": len(proc.stdout),
    "stderr_byte_length": len(proc.stderr),
}

metadata_path = os.path.join(EVIDENCE_DIR, "probe_metadata.json")
with open(metadata_path, "w", encoding="utf-8") as f:
    json.dump(metadata, f, indent=2)

print(f"\nEvidence files saved:")
print(f"  {stdout_path} ({len(proc.stdout)} bytes)")
print(f"  {stderr_path} ({len(proc.stderr)} bytes)")
print(f"  {metadata_path}")
print(f"  {probe_copy_path}")

if exit_code != 0:
    print(f"\nWARNING: Probe execution returned non-zero exit code {exit_code}")
    print(proc.stderr.decode("utf-8", errors="replace"))
else:
    print("\nProbe executed successfully (exit code 0).")
