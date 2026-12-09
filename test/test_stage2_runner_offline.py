"""
Offline validation for stock_counts_stage2_encoding_safe_runner.
Validates exact byte handling, UTF-8 pound-sign comments, command flags,
raw byte file capture, and tamper-resistance without database connection.
"""

import hashlib
import os
import re
import sys
import tempfile
from subprocess import CompletedProcess

# Add repo root to path
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))

from tool.stock_counts_stage2_encoding_safe_runner import (
    EXPECTED_SQL_SHA256,
    verify_sql_bytes,
    build_psql_command,
    run_sql_atomically,
)


def test_sql_file_hash_and_pound_comments():
    """Validates the actual SQL file on disk against the expected SHA-256 and byte structure."""
    sql_path = r"d:\Threadstock5.0\review_packages\stock_counts\stage2\fixture_correction_rev5\01_stage2_fixture_setup_preview.sql"
    assert os.path.exists(sql_path), f"SQL file not found: {sql_path}"

    with open(sql_path, "rb") as fp:
        raw_bytes = fp.read()

    # 1. SHA-256 check
    actual_hash = hashlib.sha256(raw_bytes).hexdigest()
    assert actual_hash == EXPECTED_SQL_SHA256, (
        f"Checksum mismatch: {actual_hash} != {EXPECTED_SQL_SHA256}"
    )

    # 2. Verify all occurrences of pound sign are 2-byte UTF-8 (\xc2\xa3)
    pound_utf8 = b"\xc2\xa3"
    pound_indices = [m.start() for m in re.finditer(pound_utf8, raw_bytes)]
    assert len(pound_indices) == 4, (
        f"Expected exactly 4 UTF-8 pound signs in comments, found {len(pound_indices)}"
    )

    # 3. Verify no bare 0xa3 (Windows-1252 / latin-1) exists without leading 0xc2
    for i, b in enumerate(raw_bytes):
        if b == 0xA3:
            assert i > 0 and raw_bytes[i - 1] == 0xC2, (
                f"Found bare 0xa3 at byte offset {i} not preceded by 0xc2!"
            )

    print("PASS: test_sql_file_hash_and_pound_comments")


def test_command_flags():
    """Validates that psql and docker exec flags explicitly enforce UTF-8 client encoding."""
    cmd = build_psql_command("supabase_db_threadstock")
    assert "docker" in cmd[0]
    assert "-e" in cmd and cmd[cmd.index("-e") + 1] == "PGCLIENTENCODING=UTF8"
    assert "-X" in cmd
    assert "-v" in cmd and "ON_ERROR_STOP=1" in cmd
    assert "client_encoding=UTF8" in cmd

    print("PASS: test_command_flags")


def test_mock_subprocess_raw_byte_execution():
    """Validates end-to-end execution flow using a mock subprocess that inspects raw input bytes."""
    sql_path = r"d:\Threadstock5.0\review_packages\stock_counts\stage2\fixture_correction_rev5\01_stage2_fixture_setup_preview.sql"

    recorded_calls = []

    def mock_run(cmd, input, text, capture_output):
        recorded_calls.append({
            "cmd": cmd,
            "input": input,
            "text": text,
            "capture_output": capture_output,
        })
        # Check invariants
        assert text is False, "text must be False to prevent OS codepage transcoding"
        assert capture_output is True, "capture_output must be True"
        assert isinstance(input, bytes), "input must be raw bytes"

        # Verify input hash exactly matches
        input_hash = hashlib.sha256(input).hexdigest()
        assert input_hash == EXPECTED_SQL_SHA256, f"Mock received unexpected input: {input_hash}"

        # Verify pound signs in input bytes
        assert b"\xc2\xa3120.00" in input, "Input missing UTF-8 pound sign for 120.00"
        assert b"\xc2\xa360.00" in input, "Input missing UTF-8 pound sign for 60.00"
        assert b"\xc2\xa365.00" in input, "Input missing UTF-8 pound sign for 65.00"
        assert b"\xc2\xa330.00" in input, "Input missing UTF-8 pound sign for 30.00"

        # Mock stdout containing UTF-8 characters and standard psql output
        mock_stdout = b"BEGIN\nDO\nINSERT 0 1\nINSERT 0 2\nCOMMIT\n-- Note: \xc2\xa3 verified\n"
        mock_stderr = b""
        return CompletedProcess(args=cmd, returncode=0, stdout=mock_stdout, stderr=mock_stderr)

    with tempfile.TemporaryDirectory() as tmp_dir:
        result = run_sql_atomically(
            sql_path=sql_path,
            evidence_dir=tmp_dir,
            container_name="supabase_db_threadstock",
            runner_func=mock_run,
        )

        assert len(recorded_calls) == 1, "Expected exactly 1 call to subprocess"
        assert result["exit_code"] == 0, f"Expected exit code 0, got {result['exit_code']}"
        assert result["verified_hash"] == EXPECTED_SQL_SHA256

        # Check evidence files written as exact raw bytes
        stdout_file = result["stdout_file"]
        stderr_file = result["stderr_file"]

        assert os.path.exists(stdout_file)
        assert os.path.exists(stderr_file)

        with open(stdout_file, "rb") as f:
            stdout_bytes = f.read()
        with open(stderr_file, "rb") as f:
            stderr_bytes = f.read()

        assert stdout_bytes == b"BEGIN\nDO\nINSERT 0 1\nINSERT 0 2\nCOMMIT\n-- Note: \xc2\xa3 verified\n"
        assert stderr_bytes == b""

        # Check display decoding
        assert "£ verified" in result["display_stdout"]

    print("PASS: test_mock_subprocess_raw_byte_execution")


def test_tamper_detection():
    """Validates that any byte alteration is detected before subprocess execution."""
    with tempfile.NamedTemporaryFile("wb", delete=False) as tf:
        tf.write(b"SELECT 1;")
        temp_path = tf.name

    try:
        def should_not_run(*args, **kwargs):
            raise AssertionError("Subprocess should not be invoked when checksum fails!")

        try:
            with tempfile.TemporaryDirectory() as tmp_dir:
                run_sql_atomically(
                    sql_path=temp_path,
                    evidence_dir=tmp_dir,
                    runner_func=should_not_run,
                )
            assert False, "Expected ValueError on hash mismatch"
        except ValueError as e:
            assert "SQL hash mismatch" in str(e)
            print("PASS: test_tamper_detection")
    finally:
        if os.path.exists(temp_path):
            os.remove(temp_path)


if __name__ == "__main__":
    test_sql_file_hash_and_pound_comments()
    test_command_flags()
    test_mock_subprocess_raw_byte_execution()
    test_tamper_detection()
    print("\nALL OFFLINE VALIDATION CHECKS PASSED SUCCESSFULLY (0 ERRORS)!")
