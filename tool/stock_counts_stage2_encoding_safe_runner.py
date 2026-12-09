"""
Module 08 Stage 2: Encoding-Safe Execution Wrapper
Reads approved SQL as raw bytes, enforces UTF-8 client encoding, captures
raw byte outputs without console encoding failure risks, and verifies SHA-256.
"""

import hashlib
import os
import subprocess
from typing import Callable, Dict, Any, Optional

EXPECTED_SQL_SHA256 = "cb526d44625bc72fd0c9fc2617aa25150b7a6150d9d049565ea17a4a26e84fcd"


def verify_sql_bytes(sql_bytes: bytes, expected_hash: str = EXPECTED_SQL_SHA256) -> str:
    """Verifies that the provided SQL bytes match the expected SHA-256 checksum."""
    actual_hash = hashlib.sha256(sql_bytes).hexdigest()
    if actual_hash != expected_hash:
        raise ValueError(
            f"SQL hash mismatch! Expected: {expected_hash}, Actual: {actual_hash}"
        )
    return actual_hash


def build_psql_command(container_name: str = "supabase_db_threadstock") -> list:
    """Constructs the docker exec command enforcing UTF-8 client encoding."""
    return [
        "docker", "exec", "-i",
        "-e", "PGCLIENTENCODING=UTF8",
        container_name,
        "psql",
        "-U", "postgres",
        "-d", "postgres",
        "-X",
        "-v", "ON_ERROR_STOP=1",
        "-v", "client_encoding=UTF8",
    ]


def run_sql_atomically(
    sql_path: str,
    evidence_dir: str,
    container_name: str = "supabase_db_threadstock",
    runner_func: Callable[..., Any] = subprocess.run,
) -> Dict[str, Any]:
    """
    Executes SQL script atomically with raw byte streaming.

    Safeguards:
    1. Reads SQL file as raw bytes.
    2. Verifies SHA-256 matches expected checksum.
    3. Streams raw bytes via input=sql_bytes (text=False).
    4. Enforces PGCLIENTENCODING=UTF8 and client_encoding=UTF8.
    5. Saves raw stdout/stderr bytes directly to evidence directory.
    6. Decodes copy with errors='replace' for safe display without interrupting evidence capture.
    7. Records exit code and execution metadata separately.
    """
    os.makedirs(evidence_dir, exist_ok=True)

    # 1. Read SQL as raw bytes
    if not os.path.exists(sql_path):
        raise FileNotFoundError(f"SQL file not found at: {sql_path}")

    with open(sql_path, "rb") as fp:
        sql_bytes = fp.read()

    # 2. Verify SHA-256 before execution
    verified_hash = verify_sql_bytes(sql_bytes)

    # 3. Construct command
    cmd = build_psql_command(container_name=container_name)

    # 4. Execute with raw bytes
    # text=False ensures no OS/ANSI codepage transcoding occurs
    proc = runner_func(
        cmd,
        input=sql_bytes,
        text=False,
        capture_output=True,
    )

    raw_stdout = proc.stdout if isinstance(proc.stdout, bytes) else b""
    raw_stderr = proc.stderr if isinstance(proc.stderr, bytes) else b""
    exit_code = proc.returncode

    # 5. Save raw bytes unchanged
    stdout_file = os.path.join(evidence_dir, "fixture_setup_stdout.txt")
    stderr_file = os.path.join(evidence_dir, "fixture_setup_stderr.txt")

    with open(stdout_file, "wb") as f_out:
        f_out.write(raw_stdout)

    with open(stderr_file, "wb") as f_err:
        f_err.write(raw_stderr)

    # 6. Explicit UTF-8 decoding for safe display (errors='replace' guarantees no exception)
    display_stdout = raw_stdout.decode("utf-8", errors="replace")
    display_stderr = raw_stderr.decode("utf-8", errors="replace")

    return {
        "sql_path": sql_path,
        "verified_hash": verified_hash,
        "exit_code": exit_code,
        "stdout_bytes_len": len(raw_stdout),
        "stderr_bytes_len": len(raw_stderr),
        "stdout_file": stdout_file,
        "stderr_file": stderr_file,
        "display_stdout": display_stdout,
        "display_stderr": display_stderr,
        "command": cmd,
    }
